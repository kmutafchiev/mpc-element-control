// What the Akai MPC Element sends and understands, and the settings that can be applied to it.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

enum {
    MPCPadCount = 16,
    MPCButtonCount = 17,
    MPCControlCount = MPCPadCount + MPCButtonCount,  // controls are numbered pads first, then buttons
    MPCTapButton = 0,
    MPCMaximumColor = 63,
    MPCHitColorByVelocity = -1,
};

/// How the Element is connected.
typedef NS_ENUM(int32_t, MPCMode) {
    MPCModeNone = 0,
    MPCModeLowPower = 1,  // standard MIDI device
    MPCModeDefault = 2,   // vendor-specific USB device
};

/// What the Live device shows. The values are part of the protocol with it.
typedef NS_ENUM(int32_t, MPCStatus) {
    MPCStatusNotConnected = 0,
    MPCStatusLowPower = 1,
    MPCStatusDefault = 2,
    MPCStatusNotResponding = 3,
};

/// A three-byte MIDI channel message.
typedef struct {
    uint8_t status;
    uint8_t data1;
    uint8_t data2;
} MPCMessage;

typedef NS_ENUM(uint8_t, MPCOutputType) {
    MPCOutputNothing = 0,
    MPCOutputNote = 1,
    MPCOutputControlChange = 2,
};

/// What a control sends to other apps.
typedef struct {
    MPCOutputType type;
    uint8_t number;
    uint8_t channel;  // 0-15
} MPCMapping;

/// Colours are 8 * red + green, each 0-7.
typedef struct {
    uint8_t restColor;
    int8_t hitColor;  // or MPCHitColorByVelocity
    MPCMapping mapping;
} MPCPadSettings;

typedef struct {
    BOOL litAtRest;
    MPCMapping mapping;
} MPCButtonSettings;

typedef struct {
    MPCPadSettings pads[MPCPadCount];
    MPCButtonSettings buttons[MPCButtonCount];
} MPCConfiguration;

/// Five values per pad (rest, hit, type, number, channel) and four per button (lit, type, number, channel).
enum { MPCConfigurationValueCount = MPCPadCount * 5 + MPCButtonCount * 4 };

static inline MPCMessage MPCMessageMake(uint8_t status, uint8_t data1, uint8_t data2) {
    return (MPCMessage){status, data1, data2};
}

/// The Element's own mapping, with the same lights on every pad and button.
MPCConfiguration MPCFactoryConfiguration(uint8_t restColor, int8_t hitColor, BOOL buttonsLit);
/// Out-of-range values are limited. `values` must hold MPCConfigurationValueCount numbers; channels are 1-16.
MPCConfiguration MPCConfigurationFromValues(const int32_t *values);

uint8_t MPCNoteForPad(NSInteger pad);
/// NSNotFound if no pad sends this note.
NSInteger MPCPadForNote(uint8_t note);
/// The control that sent a message, ignoring whether it is a press or a release. NSNotFound if unknown.
NSInteger MPCControlForMessage(MPCMessage message, MPCMode mode);
/// The controller number of a button's light, or 0 if it has none in this mode.
uint8_t MPCLightNumberForButton(NSInteger button, MPCMode mode);
/// Finds a button by its default-mode light number. NSNotFound if there is none.
NSInteger MPCButtonForLightNumber(uint8_t number);

NS_ASSUME_NONNULL_END
