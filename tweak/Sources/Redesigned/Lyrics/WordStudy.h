#import "SGRKaraokeInternal.h"

@interface SGRWordStudy : UIView
@property (nonatomic, readonly) NSInteger index;
- (instancetype)initWithLine:(SGKaraokeLine *)line index:(NSInteger)index style:(SGRKaraokeStyle *)style
                       width:(CGFloat)width size:(CGFloat)size preview:(BOOL)preview;
- (void)loadWithResize:(dispatch_block_t)resize;
- (CGFloat)fitBelowLine:(CGFloat)lineHeight viewport:(CGFloat)height compact:(BOOL)compact;
- (void)showTime:(double)ms;
- (NSUInteger)sourceOffsetAt:(CGPoint)point;
@end

UINavigationController *SGRStudySheet(SGRKaraokeLineView *row, SGRKaraokeStyle *style, NSUInteger offset);
