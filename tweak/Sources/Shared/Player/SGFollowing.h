#import <Foundation/Foundation.h>

@interface SGMoment : NSObject
@property (nonatomic, copy) NSString *context, *track, *title, *nextTrack, *nextTitle;
@property (nonatomic) double position, duration;
@property (nonatomic) BOOL playing, shuffled, fromContext;
@end

@interface SGFollowing : NSObject
@property (nonatomic) BOOL inOrder;
- (void)went:(SGMoment *)before to:(SGMoment *)after at:(double)now;
- (double)settledAt:(double)now;
@end

BOOL SGWasSettled(SGMoment *moment, double settled);
BOOL SGIsStrayTap(SGMoment *after, BOOL oneSong, NSString *feature);
NSDictionary *SGAlbumPlacesLeft(NSDictionary *places, NSString *account, SGMoment *at, double unixNow);
NSDictionary *SGAlbumPlaceIn(NSDictionary *places, NSString *account, NSString *album, double unixNow);
NSString *SGPlaceTime(double seconds);
