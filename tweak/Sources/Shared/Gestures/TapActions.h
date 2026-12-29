// What a double tap and a hold on the bar at the bottom do: on each tab, and on the now playing bar. None by default,
// and then a tap goes through as it always did. The actions are those of the player's gestures (Gestures.h) and a few
// that open something. Main thread only.
#import <UIKit/UIKit.h>
#import "Gestures.h"

// A place is a tab's identity (Shared/Navigation/BarTabs.h) or this.
extern NSString *const SGTapNowPlayingBar;

typedef NS_ENUM(NSInteger, SGTapKind) {
    SGTapDouble,
    SGTapHold,
    SGTapSwipeUp,
    SGTapSwipeSide,
};

// Stored by number, with SGGestureAction's numbers below these. 102 is taken by upstream's DJ, which is not here.
typedef NS_ENUM(NSInteger, SGTapAction) {
    SGTapSearch = 100,   // Search with the keyboard up
    SGTapQueue = 101,
    SGTapLyrics = 103,   // the redesign's player only
    SGTapMusicRecognition = 104,
};

// The places set, as dictionaries: "place", and "double" and "hold" with an action's number.
#define SGKeyTapActions @"spotifyglass.taps"

NSUInteger SGTapActionsGeneration(void);
// The action set for a place, 0 for none. A hold on Home is none: it opens Retrine settings. So is one that does not
// apply now: lyrics in the native look.
NSInteger SGTapActionOf(NSString *place, SGTapKind kind);
// The action picked for it, whether or not it applies now.
NSInteger SGTapPickedOf(NSString *place, SGTapKind kind);
void SGSetTapAction(NSString *place, SGTapKind kind, NSInteger action);
BOOL SGTapTakesHold(NSString *place);
BOOL SGTapTakesSwipeSide(NSString *place);
// Whether any place has one.
BOOL SGTapAnySet(void);
// The actions a page offers, in order, and the name of one, in the user's language. Lyrics only in the redesign.
NSArray<NSNumber *> *SGTapActionChoices(BOOL lyrics);
NSString *SGTapActionName(NSInteger action);

// A tap on `place`. NO when no double tap is set there: the caller goes on at once. Else YES, and `single` runs once no
// second tap has come (0.3 s), or the action does as the second one comes, and `twice` after it. A tap on another place
// drops the first, but a tab and the now playing bar both get theirs: the first runs at once. So every tap a tab takes is
// said here while one waits, whether or not its own place has a double tap.
BOOL SGTapWaits(NSString *place, void (^single)(void), void (^twice)(void));
BOOL SGTapWaiting(void);
// Does what is set for a place.
void SGTapPerform(NSString *place, SGTapKind kind);
// A hold or swipe a bar recognized itself: its haptic, and the action.
void SGTapHeld(NSString *place);
void SGTapSwiped(NSString *place, SGTapKind kind);

// The hold on `view`, and its taps too when it is one of Spotify's items (TabRoute.m), not a control, which says its own to
// SGTapWaits. Again on every pass of the bar, as `place` can change and Spotify adds its recognizers later.
void SGTapAttach(UIView *view, NSString *place);
// Offers what is set for `place` as VoiceOver actions of the element `view`, and takes back what is not set any more.
void SGTapSpeak(UIView *view, NSString *place);
// The same on the first element in `view` that is no button, else on `view`.
void SGTapSpeakIn(UIView *view, NSString *place);

// How the redesign opens its lyrics, said once by it.
void SGTapSetLyricsOpener(void (^open)(void));

// The page that sets them for the now playing bar and `tabs` (BarTabs.h). `changed` lays the look's bar out again.
UIViewController *SGTapActionsSettingsPage(NSArray<NSDictionary *> *tabs, void (^changed)(void));
// After a change: the now playing bar takes it up.
void SGTapActionsChanged(void);
