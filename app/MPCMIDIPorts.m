#import "MPCMIDIPorts.h"
#import "MPCLog.h"
#import <mach/mach_time.h>

static NSString *const kSourceName = @"MPC Element Control";
static NSString *const kDestinationName = @"MPC Element Control Lights";
// Fixed identifiers, so other apps recognise the ports again.
static const SInt32 kSourceUniqueID = 0x4D504345;
static const SInt32 kDestinationUniqueID = 0x4D50434C;

static const uint8_t kIdentityRequest[] = {0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7};
static const int64_t kTimeToSettle = 50 * NSEC_PER_MSEC;

static BOOL IsClockMessage(uint8_t status) {
    return status == 0xF2 || status == 0xF8 || status == 0xFA || status == 0xFC;
}

void MPCEnumerateMessages(const MIDIPacketList *packets, void (NS_NOESCAPE ^handler)(MPCMessage, MIDITimeStamp)) {
    const MIDIPacket *packet = &packets->packet[0];
    for (UInt32 count = 0; count < packets->numPackets; count++, packet = MIDIPacketNext(packet)) {
        NSUInteger index = 0;
        while (index < packet->length) {
            const uint8_t status = packet->data[index];
            const uint8_t kind = status & 0xF0;
            NSUInteger length = 1;  // also skips system exclusive data byte by byte
            if (kind == 0xC0 || kind == 0xD0) {
                length = 2;
            } else if (status == 0xF2 || (kind >= 0x80 && kind <= 0xE0)) {
                length = 3;
            }
            const BOOL complete = index + length <= packet->length;
            if (complete && length == 3) {
                handler(MPCMessageMake(status, packet->data[index + 1], packet->data[index + 2]), packet->timeStamp);
            } else if (complete && IsClockMessage(status)) {
                handler(MPCMessageMake(status, 0, 0), packet->timeStamp);
            }
            index += length;
        }
    }
}

/// Nanoseconds until a CoreMIDI timestamp, or 0 if it has passed.
static uint64_t DelayUntil(MIDITimeStamp time) {
    static mach_timebase_info_data_t timebase;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ mach_timebase_info(&timebase); });
    const uint64_t now = mach_absolute_time();
    return time > now ? (time - now) * timebase.numer / timebase.denom : 0;
}

static NSString *DisplayName(MIDIObjectRef object) {
    CFStringRef name = NULL;
    MIDIObjectGetStringProperty(object, kMIDIPropertyDisplayName, &name);
    return name ? CFBridgingRelease(name) : @"";
}

typedef OSStatus (^PacketListSender)(const MIDIPacketList *packets);

/// For up to 256 bytes.
static OSStatus SendBytes(const uint8_t *bytes, ByteCount length, NS_NOESCAPE PacketListSender send) {
    MIDIPacketList packets;
    MIDIPacket *packet = MIDIPacketListInit(&packets);
    packet = MIDIPacketListAdd(&packets, sizeof packets, packet, 0, length, bytes);
    return packet ? send(&packets) : kMIDIMessageSendErr;
}

static OSStatus SendMessage(MPCMessage message, NS_NOESCAPE PacketListSender send) {
    const uint8_t kind = message.status & 0xF0;
    const uint8_t bytes[] = {message.status, message.data1, message.data2};
    return SendBytes(bytes, kind == 0xC0 || kind == 0xD0 ? 2 : 3, send);
}

@implementation MPCMIDIPorts {
    dispatch_queue_t _queue;
    MIDIClientRef _client;
    MIDIPortRef _inputPort;
    MIDIPortRef _outputPort;
    MIDIEndpointRef _virtualSource;
    MIDIEndpointRef _virtualDestination;
    MIDIEndpointRef _elementSource;
    MIDIEndpointRef _elementDestination;
    BOOL _updateScheduled;
    OSStatus _lastPlayStatus;
    OSStatus _lastSendStatus;
}

- (instancetype)initWithQueue:(dispatch_queue_t)queue error:(NSError **)error {
    if ((self = [super init])) {
        _queue = queue;
        const OSStatus status = [self createPorts];
        if (status != noErr) {
            if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
            return nil;
        }
    }
    return self;
}

- (OSStatus)createPorts {
    __weak typeof(self) weakSelf = self;
    OSStatus status = MIDIClientCreateWithBlock(CFSTR("MPC Element Control"), &_client, ^(const MIDINotification *notification) {
        if (notification->messageID == kMIDIMsgSetupChanged) [weakSelf scheduleUpdate];
    });
    if (status == noErr) status = MIDIOutputPortCreate(_client, CFSTR("out"), &_outputPort);
    if (status == noErr) {
        status = MIDIInputPortCreateWithBlock(_client, CFSTR("in"), &_inputPort, ^(const MIDIPacketList *packets, void *context) {
            [weakSelf receivePacketsFromElement:packets];
        });
    }
    if (status == noErr) {
        status = MIDIDestinationCreateWithBlock(_client, (__bridge CFStringRef)kDestinationName, &_virtualDestination,
                                                ^(const MIDIPacketList *packets, void *context) {
            [weakSelf receivePacketsFromApp:packets];
        });
    }
    if (status == noErr) status = MIDISourceCreate(_client, (__bridge CFStringRef)kSourceName, &_virtualSource);
    if (status == noErr) {
        MIDIObjectSetIntegerProperty(_virtualDestination, kMIDIPropertyUniqueID, kDestinationUniqueID);
        MIDIObjectSetIntegerProperty(_virtualSource, kMIDIPropertyUniqueID, kSourceUniqueID);
    }
    return status;
}

