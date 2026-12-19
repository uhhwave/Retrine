#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

NSString *SGREpisodeTime(double seconds);
NSString *SGREpisodeStatus(double position, double duration);

@interface SGREpisodeCue : NSObject
@property (nonatomic, readonly) double seconds;
@property (nonatomic, readonly) NSString *text;
@end

@interface SGREpisodeTimeline : NSObject
@property (nonatomic, readonly) NSArray<SGREpisodeCue *> *transcript;
@property (nonatomic, readonly) NSArray<SGREpisodeCue *> *chapters;
- (instancetype)initWithData:(NSData *)data;
+ (SGREpisodeCue *)activeIn:(NSArray<SGREpisodeCue *> *)cues position:(double)position;
@end

@interface SGREpisode : NSObject
@property (nonatomic, readonly) NSString *uri;
@property (nonatomic, readonly) SPTPlayerState *live;
@property (nonatomic, readonly) NSArray<NSNumber *> *speeds;
+ (instancetype)current;
- (void)skipForward:(BOOL)forward;
- (void)seek:(SGREpisodeCue *)cue;
- (void)selectSpeed:(NSNumber *)speed;
- (NSURLSessionDataTask *)loadTimeline:(void (^)(SGREpisodeTimeline *))ready;
@end
