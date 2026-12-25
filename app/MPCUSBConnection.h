#import <IOUSBHost/IOUSBHost.h>
#import "MPCConnection.h"

NS_ASSUME_NONNULL_BEGIN

@class MPCUSBConnection;

@protocol MPCUSBConnectionDelegate <NSObject>
- (void)USBConnection:(MPCUSBConnection *)connection didReceiveMessage:(MPCMessage)message;
/// Anything at all, including replies to -askForReply.
- (void)USBConnectionDidHearFromElement:(MPCUSBConnection *)connection;
- (void)USBConnectionDidClose:(MPCUSBConnection *)connection;
@end

/// Talks to the Element in default mode, where macOS offers no MIDI port. Use it, and get its callbacks, on one queue.
/// Sending happens in the background, so a slow or stuck Element never holds up that queue.
@interface MPCUSBConnection : NSObject <MPCConnection>

@property (nonatomic, weak, nullable) id<MPCUSBConnectionDelegate> delegate;

/// Opens an Element in default mode. Returns nil without an error if none is connected.
+ (nullable instancetype)connectionWithQueue:(dispatch_queue_t)queue error:(NSError **)error;

- (instancetype)initWithInterface:(IOUSBHostInterface *)interface
                        inputPipe:(nullable IOUSBHostPipe *)inputPipe
                       outputPipe:(IOUSBHostPipe *)outputPipe
                            queue:(dispatch_queue_t)queue NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)startReading;
/// Handles one USB transfer from the Element.
- (void)receiveTransfer:(NSData *)data;

@end

NS_ASSUME_NONNULL_END
