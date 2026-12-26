#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGViewTree.h"
#import "../harness-fail.h"

static char kReachKey;
NSUInteger vp_barRailCreatedCount = 0;
NSUInteger vp_silenceTrackCount = 0;
NSUInteger vp_railInvalidatedCount = 0;
BOOL vp_reduceMotion = NO;
BOOL vp_deferLayout = NO;
NSUInteger vp_animateCount = 0;
UIView *vp_lastDeferredView = nil;
static BOOL vp_offMainUIKitAccess = NO;
char kBarKey;
extern void vp_scrubLook(UISlider *slider, BOOL on);

@interface SGRBarRail : UIView
@property (nonatomic, weak) UIView *host;
@end
@implementation SGRBarRail
- (void)markChoruses {}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) vp_barRailCreatedCount++;
    return self;
}
@end

@interface SGRShadowPlate : UIView
@property (nonatomic) CGFloat cornerRadius;
@end
@implementation SGRShadowPlate @end
@interface VPFakeImageProxy : UIView @end
@implementation VPFakeImageProxy @end
@interface SGRPlayerCoverCDView : UIView
- (void)placeBehindSleeve:(UIView *)sleeve inSlot:(CGRect)slot;
@end
@implementation SGRPlayerCoverCDView
- (void)placeBehindSleeve:(UIView *)sleeve inSlot:(CGRect)slot {}
@end
@interface SGRPageGeometry : NSObject
@property (nonatomic, weak) UIView *cover;
@property (nonatomic) CGRect localRect;
@end
@implementation SGRPageGeometry @end
@interface SGRArtworkLease : NSObject
@property (nonatomic, weak) UIView *originalCover;
@property (nonatomic, weak) UICollectionView *pager;
@end
@implementation SGRArtworkLease @end

@interface _TtC20NowPlaying_ModesImpl19DurationElementUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl19DurationElementUnit @end
@interface _TtCO17NowPlaying_ECMKit11ProgressBar6Slider : UISlider @end
@implementation _TtCO17NowPlaying_ECMKit11ProgressBar6Slider
- (CGRect)thumbRectForBounds:(CGRect)bounds trackRect:(CGRect)track value:(float)value {
    return CGRectMake(value * (bounds.size.width - 48), CGRectGetMidY(bounds) - 24, 48, 48);
}
@end
@interface _TtCO17NowPlaying_ECMKit11ProgressBar9AudioView : UIView @end
@implementation _TtCO17NowPlaying_ECMKit11ProgressBar9AudioView @end
@interface SPTEncoreLabel : UIView @end
@implementation SPTEncoreLabel @end
@interface PlaybackControlsElementsUnit : UIViewController @end
@implementation PlaybackControlsElementsUnit @end

static UITraitCollection *idiomTraits(UIUserInterfaceIdiom idiom) {
    return [UITraitCollection traitCollectionWithTraits:^(id<UIMutableTraits> traits) {
        traits.userInterfaceIdiom = idiom;
        traits.displayScale = 3;
    }];
}
static UITraitCollection *phoneTraits(void) { return idiomTraits(UIUserInterfaceIdiomPhone); }
@interface VPWindow : UIView @end
@implementation VPWindow
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(47, 0, 34, 0); }
- (UITraitCollection *)traitCollection { return phoneTraits(); }
@end
static UIView *vp_screen;
static BOOL vp_onScreen;

@interface VPPhoneView : UIView
@property (nonatomic) BOOL forcePadIdiom;
@end
@implementation VPPhoneView
- (UITraitCollection *)traitCollection {
    return self.forcePadIdiom ? idiomTraits(UIUserInterfaceIdiomPad) : phoneTraits();
}
@end

@interface _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView : VPPhoneView @end
@implementation _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView @end
@interface _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl : VPPhoneView @end
@implementation _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl @end
@interface _TtC28NowPlaying_ContentLayersImpl39VideoFirstPlaceholderCellImplementation : VPPhoneView @end
@implementation _TtC28NowPlaying_ContentLayersImpl39VideoFirstPlaceholderCellImplementation @end
@interface _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl : VPPhoneView @end
@implementation _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl @end
@interface _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation : VPPhoneView @end
@implementation _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation @end
@interface SPTVideoSurfaceImpl : VPPhoneView
@property (nonatomic) BOOL isAttached;
- (void)setAttachedSilently:(BOOL)attached;
@end
@implementation SPTVideoSurfaceImpl
- (void)setAttachedSilently:(BOOL)attached { _isAttached = attached; }
- (UIView *)superview {
    if (!NSThread.isMainThread) vp_offMainUIKitAccess = YES;
    return [super superview];
}
@end
@interface _TtC28NowPlaying_ContentLayersImpl24HorizontalVideoViewModel : NSObject
- (void)videoSurfaceDidAttachVideo:(id)surface;
- (void)videoSurfaceDidDetachVideo:(id)surface;
@end
@implementation _TtC28NowPlaying_ContentLayersImpl24HorizontalVideoViewModel
- (void)videoSurfaceDidAttachVideo:(id)surface {}
- (void)videoSurfaceDidDetachVideo:(id)surface {}
@end
@interface _TtC22NowPlaying_ElementsKit14VideoElementUI : NSObject
- (void)videoSurfaceDidAttachVideo:(id)surface;
- (void)videoSurfaceDidDetachVideo:(id)surface;
@end
@implementation _TtC22NowPlaying_ElementsKit14VideoElementUI
- (void)videoSurfaceDidAttachVideo:(id)surface {}
- (void)videoSurfaceDidDetachVideo:(id)surface {}
@end

UIView *SGRFindByIdentifier(UIView *view, NSString *identifier, const void *key) {
    if ([view.accessibilityIdentifier isEqual:identifier]) return view;
    for (UIView *child in view.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, key);
        if (found) return found;
    }
    return nil;
}

