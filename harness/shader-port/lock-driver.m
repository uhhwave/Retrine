#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

NSBundle *cardBundle;
NSBundle *SGResourceBundle(void) { return cardBundle; }

int64_t cardDeadline;
__weak dispatch_source_t cardTimer;
static dispatch_time_t cueTime(dispatch_time_t start, int64_t delta) {
    cardDeadline = delta;
    return dispatch_time(start, delta);
}
static void armCue(dispatch_source_t source, dispatch_time_t at, uint64_t repeat, uint64_t leeway) {
    cardTimer = source;
    dispatch_source_set_timer(source, at, repeat, leeway);
}
#define dispatch_time cueTime
#define dispatch_source_set_timer armCue
#import "Shared/ShaderPort/SGPortLockScreen.m"
#undef dispatch_time
#undef dispatch_source_set_timer

void (^cardSnapshot)(UIImage *, NSError *);
NSString *cardText, *cardCSS;
@interface CardWebView : UIView
@property (nonatomic, weak) id<WKNavigationDelegate> navigationDelegate;
@end
@implementation CardWebView
- (instancetype)initWithFrame:(CGRect)frame configuration:(WKWebViewConfiguration *)config {
    return [super initWithFrame:frame];
}
- (void)loadHTMLString:(NSString *)html baseURL:(NSURL *)base {
    [self.navigationDelegate webView:(id)self didFinishNavigation:nil];
}
- (void)stopLoading { cardSnapshot = nil; }
- (void)callAsyncJavaScript:(NSString *)script arguments:(NSDictionary *)arguments inFrame:(id)frame
             inContentWorld:(id)world completionHandler:(void (^)(id, NSError *))reply {
    cardText = arguments[@"d"][@"line"];
    if ([arguments[@"setup"] isKindOfClass:NSDictionary.class]) cardCSS = arguments[@"setup"][@"css"];
    reply(@640, nil);
}
- (void)takeSnapshotWithConfiguration:(id)config completionHandler:(void (^)(UIImage *, NSError *))reply {
    cardSnapshot = reply;
}
@end
UIImage *overBudget;
static NSData *encodedCard(UIImage *image, CGFloat quality) {
    if (image == overBudget) return [NSMutableData dataWithLength:24 * 1024 * 1024 + 1];
    return UIImageJPEGRepresentation(image, quality);
}
#define UIImageJPEGRepresentation encodedCard
#define WKWebView CardWebView
#import "Shared/ShaderPort/SGPortCards.m"
