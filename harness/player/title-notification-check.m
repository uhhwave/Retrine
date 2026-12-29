// Drive the production controller through notifications, observing its labels and controls.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "title-notification-stubs.h"
#import "landscape-lifecycle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerLandscape.h"
#import "Shared/Player/PlayerVoice.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

@interface SGRLandscapeLyricsController : UIViewController
- (void)wake;
- (void)rest;
- (void)showLyrics;
- (void)landscapeSettingsChanged;
- (void)setMixerOpen:(BOOL)open;
- (void)placeStage;
@end
extern int sg_mixerPanelRefreshCount, sg_mixerPanelTeardownCount;

static int failed, checked;
static SGRLandscapeLyricsController *screen;

@interface _TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel : UIView
@end
@implementation _TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel
- (CGSize)intrinsicContentSize { return self.bounds.size; }
- (void)layoutSubviews { [super layoutSubviews]; }
@end

@interface LandscapeBounds : UIView
@property(nonatomic) UIEdgeInsets insets;
@end
@implementation LandscapeBounds
- (UIEdgeInsets)safeAreaInsets { return self.insets; }
@end

static void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
    checked++;
    if (!ok) failed++;
}
// KVC "title" resolves UIViewController.title rather than the displayed label.
static id field(NSString *name) {
    Ivar ivar = class_getInstanceVariable(SGRLandscapeLyricsController.class,
                                        [@"_" stringByAppendingString:name].UTF8String);
    if (!ivar) {
        fprintf(stderr, "FAIL missing display field %s\n", name.UTF8String);
        exit(1);
    }
    return object_getIvar(screen, ivar);
}
static void controlsShown(BOOL shown) {
    check(((UIView *)field(@"queue")).alpha == (shown ? 1 : 0),
          shown ? @"title delivery leaves controls visible" : @"title delivery does not reveal hidden controls");
}
static void textIs(NSString *title, NSString *artist, NSString *context) {
    SGMarqueeLabel *titleLabel = field(@"title"), *artistLabel = field(@"artist");
    check([titleLabel.text isEqual:title] && [artistLabel.text isEqual:artist], context);
    check([titleLabel.accessibilityLabel isEqual:title] && [artistLabel.accessibilityLabel isEqual:artist],
          [context stringByAppendingString:@" (accessibility)"]);
}
static void post(NSNotificationName name, id object) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:object];
}
static void asyncTitle(NSString *track, dispatch_block_t continuation) {
    dispatch_async(dispatch_get_main_queue(), ^{
        post(SGTranslatedTitleDidChangeNotification, track);
        continuation();
    });
}
static void finish(void) {
    [screen wake];
    __weak id weakScreen = screen, weakTitle = field(@"title");
    // Attach landscape controller to a real window so SGMarqueeLabel installs sg.marquee,
    // then verify app resign and scene-only background pause it and block new animations on track change.
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIWindow *hostWindow = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 844, 390)];
    hostWindow.frame = CGRectMake(0, 0, 844, 390);
    [hostWindow addSubview:screen.view];
    [hostWindow makeKeyAndVisible];
    SGTitleHarnessState(@"spotify:track:longA",
                        @"A very long landscape track title that overflows the landscape column width easily",
                        @"Long Landscape Artist", NO);
    [screen.view layoutIfNeeded];
    // M9: Landscape Mixer & Stage side panel in single-column and two-column modes + modal disappear/appear restore.
    {
        sg_mixerPanelRefreshCount = sg_mixerPanelTeardownCount = 0;
        [screen setMixerOpen:YES];
        [screen.view layoutIfNeeded];
        UIView *mixerHost = field(@"mixerHost");
        UIView *controls = field(@"controls");
        check(mixerHost && mixerHost.superview == screen.view && mixerHost.frame.size.width > 100 && mixerHost.frame.size.height >= 120,
              @"landscape single-column mixerHost has non-zero frame");
        check(controls.alpha == 0, @"landscape mixerOpen hides controls");
        [screen rest];
        Ivar aloneIvar = class_getInstanceVariable(SGRLandscapeLyricsController.class, "_alone");
        BOOL aloneNow = aloneIvar ? *(BOOL *)((uint8_t *)(__bridge void *)screen + ivar_getOffset(aloneIvar)) : YES;
        check(!aloneNow, @"landscape mixerOpen suppresses _alone auto-hide");
        int beforeTear = sg_mixerPanelTeardownCount, beforeRef = sg_mixerPanelRefreshCount;
        [screen viewWillDisappear:NO];
        check(sg_mixerPanelTeardownCount == beforeTear + 1, @"landscape viewWillDisappear tears down mixerPanel");
        [screen viewDidAppear:NO];
        check(sg_mixerPanelRefreshCount == beforeRef + 1, @"landscape viewDidAppear restores mixerPanel");

        // Two-column (_sides.two = YES) must also lay out _mixerHost with non-zero frame.
        Ivar sidesIvar = class_getInstanceVariable(SGRLandscapeLyricsController.class, "_sides");
        if (sidesIvar) {
            typedef struct { BOOL two; CGFloat column, coverTop, cover, lines, linesWidth; } SidesMirror;
            SidesMirror *sides = (SidesMirror *)((uint8_t *)(__bridge void *)screen + ivar_getOffset(sidesIvar));
            SidesMirror saved = *sides;
            *sides = (SidesMirror){YES, 40, 20, 300, 420, 360};
            [screen placeStage];
            check(mixerHost.frame.size.width == 360 && mixerHost.frame.size.height >= 120 && mixerHost.frame.origin.x == 420,
                  @"landscape two-column (_sides.two) mixerHost laid out in side column");
            *sides = saved;
            [screen placeStage];
        }
        // B3: noArtwork + visible _scrubber + lyrics open must keep _mixerHost clear of _scrubber so Mute/Solo taps aren't intercepted.
        Ivar artIvar = class_getInstanceVariable(SGRLandscapeLyricsController.class, "_artworkStyle");
        Ivar linesIvar = class_getInstanceVariable(SGRLandscapeLyricsController.class, "_lines");
        UIView *scrubber = field(@"scrubber");
        if (artIvar && linesIvar && scrubber) {
            NSInteger *artPtr = (NSInteger *)((uint8_t *)(__bridge void *)screen + ivar_getOffset(artIvar));
            BOOL *linesPtr = (BOOL *)((uint8_t *)(__bridge void *)screen + ivar_getOffset(linesIvar));
            NSInteger savedArt = *artPtr;
            BOOL savedLines = *linesPtr;
            BOOL savedScrubberHidden = scrubber.hidden;
            UIView *savedScrubberParent = scrubber.superview;
            *artPtr = SGRLandscapeArtworkNone;
            *linesPtr = YES;
            scrubber.hidden = NO;
            [screen.view addSubview:scrubber];
            [screen.view setNeedsLayout];
            [screen.view layoutIfNeeded];
            CGPoint bottomCenter = CGPointMake(CGRectGetMidX(mixerHost.frame), CGRectGetMaxY(mixerHost.frame) - 4);
            UIView *hit = [screen.view hitTest:bottomCenter withEvent:nil];
            check(mixerHost.frame.size.height >= 120 && !scrubber.hidden && !CGRectIntersectsRect(mixerHost.frame, scrubber.frame)
                  && [hit isDescendantOfView:mixerHost],
                  @"landscape noArtwork + visible scrubber keeps mixerHost clear of scrubber and hit-testable");
            *artPtr = savedArt;
            *linesPtr = savedLines;
            scrubber.hidden = savedScrubberHidden;
            if (savedScrubberParent && scrubber.superview != savedScrubberParent) [savedScrubberParent addSubview:scrubber];
            [screen.view setNeedsLayout];
            [screen.view layoutIfNeeded];
        }
        int beforeCloseTear = sg_mixerPanelTeardownCount;
        [screen setMixerOpen:NO];
        check(mixerHost.alpha == 0 && sg_mixerPanelTeardownCount == beforeCloseTear + 1,
              @"landscape setMixerOpen:NO hides mixerHost and tears down panel");
    }
    SGMarqueeLabel *titleLabel = field(@"title");
    [titleLabel layoutIfNeeded];
    CALayer *titleLayer = titleLabel.subviews.firstObject.layer;
    SGMarqueeLabel *artistLabel = field(@"artist");
    check(titleLabel.bounces && artistLabel.bounces, @"landscape starts in Bounce");
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyPlayerMarqueeLoop];
    post(SGPlayerMarqueeDidChange, nil);
    [titleLabel layoutIfNeeded];
    check(!titleLabel.bounces && !artistLabel.bounces, @"landscape follows Continuous loop immediately");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPlayerMarqueeLoop];
    post(SGPlayerMarqueeDidChange, nil);
    [titleLabel layoutIfNeeded];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        check([titleLayer animationForKey:@"sg.marquee"] != nil && titleLayer.speed == 1,
              @"active landscape player installs running sg.marquee on long title");
    }
    NSTimer *timer = field(@"rest");
    for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
        post(event, nil);
        [screen wake];
        check(!timer.valid && !field(@"rest"), @"inactive controls cannot rearm the rest timer");
        check(![titleLayer animationForKey:@"sg.marquee"] || titleLayer.speed == 0,
              @"inactive landscape player pauses its marquee layer");
        SGTitleHarnessState([event isEqual:UIApplicationWillResignActiveNotification] ? @"spotify:track:longB" : @"spotify:track:longC",
                            [event isEqual:UIApplicationWillResignActiveNotification]
                                ? @"Another very long landscape track title delivered while resigned and locked"
                                : @"Third very long landscape track title delivered while backgrounded",
                            @"Locked Artist", NO);
        [screen.view layoutIfNeeded];
        [titleLabel layoutIfNeeded];
        check(![titleLayer animationForKey:@"sg.marquee"],
              @"track change while inactive installs no sg.marquee animation in landscape player");
        post(UIApplicationDidBecomeActiveNotification, nil);
        [titleLabel layoutIfNeeded];
        timer = field(@"rest");
        check(timer.valid, @"returning to playing lyrics rearms the rest timer");
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            check([titleLayer animationForKey:@"sg.marquee"] != nil && titleLayer.speed == 1,
                  @"returning active installs running sg.marquee for latest landscape title");
        }
    }
    if (scene) {
        post(UISceneDidEnterBackgroundNotification, scene);
        check(!timer.valid && !field(@"rest"), @"scene-only background stops landscape rest timer");
        check(![titleLayer animationForKey:@"sg.marquee"] || titleLayer.speed == 0,
              @"scene-only background pauses landscape marquee");
        post(UISceneDidActivateNotification, scene);
        [titleLabel layoutIfNeeded];
        timer = field(@"rest");
        check(timer.valid, @"scene activation rearms landscape rest timer");
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            check([titleLayer animationForKey:@"sg.marquee"] != nil && titleLayer.speed == 1,
                  @"scene activation resumes landscape marquee");
        }
    }
    [screen.view removeFromSuperview];
    hostWindow.hidden = YES;
    hostWindow = nil;
    check(timer.valid, @"deallocation fixture has an active rest timer");
    screen = nil;
    // UIKit's window detachment hands the controller to autorelease pools that drain on a later run-loop pass.
    HarnessWhen(@"landscape controller and title deallocation", ^BOOL { return weakScreen == nil && weakTitle == nil; }, ^{
        check(weakScreen == nil && weakTitle == nil, @"observers do not retain controller or displayed label");
        check(!timer.valid, @"deallocation invalidates the rest timer");
        check(SGTitleHarnessObserverCount() == 0, @"player-state weak observer released");
        post(SGTranslatedTitleDidChangeNotification, @"B");
        post(SGTitleTranslationSettingsDidChangeNotification, nil);
        printf("landscape title notifications: %d/%d passed\n", checked - failed, checked);
        fflush(stdout);
        exit(failed ? 1 : 0);
    });
}
static void edgeCases(void) {
    SGTitleHarnessState(@"spotify:track:C", @"Song C", @"Lead", NO);
    [SGPlayerState().track setValue:@{@"artist_name":@"Lead", @"artist_name:1":@"Guest", @"artist_name:2":@"Duo"}
                            forKey:@"metadata"];
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Song C", @"Lead, Guest, Duo", @"landscape shows all credited artists in order");
    SGTitleHarnessAnswer(@"C", @"번역 C", @"리드, 게스트, 듀오");
    post(SGTranslatedTitleDidChangeNotification, @"C");
    textIs(@"번역 C", @"리드, 게스트, 듀오", @"late translation replaces the complete credit line");
    for (id uri in @[@"spotify:local:artist:album:song:123", @"spotify:episode:E", @42, NSNull.null]) {
        SGTitleHarnessState(uri == NSNull.null ? nil : uri, @"Local title", @"Local artist", NO);
        post(SGTranslatedTitleDidChangeNotification, @"B");
        post(SGTranslatedTitleDidChangeNotification, nil);
        textIs(@"Local title", @"Local artist", @"non-track metadata survives unrelated completions");
        post(SGTitleTranslationSettingsDidChangeNotification, nil);
        textIs(@"Local title", @"Local artist", @"settings preserve non-track metadata");
    }
    SGTitleHarnessClearState();
    post(SGTranslatedTitleDidChangeNotification, @"B");
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Local title", @"Local artist", @"no player state leaves displayed metadata intact");
    SGTitleHarnessState(@"spotify:track:B", @"Song B", @"Artist B", NO);
    finish();
}
static void settingsAndPause(void) {
    SGTitleHarnessUseTranslations(NO);
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Song B", @"Artist B", @"settings disable restores original metadata");
    controlsShown(NO);
    SGTitleHarnessUseTranslations(YES);
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"번역 B", @"가수 B", @"settings re-enable restores cached translation");
    controlsShown(NO);
    SGTitleHarnessState(@"spotify:track:B", @"Song B", @"Artist B", YES);
    SGTitleHarnessAnswer(@"B", @"Paused translation", @"Paused artist");
    post(SGTranslatedTitleDidChangeNotification, @"B");
    textIs(@"Paused translation", @"Paused artist", @"paused track receives translated metadata");
    post(SGTitleTranslationSettingsDidChangeNotification, nil);
    textIs(@"Paused translation", @"Paused artist", @"paused settings retain translated metadata");
    edgeCases();
}
static void afterVisibleCompletion(void) {
    textIs(@"번역 A", @"가수 A", @"asynchronous translation updates displayed metadata");
    controlsShown(YES);
    post(SGTranslatedTitleDidChangeNotification, @"unrelated");
    post(SGTranslatedTitleDidChangeNotification, nil);
    post(SGTranslatedTitleDidChangeNotification, @17);
    textIs(@"번역 A", @"가수 A", @"irrelevant event objects leave metadata intact");
    [screen rest];
    SGTitleHarnessState([NSURL URLWithString:@"spotify:track:B"], @"Song B", @"Artist B", NO);
    textIs(@"Song B", @"Artist B", @"player-state observer changes to track B");
    SGTitleHarnessAnswer(@"A", @"Stale A", @"Stale artist A");
    asyncTitle(@"A", ^{
        textIs(@"Song B", @"Artist B", @"late previous-track completion cannot replace B");
        controlsShown(NO);
        SGTitleHarnessAnswer(@"B", @"번역 B", @"가수 B");
        asyncTitle(@"B", ^{
            textIs(@"번역 B", @"가수 B", @"current NSURL track receives asynchronous metadata");
            controlsShown(NO);
            settingsAndPause();
        });
    });
}
static void checkLayout(CGSize size, UIEdgeInsets insets, BOOL cinema, BOOL right, BOOL bare, NSUInteger actions, BOOL details) {
    SGTitleHarnessMissingLines = bare;
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyLandscapeCinema:@(cinema), SGRKeyLandscapeRight:@(right),
        SGRKeyLandscapeClock:@(details), SGRKeyLandscapeProgress:@(details), SGRKeyPlayerBackground:@(SGRPlayerBackgroundPhoto),
        SGRKeyLandscapeButton1:@(actions ? 1 : 0), SGRKeyLandscapeButton2:@(actions == 2 ? 2 : 0)} forName:NSArgumentDomain];
    screen = [SGRLandscapeLyricsController new];
    LandscapeBounds *view = [[LandscapeBounds alloc] initWithFrame:(CGRect){CGPointZero, size}];
    view.insets = insets;
    view.traitOverrides.displayScale = 3;
    if (actions && !details) view.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    screen.view = view;
    [screen viewDidLoad];
    [view layoutIfNeeded];
    CGRect safe = UIEdgeInsetsInsetRect(view.bounds, insets);
    UIView *cover = field(@"cover"), *stage = field(@"stage"), *title = field(@"title");
    HARNESS_CHECK((stage.superview == nil) == bare);
    NSArray *buttons = [@[field(@"previous"), field(@"play"), field(@"next"), field(@"close"), field(@"more"),
                           field(@"lyricsButton"), field(@"route"), field(@"queue")] arrayByAddingObjectsFromArray:field(@"actions")];
    HARNESS_CHECK(buttons.count == 8 + actions);
    for (UIView *button in buttons) {
        CGRect box = [button convertRect:button.bounds toView:view];
        HARNESS_CHECK(CGRectContainsRect(view.bounds, box) && button.bounds.size.width == 44 && button.bounds.size.height == 44);
        HARNESS_CHECK(button.accessibilityLabel.length);
        for (UIView *other in buttons)
            if (button != other) HARNESS_CHECK(!CGRectIntersectsRect(box, [other convertRect:other.bounds toView:view]));
    }
    NSMutableArray *views = [@[@"title", @"artist", @"close"] mutableCopy];
    if (details) [views addObjectsFromArray:@[@"clock", @"scrubber"]];
    if (!bare) HARNESS_CHECK(CGRectGetMinY(stage.frame) >= CGRectGetMaxY([field(@"artist") convertRect:[field(@"artist") bounds] toView:view]));
    if (cinema) {
        SGRArtworkField *background = field(@"field");
        HARNESS_CHECK(background.backdropCovered && !field(@"cd") &&
                      CGRectEqualToRect(background.subviews.lastObject.frame, view.bounds));
        UIView *scrim = field(@"scrim");
        HARNESS_CHECK(!scrim.hidden && CGRectEqualToRect(cover.frame, view.bounds) && CGRectEqualToRect(scrim.frame, view.bounds));
    } else {
        CGRect titleRect = [title convertRect:title.bounds toView:view];
        HARNESS_CHECK(right ? CGRectGetMinX(cover.frame) > CGRectGetMaxX(titleRect) : CGRectGetMaxX(cover.frame) < CGRectGetMinX(titleRect));
        HARNESS_CHECK(CGRectContainsRect(view.bounds, cover.frame));
    }
    for (NSString *key in views) {
        UIView *item = field(key);
        CGRect itemRect = [item convertRect:item.bounds toView:view];
        HARNESS_CHECK(!item.hidden && [item isDescendantOfView:view] && !CGRectIsEmpty(itemRect) && CGRectContainsRect(safe, itemRect));
        for (NSString *other in views) {
            if ([other isEqual:key]) break;
            UIView *otherView = field(other);
            if (CGRectIntersectsRect(itemRect, [otherView convertRect:otherView.bounds toView:view])) HARNESS_FAIL(@"%@ overlaps %@", key, other);
        }
    }
    screen = nil;
}
static void checkArtworkInk(UIView *view, UIView *item, size_t scale) {
    HARNESS_CHECK(!item.hidden && item.alpha == 1);
    size_t side = 44 * scale;
    uint8_t pixels[side * side];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, 8, side, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    CGContextScaleCTM(context, scale, scale);
    CGContextTranslateCTM(context, -CGRectGetMinX(item.frame), -CGRectGetMinY(item.frame));
    [view.layer renderInContext:context];
    CGContextRelease(context);
    for (size_t half = 0; half < 2; half++) {
        size_t ink = 0, shade = 0;
        for (size_t y = 10 * scale; y < 34 * scale; y++)
            for (size_t x = (10 + half * 12) * scale; x < (22 + half * 12) * scale; x++) {
                uint8_t grayValue = pixels[y * side + x];
                if (grayValue <= 148) shade++;
                if (grayValue >= 245) ink++;
            }
        if (!ink || shade < 10 * scale * scale)
            HARNESS_FAIL(@"%@ half %zu at %zux: %zu white pixels, %zu at 3:1 contrast", item, half, scale, ink, shade);
    }
}

