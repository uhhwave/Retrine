// Retrine Settings > Appearance as App/Pages.m builds it, with the real rows of either look's accent
// (Native/Appearance/AppearanceSettings.m, Redesigned/Kit/SGRAppearanceSettings.m), the font rows and their import
// (Shared/Fonts/FontImport.m) and the Settings/ framework, stubs.m for the hooks. The launch line sets the keys up
// and then plays actions, one every 0.9 s from 1 s in; screenshot after.
//
//     ./build.sh && xcrun simctl install <udid> build/AppearancePageHarness.app
//     xcrun simctl launch --console-pty <udid> com.vojta.appearancepageharness [setup...] [action...]
//
// Setup: keep (the stored settings stay; otherwise every spotifyglass.accent / .redesign.accent / .font key is
// cleared first), redesign (the redesign's rows), albums (the redesign's Albums page instead), pictures (a test page:
// picture rows of four and six cards, the second waiting on a switch, both counted in the restart bar), looks (every
// pair of drawings an ⓘ shows, in the order of SGRMiniatures.h), narrow (a
// window 375 pt wide, the smallest iPhone's), accent=<hex|-1>, raccent=<hex|-1>, font=<n>.
// Actions: swatch=<n> (the redesign's nth accent circle tapped), open=<section>.<row> (the row's menu opened as a tap does), menu=<section>.<row>:<n> (its nth item
// picked), select=<section>.<row> (a tap on the row), color=<hex> (the open picker moved there), confirm (its
// checkmark), card=<section>.<row>:<n> (a picture row's nth card tapped), show=<section>.<row> (scrolled to it), info=<section>.<row> (the row's ⓘ tapped), pick=<0|1> (Off or On in what it opened), close (the sheet dismissed without it), import=<path,path> (those files handed to the font import as
// Files would), dismiss (whatever is presented goes), dump (the stored keys and every row with what it reads).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-wait.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Core/SGViewTree.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Shared/TrackColors/TrackColorSettings.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Pages/Pages.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/Fonts/Fonts.h"
#import "App/SGFontPreview.h"

extern void (^harnessCover)(UIImage *);

@protocol SPTPageController <NSObject>
- (NSString *)spt_pageIdentifier;
- (NSURL *)spt_pageURI;
@end

@interface _TtC28ContainerUI_NavigationBarKit15SPNavigationBar : UINavigationBar
@property BOOL unknownContent;
@end
@implementation _TtC28ContainerUI_NavigationBarKit15SPNavigationBar
- (NSArray *)subviews {
    if (!_unknownContent) return super.subviews;
    NSMutableArray *views = super.subviews.mutableCopy;
    for (UIView *v in super.subviews)
        if ([v isKindOfClass:NSClassFromString(@"_UINavigationBarContentView")]) [views removeObjectIdenticalTo:v];
    return views;
}
@end
@interface SPNavigationController : UINavigationController @end
@implementation SPNavigationController @end
@interface SPTArtistAboutViewController : UIViewController @end
@implementation SPTArtistAboutViewController @end

@interface VisibilityPage : UIViewController @end
@implementation VisibilityPage
- (NSURL *)URI { return [NSURL URLWithString:@"spotify:internal:playlists:edit-profile-visibility"]; }
@end

__attribute__((objc_runtime_name("CreatorPages_ReleasesPageImpl.ReleasesViewController")))
@interface ReleasesPage : UIViewController @end
@implementation ReleasesPage @end

__attribute__((objc_runtime_name("Campfire_ChatPageImpl.ChatPageViewController")))
@interface ChatPage : UIViewController @end
@implementation ChatPage @end
@interface _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController : UIViewController @end
@implementation _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController @end
@interface _TtCOE15Campfire_ECMKitO19LegacyUI_ECMCoreKit10Components18MessageComposeView27MessageComposeViewContainer : UIView @end
@implementation _TtCOE15Campfire_ECMKitO19LegacyUI_ECMCoreKit10Components18MessageComposeView27MessageComposeViewContainer @end

static __weak UIView *barCard;
static CGFloat barShift;
UIView *SGRInlineGlassSource(CGFloat *shift) {
    *shift = barShift;
    return barShift ? barCard : nil;
}
CGRect SGRLegacyNowPlayingTouchRect(UIView *host) { return [barCard convertRect:barCard.bounds toView:host]; }

static void findViews(UIView *root, Class kind, NSMutableArray *found) {
    if ([root isKindOfClass:kind]) [found addObject:root];
    for (UIView *sub in root.subviews) findViews(sub, kind, found);
}

static UIView *legacyBarFixture(NSString *name, CGRect frame) {
    Class cls = NSClassFromString(name);
    if (!cls) {
        cls = objc_allocateClassPair(UIView.class, name.UTF8String, 0);
        objc_registerClassPair(cls);
    }
    return [[cls alloc] initWithFrame:frame];
}

static NSInteger hex(NSString *text) {
    return [text isEqualToString:@"-1"] ? -1 : (NSInteger)strtol(text.UTF8String, NULL, 16);
}

@interface UITableView (MenuReorder)
- (BOOL)_beginReorderingForCell:(UITableViewCell *)cell touch:(UITouch *)touch;
- (void)_draggingReorderingCell:(UITableViewCell *)cell yDelta:(CGFloat)delta touch:(UITouch *)touch;
- (void)_endReorderingForCell:(UITableViewCell *)cell wasCancelled:(BOOL)cancelled animated:(BOOL)animated;
@end
@interface UITouch (MenuReorder)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)_setLocationInWindow:(CGPoint)point resetPrevious:(BOOL)reset;
@end

static void whenMenuRowVisible(UITableView *table, NSIndexPath *path, dispatch_block_t next) {
    HarnessWhen([NSString stringWithFormat:@"menu section %ld row %ld visible", (long)path.section, (long)path.row], ^BOOL {
        if (@available(iOS 17.4, *)) {
            if (table.scrollAnimating) return NO;
        }
        return [table.indexPathsForVisibleRows containsObject:path] && [table cellForRowAtIndexPath:path].window;
    }, next);
}

