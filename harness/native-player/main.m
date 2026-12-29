// The native player's scrub and cover room on the simulator: Native/Player/PlayerScrub.x and
// PlayerDeclutter.x run over mocks under Spotify's class names, and each check logs ok or WRONG. The log
// ends with `native player checks: n of m right -- PASS` or `FAIL`.
//
//     scrub   a mock of the progress bar's slider tracked in code (issue #172): the player list's pan off
//             while it tracks, back at its end, at a cancel and when the slider leaves the window, a pan
//             that was off already left off, and a sideways list between them left alone
//     cover   Spotify's layout for a track with lyrics, a smaller cover over the preview (issue #77):
//             untouched with Lyrics preview shown, the cover a centered square of its room with it hidden,
//             and a small cover and a tilt view outside the cover cell untouched
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Native/Player/NowPlaying.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Appearance/Repaint.h"
#import "Native/Home/Home.h"
#import "Native/Playlist/Playlist.h"
#import "Core/SGBackdrop.h"
#import "Core/SGPrefs.h"
#import "Shared/Gestures/Gestures.h"
#import "Shared/Player/PlayerState.h"
#import "../harness-fail.h"
#import "../sponsorblock/markers-check.h"

#pragma mark - Spotify's classes, mocked

@interface SharedAttributesCell : UICollectionViewCell @end
@implementation SharedAttributesCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    return attributes;
}
@end
@interface _TtC12Element_List18CollectionViewCell : SharedAttributesCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell : SharedAttributesCell @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell @end
@interface _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController : UIViewController @end
@implementation _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController @end
@interface _TtC16Home_CarouselKit29TouchCancellingCollectionView : UICollectionView @end
@implementation _TtC16Home_CarouselKit29TouchCancellingCollectionView @end

__attribute__((objc_runtime_name("SGCustomVideo")))
@interface HarnessVideo : NSObject
@property(nonatomic, copy) UIView *(^cover)(void);
@end
@implementation HarnessVideo
+ (instancetype)shared {
    static HarnessVideo *video;
    if (!video) video = [HarnessVideo new];
    return video;
}
- (void)refresh { if (self.cover) self.cover(); }
- (void)useCover:(UIView *(^)(void))cover motionChanged:(void (^)(UIView *))changed {
    self.cover = cover;
    [self refresh];
}
@end
@interface _TtC12Element_List21SupplementaryItemView : UICollectionReusableView @end
@implementation _TtC12Element_List21SupplementaryItemView
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    return attributes;
}
@end
@interface _TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit @end
@interface _TtC20NowPlaying_ModesImpl18FooterElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl18FooterElementsUnit @end
@interface _TtC20NowPlaying_ModesImpl23InformationElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl23InformationElementsUnit @end

@interface _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl : UIView @end
@implementation _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl @end
@interface _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView : UIView
@property (nonatomic) BOOL inspected;
- (void)handleTap;
@end
@implementation _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView
- (void)handleTap { self.inspected = YES; }
@end
@interface _TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView : UIScrollView @end
@implementation _TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView @end
@interface _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController : UIViewController @end
@implementation _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController @end
@interface _TtC20NowPlaying_ModesImpl18HeaderElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl18HeaderElementsUnit @end
@interface _TtC20NowPlaying_ModesImpl19DurationElementUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl19DurationElementUnit @end
@interface _TtC22Lyrics_NPVContainerKit19LyricsContainerView : UIView @end
@implementation _TtC22Lyrics_NPVContainerKit19LyricsContainerView
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, 64); }
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, 64); }
@end

static BOOL sg_tracking;

// The progress bar's slider, tracking without a touch so it can be scrubbed in code.
@interface _TtCO17NowPlaying_ECMKit11ProgressBar6Slider : UISlider @end
@implementation _TtCO17NowPlaying_ECMKit11ProgressBar6Slider
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { return YES; }
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {}
- (void)cancelTrackingWithEvent:(UIEvent *)event {}
- (BOOL)isTracking { return sg_tracking; }
@end

// The now playing platform ProgressBarSteps.x asks for the position.
@interface HarnessNowPlayingPlayer : NSObject <SGNowPlayingPlayer>
@property (nonatomic) SPTPlayerState *playerState;
@property (nonatomic) double position, duration;
@end
@implementation HarnessNowPlayingPlayer
@end
static HarnessNowPlayingPlayer *sg_nowPlayingPlayer;
id<SGNowPlayingPlayer> SGNowPlayingPlayer(void) { return sg_nowPlayingPlayer; }

// The display link's target: shows the position on the bar and as the two times.
static UISlider *sg_linkBar;
static NSUInteger sg_shown;
static double sg_shownSecond, sg_shownLeft;
@interface _TtC23NowPlaying_ElementsImplP33_DF1AB6997AA3B81D0CB076B1262C83C211WeakWrapper : NSObject @end
@implementation _TtC23NowPlaying_ElementsImplP33_DF1AB6997AA3B81D0CB076B1262C83C211WeakWrapper
- (void)displayLinkFired:(CADisplayLink *)link {
    sg_shown++;
    sg_linkBar.value = sg_nowPlayingPlayer.position;
    sg_shownSecond = floor(sg_nowPlayingPlayer.position);
    sg_shownLeft = floor(sg_nowPlayingPlayer.duration - sg_nowPlayingPlayer.position);
}
@end

