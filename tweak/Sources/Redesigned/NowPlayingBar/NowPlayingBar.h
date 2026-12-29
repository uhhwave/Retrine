// The redesign's now playing bar: the glass card it becomes (NowPlayingBar.x), on an iPad of regular width a capsule
// with shuffle, repeat, lyrics and queue buttons (no switch; Redesigned/Player/Player.h's SGRPlayerIPadRegular), Spotify's device button
// on that card hidden on request (BarConnect.x), glass behind the bar's and the tab bar's stand-ins while
// the player opens and closes (BarTransition.x), and the bar's rows in Mod Settings
// (NowPlayingBarSettings.m). The redesign keeps separate hide switches from Native/NowPlayingBar/.
#import <UIKit/UIKit.h>
#import "Core/SGPrefs.h"
#import "Shared/Connect/ListeningBanner.h"

@class SGModRow;

// The device button on the card, hidden until switched back on (BarConnect.x), as the Music app's mini player has none.
// The minimized row's own choice (SGRKeyBarInlineConnect) wins there.
#define SGRHideBarConnect @"spotifyglass.redesign.hide.barConnect"
#define SGRHideBarProgress @"spotifyglass.redesign.hide.barProgress"
#define SGRHideBarCover @"spotifyglass.redesign.hide.barCover"
extern __weak UIView *sgr_hiddenBarProgress;
// Whether the card is in the minimized tab bar's row with its device button kept there (NowPlayingBar.x tuckExtras).
BOOL SGRBarRowKeepsConnect(void);
// The device button hidden while SGRHideBarConnect is on and the row does not keep it (SGRBarRowKeepsConnect), and
// shown again otherwise, only where this hid it (BarConnect.x). Run on every layout of Spotify's bar and by tuckExtras
// as the card goes into the row or leaves it, so both read the same state in one pass.
void SGRBarPlaceConnect(UIView *bar);
void SGRBarTrackListeningBanner(UIView *tooltip, BOOL listening);
// Spotify builds the saved-state button at launch. The redesign controls its visibility in the stack.
#define SGRBarAddFlag @"ios-feature-nowplayingbar.add_button"
// The device button kept on the card in the minimized tab bar's row (NowPlayingBar.x), off unless set: by
// default the row has the cover, the title and play alone, as the Music app's. Read each time the card goes
// into the row, so a change shows the next time the bar minimizes.
#define SGRKeyBarInlineConnect @"spotifyglass.redesign.nowPlayingBar.inlineConnect"
// The artists on a second line under the title in that row, off unless set, and only when both lines fit the
// bar's height (NowPlayingBar.x SGRBarText). A change lays the bar out again at once.
#define SGRKeyBarInlineArtist @"spotifyglass.redesign.inlinePlayer.artist"
typedef NS_ENUM(NSInteger, SGRBarArtists) {
    SGRBarArtistsAll, SGRBarArtistsMain, SGRBarArtistsNone,
};
#define SGRKeyBarArtists @"spotifyglass.redesign.nowPlayingBar.artists"
typedef NS_ENUM(NSInteger, SGRBarTitleLines) {
    SGRBarTitleLinesOne = 0,
    SGRBarTitleLinesTwo = 1,
};
#define SGRKeyBarTitleLines @"spotifyglass.redesign.nowPlayingBar.titleLines"
typedef NS_ENUM(NSInteger, SGRBarArtistPosition) {
    SGRBarArtistUnder = 0,
    SGRBarArtistBeside = 1,
};
#define SGRKeyBarArtistPosition @"spotifyglass.redesign.nowPlayingBar.artistPosition"
typedef NS_ENUM(NSInteger, SGRBarButtonSize) {
    SGRBarButtonSizeCompact = 0,
    SGRBarButtonSizeStandard = 1,
    SGRBarButtonSizeLarge = 2,
};
#define SGRKeyBarButtonSize @"spotifyglass.redesign.nowPlayingBar.buttonSize"
#define SGRKeyBarNextButton @"spotifyglass.redesign.nowPlayingBar.nextButton"
#define SGRKeyBarControls @"spotifyglass.redesign.nowPlayingBar.controls"
#define SGRKeyBarInlineControls @"spotifyglass.redesign.nowPlayingBar.inlineControls"
#define SGRKeyBarInlineTrackDepth @"spotifyglass.redesign.nowPlayingBar.inlineTrackDepth"
typedef NS_ENUM(NSInteger, SGRBarControls) {
    SGRBarPlayOnly, SGRBarPlayLike, SGRBarPlayNext, SGRBarPreviousPlayNext,
};
static inline BOOL SGRBarLegacyLike(void) {
    id shown = SGFlagOverride(SGRBarAddFlag);
    return shown ? [shown boolValue] : SGFlag(SGKeyStock, NO);
}
static inline SGRBarControls SGRBarFullControls(void) {
    NSInteger choice = SGInt(SGRKeyBarControls, NSNotFound);
    if (choice >= SGRBarPlayOnly && choice <= SGRBarPreviousPlayNext) return choice;
    if (SGRBarLegacyLike()) return SGRBarPlayLike;
    return SGEnabled(SGRKeyBarNextButton) ? SGRBarPlayNext : SGRBarPlayOnly;
}
static inline BOOL SGRBarFullHasNext(SGRBarControls controls) {
    // Older installations could enable both Like and Next. Keep both until a preset is chosen.
    return controls >= SGRBarPlayNext || (controls == SGRBarPlayLike &&
        SGInt(SGRKeyBarControls, NSNotFound) == NSNotFound && SGEnabled(SGRKeyBarNextButton));
}
BOOL SGRBarIsInline(void);
// The cover's shape on the card; the player's open and close morph from it. A change lays the
// bar out again at once.
typedef NS_ENUM(NSInteger, SGRBarArtworkShape) {
    SGRBarArtworkShapeRoundedSquare = 0,
    SGRBarArtworkShapeCircle = 1,
};
#define SGRKeyBarArtworkShape @"spotifyglass.redesign.nowPlayingBar.artworkShape"
#define SGRKeyBarMotion @"spotifyglass.redesign.nowPlayingBar.motion"
UIView *SGRNowPlayingArtworkView(void);
#define SGRKeyBarCompact @"spotifyglass.redesign.nowPlayingBar.compact"

