#import "LyricsSources.h"

// The walk owner initializes shared state once, including the thread-safe pin and metadata stores.
void SGLyricsSourcesSetUp(void);
void SGLyricsInitializeMetadata(NSUInteger keptTracks);
void SGLyricsInitializePins(void);

void SGLyricsForgetCredit(NSString *trackID);
NSString *SGLyricsRawCreditFor(NSString *trackID);
NSArray *SGKaraokeInstalledLines(NSString *track);
SGLyricsResult *SGKaraokeCommunityProjection(NSString *track, SGLyricsResult *answer);
void SGLyricsSourcesChanged(NSArray *selection);
void SGLyricsPlayingReport(NSString *track);
SGLyricsInterest *SGLyricsPlaybackInterest(NSString *track);
void SGKaraokeForgetMissedPick(NSString *track);
NSNumber *SGLyricsPinForTrack(NSString *trackID, BOOL *alsong);
void SGLyricsRemovePin(NSString *trackID);
void SGLyricsInstallPinnedAnswer(NSString *trackID, NSNumber *identifier, SGLyricsResult *result);