#pragma mark - checks

static NSUInteger sg_right, sg_checks;

static void check(NSString *step, BOOL ok, NSString *detail) {
    sg_checks++;
    if (ok) sg_right++;
    NSLog(@"[harness] %@: %@ -- %@", step, detail ?: @"", ok ? @"ok" : @"WRONG");
}

static BOOL hiddenPreviewRun(void) {
    return [NSProcessInfo.processInfo.arguments containsObject:@"preview-hidden"];
}

@interface CardListSource : NSObject <UICollectionViewDataSource> @end
@implementation CardListSource
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 7; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    return [list dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:path];
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)list viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    return [list dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"section" forIndexPath:path];
}
@end

static void checkCardRange(UIWindow *window) {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.headerReferenceSize = CGSizeMake(320, 800);
    layout.sectionInset = UIEdgeInsetsMake(24, 0, 0, 0);
    layout.itemSize = CGSizeMake(320, 0);
    layout.minimumLineSpacing = 24;
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 600) collectionViewLayout:layout];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentInset = UIEdgeInsetsMake(0, 0, 34, 0);
    list.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    __attribute__((objc_precise_lifetime)) CardListSource *source = [CardListSource new];
    list.dataSource = source;
    [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"card"];
    for (NSString *kind in @[UICollectionElementKindSectionHeader, UICollectionElementKindSectionFooter])
        [list registerClass:UICollectionReusableView.class forSupplementaryViewOfKind:kind withReuseIdentifier:@"section"];
    [window addSubview:list];
    [list layoutIfNeeded];
    CGFloat bottom = list.contentSize.height + list.adjustedContentInset.bottom;
    check(@"scroll ends at visible player", bottom == 800, @(bottom).stringValue);
    layout.footerReferenceSize = CGSizeMake(320, 32);
    [layout invalidateLayout];
    [list layoutIfNeeded];
    bottom = list.contentSize.height + list.adjustedContentInset.bottom;
    check(@"new footer after collapsed cards reachable", bottom == 1034, @(bottom).stringValue);
    [list removeFromSuperview];
}

static void checkCardHeader(void) {
    UIView *list = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    UICollectionReusableView *header = [_TtC12Element_List21SupplementaryItemView new];
    UICollectionViewLayoutAttributes *proposed = [UICollectionViewLayoutAttributes
        layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionHeader
        withIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    proposed.size = CGSizeMake(320, 84);
    header.alpha = 0.75;
    [list addSubview:header];
    [header layoutSubviews];
    check(@"all cards: teaser header", header.alpha == 0, nil);
    CGSize fitted = [header preferredLayoutAttributesFittingAttributes:proposed].size;
    check(@"teaser takes no scroll space", CGSizeEqualToSize(fitted, CGSizeMake(320, 0)), NSStringFromCGSize(fitted));
    [header addSubview:[UISlider new]];
    [header layoutSubviews];
    check(@"reused header now contains the slider", header.alpha == 0.75, nil);
    fitted = [header preferredLayoutAttributesFittingAttributes:proposed].size;
    check(@"reused slider header takes its normal space", CGSizeEqualToSize(fitted, CGSizeMake(320, 84)), NSStringFromCGSize(fitted));
}

static Class mockClass(const char *name) {
    Class cls = objc_getClass(name);
    if (!cls) { cls = objc_allocateClassPair(UIView.class, name, 0); objc_registerClassPair(cls); }
    return cls;
}

// Spotify 9.2.2 renamed the credits card's module from Creator_ to CreatorElements_.
static void checkCreditsCard(void) {
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 358, 220)];
    UIView *page = [mockClass("_TtGC13Element_UIKit11ElementViewO20NowPlaying_ScrollAPI20NowPlayingScrollDataP_P__") new];
    [page addSubview:[mockClass("_TtGC13Element_UIKit11ElementViewV33CreatorElements_CreditsElementAPI19CreditsElementPropsP_P__") new]];
    [cell.contentView addSubview:page];
    UICollectionViewLayoutAttributes *proposed = [UICollectionViewLayoutAttributes
        layoutAttributesForCellWithIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    proposed.size = CGSizeMake(358, 220);
    CGSize fitted = [cell preferredLayoutAttributesFittingAttributes:proposed].size;
    check(@"9.2.2 credits card collapses", fitted.height == 0, NSStringFromCGSize(fitted));
}

