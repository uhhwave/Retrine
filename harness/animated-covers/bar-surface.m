#import "Core/SGCore.h"
#import "../harness-fail.h"
#define SGRedesignedUI() NO
#define SGRGlassEffect CoverFixtureBarGlassEffect
#import "Bar.gen.m"
NSString *const SGRRadioDidChange = @"harness.radio";
UIView *SGRRadioMiniPlayer(UIView *existing) { return nil; }
#undef SGRGlassEffect
#import "Redesigned/Player/Player.h"

BOOL SGRedesignAvailable(void) { return YES; }
UIView *SGRCopyBarGlass(UIView *pane) { HARNESS_FAIL(@"unexpected mini-player glass in the 26+ morph"); }
void SGRDropTabStandIn(UIView *snapshot) { snapshot.alpha = 0; }
void SGRRetireBarStandIn(UIView *snapshot) { HARNESS_FAIL(@"unexpected Legacy stand-in"); }
void SGRSyncCompactStandIns(id transition, BOOL morph, BOOL inlineGlass) { HARNESS_CHECK(!inlineGlass); }
@implementation SGRMorphAttachment
- (void)retireOnStop:(UIViewPropertyAnimator *)animator { HARNESS_CHECK(animator != nil); }
- (void)retire { HARNESS_FAIL(@"unexpected Legacy attachment"); }
@end

SGAppFont SGAppFontDrawn(void) { return SGAppFontSystem; }

__weak UIView *sgr_nowPlayingRoot;
UIColor *SGColorRGB(NSInteger rgb) { return UIColor.blackColor; }
UIColor *SGRAccentColor(void) { return nil; }
NSInteger SGRAccentRGB(void) { return 0; }
NSInteger SGRPickedAccentRGB(void) { return SGRAccentRGB(); }
BOOL SGHidden(NSString *key) { return SGFlag(key, NO); }
id SGFlagOverride(NSString *key) { return nil; }
void SGRBarPlaceConnect(UIView *bar) {}
void SGRProgressVisibilityChanged(void) {}
void SGRPressAnimateLayer(CALayer *layer, NSString *key, id value, BOOL animated) {}
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
BOOL SGRPlayerSkinShowing(void) { return NO; }
SGRLook *SGRLookNow(void) { return nil; }
void SGRLookDressCard(UIView *glass, UIView *bar, CGFloat radius) {}
UIFont *SGRLookFont(UIFont *font) { return font; }
CGRect SGRTabBarGlassRow(UIView *host) { return CGRectNull; }
BOOL SGRUIKitTabBarOn(void) { return NO; }
BOOL SGRUIKitTabBarMinimized(void) { return NO; }
CGRect SGRUIKitAccessoryFrame(UIView *host) { return CGRectNull; }
CGFloat (^SGPlayerBarDrop)(void);
CGRect (^SGPlayerBarRow)(UIView *host);
void SGPlayerBarMoved(void) {}
CGRect SGRTabBarInlineSlot(UIView *host, CGFloat height) { return CGRectNull; }
// The bar styling these serve never runs here: SGRedesignedUI() is NO.
NSHashTable<UIView *> *sgr_nowPlayingPainted;
@implementation SGLegacyGlassView
- (void)setSolidFill:(UIColor *)fill { HARNESS_FAIL(@"unexpected Legacy bar glass"); }
@end
UIView *SGGlassFor(UIView *host, const void *key) { HARNESS_FAIL(@"unexpected bar glass"); }
UIVisualEffect *CoverFixtureBarGlassEffect(void) { HARNESS_FAIL(@"unexpected bar glass effect"); }
void SGRShowGlass(UIView *shape, BOOL shown) { HARNESS_FAIL(@"unexpected bar glass visibility"); }
void SGRPressWatch(UIView *view, SGRPressKind kind, BOOL (^begins)(UITouch *touch), void (^changed)(BOOL pressed, BOOL tapped)) {
    HARNESS_FAIL(@"unexpected bar press watch");
}
BOOL SGRPressOnSmallControl(UITouch *touch, UIView *container) { HARNESS_FAIL(@"unexpected bar press"); }
BOOL SGOpenSpotifyURI(NSURL *uri) { HARNESS_FAIL(@"unexpected URI %@", uri); }
void SGRPlayerShowLyricsOnOpen(void) { HARNESS_FAIL(@"unexpected lyrics open"); }

void CoverFixtureBarLayout(UIView *card, BOOL regular) {
    sg_capsule = regular;
    sg_cardGlass = (id)card;
    restyleCardContent(card, card.bounds.size.height);
}
void CoverFixtureMini(UIView *card) {
    sg_card = card;
    CoverFixtureBarLayout(card, NO);
}
