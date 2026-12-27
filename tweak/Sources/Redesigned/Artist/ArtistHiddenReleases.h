// Releases the user hid from one artist's page, on this device: the release stays in Spotify and on every other
// artist's page. The hold that hides one is here; ArtistSections.x puts it on the rows and drops hidden releases from
// the artist page's list and its Show all page; the Artists settings page lists them to show again (ArtistSettings.m).
#import <UIKit/UIKit.h>
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

// { artist URI: { album URI: [release title, artist name] } }, the names only to list them by.
#define SGRKeyArtistHiddenReleases @"spotifyglass.redesign.artist.hiddenReleases"
#define SGRKeyFollowingHiddenReleases @"retrine.following.hiddenReleases"
#define SGRKeyFollowingHideNonReleases @"retrine.following.hideNonReleases"
#define SGRFollowingFilterDidChange @"app.retrine.following.filter"
#define SGRFollowingHiddenReleasesDidChange @"app.retrine.following.hiddenReleases"

static inline BOOL SGRFollowingHiddenReleasesValid(id releases) {
    if (![releases isKindOfClass:NSDictionary.class]) return NO;
    for (id album in releases) {
        NSArray *names = releases[album];
        if (!SGSpotifyValidURI(album, @"album") || ![names isKindOfClass:NSArray.class] || names.count != 2 ||
            ![names[0] isKindOfClass:NSString.class] || ![names[1] isKindOfClass:NSString.class]) return NO;
    }
    return YES;
}

NSDictionary<NSString *, NSArray<NSString *> *> *SGRFollowingHiddenReleases(void);
void SGRFollowingSetReleaseHidden(NSString *album, NSString *title, NSString *artist, BOOL hidden);

// Whether `value` is that shape, for a settings file before it is imported.
static inline BOOL SGRArtistHiddenReleasesValid(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    for (id artist in value) {
        NSDictionary *releases = value[artist];
        if (!SGSpotifyValidURI(artist, @"artist") || !SGRFollowingHiddenReleasesValid(releases) || !releases.count) return NO;
    }
    return YES;
}

// Posted on the main thread after a release is hidden or shown again.
extern NSNotificationName const SGRArtistHiddenReleasesDidChange;

NSDictionary<NSString *, NSDictionary<NSString *, NSArray<NSString *> *> *> *SGRArtistHiddenReleases(void);
BOOL SGRArtistReleaseHidden(NSString *artistURI, NSString *albumURI);
// Hidden keeps the two names to list it by; shown again forgets them. Invalid URIs change nothing.
void SGRArtistSetReleaseHidden(NSString *artistURI, NSString *albumURI, NSString *title, NSString *artistName, BOOL hidden);
void SGRArtistSetReleasesHidden(NSString *artistURI, NSDictionary<NSString *, NSString *> *titles, NSString *artistName, BOOL hidden);

// The album a row shows, nil for a row that is no release, with the artist whose page lists it and, where asked
// (each out pointer may be NULL), the row's title and the artist's name. Read as the row is held.
typedef NSString *(^SGRHeldRelease)(UICollectionViewCell *cell, NSString **artistURI, NSString **title, NSString **artistName);
// A hold on `cell` that offers to hide the release `held` reads off it, and only on a release: other holds inside the
// cell wait for it there, and anywhere else it takes no touch.
void SGRArtistAddReleaseHold(UICollectionViewCell *cell, SGRHeldRelease held, void (^selectRelease)(NSString *album),
                             void (^editRelease)(NSString *artist, NSString *album));
