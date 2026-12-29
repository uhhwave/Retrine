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
//     SearchCovers.x    the covers of the rows and of the carousels' cards at the Kit's radii, an artist's circle left round
//     SearchResultColor.x  the top result's cover colors the results list and the header behind it, the top result
//                       is shown large with a Play button (SearchTopCard.inc), and SearchActions.inc completes the field and folds
//                       the other suggestions into one row of pills
//     SearchFilterGlass.x  filter chips on Liquid Glass from iOS 26
//     SearchSettings.m  the redesign's Search settings page
//
// Every hook installs only while Redesigned UI is on (SGRedesignedUI).
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import "Core/SGPrefs.h"
#import "SearchRules.h"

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
// Subtle ambient Liquid Glass glow behind the search bar / top of Search; default ON.
#define SGRKeySearchGlow @"spotifyglass.redesign.search.glow"
// Suggestions mode while typing (0 Chips, 1 Rows, 2 Off). Falls back to legacy SGRKeySearchCompletion when unset.
#define SGRKeySearchSuggestions @"spotifyglass.redesign.search.suggestions"

// Open keyboard automatically on Search tab visit (once per visit, avoiding back-navigation loops); default OFF.
#define SGRKeySearchOpensKeyboard @"spotifyglass.redesign.search.opensKeyboard"
// Hide recent searches; default shown (NO).
#define SGRKeySearchHideRecents @"spotifyglass.redesign.search.hide.recents"
// Granular Search content show/hide toggles (all default shown / SGShownRow).
#define SGRKeySearchHideSongs @"spotifyglass.redesign.search.hide.songs"
#define SGRKeySearchHideArtists @"spotifyglass.redesign.search.hide.artists"
#define SGRKeySearchHideAlbums @"spotifyglass.redesign.search.hide.albums"
#define SGRKeySearchHidePlaylists @"spotifyglass.redesign.search.hide.playlists"
#define SGRKeySearchHidePodcasts @"spotifyglass.redesign.search.hide.podcasts"
#define SGRKeySearchHideAudiobooks @"spotifyglass.redesign.search.hide.audiobooks"
#define SGRKeySearchHideProfiles @"spotifyglass.redesign.search.hide.profiles"
#define SGRKeySearchHideGenres @"spotifyglass.redesign.search.hide.genres"
#define SGRKeySearchHideCards @"spotifyglass.redesign.search.hide.cards"

static inline SGRSearchSuggestionsMode SGRSearchSuggestionsModeNow(void) {
    NSNumber *stored = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeySearchSuggestions];
    return SGRSearchResolveSuggestionsMode(stored, SGEnabled(SGRKeySearchCompletion));
}

static inline BOOL SGRSearchHidesKind(SGRSearchContentKind kind) {
    NSString *key = nil;
    switch (kind) {
        case SGRSearchContentSong: key = SGRKeySearchHideSongs; break;
        case SGRSearchContentArtist: key = SGRKeySearchHideArtists; break;
        case SGRSearchContentAlbum: key = SGRKeySearchHideAlbums; break;
        case SGRSearchContentPlaylist: key = SGRKeySearchHidePlaylists; break;
        case SGRSearchContentPodcast: key = SGRKeySearchHidePodcasts; break;
        case SGRSearchContentAudiobook: key = SGRKeySearchHideAudiobooks; break;
        case SGRSearchContentProfile: key = SGRKeySearchHideProfiles; break;
        case SGRSearchContentGenre: key = SGRKeySearchHideGenres; break;
        case SGRSearchContentCard: key = SGRKeySearchHideCards; break;
        default: return NO;
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSNumber *stored = [defaults objectForKey:key];
    BOOL homeHidePodcasts = [defaults boolForKey:@"spotifyglass.redesign.home.hidePodcasts"];
    return SGRSearchResolveHidesKind(kind, stored, homeHidePodcasts);
}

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
