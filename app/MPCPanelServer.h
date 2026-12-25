#import "MPCProtocol.h"

NS_ASSUME_NONNULL_BEGIN

@class MPCPanelServer;

@protocol MPCPanelServerDelegate <NSObject>
- (void)panelServer:(MPCPanelServer *)server didReceiveConfiguration:(MPCConfiguration)configuration;
- (void)panelServerDidReceivePing:(MPCPanelServer *)server;
@end

/// Tells the panel in Live what happens on the Element.
@protocol MPCPanel <NSObject>
- (void)sendStatus:(MPCStatus)status;
- (void)sendPressed:(BOOL)pressed control:(NSInteger)control;
@end

/// Exchanges OSC messages with the Max for Live device over UDP, on this computer only.
///   In (port 9021):  /mpc/ping, and /mpc/cfg with the values described at MPCConfigurationValueCount.
///   Out (port 9022): /mpc/hello, /mpc/status <MPCStatus>, /mpc/press <control> <0|1>.
@interface MPCPanelServer : NSObject <MPCPanel>

@property (nonatomic, weak, nullable) id<MPCPanelServerDelegate> delegate;

/// Delegate methods are called on `queue`. Fails if the port is taken, usually by another copy of the app.
- (BOOL)startOnQueue:(dispatch_queue_t)queue error:(NSError **)error;
- (void)sendHello;
- (void)handlePacket:(NSData *)packet;
+ (NSData *)packetWithAddress:(NSString *)address values:(const int32_t *)values count:(NSUInteger)count;

@end

NS_ASSUME_NONNULL_END
