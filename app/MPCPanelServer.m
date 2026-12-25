#import "MPCPanelServer.h"
#import "MPCLog.h"
#import <netinet/in.h>
#import <sys/socket.h>

static const in_port_t kServerPort = 9021;
static const in_port_t kPanelPort = 9022;
static const size_t kMaximumPacketSize = 8192;

static struct sockaddr_in LoopbackAddress(in_port_t port) {
    return (struct sockaddr_in){
        .sin_len = sizeof(struct sockaddr_in),
        .sin_family = AF_INET,
        .sin_port = htons(port),
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK),
    };
}

/// Reads a zero-terminated string padded to four bytes and moves `offset` past it. Nil if it is cut off.
static NSString *ReadString(NSData *packet, NSUInteger *offset) {
    const char *bytes = packet.bytes;
    const NSUInteger start = *offset;
    if (start >= packet.length) return nil;
    const size_t length = strnlen(bytes + start, packet.length - start);
    if (start + length == packet.length) return nil;
    *offset = start + (length / 4 + 1) * 4;
    return [[NSString alloc] initWithBytes:bytes + start length:length encoding:NSISOLatin1StringEncoding];
}

static void AppendString(NSMutableData *packet, NSString *string) {
    [packet appendData:[string dataUsingEncoding:NSASCIIStringEncoding]];
    [packet increaseLengthBy:4 - packet.length % 4];
}

@implementation MPCPanelServer {
    int _socket;
    dispatch_source_t _readSource;
    BOOL _loggedConfiguration;
}

- (instancetype)init {
    if ((self = [super init])) {
        _socket = -1;
    }
    return self;
}

- (void)dealloc {
    if (_readSource) {
        dispatch_source_cancel(_readSource);  // its handler closes the socket
    } else if (_socket >= 0) {
        close(_socket);
    }
}

- (BOOL)startOnQueue:(dispatch_queue_t)queue error:(NSError **)error {
    const struct sockaddr_in address = LoopbackAddress(kServerPort);
    const int descriptor = socket(AF_INET, SOCK_DGRAM, 0);
    if (descriptor < 0 || bind(descriptor, (const struct sockaddr *)&address, sizeof address) != 0) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        if (descriptor >= 0) close(descriptor);
        return NO;
    }
    _socket = descriptor;
    _readSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)descriptor, 0, queue);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(_readSource, ^{
        NSMutableData *packet = [NSMutableData dataWithLength:kMaximumPacketSize];
        const ssize_t length = recv(descriptor, packet.mutableBytes, packet.length, MSG_DONTWAIT);
        if (length <= 0) return;
        packet.length = (NSUInteger)length;
        [weakSelf handlePacket:packet];
    });
    dispatch_source_set_cancel_handler(_readSource, ^{ close(descriptor); });
    dispatch_resume(_readSource);
    return YES;
}

#pragma mark Receiving

- (void)handlePacket:(NSData *)packet {
    NSUInteger offset = 0;
    NSString *address = ReadString(packet, &offset);
    if ([address isEqualToString:@"/mpc/ping"]) {
        [self.delegate panelServerDidReceivePing:self];
    } else if ([address isEqualToString:@"/mpc/cfg"]) {
        [self handleConfigurationInPacket:packet offset:offset];
    }
}

- (void)handleConfigurationInPacket:(NSData *)packet offset:(NSUInteger)offset {
    NSString *types = ReadString(packet, &offset);
    if (types.length != MPCConfigurationValueCount + 1 || [types characterAtIndex:0] != ',') return;
    if (offset + MPCConfigurationValueCount * sizeof(uint32_t) > packet.length) return;

    int32_t values[MPCConfigurationValueCount];
    for (NSUInteger index = 0; index < MPCConfigurationValueCount; index++) {
        uint32_t bits;
        [packet getBytes:&bits range:NSMakeRange(offset + index * sizeof bits, sizeof bits)];
        bits = ntohl(bits);
        switch ([types characterAtIndex:index + 1]) {
            case 'i':
                values[index] = (int32_t)bits;
                break;
            case 'f': {
                float number;
                memcpy(&number, &bits, sizeof number);
                if (!(fabsf(number) < 1e6f)) return;  // also catches "not a number"
                values[index] = (int32_t)number;
                break;
            }
            default:
                return;
        }
    }
    if (!_loggedConfiguration) {
        _loggedConfiguration = YES;
        os_log(MPCLog(), "Configuration received from Live");
    }
    [self.delegate panelServer:self didReceiveConfiguration:MPCConfigurationFromValues(values)];
}

#pragma mark Sending

+ (NSData *)packetWithAddress:(NSString *)address values:(const int32_t *)values count:(NSUInteger)count {
    NSMutableData *packet = [NSMutableData data];
    AppendString(packet, address);
    AppendString(packet, [@"," stringByPaddingToLength:count + 1 withString:@"i" startingAtIndex:0]);
    for (NSUInteger index = 0; index < count; index++) {
        const uint32_t bits = htonl((uint32_t)values[index]);
        [packet appendBytes:&bits length:sizeof bits];
    }
    return packet;
}

- (void)sendAddress:(NSString *)address values:(const int32_t *)values count:(NSUInteger)count {
    if (_socket < 0) return;
    NSData *packet = [MPCPanelServer packetWithAddress:address values:values count:count];
    const struct sockaddr_in panel = LoopbackAddress(kPanelPort);
    // Fails when Live is not running, which is fine.
    sendto(_socket, packet.bytes, packet.length, 0, (const struct sockaddr *)&panel, sizeof panel);
}

- (void)sendHello {
    const int32_t none = 0;
    [self sendAddress:@"/mpc/hello" values:&none count:0];
}

- (void)sendStatus:(MPCStatus)status {
    const int32_t values[] = {status};
    [self sendAddress:@"/mpc/status" values:values count:1];
}

- (void)sendPressed:(BOOL)pressed control:(NSInteger)control {
    const int32_t values[] = {(int32_t)control, pressed ? 1 : 0};
    [self sendAddress:@"/mpc/press" values:values count:2];
}

@end
