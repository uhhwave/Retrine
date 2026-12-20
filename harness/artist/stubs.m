#import "../shared/redesigned-page-stubs.m"
#import "../shared/no-music-spectrum.h"
#import "../shared/no-artist-profile.h"

#import "../album/motion-player-double.h"
#import "Shared/Haptics/Haptics.h"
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

// Shared/AlbumQueue/AlbumQueueMenu.x: a tapped album header ⋯ records its album for the menu; no menu here.
void SGAlbumQueueMarkSource(UIView *view) {}
// Album/AlbumField.x: the page is in no navigation controller here.
void SGRClearPageNavigationBar(UIView *view) {}
UIView *SGRPlaylistPageOf(UIView *view) { return nil; }
BOOL SGMotionAppleMusicOn(void) { return YES; }
