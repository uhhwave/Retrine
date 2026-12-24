#import <Foundation/Foundation.h>

@interface SGTrackRelease : NSObject
@property (nonatomic, copy, readonly) NSString *uri, *title, *year;
@property (nonatomic, readonly) NSUInteger type;
@property (nonatomic, readonly) NSURL *cover;
@property (nonatomic, readonly) BOOL current;
@end

typedef void (^SGTrackReleasesCompletion)(NSArray<SGTrackRelease *> *results, BOOL failed, BOOL truncated);

// Main queue. Releasing the lookup cancels the pending transfer and suppresses completion.
@interface SGTrackReleases : NSObject
- (instancetype)initWithTrack:(NSString *)uri completion:(SGTrackReleasesCompletion)completion;
@end
