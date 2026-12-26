#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@class SGRHeaderInfo;

typedef struct { CGFloat pane, leading, cover; } SGRWideSides;
SGRWideSides SGRWideSidesFor(CGSize page, UIEdgeInsets safe, CGRect fold);
BOOL SGRIsWide(UIView *page);
CGFloat SGRWideSongsTop(UIView *page);

@interface SGRWidePane : UIView
+ (instancetype)on:(UIView *)page;
+ (instancetype)fit:(UIView *)page songs:(NSArray<UIView *> *)songs list:(UIScrollView *)list;
- (void)layOut:(SGRHeaderInfo *)info;
- (void)set:(NSLayoutConstraint *)constraint to:(CGFloat)constant;
@property (nonatomic, readonly) CGRect cover;
@property (nonatomic, readonly) CGFloat width;
@end

static inline const void *SGRWidePaneKey(void) {
    return sel_registerName("sgr_widePane");
}