static void showMenuRow(UITableView *table, NSIndexPath *path, dispatch_block_t next) {
    HarnessWhen(@"menu editor mounted", ^BOOL {
        return table.window.windowScene && !CGRectIsEmpty(table.bounds);
    }, ^{
        [table layoutIfNeeded];
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        whenMenuRowVisible(table, path, next);
    });
}

static void tapMenuRow(UITableView *table, NSIndexPath *from, NSIndexPath *to, dispatch_block_t next) {
    showMenuRow(table, from, ^{
        [table.delegate tableView:table didSelectRowAtIndexPath:from];
        whenMenuRowVisible(table, to, next);
    });
}

static void checkMenuRow(UITableView *table, NSIndexPath *path, NSString *symbol) {
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    HARNESS_CHECK(cell.window && [table.visibleCells containsObject:cell]);
    CGRect frame = [cell convertRect:cell.bounds toView:table];
    CGRect row = [table rectForRowAtIndexPath:path];
    if (CGRectGetMinY(frame) != CGRectGetMinY(row) || CGRectGetMaxY(frame) != CGRectGetMaxY(row))
        HARNESS_FAIL(@"%@ cell %@ expected %@", path, NSStringFromCGRect(frame), NSStringFromCGRect(row));
    CGRect header = [table rectForHeaderInSection:path.section];
    if (path.section) {
        CGRect previousFooter = [table rectForFooterInSection:path.section - 1];
        HARNESS_CHECK(CGRectGetMaxY(previousFooter) <= CGRectGetMinY(header));
    }
    HARNESS_CHECK(CGRectGetMaxY(header) <= CGRectGetMinY(frame));
    CGRect footer = [table rectForFooterInSection:path.section];
    if (!CGRectIsEmpty(footer)) HARNESS_CHECK(CGRectGetMaxY(frame) <= CGRectGetMinY(footer));
    UIImage *image = ((UIListContentConfiguration *)cell.contentConfiguration).image;
    HARNESS_CHECK([image isEqual:[UIImage systemImageNamed:symbol withConfiguration:image.configuration]]);
}

static void dragMenuRow(UITableView *table, NSIndexPath *from, CGFloat y, dispatch_block_t next) {
    UITableViewCell *cell = [table cellForRowAtIndexPath:from];
    UIView *grip = SGFirstView(cell, ^BOOL(UIView *view) {
        return [view isKindOfClass:NSClassFromString(@"UITableViewCellReorderControl")];
    });
    HARNESS_CHECK(grip.window && !grip.hidden);
    CGPoint handle = [grip convertPoint:CGPointMake(CGRectGetMidX(grip.bounds), CGRectGetMidY(grip.bounds)) toView:table.window];
    HARNESS_CHECK([[table.window hitTest:handle withEvent:nil] isDescendantOfView:grip]);
    UITouch *touch = [UITouch new];
    [touch setWindow:table.window];
    [touch setView:grip];
    [touch _setLocationInWindow:handle resetPrevious:YES];
    CGFloat delta = y - CGRectGetMidY([table rectForRowAtIndexPath:from]);
    HARNESS_CHECK([table _beginReorderingForCell:cell touch:touch]);
    // Cross the section boundary gradually, then drop off-center to animate the snap into place.
    const NSInteger frames = 60;
    __block NSInteger frame = 0;
    [NSTimer scheduledTimerWithTimeInterval:1.0 / frames repeats:YES block:^(NSTimer *timer) {
        frame++;
        [touch _setLocationInWindow:CGPointMake(handle.x, handle.y + delta * frame / frames) resetPrevious:NO];
        [table _draggingReorderingCell:cell yDelta:delta / frames touch:touch];
        if (frame != frames) return;
        [timer invalidate];
        [CATransaction begin];
        [CATransaction setCompletionBlock:^{
            HarnessWhen(@"menu drop settled", ^BOOL {
                for (UITableViewCell *v in table.visibleCells) if (v.layer.animationKeys.count) return NO;
                return !table.hasUncommittedUpdates;
            }, next);
        }];
        [table _endReorderingForCell:cell wasCancelled:NO animated:YES];
        [CATransaction commit];
    }];
}

static void checkMore(UITableView *table, NSArray *order) {
    NSArray *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyPlayerMenuLayout][@"more"];
    if (![stored isEqual:order]) HARNESS_FAIL(@"More: %@ expected %@", stored, order);
    HARNESS_CHECK([table numberOfRowsInSection:1] == (NSInteger)order.count);
    CGFloat top = CGRectGetMaxY([table rectForHeaderInSection:1]);
    for (NSInteger i = 0; i < (NSInteger)order.count; i++) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:i inSection:1];
        checkMenuRow(table, path, @"eye.slash");
        CGRect row = [table rectForRowAtIndexPath:path];
        HARNESS_CHECK(CGRectGetMinY(row) == top);
        top = CGRectGetMaxY(row);
    }
}