static void checkCollapsingCells(void) {
    UICollectionViewCell *home = [_TtC12Element_List18CollectionViewCell new];
    UIView *page = [mockClass("Home_EvoPageImplHarness") new];
    [page addSubview:[mockClass("Discovery_PromoElementHarness") new]];
    [home.contentView addSubview:page];
    UICollectionViewCell *playlist = [_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell new];
    UIView *pills = [UIView new];
    pills.accessibilityIdentifier = @"PlaylistCuration.Row.CurationActionsToolbar";
    [playlist.contentView addSubview:pills];
    UICollectionViewLayoutAttributes *proposed = [UICollectionViewLayoutAttributes
        layoutAttributesForCellWithIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    proposed.size = CGSizeMake(320, 80);
    for (UICollectionViewCell *cell in @[home, playlist]) {
        NSString *key = cell == home ? SGHideHomePromo : SGHidePlaylistPills;
        SGSetEnabled(key, YES);
        cell.clipsToBounds = NO;
        UICollectionViewLayoutAttributes *fit = [cell preferredLayoutAttributesFittingAttributes:proposed];
        HARNESS_CHECK(fit != proposed && CGSizeEqualToSize(fit.size, CGSizeMake(320, 0)));
        HARNESS_CHECK(proposed.size.height == 80 && cell.clipsToBounds);
        [cell preferredLayoutAttributesFittingAttributes:proposed];
        [cell prepareForReuse];
        HARNESS_CHECK(!cell.clipsToBounds);
        HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:proposed].size.height == 0);
        SGSetEnabled(key, NO);
        HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:proposed].size.height == 80 && !cell.clipsToBounds);
        SGSetEnabled(key, YES);
        for (NSNumber *reuse in @[@YES, @NO]) {
            cell.clipsToBounds = YES; // Popular has temporarily clipped an unclipped row.
            HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:proposed].size.height == 0);
            cell.clipsToBounds = NO;
            if (reuse.boolValue) [cell prepareForReuse];
            else {
                SGSetEnabled(key, NO);
                HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:proposed].size.height == 80);
            }
            HARNESS_CHECK(!cell.clipsToBounds);
        }
        cell.clipsToBounds = YES;
        SGSetEnabled(key, YES);
        [cell preferredLayoutAttributesFittingAttributes:proposed];
        [cell prepareForReuse];
        HARNESS_CHECK(cell.clipsToBounds);
        SGSetEnabled(key, NO);
    }
}

static void checkHomeAttachment(void) {
    UIViewController *page = [_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController new];
    UICollectionView *list = [[_TtC16Home_CarouselKit29TouchCancellingCollectionView alloc]
        initWithFrame:CGRectMake(0, 0, 390, 750) collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page.view addSubview:list];
    [page viewDidLayoutSubviews];
    HARNESS_CHECK(sg_homeRoot == list);
    UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 100)];
    UIView *surface = [[UIView alloc] initWithFrame:cell.bounds];
    [cell addSubview:surface];
    for (NSUInteger pass = 0; pass < 2; pass++) {
        surface.layer.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1].CGColor;
        HARNESS_CHECK(surface.layer.backgroundColor);
        [list addSubview:cell];
        [list layoutSubviews];
        HARNESS_CHECK(!surface.layer.backgroundColor);
        [cell removeFromSuperview];
    }
    [list addSubview:cell];
    [cell removeFromSuperview];
    surface.layer.backgroundColor = UIColor.blackColor.CGColor;
    [list layoutSubviews];
    HARNESS_CHECK(surface.layer.backgroundColor);
}

static void runScrubChecks(UIWindow *window) {
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:window.bounds];
    list.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    list.contentSize = CGSizeMake(window.bounds.size.width, window.bounds.size.height * 3);
    [window addSubview:list];
    // A sideways list between the slider and the player's, which the scrub must not take for it.
    UIScrollView *sideways = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 500, window.bounds.size.width, 60)];
    sideways.contentSize = CGSizeMake(window.bounds.size.width * 2, 60);
    [list addSubview:sideways];
    UISlider *slider = [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:CGRectMake(24, 20, 300, 20)];
    [sideways addSubview:slider];
    UIPanGestureRecognizer *pan = list.panGestureRecognizer;
    UITouch *none = nil;

    [slider beginTrackingWithTouch:none withEvent:nil];
    check(@"scrub held while scrubbing", !pan.enabled && sideways.panGestureRecognizer.enabled,
          [NSString stringWithFormat:@"list pan %d, sideways pan %d", pan.enabled, sideways.panGestureRecognizer.enabled]);
    [slider endTrackingWithTouch:none withEvent:nil];
    check(@"scrub back at the end", pan.enabled, nil);
    [slider beginTrackingWithTouch:none withEvent:nil];
    [slider cancelTrackingWithEvent:nil];
    check(@"scrub back at a cancel", pan.enabled, nil);
    [slider beginTrackingWithTouch:none withEvent:nil];
    [slider removeFromSuperview];
    check(@"scrub back when the slider left the window", pan.enabled, nil);
    [sideways addSubview:slider];
    pan.enabled = NO;
    [slider beginTrackingWithTouch:none withEvent:nil];
    [slider endTrackingWithTouch:none withEvent:nil];
    check(@"scrub, a pan off already left off", !pan.enabled, nil);
    [list removeFromSuperview];
}

// How often the bar moves in 10 s of a song told 20 times a second.
static NSUInteger moves(UISlider *bar, float from) {
    NSUInteger count = 0;
    for (int i = 1; i <= 200; i++) {
        float before = bar.value;
        bar.value = from + i * 0.05f;
        if (bar.value != before) count++;
    }
    return count;
}

