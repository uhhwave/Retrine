#import <Foundation/Foundation.h>

// Main queue. A nil set indicates a read failure, not an empty library.
NSProgress *SGLyricsSavedTracks(NSArray<NSString *> *tracks, NSString *language, void (^done)(NSSet<NSString *> *saved));
BOOL SGLyricsTranslationIsCurrent(NSString *track, NSString *language, NSUInteger token);
