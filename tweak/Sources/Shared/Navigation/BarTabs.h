// The tabs on the bar by their identity, whichever look composes it: one of Spotify's, named for the page it opens so it
// is the same in every language, or the id of a tab the user added. Main thread only.
#import <UIKit/UIKit.h>

// The identity of Spotify's tab labelled `label`, which opens `page` (a look's own reading, else SGStockNavbarPage):
// tab:home, tab:search, tab:collection, tab:create or tab:upsell; a tab of an unknown page goes by its label.
NSString *SGBarStockTabID(NSString *label, NSString *page);

// Said by each look's Navbar.x for every item of the row on each of its passes; `uri` for a tab the user added.
void SGBarTabPlaced(NSString *ident, NSString *uri, UIView *item);
UIView *SGBarTab(NSString *ident);      // nil when it is not on the row; it can be hidden
NSString *SGBarTabID(UIView *item);     // nil for a view that is no item of the row, and for the redesign's Radio tab

// A tab as a settings page lists it, with the name and the link: what a look gives for the tabs its bar shows.
extern NSString *const SGBarTabKeyID;
extern NSString *const SGBarTabKeyTitle;
extern NSString *const SGBarTabKeyURI;   // a tab the user added only
// Whether an item of the row opens a page, and the tabs of `shown` that do: neither Create, Premium nor a link that opens over the page.
BOOL SGBarTabHasPage(UIView *item);
NSArray<NSDictionary *> *SGBarTabsWithPage(NSArray<NSDictionary *> *shown);
