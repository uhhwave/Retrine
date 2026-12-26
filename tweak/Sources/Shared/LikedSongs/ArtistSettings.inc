#import "ArtistList.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"

static SGModRow *SGArtistSearchPinnedRow(void) {
    return SGAppliesAtOnce(SGOptionRow(SGL(@"settings.library.liked.pin", @"Pin search and sort"),
                       SGL(@"settings.library.liked.pin_hint", @"Keep the search bar at the top when scrolling through albums, EPs or an artist’s Liked Songs."),
                       SGKeyArtistSearchPinned));
}