static CGFloat moreDrop(UITableView *table) {
    CGRect first = [table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    return CGRectGetMinY(first) + CGRectGetHeight(first) / 4;
}

static SGModRow *thumbed(SGModRow *row) {
    row.thumbnail = ^UIImage *(CGSize size) { return SGRMiniatureImage(SGRMiniatureTrackNumbers, size); };
    return row;
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end

@implementation AppDelegate

- (void)checkAppearance:(BOOL)native {
    extern NSUInteger legacyBackdrops;
    HARNESS_CHECK(SGNativeUI() == native && SGRedesignedUIStored() && SGFlag(SGKeyLegacyGlass, NO));
    UITableView *table = self.table;
    NSIndexPath *firstGlass = [NSIndexPath indexPathForRow:0 inSection:1];
    UITableViewCell *row = [table.dataSource tableView:table cellForRowAtIndexPath:firstGlass];
    NSString *title = ((UIListContentConfiguration *)row.contentConfiguration).text;
    HARNESS_CHECK([title isEqual:native ? @"Legacy Liquid Glass" : @"Glass material"]);
    if (native) {
        UIView *pane = SGGlassFor([UIView new], @selector(checkAppearance:));
        HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && [((UIVisualEffectView *)pane).effect isKindOfClass:UIBlurEffect.class]);
    } else if (@available(iOS 26, *)) {
        UIGlassEffect *effect = (id)SGRGlassEffect();
        HARNESS_CHECK([effect isKindOfClass:UIGlassEffect.class] && !effect.interactive && effect.tintColor);
    }
    HARNESS_CHECK(!legacyBackdrops);
    puts("PASS appearance");
    exit(0);
}

- (void)checkMenuEditor {
    self.window.traitOverrides.displayScale = 2;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:SGRKeyPlayerMenuLayout];
    SGModRow *editor = nil, *icons = nil;
    for (SGModSection *section in SGRAppearanceSections()) if ([section.title isEqual:@"Menus"]) {
        for (SGModRow *row in section.rows) {
            if ([row.title isEqual:@"Player menu"]) editor = row;
            if ([row.title isEqual:@"Show menu icons"]) icons = row;
        }
    }
    HARNESS_CHECK(editor.page && [editor.value() isEqual:@"Default"] && icons.readSwitch);
    UITableViewController *page = (UITableViewController *)editor.page();
    SGRegisterPages();
    HARNESS_CHECK([page conformsToProtocol:@protocol(SPTPageController)]);
    [self.nav pushViewController:page animated:NO];
    UITableView *table = page.tableView;
    HARNESS_CHECK(table.editing);
    HARNESS_CHECK(page.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
    HARNESS_CHECK(table.numberOfSections == 3);
    NSIndexPath *colors = [NSIndexPath indexPathForRow:[SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)[@"main"] indexOfObject:SGMenuTrackColors] inSection:0];
    NSIndexPath *more = [NSIndexPath indexPathForRow:0 inSection:1];
    NSIndexPath *hidden = [NSIndexPath indexPathForRow:0 inSection:2];
    NSIndexPath *spotify = [NSIndexPath indexPathForRow:3 inSection:0];
    HARNESS_CHECK([[table.delegate tableView:table targetIndexPathForMoveFromRowAtIndexPath:spotify
                         toProposedIndexPath:hidden] isEqual:spotify]);
    NSIndexPath *background = [NSIndexPath indexPathForRow:colors.row - 2 inSection:0];
    tapMenuRow(table, background, more, ^{
        checkMore(table, @[@"background"]);
        NSIndexPath *last = [NSIndexPath indexPathForRow:colors.row - 1 inSection:0];
        checkMenuRow(table, last, @"ellipsis.circle");
        dragMenuRow(table, last, moreDrop(table), ^{
            checkMore(table, @[@"background", SGMenuTrackColors]);
            NSIndexPath *source = [NSIndexPath indexPathForRow:last.row - 1 inSection:0];
            dragMenuRow(table, source, moreDrop(table), ^{
                checkMore(table, @[@"background", @"lyricsSource", SGMenuTrackColors]);
                [self checkReverseMenuMoves:editor];
            });
        });
    });
}

- (void)checkReverseMenuMoves:(SGModRow *)editor {
    UITableView *table = self.table;
    NSIndexPath *more = [NSIndexPath indexPathForRow:0 inSection:1];
    NSIndexPath *hidden = [NSIndexPath indexPathForRow:0 inSection:2];
    dragMenuRow(table, more, CGRectGetMidY([table rectForHeaderInSection:2]), ^{
        checkMenuRow(table, hidden, @"plus.circle");
        NSIndexPath *last = [NSIndexPath indexPathForRow:[table numberOfRowsInSection:0] - 1 inSection:0];
        dragMenuRow(table, hidden, CGRectGetMaxY([table rectForRowAtIndexPath:last]), ^{
            HARNESS_CHECK(![table numberOfRowsInSection:2]);
            checkMenuRow(table, [NSIndexPath indexPathForRow:last.row + 1 inSection:0], @"ellipsis.circle");
            UIBarButtonItem *reset = self.nav.topViewController.navigationItem.rightBarButtonItem;
            [UIApplication.sharedApplication sendAction:reset.action to:reset.target from:reset forEvent:nil];
            HARNESS_CHECK(![table numberOfRowsInSection:1] && [editor.value() isEqual:@"Default"]);
            [self checkMenuTaps:editor];
        });
    });
}

- (void)checkMenuTaps:(SGModRow *)editor {
    UITableView *table = self.table;
    NSIndexPath *mainFirst = [NSIndexPath indexPathForRow:0 inSection:0], *moreFirst = [NSIndexPath indexPathForRow:0 inSection:1];
    NSIndexPath *moreSecond = [NSIndexPath indexPathForRow:1 inSection:1];
    tapMenuRow(table, mainFirst, moreFirst, ^{
        checkMenuRow(table, moreFirst, @"eye.slash");
        tapMenuRow(table, mainFirst, moreSecond, ^{
            HARNESS_CHECK([editor.value() isEqual:@"2 in More"]);
            dragMenuRow(table, moreSecond, CGRectGetMidY([table rectForRowAtIndexPath:moreFirst]), ^{
                [self checkReopenedMenu:editor];
            });
        });
    });
}

