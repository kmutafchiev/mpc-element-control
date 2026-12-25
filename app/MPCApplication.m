#import "MPCApplication.h"
#import "MPCController.h"
#import "MPCLog.h"
#import "MPCProcessWatcher.h"
#import "MPCUSBConnection.h"
#import "MPCUSBWatcher.h"

static const uint64_t kCheckInterval = NSEC_PER_SEC;
/// After an Element that never said anything failed; plugging it in again ends the wait.
static const uint64_t kUSBRetryDelay = 10 * NSEC_PER_SEC;

static uint64_t Now(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

@interface MPCApplication () <MPCUSBConnectionDelegate, MPCMIDIPortsDelegate, MPCPanelServerDelegate>
@end

@implementation MPCApplication {
    MPCConfiguration _initialConfiguration;
    dispatch_queue_t _queue;  // everything below is used only on this queue once started
    MPCPanelServer *_panelServer;
    MPCMIDIPorts *_ports;
    MPCUSBConnection *_USBConnection;
    MPCController *_controller;
    MPCUSBWatcher *_USBWatcher;
    MPCProcessWatcher *_MIDIServiceWatcher;
    dispatch_source_t _checkTimer;
    uint64_t _nextUSBSearch;
    BOOL _heardOverUSB;
    BOOL _loggedOpenFailure;
}

- (instancetype)initWithConfiguration:(MPCConfiguration)configuration {
    if ((self = [super init])) {
        _initialConfiguration = configuration;
        dispatch_queue_attr_t attributes =
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        _queue = dispatch_queue_create("local.mpc-element-control", attributes);
    }
    return self;
}

- (BOOL)start:(NSError **)error {
    // First, because it fails if another copy is running.
    _panelServer = [[MPCPanelServer alloc] init];
    _panelServer.delegate = self;
    if (![_panelServer startOnQueue:_queue error:error]) return NO;

    _ports = [[MPCMIDIPorts alloc] initWithQueue:_queue error:error];
    if (!_ports) return NO;
    dispatch_sync(_queue, ^{
        self->_controller = [[MPCController alloc] initWithConfiguration:self->_initialConfiguration
                                                                  player:self->_ports
                                                                   panel:self->_panelServer];
        self->_ports.delegate = self;
        [self->_panelServer sendHello];
    });
    os_log(MPCLog(), "Waiting for the MPC Element");

    __weak typeof(self) weakSelf = self;
    _USBWatcher = [[MPCUSBWatcher alloc] initWithQueue:_queue handler:^{ [weakSelf USBElementAppeared]; }];
    _MIDIServiceWatcher = [[MPCProcessWatcher alloc] initWithProcessName:@"MIDIServer" queue:_queue handler:^{
        // Our ports died with it. A fresh start is the reliable way to get new ones; launchd takes care of that.
        os_log_error(MPCLog(), "The MIDI service of macOS ended; restarting");
        exit(EXIT_FAILURE);
    }];
    if (!_MIDIServiceWatcher) os_log_error(MPCLog(), "Cannot watch the MIDI service of macOS");

    _checkTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    dispatch_source_set_timer(_checkTimer, DISPATCH_TIME_NOW, kCheckInterval, kCheckInterval / 5);
    dispatch_source_set_event_handler(_checkTimer, ^{ [weakSelf performChecks]; });
    dispatch_resume(_checkTimer);
    return YES;
}

- (void)stopWithCompletion:(dispatch_block_t)completion {
    dispatch_async(_queue, ^{
        dispatch_source_cancel(self->_checkTimer);
        [self->_controller shutDown];
        id<MPCConnection> connection = [self currentConnection];
        if (connection) {
            [connection performAfterSending:^{ dispatch_async(dispatch_get_main_queue(), completion); }];
        } else {
            dispatch_async(dispatch_get_main_queue(), completion);
        }
    });
}

#pragma mark Finding the Element

- (void)performChecks {
    const uint64_t now = Now();
    [_controller performChecksAtTime:now];
    // Searching takes a few milliseconds, which would delay notes, so it stops once the Element is found. From then on
    // macOS tells us about changes.
    if ([self currentConnection]) return;
    if (now >= _nextUSBSearch) [self openUSBConnection];
    [_ports updateElementConnection];
}

- (void)USBElementAppeared {
    _nextUSBSearch = 0;
    if (!_USBConnection) [self openUSBConnection];
}

- (void)openUSBConnection {
    NSError *error = nil;
    MPCUSBConnection *connection = [MPCUSBConnection connectionWithQueue:_queue error:&error];
    if (!connection) {
        if (error && !_loggedOpenFailure) os_log_error(MPCLog(), "Cannot open USB: %{public}@", error.localizedDescription);
        _loggedOpenFailure = error != nil;
        return;
    }
    _loggedOpenFailure = NO;
    os_log(MPCLog(), "Connected in default mode (USB)");
    connection.delegate = self;
    _USBConnection = connection;
    _heardOverUSB = NO;
    [connection startReading];
    [self updateControllerConnection];
}

- (nullable id<MPCConnection>)currentConnection {
    if (_USBConnection) return _USBConnection;
    return _ports.elementConnected ? _ports : nil;
}

- (void)updateControllerConnection {
    [_controller connectTo:[self currentConnection]];
}

#pragma mark MPCUSBConnectionDelegate

- (void)USBConnection:(MPCUSBConnection *)connection didReceiveMessage:(MPCMessage)message {
    [_controller receiveMessageFromElement:message];
}

- (void)USBConnectionDidHearFromElement:(MPCUSBConnection *)connection {
    _heardOverUSB = YES;
    [_controller elementWasHeardAtTime:Now()];
}

- (void)USBConnectionDidClose:(MPCUSBConnection *)connection {
    if (connection != _USBConnection) return;
    os_log(MPCLog(), "Disconnected (USB)");
    _USBConnection = nil;
    _nextUSBSearch = _heardOverUSB ? 0 : Now() + kUSBRetryDelay;
    [self updateControllerConnection];
}

#pragma mark MPCMIDIPortsDelegate

- (void)MIDIPortsElementDidConnect:(MPCMIDIPorts *)ports {
    os_log(MPCLog(), "Connected in low power mode (MIDI)");
    [self updateControllerConnection];
}

- (void)MIDIPortsElementDidDisconnect:(MPCMIDIPorts *)ports {
    os_log(MPCLog(), "Disconnected (MIDI)");
    [self updateControllerConnection];
}

- (void)MIDIPortsDidHearFromElement:(MPCMIDIPorts *)ports {
    [_controller elementWasHeardAtTime:Now()];
}

- (void)MIDIPorts:(MPCMIDIPorts *)ports didReceiveMessageFromElement:(MPCMessage)message {
    [_controller receiveMessageFromElement:message];
}

- (void)MIDIPorts:(MPCMIDIPorts *)ports didReceiveMessageFromApp:(MPCMessage)message {
    [_controller receiveMessageFromApp:message];
}

- (void)MIDIPorts:(MPCMIDIPorts *)ports didReceiveClockMessage:(MPCMessage)message {
    [_controller receiveClockMessage:message atTime:Now()];
}

#pragma mark MPCPanelServerDelegate

- (void)panelServer:(MPCPanelServer *)server didReceiveConfiguration:(MPCConfiguration)configuration {
    [_controller applyConfiguration:configuration];
}

- (void)panelServerDidReceivePing:(MPCPanelServer *)server {
    [_controller reportStatus];
}

@end