static void checkInsetArtwork(void) {
    SGTitleHarnessMissingLines = YES;
    NSMutableDictionary *prefs = [@{SGRKeyPlayerCoverCD:@NO, SGRKeyLandscapeClock:@YES} mutableCopy];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setVolatileDomain:prefs forName:NSArgumentDomain];
    screen = [SGRLandscapeLyricsController new];
    LandscapeBounds *view = [[LandscapeBounds alloc] initWithFrame:CGRectMake(0, 0, 844, 390)];
    view.insets = UIEdgeInsetsMake(0, 47, 21, 47);
    view.traitOverrides.displayScale = 3;
    screen.view = view;
    [screen viewDidLoad];
    [view layoutIfNeeded];
    SGRLandscapeCover *cover = field(@"cover");
    UIImageView *still = [cover valueForKey:@"_still"];
    CGRect full = CGRectMake(0, 0, 389, 390);
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, full) && !cover.framed && [cover.layer.mask isKindOfClass:CAGradientLayer.class]);
    void (^apply)(void) = ^{
        [defaults setVolatileDomain:prefs forName:NSArgumentDomain];
        [screen landscapeSettingsChanged];
        [view layoutIfNeeded];
    };
    view.backgroundColor = still.backgroundColor = UIColor.whiteColor;
    SGTitleHarnessMissingLines = NO;
    UILabel *clock = field(@"clock");
    clock.text = @"12:34";
    UIView *close = field(@"close");
    for (NSNumber *size in @[@73, @100]) for (NSNumber *right in @[@NO, @YES]) {
        prefs[SGRKeyPlayerCoverSize] = size;
        prefs[SGRKeyLandscapeRight] = right;
        for (NSNumber *closed in @[@NO, @YES]) {
            SGTitleHarnessLyricsClosed = closed.boolValue;
            apply();
            HARNESS_CHECK(([field(@"stage") superview] == nil) == closed.boolValue);
            HARNESS_CHECK(CGRectEqualToRect(cover.frame, right.boolValue ? CGRectOffset(full, 455, 0) : full));
            HARNESS_CHECK([view hitTest:close.center withEvent:nil] == close);
            for (size_t scale = 1; scale <= 3; scale += 2) {
                view.traitOverrides.displayScale = scale;
                [view layoutIfNeeded];
                checkArtworkInk(view, close, scale);
                checkArtworkInk(view, clock, scale);
            }
        }
    }
    SGTitleHarnessLyricsClosed = NO;
    SGTitleHarnessMissingLines = YES;
    prefs[SGRKeyLandscapeInset] = @YES;
    for (NSNumber *right in @[@NO, @YES]) {
        prefs[SGRKeyLandscapeRight] = right;
        apply();
        CGRect frame = cover.frame;
        HARNESS_CHECK(cover.framed && !cover.layer.mask && frame.size.width == frame.size.height && frame.size.width > 0);
        HARNESS_CHECK(CGRectGetMinX(frame) > 47 && CGRectGetMaxX(frame) < 797 &&
                      CGRectGetMinY(frame) > CGRectGetMaxY(close.frame) && CGRectGetMaxY(frame) < 369);
        HARNESS_CHECK(right.boolValue ? CGRectGetMinX(frame) > 422 : CGRectGetMaxX(frame) < 422);
        HARNESS_CHECK(!close.layer.backgroundColor && !clock.layer.backgroundColor);
        HARNESS_CHECK(still.layer.cornerRadius > 0 && [still.layer.cornerCurve isEqual:kCACornerCurveContinuous] &&
                      cover.layer.shadowOpacity > 0 && cover.layer.shadowPath);
    }
    CGRect card = cover.frame;
    prefs[SGRKeyPlayerCoverShape] = @1;
    apply();
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, card) && still.layer.cornerRadius == 0);
    prefs[SGRKeyPlayerCoverShape] = @0;
    prefs[SGRKeyPlayerCoverSize] = @80;
    apply();
    HARNESS_CHECK(fabs(cover.bounds.size.width - card.size.width * 0.8) < 0.5 && still.layer.cornerRadius > 0);
    prefs[SGRKeyPlayerCoverCD] = @YES;
    apply();
    UIView *disc = field(@"cd");
    HARNESS_CHECK(disc && cover.framed && !cover.layer.mask && CGRectContainsRect(card, CGRectUnion(disc.frame, cover.frame)));
    SGTitleHarnessMissingLines = NO;
    prefs[SGRKeyLandscapeProgress] = prefs[SGRKeyLandscapeClock] = @YES;
    prefs[SGRKeyLandscapeButton1] = @1;
    apply();
    UIView *bar = field(@"scrubber");
    HARNESS_CHECK(!field(@"cd") && bar.superview == view && !bar.hidden &&
                  CGRectGetMinY(cover.frame) > CGRectGetMaxY([field(@"clock") frame]) &&
                  CGRectGetMaxY(cover.frame) < CGRectGetMinY(bar.frame));
    SGTitleHarnessMissingLines = YES;
    prefs[SGRKeyLandscapeCinema] = @YES;
    apply();
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, view.bounds) && !field(@"cd") && !cover.framed && !cover.layer.mask);
    HARNESS_CHECK(!close.layer.backgroundColor && !clock.layer.backgroundColor);
    [prefs removeAllObjects];
    prefs[SGRKeyPlayerCoverCD] = @NO;
    apply();
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, full) && cover.layer.mask && !cover.framed && !cover.layer.shadowPath);
    screen = nil;
}

