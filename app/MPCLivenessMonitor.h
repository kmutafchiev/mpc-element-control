#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Notices when a connected Element has stopped answering. It is only asked after a quiet spell, never while it is played.
@interface MPCLivenessMonitor : NSObject

@property (nonatomic, readonly) BOOL responding;
/// Whether to ask the Element for a sign of life now.
@property (nonatomic, readonly) BOOL needsReply;

/// Call for a new connection.
- (void)reset;
- (void)heardAtTime:(uint64_t)nanoseconds;
/// Call about once a second.
- (void)checkAtTime:(uint64_t)nanoseconds;

@end

NS_ASSUME_NONNULL_END
