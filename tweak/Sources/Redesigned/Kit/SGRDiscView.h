#import <UIKit/UIKit.h>

@interface SGRDiscView : UIView
@property (nonatomic, strong) UIImage *artwork;
@property (nonatomic) BOOL covered;
@end

// Center the square and the part of the disc that can come out without crossing either margin.
static inline CGRect SGRDiscPair(UIView *disc, CGRect square, CGFloat width, CGFloat margin) {
    CGFloat across = square.size.width * 0.92;
    CGFloat shows = MAX(0, MIN(across * 0.52, width - square.size.width - 2 * margin));
    square.origin.x -= shows / 2;
    disc.frame = CGRectMake(CGRectGetMaxX(square) + shows - across, CGRectGetMidY(square) - across / 2, across, across);
    return square;
}