static void runStepChecks(UIWindow *window) {
    UISlider *bar = [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:CGRectMake(24, 20, 300, 20)];
    [window addSubview:bar];
    [window layoutIfNeeded];
    CGFloat pixels = 300 * bar.traitCollection.displayScale;
    bar.maximumValue = 200;
    NSUInteger song = moves(bar, 0), expected = round(10 * pixels / 200);
    check(@"steps, a song moves the bar a pixel at a time", song > 0 && song <= expected + 1 && fabsf(bar.value - 10) <= 200 / pixels,
          [NSString stringWithFormat:@"%lu moves in 10 s, %lu pixels, at %.2f", (unsigned long)song, (unsigned long)expected, bar.value]);
    bar.value = 100;
    check(@"steps, a seek shows at once", bar.value == 100, nil);
    sg_tracking = YES;
    bar.value = 100.01f;
    sg_tracking = NO;
    check(@"steps, a finger moves it by less", bar.value == 100.01f, nil);
    bar.value = 0;
    check(@"steps, a new song starts at once", bar.value == 0, nil);
    bar.maximumValue = 4 * 3600;
    NSUInteger episode = moves(bar, 0);
    check(@"steps, a long episode's bar is never more than a second behind", episode >= 8 && episode <= 10 && bar.value >= 9,
          [NSString stringWithFormat:@"%lu moves in 10 s, at %.2f", (unsigned long)episode, bar.value]);
    [bar removeFromSuperview];
}

static void runTickChecks(UIWindow *window) {
    UISlider *bar = sg_linkBar = [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:CGRectMake(24, 20, 300, 20)];
    [window addSubview:bar];
    [window layoutIfNeeded];
    sg_nowPlayingPlayer = [HarnessNowPlayingPlayer new];
    sg_nowPlayingPlayer.duration = bar.maximumValue = 200.4;
    sg_nowPlayingPlayer.playerState = (SPTPlayerState *)[NSObject new];
    id target = [_TtC23NowPlaying_ElementsImplP33_DF1AB6997AA3B81D0CB076B1262C83C211WeakWrapper new];
    __block CADisplayLink *link = [CADisplayLink displayLinkWithTarget:target selector:@selector(displayLinkFired:)];
    void (^tick)(double) = ^(double position) {
        sg_nowPlayingPlayer.position = position;
        [target displayLinkFired:link];
    };
    double pixel = 200.4 / (300 * bar.traitCollection.displayScale);
    BOOL times = YES, near = YES;
    for (int i = 0; i <= 200; i++) {
        double at = 30.02 + i * 0.05;
        tick(at);
        times &= sg_shownSecond == floor(at) && sg_shownLeft == floor(200.4 - at);
        near &= fabs(bar.value - at) < pixel + 0.001;
    }
    NSUInteger most = ceil(10 / pixel) + 22;
    check(@"ticks, both times are right at every tick", times, nil);
    check(@"ticks, the bar is never a pixel behind", near, nil);
    check(@"ticks, those that show nothing new are left out", sg_shown >= 20 && sg_shown <= most,
          [NSString stringWithFormat:@"%lu of 201 shown, at most %lu wanted", (unsigned long)sg_shown, (unsigned long)most]);
    BOOL (^shows)(double) = ^BOOL(double position) {
        NSUInteger before = sg_shown;
        tick(position);
        return sg_shown > before;
    };
    tick(50.5);
    check(@"ticks, the same place again is left out", !shows(50.5), nil);
    sg_nowPlayingPlayer.playerState = (SPTPlayerState *)[NSObject new];
    check(@"ticks, a new state shows at once", shows(50.5) && !shows(50.5), nil);
    check(@"ticks, a seek shows at once", shows(120.5) && bar.value == 120.5f, nil);
    sg_tracking = YES;
    check(@"ticks, all of them under a finger", shows(120.5) && shows(120.5), nil);
    sg_tracking = NO;
    [bar removeFromSuperview];
    bar.frame = CGRectZero;
    BOOL same = shows(120.55), next = shows(121.01), after = shows(121.06);
    check(@"ticks, a bar with no window and no width gets each second", !same && next && !after && fabsf(bar.value - 121.01f) < 0.001f,
          [NSString stringWithFormat:@"shown %d %d %d, width %.0f, at %.2f", same, next, after, bar.bounds.size.width, bar.value]);
    sg_linkBar = nil;
    link = [CADisplayLink displayLinkWithTarget:target selector:@selector(displayLinkFired:)];
    check(@"ticks, a link that moves no bar gets each second", shows(120.5) && !shows(120.55) && shows(121.01), nil);
    sg_nowPlayingPlayer = nil;
    check(@"ticks, all of them before the player has reported", shows(120.5) && shows(120.5), nil);
}

// CoverArtCellImpl > a plain view (the room) > the tilt view and the preview under it, the tilt view
// holding the cover pinned to its size, as Spotify's ElementView is.
static UIView *coverCell(UIWindow *window, Class cellClass, CGRect roomFrame, UIView **tiltOut, UIView **previewOut) {
    UIView *cell = [[cellClass alloc] initWithFrame:window.bounds];
    [window addSubview:cell];
    UIView *room = [[UIView alloc] initWithFrame:roomFrame];
    [cell addSubview:room];
    CGFloat side = roomFrame.size.width;
    CGFloat small = round(side * 0.8);
    UIView *tilt = [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc]
                    initWithFrame:CGRectMake(round((side - small) / 2), 0, small, small)];
    UIView *cover = [[UIView alloc] initWithFrame:tilt.bounds];
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [tilt addSubview:cover];
    [room addSubview:tilt];
    UIView *preview = [[_TtC22Lyrics_NPVContainerKit19LyricsContainerView alloc] initWithFrame:CGRectMake(0, small + 8, side, 64)];
    [room addSubview:preview];
    *tiltOut = tilt;
    *previewOut = preview;
    return cell;
}

