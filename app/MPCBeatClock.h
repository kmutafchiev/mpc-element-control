#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Turns MIDI clock (24 ticks per beat) into a blink: on for the first quarter of each beat.
@interface MPCBeatClock : NSObject

/// 1 or 0 while the clock runs, otherwise -1.
@property (nonatomic, readonly) NSInteger blink;
/// Position within the beat, 0-23.
@property (nonatomic, readonly) NSInteger tick;

- (void)start;
- (void)stop;
- (void)setSongPosition:(NSInteger)sixteenths;
- (void)tickAtTime:(uint64_t)nanoseconds;
/// Stops if the last tick is more than a second old.
- (void)expireAtTime:(uint64_t)nanoseconds;

@end

NS_ASSUME_NONNULL_END
