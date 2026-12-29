#import "LyricsSources.h"

// An interrupted timed sheet carries its completed provider replies into the next walk.
@interface SGLyricsResult ()
@property (nonatomic) BOOL resumed;
@property (nonatomic, copy) NSDictionary<NSString *, id> *prefetchReplies;
// Only the published answer carries its walk's write, not subsequent provider snapshots.
@property (nonatomic, copy) NSArray<SGKaraokeLine *> *submittedLines;
@property (nonatomic, copy) NSDate *submittedCommunityAt;
@end

@interface SGLyricsQuery ()
@property (nonatomic, copy) NSDictionary<NSString *, id> *prefetchReplies;
@property (nonatomic, strong) NSMutableSet<NSString *> *unavailable;
@property (nonatomic) BOOL unanswered;
@property (nonatomic, copy) NSString *recordingISRC;
@end

SGLyricsResult *SGLyricsPickedSnapshot(SGLyricsResult *result);
