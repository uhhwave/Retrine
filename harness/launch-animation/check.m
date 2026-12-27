#import "SGLaunchAnimation.h"
#import "SGLaunchAnimationSettings.h"
#import "Core/SGCore.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "../harness-wait.h"
#import "../reduce-motion-fixture.h"

#pragma mark - Minimal Settings / Core / Player Stubs

@implementation SGPage @end
@implementation SGModRow @end
@implementation SGModSection @end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = title;
        _sections = sections;
    }
    return self;
}
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections { _sections = sections; }
- (void)refreshVisibility {}
- (void)tick {}
- (void)leadWithPreview:(UIView *)preview below:(NSArray<UIView *> *)below {}
- (BOOL)previewStays { return NO; }
- (void)ringInPreview:(UIView *(^)(void))part {}
- (CGFloat)layOutHeaderForWidth:(CGFloat)width { return 0; }
- (void)revealRowTitled:(NSString *)title {}
- (void)revealRowTitled:(NSString *)title identifier:(NSString *)identifier {}
@end

NSString *SGL(NSString *key, NSString *english) { return english; }
UIColor *SGAccentMark(void) { return UIColor.systemGreenColor; }
SGModRow *SGPageRow(NSString *name, UIViewController *(^makePage)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = name;
    row.page = makePage;
    return row;
}
SGModRow *SGActionRow(NSString *name, NSString *subtitle, dispatch_block_t action) {
    SGModRow *row = [SGModRow new];
    row.title = name;
    row.subtitle = subtitle;
    row.action = action;
    return row;
}
SGModSection *SGSection(NSString *name, NSArray *rows) {
    SGModSection *section = [SGModSection new];
    section.title = name;
    section.rows = rows;
    return section;
}
SGModSection *SGNotedSection(NSString *name, NSArray *rows, NSString *footer) {
    SGModSection *section = SGSection(name, rows);
    section.footer = footer;
    return section;
}
SGModRow *SGAppliesAtOnce(SGModRow *row) { row.appliesAtOnce = YES; return row; }
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) { row.searchIdentifier = identifier; return row; }
SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords) { row.searchKeywords = keywords; return row; }
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) { row.symbol = symbol; return row; }
SGModRow *SGWithPartSymbol(SGModRow *row, NSString *symbol) { row.showsSymbol = YES; return SGWithSymbol(row, symbol); }

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGNativeUI(void) { return NO; }
UIVisualEffect *SGGlassEffect(void) { return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]; }

NSNotificationName const SGPlayingArtworkDidChange = @"spotifyglass.redesign.nowPlayingArtworkDidChange";
NSNotificationName const SGCurrentArtworkDidChange = @"SGCurrentArtworkDidChange";
static UIImage *stubArtwork;
static NSString *stubTrackURI;
static NSString *stubIdentity;
UIImage *SGCurrentArtwork(void) { return stubArtwork; }
UIImage *SGDisplayedArtwork(NSString **trackURI, NSString **identity) {
    if (trackURI) *trackURI = stubTrackURI;
    if (identity) *identity = stubIdentity;
    return stubArtwork;
}

#pragma mark - Helpers

static UIImage *makeSolidImage(CGSize size, UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:CGRectMake(0, 0, size.width, size.height)];
    }];
}

static void resetPrefs(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:SGKeyLaunchAnimationStyle];
    [defaults removeObjectForKey:SGKeyStock];
    SGPrefsChanged();
}

#pragma mark - Unit Checks

