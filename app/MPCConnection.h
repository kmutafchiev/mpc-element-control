#import "MPCProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/// A way to send messages to the Element.
@protocol MPCConnection <NSObject>
@property (nonatomic, readonly) MPCMode mode;
- (void)sendMessage:(MPCMessage)message;
/// Messages between these calls may be sent together. Calls can be nested.
- (void)beginGroup;
- (void)endGroup;
/// Makes a working Element send something back.
- (void)askForReply;
/// Calls `block` once everything sent so far is on its way, or cannot be sent.
- (void)performAfterSending:(dispatch_block_t)block;
@end

NS_ASSUME_NONNULL_END
