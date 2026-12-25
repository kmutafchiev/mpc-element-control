#import "MPCUSBConnection.h"
#import "MPCLog.h"
#import "MPCUSBWatcher.h"

static const NSUInteger kInputEndpoint = 0x82;
static const NSUInteger kOutputEndpoint = 0x01;

// USB-MIDI packs each message into four bytes: cable and message kind, then the message itself.
static const NSUInteger kTransferSize = 64;
static const NSUInteger kEventSize = 4;
static const uint8_t kPublicPortCable = 1;
static const uint8_t kIdentityRequest[] = {0x14, 0xF0, 0x7E, 0x7F, 0x17, 0x06, 0x01, 0xF7};
static const NSTimeInterval kSendTimeout = 1;

@implementation MPCUSBConnection {
    IOUSBHostInterface *_interface;
    IOUSBHostPipe *_inputPipe;
    IOUSBHostPipe *_outputPipe;
    dispatch_queue_t _queue;
    dispatch_queue_t _sendQueue;
    NSMutableData *_pending;
    NSInteger _groupDepth;
    BOOL _closed;
}

+ (instancetype)connectionWithQueue:(dispatch_queue_t)queue error:(NSError **)error {
    const io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, MPCCreateUSBInterfaceMatch());
    if (service == IO_OBJECT_NULL) return nil;
    IOUSBHostInterface *interface = [[IOUSBHostInterface alloc] initWithIOService:service
                                                                          options:IOUSBHostObjectInitOptionsNone
                                                                            queue:nil
                                                                            error:error
                                                                  interestHandler:nil];
    IOObjectRelease(service);
    if (!interface) return nil;

    IOUSBHostPipe *input = [interface copyPipeWithAddress:kInputEndpoint error:error];
    IOUSBHostPipe *output = input ? [interface copyPipeWithAddress:kOutputEndpoint error:error] : nil;
    if (!output) {
        [interface destroy];
        return nil;
    }
    return [[self alloc] initWithInterface:interface inputPipe:input outputPipe:output queue:queue];
}

- (instancetype)initWithInterface:(IOUSBHostInterface *)interface
                        inputPipe:(IOUSBHostPipe *)inputPipe
                       outputPipe:(IOUSBHostPipe *)outputPipe
                            queue:(dispatch_queue_t)queue {
    if ((self = [super init])) {
        _interface = interface;
        _inputPipe = inputPipe;
        _outputPipe = outputPipe;
        _queue = queue;
        dispatch_queue_attr_t attributes =
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        _sendQueue = dispatch_queue_create("local.mpc-element-control.usb-output", attributes);
        _pending = [NSMutableData dataWithCapacity:kTransferSize];
    }
    return self;
}

- (MPCMode)mode {
    return MPCModeDefault;
}

#pragma mark Sending

- (void)sendMessage:(MPCMessage)message {
    if (_closed) return;
    const uint8_t event[] = {kPublicPortCable << 4 | message.status >> 4, message.status, message.data1, message.data2};
    [_pending appendBytes:event length:kEventSize];
    if (_groupDepth == 0 || _pending.length >= kTransferSize) [self flush];
}

- (void)beginGroup {
    _groupDepth++;
}

- (void)endGroup {
    if (--_groupDepth == 0) [self flush];
}

- (void)askForReply {
    if (_closed) return;
    [_pending appendBytes:kIdentityRequest length:sizeof kIdentityRequest];
    [self flush];
}

- (void)performAfterSending:(dispatch_block_t)block {
    dispatch_async(_sendQueue, ^{ dispatch_async(self->_queue, block); });
}

- (void)flush {
    if (_closed || _pending.length == 0) return;
    NSMutableData *data = _pending;
    _pending = [NSMutableData dataWithCapacity:kTransferSize];
    dispatch_async(_sendQueue, ^{ [self sendData:data]; });
}

/// On the send queue.
- (void)sendData:(NSMutableData *)data {
    NSError *error = nil;
    if ([_outputPipe sendIORequestWithData:data bytesTransferred:NULL completionTimeout:kSendTimeout error:&error]) return;
    dispatch_async(_queue, ^{
        if (self->_closed) return;  // sends that were waiting fail too
        os_log_error(MPCLog(), "USB send failed: %{public}@", error.localizedDescription);
        [self close];
    });
}

#pragma mark Receiving

- (void)startReading {
    // The thread keeps only the pipe alive, and ends when the interface is destroyed or the Element is unplugged.
    IOUSBHostPipe *pipe = _inputPipe;
    dispatch_queue_t queue = _queue;
    __weak typeof(self) weakSelf = self;
    NSThread *thread = [[NSThread alloc] initWithBlock:^{
        BOOL reading = YES;
        while (reading) {
            @autoreleasepool {
                NSMutableData *data = [NSMutableData dataWithLength:kTransferSize];
                NSUInteger length = 0;
                reading = [pipe sendIORequestWithData:data bytesTransferred:&length completionTimeout:0 error:nil];
                data.length = length;
                const BOOL succeeded = reading;
                dispatch_async(queue, ^{
                    if (succeeded) {
                        [weakSelf receiveTransfer:data];
                    } else {
                        [weakSelf close];
                    }
                });
            }
        }
    }];
    thread.name = @"MPC Element USB input";
    thread.qualityOfService = NSQualityOfServiceUserInteractive;
    [thread start];
}

- (void)receiveTransfer:(NSData *)data {
    if (_closed) return;
    [self.delegate USBConnectionDidHearFromElement:self];
    const uint8_t *bytes = data.bytes;
    for (NSUInteger offset = 0; offset + kEventSize <= data.length; offset += kEventSize) {
        const uint8_t *event = bytes + offset;
        const uint8_t kind = event[0] & 0x0F;
        const BOOL isChannelMessage = kind >= 0x8 && kind <= 0xE;
        // Every message arrives twice, once per port.
        if (_closed || event[0] >> 4 != kPublicPortCable || !isChannelMessage) continue;
        [self.delegate USBConnection:self didReceiveMessage:MPCMessageMake(event[1], event[2], event[3])];
    }
}

- (void)close {
    if (_closed) return;
    _closed = YES;
    _pending.length = 0;
    [_interface destroy];
    [self.delegate USBConnectionDidClose:self];
}

@end
