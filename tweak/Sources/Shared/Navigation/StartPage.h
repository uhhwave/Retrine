// The tab Spotify starts on, in place of its own choice. It is read once at launch, and counts only for the first page
// of a launch: Spotify coming back from the background stays where it was, and a launch with a page of its own (a link, a
// notification, a widget, a Siri or Home Screen shortcut, Handoff) keeps that page. So does one the user has started to
// use: from the first touch, or the first page opened any other way, no tab opens under them.
#import <UIKit/UIKit.h>

// The identity of the tab (BarTabs.h). Unset is Spotify's own start.
#define SGKeyStartPage @"spotifyglass.startPage"
#define SGStartPageOpenedNotification @"SGStartPageOpened"

// Whether this launch still has a tab to open: NO from the start with none picked, and for good once it was opened or
// given up.
extern BOOL SGStartPagePending;
// While it is pending, asked by each look's Navbar.x after it placed its tabs.
void SGStartPageTabsPlaced(void);
// The launch has a page of its own or the user went first: said by the hooks here, by Links.x for a link it took over or
// opens, and by TapActionStore.m for a tap on the bar, which VoiceOver sends with no touch.
void SGStartPageGiveUp(void);

// The name of the tab picked among those the bar shows, Spotify's default when none is or that tab is not there any
// more, and the page to pick it on.
NSString *SGStartPageName(NSArray<NSDictionary *> *shown);
UIViewController *SGStartPageSettingsPage(NSArray<NSDictionary *> *shown);