static void checkPreferencesAndShuffle(void) {
    HARNESS_CHECK([SGKeyLaunchAnimationStyle hasPrefix:@"spotifyglass."]);
    resetPrefs();
    HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleNone);

    // Round-trip every one of the 8 styles.
    for (NSInteger raw = 0; raw < SGLaunchAnimationStyleCount; raw++) {
        SGSetLaunchAnimationStyle((SGLaunchAnimationStyle)raw);
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == (SGLaunchAnimationStyle)raw);
        HARNESS_CHECK(SGLaunchAnimationStyleName((SGLaunchAnimationStyle)raw).length > 0);
        HARNESS_CHECK(SGLaunchAnimationStyleDetail((SGLaunchAnimationStyle)raw).length > 0);
        HARNESS_CHECK(SGLaunchAnimationStyleSymbol((SGLaunchAnimationStyle)raw).length > 0);
    }

    // Invalid stored values clamp safely to None.
    for (NSNumber *bad in @[@(-99), @(-1), @(SGLaunchAnimationStyleCount), @42]) {
        SGSetInt(SGKeyLaunchAnimationStyle, bad.integerValue);
        HARNESS_CHECK(SGLaunchAnimationSanitizeStyle(bad.integerValue) == SGLaunchAnimationStyleNone);
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleNone);
    }

    // Launch policy checks.
    HARNESS_CHECK(!SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyleNone, NO, NO));
    HARNESS_CHECK(!SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyleGlass, YES, NO));
    HARNESS_CHECK(!SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyleGlass, NO, YES));
    for (NSNumber *entry in SGLaunchAnimationAllStyles()) {
        SGLaunchAnimationStyle s = (SGLaunchAnimationStyle)entry.integerValue;
        HARNESS_CHECK(SGLaunchAnimationShouldPlayForLaunch(s, NO, NO) == (s != SGLaunchAnimationStyleNone));
    }

    // Deterministic Shuffle coverage of all 6 animated styles (never Shuffle or None).
    NSMutableSet<NSNumber *> *covered = [NSMutableSet set];
    for (uint32_t idx = 0; idx < 6; idx++) {
        SGLaunchAnimationStyle resolved = SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleShuffle, ^uint32_t(uint32_t bound) {
            HARNESS_CHECK(bound == 6);
            return idx;
        });
        HARNESS_CHECK(resolved != SGLaunchAnimationStyleShuffle && resolved != SGLaunchAnimationStyleNone);
        [covered addObject:@(resolved)];
    }
    HARNESS_CHECK(covered.count == 6);

    // Random Shuffle never selects Shuffle or None.
    for (NSInteger i = 0; i < 200; i++) {
        SGLaunchAnimationStyle resolved = SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleShuffle, nil);
        HARNESS_CHECK(resolved != SGLaunchAnimationStyleShuffle && resolved != SGLaunchAnimationStyleNone);
        HARNESS_CHECK(resolved >= SGLaunchAnimationStyleGlass && resolved <= SGLaunchAnimationStyleDrops);
    }

    // Non-shuffle styles resolve to themselves.
    HARNESS_CHECK(SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleVinyl, nil) == SGLaunchAnimationStyleVinyl);
    HARNESS_CHECK(SGLaunchAnimationResolveStyle(SGLaunchAnimationStyleNone, nil) == SGLaunchAnimationStyleNone);
}

static void checkArtworkCache(dispatch_block_t done) {
    SGLaunchArtworkClearCache();
    HARNESS_CHECK(SGLaunchArtworkLoadCachedImage() == nil);
    NSURL *url = SGLaunchArtworkCacheURL();
    HARNESS_CHECK([url.lastPathComponent isEqualToString:@"RetrineLaunchArtwork.jpg"]);
    HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:url.path]);

    UIImage *large = makeSolidImage(CGSizeMake(600, 400), UIColor.systemTealColor);
    SGLaunchArtworkPersistImage(large, @"track:alpha#1", ^{
        HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:url.path]);
        UIImage *loaded = SGLaunchArtworkLoadCachedImage();
        HARNESS_CHECK(loaded != nil);
        HARNESS_CHECK(loaded.size.width <= 256.0 && loaded.size.height <= 256.0);
        HARNESS_CHECK((NSInteger)loaded.size.width == 256 && (NSInteger)loaded.size.height == 171);

        NSDictionary *attrsBefore = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
        NSNumber *inodeBefore = attrsBefore[NSFileSystemFileNumber];

        // Duplicate write with same identity must skip writing.
        SGLaunchArtworkPersistImage(large, @"track:alpha#1", ^{
            NSDictionary *attrsSame = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
            HARNESS_CHECK([attrsSame[NSFileSystemFileNumber] isEqual:inodeBefore]);

            // New artwork with a new identity overwrites atomically.
            UIImage *square = makeSolidImage(CGSizeMake(512, 512), UIColor.systemOrangeColor);
            SGLaunchArtworkPersistImage(square, @"track:beta#2", ^{
                UIImage *updated = SGLaunchArtworkLoadCachedImage();
                HARNESS_CHECK(updated != nil && (NSInteger)updated.size.width == 256 && (NSInteger)updated.size.height == 256);

                // Notification observer captures playing artwork automatically.
                stubArtwork = makeSolidImage(CGSizeMake(300, 300), UIColor.systemPurpleColor);
                stubTrackURI = @"spotify:track:gamma";
                stubIdentity = @"track:gamma#3";
                [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];

                HarnessWhen(@"observer persisted notification artwork", ^BOOL {
                    NSData *data = [NSData dataWithContentsOfURL:url];
                    return data.length > 0;
                }, ^{
                    UIImage *reloaded = SGLaunchArtworkLoadCachedImage();
                    HARNESS_CHECK(reloaded != nil && (NSInteger)reloaded.size.width == 256);
                    stubArtwork = nil;
                    stubTrackURI = nil;
                    stubIdentity = nil;
                    done();
                });
            });
        });
    });
}

