#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/QueueToast.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "../harness-wait.h"

static BOOL still, solid;
static NSDictionary *prefs;
static NSTimeInterval delay;
NSInteger SGInt(NSString *key, NSInteger fallback) { return prefs[key] ? [prefs[key] integerValue] : fallback; }
BOOL SGFlag(NSString *key, BOOL fallback) { return prefs[key] ? [prefs[key] boolValue] : fallback; }

@implementation SGGlassNotice (NoticeClock)
- (void)performSelector:(SEL)selector withObject:(id)object afterDelay:(NSTimeInterval)interval inModes:(NSArray *)modes {
    if (selector == NSSelectorFromString(@"dismiss")) delay = interval;
    [super performSelector:selector withObject:object afterDelay:interval inModes:modes];
}
@end
BOOL HarnessReduceMotion(void) { return still; }
BOOL HarnessReduceTransparency(void) { return solid; }
BOOL SGRedesignAvailable(void) { return NSClassFromString(@"UIGlassEffect") != Nil; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGHidden(NSString *key) { return NO; }
void SGArtistProfileMarkSource(UIView *view) {}
void SGRequireClasses(NSArray *classes) { HARNESS_FAIL(@"unexpected Spotify hook installation"); }
id SGPlayer(void) { return nil; }
void SGSpclientHeaders(void (^use)(NSDictionary *)) { HARNESS_FAIL(@"unexpected headers request"); }
NSURLSessionDataTask *SGBoundedRequestTask(NSURLRequest *request, NSTimeInterval timeout,
    void (^done)(NSData *, NSURLResponse *, NSError *)) { HARNESS_FAIL(@"unexpected network request"); }

@interface SGAlbumQueuePage : NSObject
@end
@implementation SGAlbumQueuePage
+ (NSString *)albumURI:(id)controller { HARNESS_FAIL(@"unexpected Spotify page lookup"); }
@end

@interface SGAlbumQueueRow : UIControl
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIViewController *menu;
@end

@interface PhoneWindow : UIWindow
@property (nonatomic, strong) UILayoutGuide *phoneSafeArea;
@end
@implementation PhoneWindow
- (UILayoutGuide *)safeAreaLayoutGuide { return self.phoneSafeArea ?: super.safeAreaLayoutGuide; }
@end

static UIView *find(UIView *root, Class type) {
    if ([root isKindOfClass:type]) return root;
    if ([root isKindOfClass:UIVisualEffectView.class]) return nil;
    for (UIView *child in root.subviews) {
        UIView *match = find(child, type);
        if (match) return match;
    }
    return nil;
}

static SGGlassNotice *show(UIWindow *window, NSString *title, NSString *detail) {
    [SGGlassNotice showIn:window title:title detail:detail symbol:@"checkmark.circle.fill"];
    [window layoutIfNeeded];
    SGGlassNotice *notice = nil;
    for (UIView *child in window.subviews) {
        if (![child isKindOfClass:SGGlassNotice.class]) continue;
        HARNESS_CHECK(!notice);
        notice = (SGGlassNotice *)child;
    }
    HARNESS_CHECK([notice.accessibilityLabel hasPrefix:title]);
    HARNESS_CHECK(CGRectContainsRect(CGRectInset(window.safeAreaLayoutGuide.layoutFrame, 0, 110), notice.frame));
    HARNESS_CHECK([window hitTest:notice.center withEvent:nil] == window.rootViewController.view);
    return notice;
}

static void checkText(SGGlassNotice *notice, BOOL rtl) {
    UILabel *label = (UILabel *)find(notice, UILabel.class);
    UIImageView *icon = (UIImageView *)find(notice, UIImageView.class);
    HARNESS_CHECK(icon.image.isSymbolImage);
    CGRect glyph = [icon convertRect:icon.bounds toView:notice];
    CGRect text = [label convertRect:label.bounds toView:notice];
    if (rtl ? CGRectGetMinX(glyph) <= CGRectGetMaxX(text) : CGRectGetMaxX(glyph) >= CGRectGetMinX(text))
        HARNESS_FAIL(@"RTL=%d glyph %@ text %@", rtl, NSStringFromCGRect(glyph), NSStringFromCGRect(text));
    HARNESS_CHECK(CGRectContainsRect(notice.bounds, text));
    HARNESS_CHECK(text.size.height > label.font.lineHeight);
    HARNESS_CHECK([label sizeThatFits:CGSizeMake(text.size.width, CGFLOAT_MAX)].height <= text.size.height);
}

static void checkSuccess(PhoneWindow *window) {
    prefs = @{SGKeyStock: @YES};
    SGShowQueueConfirmation(window, @"2 songs");
    SGGlassNotice *stock = (SGGlassNotice *)find(window, SGGlassNotice.class);
    HARNESS_CHECK(stock && !stock.userInteractionEnabled && delay == 2.5);
    CGSize size = stock.bounds.size;
    prefs = @{SGKeyQueueToastStyle: @1, SGKeyQueueToastSeconds: @3, SGKeyQueueToastSwipe: @YES};
    SGShowQueueConfirmation(window, @"2 songs");
    SGGlassNotice *compact = (SGGlassNotice *)find(window, SGGlassNotice.class);
    HARNESS_CHECK(compact.bounds.size.width < size.width && compact.bounds.size.height < size.height);
    HARNESS_CHECK(compact.userInteractionEnabled && delay == 3);
    UISwipeGestureRecognizer *down = (UISwipeGestureRecognizer *)compact.gestureRecognizers.firstObject;
    HARNESS_CHECK(down.direction == UISwipeGestureRecognizerDirectionDown);
    [NSObject cancelPreviousPerformRequestsWithTarget:compact selector:NSSelectorFromString(@"dismiss") object:nil];
    down.state = UIGestureRecognizerStateRecognized;
    HarnessWhen(@"queue swipe", ^BOOL{ return !compact.superview; }, ^{
        prefs = @{SGKeyQueueToastSeconds: @1};
        SGShowQueueConfirmation(window, nil);
        SGGlassNotice *liked = (SGGlassNotice *)find(window, SGGlassNotice.class);
        HARNESS_CHECK(liked && !liked.userInteractionEnabled && delay == 1);
        HarnessWhen(@"liked queue confirmation expires", ^BOOL{ return !liked.superview; }, ^{
            puts("Glass notice: stock, errors, queue suppression, compact, swipe and duration passed");
            exit(0);
        });
    });
}

static void checkNotice(PhoneWindow *window) {
    prefs = @{SGKeyQueueToastStyle: @2, SGKeyQueueToastSeconds: @1, SGKeyQueueToastSwipe: @YES};
    SGAlbumQueueRow *row = [[SGAlbumQueueRow alloc] initWithFrame:CGRectZero];
    row.menu = window.rootViewController;
    row.uri = @"spotify:album:4eLPsYPBmXABThSJ821sqY";
    [row sendActionsForControlEvents:UIControlEventTouchUpInside];
    SGGlassNotice *failure = (SGGlassNotice *)find(window, SGGlassNotice.class);
    UILabel *title = (UILabel *)find(failure, UILabel.class);
    UIImageView *symbol = (UIImageView *)find(failure, UIImageView.class);
    HARNESS_CHECK([title.text isEqual:@"Spotify 대기열이 아직 준비되지 않았어요."]);
    HARNESS_CHECK([symbol.image isEqual:[UIImage systemImageNamed:@"exclamationmark.circle"]]);
    HARNESS_CHECK(!failure.userInteractionEnabled && delay == 4);
    SGShowQueueConfirmation(window, nil);
    SGShowQueueConfirmation(window, @"2 songs");
    HARNESS_CHECK(find(window, SGGlassNotice.class) == failure);
    printf("Album queue failure: %s (exclamationmark.circle)\n", title.text.UTF8String);

    NSString *english = @"Couldn’t confirm the selection was queued. Check the queue before trying again.";
    SGGlassNotice *first = show(window, english, nil);
    checkText(first, NO);
    HARNESS_CHECK(show(window, english, nil) == first);
    window.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionRightToLeft;
    SGGlassNotice *second = show(window, @"대기열에 곡을 추가했는지 확인할 수 없어요. 다시 시도하기 전에 대기열을 확인해 주세요.", nil);
    HARNESS_CHECK(!first.superview);
    checkText(second, YES);
    UIVisualEffectView *glass = (UIVisualEffectView *)find(second, UIVisualEffectView.class);
    HARNESS_CHECK(glass.effect != nil);
    [CATransaction flush];
    HARNESS_CHECK([second.layer animationForKey:@"transform"] != nil);
    HarnessWhen(@"spring settles", ^BOOL{ return ![second.layer animationForKey:@"transform"]; }, ^{
        HARNESS_CHECK([second accessibilityActivate]);
        HARNESS_CHECK(second.superview && [second.layer animationForKey:@"transform"]);
        solid = YES;
        still = YES;
        SGGlassNotice *third = show(window, @"Added to Queue", @"2 songs");
        HARNESS_CHECK(!second.superview);
        HARNESS_CHECK([third.accessibilityLabel isEqual:@"Added to Queue, 2 songs"]);
        UIVisualEffectView *background = (UIVisualEffectView *)find(third, UIVisualEffectView.class);
        HARNESS_CHECK(!background.effect && CGColorGetAlpha(background.backgroundColor.CGColor) == 1);
        [CATransaction flush];
        UIView *content = find(third, UIStackView.class);
        HARNESS_CHECK([content.layer animationForKey:@"opacity"] && ![third.layer animationForKey:@"transform"]);
        HarnessWhen(@"crossfade settles", ^BOOL{ return ![content.layer animationForKey:@"opacity"]; }, ^{
            HARNESS_CHECK([third accessibilityActivate]);
            HARNESS_CHECK([content.layer animationForKey:@"opacity"] && ![third.layer animationForKey:@"transform"]);
            HarnessWhen(@"accessible dismissal", ^BOOL{ return !third.superview; }, ^{
                solid = NO;
                window.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
                SGGlassNotice *last = show(window, @"Added to Queue", @"1 song");
                UIVisualEffectView *surface = (UIVisualEffectView *)find(last, UIVisualEffectView.class);
                HARNESS_CHECK(!surface.effect && [surface.backgroundColor isEqual:UIColor.blackColor]);
                HarnessWhen(@"automatic dismissal", ^BOOL{ return !last.superview; }, ^{
                    puts("Glass notice: presentation, layout, RTL, passthrough, replacement, motion, contrast, transparency and dismissal passed");
                    checkSuccess(window);
                });
            });
        });
    });
}

@interface NoticeScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) PhoneWindow *window;
@end
@implementation NoticeScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    PhoneWindow *window = [[PhoneWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window = window;
    window.traitOverrides.displayScale = 2;
    window.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionLeftToRight;
    window.rootViewController = [UIViewController new];
    [window makeKeyAndVisible];
    UILayoutGuide *safe = [UILayoutGuide new];
    [window addLayoutGuide:safe];
    window.phoneSafeArea = safe;
    [NSLayoutConstraint activateConstraints:@[
        [safe.widthAnchor constraintEqualToConstant:320],
        [safe.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [safe.topAnchor constraintEqualToAnchor:window.topAnchor constant:59],
        [safe.bottomAnchor constraintEqualToAnchor:window.bottomAnchor constant:-34],
    ]];
    dispatch_async(dispatch_get_main_queue(), ^{ checkNotice(window); });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
