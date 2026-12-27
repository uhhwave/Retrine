#import <UIKit/UIKit.h>

UILabel *SGUpdateLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color);
UIStackView *SGUpdateStack(NSArray<UIView *> *views, CGFloat spacing);
UIView *SGUpdateRule(void);
void SGUpdateGlass(UIView *host, CGFloat radius);
UIButton *SGUpdateClose(id target, SEL action);

@interface SGVersionTimeline : UIControl
@property (nonatomic, readonly) NSUInteger selection;
- (void)setVersions:(NSArray<NSString *> *)versions selection:(NSUInteger)index;
@end

@interface SGInstallSlider : UISlider
@property (nonatomic, copy) NSString *title;
@end
