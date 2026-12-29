#import <UIKit/UIKit.h>
#import <objc/runtime.h>
static NSUInteger missingSwiftLookups;
static Class observeLookup(const char *name) {
    Class cls = objc_lookUpClass(name);
    if (!cls && !strncmp(name, "_Tt", 3)) missingSwiftLookups++;
    return cls;
}
#define objc_lookUpClass(name) observeLookup(name)
#import "Shared/AppBackground/SGAppBackground.h"
#undef objc_lookUpClass
#import "Redesigned/Home/Home.h"
#import "Redesigned/Home/HomeCinema.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Core/SGPrefs.h"
#import "Core/SGCore.h"
#import "Headers/SPTEncoreIconView.h"
#import "Shared/Navigation/TabIcons.h"
#import "Shared/Navigation/TabItems.h"
#import <objc/message.h>
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Theme/SGRTheme.h"
atomic_bool SGRThemeActive;
SGRThemePalette *SGRThemeForPage(NSString *page) { return nil; }
void (*SGRThemeStyle)(UIView *, UIColor *, UIColor *);
#import "../harness-wait.h"
#import "../album/motion-player-double.h"

static NSUInteger labels;
static BOOL minimized;
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRHomeLook(void) { return YES; }
BOOL SGRHomeShowcase(void) { return NO; }
BOOL SGRSideways(UIView *view) { return NO; }
BOOL SGRHomeShortcutGlass(void) { return YES; }
void SGRequireClasses(NSArray *names) {}
CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) { if (probe == SGRHomeProbeLabels) labels++; }
const CGFloat SGRRadiusCover = 8, SGRRadiusCard = 16;
CGFloat SGRHomeTileRadius = 8;
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return nil; }
void SGRSuppress(UIView *view) {}
void SGRObserveVisibilityForKey(UIView *view, const void *key, dispatch_block_t changed) {}
BOOL SGRHomeStyleLargeCard(UIView *card) { return NO; }
void SGRHomeNoteMovingCard(UIView *card, BOOL entered) {}
void SGRHomeStyleTile(UIView *tile) {}
void SGRHomeUnstyleTile(UIView *tile) {}
void SGRHomeCinemaShelf(UIView *card, UIView *art) {}
void SGRHomeCinemaClear(UIView *card) {}
void SGRHomeContentChanged(UIView *view) {}
NSString *const SGPlayerTransitionNotification = @"transition";
BOOL SGRedesignAvailable(void) { return ![NSProcessInfo.processInfo.arguments containsObject:@"legacy"]; }
BOOL SGRLegacyNowPlayingHeld(void) { return NO; }
BOOL SGRTabBarMinimized(void) { return minimized; }
void SGRSetTabBarMinimized(BOOL on, BOOL animated) { minimized = on; }
BOOL SGRUIKitTabBarOn(void) { return NO; }

NSString *const SGRNavbarIcon = @"icon", *const SGRNavbarIconSet = @"set";
NSString *SGL(NSString *key, NSString *english) { return english; }
NSDictionary *SGRTabPresentation(UIView *source) { return nil; }
UIImage *SGRNavbarGlyph(NSDictionary *entry, BOOL active) { return nil; }
NSString *SGTabIconSymbolName(UIView *icon) { return nil; }
static NSString *sourceStockID(UIView *view, UILabel *label) { return label.text; }
static NSString *stockSymbol(NSString *title, UIView *icon) { return nil; }
static UIImage *symbolGlyph(NSString *symbol, BOOL active) { return nil; }
static UIImage *stockGlyph(NSString *symbol, BOOL active) { return nil; }
static NSString *tabTitle(UIView *view, UILabel *label) { return label.text; }
static UIColor *SGRBarSelectedInk(void) { return UIColor.whiteColor; }

@interface SGRSystemTabBar : UITabBar
@property (nonatomic, weak) UIView *stockBar;
@property (nonatomic, copy) NSArray *sources;
@property (nonatomic) BOOL buttonsHiddenForHandoff;
@end
@implementation SGRSystemTabBar
- (void)setItems:(NSArray<UITabBarItem *> *)items animated:(BOOL)animated {
    for (UITabBarItem *item in items)
        HARNESS_CHECK(item.image && item.selectedImage && item.accessibilityLabel.length);
    [super setItems:items animated:animated];
}
@end

@interface SPTEncoreIcon : UIView {
@public uintptr_t icon;
}
@property (nonatomic) BOOL isActive;
@end
@implementation SPTEncoreIcon
@end
@interface FixtureIconView : SPTEncoreIcon
@end
@implementation FixtureIconView
@end
#include "items.inc"

static UIView *circleButton(UITabBar *circle) {
    [circle layoutIfNeeded];
    return SGFirstView(circle, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; });
}

