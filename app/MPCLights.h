#import "MPCConnection.h"

NS_ASSUME_NONNULL_BEGIN

/// Decides which lights are on, from what is pressed, what other apps ask for, and the resting colours.
@interface MPCLights : NSObject

/// Where light messages go. Nil while the Element is not connected.
@property (nonatomic, weak, nullable) id<MPCConnection> connection;
/// While other apps send tempo: whether Tap is lit (0 or 1). -1 leaves Tap at rest.
@property (nonatomic) NSInteger tapBlink;

// Setting a resting light always sends it, unless the control is in use: that repairs a light that is out of step.
- (void)setRestColor:(uint8_t)color forPad:(NSInteger)pad;
- (uint8_t)restColorForPad:(NSInteger)pad;
- (void)setHitColor:(int8_t)color forPad:(NSInteger)pad;
- (void)setLitAtRest:(BOOL)lit forButton:(NSInteger)button;
- (BOOL)isLitAtRestForButton:(NSInteger)button;

/// For any control, numbered as in MPCProtocol.h.
- (void)pressControl:(NSInteger)control velocity:(uint8_t)velocity;
- (void)releaseControl:(NSInteger)control;

/// Another app lights a pad until it ends the same note, whatever the pad is mapped to by then.
- (void)startAppNote:(uint8_t)note velocity:(uint8_t)velocity onPad:(NSInteger)pad;
- (void)endAppNote:(uint8_t)note;
- (void)endAllAppNotes;

/// Forgets what is pressed or lit by other apps, without sending anything.
- (void)reset;
- (void)showAll;
- (void)turnAllOff;

@end

NS_ASSUME_NONNULL_END