static void checkVoice(UIImageView *still) {
    UIView *marquee = [[_TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel alloc] initWithFrame:CGRectMake(0, 0, 220, 40)];
    marquee.traitOverrides.displayScale = 3;
    marquee.accessibilityIdentifier = @"now-playing-title-label";
    UILabel *label = [[UILabel alloc] initWithFrame:marquee.bounds];
    label.attributedText = [[NSAttributedString alloc] initWithString:@"Song A"];
    [marquee addSubview:label];
    [marquee setNeedsLayout];
    [marquee layoutIfNeeded];
    UIImage *song = still.image;
    SGMarqueeLabel *title = field(@"title"), *artist = field(@"artist");
    UIView *scrubber = field(@"scrubber");
    UIView *stage = field(@"stage");
    check(stage.superview && stage.alpha == 1, @"the song's lines are open before speech");
    SGPlayerSetVoice(YES);
    check([label.text isEqual:@"DJ"], @"pre-song DJ replaces the host's song marquee");
    check([title.text isEqual:@"DJ"] && !artist.text.length && !scrubber.userInteractionEnabled &&
          !stage.superview && still.image && still.image != song, @"landscape presents the DJ without lines, artist or seeking");
    SGPlayerSetVoice(NO);
    check([label.text isEqual:@"Song A"] && still.image == song && scrubber.userInteractionEnabled &&
          stage.superview && stage.alpha == 1, @"the same song, lines, artwork and seeking return after speech");
    textIs(@"Song A", @"Artist A", @"landscape restores song metadata without a new track report");
}

