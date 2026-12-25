// Unit tests for the classes in app/. Fakes stand in for the Element, other apps and the Live device, so nothing
// here touches USB, CoreMIDI or the network.   Usage: app_test <file with the Live panel's factory configuration>
#import "MPCBeatClock.h"
#import "MPCController.h"
#import "MPCProcessWatcher.h"
#import "MPCUSBConnection.h"

#pragma mark Fakes

static NSString *Text(MPCMessage message) {
    return [NSString stringWithFormat:@"%02X %02X %02X", message.status, message.data1, message.data2];
}

@interface FakeConnection : NSObject <MPCConnection>
@property (nonatomic) MPCMode mode;
@property (nonatomic) NSMutableArray<NSString *> *sent;
@property (nonatomic) NSInteger questions;
@end
@implementation FakeConnection
- (void)sendMessage:(MPCMessage)message { [self.sent addObject:Text(message)]; }
- (void)beginGroup {}
- (void)endGroup {}
- (void)askForReply { self.questions++; }
- (void)performAfterSending:(dispatch_block_t)block { block(); }
@end

@interface FakeWorld : NSObject <MPCMessagePlayer, MPCPanel>
@property (nonatomic) NSMutableArray<NSString *> *played;
@property (nonatomic) NSMutableArray<NSString *> *panel;
@end
@implementation FakeWorld
- (void)playMessage:(MPCMessage)message { [self.played addObject:Text(message)]; }
- (void)sendStatus:(MPCStatus)status { [self.panel addObject:[NSString stringWithFormat:@"status %d", (int)status]]; }
- (void)sendPressed:(BOOL)pressed control:(NSInteger)control {
    [self.panel addObject:[NSString stringWithFormat:@"%@ %d", pressed ? @"press" : @"release", (int)control]];
}
@end

/// Stands in for an IOUSBHostPipe and an IOUSBHostInterface.
@interface FakePipe : NSObject
@property (atomic) BOOL fails;
@property (atomic) NSTimeInterval delay;
@property (nonatomic) BOOL destroyed;
@property (nonatomic) NSMutableArray<NSData *> *transfers;
@end
@implementation FakePipe
- (BOOL)sendIORequestWithData:(NSMutableData *)data bytesTransferred:(NSUInteger *)count
            completionTimeout:(NSTimeInterval)timeout error:(NSError **)error {
    if (self.delay > 0) [NSThread sleepForTimeInterval:self.delay];
    if (self.fails && error) *error = [NSError errorWithDomain:@"test" code:1 userInfo:nil];
    if (!self.fails) [self.transfers addObject:[data copy]];
    return !self.fails;
}
- (void)destroy { self.destroyed = YES; }
@end

@interface FakeDelegate : NSObject <MPCUSBConnectionDelegate, MPCPanelServerDelegate>
@property (nonatomic) NSInteger closes, configurations, pings, heard;
@property (nonatomic) NSMutableArray<NSString *> *received;
@property (nonatomic) MPCConfiguration configuration;
@property (nonatomic) MPCController *controller;
@end
@implementation FakeDelegate
- (void)USBConnection:(MPCUSBConnection *)connection didReceiveMessage:(MPCMessage)message { [self.received addObject:Text(message)]; }
- (void)USBConnectionDidHearFromElement:(MPCUSBConnection *)connection { self.heard++; }
- (void)USBConnectionDidClose:(MPCUSBConnection *)connection { self.closes++; [self.controller connectTo:nil]; }
- (void)panelServer:(MPCPanelServer *)server didReceiveConfiguration:(MPCConfiguration)configuration {
    self.configurations++;
    self.configuration = configuration;
}
- (void)panelServerDidReceivePing:(MPCPanelServer *)server { self.pings++; }
@end

#pragma mark Checking

static int checks, failures;
static const char *testName = "";

static void Check(BOOL passed, int line, NSString *details) {
    checks++;
    if (passed) return;
    failures++;
    printf("FAIL %s, line %d: %s\n", testName, line, details.UTF8String);
}
#define CHECK(condition) Check((condition), __LINE__, @#condition)
static void CheckList(NSArray<NSString *> *actual, NSString *expected, int line) {
    NSString *joined = [actual componentsJoinedByString:@", "];
    Check([joined isEqualToString:expected], line, [NSString stringWithFormat:@"\n  expected: %@\n  actual:   %@", expected, joined]);
}
#define CHECK_LIST(actual, expected) CheckList((actual), (expected), __LINE__)

