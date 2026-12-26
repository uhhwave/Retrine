// The app on its side on a phone (Pages/AppLandscape.x, off until switched on), and where a page's header goes then:
// upright, an album's cover is as tall as the page is wide, which sideways left its title and buttons under the screen.
//
//   +----------------------------------------------+
//   |  ( < )  +-------+  Title              ( ... ) |
//   |         | cover |  Artist                     |
//   |         |       |  shuffle  [ Play ]  add     |
//   |         +-------+                             |
//   |         1  First song                         |
//
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Turn the whole app with the phone. An iPad's Spotify does that by itself, so there it is never on.
#define SGRKeyAppLandscape @"spotifyglass.redesign.landscape"
BOOL SGRAppTurns(void);   // read once, at launch

// Whether `view` is a page, a bar or a window of the app on its side. By its own width, which is what its layout goes by:
// in the middle of a turn a view and its window do not agree.
BOOL SGRSideways(UIView *view);
BOOL SGRSidewaysWidth(CGFloat width);
static const CGFloat kSidewaysWidth = 500;
static inline BOOL SGRWideBothWays(CGSize size) {
    return MIN(size.width, size.height) > kSidewaysWidth;
}
UIEdgeInsets SGRSideInsets(UIView *view);
CGFloat SGRContentStart(UIView *header);
static const CGFloat SGRPlayerLeast = 200, SGRUnderPlayer = 48;
static inline UIEdgeInsets SGRPlayerInsets(UIView *view) {
    UIEdgeInsets safe = view.window.safeAreaInsets;
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone && SGRWideBothWays(view.window.bounds.size)) {
        UIEdgeInsets own = view.safeAreaInsets;
        if (own.left > safe.left + SGRPlayerLeast) safe.left = own.left;
        if (own.right > safe.right + SGRPlayerLeast) safe.right = own.right;
    }
    return safe;
}
static inline CGRect SGRCoverAcross(UIView *host) {
    CGFloat width = host.bounds.size.width;
    UIEdgeInsets side = SGRPlayerInsets(host);
    if (MAX(side.left, side.right) < SGRPlayerLeast) return CGRectMake(0, 0, width, 0);
    CGFloat middle = (side.left + width - side.right) / 2;
    CGFloat half = MAX(MIN(middle, width - middle), (width - side.left - side.right) / 2 + SGRUnderPlayer);
    return CGRectMake(middle - half, 0, 2 * half, 0);
}
static inline void SGRFadeUnderPlayer(UIView *cover, UIView *host) {
    const void *key = sel_registerName("sgr_fadeUnderPlayer");
    CAGradientLayer *fade = objc_getAssociatedObject(cover, key);
    UIEdgeInsets side = SGRPlayerInsets(host);
    CGFloat width = cover.bounds.size.width;
    if (MAX(side.left, side.right) < SGRPlayerLeast || width <= 0) {
        if (fade && cover.layer.mask == fade) cover.layer.mask = nil;
        return;
    }
    if (cover.layer.mask && cover.layer.mask != fade) return;
    if (!fade) {
        fade = [CAGradientLayer layer];
        fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
        objc_setAssociatedObject(cover, key, fade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL left = side.left > side.right;
    CGRect frame = cover.bounds;
    if (cover.layer.mask == fade && CGRectEqualToRect(fade.frame, frame) && fade.startPoint.x == (left ? 0 : 1)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    fade.frame = frame;
    fade.startPoint = CGPointMake(left ? 0 : 1, 0);
    fade.endPoint = CGPointMake(left ? SGRUnderPlayer / width : 1 - SGRUnderPlayer / width, 0);
    cover.layer.mask = fade;
    [CATransaction commit];
}
void SGRLayOutAgain(UIView *page);
CGRect SGRHeaderRoom(UIView *header);

// A header sideways, in its own coordinates with its top at the top of the screen: the cover and, beside it, the block
// of text and buttons (SGRHeaderInfo with `leading`), both ending on the same line.
typedef struct { CGRect cover, text; } SGRSidewaysHeader;
SGRSidewaysHeader SGRSidewaysHeaderIn(UIView *header);
CGRect SGRSidewaysCoverIn(UIView *header);   // zero upright
// How tall such a header is, on this phone.
CGFloat SGRSidewaysHeaderHeight(void);

// What a header measured at another width or column count is wrong, and its first pass after the turn back can still find
// Spotify's views as they were. Called on every pass: at that first one `forget` drops what was measured, and once more on
// the next turn of the run loop and when the app has turned, each time before the page lays out again.
void SGRForgetSideways(UIView *header, void (^forget)(void));

// How far a button pinned in a page's corner is from its side, and from the top of the screen (SGRActionRow.m), where
// UIKit puts the navigation bar's back button sideways.
CGFloat SGRSidewaysCornerSide(UIView *page);
extern const CGFloat SGRSidewaysCornerTop;
