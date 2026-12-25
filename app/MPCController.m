#import "MPCController.h"
#import "MPCBeatClock.h"
#import "MPCLights.h"
#import "MPCLivenessMonitor.h"
#import "MPCLog.h"

static const uint8_t kNoteOff = 0x80;
static const uint8_t kNoteOn = 0x90;
static const uint8_t kPolyPressure = 0xA0;
static const uint8_t kControlChange = 0xB0;
static const uint8_t kAllNotesOff = 123;
static const uint8_t kPadColorStatus = 0xB9;
static const uint8_t kButtonLightStatus = 0xB0;

@implementation MPCController {
    id<MPCMessagePlayer> _player;
    id<MPCPanel> _panel;
    id<MPCConnection> _connection;
    MPCLights *_lights;
    MPCBeatClock *_clock;
    MPCLivenessMonitor *_liveness;
    MPCMapping _mappings[MPCControlCount];
    MPCMapping _heldMappings[MPCControlCount];  // what each held control sent when it was pressed
    BOOL _held[MPCControlCount];
}

- (instancetype)initWithConfiguration:(MPCConfiguration)configuration
                               player:(id<MPCMessagePlayer>)player
                                panel:(id<MPCPanel>)panel {
    if ((self = [super init])) {
        _player = player;
        _panel = panel;
        _lights = [[MPCLights alloc] init];
        _clock = [[MPCBeatClock alloc] init];
        _liveness = [[MPCLivenessMonitor alloc] init];
        [self applyConfiguration:configuration];
    }
    return self;
}

- (MPCMode)mode {
    return _connection ? _connection.mode : MPCModeNone;
}

- (void)reportStatus {
    MPCStatus status = MPCStatusNotConnected;
    if (_connection && !_liveness.responding) {
        status = MPCStatusNotResponding;
    } else if (_connection) {
        status = self.mode == MPCModeDefault ? MPCStatusDefault : MPCStatusLowPower;
    }
    [_panel sendStatus:status];
}

- (void)applyConfiguration:(MPCConfiguration)configuration {
    id<MPCConnection> connection = _connection;
    [connection beginGroup];
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        const MPCPadSettings settings = configuration.pads[pad];
        _mappings[pad] = settings.mapping;
        [_lights setHitColor:settings.hitColor forPad:pad];
        if (settings.restColor != [_lights restColorForPad:pad]) {
            [_lights setRestColor:settings.restColor forPad:pad];
        }
    }
    for (NSInteger button = 0; button < MPCButtonCount; button++) {
        const MPCButtonSettings settings = configuration.buttons[button];
        _mappings[MPCPadCount + button] = settings.mapping;
        if (settings.litAtRest != [_lights isLitAtRestForButton:button]) {
            [_lights setLitAtRest:settings.litAtRest forButton:button];
        }
    }
    [connection endGroup];
}

#pragma mark Connection

- (void)connectTo:(id<MPCConnection>)connection {
    if (connection == _connection) return;
    if (_connection) [self endHeldNotes];
    _connection = connection;
    _lights.connection = connection;
    [_liveness reset];
    if (connection) [_lights showAll];
    [self reportStatus];
}

- (void)shutDown {
    [self endHeldNotes];
    [_lights turnAllOff];
}

- (void)elementWasHeardAtTime:(uint64_t)nanoseconds {
    const BOOL wasResponding = _liveness.responding;
    [_liveness heardAtTime:nanoseconds];
    if (wasResponding) return;
    os_log(MPCLog(), "The Element responds again");
    [_lights showAll];
    [self reportStatus];
}

- (void)performChecksAtTime:(uint64_t)nanoseconds {
    [_clock expireAtTime:nanoseconds];
    _lights.tapBlink = _clock.blink;
    if (_connection) [self checkLivenessAtTime:nanoseconds];
}

- (void)checkLivenessAtTime:(uint64_t)nanoseconds {
    const BOOL wasResponding = _liveness.responding;
    [_liveness checkAtTime:nanoseconds];
    if (_liveness.needsReply) [_connection askForReply];
    if (wasResponding && !_liveness.responding) {
        os_log_error(MPCLog(), "The Element does not respond. Unplug it for ten seconds.");
        [self endHeldNotes];
        [self reportStatus];
    }
}