static int32_t factoryValues[MPCConfigurationValueCount];
static MPCController *controller;
static FakeConnection *element;
static FakeWorld *world;

static void Clear(void) {
    element.sent = [NSMutableArray array];
    world.played = [NSMutableArray array];
    world.panel = [NSMutableArray array];
}
static void Start(const char *name, MPCMode mode) {
    testName = name;
    element = [[FakeConnection alloc] init];
    element.mode = mode;
    world = [[FakeWorld alloc] init];
    controller = [[MPCController alloc] initWithConfiguration:MPCConfigurationFromValues(factoryValues) player:world panel:world];
    [controller connectTo:element];
    Clear();
}
/// Applies the factory configuration with some values replaced: index, value, index, value..., -1.
static void Configure(int index, ...) {
    int32_t values[MPCConfigurationValueCount];
    memcpy(values, factoryValues, sizeof values);
    va_list arguments;
    va_start(arguments, index);
    for (int i = index; i >= 0; i = va_arg(arguments, int)) values[i] = va_arg(arguments, int);
    va_end(arguments);
    [controller applyConfiguration:MPCConfigurationFromValues(values)];
}
static void Hardware(uint8_t status, uint8_t a, uint8_t b) { [controller receiveMessageFromElement:MPCMessageMake(status, a, b)]; }
static void App(uint8_t status, uint8_t a, uint8_t b) { [controller receiveMessageFromApp:MPCMessageMake(status, a, b)]; }
static void Clock(uint8_t status, int times) {
    for (int i = 0; i < times; i++) [controller receiveClockMessage:MPCMessageMake(status, 0, 0) atTime:1000];
}
enum { Pad1 = 37, Pad2 = 36, Pad3 = 42, Pad4 = 82 };
enum { ButtonValues = MPCPadCount * 5 };

#pragma mark Tests

static const uint8_t kDefaultButtons[MPCButtonCount][2] = {{0x90, 53}, {0x90, 39}, {0x90, 40}, {0x90, 67}, {0x90, 9}, {0x90, 11},
    {0x90, 52}, {0xB0, 119}, {0xB0, 114}, {0xB0, 117}, {0xB0, 118}, {0xB0, 113}, {0x90, 121}, {0x90, 120}, {0x90, 119}, {0x90, 117}, {0x90, 118}};
static const uint8_t kLowPowerButtons[MPCButtonCount] = {96, 39, 40, 53, 9, 43, 48, 67, 73, 81, 80, 83, 49, 14, 15, 50, 51};