static void checkBarItems(void) {
    SGRSystemTabBar *bar = [SGRSystemTabBar new];
    bar.traitOverrides.displayScale = 2;
    UIView *home = [UIView new], *search = [UIView new];
    for (UIView *source in @[home, search]) {
        FixtureIconView *glyph = [[FixtureIconView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
        glyph->icon = 1;
        glyph.backgroundColor = UIColor.whiteColor;
        [source addSubview:glyph];
        UILabel *label = [UILabel new];
        label.text = source == home ? @"Home" : @"Search";
        [source addSubview:label];
    }
    HARNESS_CHECK(!fillBar(bar, @[home, search], NO, ++sg_syncGeneration, nil));
    UIImage *image = bar.items.firstObject.image;
    HARNESS_CHECK(!fillBar(bar, @[home], YES, ++sg_syncGeneration, nil));
    HARNESS_CHECK(!bar.items.firstObject.title && bar.items.firstObject.image == image);
    HARNESS_CHECK(!fillBar(bar, @[home, search], NO, ++sg_syncGeneration, nil));
    HARNESS_CHECK([bar.items.firstObject.title isEqual:@"Home"] && bar.items.firstObject.image == image);
    SGRSystemTabBar *circle = [[SGRSystemTabBar alloc] initWithFrame:CGRectMake(0, 0, 104, 80)];
    circle.traitOverrides.displayScale = 2;
    HARNESS_CHECK(!fillBar(circle, @[search], YES, ++sg_syncGeneration, nil));
    UITabBarItem *returning = circle.items.firstObject;
    circle.selectedItem = returning;
    UIImage *searchImage = returning.image;
    UIView *button = circleButton(circle);
    HARNESS_CHECK(button && !button.hidden);
    button.hidden = YES;
    circle.buttonsHiddenForHandoff = YES;
    HARNESS_CHECK(!fillBar(circle, @[search], YES, ++sg_syncGeneration, nil));
    UIView *restored = circleButton(circle);
    HARNESS_CHECK(restored && !restored.hidden);
    HARNESS_CHECK(circle.selectedItem == returning && returning.image == searchImage && circle.sources.firstObject == search);
    ((UILabel *)search.subviews.lastObject).text = @"Your Library";
    HARNESS_CHECK(!fillBar(circle, @[search], NO, ++sg_syncGeneration, nil));
    remeasureBar(circle, sg_syncGeneration);
    HARNESS_CHECK([circle.items.firstObject.title isEqual:@"Your Library"] && circle.items.firstObject.image == searchImage);
    FixtureIconView *glyph = (id)home.subviews.firstObject;
    glyph->icon = 2;
    HARNESS_CHECK(!fillBar(bar, @[home, search], NO, ++sg_syncGeneration, nil));
    HARNESS_CHECK(bar.items.firstObject.image != image && !glyph.isActive);
}

@interface _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton : UIButton
@property NSUInteger marks;
@end
@implementation _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton
- (void)setNeedsLayout { _marks++; [super setNeedsLayout]; }
@end
@interface _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl : UIViewController @end
@implementation _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl @end
@interface FeedPan : UIPanGestureRecognizer
@property CGFloat travel;
@end
@implementation FeedPan
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(0, -self.travel); }
@end
@interface PlayerScroll : UIScrollView
@property NSUInteger reads;
@property NSUInteger chainReads;
@property (nonatomic, strong) FeedPan *finger;
@end
@implementation PlayerScroll
- (BOOL)isTracking { _reads++; return YES; }
- (BOOL)isDragging { return self.finger != nil; }
- (BOOL)isDecelerating { return !self.finger; }
- (UIPanGestureRecognizer *)panGestureRecognizer { return self.finger ?: super.panGestureRecognizer; }
- (UIResponder *)nextResponder { _chainReads++; return super.nextResponder; }
@end

static void scrollTo(PlayerScroll *scroll, CGFloat y) {
    scroll.contentOffset = CGPointMake(0, y);
    __block BOOL delivered = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ delivered = YES; });
    HARNESS_AWAIT(delivered);
}