static void runCoverChecks(UIWindow *window) {
    Class cellClass = _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl.class;
    CGRect roomFrame = CGRectMake(24, 120, 354, 430);
    CGRect square = CGRectMake(0, round((430 - 354) / 2.0), 354, 354);
    UIView *tilt, *preview;

    if (!hiddenPreviewRun()) {
        UIView *cell = coverCell(window, cellClass, roomFrame, &tilt, &preview);
        CGRect before = tilt.frame, previewBefore = preview.frame;
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        [tilt setNeedsLayout];
        [tilt layoutIfNeeded];
        check(@"cover, preview shown, untouched", CGRectEqualToRect(tilt.frame, before) && CGRectEqualToRect(preview.frame, previewBefore)
              && !preview.hidden, [NSString stringWithFormat:@"cover %@, preview %@", NSStringFromCGRect(tilt.frame), NSStringFromCGRect(preview.frame)]);
        [cell removeFromSuperview];
        return;
    }

    UIView *cell = coverCell(window, cellClass, roomFrame, &tilt, &preview);
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    check(@"cover, preview hidden takes no room", preview.hidden && CGSizeEqualToSize(preview.frame.size, CGSizeZero)
          && CGSizeEqualToSize(preview.intrinsicContentSize, CGSizeZero) && CGSizeEqualToSize([preview sizeThatFits:roomFrame.size], CGSizeZero),
          [NSString stringWithFormat:@"frame %@, intrinsic %@", NSStringFromCGRect(preview.frame), NSStringFromCGSize(preview.intrinsicContentSize)]);
    UIView *picture = tilt.subviews.firstObject;
    check(@"cover, preview hidden, fills its room", CGRectEqualToRect(tilt.frame, square) && CGSizeEqualToSize(picture.bounds.size, square.size),
          [NSString stringWithFormat:@"cover %@, picture %@", NSStringFromCGRect(tilt.frame), NSStringFromCGSize(picture.bounds.size)]);
    // Spotify sizing the tilt view again on a pass of its own, without the cell laying out.
    tilt.frame = CGRectMake(40, 0, 280, 280);
    [tilt setNeedsLayout];
    [tilt layoutIfNeeded];
    check(@"cover, a later pass of Spotify's", CGRectEqualToRect(tilt.frame, square), NSStringFromCGRect(tilt.frame));
    [cell removeFromSuperview];

    // The bar's 40pt cover, and a tilt view outside the player's cover cell (an album header), stay as they are.
    cell = coverCell(window, cellClass, CGRectMake(16, 16, 40, 52), &tilt, &preview);
    CGRect before = tilt.frame;
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    check(@"cover, a small one untouched", CGRectEqualToRect(tilt.frame, before), NSStringFromCGRect(tilt.frame));
    [cell removeFromSuperview];
    cell = coverCell(window, UIView.class, roomFrame, &tilt, &preview);
    before = tilt.frame;
    [tilt setNeedsLayout];
    [tilt layoutIfNeeded];
    check(@"cover, outside the cover cell untouched", CGRectEqualToRect(tilt.frame, before), NSStringFromCGRect(tilt.frame));
    [cell removeFromSuperview];
}

#pragma mark - app