static void TestMapping(void) {
    Start("factory mapping, default mode", MPCModeDefault);
    for (int pad = 0; pad < MPCPadCount; pad++) {
        const uint8_t note = MPCNoteForPad(pad);
        Clear(); Hardware(0x99, note, 100); Hardware(0x89, note, 0);
        CHECK_LIST(world.played, ([NSString stringWithFormat:@"99 %02X 64, 89 %02X 00", note, note]));
    }
    for (int button = 0; button < MPCButtonCount; button++) {
        const uint8_t status = kDefaultButtons[button][0], number = kDefaultButtons[button][1];
        Clear(); Hardware(status, number, 127); Hardware(status, number, 0);
        CHECK_LIST(world.played, ([NSString stringWithFormat:@"%02X %02X 7F, %02X %02X 00", status, number, status == 0x90 ? 0x80 : 0xB0, number]));
    }
    Start("low power buttons send the same as in default mode", MPCModeLowPower);
    for (int button = 0; button < MPCButtonCount; button++) {
        Clear(); Hardware(0x90, kLowPowerButtons[button], 127);
        CHECK_LIST(world.played, ([NSString stringWithFormat:@"%02X %02X 7F", kDefaultButtons[button][0], kDefaultButtons[button][1]]));
    }
    Start("the app and the Live panel agree on the factory settings", MPCModeDefault);
    const MPCConfiguration ours = MPCFactoryConfiguration(1, MPCHitColorByVelocity, NO), panels = MPCConfigurationFromValues(factoryValues);
    for (int i = 0; i < MPCPadCount; i++) {
        const MPCPadSettings a = ours.pads[i], b = panels.pads[i];
        CHECK(a.restColor == b.restColor && a.hitColor == b.hitColor && a.mapping.type == b.mapping.type && a.mapping.number == b.mapping.number && a.mapping.channel == b.mapping.channel);
    }
    for (int i = 0; i < MPCButtonCount; i++) {
        const MPCButtonSettings a = ours.buttons[i], b = panels.buttons[i];
        CHECK(a.litAtRest == b.litAtRest && a.mapping.type == b.mapping.type && a.mapping.number == b.mapping.number && a.mapping.channel == b.mapping.channel);
    }
    Start("remap to a controller, to nothing, to another channel", MPCModeDefault);
    Configure(2, 2, 3, 20, 4, 3, 5 + 2, 0, -1);
    Hardware(0x99, Pad1, 90); Hardware(0xA9, Pad1, 50); Hardware(0x89, Pad1, 0); Hardware(0x99, Pad2, 90); Hardware(0x89, Pad2, 0);
    CHECK_LIST(world.played, @"B2 14 5A, B2 14 00");
    Start("aftertouch follows the mapping", MPCModeDefault);
    Configure(3, 60, -1); Hardware(0xA9, Pad1, 50); Hardware(0x99, Pad1, 90); Hardware(0xA9, Pad1, 50);
    CHECK_LIST(world.played, @"99 3C 5A, A9 3C 32");
    Start("a release matches its press after a preset change", MPCModeDefault);
    Hardware(0x99, Pad1, 90); Configure(3, 60, -1); Hardware(0x89, Pad1, 0);
    CHECK_LIST(world.played, @"99 25 5A, 89 25 00");
    Start("unknown notes pass through", MPCModeDefault);
    Hardware(0x99, 0x60, 9); Hardware(0x89, 0x60, 0);
    CHECK_LIST(world.played, @"99 60 09, 89 60 00");
    Start("a release without a press is ignored", MPCModeDefault);
    Hardware(0x89, Pad1, 0);
    CHECK_LIST(world.played, @""); CHECK_LIST(element.sent, @"");
    Start("the panel hears about presses", MPCModeDefault);
    Hardware(0x99, Pad4, 9); Hardware(0x89, Pad4, 0); Hardware(0xB0, 119, 127);
    CHECK_LIST(world.panel, @"press 3, release 3, press 23");
}

static void TestLights(void) {
    Start("hit by force and back to rest", MPCModeDefault);
    Hardware(0x99, Pad3, 80); CHECK_LIST(element.sent, @"99 2A 50");
    Clear(); Hardware(0x89, Pad3, 0); CHECK_LIST(element.sent, @"99 2A 00, B9 2A 01, B9 02 01");
    Start("fixed hit colour", MPCModeDefault);
    Configure(1, 56, -1); Hardware(0x99, Pad1, 5); CHECK_LIST(element.sent, @"B9 25 38, B9 00 38");
    Start("button lights, default mode", MPCModeDefault);
    Hardware(0xB0, 119, 127); Hardware(0xB0, 119, 0); CHECK_LIST(element.sent, @"B0 49 01, B0 49 00");
    Start("button lights, low power", MPCModeLowPower);
    Hardware(0x90, 67, 127); Hardware(0x80, 67, 0); CHECK_LIST(element.sent, @"B0 43 01, B0 43 00");
    Start("a button without a light sends nothing", MPCModeDefault);
    Hardware(0x90, 67, 127); CHECK_LIST(element.sent, @"");
    Start("Tap has no light in low power", MPCModeLowPower);
    Hardware(0x90, 96, 127); CHECK_LIST(element.sent, @"");
    Start("only changed colours are sent", MPCModeDefault);
    Configure(-1); CHECK_LIST(element.sent, @""); Configure(5, 63, -1); CHECK_LIST(element.sent, @"B9 24 3F, B9 01 3F");
    Start("a held pad is not recoloured", MPCModeDefault);
    Hardware(0x99, Pad1, 90); Clear(); Configure(0, 63, -1); CHECK_LIST(element.sent, @"");
    Hardware(0x89, Pad1, 0); CHECK_LIST(element.sent, @"99 25 00, B9 25 3F, B9 00 3F");
    Start("everything is shown on connecting", MPCModeDefault);
    [controller connectTo:nil]; Configure(0, 63, -1); CHECK_LIST(element.sent, @""); [controller connectTo:element];
    CHECK(element.sent.count == 2 * MPCPadCount + 8); CHECK_LIST([element.sent subarrayWithRange:NSMakeRange(0, 2)], @"B9 25 3F, B9 00 3F");
}

