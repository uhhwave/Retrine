#import "LyricsSources.h"

// An interrupted timed sheet carries its completed provider replies into the next walk.
@interface SGLyricsResult ()
@property (nonatomic) BOOL resumed;
@property (nonatomic, copy) NSDictionary<NSString *, id> *prefetchReplies;
@end

@interface SGLyricsQuery ()
@property (nonatomic, copy) NSDictionary<NSString *, id> *prefetchReplies;
@property (nonatomic, strong) NSMutableSet<NSString *> *unavailable;
@property (nonatomic, copy) NSString *recordingISRC;
@end

SGLyricsResult *SGLyricsPickedSnapshot(SGLyricsResult *result);
