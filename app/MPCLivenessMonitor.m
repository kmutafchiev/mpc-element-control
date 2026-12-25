#import "MPCLivenessMonitor.h"

static const uint64_t kQuietTime = 5 * NSEC_PER_SEC;
static const uint64_t kTimeToAnswer = 4 * NSEC_PER_SEC;

@implementation MPCLivenessMonitor {
    BOOL _started;
    uint64_t _lastHeard;
}

- (instancetype)init {
    if ((self = [super init])) {
        [self reset];
    }
    return self;
}

- (void)reset {
    _started = NO;
    _responding = YES;
    _needsReply = NO;
}

- (void)heardAtTime:(uint64_t)nanoseconds {
    _started = YES;
    _lastHeard = nanoseconds;
    _responding = YES;
    _needsReply = NO;
}

- (void)checkAtTime:(uint64_t)nanoseconds {
    if (!_started) {
        _started = YES;
        _lastHeard = nanoseconds;
    }
    const uint64_t quiet = nanoseconds - _lastHeard;
    _needsReply = quiet >= kQuietTime;
    if (quiet >= kQuietTime + kTimeToAnswer) _responding = NO;
}

@end
