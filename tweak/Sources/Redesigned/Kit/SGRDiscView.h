#import <UIKit/UIKit.h>
#import "Core/SGPrefs.h"

typedef NS_ENUM(NSInteger, SGRDiscPrint) {
    SGRDiscArtwork, SGRDiscColour, SGRDiscSilver, SGRDiscNone, SGRDiscVinyl
};

static inline SGRDiscPrint SGRDiscPrintFor(NSString *key) {
    NSInteger value = SGInt(key, SGRDiscArtwork);
    return value >= SGRDiscArtwork && value <= SGRDiscNone ? (SGRDiscPrint)value : SGRDiscArtwork;
}

@interface SGRDiscView : UIView
@property (nonatomic, strong) UIImage *artwork;
@property (nonatomic, strong) UIColor *albumColour;
@property (nonatomic) SGRDiscPrint print;
@property (nonatomic) BOOL tilt;
@property (nonatomic) BOOL covered;
@property (nonatomic, readonly) CALayer *printLayer;
@property (nonatomic, copy) dispatch_block_t open;
@property (nonatomic) CGRect exposedFrame;
- (void)turnForScroll:(CGFloat)scrolled;
- (void)slideOutFrom:(CGFloat)x;
@end

@interface SGRDiscViewer : UIViewController <UIScrollViewDelegate, UIGestureRecognizerDelegate>
- (instancetype)initWithSource:(SGRDiscView *)source refresh:(dispatch_block_t)refresh;
@property (nonatomic, readonly) SGRDiscView *disc;
@property (nonatomic, readonly) BOOL visible;
- (void)setMotionActive:(BOOL)active;
@end

static inline CGFloat SGRDiscTurn(CGPoint from, CGPoint to) {
    return atan2(from.x * to.y - from.y * to.x, from.x * to.x + from.y * to.y);
}

static inline CGFloat SGRDiscAngularVelocity(CGPoint point, CGPoint velocity, CGFloat radius) {
    CGFloat lever = MAX(point.x * point.x + point.y * point.y, radius * radius * 0.25);
    return (point.x * velocity.y - point.y * velocity.x) / lever;
}

// Center the square and the part of the disc that can come out without crossing either margin.
static inline CGRect SGRDiscPair(UIView *disc, CGRect square, CGFloat width, CGFloat margin, BOOL rtl) {
    CGFloat across = square.size.width * 0.92;
    CGFloat shows = MAX(0, MIN(across * 0.52, width - square.size.width - 2 * margin));
    square.origin.x += (rtl ? 1 : -1) * shows / 2;
    CGFloat x = rtl ? CGRectGetMinX(square) - shows : CGRectGetMaxX(square) + shows - across;
    disc.frame = CGRectMake(x, CGRectGetMidY(square) - across / 2, across, across);
    return square;
}
