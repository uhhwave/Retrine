#import "PartySync.h"

#define SGKeyPartyNickname @"spotifyglass.party.nickname"
extern NSNotificationName const SGPartyDidChange;

@interface SGPartyClient : NSObject
@property (nonatomic, readonly) BOOL active, connected, host, needsNormalSpeedGuidance;
@property (nonatomic, readonly) NSString *roomCode, *errorCode;
@property (nonatomic, readonly) NSUInteger maxMembers;
@property (nonatomic, readonly) NSArray<NSDictionary *> *members;
@property (nonatomic, readonly) NSDictionary *playback;
@property (nonatomic, readonly) SGPartyStatusBadge badge;
@property (nonatomic, readonly) NSNumber *rttMs, *driftMs;
+ (instancetype)shared;
- (void)startWithNickname:(NSString *)nickname code:(NSString *)code limit:(NSUInteger)limit;
- (void)resetSpeed;
- (void)leave;
@end