- (void)checkReopenedMenu:(SGModRow *)editor {
    [self.nav popViewControllerAnimated:NO];
    UITableViewController *page = (UITableViewController *)editor.page();
    [self.nav pushViewController:page animated:NO];
    UITableView *table = page.tableView;
    NSIndexPath *moreFirst = [NSIndexPath indexPathForRow:0 inSection:1];
    NSIndexPath *hidden = [NSIndexPath indexPathForRow:0 inSection:2];
    showMenuRow(table, moreFirst, ^{
        UITableViewCell *cell = [table cellForRowAtIndexPath:moreFirst];
        HARNESS_CHECK([((UIListContentConfiguration *)cell.contentConfiguration).text isEqual:@"Hide song"]);
        [table.delegate tableView:table didSelectRowAtIndexPath:moreFirst];
        HARNESS_CHECK([editor.value() isEqual:@"1 hidden"]);
        whenMenuRowVisible(table, hidden, ^{
            checkMenuRow(table, hidden, @"plus.circle");
            [table.delegate tableView:table didSelectRowAtIndexPath:hidden];
            HARNESS_CHECK([editor.value() isEqual:@"1 in More"]);
            UIBarButtonItem *reset = page.navigationItem.rightBarButtonItem;
            [UIApplication.sharedApplication sendAction:reset.action to:reset.target from:reset forEvent:nil];
            HARNESS_CHECK(![table numberOfRowsInSection:1] && [editor.value() isEqual:@"Default"]);
            NSLog(@"[harness] player menu editor passed");
            exit(0);
        });
    });
}

// Exercise the production look-specific sections and the shared font controls.
- (UIViewController *)appearancePage {
    NSArray *sections = SGFlag(SGKeyRedesign, NO) ? SGRAppearanceSections() : SGNativeAppearanceSections();
    return [[SGTrackColorPage alloc] initWithTitle:@"Appearance" intro:nil
        sections:[sections arrayByAddingObject:SGAppFontSection([SGFontPreview new])] footer:nil];
}

