#import "Redesigned/Home/Home.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Core/SGPrefs.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Theme/SGRTheme.h"
atomic_bool SGRThemeActive;
SGRThemePalette *SGRThemeForPage(NSString *page) { return nil; }
void (*SGRThemeStyle)(UIView *, UIColor *, UIColor *);
#import "../harness-fail.h"
#import "../album/motion-player-double.h"

static NSUInteger labels;
static BOOL minimized;
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRHomeLook(void) { return YES; }
BOOL SGRHomeShortcutGlass(void) { return YES; }
void SGRequireClasses(NSArray *names) {}
CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) { if (probe == SGRHomeProbeLabels) labels++; }
const CGFloat SGRRadiusCover = 8, SGRRadiusCard = 16, SGRHomeTileRadius = 8;
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return nil; }
void SGRSuppress(UIView *view) {}
void SGRObserveVisibilityForKey(UIView *view, const void *key, dispatch_block_t changed) {}
BOOL SGRHomeStyleLargeCard(UIView *card) { return NO; }
void SGRHomeStyleTile(UIView *tile) {}
void SGRHomeUnstyleTile(UIView *tile) {}
void SGRHomeContentChanged(UIView *view) {}
NSString *const SGPlayerTransitionNotification = @"transition";
BOOL SGRedesignAvailable(void) { return ![NSProcessInfo.processInfo.arguments containsObject:@"legacy"]; }
BOOL SGRLegacyNowPlayingHeld(void) { return NO; }
BOOL SGRTabBarMinimized(void) { return minimized; }
void SGRSetTabBarMinimized(BOOL on, BOOL animated) { minimized = on; }

@interface _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton : UIButton
@property NSUInteger marks;
@end
@implementation _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton
- (void)setNeedsLayout { _marks++; [super setNeedsLayout]; }
@end
@interface _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl : UIViewController @end
@implementation _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl @end
@interface PlayerScroll : UIScrollView
@property NSUInteger reads;
@property NSUInteger chainReads;
@end
@implementation PlayerScroll
- (BOOL)isTracking { _reads++; return YES; }
- (BOOL)isDecelerating { return YES; }
- (UIResponder *)nextResponder { _chainReads++; return super.nextResponder; }
@end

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
            scroll.contentOffset = CGPointMake(0, 100);
            HARNESS_CHECK(minimized);
            scroll.contentOffset = CGPointMake(0, 600);
            scroll.contentOffset = CGPointMake(0, 576);
            HARNESS_CHECK(!minimized);
            scroll.contentOffset = CGPointMake(0, 620);
            HARNESS_CHECK(minimized);
            if (!SGRedesignAvailable()) {
                SGSetEnabled(SGRKeyNavbarExpandOnScrollUp, NO);
                scroll.contentOffset = CGPointMake(0, 300);
                HARNESS_CHECK(minimized);
                [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyNavbarExpandOnScrollUp];
            }
            scroll.contentOffset = CGPointZero;
            HARNESS_CHECK(!minimized);
        }
        printf("%s: unchanged outsiders skipped, inside path active\n", argv[1]);
    }
}