- (void)endHeldNotes {
    for (NSInteger control = 0; control < MPCControlCount; control++) {
        if (!_held[control]) continue;
        _held[control] = NO;
        [self playMapping:_heldMappings[control] value:0];
    }
    [_lights reset];
}

#pragma mark From the Element

- (void)receiveMessageFromElement:(MPCMessage)message {
    const NSInteger control = MPCControlForMessage(message, self.mode);
    const uint8_t kind = message.status & 0xF0;
    if (control == NSNotFound) {
        [_player playMessage:message];  // from another pad bank, for example
    } else if (kind == kPolyPressure) {
        [self changePressure:message.data2 ofControl:control];
    } else if (kind != kNoteOff && message.data2 > 0) {
        [self pressControl:control value:message.data2];
    } else {
        [self releaseControl:control];
    }
}

- (void)pressControl:(NSInteger)control value:(uint8_t)value {
    _held[control] = YES;
    _heldMappings[control] = _mappings[control];
    [self playMapping:_mappings[control] value:value];
    [_lights pressControl:control velocity:value];
    [_panel sendPressed:YES control:control];
}

- (void)releaseControl:(NSInteger)control {
    if (!_held[control]) return;
    _held[control] = NO;
    [self playMapping:_heldMappings[control] value:0];
    [_lights releaseControl:control];
    [_panel sendPressed:NO control:control];
}

- (void)changePressure:(uint8_t)pressure ofControl:(NSInteger)control {
    const MPCMapping mapping = _heldMappings[control];
    if (!_held[control] || mapping.type != MPCOutputNote) return;
    [_player playMessage:MPCMessageMake(kPolyPressure | mapping.channel, mapping.number, pressure)];
}

/// A value of 0 is a release.
- (void)playMapping:(MPCMapping)mapping value:(uint8_t)value {
    switch (mapping.type) {
        case MPCOutputNote:
            [_player playMessage:MPCMessageMake((value > 0 ? kNoteOn : kNoteOff) | mapping.channel, mapping.number, value)];
            break;
        case MPCOutputControlChange:
            [_player playMessage:MPCMessageMake(kControlChange | mapping.channel, mapping.number, value)];
            break;
        case MPCOutputNothing:
            break;
    }
}

#pragma mark From other apps

- (void)receiveMessageFromApp:(MPCMessage)message {
    const uint8_t kind = message.status & 0xF0;
    if (kind == kNoteOn && message.data2 > 0) {
        for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
            const MPCMapping mapping = _mappings[pad];
            if (mapping.type != MPCOutputNote || mapping.number != message.data1) continue;
            [_lights startAppNote:message.data1 velocity:message.data2 onPad:pad];
        }
    } else if (kind == kNoteOn || kind == kNoteOff) {
        [_lights endAppNote:message.data1];
    } else if (kind == kControlChange && message.data1 == kAllNotesOff) {
        [_lights endAllAppNotes];
    } else if (message.status == kPadColorStatus) {
        const NSInteger pad = MPCPadForNote(message.data1);
        if (pad != NSNotFound) [_lights setRestColor:MIN(message.data2, MPCMaximumColor) forPad:pad];
    } else if (message.status == kButtonLightStatus) {
        const NSInteger button = MPCButtonForLightNumber(message.data1);
        if (button != NSNotFound) [_lights setLitAtRest:message.data2 > 0 forButton:button];
    }
}

- (void)receiveClockMessage:(MPCMessage)message atTime:(uint64_t)nanoseconds {
    switch (message.status) {
        case 0xF8:
            [_clock tickAtTime:nanoseconds];
            break;
        case 0xFA:
            [_clock start];
            break;
        case 0xFC:
            [_clock stop];
            break;
        case 0xF2:
            [_clock setSongPosition:message.data1 | message.data2 << 7];
            break;
    }
    _lights.tapBlink = _clock.blink;
}

@end
