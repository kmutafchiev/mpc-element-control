#import <CoreMIDI/CoreMIDI.h>
#import "MPCConnection.h"

NS_ASSUME_NONNULL_BEGIN

@class MPCMIDIPorts;

@protocol MPCMIDIPortsDelegate <NSObject>
/// From the Element in low power mode.
- (void)MIDIPorts:(MPCMIDIPorts *)ports didReceiveMessageFromElement:(MPCMessage)message;
/// Anything at all from the Element, including replies to -askForReply.
- (void)MIDIPortsDidHearFromElement:(MPCMIDIPorts *)ports;
/// From another app, through "MPC Element Control Lights".
- (void)MIDIPorts:(MPCMIDIPorts *)ports didReceiveMessageFromApp:(MPCMessage)message;
/// Clock, start, stop or song position from another app, delivered when it is due.
- (void)MIDIPorts:(MPCMIDIPorts *)ports didReceiveClockMessage:(MPCMessage)message;
- (void)MIDIPortsElementDidConnect:(MPCMIDIPorts *)ports;
- (void)MIDIPortsElementDidDisconnect:(MPCMIDIPorts *)ports;
@end

/// Plays messages to other apps.
@protocol MPCMessagePlayer <NSObject>
- (void)playMessage:(MPCMessage)message;
@end

/// Calls `handler` for each channel, clock and song position message; skips everything else.
void MPCEnumerateMessages(const MIDIPacketList *packets, void (NS_NOESCAPE ^handler)(MPCMessage message, MIDITimeStamp time));

/// The virtual ports other apps see, and the connection to an Element in low power mode.
@interface MPCMIDIPorts : NSObject <MPCConnection, MPCMessagePlayer>

@property (nonatomic, weak, nullable) id<MPCMIDIPortsDelegate> delegate;
@property (nonatomic, readonly, getter=isElementConnected) BOOL elementConnected;

/// Delegate methods are called on `queue`.
- (nullable instancetype)initWithQueue:(dispatch_queue_t)queue error:(NSError **)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Looks for the Element and tells the delegate what changed. Also happens by itself when MIDI devices come or go.
- (void)updateElementConnection;
+ (BOOL)isElementPortName:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