static BOOL vp_previewShown = NO;
NSArray<CALayer *> *SGRPlayerPreviewLayers(UIView *column, BOOL *showing) {
    *showing = vp_previewShown;
    return @[];
}

static BOOL SGRPlayerVolumeOn(void) { return YES; }
static BOOL vp_twoColumns = NO;
BOOL SGRPlayerTwoColumns(void) { return vp_twoColumns; }
static void SGRPlayerPaintCover(UIView *stack) {}
static BOOL SGRPlayerPlaceVolume(UIView *stack, UIView *controls, UIView *row, CGFloat margin, BOOL rhythm) { return YES; }
void SGRPlayerLowerRow(UIView *row);
CGFloat SGRPlayerLiveRowBottomIn(UIView *view);
void SGRPlayerStackWithoutVolume(UIView *player, BOOL without);
CGRect SGRPlayerNormalCover(UIView *host, UIView *tilt, CGFloat maxSide);
void SGRPlayerEmptyStripIn(UIView *host);
BOOL vp_testCoverCellIsNil(UIView *tilt);
CGRect SGRPlayerOpeningCoverIn(UIView *host);
@interface VPScopedSPTVideoSurfaceImplView : SPTVideoSurfaceImpl @end
@implementation VPScopedSPTVideoSurfaceImplView @end
static __weak SPTVideoSurfaceImpl *vp_nativeSurface;
BOOL SGRPlayerNativeVideoShowing(void) { return vp_nativeSurface.isAttached; }
void vp_reportPaused(BOOL paused);
void vp_reportTrack(NSString *uri, BOOL paused);
void vp_shrinkEnabled(BOOL enabled);
void vp_hold(BOOL held);
NSString *vp_glyph(void);
dispatch_block_t vp_tap(void);
#define SGLog(...) ((void)0)

#import "vp-margins.inc"
#import "vp-safe.inc"

@interface UIView (VPLayoutWindow)
- (UIWindow *)vpLayoutWindow;
@end
@implementation UIView (VPLayoutWindow)
- (UIWindow *)vpLayoutWindow { return vp_onScreen ? (UIWindow *)vp_screen : self.window; }
@end

static NSMutableArray<dispatch_block_t> *vp_queue;
static void vp_schedule(dispatch_queue_t q, dispatch_block_t block) {
    if (vp_queue) {
        @synchronized(vp_queue) { [vp_queue addObject:[block copy]]; }
    } else dispatch_async(q, block);
}
static void drainQueue(void) {
    for (int i = 0; i < 6; i++) {
        NSArray *batch = nil;
        @synchronized(vp_queue) {
            if (!vp_queue.count) break;
            batch = vp_queue.copy;
            [vp_queue removeAllObjects];
        }
        for (dispatch_block_t b in batch) b();
    }
}

#define dispatch_async vp_schedule
#define window vpLayoutWindow
#import "vp-footer.inc"
#import "vp-footer-hooks.m"
#undef window
#undef dispatch_async

static UIView *arrangedRow(UIStackView *stack, UIView *row, CGFloat height) {
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row.heightAnchor constraintEqualToConstant:height].active = YES;
    [stack addArrangedSubview:row];
    return row;
}

