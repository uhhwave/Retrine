#import "Headers/SPTPlayer.h"

@interface SPTPlayerContext : NSObject
+ (instancetype)contextForURI:(NSURL *)uri;
+ (instancetype)contextWithTracks:(NSArray *)tracks;
@property (nonatomic, strong) NSURL *URI;
@end
@interface SPTPlayerTrack (SGTrackPlayback)
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid;
@end
@interface SPTSkipToTrack : NSObject
- (instancetype)initWithTrackURI:(NSURL *)uri;
- (instancetype)initWithTrackIndex:(NSNumber *)index;
@property (nonatomic, copy) NSString *trackUid;
@end
@interface SPTPlayOptions : NSObject
@property (nonatomic, copy) SPTPlayerOptionOverrides *playerOptionsOverride;
@property (nonatomic, copy) SPTSkipToTrack *skipTo;
@property (nonatomic, copy) NSNumber *seekTo;
@end
@protocol SGPlaybackCommand <NSObject>
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue;
@end
@protocol SGContextPlayer <SPTPlayer>
- (id<SGPlaybackCommand>)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options;
@end

static inline SPTPlayerContext *SGTrackContext(NSArray<SPTPlayerTrack *> *tracks, NSURL *page) {
    Class cls = NSClassFromString(@"SPTPlayerContext");
    if (![cls respondsToSelector:@selector(contextWithTracks:)] || ![cls instancesRespondToSelector:@selector(setURI:)]) return nil;
    SPTPlayerContext *context = [cls contextWithTracks:tracks];
    context.URI = page;
    return context;
}

static inline SPTPlayOptions *SGTrackPlayOptions(NSURL *selected, NSNumber *index, BOOL shuffle) {
    Class skip = NSClassFromString(@"SPTSkipToTrack");
    SPTPlayerOptionOverrides *overrides = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
    SPTPlayOptions *options = [NSClassFromString(@"SPTPlayOptions") new];
    if (![skip instancesRespondToSelector:index ? @selector(initWithTrackIndex:) : @selector(initWithTrackURI:)] ||
        ![overrides respondsToSelector:@selector(setShufflingContext:)] ||
        ![options respondsToSelector:@selector(setPlayerOptionsOverride:)] ||
        ![options respondsToSelector:@selector(setSkipTo:)] || ![options respondsToSelector:@selector(skipTo)]) return nil;
    overrides.shufflingContext = @(shuffle);
    options.playerOptionsOverride = overrides;
    options.skipTo = index ? [[skip alloc] initWithTrackIndex:index] : [[skip alloc] initWithTrackURI:selected];
    return options.skipTo ? options : nil;
}