static void TestOtherApps(void) {
    Start("a note lights its pad", MPCModeDefault);
    App(0x90, Pad1, 100); CHECK_LIST(element.sent, @"99 25 64"); Clear(); App(0x90, Pad1, 0); CHECK_LIST(element.sent, @"99 25 00, B9 25 01, B9 00 01");
    Start("the light ends although the mapping changed", MPCModeDefault);
    App(0x90, Pad1, 100); Configure(3, 99, -1); Clear(); App(0x80, Pad1, 0); CHECK_LIST(element.sent, @"99 25 00, B9 25 01, B9 00 01");
    Start("a held pad stays lit when the note ends", MPCModeDefault);
    Hardware(0x99, Pad1, 90); App(0x90, Pad1, 90); Clear(); App(0x80, Pad1, 0); CHECK_LIST(element.sent, @"");
    Hardware(0x89, Pad1, 0); CHECK(element.sent.count == 3);
    Start("the note's light stays when the pad is released", MPCModeDefault);
    App(0x90, Pad1, 90); Hardware(0x99, Pad1, 90); Clear(); Hardware(0x89, Pad1, 0); CHECK_LIST(element.sent, @"");
    App(0x80, Pad1, 0); CHECK(element.sent.count == 3);
    Start("all notes off", MPCModeDefault);
    App(0x90, Pad1, 90); App(0x90, Pad2, 90); Clear(); App(0xB0, 123, 0); CHECK(element.sent.count == 6);
    Start("set a pad colour", MPCModeDefault);
    App(0xB9, Pad1, 99); CHECK_LIST(element.sent, @"B9 25 3F, B9 00 3F");
    Clear(); App(0xB9, Pad1, 63); CHECK_LIST(element.sent, @"B9 25 3F, B9 00 3F");
    Start("set a button light in low power, by its default-mode number", MPCModeLowPower);
    App(0xB0, 82, 1); CHECK_LIST(element.sent, @"B0 50 01");
}

static void TestTempo(void) {
    Start("Tap is lit for 6 of 24 ticks", MPCModeDefault);
    Clock(0xF8, 48); CHECK_LIST(element.sent, @"B0 35 01, B0 35 00, B0 35 01, B0 35 00");
    Start("start resets the beat", MPCModeDefault);
    Clock(0xF8, 10); Clear(); Clock(0xFA, 1); Clock(0xF8, 1); CHECK_LIST(element.sent, @"B0 35 01");
    Start("stop returns Tap to rest", MPCModeDefault);
    Clock(0xF8, 1); Clear(); Clock(0xFC, 1); CHECK_LIST(element.sent, @"B0 35 00");
    Start("an always-lit Tap blinks, then stays lit", MPCModeDefault);
    Configure(ButtonValues, 1, -1); Clear(); Clock(0xF8, 7); Clock(0xFC, 1); CHECK_LIST(element.sent, @"B0 35 01, B0 35 00, B0 35 01");
    Start("holding Tap wins over the blink", MPCModeDefault);
    Clock(0xF8, 1); Hardware(0x90, 53, 127); Clear(); Clock(0xF8, 6); CHECK_LIST(element.sent, @""); Hardware(0x90, 53, 0); CHECK_LIST(element.sent, @"B0 35 00");
    Start("a clock that just ends", MPCModeDefault);
    Clock(0xF8, 1); Clear(); [controller performChecksAtTime:1000 + NSEC_PER_SEC]; CHECK_LIST(element.sent, @"");
    [controller performChecksAtTime:1001 + NSEC_PER_SEC]; CHECK_LIST(element.sent, @"B0 35 00");
    testName = "song position";
    MPCBeatClock *clock = [[MPCBeatClock alloc] init];
    [clock setSongPosition:3]; CHECK(clock.tick == 18); [clock setSongPosition:128]; CHECK(clock.tick == 0); CHECK(clock.blink == -1);
}

