#import <Foundation/Foundation.h>

// Main queue. A nil set indicates a read failure, not an empty library.
NSProgress *SGLyricsSavedTracks(NSArray<NSString *> *tracks, NSString *language, void (^done)(NSSet<NSString *> *saved));
BOOL SGLyricsTranslationIsCurrent(NSString *track, NSString *language, NSUInteger token);

// Library refresh metadata for SGLyricsAIResultDidChangeNotification.
typedef NS_ENUM(NSInteger, SGLyricsLibraryChange) {
    SGLyricsLibraryRefresh, SGLyricsLibraryDeleteAll, SGLyricsLibraryRemove,
    SGLyricsLibraryRestore, SGLyricsLibraryRetry, SGLyricsLibraryImport
};
#define SGLyricsLibraryChangeKey @"spotifyglass.lyrics.libraryChange"
#define SGLyricsRemovedTranslationKeys @"spotifyglass.lyrics.removedTranslationKeys" // NSSet of active translation keys, not AI or recovery
NSString *SGLyricsTranslationRecordKey(NSString *track, NSString *language);