static void runChecks(void) {
    Method category = class_getInstanceMethod(UIApplication.class, @selector(preferredContentSizeCategory));
    IMP large = imp_implementationWithBlock(^UIContentSizeCategory(id app) { return UIContentSizeCategoryExtraExtraExtraLarge; });
    IMP original = method_getImplementation(category);
    for (NSUInteger actions = 0; actions <= 2; actions++) {
    if (actions) method_setImplementation(category, large);
    for (int mode = 0; mode < 3; mode++) for (int bare = 0; bare <= 1; bare++) {
        checkLayout(CGSizeMake(852, 393), UIEdgeInsetsMake(0, 59, 21, 59), mode == 2, mode == 1, bare, actions, YES);
        checkLayout(CGSizeMake(812, 375), UIEdgeInsetsMake(0, 44, 21, 0), mode == 2, mode == 1, bare, actions, YES);
        checkLayout(CGSizeMake(667, 375), UIEdgeInsetsZero, mode == 2, mode == 1, bare, actions, YES);
        if (actions) checkLayout(CGSizeMake(844, 390), UIEdgeInsetsMake(0, 47, 21, 47), mode == 2, mode == 1, bare, actions, NO);
    }
    }
    method_setImplementation(category, original);
    imp_removeBlock(large);
    checkInsetArtwork();
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerBackground:@(SGRPlayerBackgroundBlack)} forName:NSArgumentDomain];
    puts("PASS 66 landscape safe-area layouts");
    extern UIImage *SGTitleHarnessArtwork;
    extern NSString *SGTitleHarnessArtworkOwner;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 3;
    SGTitleHarnessArtwork = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8) format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 8, 8));
    }];
    SGTitleHarnessArtworkOwner = @"spotify:track:A";
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    SGTitleHarnessMissingLines = YES;
    screen = [SGRLandscapeLyricsController new];
    [screen loadViewIfNeeded];
    screen.view.traitOverrides.displayScale = 3;
    screen.view.frame = CGRectMake(0, 0, 844, 390);
    [screen.view layoutIfNeeded];
    UIView *cover = field(@"cover");
    UIImageView *still = [cover valueForKey:@"_still"];
    UIView *disc = field(@"cd");
    HARNESS_CHECK(disc && disc.superview == cover.superview);
    SGRArtworkField *backdrop = field(@"field");
    UIView *black = backdrop.subviews.lastObject;
    check(black.tag == SGRPlayerBackgroundBlack && CGRectEqualToRect(black.frame, backdrop.bounds),
          @"black background resizes behind the CD");
    SGTitleHarnessMissingLines = NO;
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    [screen.view layoutIfNeeded];
    UIView *titleView = field(@"title");
    HARNESS_CHECK(!disc.superview && CGRectGetHeight(cover.frame) == 390 &&
                  CGRectGetMaxX(cover.frame) < CGRectGetMinX([titleView convertRect:titleView.bounds toView:screen.view]));
    checkVoice(still);
    CGRect split = cover.frame;
    UIView *stage = field(@"stage");
    SGTitleHarnessLoading = YES;
    [screen showLyrics];
    HARNESS_CHECK(stage.superview && CGRectEqualToRect(cover.frame, split));
    SGTitleHarnessLoading = NO;
    SGTitleHarnessMissingLines = YES;
    [screen showLyrics];
    HARNESS_CHECK(!stage.superview && field(@"cd") && CGRectContainsRect(split, cover.frame));
    SGTitleHarnessMissingLines = NO;
    SGTitleHarnessLoading = YES;
    [screen showLyrics];
    HARNESS_CHECK(stage.superview && CGRectEqualToRect(cover.frame, split));
    SGTitleHarnessLyricsClosed = YES;
    [screen showLyrics];
    HARNESS_CHECK(!stage.superview && field(@"cd") && CGRectContainsRect(split, cover.frame));
    SGTitleHarnessLoading = SGTitleHarnessLyricsClosed = NO;
    [screen showLyrics];
    check(stage.superview && CGRectEqualToRect(cover.frame, split), @"loading stays split; confirmed none and closed use bare mode");
    id oldPixels = backdrop.layer.contents;
    HARNESS_CHECK(still.image == SGTitleHarnessArtwork && oldPixels);
    UIImage *artA = SGTitleHarnessArtwork;
    SGTitleHarnessState(@"spotify:track:pendingB", @"Song Pending B", @"Artist Pending B", NO);
    check(still.image == artA && backdrop.layer.contents == oldPixels,
          @"delayed track B retains A's cover and backdrop");
    SGTitleHarnessArtwork = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8) format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.blueColor setFill]; UIRectFill(CGRectMake(0, 0, 8, 8));
    }];
    SGTitleHarnessArtworkOwner = @"spotify:track:pendingB";
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    check(still.image == SGTitleHarnessArtwork && backdrop.layer.contents == (__bridge id)SGTitleHarnessArtwork.CGImage &&
          backdrop.layer.contents != oldPixels, @"B's publication replaces both landscape images");
    SGTitleHarnessState(@"spotify:track:no-source", @"No source", @"Artist", NO);
    check(!still.image && !backdrop.layer.contents && black.superview == backdrop && backdrop.backdropCovered,
          @"a missing source clears both images but preserves the black background");
    SGTitleHarnessArtwork = artA;
    SGTitleHarnessArtworkOwner = @"spotify:track:A";
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    HARNESS_CHECK(still.image == artA && backdrop.layer.contents == oldPixels);
    SGTitleHarnessClearState();
    check(!still.image && !backdrop.layer.contents, @"cleared playback removes both images while Kit still holds A");
    SGTitleHarnessState(@"spotify:track:A", @"Song A", @"Artist A", NO);
    HARNESS_CHECK(still.image == artA && backdrop.layer.contents == oldPixels);
    SGTitleHarnessArtwork = nil;
    SGTitleHarnessArtworkOwner = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    check(!still.image && !backdrop.layer.contents, @"revoked artwork removes the cover and resets its field");
    textIs(@"Song A", @"Artist A", @"viewDidLoad displays original metadata");
    SGTitleHarnessAnswer(@"A", @"번역 A", @"가수 A");
    textIs(@"Song A", @"Artist A", @"provider answer alone cannot update labels before notification");
    asyncTitle(@"A", ^{ afterVisibleCompletion(); });
}
static void coldPlayerTitle(void) {
    SGTitleHarnessState(@"spotify:track:cold", @"Song - Live", @"Band", NO);
    UILabel *title = [UILabel new];
    title.accessibilityIdentifier = @"now-playing-title-label";
    title.text = @"Song - Live";
    UIView *unit = [UIView new];
    [unit addSubview:title];
    SGRShownTitleWatch(unit);
    HARNESS_CHECK([title.text isEqual:@"Song - Live"]);
    SGTitleHarnessSimplify(YES);
    post(SGSimplifyTitlesDidChangeNotification, nil);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![title.text isEqual:@"Song"]) HARNESS_FAIL(@"Enabling simplification did not refresh the player's title");
        SGTitleHarnessSimplify(NO);
        post(SGSimplifyTitlesDidChangeNotification, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK([title.text isEqual:@"Song - Live"]);
            SGTitleHarnessAnswer(@"cold", @"Translated song", @"Band");
            SGTitleHarnessUseTranslations(YES);
            post(SGTitleTranslationSettingsDidChangeNotification, nil);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK([title.text isEqual:@"Translated song"]);
                runChecks();
            });
        });
    });
}
@interface SGTitleCheckApp : UIResponder <UIApplicationDelegate>
@end
@implementation SGTitleCheckApp
- (UIInterfaceOrientationMask)application:(UIApplication *)app supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    UIViewController *top = window.rootViewController.presentedViewController;
    return top && !(top.supportedInterfaceOrientations & UIInterfaceOrientationMaskPortrait)
        ? UIInterfaceOrientationMaskLandscape : UIInterfaceOrientationMaskPortrait;
}
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
        fputs("FAIL landscape title checks timed out\n", stderr);
        exit(1);
    });
    return YES;
}
@end
@interface SGTitleCheckScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation SGTitleCheckScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    extern void checkSkins(UIWindowScene *scene);
    if (getenv("CHECK_SKINS")) dispatch_async(dispatch_get_main_queue(), ^{ checkSkins((UIWindowScene *)scene); });
    else if (getenv("LANDSCAPE_DEVICE")) dispatch_async(dispatch_get_main_queue(), ^{ checkLandscapeLifecycle((UIWindowScene *)scene); });
    else dispatch_async(dispatch_get_main_queue(), ^{ coldPlayerTitle(); });
}
@end
int main(int argc, char **argv) {
    if (getenv("LANDSCAPE_DEVICE")) {
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyLyricsLandscape:@NO, SGRKeyPlayerLandscape:@NO}
                                                      forName:NSArgumentDomain];
    }
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGTitleCheckApp.class)); }
}
