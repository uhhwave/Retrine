// The Search redesign: Spotify's Browse page (the Search tab before anything is typed) kept, with its controllers,
// list and cards, decluttered to the categories on black and restyled from the Kit. The glass search field is the
// Navbar part's (Redesigned/Navbar/SearchField.x).
//
//     SearchSections.x  an allow list of the page's cells: the category cards stay; the watch feed carousels
//                       (Playlists you can watch, Explore episodes for you), promos and any new kind collapse, and the
//                       cards below move up by the spacing the collapsed ones leave
//     SearchPage.x      the header the way Home has it: a large title, the avatar at the trailing edge, Spotify's camera
//                       only when asked for, no scrim; and the page's layout pass, which measures that spacing
//     SearchCards.x     a featured opening row over compact category cards, giving under a press
//     SearchResultColor.x  the top result's cover colors the results list and the header behind it, the top result
//                       stands on a card (SearchTopCard.inc), and SearchActions.inc completes the field and folds
//                       the other suggestions into one row of pills
//     SearchFilterGlass.x  filter chips on Liquid Glass from iOS 26
//     SearchSettings.m  the redesign's Search settings page
//
// Every hook installs only while Redesigned UI is on (SGRedesignedUI).
// Threading: main thread only.
#import <UIKit/UIKit.h>

// Read at launch, each on until switched off (SearchSettings.m). SearchSections.x: the watch feed carousels collapse,
// and every other kind but the category cards (promos, showcases, anything new) does.
#define SGRKeySearchHideWatchFeeds @"spotifyglass.redesign.search.hide.watchFeeds"
#define SGRKeySearchHideOther @"spotifyglass.redesign.search.hide.other"
// SearchCards.x: the category cards on tinted glass; off, they are Spotify's own.
#define SGRKeySearchGlassCards @"spotifyglass.redesign.search.glassCards"
#define SGRKeySearchResultColor @"spotifyglass.redesign.search.resultColor"
#define SGRKeySearchTopCard @"spotifyglass.redesign.search.topCard"
#define SGRKeySearchCompletion @"spotifyglass.redesign.search.completion"
// Off until switched on, read on every layout of the page (SearchPage.x): Spotify's camera, which scans a Spotify Code,
// beside the avatar on one glass capsule with it, its action Spotify's.
#define SGRKeySearchSpotifyCodes @"spotifyglass.redesign.search.spotifyCodes"
@class SGRPagePreview, SGModSection;
SGRPagePreview *SGRSearchPreview(void);
NSArray<SGModSection *> *SGRSearchSections(void);

// The page's list (trees/clean/search/01.txt:24).
extern NSString *const SGRSearchListIdentifier;
void SGRRefreshSearchResults(UIView *view);

// The recorded Browse grid and the settings miniature both fit two cards across.
static const NSInteger SGRSearchColumns = 2;

// SearchSections.x: measures how far the cards sit below the top of the list because of the sections collapsed above
// them, and moves every cell of the list up by that much and the end of its content with them. Cheap to call on every
// layout pass of the page.
void SGRSearchCloseGap(UICollectionView *list);
