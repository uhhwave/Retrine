#import "Core/SGCore.h"
#import "../harness-fail.h"
#define SGRedesignedUI() NO
#import "Bar.gen.m"
#import "Redesigned/Player/Player.h"

BOOL SGRedesignAvailable(void) { return YES; }
UIView *SGRCopyBarGlass(UIView *pane) { HARNESS_FAIL(@"unexpected mini-player glass in the 26+ morph"); }
void SGRDropTabStandIn(UIView *snapshot) { snapshot.alpha = 0; }
void SGRRetireBarStandIn(UIView *snapshot) { HARNESS_FAIL(@"unexpected Legacy stand-in"); }
void SGRSyncCompactStandIns(id transition, BOOL morph, BOOL inlineGlass) { HARNESS_FAIL(@"unexpected Legacy snapshot sync"); }
@implementation SGRMorphAttachment
- (void)retireOnStop:(UIViewPropertyAnimator *)animator { HARNESS_FAIL(@"unexpected Legacy animator"); }
- (void)retire { HARNESS_FAIL(@"unexpected Legacy attachment"); }
@end

SGAppFont SGAppFontDrawn(void) { return SGAppFontSystem; }

__weak UIView *sgr_nowPlayingRoot;
UIColor *SGColorRGB(NSInteger rgb) { return UIColor.blackColor; }
UIColor *SGRAccentColor(void) { return nil; }
NSInteger SGRAccentRGB(void) { return 0; }
BOOL SGHidden(NSString *key) { return SGFlag(key, NO); }
void SGRBarPlaceConnect(UIView *bar) {}
void SGRPressAnimateLayer(CALayer *layer, NSString *key, id value, BOOL animated) {}
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
CGRect SGRTabBarGlassRow(UIView *host) { return CGRectNull; }
CGRect SGRTabBarInlineSlot(UIView *host, CGFloat height) { return CGRectNull; }

void CoverFixtureBarLayout(UIView *card, BOOL regular) {
    sg_capsule = regular;
    sg_cardGlass = (id)card;
    restyleCardContent(card);
}
