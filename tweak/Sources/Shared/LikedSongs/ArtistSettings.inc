#import "ArtistList.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"

static SGModRow *SGArtistSearchPinnedRow(void) {
    return SGOptionRow(SGL(@"settings.library.liked.pin", @"Pin search and sort"),
                       SGL(@"settings.library.liked.pin_hint", @"Keep the bar at the top while scrolling through an artist’s Liked Songs."),
                       SGKeyArtistSearchPinned);
}