static void checkPlayerSwitches(UIWindow *window) {
    SGSetEnabled(SGKeyPlayer, NO);
    SGSetEnabled(SGKeyPlayerBackdrop, NO);
    UIViewController *plane = [_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController new];
    plane.view.frame = window.bounds;
    plane.view.layer.backgroundColor = UIColor.blueColor.CGColor;
    UIView *surface = [[UIView alloc] initWithFrame:plane.view.bounds];
    surface.layer.backgroundColor = UIColor.redColor.CGColor;
    UIView *gradient = [NSClassFromString(@"StackGradientView") new];
    gradient.alpha = 0.5;
    [surface addSubview:gradient];
    CAGradientLayer *wash = [CAGradientLayer layer];
    [plane.view.layer addSublayer:wash];
    [plane.view addSubview:surface];
    [plane viewDidLayoutSubviews];

    UIViewController *header = [_TtC20NowPlaying_ModesImpl18HeaderElementsUnit new];
    UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(0, 0, 300, 48)];
    row.distribution = UIStackViewDistributionEqualSpacing;
    for (NSUInteger i = 0; i < 2; i++) {
        UIView *button = [UIView new];
        [button.widthAnchor constraintEqualToConstant:48].active = YES;
        [row addArrangedSubview:button];
    }
    [header.view addSubview:row];
    [header viewDidLayoutSubviews];
    UIViewController *duration = [_TtC20NowPlaying_ModesImpl19DurationElementUnit new];
    UILabel *time = [UILabel new];
    UIFont *original = [UIFont italicSystemFontOfSize:10];
    time.font = original;
    [duration.view addSubview:time];
    [duration viewDidLayoutSubviews];
    UIView *line = [_TtC22Lyrics_NPVContainerKit19LyricsContainerView new];
    line.alpha = 0.875;
    [line layoutSubviews];

    UIScrollView *list = [[_TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView alloc]
        initWithFrame:CGRectMake(0, 0, 320, 320)];
    UIView *cell = [[_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl alloc] initWithFrame:list.bounds];
    UIView *tilt = [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc] initWithFrame:cell.bounds];
    tilt.layer.cornerRadius = 5;
    tilt.layer.shadowOpacity = 0.25;
    tilt.layer.shadowRadius = 7;
    tilt.layer.shadowColor = UIColor.redColor.CGColor;
    tilt.layer.shadowOffset = CGSizeMake(1, 2);
    UIImageView *art = [[UIImageView alloc] initWithFrame:tilt.bounds];
    art.image = [UIImage systemImageNamed:@"star.fill"];
    art.layer.cornerRadius = 3;
    art.clipsToBounds = NO;
    [tilt addSubview:art];
    [cell addSubview:tilt];
    [list addSubview:cell];
    [window addSubview:list];
    [tilt layoutSubviews];
    [list layoutSubviews];
    UIView *video = tilt.subviews.lastObject;
    HARNESS_CHECK(video != art && video.layer.cornerRadius == 5);
    UIView *previous = nil;
    for (NSUInteger pass = 0; pass < 2; pass++) {
        SGSetEnabled(SGKeyPlayer, YES);
        SGSetEnabled(SGKeyPlayerBackdrop, YES);
        UIView *glass = header.view.subviews.firstObject;
        HARNESS_CHECK(header.view.subviews.count == 3 && glass != row && !glass.hidden);
        UIView *backdrop = plane.view.subviews.firstObject;
        HARNESS_CHECK(sg_npvBackdropRoot == plane.view && backdrop != surface && backdrop != previous);
        HARNESS_CHECK(SGBackdropImageView(backdrop).image);
        [plane viewDidLayoutSubviews];
        UIView *late = [[UIView alloc] initWithFrame:surface.bounds];
        [surface addSubview:late];
        late.layer.backgroundColor = UIColor.yellowColor.CGColor;
        HARNESS_CHECK(!late.layer.backgroundColor);
        surface.layer.backgroundColor = UIColor.greenColor.CGColor;
        HARNESS_CHECK(!plane.view.layer.backgroundColor && !surface.layer.backgroundColor && wash.hidden && gradient.alpha == 0);
        HARNESS_CHECK(art.clipsToBounds && art.layer.cornerRadius == 12 && video.layer.cornerRadius == 12);
        HARNESS_CHECK(tilt.layer.shadowOpacity == 0.45f && tilt.layer.shadowPath);
        HARNESS_CHECK(fabs(line.alpha - 0.72) < 0.0001 && time.font.pointSize == 11);
        SGSetEnabled(SGKeyPlayer, NO);
        HARNESS_CHECK(glass.hidden && backdrop.superview == plane.view);
        SGSetEnabled(SGKeyPlayerBackdrop, NO);
        HARNESS_CHECK(!sg_npvBackdropRoot && !backdrop.superview && plane.view.subviews.count == 1);
        HARNESS_CHECK(CGColorEqualToColor(plane.view.layer.backgroundColor, UIColor.blueColor.CGColor));
        HARNESS_CHECK(CGColorEqualToColor(surface.layer.backgroundColor, UIColor.redColor.CGColor));
        HARNESS_CHECK(CGColorEqualToColor(late.layer.backgroundColor, UIColor.yellowColor.CGColor));
        [late removeFromSuperview];
        HARNESS_CHECK(!wash.hidden && gradient.alpha == 0.5);
        HARNESS_CHECK(!art.clipsToBounds && art.layer.cornerRadius == 3 && video.layer.cornerRadius == 5);
        HARNESS_CHECK(tilt.layer.shadowOpacity == 0.25 && !tilt.layer.shadowPath && tilt.layer.shadowRadius == 7);
        HARNESS_CHECK(CGColorEqualToColor(tilt.layer.shadowColor, UIColor.redColor.CGColor) &&
                      CGSizeEqualToSize(tilt.layer.shadowOffset, CGSizeMake(1, 2)));
        HARNESS_CHECK(line.alpha == 0.875 && [time.font isEqual:original]);
        previous = backdrop;
    }
    [list removeFromSuperview];
}

static UIImageView *backgroundImage(UIViewController *controller, UIWindow *window) {
    controller.view.frame = window.bounds;
    [window addSubview:controller.view];
    [controller viewDidLayoutSubviews];
    return SGBackdropImageView(controller.view.subviews.firstObject);
}

#import "../player/recognizer-reuse-check.h"