int main(void) {
    @autoreleasepool {
      @try {
        vp_queue = [NSMutableArray new];
        CGSize size = CGSizeMake(390, 844);
        vp_screen = [[VPWindow alloc] initWithFrame:(CGRect){CGPointZero, size}];
        VPPhoneView *player = [[VPPhoneView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        [vp_screen addSubview:player];

        UIView *audioPage = [[_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl alloc] initWithFrame:player.bounds];
        [player insertSubview:audioPage atIndex:0];
        UIView *audioColumn = [[UIView alloc] initWithFrame:CGRectMake(24, 103, 342, 342)];
        UIView *audioTilt = [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc]
                              initWithFrame:CGRectMake(15.5, 0, 311, 311)];
        UIView *audioCover = [[UIView alloc] initWithFrame:audioTilt.bounds];
        [audioTilt addSubview:audioCover];
        [audioColumn addSubview:audioTilt];
        [audioPage addSubview:audioColumn];

        // 1. Placeholder cover cell for video-capable podcast in audio mode.
        _TtC28NowPlaying_ContentLayersImpl39VideoFirstPlaceholderCellImplementation *placeholderCell =
            [[_TtC28NowPlaying_ContentLayersImpl39VideoFirstPlaceholderCellImplementation alloc] initWithFrame:player.bounds];
        [player addSubview:placeholderCell];
        // Spotify shrinks the tilt for the empty caption strip.
        CGFloat normalSide = size.width - 6 * 8;
        UIView *column = [[UIView alloc] initWithFrame:CGRectMake(24, 140, normalSide, normalSide)];
        [placeholderCell addSubview:column];
        _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView *tilt =
            [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc] initWithFrame:CGRectMake((normalSide - 240) / 2, 0, 240, 240)];
        UIView *cover = [[UIView alloc] initWithFrame:tilt.bounds];
        cover.layer.cornerRadius = 3;
        cover.clipsToBounds = NO;
        VPFakeImageProxy *portraitProxy = [[VPFakeImageProxy alloc] initWithFrame:cover.bounds];
        UIView *encoreImage = [[UIView alloc] initWithFrame:portraitProxy.bounds];
        encoreImage.accessibilityIdentifier = @"Encore.ImageView";
        UIView *encoreBitmap = [[UIView alloc] initWithFrame:encoreImage.bounds];
        [encoreImage addSubview:encoreBitmap];
        [portraitProxy addSubview:encoreImage];
        [cover addSubview:portraitProxy];
        [tilt addSubview:cover];
        [column addSubview:tilt];

        // Native bottom pin changes between audio and video without moving the player itself.
        UIStackView *stack = [UIStackView new];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [player addSubview:stack];
        NSLayoutConstraint *bottomPin = [stack.bottomAnchor constraintEqualToAnchor:player.bottomAnchor constant:-61];
        [NSLayoutConstraint activateConstraints:@[
            [stack.leadingAnchor constraintEqualToAnchor:player.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:player.trailingAnchor],
            bottomPin,
        ]];
        arrangedRow(stack, [UIView new], 36); // floating strip
        UIView *info = arrangedRow(stack, [UIView new], 64);
        UIView *artist = [[UIView alloc] initWithFrame:CGRectMake(12, 40, 200, 18)];
        artist.accessibilityIdentifier = @"now-playing-subtitle-label";
        [info addSubview:artist];
        _TtC20NowPlaying_ModesImpl19DurationElementUnit *durationUnit = [_TtC20NowPlaying_ModesImpl19DurationElementUnit new];
        durationUnit.view = [VPPhoneView new];
        arrangedRow(stack, durationUnit.view, 40);
        PlaybackControlsElementsUnit *controls = [PlaybackControlsElementsUnit new];
        arrangedRow(stack, controls.view, 88);
        UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake((size.width - 64) / 2, 12, 64, 64)];
        play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
        [controls.view addSubview:play];
        UIView *footer = arrangedRow(stack, [VPPhoneView new], 44);

        [player layoutIfNeeded];
        vp_onScreen = YES;

        // Audio phase: footer lays out BEFORE chaptered podcast slider mounts.
        SGRPlayerEmptyStripIn(player);
        SGRPlayerLowerRow(footer);
        drainQueue();

        // A3: Duration host retains a standard SPTNowPlayingSliderV2 inside a HIDDEN wrapper while mounting the visible
        // ProgressBar.AudioScrubberView.Slider with ProgressBar.AudioView chapter segments.
        UIView *hiddenWrapper = [[UIView alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 16)];
        hiddenWrapper.hidden = YES;
        _TtCO17NowPlaying_ECMKit11ProgressBar6Slider *hiddenStandard =
            [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:hiddenWrapper.bounds];
        hiddenStandard.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
        [hiddenWrapper addSubview:hiddenStandard];
        [durationUnit.view addSubview:hiddenWrapper];

        _TtCO17NowPlaying_ECMKit11ProgressBar6Slider *chapterSlider =
            [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 16)];
        chapterSlider.accessibilityIdentifier = @"ProgressBar.AudioScrubberView.Slider";
        _TtCO17NowPlaying_ECMKit11ProgressBar9AudioView *chapterSegmentA =
            [[_TtCO17NowPlaying_ECMKit11ProgressBar9AudioView alloc] initWithFrame:CGRectMake(0, 4, 150, 7)];
        _TtCO17NowPlaying_ECMKit11ProgressBar9AudioView *chapterSegmentB =
            [[_TtCO17NowPlaying_ECMKit11ProgressBar9AudioView alloc] initWithFrame:CGRectMake(154, 4, 173, 7)];
        [chapterSlider addSubview:chapterSegmentA];
        [chapterSlider addSubview:chapterSegmentB];
        [durationUnit.view addSubview:chapterSlider];

        // Spotify 9.2.2 PassThroughStackView time row under the chapter slider:
        // [now-playing-time-take-label, UIView wrapper -> now-playing-segment-title-label, now-playing-time-remaning-label].
        UIStackView *timeRow = [[UIStackView alloc] initWithFrame:CGRectMake(24, 24, size.width - 48, 16)];
        timeRow.axis = UILayoutConstraintAxisHorizontal;
        SPTEncoreLabel *takeLabel = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(0, 0, 32, 16)];
        takeLabel.accessibilityIdentifier = @"now-playing-time-take-label";
        UIView *segmentWrapper = [[UIView alloc] initWithFrame:CGRectMake(48, 0, size.width - 144, 16)];
        SPTEncoreLabel *segmentTitle = [[SPTEncoreLabel alloc] initWithFrame:segmentWrapper.bounds];
        segmentTitle.accessibilityIdentifier = @"now-playing-segment-title-label";
        [segmentWrapper addSubview:segmentTitle];
        SPTEncoreLabel *remainingLabel = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(size.width - 80, 0, 32, 16)];
        remainingLabel.accessibilityIdentifier = @"now-playing-time-remaning-label";
        [timeRow addArrangedSubview:takeLabel];
        [timeRow addArrangedSubview:segmentWrapper];
        [timeRow addArrangedSubview:remainingLabel];
        [durationUnit.view addSubview:timeRow];

        [durationUnit viewDidLayoutSubviews];
        drainQueue();

        // Issue #156: podcast chapter title between the playback times keeps the same vertical drop at rest,
        // during/after chapter-slider scrubbing, and when a replacement title lays out without a unit layout pass.
        HARNESS_CHECK(fabs(takeLabel.transform.ty - 7.3) <= 0.01);
        HARNESS_CHECK(fabs(remainingLabel.transform.ty - takeLabel.transform.ty) <= 0.01);
        HARNESS_CHECK(fabs(segmentTitle.transform.ty - takeLabel.transform.ty) <= 0.01);
        HARNESS_CHECK(CGAffineTransformIsIdentity(segmentWrapper.transform));

        vp_scrubLook(chapterSlider, YES);
        CGRect track = [chapterSlider trackRectForBounds:chapterSlider.bounds];
        CGRect thumb = [chapterSlider thumbRectForBounds:chapterSlider.bounds trackRect:track value:chapterSlider.value];
        CGFloat bottom = CGRectGetMaxY([chapterSlider convertRect:CGRectUnion(track, thumb) toView:durationUnit.view]);
        for (UIView *label in @[takeLabel, remainingLabel, segmentTitle])
            HARNESS_CHECK(CGRectGetMinY([label convertRect:label.bounds toView:durationUnit.view]) >= bottom);
        CGFloat scrubDrop = takeLabel.transform.ty;
        HARNESS_CHECK(fabs(remainingLabel.transform.ty - takeLabel.transform.ty) <= 0.01);
        HARNESS_CHECK(fabs(segmentTitle.transform.ty - takeLabel.transform.ty) <= 0.01);

        vp_scrubLook(chapterSlider, NO);
        HARNESS_CHECK(fabs(takeLabel.transform.ty - 7.3) <= 0.01);
        HARNESS_CHECK(fabs(remainingLabel.transform.ty - takeLabel.transform.ty) <= 0.01);
        HARNESS_CHECK(fabs(segmentTitle.transform.ty - takeLabel.transform.ty) <= 0.01);

        [segmentTitle removeFromSuperview];
        SPTEncoreLabel *lateSegmentTitle = [[SPTEncoreLabel alloc] initWithFrame:segmentWrapper.bounds];
        lateSegmentTitle.accessibilityIdentifier = @"now-playing-segment-title-label";
        [segmentWrapper addSubview:lateSegmentTitle];
        [lateSegmentTitle layoutSubviews];
        HARNESS_CHECK(fabs(lateSegmentTitle.transform.ty - takeLabel.transform.ty) <= 0.01);

        // Reduce Motion: scrubbing keeps all three labels at 7.3 pt without triggering redundant transform animations.
        vp_reduceMotion = YES;
        NSUInteger animBeforeReduceMotion = vp_animateCount;
        vp_scrubLook(chapterSlider, YES);
        vp_scrubLook(chapterSlider, NO);
        HARNESS_CHECK(vp_animateCount == animBeforeReduceMotion);
        HARNESS_CHECK(fabs(takeLabel.transform.ty - 7.3) <= 0.01);
        HARNESS_CHECK(fabs(remainingLabel.transform.ty - 7.3) <= 0.01);
        HARNESS_CHECK(fabs(lateSegmentTitle.transform.ty - 7.3) <= 0.01);
        vp_reduceMotion = NO;

        // Deferred layout: scrub end clears scrub state while deferring label transform writes to duration host layout.
        vp_scrubLook(chapterSlider, YES);
        HARNESS_CHECK(fabs(lateSegmentTitle.transform.ty - scrubDrop) <= 0.01);
        vp_deferLayout = YES;
        vp_lastDeferredView = nil;
        NSUInteger animBeforeDeferred = vp_animateCount;
        vp_scrubLook(chapterSlider, NO);
        HARNESS_CHECK(vp_animateCount == animBeforeDeferred);
        HARNESS_CHECK(vp_lastDeferredView == durationUnit.view);
        HARNESS_CHECK(fabs(lateSegmentTitle.transform.ty - scrubDrop) <= 0.01);
        vp_deferLayout = NO;
        [durationUnit viewDidLayoutSubviews];
        HARNESS_CHECK(fabs(takeLabel.transform.ty - 7.3) <= 0.01);
        HARNESS_CHECK(fabs(remainingLabel.transform.ty - 7.3) <= 0.01);
        HARNESS_CHECK(fabs(lateSegmentTitle.transform.ty - 7.3) <= 0.01);

        // Verify chaptered podcast rhythm settled from ProgressBar.AudioScrubberView.Slider.
        CGFloat artistBottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        CGFloat barMid = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        CGFloat playMid = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        CGFloat rowMid = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        HARNESS_CHECK(fabs((barMid - artistBottom) - 37) <= 0.5);
        HARNESS_CHECK(fabs((playMid - barMid) - 90) <= 0.5);
        HARNESS_CHECK(fabs((rowMid - playMid) - 142) <= 0.5);

        // Verify NO SGRBarRail masking on chaptered podcast slider, chapter divisions remain visible & scrubbable.
        HARNESS_CHECK(vp_barRailCreatedCount == 0);
        HARNESS_CHECK(vp_silenceTrackCount == 0);
        HARNESS_CHECK(objc_getAssociatedObject(chapterSlider, &kBarKey) == nil);
        HARNESS_CHECK(!chapterSegmentA.hidden && chapterSegmentA.alpha == 1 && chapterSegmentA.superview == chapterSlider);
        HARNESS_CHECK(!chapterSegmentB.hidden && chapterSegmentB.alpha == 1 && chapterSegmentB.superview == chapterSlider);
        HARNESS_CHECK(chapterSlider.userInteractionEnabled);

        // Sanity contrast + R1/A3-4: standard SPTNowPlayingSliderV2 gets SGRBarRail and keeps it mounted across
        // lyrics fadeControls (duration host alpha = 0 -> durationLaidOut -> alpha = 1 without another layout).
        _TtC20NowPlaying_ModesImpl19DurationElementUnit *musicDuration = [_TtC20NowPlaying_ModesImpl19DurationElementUnit new];
        musicDuration.view = [[VPPhoneView alloc] initWithFrame:CGRectMake(0, 0, size.width, 40)];
        _TtCO17NowPlaying_ECMKit11ProgressBar6Slider *musicSlider =
            [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:CGRectMake(24, 8, size.width - 48, 16)];
        musicSlider.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
        [musicDuration.view addSubview:musicSlider];
        [musicDuration viewDidLayoutSubviews];
        SGRBarRail *mountedRail = objc_getAssociatedObject(musicSlider, &kBarKey);
        HARNESS_CHECK(vp_barRailCreatedCount == 1 && vp_silenceTrackCount == 2);
        HARNESS_CHECK(mountedRail != nil && mountedRail.host == musicDuration.view && mountedRail.superview == musicSlider);
        NSUInteger invalidationsBeforeFade = vp_railInvalidatedCount;
        musicDuration.view.alpha = 0;
        [musicDuration viewDidLayoutSubviews];
        HARNESS_CHECK(mountedRail.host == musicDuration.view);
        HARNESS_CHECK(vp_railInvalidatedCount == invalidationsBeforeFade);
        musicDuration.view.alpha = 1;
        // Without another durationLaidOut, the rail must remain mounted on the duration host and slider.
        HARNESS_CHECK(mountedRail.host == musicDuration.view && mountedRail.superview == musicSlider);
        HARNESS_CHECK(objc_getAssociatedObject(musicSlider, &kBarKey) == mountedRail);

        // Verify VideoFirstPlaceholderCellImplementation gets SGRPlayerNormalCover square when strip is empty,
        // while coverCellOf remains nil (not globally broadened).
        HARNESS_CHECK(vp_testCoverCellIsNil(tilt));
        CGRect normal = SGRPlayerNormalCover(player, tilt, normalSide);
        HARNESS_CHECK(!CGRectIsNull(normal));
        HARNESS_CHECK(fabs(normal.size.width - normalSide) < 0.5 && fabs(normal.size.height - normalSide) < 0.5);
        HARNESS_CHECK(fabs(normal.origin.y - (47 + 33)) < 0.5);
        [tilt setNeedsLayout];
        [tilt layoutIfNeeded];
        HARNESS_CHECK(fabs(cover.bounds.size.width - normalSide) < 0.5 && fabs(cover.bounds.size.height - normalSide) < 0.5);
        CGRect coverInPlayer = [cover convertRect:cover.bounds toView:player];
        CGFloat audioPlay = CGRectGetMidY([play convertRect:play.bounds toView:vp_screen]);
        CGFloat audioFooter = CGRectGetMidY([footer convertRect:footer.bounds toView:vp_screen]);
        HARNESS_CHECK(fabs(CGRectGetMinY(coverInPlayer) - (47 + 33)) < 0.5);

        // Verify HorizontalVideoCellImpl and VerticalVideoCellImplementation stay excluded from placeholder cover geometry.
        for (Class excludedClass in @[_TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl.class,
                                      _TtC28NowPlaying_ContentLayersImpl31VerticalVideoCellImplementation.class]) {
            UIView *vidCell = [[excludedClass alloc] initWithFrame:player.bounds];
            UIView *vidCol = [[UIView alloc] initWithFrame:CGRectMake(24, 140, normalSide, normalSide)];
            _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView *vidTilt =
                [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc] initWithFrame:CGRectMake((normalSide - 240) / 2, 0, 240, 240)];
            UIView *vidCover = [[UIView alloc] initWithFrame:vidTilt.bounds];
            [vidTilt addSubview:vidCover];
            [vidCol addSubview:vidTilt];
            [vidCell addSubview:vidCol];
            [player insertSubview:vidCell atIndex:0];
            HARNESS_CHECK(CGRectIsNull(SGRPlayerNormalCover(player, vidTilt, normalSide)));
            [vidTilt setNeedsLayout];
            [vidTilt layoutIfNeeded];
            HARNESS_CHECK(fabs(vidCover.bounds.size.width - 240) < 0.5 && fabs(vidCover.bounds.size.height - 240) < 0.5);
            [vidCell removeFromSuperview];
        }

        // A7 + A7-5: Portrait -> landscape transition on the SAME VideoFirstPlaceholderCellImplementation tilt view
        // retires placeholder shadow plate, corner/clip overrides, and any portrait-sized imageProxyClass child EVEN
        // when Spotify's landscape layout already resized cover.bounds, WITHOUT clobbering cover.transform, unrelated
        // non-proxy children, or a proxy child Spotify already resized.
        BOOL hasPlateInPortrait = NO;
        for (UIView *sub in tilt.subviews) if ([sub isKindOfClass:SGRShadowPlate.class]) hasPlateInPortrait = YES;
        HARNESS_CHECK(hasPlateInPortrait && fabs(cover.layer.cornerRadius - 12) < 0.1 && cover.clipsToBounds);
        HARNESS_CHECK(fabs(portraitProxy.frame.size.width - normalSide) < 0.5 && fabs(encoreBitmap.frame.size.width - normalSide) < 0.5);
        // Simulate Spotify's landscape layout resizing cover.bounds to 240x240 first while leaving portraitProxy at
        // normalSide x normalSide, alongside an already-updated proxy, an unowned non-proxy child, and a transform.
        cover.bounds = CGRectMake(0, 0, 240, 240);
        VPFakeImageProxy *updatedProxy = [[VPFakeImageProxy alloc] initWithFrame:CGRectMake(5, 5, 100, 100)];
        [cover addSubview:updatedProxy];
        UIView *unownedBadge = [[UIView alloc] initWithFrame:CGRectMake(14, 18, 80, 40)];
        [cover addSubview:unownedBadge];
        CGAffineTransform nativeLandscapeTransform = CGAffineTransformMakeScale(0.85, 0.85);
        cover.transform = nativeLandscapeTransform;
        placeholderCell.frame = CGRectMake(0, 0, size.height, size.width);
        [tilt setNeedsLayout];
        [tilt layoutIfNeeded];
        HARNESS_CHECK(CGRectIsNull(SGRPlayerNormalCover(player, tilt, normalSide)));
        BOOL hasPlateInLandscape = NO;
        for (UIView *sub in tilt.subviews) if ([sub isKindOfClass:SGRShadowPlate.class]) hasPlateInLandscape = YES;
        HARNESS_CHECK(!hasPlateInLandscape);
        HARNESS_CHECK(fabs(cover.bounds.size.width - 240) < 0.5 && fabs(cover.bounds.size.height - 240) < 0.5);
        HARNESS_CHECK(fabs(cover.center.x - 120) < 0.5 && fabs(cover.center.y - 120) < 0.5);
        HARNESS_CHECK(fabs(cover.layer.cornerRadius - 3) < 0.1 && !cover.clipsToBounds);
        HARNESS_CHECK(CGRectEqualToRect(portraitProxy.frame, cover.bounds));
        HARNESS_CHECK(CGRectEqualToRect(encoreImage.frame, portraitProxy.bounds));
        HARNESS_CHECK(CGRectEqualToRect(encoreBitmap.frame, encoreImage.bounds));
        HARNESS_CHECK(CGRectEqualToRect(updatedProxy.frame, CGRectMake(5, 5, 100, 100)));
        HARNESS_CHECK(CGAffineTransformEqualToTransform(cover.transform, nativeLandscapeTransform));
        HARNESS_CHECK(CGRectEqualToRect(unownedBadge.frame, CGRectMake(14, 18, 80, 40)));
        [updatedProxy removeFromSuperview];
        [unownedBadge removeFromSuperview];
        cover.transform = CGAffineTransformIdentity;
        // Restore portrait for subsequent audio->video->audio phase.
        placeholderCell.frame = player.bounds;
        [tilt setNeedsLayout];
        [tilt layoutIfNeeded];
        HARNESS_CHECK(fabs(cover.bounds.size.width - normalSide) < 0.5 && fabs(cover.bounds.size.height - normalSide) < 0.5);

        // A7 negative checks: fresh iPad and two-column VideoFirstPlaceholderCellImplementation stay completely untouched.
        for (int mode = 0; mode < 2; mode++) {
            vp_twoColumns = (mode == 1);
            _TtC28NowPlaying_ContentLayersImpl39VideoFirstPlaceholderCellImplementation *negCell =
                [[_TtC28NowPlaying_ContentLayersImpl39VideoFirstPlaceholderCellImplementation alloc] initWithFrame:player.bounds];
            negCell.forcePadIdiom = (mode == 0);
            UIView *negCol = [[UIView alloc] initWithFrame:CGRectMake(24, 140, normalSide, normalSide)];
            _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView *negTilt =
                [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc] initWithFrame:CGRectMake((normalSide - 240) / 2, 0, 240, 240)];
            UIView *negCover = [[UIView alloc] initWithFrame:negTilt.bounds];
            negCover.layer.cornerRadius = 5;
            negCover.clipsToBounds = NO;
            [negTilt addSubview:negCover];
            [negCol addSubview:negTilt];
            [negCell addSubview:negCol];
            [player insertSubview:negCell atIndex:0];
            HARNESS_CHECK(CGRectIsNull(SGRPlayerNormalCover(player, negTilt, normalSide)));
            [negTilt setNeedsLayout];
            [negTilt layoutIfNeeded];
            BOOL negHasPlate = NO;
            for (UIView *sub in negTilt.subviews) if ([sub isKindOfClass:SGRShadowPlate.class]) negHasPlate = YES;
            HARNESS_CHECK(!negHasPlate);
            HARNESS_CHECK(fabs(negCover.bounds.size.width - 240) < 0.5 && fabs(negCover.bounds.size.height - 240) < 0.5);
            HARNESS_CHECK(fabs(negCover.layer.cornerRadius - 5) < 0.1 && !negCover.clipsToBounds);
            [negCell removeFromSuperview];
        }
        vp_twoColumns = NO;

        // A1 + A5: Late video surface attach & detach WITHOUT calling SGRPlayerLowerRow manually.
        [audioTilt setNeedsLayout];
        [audioTilt layoutIfNeeded];
        CGRect rendered = [audioCover convertRect:audioCover.bounds toView:vp_screen];
        HARNESS_CHECK(CGRectEqualToRect(rendered, CGRectMake(24, 80, 342, 342)));
        vp_reportPaused(YES);
        HARNESS_CHECK(fabs(audioCover.frame.size.width - 249.66) < 0.01 && audioCover.alpha == 1);
        audioCover.transform = CGAffineTransformIdentity;
        vp_reportPaused(YES);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001);
        vp_shrinkEnabled(NO);
        HARNESS_CHECK(audioCover.transform.a == 1 && audioCover.alpha == 1);
        vp_reduceMotion = YES;
        vp_reportPaused(YES);
        HARNESS_CHECK(audioCover.transform.a == 1 && audioCover.alpha == 1);
        vp_shrinkEnabled(YES);
        [audioTilt setNeedsLayout];
        [audioTilt layoutIfNeeded];
        HARNESS_CHECK(audioCover.transform.a == 1 && audioCover.alpha == 0.75);
        vp_reduceMotion = NO;
        [audioTilt setNeedsLayout];
        [audioTilt layoutIfNeeded];
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001 && audioCover.alpha == 1);
        vp_shrinkEnabled(NO);
        vp_shrinkEnabled(YES);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001);
        vp_tap();
        HARNESS_CHECK(audioCover.transform.a == 1);
        vp_reportPaused(NO);
        dispatch_block_t rejected = vp_tap();
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001);
        [audioTilt setNeedsLayout];
        [audioTilt layoutIfNeeded];
        vp_reportPaused(NO);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001);
        rejected();
        HARNESS_CHECK(audioCover.transform.a == 1);
        dispatch_block_t first = vp_tap();
        vp_tap();
        vp_reportPaused(NO);
        vp_reportPaused(YES);
        first();
        HARNESS_CHECK(audioCover.transform.a == 1);
        vp_reportPaused(NO);
        vp_reportPaused(YES);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001);
        vp_tap();
        vp_reportTrack(@"B", YES);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001);
        vp_hold(YES);
        vp_reportPaused(NO);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001 && [vp_glyph() isEqual:@"play.fill"]);
        vp_reduceMotion = YES;
        vp_reportPaused(NO);
        HARNESS_CHECK(audioCover.transform.a == 1 && audioCover.alpha == 0.75);
        vp_reduceMotion = NO;
        vp_reportPaused(NO);
        vp_hold(NO);
        HARNESS_CHECK(audioCover.transform.a == 1 && audioCover.alpha == 1 && [vp_glyph() isEqual:@"pause.fill"]);
        dispatch_block_t stale = vp_tap();
        vp_hold(YES);
        vp_reportPaused(NO);
        stale();
        vp_reportPaused(YES);
        vp_hold(NO);
        HARNESS_CHECK(fabs(audioCover.transform.a - 0.73) < 0.001 && [vp_glyph() isEqual:@"play.fill"]);
        vp_reportPaused(NO);
        HARNESS_CHECK(CGRectEqualToRect([audioCover convertRect:audioCover.bounds toView:vp_screen], rendered));
        CGFloat audioCenter = CGRectGetMidY(rendered);
        vp_previewShown = YES;
        [audioTilt setNeedsLayout];
        [audioTilt layoutIfNeeded];
        HARNESS_CHECK(audioCover.bounds.size.width == 311);
        [audioPage removeFromSuperview];
        vp_previewShown = NO;
        [tilt setNeedsLayout];
        [tilt layoutIfNeeded];
        [placeholderCell removeFromSuperview];
        bottomPin.constant = -4;
        [player layoutIfNeeded];
        SGRPlayerLowerRow(footer);
        drainQueue();
        HARNESS_CHECK(fabs(CGRectGetMidY([footer convertRect:footer.bounds toView:vp_screen]) - audioFooter) <= 0.5);
        UIView *videoLayer = [[UIView alloc] initWithFrame:CGRectMake(0, 95, size.width, size.width * 9 / 16)];
        UIView *pager = [[UIView alloc] initWithFrame:videoLayer.bounds];
        pager.clipsToBounds = YES;
        [videoLayer addSubview:pager];
        _TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl *videoCell =
            [[_TtC28NowPlaying_ContentLayersImpl23HorizontalVideoCellImpl alloc] initWithFrame:pager.bounds];
        [pager addSubview:videoCell];
        SPTVideoSurfaceImpl *surface = [[VPScopedSPTVideoSurfaceImplView alloc] initWithFrame:videoCell.bounds];
        vp_nativeSurface = surface;
        surface.isAttached = NO;
        [videoCell addSubview:surface];
        [player insertSubview:videoLayer atIndex:0];
        // Late attach on mounted surface triggers hook automatically.
        HARNESS_CHECK(!CGRectIsNull(SGRPlayerOpeningCoverIn(player)));
        UIControl *videoControl = [[UIControl alloc] initWithFrame:CGRectMake(0, videoLayer.bounds.size.height - 44, 44, 44)];
        [videoLayer addSubview:videoControl];
        SGRPlayerLowerRow(footer);
        drainQueue();
        surface.isAttached = YES;
        drainQueue();
        HARNESS_CHECK(CGRectIsNull(SGRPlayerOpeningCoverIn(player)));
        HARNESS_CHECK(fabs(CGRectGetMidY([surface convertRect:surface.bounds toView:vp_screen]) - audioCenter) <= 0.5);
        CGRect inlineFrame = [surface convertRect:surface.bounds toView:vp_screen];
        HARNESS_CHECK(CGRectEqualToRect(inlineFrame, [pager convertRect:pager.bounds toView:vp_screen]));
        SGRPlayerLowerRow(footer);
        drainQueue();
        HARNESS_CHECK(CGRectEqualToRect(inlineFrame, [surface convertRect:surface.bounds toView:vp_screen]));
        HARNESS_CHECK([vp_screen hitTest:CGPointMake(22, CGRectGetMaxY(inlineFrame) - 22) withEvent:nil] == videoControl);
        HARNESS_CHECK(fabs(CGRectGetMidY([play convertRect:play.bounds toView:vp_screen]) - audioPlay) <= 0.5);
        HARNESS_CHECK(fabs(CGRectGetMidY([footer convertRect:footer.bounds toView:vp_screen]) - audioFooter) <= 0.5);
        videoLayer.center = CGPointMake(videoLayer.center.x, videoLayer.center.y + 19);
        drainQueue();
        HARNESS_CHECK(fabs(CGRectGetMidY([surface convertRect:surface.bounds toView:vp_screen]) - audioCenter) <= 0.5);
        bottomPin.constant = -61;
        [player layoutIfNeeded];
        [videoCell layoutSubviews];
        drainQueue();
        CGFloat videoBottom = CGRectGetMaxY([surface convertRect:surface.bounds toView:player]);
        CGFloat stackTop = CGRectGetMinY([stack convertRect:stack.bounds toView:player]);
        HARNESS_CHECK(stackTop >= videoBottom - 0.5);
        HARNESS_CHECK(CGAffineTransformIsIdentity(stack.transform) && CGAffineTransformIsIdentity(surface.transform));

        // A1 + A5 detach: detaching surface while RETAINING visible HorizontalVideoCellImpl pager cell restores full
        // audio rhythm automatically (no manual SGRPlayerLowerRow call).
        surface.isAttached = NO;
        drainQueue();
        HARNESS_CHECK(CGAffineTransformIsIdentity(videoLayer.transform));
        HARNESS_CHECK(fabs(CGRectGetMidY([play convertRect:play.bounds toView:vp_screen]) - audioPlay) <= 0.5);
        HARNESS_CHECK(fabs(CGRectGetMidY([footer convertRect:footer.bounds toView:vp_screen]) - audioFooter) <= 0.5);
        artistBottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        barMid = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        playMid = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        rowMid = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        HARNESS_CHECK(fabs((barMid - artistBottom) - 37) <= 0.5);
        HARNESS_CHECK(fabs((playMid - barMid) - 90) <= 0.5);
        HARNESS_CHECK(fabs((rowMid - playMid) - 142) <= 0.5);

        // A1-1: Attaching SPTVideoSurfaceImpl while HorizontalVideoCellImpl.alpha == 0 keeps audio rhythm intact;
        // revealing the cell via videoCell.alpha = 1 WITHOUT manual SGRPlayerLowerRow engages the clamp.
        videoCell.alpha = 0;
        surface.isAttached = YES;
        drainQueue();
        artistBottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        barMid = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        playMid = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        rowMid = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        HARNESS_CHECK(fabs((barMid - artistBottom) - 37) <= 0.5);
        HARNESS_CHECK(fabs((playMid - barMid) - 90) <= 0.5);
        HARNESS_CHECK(fabs((rowMid - playMid) - 142) <= 0.5);

        videoCell.alpha = 1;
        drainQueue();
        stackTop = CGRectGetMinY([stack convertRect:stack.bounds toView:player]);
        HARNESS_CHECK(stackTop >= videoBottom - 0.5);

        // Hiding the cell back to alpha = 0 restores audio rhythm automatically.
        videoCell.alpha = 0;
        drainQueue();
        artistBottom = CGRectGetMaxY([artist convertRect:artist.bounds toView:player]);
        barMid = CGRectGetMidY([chapterSlider convertRect:chapterSlider.bounds toView:player]);
        playMid = CGRectGetMidY([play convertRect:play.bounds toView:player]);
        rowMid = CGRectGetMidY([footer convertRect:footer.bounds toView:player]);
        HARNESS_CHECK(fabs((barMid - artistBottom) - 37) <= 0.5);
        HARNESS_CHECK(fabs((playMid - barMid) - 90) <= 0.5);
        HARNESS_CHECK(fabs((rowMid - playMid) - 142) <= 0.5);

        // A1-2: Calling videoSurfaceDidAttachVideo: off the main thread marshals to main without off-main UIKit access.
        videoCell.alpha = 1;
        surface.isAttached = NO;
        drainQueue();
        vp_offMainUIKitAccess = NO;
        [surface setAttachedSilently:YES];
        _TtC28NowPlaying_ContentLayersImpl24HorizontalVideoViewModel *viewModel = [_TtC28NowPlaying_ContentLayersImpl24HorizontalVideoViewModel new];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block BOOL ranOffMain = NO;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            ranOffMain = !NSThread.isMainThread;
            [viewModel videoSurfaceDidAttachVideo:surface];
            dispatch_semaphore_signal(done);
        });
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
        HARNESS_CHECK(ranOffMain);
        HARNESS_CHECK(!vp_offMainUIKitAccess);
        drainQueue();
        stackTop = CGRectGetMinY([stack convertRect:stack.bounds toView:player]);
        HARNESS_CHECK(stackTop >= videoBottom - 0.5);

        // Return to audio cover placeholder and verify cover geometry restores cleanly.
        [videoLayer removeFromSuperview];
        cover.bounds = CGRectMake(0, 0, 240, 240);
        cover.center = CGPointMake(120, 120);
        [player insertSubview:placeholderCell atIndex:0];
        [tilt setNeedsLayout];
        [tilt layoutIfNeeded];
        HARNESS_CHECK(fabs(cover.bounds.size.width - normalSide) < 0.5 && fabs(cover.bounds.size.height - normalSide) < 0.5);
        coverInPlayer = [cover convertRect:cover.bounds toView:player];
        HARNESS_CHECK(fabs(CGRectGetMinY(coverInPlayer) - (47 + 33)) < 0.5);

        UIView *coldPlayer = [[VPPhoneView alloc] initWithFrame:player.bounds];
        [vp_screen addSubview:coldPlayer];
        [coldPlayer addSubview:videoLayer];
        UIStackView *coldStack = [[UIStackView alloc] initWithFrame:CGRectMake(0, 700, size.width, 44)];
        [coldPlayer addSubview:coldStack];
        UIView *coldFooter = arrangedRow(coldStack, [VPPhoneView new], 44);
        [coldPlayer layoutIfNeeded];
        SGRPlayerLowerRow(coldFooter);
        drainQueue();
        HARNESS_CHECK(fabs(CGRectGetMidY([surface convertRect:surface.bounds toView:vp_screen]) - audioCenter) <= 0.5);

        // A low audio footer sets the reference for the next video page even without an ordinary cover cell.
        UIView *audioPlayer = [[VPPhoneView alloc] initWithFrame:player.bounds];
        [vp_screen addSubview:audioPlayer];
        [audioPlayer addSubview:placeholderCell];
        UIStackView *audioStack = [[UIStackView alloc] initWithFrame:CGRectMake(0, 796, size.width, 44)];
        [audioPlayer addSubview:audioStack];
        UIView *audioRow = arrangedRow(audioStack, [VPPhoneView new], 44);
        [audioPlayer layoutIfNeeded];
        SGRPlayerLowerRow(audioRow);
        [placeholderCell removeFromSuperview];
        [audioPlayer addSubview:videoLayer];
        audioStack.frame = CGRectMake(0, 700, size.width, 44);
        SGRPlayerLowerRow(audioRow);
        HARNESS_CHECK(CGRectGetMidY([audioRow convertRect:audioRow.bounds toView:audioPlayer]) == 818);

        vp_onScreen = NO;
        puts("PASS: chaptered video podcast audio->video->audio rhythm, unmasked chapters, placeholder square cover, and short-viewport video clamp");
      } @catch (NSException *exception) {
        HARNESS_FAIL(@"uncaught exception: %@: %@", exception.name, exception.reason);
      }
    }
    return 0;
}