static void checkSettingsUI(UIWindow *window, dispatch_block_t done) {
    resetPrefs();
    SGModRow *entry = [NSClassFromString(@"SGLaunchAnimationSettings") settingsRow];
    HARNESS_CHECK(entry != nil);
    HARNESS_CHECK([entry.title isEqualToString:@"Launch animation"]);
    HARNESS_CHECK([entry.symbol isEqualToString:@"wand.and.stars"]);
    HARNESS_CHECK(entry.appliesAtOnce);
    HARNESS_CHECK([entry.searchIdentifier isEqualToString:SGKeyLaunchAnimationStyle]);
    HARNESS_CHECK([entry.searchKeywords containsString:@"vinyl"] && [entry.searchKeywords containsString:@"glass"]);
    HARNESS_CHECK([entry.value() isEqualToString:@"None"]);

    SGModPage *page = (SGModPage *)entry.page();
    HARNESS_CHECK([page isKindOfClass:SGModPage.class]);
    [page loadViewIfNeeded];
    UIBarButtonItem *navPreview = page.navigationItem.rightBarButtonItem;
    HARNESS_CHECK(navPreview != nil && [navPreview.title isEqualToString:@"Preview"]);

    HARNESS_CHECK(page.sections.count == 2);
    NSArray<SGModRow *> *styleRows = page.sections[0].rows;
    HARNESS_CHECK(styleRows.count == (NSUInteger)SGLaunchAnimationStyleCount);
    NSArray<NSNumber *> *expectedOrder = SGLaunchAnimationAllStyles();

    for (NSUInteger i = 0; i < styleRows.count; i++) {
        SGModRow *row = styleRows[i];
        SGLaunchAnimationStyle style = (SGLaunchAnimationStyle)expectedOrder[i].integerValue;
        HARNESS_CHECK(row.appliesAtOnce && row.showsSymbol && row.symbol.length > 0);
        HARNESS_CHECK(row.title.length > 0 && row.subtitle.length > 0 && row.action != nil && row.checked != nil);

        row.action();
        HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == style);
        HARNESS_CHECK([entry.value() isEqualToString:SGLaunchAnimationStyleName(style)]);

        NSUInteger checkedCount = 0;
        for (NSUInteger j = 0; j < styleRows.count; j++) {
            if (styleRows[j].checked()) {
                checkedCount++;
                HARNESS_CHECK(j == i);
            }
        }
        HARNESS_CHECK(checkedCount == 1);
    }

    // Select Glass and trigger the Preview row + verify live overlay presentation & cleanup.
    styleRows[0].action();
    HARNESS_CHECK(SGLaunchAnimationCurrentStyle() == SGLaunchAnimationStyleGlass);
    NSUInteger subviewsBefore = window.subviews.count;
    SGModRow *previewRow = page.sections[1].rows.firstObject;
    HARNESS_CHECK(previewRow && previewRow.action && previewRow.appliesAtOnce);
    previewRow.action();
    HARNESS_CHECK(window.subviews.count == subviewsBefore + 1);
    UIView *previewOverlay = window.subviews.lastObject;
    HARNESS_CHECK(!previewOverlay.userInteractionEnabled && previewOverlay.accessibilityElementsHidden);

    HarnessWhen(@"settings preview overlay cleaned up", ^BOOL {
        return previewOverlay.superview == nil;
    }, done);
}