static void runArtworkChecks(UIWindow *window) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    [store setBool:YES forKey:SGKeyGestures];
    UIView *cell = [_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl new];
    _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView *player = [_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView new];
    _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView *album = [_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView new];
    [cell addSubview:player];
    player.frame = CGRectMake(0, 0, 354, 354);
    [player layoutSubviews];
    UIView *other = [[player.class alloc] initWithFrame:player.frame];
    [cell addSubview:other];
    checkRecognizerReuse(player, other, @"SGCoverHold", ^{ [player layoutSubviews]; }, ^{ [other layoutSubviews]; });
    [other removeFromSuperview];
    extern id harnessPlaybackController(void);
    __attribute__((objc_precise_lifetime)) id controller = harnessPlaybackController();
    HARNESS_CHECK(controller != nil);
    [player handleTap]; // preference on, but no ancestor has installed the double tap
    HARNESS_CHECK(player.inspected);
    player.inspected = NO;
    UIView *host = [_TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView new];
    [host addSubview:cell];
    [host layoutSubviews];
    [player handleTap];
    [album handleTap];
    HARNESS_CHECK(player.inspected); // No touch in the grid claimed this programmatic tap.
    HARNESS_CHECK(album.inspected);
    [store setBool:NO forKey:SGKeyGestures];
    player.inspected = NO;
    [player handleTap];
    HARNESS_CHECK(player.inspected);

    [store setBool:YES forKey:SGKeyPlayerBackdrop];
    [UIView setAnimationsEnabled:NO];
    UIViewController *plane = [_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController new];
    UIImageView *backdrop = backgroundImage(plane, window);
    HARNESS_CHECK(backdrop != nil);
    UIScrollView *list = [[_TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView alloc] initWithFrame:CGRectMake(0, 0, 354, 354)];
    [window addSubview:list];
    cell.frame = list.bounds;
    [list addSubview:cell];
    UIImageView *cover = [[UIImageView alloc] initWithFrame:cell.bounds];
    cover.image = [UIImage systemImageNamed:@"star.fill"];
    [cell addSubview:cover];
    UIView *placeholder = [[UIView alloc] initWithFrame:cell.bounds];
    UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
    glyph.frame = CGRectMake(145, 145, 64, 64);
    [placeholder addSubview:glyph];
    [cell addSubview:placeholder];
    placeholder.hidden = YES;
    [list layoutSubviews];
    UIImage *before = backdrop.image;
    HARNESS_CHECK(before != nil);

    cover.image = nil;
    [list layoutSubviews];
    HARNESS_CHECK(backdrop.image == before); // Unsized/loading artwork is not an explicit no-cover state.
    placeholder.hidden = NO;
    glyph.hidden = YES;
    [list layoutSubviews];
    HARNESS_CHECK(backdrop.image == before);
    glyph.hidden = NO;
    [list layoutSubviews];
    HARNESS_CHECK(backdrop.image == nil);
    UIViewController *reopened = [_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController new];
    UIImageView *reopenedBackdrop = backgroundImage(reopened, window);
    HARNESS_CHECK(reopenedBackdrop.image == nil); // The cached sample must be cleared too.

    cover.image = [UIImage systemImageNamed:@"heart.fill"];
    [list layoutSubviews];
    HARNESS_CHECK(reopenedBackdrop.image != nil); // Real artwork wins even if the glyph still exists.
    [list removeFromSuperview];
    [plane.view removeFromSuperview];
    [reopened.view removeFromSuperview];
    [UIView setAnimationsEnabled:YES];
    NSLog(@"[harness] PASS native cover tap routing, loading preservation and explicit missing artwork");
}

// A track image as Spotify's bar has it: a 7x7 rounded square in one color, resizable in the middle.
static UIImage *spotifyTrack(UIColor *color) {
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(7, 7)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 7, 7) cornerRadius:3.5] fill];
    }];
    return [image resizableImageWithCapInsets:UIEdgeInsetsMake(0, 3, 0, 3)];
}

// SponsorBlock's marks on Spotify's own bar (harness/sponsorblock/markers-check.m): the slider 17 pt tall with
// Spotify's white tracks and empty thumb (player-off-full-tree.txt:1902-1916), on a player's color.
static void runSponsorBlockChecks(UIWindow *window) {
    UIView *player = [[UIView alloc] initWithFrame:window.bounds];
    player.backgroundColor = [UIColor colorWithRed:0.27 green:0.17 blue:0.2 alpha:1];
    [window addSubview:player];
    CGFloat width = window.bounds.size.width;
    UISlider *slider = [[_TtCO17NowPlaying_ECMKit11ProgressBar6Slider alloc] initWithFrame:CGRectMake(22, window.bounds.size.height * 0.62, width - 44, 17)];
    slider.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
    [slider setMinimumTrackImage:spotifyTrack(UIColor.whiteColor) forState:UIControlStateNormal];
    [slider setMaximumTrackImage:spotifyTrack([UIColor colorWithWhite:1 alpha:0.3]) forState:UIControlStateNormal];
    [slider setThumbImage:[UIImage new] forState:UIControlStateNormal];
    [player addSubview:slider];
    NSString *shots = NSProcessInfo.processInfo.environment[@"HARNESS_SHOTS"] ?: NSTemporaryDirectory();
    exit(SBMarksRun(slider, @"native", nil, shots) ? 1 : 0);
}

@interface HarnessConnectButton : UIView @end
@implementation HarnessConnectButton @end
@interface HarnessEncoreButton : UIView @end
@implementation HarnessEncoreButton @end
@interface HarnessQueueButton : UIView @end
@implementation HarnessQueueButton @end

