#import "MPCProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/// Connects the parts, and keeps looking for the Element.
@interface MPCApplication : NSObject

- (instancetype)initWithConfiguration:(MPCConfiguration)configuration NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (BOOL)start:(NSError **)error;
/// Ends held notes, turns the lights off, then calls `completion` on the main queue.
- (void)stopWithCompletion:(dispatch_block_t)completion;

@end

NS_ASSUME_NONNULL_END