static void checkRubberBand(UIView *page) {
    for (NSInteger direction = 1; direction >= -1; direction -= 2) {
        PlayerScroll *feed = [[PlayerScroll alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
        feed.contentSize = CGSizeMake(390, 1844);
        feed.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [page addSubview:feed];
        CGFloat edge = direction > 0 ? 1000 : 0;
        feed.finger = [FeedPan new];
        scrollTo(feed, edge);
        HARNESS_CHECK(!minimized);
        feed.finger.travel = direction * 80;
        scrollTo(feed, edge + direction * 40);
        HARNESS_CHECK(!minimized);
        feed.finger = nil;
        scrollTo(feed, edge + direction * 12);
        HARNESS_CHECK(!minimized);
        scrollTo(feed, edge);
        HARNESS_CHECK(!minimized);
        [feed removeFromSuperview];
    }
}

static void checkSlowDrag(UIView *page) {
    PlayerScroll *feed = [[PlayerScroll alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    feed.contentSize = CGSizeMake(390, 3000);
    feed.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [page addSubview:feed];
    feed.finger = [FeedPan new];
    PlayerScroll *shelf = [[PlayerScroll alloc] initWithFrame:CGRectMake(0, 0, 358, 216)];
    shelf.contentSize = CGSizeMake(720, 216);
    [feed addSubview:shelf];
    scrollTo(feed, 0);
    for (NSInteger travel = 8; travel <= 400; travel += 8) {
        feed.finger.travel = travel;
        feed.contentInset = UIEdgeInsetsMake(travel % 96 >= 48 ? 56 : 0, 0, 0, 0);
        scrollTo(feed, travel == 192 ? 0 : travel == 288 ? -8 : travel);
        if (travel == 280) scrollTo(shelf, 0);
        if (travel >= 32 && !minimized) HARNESS_FAIL(@"Home expanded during forward drag at %ld pt", (long)travel);
    }
    feed.finger.travel = 376;
    scrollTo(feed, 376);
    HARNESS_CHECK(!minimized);
    feed.finger.travel = 0;
    scrollTo(feed, 0);
    feed.finger.travel = 32;
    scrollTo(feed, 32);
    HARNESS_CHECK(minimized);
    feed.finger.travel = -16;
    scrollTo(feed, -8);
    HARNESS_CHECK(!minimized);
}

static void checkFeedClasses(BOOL alternate) {
    const char *original = "_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController";
    const char *sibling = "_TtC16Home_EvoPageImpl39HomeIAEvoLoadableResourceViewController";
    Class feedClass = objc_allocateClassPair(UIViewController.class, alternate ? sibling : original, 0);
    HARNESS_CHECK(feedClass);
    objc_registerClassPair(feedClass);
    UIViewController *home = [feedClass new], *other = [UIViewController new];
    HARNESS_CHECK([SGBrowsingPage(home.view) isEqual:@"home"] && !SGBrowsingPage(other.view));
    HARNESS_CHECK(SGHomeIAFeedClass() == (alternate ? feedClass : Nil));
    HARNESS_CHECK(!objc_lookUpClass(alternate ? original : sibling) && missingSwiftLookups);
    missingSwiftLookups = 0;
    for (NSUInteger i = 0; i < 100; i++) {
        HARNESS_CHECK(!SGHomeFeedController(other) && !SGHomeFeedController(other.view));
        HARNESS_CHECK(!SGBrowsingPage(other.view) && SGHomeFeedController(home));
    }
    HARNESS_CHECK(!missingSwiftLookups);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (!strcmp(argv[1], "labels")) {
            UIView *branch = [UIView new];
            UILabel *label = [UILabel new];
            label.accessibilityIdentifier = @"Encore.Label-internal";
            [branch addSubview:label];
            labels = 0;
            for (int i = 0; i < 40; i++) label.text = @"player";
            HARNESS_CHECK(!labels);
            _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton *card = [_TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton new];
            card.accessibilityIdentifier = @"Components.UI.HomeCard";
            [card addSubview:branch];
            card.marks = 0;
            label.attributedText = [[NSAttributedString alloc] initWithString:@"on Home"];
            HARNESS_CHECK(labels && card.marks);
            [branch removeFromSuperview];
            labels = 0;
            label.text = @"player";
            HARNESS_CHECK(!labels);
        } else {
            checkFeedClasses(!SGRedesignAvailable());
            if (SGRedesignAvailable()) checkBarItems();
            UIViewController *page = [_TtC23NavigationUI_TabBarImpl19TabBarContainerImpl new];
            PlayerScroll *scroll = [[PlayerScroll alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
            scroll.contentSize = CGSizeMake(100, 1000);
            UIView *wrapper = [UIView new];
            [wrapper addSubview:scroll];
            scroll.contentOffset = CGPointMake(0, 1);
            scroll.reads = scroll.chainReads = 0;
            for (int i = 0; i < 40; i++) scroll.contentOffset = CGPointMake(0, i);
            HARNESS_CHECK(!scroll.reads && !scroll.chainReads && !minimized);
            [page.view addSubview:wrapper];
            scroll.contentOffset = CGPointMake(0, 50);
            scrollTo(scroll, 100);
            HARNESS_CHECK(minimized);
            scrollTo(scroll, 600);
            scrollTo(scroll, 576);
            HARNESS_CHECK(!minimized);
            scrollTo(scroll, 620);
            HARNESS_CHECK(minimized);
            if (!SGRedesignAvailable()) {
                SGSetEnabled(SGRKeyNavbarExpandOnScrollUp, NO);
                scrollTo(scroll, 300);
                HARNESS_CHECK(minimized);
                [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyNavbarExpandOnScrollUp];
            }
            scrollTo(scroll, 0);
            HARNESS_CHECK(!minimized);
            checkSlowDrag(page.view);
            checkRubberBand(page.view);
        }
        printf("%s: unchanged outsiders skipped, inside path active\n", argv[1]);
    }
}