static void runFooterChecks(UIWindow *window) {
    NSArray *keys = @[SGHideConnect, SGHideShare, SGHideQueue];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = defaults.dictionaryRepresentation;
    for (NSString *key in keys) {
        for (NSString *choice in keys) SGSetEnabled(choice, [choice isEqual:key]);
        UIViewController *unit = [_TtC20NowPlaying_ModesImpl18FooterElementsUnit new];
        unit.view.frame = CGRectMake(0, 600, 402, 44);
        NSArray<UIView *> *buttons = @[[HarnessConnectButton new], [HarnessEncoreButton new], [HarnessQueueButton new]];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[buttons[0], [UIView new], buttons[1], buttons[2]]];
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [unit.view addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.leadingAnchor constraintEqualToAnchor:unit.view.leadingAnchor constant:10],
            [row.trailingAnchor constraintEqualToAnchor:unit.view.trailingAnchor constant:-10],
            [row.topAnchor constraintEqualToAnchor:unit.view.topAnchor], [row.heightAnchor constraintEqualToConstant:44],
            [buttons[0].widthAnchor constraintEqualToConstant:153], [buttons[1].widthAnchor constraintEqualToConstant:44],
            [buttons[2].widthAnchor constraintEqualToConstant:47]]];
        [window addSubview:unit.view];
        [unit.view layoutIfNeeded];
        BOOL correct = YES;
        for (NSUInteger i = 0; i < buttons.count; i++) {
            BOOL visible = ![keys[i] isEqual:key];
            correct &= buttons[i].alpha == visible && buttons[i].userInteractionEnabled == visible;
        }
        check([@"first footer layout: " stringByAppendingString:key], correct, buttons.description);
        // Turned while Spotify runs: opening the player again lays nothing out.
        SGSetEnabled(key, NO);
        [unit viewWillAppear:NO];
        BOOL allBack = buttons[0].alpha == 1 && buttons[1].alpha == 1 && buttons[2].alpha == 1;
        SGSetEnabled(key, YES);
        [unit viewWillAppear:NO];
        BOOL hiddenAgain = YES;
        for (NSUInteger i = 0; i < buttons.count; i++) {
            BOOL visible = ![keys[i] isEqual:key];
            hiddenAgain &= buttons[i].alpha == visible && buttons[i].userInteractionEnabled == visible;
        }
        check([key stringByAppendingString:@" turned off and on, at the next opening"], allBack && hiddenAgain, buttons.description);
        [unit.view removeFromSuperview];
    }
    for (NSString *key in keys) {
        if (saved[key]) [defaults setObject:saved[key] forKey:key];
        else [defaults removeObjectForKey:key];
    }
    SGPrefsChanged();
}

@interface Delegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation Delegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.backgroundColor = UIColor.blackColor;
    [self.window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
        if ([arguments containsObject:@"native-ui"]) {
            extern void CheckNativeUI(UIWindow *, void (^)(void));
            CheckNativeUI(self.window, ^{
                NSLog(@"[harness] PASS native UI ownership, persistence, reload, reuse and lyric deadlines");
                exit(0);
            });
            return;
        }
        if ([arguments containsObject:@"sponsorblock"] || [arguments containsObject:@"sponsorblock-off"]) runSponsorBlockChecks(self.window);
        if ([NSProcessInfo.processInfo.arguments containsObject:@"audit"]) {
            runArtworkChecks(self.window);
            exit(0);
        }
        if (!hiddenPreviewRun()) {
            self.window.traitOverrides.displayScale = 2;
            checkPlayerSwitches(self.window);
            checkHomeAttachment();
            checkCollapsingCells();
            runScrubChecks(self.window);
            runStepChecks(self.window);
            runTickChecks(self.window);
        }
        if ([arguments containsObject:@"all-cards"]) {
            checkCardHeader();
            checkCreditsCard();
            checkCardRange(self.window);
        }
        runCoverChecks(self.window);
        runFooterChecks(self.window);
        NSLog(@"[harness] native player checks: %lu of %lu right -- %@", (unsigned long)sg_right, (unsigned long)sg_checks,
              sg_right == sg_checks ? @"PASS" : @"FAIL");
        exit(sg_right == sg_checks ? 0 : 1);
    });
    return YES;
}
@end

// Before every %ctor, so the native look's gate reads on.
__attribute__((constructor(101))) static void sg_harnessDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"spotifyglass.redesign"];
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyHomeGradient];
    [NSUserDefaults.standardUserDefaults setBool:[NSProcessInfo.processInfo.arguments containsObject:@"native-ui"] forKey:SGKeyAmoled];
    // PlayerDeclutter snapshots this switch in its constructor, just as a real launch does.
    [NSUserDefaults.standardUserDefaults setBool:hiddenPreviewRun() forKey:SGHideLyricsInline];
    for (NSString *key in @[SGHideLyricsCard, SGHideAboutArtist, SGHideRelatedVideos, SGHideSongDNA,
                            SGHideLiveEvents, SGHideExploreArtist, SGHideCredits, SGHideMerch, SGHideRecommendations]) {
        [NSUserDefaults.standardUserDefaults setBool:[NSProcessInfo.processInfo.arguments containsObject:@"all-cards"] forKey:key];
    }
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(Delegate.class));
    }
}
