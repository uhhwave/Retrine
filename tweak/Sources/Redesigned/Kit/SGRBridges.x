#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Shared/Player/PlayerVoice.h"
#import "SGRBridges.h"
#import "SGRField.h"
#import "SGRedesign.h"
#import "SGRRestyle.h"
#import "SGRAnimatedCovers.h"

NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"spotifyglass.redesign.nowPlayingArtworkDidChange";
NSNotificationName const SGRNowPlayingArtworkWillResumeNotification = @"spotifyglass.redesign.nowPlayingArtworkWillResume";

static __weak UIImageView *sg_barCover;
static __weak UIView *sg_barView, *sg_barHolder, *sg_playerArtworkHost;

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

@interface SGRBarStill : UIImageView <SGAlbumCoverPresentation>
@end
@implementation SGRBarStill
@end

static __weak SGRBarStill *barStill;
static NSSet *barKeys;

static void syncBarStill(void) {
    UIView *holder = sg_barHolder;
    UIImage *current = SGCurrentArtwork();
    UIImageView *cover = sg_barCover;
    NSString *native = cover.superview == holder && !cover.hidden && cover.alpha > 0 ? SGAlbumCoverDigest(cover.image) : nil;
    if (SGPlayerVoice() || !holder || !current || !barKeys.count || (native && [barKeys containsObject:native]) ||
        SGAlbumCoverStillToken(SGTrackAlbumURI(SGPlayerState().track))) {
        [barStill removeFromSuperview];
        barStill = nil;
        return;
    }
    SGRBarStill *still = barStill;
    if (!still) {
        still = [[SGRBarStill alloc] initWithFrame:holder.bounds];
        SGAlbumCoverMarkOwnedImageView(still);
        still.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        still.contentMode = UIViewContentModeScaleAspectFill;
        still.clipsToBounds = YES;
        still.accessibilityElementsHidden = YES;
        barStill = still;
    }
    if (still.image != current) still.image = current;
    if (holder.subviews.lastObject != still) {
        still.frame = holder.bounds;
        [holder addSubview:still];
    }
}

static void locateBarCover(void) {
    UIView *card = SGRFindByIdentifier(sg_barView, @"SPTNowPlayingBar", &kBarCardKey);
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kBarImageKey);
    sg_barHolder = holder;
    UIImageView *cover = nil;
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class] && ![sub conformsToProtocol:@protocol(SGAlbumCoverPresentation)])
            cover = (UIImageView *)sub;
    }
    if (sg_barCover != cover) {
        UIImageView *old = sg_barCover;
        sg_barCover = cover;
        SGAlbumCoverBindHost(old, nil, nil);
    }
}

static void publishBarArtwork(void) {
    if (!SGPlayingArtworkActive() || SGPlayerVoice()) return;
    locateBarCover();
    SGRefreshPlayingArtwork();
    SGRSetNowPlayingArtwork(sg_barCover.image, nil, SGRArtworkQualityLow);
    syncBarStill();
}

%group SGRBarArtworkHooks
%hook UIImageView
- (void)setImage:(UIImage *)image {
    %orig;
    if (SGFlag(SGRKeyAnimatedCoversEverywhere, NO)) {
        if (NSThread.isMainThread) [SGRExtraCovers() imageChanged:self];
        else dispatch_async(dispatch_get_main_queue(), ^{ [SGRExtraCovers() imageChanged:self]; });
    }
    if (!NSThread.isMainThread) return;
    if (!sg_barCover.superview && sg_barHolder && self.superview == sg_barHolder &&
        ![self conformsToProtocol:@protocol(SGAlbumCoverPresentation)]) locateBarCover();
    if (self == sg_barCover && !SGPlayerVoice()) {
        SGRSetNowPlayingArtwork(self.image, nil, SGRArtworkQualityLow);
        syncBarStill();
    }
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
        // Encore can install or replace the bitmap after the controller lays out the bar.
        BOOL rediscover = uri && sg_barView && ![sg_barCover isDescendantOfView:sg_barView];
        if (rediscover) locateBarCover();
        barKeys = keys;
        SGAlbumCoverBindHost(sg_barCover, uri, album);
        [SGRExtraCovers() barImage:uri ? sg_barCover : nil track:uri album:album keys:keys];
        if ((rediscover || barStill) && SGRCurrentTrackArtwork(NULL)) syncBarStill();
    }, ^(BOOL backgrounded) {
        publishBarArtwork();
        if (backgrounded) [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkWillResumeNotification object:nil];
    });
    [NSNotificationCenter.defaultCenter addObserverForName:SGCurrentArtworkDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        syncBarStill();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRArtworkSceneDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (note.object != artworkWindow().windowScene) return;
        if (!SGRArtworkSceneCanPrepare(artworkWindow())) SGSuspendPlayingArtwork(YES);
        else SGResumePlayingArtwork();
    }];
    %init(SGRBarArtworkHooks);
    SGRequireClasses(@[@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController"]);
}
