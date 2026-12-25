#import "MPCConnection.h"
#import "MPCMIDIPorts.h"
#import "MPCPanelServer.h"

NS_ASSUME_NONNULL_BEGIN

/// The core of the app: turns presses into remapped MIDI, and keeps the lights in step. Does no input or output itself.
@interface MPCController : NSObject

@property (nonatomic, readonly) MPCMode mode;

- (instancetype)initWithConfiguration:(MPCConfiguration)configuration
                               player:(id<MPCMessagePlayer>)player
                                panel:(id<MPCPanel>)panel NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)applyConfiguration:(MPCConfiguration)configuration;

/// Call when the way to the Element changes; nil when it is gone. Held notes end first.
- (void)connectTo:(nullable id<MPCConnection>)connection;
- (void)shutDown;

- (void)receiveMessageFromElement:(MPCMessage)message;
- (void)receiveMessageFromApp:(MPCMessage)message;
- (void)receiveClockMessage:(MPCMessage)message atTime:(uint64_t)nanoseconds;
/// Call whenever anything arrives from the Element.
- (void)elementWasHeardAtTime:(uint64_t)nanoseconds;
/// Call about once a second, to notice a clock that ended without a stop message, or an Element that froze.
- (void)performChecksAtTime:(uint64_t)nanoseconds;
- (void)reportStatus;

@end

NS_ASSUME_NONNULL_END