- (void)checkFontPreview {
    UITableView *table = self.table;
    NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:table.numberOfSections - 1];
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionTop animated:NO];
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    NSMutableArray<UIControl *> *tiles = [NSMutableArray array];
    findViews(cell.contentView, NSClassFromString(@"SGPictureCard"), tiles);
    HARNESS_CHECK(tiles.count >= 6 && tiles[SGRedesignedUIStored() ? SGAppFontSystem : SGAppFontSpotify].selected);
    NSMutableArray<SGFontPreview *> *previews = [NSMutableArray array];
    findViews(cell.contentView, SGFontPreview.class, previews);
    SGFontPreview *preview = previews.firstObject;
    HARNESS_CHECK(preview.window && preview.bounds.size.height > 0);
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    findViews(preview, UILabel.class, labels);
    NSPredicate *track = [NSPredicate predicateWithFormat:@"text == 'Preview song'"];
    NSArray<UILabel *> *titles = [labels filteredArrayUsingPredicate:track];
    HARNESS_CHECK(titles.count == 2);
    [tiles[SGAppFontMono] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(SGAppFontChosen() == SGAppFontMono && tiles[SGAppFontMono].selected && SGRestartCount());
    for (UILabel *title in titles) HARNESS_CHECK(title.font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitMonoSpace);
    [tiles[SGAppFontSpotify] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(SGAppFontChosen() == SGAppFontSpotify && tiles[SGAppFontSpotify].selected);
    __weak SGFontPreview *gone;
    harnessCover = nil;
    @autoreleasepool {
        SGFontPreview *shortLived = [SGFontPreview new];
        gone = shortLived;
        [self.window addSubview:shortLived];
        [shortLived removeFromSuperview];
    }
    HARNESS_CHECK(harnessCover && !gone);
    harnessCover([UIImage systemImageNamed:@"music.note"]);
    harnessCover = nil;
    puts("PASS Appearance font selection, preview and delayed artwork after close");
    exit(0);
}

- (UIViewController *)picturePage {
    static NSInteger six;
    SGModRow *(^row)(NSString *, NSArray *, NSInteger *) = ^(NSString *title, NSArray *choices, NSInteger *at) {
        return SGPictureRow(title, choices, ^NSInteger { return *at; }, ^(NSInteger index) { *at = index; NSLog(@"[harness] %@ set to %ld", title, (long)index); },
                            ^UIImage *(NSInteger index, CGSize size) {
            NSLog(@"[harness] drew %@ %ld", title, (long)index);
            return SGRMiniatureImage((SGRMiniature)(index % 5), size);
        });
    };
    static NSInteger four;
    SGModRow *gate = SGOptionRow(@"Show looks", nil, @"spotifyglass.harness.gate");
    SGModRow *many = row(@"Six looks", @[@"Small", @"Full width", @"Numbers", @"Counts", @"Note", @"Zusammengefasst"], &six);
    many.waitsOn = @"spotifyglass.harness.gate";
    return [[SGModPage alloc] initWithTitle:@"Pictures" intro:SGRestartNote sections:@[
        SGSection(nil, @[row(@"Four looks", @[@"Small", @"Full width", @"Numbers", @"Counts"], &four), gate, many]),
        // Thumbnails on the other two kinds of row that take one.
        SGSection(nil, @[thumbed(SGChoiceRow(@"Choice with a drawing", nil, @"spotifyglass.harness.choice", @[@"Small", @"Full width"], 0)),
                         thumbed(SGMenuRow(@"Menu with a drawing", @[@"Small", @"Full width"], ^NSString *{ return @"Small"; }, ^(NSInteger index) {}))]),
    ] footer:nil];
}

- (UIViewController *)looksPage {
    static const SGRMiniature pairs[][2] = {
        {SGRMiniatureSquareCover, SGRMiniatureDiscCover}, {SGRMiniatureArtistName, SGRMiniatureArtistLogo}, {SGRMiniatureArtists, SGRMiniatureAIBadge},
        {SGRMiniatureCircledTick, SGRMiniaturePlainTick}, {SGRMiniatureLibrary, SGRMiniatureLibraryColor}, {SGRMiniatureBar, SGRMiniatureBarNext},
        {SGRMiniatureBar, SGRMiniatureBarProgress}, {SGRMiniatureBar, SGRMiniatureBarCompact},
    };
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (size_t i = 0; i < sizeof(pairs) / sizeof(pairs[0]); i += 2) {
        [rows addObject:SGPictureRow([NSString stringWithFormat:@"%zu", i], @[@"Off", @"On", @"Off ", @"On "], ^NSInteger { return 1; }, ^(NSInteger index) {},
                                     ^UIImage *(NSInteger index, CGSize size) { return SGRMiniatureImage(pairs[i + index / 2][index % 2], size); })];
    }
    return [[SGModPage alloc] initWithTitle:@"Looks" intro:nil sections:@[SGSection(nil, rows)] footer:nil];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    // The family grouping the font import goes by: one shared name passes, a mix, a missing name or no face does not.
    if (![SGFontSingleFamily(@[@"Inter", @"Inter", @"Inter"]) isEqualToString:@"Inter"]) HARNESS_FAIL(@"one family");
    if (![SGFontSingleFamily(@[@"Inter"]) isEqualToString:@"Inter"]) HARNESS_FAIL(@"one face");
    if (SGFontSingleFamily(@[@"Inter", @"Lato"])) HARNESS_FAIL(@"two families");
    if (SGFontSingleFamily(@[@"Inter", @""])) HARNESS_FAIL(@"a face without a family");
    if (SGFontSingleFamily(@[])) HARNESS_FAIL(@"no faces");
    NSLog(@"[harness] family grouping ok");
    if (![args containsObject:@"keep"]) {
        for (NSString *key in store.dictionaryRepresentation.allKeys) {
            if ([key hasPrefix:@"spotifyglass.accent"] || [key hasPrefix:@"spotifyglass.redesign.accent"] || [key hasPrefix:@"spotifyglass.font"] ||
                [key isEqualToString:SGKeyRedesign] || [key isEqualToString:SGRKeyAlbumFullCover] || [key hasPrefix:@"spotifyglass.harness"]) [store removeObjectForKey:key];
        }
    }
    NSMutableArray<NSString *> *actions = [NSMutableArray array];
    for (NSString *arg in [args subarrayWithRange:NSMakeRange(1, args.count - 1)]) {
        if ([arg isEqualToString:@"redesign"]) SGSetEnabled(SGKeyRedesign, YES);
        else if ([arg hasPrefix:@"accent="]) SGSetInt(SGKeyAccent, hex([arg substringFromIndex:7]));
        else if ([arg hasPrefix:@"raccent="]) SGSetInt(SGRKeyAccent, hex([arg substringFromIndex:8]));
        else if ([arg hasPrefix:@"font="]) SGSetInt(SGKeyAppFont, [arg substringFromIndex:5].integerValue);
        else if (![arg isEqualToString:@"keep"] && ![arg isEqualToString:@"albums"] && ![arg isEqualToString:@"pictures"] && ![arg isEqualToString:@"looks"] && ![arg isEqualToString:@"narrow"] && ![arg hasPrefix:@"-"] && ![arg hasPrefix:@"UICT"]) [actions addObject:arg];
    }

    BOOL nativeCheck = [args containsObject:@"pre-restart"];
    if (nativeCheck) SGSetEnabled(SGKeyRedesignUntested, YES);
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if ([args containsObject:@"narrow"]) self.window.frame = CGRectMake(0, 0, 375, 667);
    self.nav = [[UINavigationController alloc] initWithRootViewController:[args containsObject:@"albums"] ?
        [[SGModPage alloc] initWithTitle:@"Albums" intro:nil sections:@[SGSection(@"Cover", @[SGRCoverPictureRow(@"Cover layout", SGRKeyAlbumFullCover)])] footer:nil]
        : [args containsObject:@"looks"] ? [self looksPage] : [args containsObject:@"pictures"] ? [self picturePage] : [self appearancePage]];
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
    if ([args containsObject:@"font-preview"]) {
        HarnessWhen(@"Appearance", ^BOOL { return self.table.window && self.table.numberOfSections; }, ^{
            [self checkFontPreview];
        });
        return YES;
    }
    if ([args containsObject:@"add-songs"] || [args containsObject:@"header-back"]) {
        extern void HarnessAddSongs(UIView *, BOOL);
        HarnessAddSongs(self.nav.view, NO);
        if ([args containsObject:@"add-songs"]) {
            puts("PASS Add songs row reuse and glass");
            exit(0);
        }
    }
    if ([args containsObject:@"header-back"]) {
        extern void HarnessCheckBackButton(UIView *);
        HarnessCheckBackButton(self.nav.view);
        puts("PASS legacy header back button");
        exit(0);
    }
    if ([args containsObject:@"floating-bar"]) {
        UIViewController *other = [UIViewController new];
        UINavigationController *nav = [[SPNavigationController alloc] initWithNavigationBarClass:_TtC28ContainerUI_NavigationBarKit15SPNavigationBar.class toolbarClass:nil];
        [nav setViewControllers:@[[SPTArtistAboutViewController new]]];
        self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        nav.navigationBar.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        self.window.rootViewController = nav;
        HarnessWhen(@"navigation bar mounted", ^BOOL { return nav.navigationBar.window.windowScene != nil; }, ^{
            [nav.view layoutIfNeeded];
            [nav.navigationBar layoutSubviews];
            NSMutableArray *rootContents = [NSMutableArray array];
            findViews(nav.navigationBar, NSClassFromString(@"_UINavigationBarContentView"), rootContents);
            HARNESS_CHECK(rootContents.count && nav.navigationBar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
            for (UIView *content in rootContents)
                for (UIView *v in content.subviews) HARNESS_CHECK(!SGRIsGlassShape(v.subviews.firstObject));
            [nav setViewControllers:@[other]];
            [nav pushViewController:[self appearancePage] animated:NO];
            [nav.view layoutIfNeeded];
            HARNESS_CHECK(nav.navigationBar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
            _TtC28ContainerUI_NavigationBarKit15SPNavigationBar *barView = (id)nav.navigationBar;
            UIView *background = nil;
            for (UIView *v in barView.subviews) if ([v isKindOfClass:NSClassFromString(@"_UIBarBackground")]) background = v;
            HARNESS_CHECK(background);
            UIView *content = legacyBarFixture(@"_UINavigationBarContentView", barView.bounds);
            UIView *title = legacyBarFixture(@"_UINavigationBarTitleControl", CGRectMake(80, 0, 26, 44));
            UIView *stack = legacyBarFixture(@"_UIButtonBarStackView", CGRectMake(0, 0, 44, 44));
            [stack addSubview:[[UIButton alloc] initWithFrame:stack.bounds]];
            [content addSubview:stack];
            [content addSubview:title];
            [barView addSubview:content];
            [content layoutSubviews];
            NSMutableArray *holders = [NSMutableArray array];
            for (UIView *v in content.subviews)
                if (SGRIsGlassShape(v.subviews.firstObject)) [holders addObject:v];
            HARNESS_CHECK(holders.count == 2 && background.layer.mask);
            UIViewController *about = [SPTArtistAboutViewController new];
            about.title = @"About";
            [nav pushViewController:about animated:NO];
            UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:barView.bounds];
            toolbar.items = @[[[UIBarButtonItem alloc] initWithTitle:@"Back" style:UIBarButtonItemStylePlain target:nil action:nil]];
            [about.view addSubview:toolbar];
            [toolbar layoutIfNeeded];
            NSMutableArray *buttons = [NSMutableArray array];
            findViews(toolbar, NSClassFromString(@"_UIButtonBarButton"), buttons);
            UIView *back = buttons.firstObject;
            HARNESS_CHECK(back);
            [content addSubview:back];
            back.frame = CGRectMake(5, 0, 60, 44);
            [content insertSubview:title atIndex:0];
            [content layoutSubviews];
            HARNESS_CHECK(content.subviews.count >= 6);
            UIView *backPlate = content.subviews[2];
            HARNESS_CHECK(SGRIsGlassShape(backPlate.subviews.firstObject) &&
                          CGSizeEqualToSize(backPlate.bounds.size, CGSizeMake(MAX(44, back.bounds.size.width), 44)) &&
                          fabs(backPlate.center.x - back.center.x) <= 0.5 && fabs(backPlate.center.y - back.center.y) <= 0.5);
            for (UIView *holder in holders) HARNESS_CHECK([content.subviews indexOfObject:holder] < 3);
            title.frame = CGRectMake(90, 0, 120, 44);
            [title layoutSubviews];
            UIView *titlePlate = content.subviews.firstObject;
            HARNESS_CHECK(CGRectEqualToRect(titlePlate.frame, CGRectMake(78, 0, 144, 44)));
            title.hidden = YES;
            [title layoutSubviews];
            HARNESS_CHECK(!SGRIsGlassShape(content.subviews[2].subviews.firstObject));
            back.hidden = YES;
            [title layoutSubviews];
            HARNESS_CHECK(!SGRIsGlassShape(content.subviews[1].subviews.firstObject));
            back.hidden = NO;
            CGRect buttonFrame = back.frame;
            back.frame = CGRectZero;
            [title layoutSubviews];
            HARNESS_CHECK(!SGRIsGlassShape(content.subviews[1].subviews.firstObject));
            back.frame = buttonFrame;
            [content removeFromSuperview];
            barView.unknownContent = YES;
            [barView layoutSubviews];
            HARNESS_CHECK(!background.layer.mask);
            barView.unknownContent = NO;
            [barView addSubview:content];
            [content layoutSubviews];
            HARNESS_CHECK(background.layer.mask);
            NSArray *remaining = [content.subviews subarrayWithRange:NSMakeRange(0, 2)];
            [nav popToRootViewControllerAnimated:NO];
            [nav.view layoutIfNeeded];
            [barView layoutSubviews];
            for (UIView *holder in remaining) HARNESS_CHECK(!holder.superview);
            HARNESS_CHECK(!background.layer.mask && barView.overrideUserInterfaceStyle == UIUserInterfaceStyleLight);
            HARNESS_CHECK(nav.topViewController == other && nav.navigationBar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight);
            if (SGUseLegacyGlass()) {
                puts("PASS legacy page bar plates, late title and pop cleanup");
                exit(0);
            }
            [nav pushViewController:[VisibilityPage new] animated:NO];
            [nav.view layoutIfNeeded];
            HARNESS_CHECK(nav.navigationBar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            extern void HarnessSecondarySurfaces(UINavigationController *, UIViewController *);
            HarnessSecondarySurfaces(nav, nav.topViewController);
            ReleasesPage *releases = [ReleasesPage new];
            [nav pushViewController:releases animated:NO];
            [nav.view layoutIfNeeded];
            CGRect original = CGRectMake(0, 140, releases.view.bounds.size.width, 400);
            UIScrollView *list = [[UIScrollView alloc] initWithFrame:original];
            list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
            list.accessibilityIdentifier = @"Releases.Page.CollectionView";
            list.contentSize = CGSizeMake(original.size.width, 1600);
            [releases.view addSubview:list];
            list.contentOffset = CGPointMake(0, 190);
            [releases viewDidLayoutSubviews];
            HARNESS_CHECK(list.frame.origin.y == 0 && list.contentOffset.y == 50 && list.contentInset.top == 140);
            list.frame = original;
            [releases viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(list.frame) == 540 && list.contentOffset.y == 50 && list.contentInset.top == 140);
            ChatPage *chat = [ChatPage new];
            [nav pushViewController:chat animated:NO];
            [nav.view layoutIfNeeded];
            UIView *composer = [[_TtCOE15Campfire_ECMKitO19LegacyUI_ECMCoreKit10Components18MessageComposeView27MessageComposeViewContainer alloc]
                initWithFrame:CGRectMake(0, 200, 320, 52)];
            [chat.view addSubview:composer];
            UITextField *field = [[UITextField alloc] initWithFrame:composer.bounds];
            field.accessibilityIdentifier = @"Components.UI.MessageComposeView.inputField";
            [composer addSubview:field];
            UIViewController *bar = [_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController new];
            [chat.view addSubview:bar.view];
            bar.view.frame = CGRectMake(0, 252, 320, 56);
            barCard = bar.view;
            [chat viewDidLayoutSubviews];
            barShift = 48;
            bar.view.transform = CGAffineTransformMakeTranslation(0, barShift);
            [bar viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(composer.frame) == 300);
            [bar viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(composer.frame) == 300);
            barShift = 0;
            bar.view.transform = CGAffineTransformIdentity;
            [bar viewDidLayoutSubviews];
            HARNESS_CHECK(CGRectGetMaxY(composer.frame) == 252);
            puts("PASS settings navigation restores the next page's appearance");
            exit(0);
        });
        return YES;
    }
    if ([[store stringForKey:@"harness.scene"] isEqual:@"appearance"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkAppearance:nativeCheck]; });
        return YES;
    }
    if ([actions containsObject:@"menu-editor"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkMenuEditor]; });
        return YES;
    }

    [self play:actions index:0];
    return YES;
}

