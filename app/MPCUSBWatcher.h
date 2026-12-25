#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>

NS_ASSUME_NONNULL_BEGIN

/// Describes the MIDI interface of an Element in default mode, for IOKit's matching functions, which release it.
CFMutableDictionaryRef MPCCreateUSBInterfaceMatch(void) CF_RETURNS_RETAINED;

/// Calls `handler` on `queue` whenever an Element in default mode is plugged in.
@interface MPCUSBWatcher : NSObject

- (instancetype)initWithQueue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