- (void)dealloc {
    if (_client) MIDIClientDispose(_client);  // also disposes its ports and endpoints
}

#pragma mark Receiving (on CoreMIDI's thread)

- (void)receivePacketsFromElement:(const MIDIPacketList *)packets {
    dispatch_async(_queue, ^{ [self.delegate MIDIPortsDidHearFromElement:self]; });
    MPCEnumerateMessages(packets, ^(MPCMessage message, MIDITimeStamp time) {
        if (IsClockMessage(message.status)) return;
        dispatch_async(self->_queue, ^{ [self.delegate MIDIPorts:self didReceiveMessageFromElement:message]; });
    });
}

- (void)receivePacketsFromApp:(const MIDIPacketList *)packets {
    MPCEnumerateMessages(packets, ^(MPCMessage message, MIDITimeStamp time) {
        if (!IsClockMessage(message.status)) {
            dispatch_async(self->_queue, ^{ [self.delegate MIDIPorts:self didReceiveMessageFromApp:message]; });
            return;
        }
        dispatch_block_t deliver = ^{ [self.delegate MIDIPorts:self didReceiveClockMessage:message]; };
        const uint64_t delay = DelayUntil(time);  // apps may send clock slightly ahead
        if (delay > 0 && delay < NSEC_PER_SEC) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)delay), self->_queue, deliver);
        } else {
            dispatch_async(self->_queue, deliver);
        }
    });
}

#pragma mark Sending

- (void)playMessage:(MPCMessage)message {
    [self notePlayStatus:SendMessage(message, ^(const MIDIPacketList *packets) {
        return MIDIReceived(self->_virtualSource, packets);
    })];
}

- (void)sendMessage:(MPCMessage)message {
    if (!_elementDestination) return;
    [self noteSendStatus:SendMessage(message, ^(const MIDIPacketList *packets) {
        return MIDISend(self->_outputPort, self->_elementDestination, packets);
    })];
}

- (void)beginGroup {}
- (void)endGroup {}

- (void)askForReply {
    if (!_elementDestination) return;
    [self noteSendStatus:SendBytes(kIdentityRequest, sizeof kIdentityRequest, ^(const MIDIPacketList *packets) {
        return MIDISend(self->_outputPort, self->_elementDestination, packets);
    })];
}

- (void)performAfterSending:(dispatch_block_t)block {
    // CoreMIDI does not say when it is done.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kTimeToSettle), _queue, block);
}

/// Logs when sending starts to fail or works again, not every message.
- (void)noteSendStatus:(OSStatus)status {
    if (status != _lastSendStatus) os_log_error(MPCLog(), "Sending to the Element: MIDI status %d", (int)status);
    _lastSendStatus = status;
}

- (void)notePlayStatus:(OSStatus)status {
    if (status != _lastPlayStatus) os_log_error(MPCLog(), "Playing to other apps: MIDI status %d", (int)status);
    _lastPlayStatus = status;
}

- (MPCMode)mode {
    return MPCModeLowPower;
}

#pragma mark Finding the Element

+ (BOOL)isElementPortName:(NSString *)name {
    return [name containsString:@"MPC Element"] && [name hasSuffix:@"MPC Public"];
}

- (BOOL)isElementConnected {
    return _elementSource != 0 && _elementDestination != 0;
}

/// Several notifications arrive for one device; look once, when they have settled.
- (void)scheduleUpdate {
    dispatch_async(_queue, ^{
        if (self->_updateScheduled) return;
        self->_updateScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kTimeToSettle), self->_queue, ^{
            self->_updateScheduled = NO;
            [self updateElementConnection];
        });
    });
}

- (void)updateElementConnection {
    MIDIEndpointRef source = 0;
    MIDIEndpointRef destination = 0;
    for (ItemCount index = 0; index < MIDIGetNumberOfSources(); index++) {
        const MIDIEndpointRef endpoint = MIDIGetSource(index);
        if ([MPCMIDIPorts isElementPortName:DisplayName(endpoint)]) source = endpoint;
    }
    for (ItemCount index = 0; index < MIDIGetNumberOfDestinations(); index++) {
        const MIDIEndpointRef endpoint = MIDIGetDestination(index);
        if ([MPCMIDIPorts isElementPortName:DisplayName(endpoint)]) destination = endpoint;
    }
    if (source == _elementSource && destination == _elementDestination) return;

    const BOOL wasConnected = self.elementConnected;
    if (_elementSource) MIDIPortDisconnectSource(_inputPort, _elementSource);
    _elementSource = source;
    _elementDestination = destination;
    if (self.elementConnected) {
        const OSStatus status = MIDIPortConnectSource(_inputPort, source, NULL);
        if (status != noErr) os_log_error(MPCLog(), "Cannot listen to the Element: MIDI status %d", (int)status);
        [self.delegate MIDIPortsElementDidConnect:self];
    } else if (wasConnected) {
        [self.delegate MIDIPortsElementDidDisconnect:self];
    }
}

@end