static void TestDisconnecting(void) {
    Start("disconnecting ends held notes", MPCModeDefault);
    Hardware(0x99, Pad1, 90); Hardware(0xB0, 119, 127); App(0x90, Pad2, 90); Clear(); [controller connectTo:nil];
    CHECK_LIST(world.played, @"89 25 00, B0 77 00"); CHECK_LIST(world.panel, @"status 0"); CHECK(controller.mode == MPCModeNone);
    Clear(); [controller connectTo:element]; CHECK_LIST(world.panel, @"status 2"); Clear();
    App(0x80, Pad2, 0); CHECK_LIST(element.sent, @"");
    Start("shutting down ends held notes and turns the lights off", MPCModeDefault);
    Hardware(0x99, Pad1, 90); Clear(); [controller shutDown];
    CHECK_LIST(world.played, @"89 25 00"); CHECK(element.sent.count == 2 * MPCPadCount + 8);
    for (NSString *message in element.sent) CHECK([message hasSuffix:@"00"]);
}

static void TestFrozenElement(void) {
    const uint64_t second = NSEC_PER_SEC;
    Start("a quiet Element is asked for a sign of life", MPCModeDefault);
    for (uint64_t t = 1; t <= 5; t++) [controller performChecksAtTime:t * second];
    CHECK(element.questions == 0);
    [controller performChecksAtTime:6 * second]; CHECK(element.questions == 1);
    [controller elementWasHeardAtTime:6 * second]; [controller performChecksAtTime:7 * second]; CHECK(element.questions == 1);
    CHECK_LIST(world.panel, @""); CHECK_LIST(element.sent, @"");
    Start("it is not asked while it is played", MPCModeDefault);
    for (uint64_t t = 1; t <= 60; t++) { [controller elementWasHeardAtTime:t * second]; [controller performChecksAtTime:t * second + 1]; }
    CHECK(element.questions == 0);
    Start("a frozen Element is reported and held notes end", MPCModeDefault);
    [controller elementWasHeardAtTime:second]; Hardware(0x99, Pad1, 90); Clear();
    for (uint64_t t = 2; t <= 9; t++) [controller performChecksAtTime:t * second];
    CHECK_LIST(world.panel, @"");
    for (uint64_t t = 10; t <= 30; t++) [controller performChecksAtTime:t * second];
    CHECK_LIST(world.panel, @"status 3"); CHECK_LIST(world.played, @"89 25 00"); CHECK(element.questions == 25);
    Clear(); [controller elementWasHeardAtTime:31 * second];
    CHECK_LIST(world.panel, @"status 2"); CHECK(element.sent.count == 2 * MPCPadCount + 8);
    Start("a new connection starts afresh", MPCModeDefault);
    for (uint64_t t = 1; t <= 20; t++) [controller performChecksAtTime:t * second];
    Clear(); [controller connectTo:nil]; [controller connectTo:element]; CHECK_LIST(world.panel, @"status 0, status 2");
    [controller performChecksAtTime:100 * second]; [controller reportStatus]; CHECK([world.panel.lastObject isEqualToString:@"status 2"]);
}

