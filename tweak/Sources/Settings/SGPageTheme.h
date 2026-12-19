#import <UIKit/UIKit.h>

@protocol SGPageTheme <NSObject>
@property (nonatomic, readonly) UIUserInterfaceStyle style;
@property (nonatomic, readonly) UIColor *canvas, *card, *primary, *secondary, *accent, *hairline;
@end

extern id<SGPageTheme> SGPageColors;
static NSNotificationName const SGPageThemeDidChange = @"spotifyglass.appearance.pageThemeChanged";
