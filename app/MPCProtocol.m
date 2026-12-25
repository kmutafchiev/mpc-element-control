#import "MPCProtocol.h"

static const uint8_t kPadNotes[MPCPadCount] = {37, 36, 42, 82, 40, 38, 46, 44, 48, 47, 45, 43, 49, 55, 51, 53};
static const uint8_t kPadChannel = 9;

typedef struct {
    uint8_t defaultStatus;   // note on or control change, on channel 1
    uint8_t defaultNumber;
    uint8_t lowPowerNote;    // always a note in low power mode
    uint8_t defaultLight;    // 0: no light
    uint8_t lowPowerLight;
} ButtonInfo;

static const ButtonInfo kButtons[MPCButtonCount] = {
    {0x90, 53, 96, 53, 0},     // Tap
    {0x90, 39, 39, 39, 39},    // Full Level
    {0x90, 40, 40, 40, 40},    // 16 Level
    {0x90, 67, 53, 0, 0},      // Undo
    {0x90, 9, 9, 0, 0},        // Erase
    {0x90, 11, 43, 0, 0},      // Note Repeat
    {0x90, 52, 48, 0, 0},      // Main
    {0xB0, 119, 67, 73, 67},   // Rec
    {0xB0, 114, 73, 80, 73},   // Overdub
    {0xB0, 117, 81, 0, 0},     // Stop
    {0xB0, 118, 80, 82, 80},   // Play
    {0xB0, 113, 83, 0, 0},     // Play Start
    {0x90, 121, 49, 0, 0},     // Pad Bank
    {0x90, 120, 14, 0, 0},     // Track Up
    {0x90, 119, 15, 0, 0},     // Track Down
    {0x90, 117, 50, 117, 50},  // Mute Track
    {0x90, 118, 51, 118, 51},  // Solo Track
};

static int32_t Limit(int32_t value, int32_t low, int32_t high) {
    return MAX(low, MIN(high, value));
}

static MPCMapping MappingFromValues(const int32_t *values) {
    return (MPCMapping){
        .type = (MPCOutputType)Limit(values[0], MPCOutputNothing, MPCOutputControlChange),
        .number = (uint8_t)Limit(values[1], 0, 127),
        .channel = (uint8_t)(Limit(values[2], 1, 16) - 1),
    };
}

MPCConfiguration MPCFactoryConfiguration(uint8_t restColor, int8_t hitColor, BOOL buttonsLit) {
    MPCConfiguration configuration;
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        configuration.pads[pad] = (MPCPadSettings){restColor, hitColor, {MPCOutputNote, kPadNotes[pad], kPadChannel}};
    }
    for (NSInteger button = 0; button < MPCButtonCount; button++) {
        const ButtonInfo info = kButtons[button];
        const MPCOutputType type = info.defaultStatus == 0x90 ? MPCOutputNote : MPCOutputControlChange;
        configuration.buttons[button] = (MPCButtonSettings){buttonsLit, {type, info.defaultNumber, 0}};
    }
    return configuration;
}

MPCConfiguration MPCConfigurationFromValues(const int32_t *values) {
    MPCConfiguration configuration;
    for (NSInteger pad = 0; pad < MPCPadCount; pad++, values += 5) {
        configuration.pads[pad] = (MPCPadSettings){
            .restColor = (uint8_t)Limit(values[0], 0, MPCMaximumColor),
            .hitColor = (int8_t)Limit(values[1], MPCHitColorByVelocity, MPCMaximumColor),
            .mapping = MappingFromValues(values + 2),
        };
    }
    for (NSInteger button = 0; button < MPCButtonCount; button++, values += 4) {
        configuration.buttons[button] = (MPCButtonSettings){values[0] != 0, MappingFromValues(values + 1)};
    }
    return configuration;
}

uint8_t MPCNoteForPad(NSInteger pad) {
    return kPadNotes[pad];
}

NSInteger MPCPadForNote(uint8_t note) {
    for (NSInteger pad = 0; pad < MPCPadCount; pad++) {
        if (kPadNotes[pad] == note) return pad;
    }
    return NSNotFound;
}

NSInteger MPCControlForMessage(MPCMessage message, MPCMode mode) {
    uint8_t status = message.status;
    if ((status & 0xF0) == 0x80) status |= 0x10;  // a note off belongs to the same control as its note on
    if (status == (0x90 | kPadChannel) || status == (0xA0 | kPadChannel)) return MPCPadForNote(message.data1);
    for (NSInteger button = 0; button < MPCButtonCount; button++) {
        const ButtonInfo info = kButtons[button];
        const BOOL matches = mode == MPCModeDefault
            ? status == info.defaultStatus && message.data1 == info.defaultNumber
            : status == 0x90 && message.data1 == info.lowPowerNote;
        if (matches) return MPCPadCount + button;
    }
    return NSNotFound;
}

uint8_t MPCLightNumberForButton(NSInteger button, MPCMode mode) {
    return mode == MPCModeDefault ? kButtons[button].defaultLight : kButtons[button].lowPowerLight;
}

NSInteger MPCButtonForLightNumber(uint8_t number) {
    for (NSInteger button = 0; button < MPCButtonCount; button++) {
        if (number != 0 && kButtons[button].defaultLight == number) return button;
    }
    return NSNotFound;
}