- (void)play:(NSArray<NSString *> *)actions index:(NSUInteger)i {
    if (i == actions.count) return;
    HarnessWhen(actions[i], ^BOOL {
        if ([actions[i] hasPrefix:@"pick="] && !self.nav.presentedViewController.view.window) return NO;
        return self.nav.topViewController.view.window && !self.nav.transitionCoordinator &&
            !self.nav.presentedViewController.transitionCoordinator && !self.table.hasUncommittedUpdates;
    }, ^{
        [self run:actions[i]];
        [self play:actions index:i + 1];
    });
}

- (UITableView *)table {
    return ((UITableViewController *)self.nav.topViewController).tableView;
}

- (NSIndexPath *)pathFrom:(NSString *)text {
    NSArray<NSString *> *at = [text componentsSeparatedByString:@"."];
    return [NSIndexPath indexPathForRow:at[1].integerValue inSection:at[0].integerValue];
}

- (UIButton *)buttonAt:(NSString *)text {
    return [self buttonAt:text index:0];
}

- (UIButton *)buttonAt:(NSString *)text index:(NSInteger)index {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    findViews([self.table cellForRowAtIndexPath:[self pathFrom:text]], UIButton.class, buttons);
    return index < (NSInteger)buttons.count ? buttons[(NSUInteger)index] : nil;
}