/// Lets everything a USB connection has queued happen.
static void Drain(MPCUSBConnection *usb) {
    __block BOOL done = NO;
    [usb performAfterSending:^{ done = YES; }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done && limit.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    CHECK(done);
}

static void TestUSB(void) {
    testName = "USB";
    FakePipe *pipe = [[FakePipe alloc] init], *interface = [[FakePipe alloc] init];
    pipe.transfers = [NSMutableArray array];
    FakeDelegate *delegate = [[FakeDelegate alloc] init];
    delegate.received = [NSMutableArray array];
    MPCUSBConnection *usb = [[MPCUSBConnection alloc] initWithInterface:(id)interface inputPipe:nil outputPipe:(id)pipe queue:dispatch_get_main_queue()];
    usb.delegate = delegate;
    [usb sendMessage:MPCMessageMake(0xB9, 0x25, 0x38)]; Drain(usb);
    const uint8_t packed[] = {0x1B, 0xB9, 0x25, 0x38};
    CHECK([pipe.transfers.firstObject isEqual:[NSData dataWithBytes:packed length:4]]);
    [pipe.transfers removeAllObjects];
    [usb beginGroup]; [usb beginGroup];
    for (int i = 0; i < 20; i++) [usb sendMessage:MPCMessageMake(0x99, (uint8_t)i, 1)];
    [usb endGroup]; Drain(usb);
    CHECK(pipe.transfers.count == 1 && pipe.transfers[0].length == 64);
    [usb endGroup]; Drain(usb);
    CHECK(pipe.transfers.count == 2 && pipe.transfers[1].length == 16);
    [usb askForReply]; Drain(usb);
    const uint8_t question[] = {0x14, 0xF0, 0x7E, 0x7F, 0x17, 0x06, 0x01, 0xF7};
    CHECK([pipe.transfers.lastObject isEqual:[NSData dataWithBytes:question length:8]]);

    testName = "incoming USB transfers";
    const uint8_t incoming[] = {0x19, 0x99, 0x25, 0x40, 0x09, 0x99, 0x25, 0x40, 0x14, 0xF0, 0x7E, 0x00, 0, 0, 0, 0, 0x1B, 0xB0, 0x77, 0x7F, 0x19};
    [usb receiveTransfer:[NSData dataWithBytes:incoming length:sizeof incoming]];
    CHECK_LIST(delegate.received, @"99 25 40, B0 77 7F"); CHECK(delegate.heard == 1);

    testName = "a stuck USB send does not hold up the caller";
    pipe.delay = 0.3;
    NSDate *start = [NSDate date];
    for (int i = 0; i < 3; i++) [usb sendMessage:MPCMessageMake(0x99, 1, 1)];
    CHECK(-start.timeIntervalSinceNow < 0.1);
    Drain(usb); pipe.delay = 0;

    testName = "a failed USB send disconnects and ends held notes";
    world = [[FakeWorld alloc] init];
    controller = [[MPCController alloc] initWithConfiguration:MPCConfigurationFromValues(factoryValues) player:world panel:world];
    delegate.controller = controller;
    [controller connectTo:usb]; Hardware(0x99, Pad1, 90); Drain(usb); Clear();
    pipe.fails = YES; Hardware(0x99, Pad2, 90); Hardware(0x89, Pad2, 0); Drain(usb); Drain(usb);
    CHECK(delegate.closes == 1 && interface.destroyed && controller.mode == MPCModeNone);
    CHECK_LIST(world.played, @"99 24 5A, 89 24 00, 89 25 00");
    [usb sendMessage:MPCMessageMake(0x99, 1, 1)]; Drain(usb); CHECK(delegate.closes == 1);
}

static void TestProcessWatcher(void) {
    testName = "noticing that a process ends";
    CHECK([[MPCProcessWatcher alloc] initWithProcessName:@"no such process" queue:dispatch_get_main_queue() handler:^{}] == nil);
    CHECK([[MPCProcessWatcher alloc] initWithProcessName:NSProcessInfo.processInfo.processName queue:dispatch_get_main_queue() handler:^{}] != nil);
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/bin/sleep"];
    task.arguments = @[@"30"];
    CHECK([task launchAndReturnError:nil]);
    __block int calls = 0;
    MPCProcessWatcher *watcher =
        [[MPCProcessWatcher alloc] initWithProcessIdentifier:task.processIdentifier queue:dispatch_get_main_queue() handler:^{ calls++; }];
    CHECK(watcher && calls == 0);
    [task terminate];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:3];
    while (calls == 0 && limit.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    CHECK(calls == 1);
}

static void TestMIDIParsing(void) {
    testName = "MIDI stream";
    const uint8_t bytes[] = {0xF0, 0x47, 0x01, 0xF7, 0xC0, 0x05, 0x99, 0x25, 0x40, 0xF8, 0xD0, 0x10, 0xF2, 0x03, 0x00, 0x89, 0x25, 0x00, 0xFE, 0x99, 0x25};
    MIDIPacketList packets;
    MIDIPacketListAdd(&packets, sizeof packets, MIDIPacketListInit(&packets), 0, sizeof bytes, bytes);
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    MPCEnumerateMessages(&packets, ^(MPCMessage message, MIDITimeStamp time) { [found addObject:Text(message)]; });
    CHECK_LIST(found, @"99 25 40, F8 00 00, F2 03 00, 89 25 00");
    testName = "port names";
    CHECK([MPCMIDIPorts isElementPortName:@"MPC Element MPC Public"]);
    CHECK(![MPCMIDIPorts isElementPortName:@"MPC Studio Mk2 MPC Public"]);
    CHECK(![MPCMIDIPorts isElementPortName:@"MPC Element MPC Private"]);
}

static void TestPanelServer(void) {
    MPCPanelServer *server = [[MPCPanelServer alloc] init];
    FakeDelegate *delegate = [[FakeDelegate alloc] init];
    server.delegate = delegate;
    static int32_t values[MPCConfigurationValueCount];
    memcpy(values, factoryValues, sizeof values);
    NSData *(^configuration)(void) = ^{ return [MPCPanelServer packetWithAddress:@"/mpc/cfg" values:values count:MPCConfigurationValueCount]; };

    testName = "configuration message";
    values[0] = 56; values[3] = 61;
    NSData *valid = configuration();
    [server handlePacket:valid];
    CHECK(delegate.configurations == 1 && delegate.configuration.pads[0].restColor == 56 && delegate.configuration.pads[0].mapping.number == 61);
    testName = "values out of range are limited";
    values[0] = 500; values[1] = -9; values[2] = 7; values[3] = -4; values[4] = 99;
    [server handlePacket:configuration()];
    const MPCPadSettings pad = delegate.configuration.pads[0];
    CHECK(pad.restColor == 63 && pad.hitColor == -1 && pad.mapping.type == 2 && pad.mapping.number == 0 && pad.mapping.channel == 15);
    testName = "floating point values";
    NSMutableData *floats = [valid mutableCopy];
    ((uint8_t *)floats.mutableBytes)[13] = 'f';  // the first value, after "/mpc/cfg" and the comma
    const NSUInteger firstValue = valid.length - sizeof values;
    const uint32_t seven = htonl(0x40E00000), notANumber = htonl(0x7FC00000);
    [floats replaceBytesInRange:NSMakeRange(firstValue, 4) withBytes:&seven];
    [server handlePacket:floats]; CHECK(delegate.configurations == 3 && delegate.configuration.pads[0].restColor == 7);
    [floats replaceBytesInRange:NSMakeRange(firstValue, 4) withBytes:&notANumber];
    [server handlePacket:floats]; CHECK(delegate.configurations == 3);
    testName = "ping";
    [server handlePacket:[MPCPanelServer packetWithAddress:@"/mpc/ping" values:values count:0]]; CHECK(delegate.pings == 1);

    testName = "broken messages are ignored";
    [server handlePacket:[MPCPanelServer packetWithAddress:@"/mpc/cfg" values:values count:3]];
    for (NSUInteger length = 0; length < valid.length; length++) [server handlePacket:[valid subdataWithRange:NSMakeRange(0, length)]];
    srandom(1);
    for (int round = 0; round < 20000; round++) {
        uint8_t noise[64];
        const size_t length = (size_t)random() % sizeof noise;
        for (size_t i = 0; i < length; i++) noise[i] = (uint8_t)random();
        if (length > 13 && round % 2) memcpy(noise, "/mpc/cfg\0\0\0\0,", 13);
        [server handlePacket:[NSData dataWithBytes:noise length:length]];
    }
    CHECK(delegate.configurations == 3 && delegate.pings == 1);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        NSData *file = argc > 1 ? [NSData dataWithContentsOfFile:@(argv[1])] : nil;
        NSArray<NSNumber *> *values = file ? [NSJSONSerialization JSONObjectWithData:file options:0 error:nil] : nil;
        if (values.count != MPCConfigurationValueCount) {
            printf("FAIL the panel's configuration has %d values, the app expects %d\n", (int)values.count, MPCConfigurationValueCount);
            return 1;
        }
        for (int i = 0; i < MPCConfigurationValueCount; i++) factoryValues[i] = values[i].intValue;
        TestMapping(); TestLights(); TestOtherApps(); TestTempo(); TestDisconnecting(); TestFrozenElement(); TestUSB(); TestProcessWatcher(); TestMIDIParsing(); TestPanelServer();
        printf("app: %d checks, %d failed\n", checks, failures);
        return failures ? 1 : 0;
    }
}
