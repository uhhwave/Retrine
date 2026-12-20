#import "LyricsSources.h"

// The walk owner initializes shared state once, including the thread-safe pin and metadata stores.
void SGLyricsSourcesSetUp(void);
void SGLyricsInitializeMetadata(NSUInteger keptTracks);
void SGLyricsInitializePins(void);

void SGLyricsForgetCredit(NSString *trackID);
NSNumber *SGLyricsPinForTrack(NSString *trackID, BOOL *alsong);
void SGLyricsRemovePin(NSString *trackID);
void SGLyricsInstallPinnedAnswer(NSString *trackID, NSNumber *identifier, SGLyricsResult *result);
