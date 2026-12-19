#import "AlbumSearch.h"

static SGModRow *SGAlbumSearchRow(void) {
    return SGSwitchRow(SGL(@"settings.album.search", @"Pull down to search tracks"),
                       SGL(@"settings.album.search_hint", @"Pull down at the top of an album or EP to search by track title or artist, including featured artists."),
                       SGKeyAlbumPullSearch);
}
