#import <Foundation/Foundation.h>

// A look with a live accent supplies its reader and change signal to newly created controls.
static NSNotificationName const SGEffectiveAccentRequested = @"spotifyglass.appearance.requestEffectiveAccent";
typedef NSInteger (*SGAccentReader)(void);
@protocol SGEffectiveAccentConsumer <NSObject>
- (void)observeAccent:(SGAccentReader)reader notification:(NSNotificationName)notification;
@end
