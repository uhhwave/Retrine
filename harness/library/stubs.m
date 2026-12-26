#import "../shared/redesigned-page-stubs.m"
BOOL SGRLibraryPinnedRowAvailable(void) { return NO; }
void SGRLookDressHeader(UIView *header) {}
#import "../album/motion-player-double.h"
#import "../shared/placeholder-artwork.m"
#import "../shared/no-music-spectrum.h"
#import "Shared/AppBackground/SGAppBackgroundView.h"
SGAppBackgroundView *SGBackgroundForRoot(UIView *root) { return nil; }
void SGRLayoutPageAmbient(UIView *owner, UIView *page, UIScrollView *list) {}

// Shared/AlbumQueue/AlbumQueueMenu.x: a tapped album header ⋯ records its album for the menu; no menu here.
void SGAlbumQueueMarkSource(UIView *view) {}
// ContextMenu.x: the + opens its Create sheet as the system menu (harness/system-menu's `create` covers it); no menu here.
void SGRSystemMenuWatchCreate(UIView *button) {}
void SGRWatchLegacyLibraryCreateDropdown(UIView *button) {}
