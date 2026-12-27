#import "../shared/redesigned-page-stubs.m"
#import "../shared/no-music-spectrum.h"
#define HARNESS_ARTIST_IDENTITY
#import "../shared/no-artist-profile.h"

#import "../album/motion-player-double.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Redesigned/Home/Home.h"
NSNumber *SGAlbumCoverGeneration(NSString *uri) { return nil; }
NSURL *SGAlbumCoverPassiveStillURL(NSString *uri) { return nil; }
NSDictionary *SGAlbumCoverPeekRecord(NSString *uri) { return nil; }

CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) {}
void SGRHomeContentChanged(UIView *view) {}
NSString *SGRHomeShelfIdentity(UIView *shelf) { return nil; }
void SGRHomeNoteShelf(NSString *identity) {}
BOOL SGRHomeShelfHidden(NSString *identity) { return NO; }
BOOL SGRHomeInTopPicks(UIView *view) { return NO; }
NSString *SGRHomeTopPicksFrom(void) { return nil; }
void SGRHomeMeasureAgain(UIView *view) {}
BOOL SGRHomeTopPicksActive(void) { return NO; }
UICollectionView *SGRHomeShelfList(UIView *shelf) { return nil; }
NSArray *SGRHomeHiddenShelves(void) { return @[]; }
void SGRHomeSelectShelf(NSString *identity) {}
void SGRHomeSetShelfShown(NSString *identity, BOOL shown) {}

BOOL fixtureReduceTransparency, fixtureContrast;
#define UIAccessibilityIsReduceTransparencyEnabled() (fixtureReduceTransparency || UIAccessibilityIsReduceTransparencyEnabled())
#define UIAccessibilityDarkerSystemColorsEnabled() (fixtureContrast || UIAccessibilityDarkerSystemColorsEnabled())
#import "Redesigned/Kit/SGRTokens.m"
BOOL SGRAccentIsToken(UIColor *color) { return color && color == SGRAccentColor(); }

void SGPlayFeedback(SGFeedback feedback) {}
NSURL *artistHarnessRoute;
BOOL SGOpenSpotifyURI(NSURL *uri) { artistHarnessRoute = uri; return YES; }
NSArray *artistHarnessQueue;
NSArray *artistHarnessLiked;
BOOL SGAddLikedTracks(NSArray<NSURL *> *tracks, void (^done)(BOOL)) {
    artistHarnessLiked = tracks;
    done(YES);
    return YES;
}
void SGQueueTrackURIs(NSArray *uris, void (^done)(BOOL)) {
    artistHarnessQueue = uris;
    done(YES);
}
void SGShowQueueConfirmation(UIWindow *window, NSString *detail) {}
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    if ([title isEqual:@"Added to Liked Songs"] && artistHarnessLiked.count) return;
    [NSException raise:@"Unexpected artist notice" format:@"%@", title];
}
@end

NSDictionary *SGLocalFileTags(NSString *uri) { return nil; }
NSNotificationName const SGLocalMusicIndexDidChangeNotification = @"ArtistHarnessIndex";
SGLocalMusicIndex *artistHarnessIndex;
NSArray *artistHarnessAlbum;
@implementation SGLocalMusicStore
+ (instancetype)sharedStore {
    static SGLocalMusicStore *store;
    if (!store) store = [SGLocalMusicStore new];
    return store;
}
- (SGLocalMusicIndex *)index { return artistHarnessIndex; }
- (void)reload {}
@end
@implementation SGPage
@end
@interface SGLocalMusicPage ()
@property (nonatomic, copy) NSArray *fixtureAlbum;
@end
@implementation SGLocalMusicPage
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray *)key {
    if (!(self = [super init])) return nil;
    if (!index && [kind isEqual:@"album"]) self.fixtureAlbum = key;
    return self;
}
@end
void SGShowPage(UIViewController *owner, UIViewController *page) {
    if (owner && [page isKindOfClass:SGLocalMusicPage.class]) artistHarnessAlbum = ((SGLocalMusicPage *)page).fixtureAlbum;
}

// Shared/AlbumQueue/AlbumQueueMenu.x: a tapped album header ⋯ records its album for the menu; no menu here.
void SGAlbumQueueMarkSource(UIView *view) {}
// Album/AlbumField.x: the page is in no navigation controller here.
void SGRClearPageNavigationBar(UIView *view) {}
UIView *SGRPlaylistPageOf(UIView *view) { return nil; }
BOOL SGMotionAppleMusicOn(void) { return YES; }
void SGRRowPlaceMore(UIView *row, UIView *title) {}
