#import "RecognitionSession.h"

NSString *SGMusicTrackURI(NSData *answer, SGMusicMatch *song);
NSURL *SGMusicSearchURI(SGMusicMatch *song);
extern NSNotificationName const SGMusicHistoryChanged;
NSArray<NSDictionary *> *SGMusicHistory(NSUserDefaults *store);
void SGMusicRemember(NSUserDefaults *store, SGMusicMatch *song);
void SGMusicClear(NSUserDefaults *store);
@class SGLyricsResult;
void SGMusicResolve(SGMusicMatch *song, void (^done)(NSString *uri));
void SGMusicLyrics(SGMusicMatch *song, void (^done)(SGLyricsResult *result, BOOL offline));
