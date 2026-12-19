#import <UIKit/UIKit.h>

@class SGLyricsRequestContext, SGLyricsResult;
@interface SGRLyricsSourceControl : UIStackView
- (instancetype)initWithTrack:(NSString *)track;
+ (BOOL)missing:(NSString *)track;
+ (void)importForTrack:(NSString *)track;
+ (SGLyricsRequestContext *)previewRecord:(NSDictionary *)record alsong:(BOOL)alsong done:(void (^)(SGLyricsResult *))done;
@end

static inline Class SGRLyricsSourcesControlClass(void) {
    return NSClassFromString(@"SGRLyricsSourceControl");
}
