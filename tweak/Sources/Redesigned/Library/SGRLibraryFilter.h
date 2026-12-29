// Pure protobuf helpers for hiding built-in items (Liked Songs, Your Episodes, Local Files)
// from Spotify's YourLibraryService.StreamAll responses without breaking pagination or pin order.
#import <Foundation/Foundation.h>

// Canonical key identifying a YourLibraryRequest stream, ignoring pagination skip/length.
NSData *SGRLibraryFilterListKey(NSData *request);
// Pagination skip offset from YourLibraryRequestHeader (field 11).
uint64_t SGRLibraryRequestSkip(NSData *request);
// Shifts a non-zero pagination skip offset forward by `delta` so later pages stay aligned after removals.
NSData *SGRLibraryShiftRequestSkip(NSData *request, uint64_t delta);
@interface SGRLibraryRemovals : NSObject
- (uint64_t)beforeSkip:(uint64_t)skip list:(NSData *)key;
- (void)record:(NSUInteger)count atSkip:(uint64_t)skip priorRemoved:(uint64_t)prior list:(NSData *)key;
@end
// Removes matching built-in entities from field 2 (entity) and field 3 (pinned_entity) and adjusts
// header counts (field 17 total_count, field 18 pinned_count). Returns nil when unchanged.
NSData *SGRLibraryFilterAnswer(NSData *answer,
                               BOOL hideLikedSongs,
                               BOOL hideYourEpisodes,
                               BOOL hideLocalFiles,
                               uint64_t priorRemovedMain,
                               NSUInteger *removedMain,
                               NSUInteger *removedPins);