static const CGFloat SGRBarWideSidePt = 500;
static inline BOOL SGRBarSlim(UIWindow *window) {
    CGSize size = window ? window.bounds.size : UIScreen.mainScreen.bounds.size;
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        MIN(size.width, size.height) < SGRBarWideSidePt && !SGFlag(SGKeyStock, NO);
}

static inline BOOL SGRBarCompactByDefault(UIWindow *window) {
    return SGRBarSlim(window) && !UIContentSizeCategoryIsAccessibilityCategory(UIApplication.sharedApplication.preferredContentSizeCategory);
}

static inline SGRBarArtworkShape SGRBarDefaultArtworkShape(UIWindow *window) {
    return SGRBarSlim(window) ? SGRBarArtworkShapeRoundedSquare : SGRBarArtworkShapeCircle;
}

NSArray<SGModRow *> *SGRNowPlayingBarRows(UIWindow *window);

// The bar's glass card in `host`'s coordinates, with its corner radius; CGRectNull before the bar has
// been styled or while it is out of a window (NowPlayingBar.x). The bar keeps its geometry while
// Spotify hides it for the player's open and close.
CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius);
CGRect SGRNowPlayingBarFrameIn(UIView *host);
UIView *SGRNowPlayingCardSource(UIView **glass);
#define SGRRadioBarDidChange @"SGRRadioBarDidChange"
UIView *SGRNowPlayingRadioMini(void);
#if SG_CLOVER
UIView *SGRNowPlayingShaderGlass(void);
#endif
CGRect SGRLegacyNowPlayingTouchRect(UIView *host);
UIView *SGRInlineGlassSource(CGFloat *shift);
void SGRRestoreInlineGlass(void);
UIView *SGRCopyBarGlass(UIView *pane);
void SGRDropTabStandIn(UIView *snapshot);
void SGRRetireBarStandIn(UIView *snapshot);
void SGRSyncCompactStandIns(id transition, BOOL morph, BOOL inlineGlass);
// The artwork on that card in `host`'s coordinates, with its corner radius; CGRectNull when none was found.
CGRect SGRNowPlayingArtworkFrameIn(UIView *host, CGFloat *radius);
// Lays the bar out again at once, into the minimized tab bar's slot or back above the bar
// (Navbar.h's SGRTabBarInlineSlot); TabBar.x calls it inside its own animation.
void SGRNowPlayingBarFollowTabBar(void);
void SGRNowPlayingBarSliderLaidOut(UISlider *slider);
CGFloat SGRNowPlayingInlineHeight(UIWindow *window);
CGFloat SGRNowPlayingCompactHeight(UIWindow *window, CGFloat available);