- (UIColorPickerViewController *)picker {
    UINavigationController *sheet = (UINavigationController *)self.nav.presentedViewController;
    return [sheet isKindOfClass:UINavigationController.class] ? (UIColorPickerViewController *)sheet.viewControllers.firstObject : nil;
}

- (void)run:(NSString *)action {
    NSArray<NSString *> *parts = [action componentsSeparatedByString:@"="];
    NSString *verb = parts.firstObject, *value = parts.count > 1 ? parts[1] : @"";
    UITableView *table = self.table;
    if ([verb isEqualToString:@"open"]) {
        UIButton *button = [self buttonAt:value];
        if (@available(iOS 17.4, *)) [button performPrimaryAction];
    } else if ([verb isEqualToString:@"menu"]) {
        NSArray<NSString *> *at = [value componentsSeparatedByString:@":"];
        UIButton *button = [self buttonAt:at[0]];
        UIAction *item = (UIAction *)button.menu.children[(NSUInteger)at[1].integerValue];
        NSLog(@"[harness] menu offers %@, picking %@", [[button.menu.children valueForKey:@"title"] componentsJoinedByString:@" / "], item.title);
        [item performWithSender:button target:nil];
    } else if ([verb isEqualToString:@"card"]) {
        NSArray<NSString *> *at = [value componentsSeparatedByString:@":"];
        NSMutableArray<UIControl *> *cards = [NSMutableArray array];
        findViews([table cellForRowAtIndexPath:[self pathFrom:at[0]]].contentView, NSClassFromString(@"SGPictureCard"), cards);
        HARNESS_CHECK(cards.count > (NSUInteger)at[1].integerValue);
        UIControl *card = cards[(NSUInteger)at[1].integerValue];
        NSLog(@"[harness] tapping %@ (enabled %d, %.0f x %.0f pt)", card.accessibilityLabel, card.enabled, card.bounds.size.width, card.bounds.size.height);
        UIView *hit = [table hitTest:[card convertPoint:CGPointMake(card.bounds.size.width / 2, card.bounds.size.height / 2) toView:table] withEvent:nil];
        NSLog(@"[harness] a touch there lands on %@, hint %@", hit.class, card.accessibilityHint);
        if (card.enabled) [card sendActionsForControlEvents:UIControlEventTouchUpInside];
        NSLog(@"[harness] full bleed %d, selected trait %d, restart count %lu", SGRPageFullCover(SGRKeyAlbumFullCover),
              (card.accessibilityTraits & UIAccessibilityTraitSelected) != 0, (unsigned long)SGRestartCount());
    } else if ([verb isEqualToString:@"info"]) {
        [[self buttonAt:value] sendActionsForControlEvents:UIControlEventTouchUpInside];
    } else if ([verb isEqualToString:@"pick"]) {
        UIViewController *panel = self.nav.presentedViewController;
        NSMutableArray<UIControl *> *cards = [NSMutableArray array];
        findViews(panel.view, NSClassFromString(@"SGPictureCard"), cards);
        NSLog(@"[harness] %@ of %.0f x %.0f pt offers %@", panel.popoverPresentationController.class, panel.view.bounds.size.width, panel.view.bounds.size.height,
              [[cards valueForKey:@"accessibilityLabel"] componentsJoinedByString:@" / "]);
        NSLog(@"[harness] hint %@, selected %d", cards.firstObject.accessibilityHint, (int)[[cards valueForKey:@"selected"] indexOfObject:@YES]);
        HARNESS_CHECK(cards.count > (NSUInteger)value.integerValue);
        [cards[(NSUInteger)value.integerValue] sendActionsForControlEvents:UIControlEventTouchUpInside];
    } else if ([verb isEqualToString:@"show"]) {
        [table scrollToRowAtIndexPath:[self pathFrom:value] atScrollPosition:UITableViewScrollPositionTop animated:NO];
    } else if ([verb isEqualToString:@"toggle"]) {
        NSMutableArray<UISwitch *> *toggles = [NSMutableArray array];
        findViews([table cellForRowAtIndexPath:[self pathFrom:value]].accessoryView ?: [table cellForRowAtIndexPath:[self pathFrom:value]], UISwitch.class, toggles);
        [toggles.firstObject setOn:!toggles.firstObject.on animated:YES];
        [toggles.firstObject sendActionsForControlEvents:UIControlEventValueChanged];
    } else if ([verb isEqualToString:@"swatch"]) {
        UIButton *swatch = [self buttonAt:@"0.1" index:value.integerValue];
        HARNESS_CHECK(swatch);
        [swatch sendActionsForControlEvents:UIControlEventTouchUpInside];
    } else if ([verb isEqualToString:@"select"]) {
        [table.delegate tableView:table didSelectRowAtIndexPath:[self pathFrom:value]];
    } else if ([verb isEqualToString:@"color"]) {
        self.picker.selectedColor = SGColorRGB(hex(value));
    } else if ([verb isEqualToString:@"confirm"]) {
        UIBarButtonItem *done = self.picker.navigationItem.rightBarButtonItem;
        NSLog(@"[harness] the sheet's bar: left %@, right %@", self.picker.navigationItem.leftBarButtonItems, done);
        [UIApplication.sharedApplication sendAction:done.action to:done.target from:done forEvent:nil];
    } else if ([verb isEqualToString:@"close"]) {
        UIBarButtonItem *close = self.picker.navigationItem.leftBarButtonItem;
        [UIApplication.sharedApplication sendAction:close.action to:close.target from:close forEvent:nil];
    } else if ([verb isEqualToString:@"dismiss"]) {
        [self.nav dismissViewControllerAnimated:YES completion:nil];
    } else if ([verb isEqualToString:@"import"]) {
        UIDocumentPickerViewController *open = (id)self.nav.presentedViewController;
        id picker = open ? open.delegate : [NSClassFromString(@"SGFontPicker") new];
        NSMutableArray<NSURL *> *urls = [NSMutableArray array];
        for (NSString *path in [value componentsSeparatedByString:@","]) [urls addObject:[NSURL fileURLWithPath:path]];
        [picker documentPicker:open ?: [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFont] asCopy:YES] didPickDocumentsAtURLs:urls];
    } else if ([verb isEqualToString:@"delete"]) {
        if ([value containsString:@":"]) {
            NSArray<NSString *> *at = [value componentsSeparatedByString:@":"];
            NSMutableArray<UIControl *> *tiles = [NSMutableArray array];
            findViews([table cellForRowAtIndexPath:[self pathFrom:at[0]]].contentView, NSClassFromString(@"SGPictureCard"), tiles);
            HARNESS_CHECK(tiles.count > (NSUInteger)at[1].integerValue);
            UIAccessibilityCustomAction *erase = tiles[(NSUInteger)at[1].integerValue].accessibilityCustomActions.firstObject;
            HARNESS_CHECK(erase.actionHandler && erase.actionHandler(erase));
            return;
        }
        UIContextualAction *action = [table.delegate tableView:table trailingSwipeActionsConfigurationForRowAtIndexPath:[self pathFrom:value]].actions.firstObject;
        NSLog(@"[harness] swipe on %@ offers %@", value, action.title ?: @"nothing");
        if (action) action.handler(action, [UIView new], ^(BOOL done) {});
    } else if ([verb isEqualToString:@"dump"]) {
        NSDictionary *all = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
        for (NSString *key in [all.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            if ([key hasPrefix:@"spotifyglass.accent"] || [key hasPrefix:@"spotifyglass.redesign.accent"] || [key hasPrefix:@"spotifyglass.font"])
                NSLog(@"[harness] stored %@ = %@", key, [all[key] isKindOfClass:NSNumber.class] && [all[key] integerValue] >= 0 ? [NSString stringWithFormat:@"%06lX", (long)[all[key] integerValue]] : all[key]);
        }
        NSLog(@"[harness] in effect: native #%06lX, redesign #%06lX", (long)SGAccentRGB(), (long)SGRAccentRGB());
        SGRegisterCustomFont();
        NSLog(@"[harness] the launch finds %@", [SGCustomFontFaces() valueForKey:@"postscriptName"]);
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
                UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
                NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                findViews(cell.accessoryView, UILabel.class, labels);
                UIButton *button = [self buttonAt:[NSString stringWithFormat:@"%ld.%ld", (long)section, (long)row]];
                NSString *reads = button ? [NSString stringWithFormat:@"menu \"%@\" (VoiceOver: %@, %@)", button.configuration.attributedTitle.string, button.accessibilityLabel, button.accessibilityValue]
                                         : labels.firstObject.text;
                NSString *title = [(UIListContentConfiguration *)cell.contentConfiguration text];
                if ([cell isKindOfClass:NSClassFromString(@"SGRAccentCell")]) {
                    findViews(cell.contentView, UIButton.class, (NSMutableArray *)(labels = [NSMutableArray array]));
                    title = @"circles";
                    for (UIButton *circle in (NSArray<UIButton *> *)labels) {
                        if (circle.selected) reads = [NSString stringWithFormat:@"%lu circles, selected %@ %@, %.1f x %.1f pt", (unsigned long)labels.count, circle.accessibilityLabel, circle.accessibilityValue ?: @"", circle.bounds.size.width, circle.bounds.size.height];
                    }
                }
                [rows addObject:[NSString stringWithFormat:@"%@ [%@]", title, reads ?: @""]];
            }
            NSLog(@"[harness] section %ld: %@", (long)section, [rows componentsJoinedByString:@", "]);
        }
    }
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