static void checkAllStylesPresentation(UIWindow *window, NSArray<NSNumber *> *styles, NSUInteger index, dispatch_block_t done) {
    if (index >= styles.count) {
        done();
        return;
    }
    SGLaunchAnimationStyle style = (SGLaunchAnimationStyle)styles[index].integerValue;
    // Test Last played & Vinyl with absent cache on first pass to confirm graceful fallback.
    if (style == SGLaunchAnimationStyleLastPlayed) SGLaunchArtworkClearCache();

    __block BOOL completed = NO;
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, style, YES, nil, ^{
        completed = YES;
    });
    HARNESS_CHECK(overlay != nil);
    HARNESS_CHECK(overlay.superview == window);
    HARNESS_CHECK(!overlay.userInteractionEnabled);
    HARNESS_CHECK(overlay.accessibilityElementsHidden);

    HarnessWhen([NSString stringWithFormat:@"style %ld cleaned up", (long)style], ^BOOL {
        return completed && overlay.superview == nil;
    }, ^{
        checkAllStylesPresentation(window, styles, index + 1, done);
    });
}

static void checkReduceMotionAndReplacement(UIWindow *window, dispatch_block_t done) {
    // 1. Reduce Motion skips cold-launch overlay completely.
    harnessMotion = reduceMotion;
    __block BOOL skippedCallback = NO;
    UIView *skipped = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleVinyl, NO, nil, ^{
        skippedCallback = YES;
    });
    HARNESS_CHECK(skipped == nil && skippedCallback);

    // 2. Reduce Motion allows calm Preview overlay and cleans up.
    __block BOOL previewDone = NO;
    UIView *calm = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleVinyl, YES, nil, ^{
        previewDone = YES;
    });
    HARNESS_CHECK(calm != nil && calm.superview == window && !calm.userInteractionEnabled);

    HarnessWhen(@"reduce motion preview cleaned up", ^BOOL {
        return previewDone && calm.superview == nil;
    }, ^{
        harnessMotion = allowMotion;

        // 3. None skips cold-launch overlay completely even when Reduce Motion is off.
        __block BOOL noneSkipped = NO;
        UIView *noneLaunch = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleNone, NO, nil, ^{
            noneSkipped = YES;
        });
        HARNESS_CHECK(noneLaunch == nil && noneSkipped);

        // 4. Rapid second Preview replaces the first cleanly without stacking.
        __block BOOL firstFinished = NO;
        __block BOOL secondFinished = NO;
        UIView *first = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleWaves, YES, nil, ^{
            firstFinished = YES;
        });
        HARNESS_CHECK(first != nil && first.superview == window);
        UIView *second = SGLaunchAnimationPresentOnWindow(window, SGLaunchAnimationStyleDrops, YES, nil, ^{
            secondFinished = YES;
        });
        HARNESS_CHECK(firstFinished && first.superview == nil);
        HARNESS_CHECK(second != nil && second.superview == window);

        HarnessWhen(@"replacement overlay cleaned up", ^BOOL {
            return secondFinished && second.superview == nil;
        }, done);
    });
}

static void runChecks(UIWindow *window) {
    // Cold-launch observer was armed with Glass before UIApplicationMain.
    // Wait until cold-launch overlay finishes and cleans up, then verify no replay on reactivation.
    HarnessWhen(@"cold-launch overlay finished", ^BOOL {
        return window.subviews.count == 1;
    }, ^{
        NSUInteger baseCount = window.subviews.count;
        HARNESS_CHECK(!SGLaunchAnimationTriggerColdLaunchIfNeeded(window));
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:window.windowScene];
        HARNESS_CHECK(window.subviews.count == baseCount);

        checkPreferencesAndShuffle();
        checkArtworkCache(^{
            checkReduceMotionAndReplacement(window, ^{
                checkAllStylesPresentation(window, SGLaunchAnimationAllStyles(), 0, ^{
                    checkSettingsUI(window, ^{
                        resetPrefs();
                        SGLaunchArtworkClearCache();
                        puts("launch-animation: prefs, shuffle, cache, 8 styles, reduce-motion and settings passed");
                        exit(0);
                    });
                });
            });
        });
    });
}

#pragma mark - Catalyst Scene

@interface LaunchAnimationScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation LaunchAnimationScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.traitOverrides.displayScale = 1;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    HarnessWhen(@"active scene", ^BOOL {
        return UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
               scene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        runChecks(self.window);
    });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        harnessMotion = allowMotion;
        resetPrefs();
        SGSetLaunchAnimationStyle(SGLaunchAnimationStyleGlass);
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
