#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "SGRBridges.h"
#import "SGRField.h"
#import "SGRedesign.h"
#import "SGRRestyle.h"
#import "SGRAnimatedCovers.h"

NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"spotifyglass.redesign.nowPlayingArtworkDidChange";
NSNotificationName const SGRNowPlayingArtworkWillResumeNotification = @"spotifyglass.redesign.nowPlayingArtworkWillResume";

static __weak UIImageView *sg_barCover;
static __weak UIView *sg_barView, *sg_playerArtworkHost;

void SGRSetNowPlayingArtworkHost(UIView *host) {
    sg_playerArtworkHost = host;
}

static UIWindow *artworkWindow(void) {
    return sg_playerArtworkHost.window ?: sg_barView.window;
}

NSString *SGRTrackArtworkSource(SPTPlayerTrack *track, NSURL **url) {
    return SGPlayingArtworkSource(track, url);
}

void SGRSetNowPlayingArtwork(UIImage *image, NSString *trackURI, SGRArtworkQuality quality) {
    SGOfferPlayingArtwork(image, trackURI, (SGArtworkQuality)quality);
}

void SGRSetNowPlayingVerifiedArtwork(UIImage *image, NSString *trackURI, NSURL *sourceURL, SGRArtworkQuality quality) {
    SGOfferVerifiedArtwork(image, trackURI, sourceURL, (SGArtworkQuality)quality);
}

UIImage *SGRNowPlayingArtwork(NSString **trackURI, NSString **identity) {
    return SGDisplayedArtwork(trackURI, identity);
}

static char kBarCardKey, kBarImageKey;

static void publishBarArtwork(void) {
    if (!SGPlayingArtworkActive()) return;
    UIView *card = SGRFindByIdentifier(sg_barView, @"SPTNowPlayingBar", &kBarCardKey);
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kBarImageKey);
    UIImageView *cover = nil;
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) cover = (UIImageView *)sub;
    }
    if (sg_barCover != cover) {
        UIImageView *old = sg_barCover;
        sg_barCover = cover;
        SGAlbumCoverBindHost(old, nil, nil);
    }
    SGRefreshPlayingArtwork();
    SGRSetNowPlayingArtwork(cover.image, nil, SGRArtworkQualityLow);
}

%group SGRBarArtworkHooks
%hook UIImageView
- (void)setImage:(UIImage *)image {
    %orig;
    if (SGFlag(SGRKeyAnimatedCoversEverywhere, NO)) {
        if (NSThread.isMainThread) [SGRExtraCovers() imageChanged:self];
        else dispatch_async(dispatch_get_main_queue(), ^{ [SGRExtraCovers() imageChanged:self]; });
    }
    if (NSThread.isMainThread && self == sg_barCover) SGRSetNowPlayingArtwork(self.image, nil, SGRArtworkQualityLow);
}
%end
%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    sg_barView = ((UIViewController *)self).viewIfLoaded;
    publishBarArtwork();
}
%end
%end

#pragma mark - the player's open and close

BOOL SGRPlayerIsTransitioning(void) {
    return SGPlayerTransitionEnds() > 0;
}

@interface SGRTransitionObservation : NSObject
@property (nonatomic, strong) NSArray *tokens;
@end

@implementation SGRTransitionObservation
- (void)dealloc {
    for (id token in self.tokens) [NSNotificationCenter.defaultCenter removeObserver:token];
}
@end

static char kTransitionKey;

void SGRObservePlayerTransition(id owner, void (^changed)(id owner)) {
    if (!owner || !changed) return;
    __weak id weakOwner = owner;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSNotificationName name in @[SGPlayerTransitionNotification, SGPlayerTransitionEndedNotification]) {
        [tokens addObject:[center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            id strongOwner = weakOwner;
            if (strongOwner) changed(strongOwner);
        }]];
    }
    SGRTransitionObservation *observation = [SGRTransitionObservation new];
    observation.tokens = tokens;
    NSMutableArray *kept = objc_getAssociatedObject(owner, &kTransitionKey);
    if (!kept) {
        kept = [NSMutableArray array];
        objc_setAssociatedObject(owner, &kTransitionKey, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [kept addObject:observation];
}

%ctor {
    if (!SGRedesignedUI()) return;
    SGInstallPlayingArtworkHosts(^BOOL{
        return SGRArtworkSceneCanPrepare(artworkWindow());
    }, ^(NSString *uri, NSString *album, NSSet *keys) {
        SGAlbumCoverBindHost(sg_barCover, uri, album);
        [SGRExtraCovers() barImage:uri ? sg_barCover : nil track:uri album:album keys:keys];
    }, ^(BOOL backgrounded) {
        publishBarArtwork();
        if (backgrounded) [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkWillResumeNotification object:nil];
    });
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtworkSceneDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (note.object != artworkWindow().windowScene) return;
        if (!SGRArtworkSceneCanPrepare(artworkWindow())) SGSuspendPlayingArtwork(YES);
        else SGResumePlayingArtwork();
    }];
    %init(SGRBarArtworkHooks);
    SGRequireClasses(@[@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController"]);
}
