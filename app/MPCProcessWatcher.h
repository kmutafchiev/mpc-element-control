#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Calls `handler` once, on `queue`, when a process of the current user ends.
@interface MPCProcessWatcher : NSObject

/// Nil if no such process is running.
- (nullable instancetype)initWithProcessName:(NSString *)name
                                       queue:(dispatch_queue_t)queue
                                     handler:(dispatch_block_t)handler;
- (instancetype)initWithProcessIdentifier:(pid_t)identifier
                                    queue:(dispatch_queue_t)queue
                                  handler:(dispatch_block_t)handler NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
