#import "MPCBeatClock.h"

static const NSInteger kTicksPerBeat = 24;
static const NSInteger kTicksPerSixteenth = 6;
static const NSInteger kLitTicks = 6;

@implementation MPCBeatClock {
    uint64_t _lastTickTime;
}

- (instancetype)init {
    if ((self = [super init])) {
        _blink = -1;
    }
    return self;
}

- (void)start {
    _tick = 0;  // the next tick is the downbeat
}

- (void)stop {
    _blink = -1;
}

- (void)setSongPosition:(NSInteger)sixteenths {
    _tick = sixteenths * kTicksPerSixteenth % kTicksPerBeat;
}

- (void)tickAtTime:(uint64_t)nanoseconds {
    _lastTickTime = nanoseconds;
    _blink = _tick < kLitTicks ? 1 : 0;
    _tick = (_tick + 1) % kTicksPerBeat;
}

- (void)expireAtTime:(uint64_t)nanoseconds {
    if (_blink >= 0 && nanoseconds > _lastTickTime + NSEC_PER_SEC) [self stop];
}

@end
