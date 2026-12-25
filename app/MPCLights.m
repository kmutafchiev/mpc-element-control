#import "MPCLights.h"

static const NSInteger kNoNote = -1;
static const uint8_t kPadNoteOn = 0x99;
static const uint8_t kPadColorChange = 0xB9;
static const uint8_t kButtonLightChange = 0xB0;
static const useconds_t kPauseBetweenLights = 2000;  // microseconds, when setting all of them

@implementation MPCLights {
    uint8_t _restColors[MPCPadCount];
    int8_t _hitColors[MPCPadCount];
    BOOL _buttonsLitAtRest[MPCButtonCount];
    BOOL _pressed[MPCControlCount];
    NSInteger _appNotes[MPCPadCount];  // the note another app holds on each pad, or kNoNote
}

- (instancetype)init {
    if ((self = [super init])) {
        _tapBlink = -1;
        [self reset];
    }
    return self;
}

#pragma mark Settings

- (void)setRestColor:(uint8_t)color forPad:(NSInteger)pad {
    _restColors[pad] = color;
    if (![self isPadActive:pad]) [self sendColor:color toPad:pad];
}

- (uint8_t)restColorForPad:(NSInteger)pad {
    return _restColors[pad];
}

- (void)setHitColor:(int8_t)color forPad:(NSInteger)pad {
    _hitColors[pad] = color;
}

- (void)setLitAtRest:(BOOL)lit forButton:(NSInteger)button {
    _buttonsLitAtRest[button] = lit;
    if (!_pressed[MPCPadCount + button]) [self showButtonAtRest:button];
}

- (BOOL)isLitAtRestForButton:(NSInteger)button {
    return _buttonsLitAtRest[button];
}

- (void)setTapBlink:(NSInteger)tapBlink {
    if (_tapBlink == tapBlink) return;
    _tapBlink = tapBlink;
    if (!_pressed[MPCPadCount + MPCTapButton]) [self showButtonAtRest:MPCTapButton];
}

#pragma mark Presses

- (void)pressControl:(NSInteger)control velocity:(uint8_t)velocity {
    _pressed[control] = YES;
    if (control < MPCPadCount) {
        [self showHitWithVelocity:velocity onPad:control];
    } else {
        [self setLight:YES ofButton:control - MPCPadCount];
    }
}

- (void)releaseControl:(NSInteger)control {
    _pressed[control] = NO;
    if (control >= MPCPadCount) {
        [self showButtonAtRest:control - MPCPadCount];
    } else if (![self isPadActive:control]) {
        [self showPadAtRest:control];
    }
}

#pragma mark Notes from other apps

- (void)startAppNote:(uint8_t)note velocity:(uint8_t)velocity onPad:(NSInteger)pad {
    _appNotes[pad] = note;
    [self showHitWithVelocity:velocity onPad:pad];
}

- (void)endAppNote:(uint8_t)note {
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        if (_appNotes[pad] == note) [self endAppNoteOnPad:pad];
    }
}

- (void)endAllAppNotes {
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        if (_appNotes[pad] != kNoNote) [self endAppNoteOnPad:pad];
    }
}

- (void)endAppNoteOnPad:(NSInteger)pad {
    _appNotes[pad] = kNoNote;
    if (![self isPadActive:pad]) [self showPadAtRest:pad];
}

#pragma mark Everything at once

- (void)reset {
    for (NSInteger control = 0; control < MPCControlCount; control++) _pressed[control] = NO;
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) _appNotes[pad] = kNoNote;
}

- (void)showAll {
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        [self sendColor:_restColors[pad] toPad:pad];
        usleep(kPauseBetweenLights);
    }
    for (NSInteger button = 0; button < MPCButtonCount; button++) {
        [self showButtonAtRest:button];
        usleep(kPauseBetweenLights);
    }
}

- (void)turnAllOff {
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        [self sendColor:0 toPad:pad];
        usleep(kPauseBetweenLights);
    }
    for (NSInteger button = 0; button < MPCButtonCount; button++) {
        [self setLight:NO ofButton:button];
        usleep(kPauseBetweenLights);
    }
}

#pragma mark Helpers

- (BOOL)isPadActive:(NSInteger)pad {
    return _pressed[pad] || _appNotes[pad] != kNoNote;
}

- (void)showHitWithVelocity:(uint8_t)velocity onPad:(NSInteger)pad {
    if (_hitColors[pad] == MPCHitColorByVelocity) {
        // The Element picks yellow to red by itself.
        [self.connection sendMessage:MPCMessageMake(kPadNoteOn, MPCNoteForPad(pad), velocity)];
    } else {
        [self sendColor:(uint8_t)_hitColors[pad] toPad:pad];
    }
}

- (void)showPadAtRest:(NSInteger)pad {
    id<MPCConnection> connection = self.connection;
    [connection beginGroup];
    [connection sendMessage:MPCMessageMake(kPadNoteOn, MPCNoteForPad(pad), 0)];
    [self sendColor:_restColors[pad] toPad:pad];
    [connection endGroup];
}

- (void)sendColor:(uint8_t)color toPad:(NSInteger)pad {
    // By note and by position. Which of the two the Element needs was never established.
    [self.connection sendMessage:MPCMessageMake(kPadColorChange, MPCNoteForPad(pad), color)];
    [self.connection sendMessage:MPCMessageMake(kPadColorChange, (uint8_t)pad, color)];
}

- (void)showButtonAtRest:(NSInteger)button {
    const BOOL blinking = button == MPCTapButton && _tapBlink >= 0;
    [self setLight:blinking ? _tapBlink != 0 : _buttonsLitAtRest[button] ofButton:button];
}

- (void)setLight:(BOOL)lit ofButton:(NSInteger)button {
    id<MPCConnection> connection = self.connection;
    const uint8_t number = MPCLightNumberForButton(button, connection.mode);
    if (number != 0) [connection sendMessage:MPCMessageMake(kButtonLightChange, number, lit ? 1 : 0)];
}

@end
