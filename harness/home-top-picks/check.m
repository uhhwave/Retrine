#import "../harness-wait.h"
#import "../album/motion-player-double.h"
#import "HomeSettings.m"

static char kLargeKey;
#include "cards.inc"

@interface _TtC16Home_CarouselKit29TouchCancellingCollectionView : UICollectionView
@end
@implementation _TtC16Home_CarouselKit29TouchCancellingCollectionView
@end

CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) {}
SGRHomePageTint *SGRHomeTintForList(UICollectionView *list) { return nil; }
void SGRHomeTintForCover(UIImage *image, BOOL strong, void (^done)(UIColor *)) { done(UIColor.orangeColor); }
UIColor *SGRAccentColor(void) { return UIColor.greenColor; }
BOOL SGRPageFullCover(NSString *key) { HARNESS_FAIL(@"Unexpected page header: %@", key); }
void SGRRollingDigitsMovedToWindow(UIView *view) {}
void SGRRollingDigitsTextChanged(UIView *view) {}
BOOL SGRRollingDigitsWatched(UIView *view) { return NO; }
UIImage *SGPlaceholderArtwork(UIColor *tint) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 2;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [tint setFill];
        [ctx fillRect:CGRectMake(0, 0, 64, 64)];
    }];
}

@interface TestPalette : NSObject
@end
@implementation TestPalette
- (UIColor *)primary { return UIColor.blackColor; }
- (UIColor *)secondary { return UIColor.grayColor; }
- (UIColor *)card { return UIColor.whiteColor; }
@end

static void paint(UIView *view, UIColor *ink, UIColor *fill) {
    if (ink) ((UILabel *)view).textColor = ink;
    if (fill) view.backgroundColor = fill;
}

static void checkSizes(void) {
    const SGRHomeTopPicksStyle expected[] = {SGRHomeTopPicksStyleClassic, SGRHomeTopPicksStyleSleeve,
        SGRHomeTopPicksStyleStacked, SGRHomeTopPicksStyleGallery};
    for (NSInteger layout = 0; layout < 4; layout++) {
        for (NSNumber *value in @[@0, @(-1), @6])
            HARNESS_CHECK(SGRHomeTopPicksStyleEffective(value.integerValue, layout) == expected[layout]);
    }
    const CGSize portrait[] = {{234,310}, {335,208}, {140,194}, {257,321}, {234,310}};
    const CGSize landscape[] = {{200,276}, {440,273}, {192,246}, {340,404}, {200,276}};
    for (NSInteger i = 1; i <= 5; i++) {
        HARNESS_CHECK(CGSizeEqualToSize(SGRHomeTopPicksSize(i, 390, NO), portrait[i-1]));
        HARNESS_CHECK(CGSizeEqualToSize(SGRHomeTopPicksSize(i, 844, YES), landscape[i-1]));
    }
}

static void checkCard(NSInteger style) {
    UICollectionView *shelf = [[_TtC16Home_CarouselKit29TouchCancellingCollectionView alloc]
        initWithFrame:CGRectMake(0, 0, 390, 400) collectionViewLayout:[UICollectionViewFlowLayout new]];
    objc_setAssociatedObject(shelf.collectionViewLayout, &kLargeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *card = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, SGRHomeTopPicksSize(style, 390, NO)}];
    card.traitOverrides.displayScale = 2;
    card.accessibilityIdentifier = @"Components.UI.HomeCard";
    [shelf addSubview:card];
    UIView *holder = [UIView new];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    [card addSubview:holder];
    [holder addSubview:[[UIImageView alloc] initWithImage:SGPlaceholderArtwork(UIColor.orangeColor)]];
    UILabel *title = [UILabel new], *detail = [UILabel new];
    title.text = @"Mix";
    detail.text = @"Playlist • Artist";
    detail.frame = CGRectMake(0, 20, 120, 20);
    [card addSubview:title];
    [card addSubview:detail];
    SGRSetTokenTheme(@{@"home": (id)[TestPalette new]});
    SGRThemeStyle = paint;
    HARNESS_CHECK(SGRHomeStyleLargeCard(card));
    SGRLargeCardParts *parts = objc_getAssociatedObject(card, &kPartsKey);
    UIImageView *zoom = SGRHomeLargeCardCover(card);
    HARNESS_CHECK(zoom.image && zoom.superview == card && !zoom.hidden && zoom.alpha > 0);
    HARNESS_CHECK([parts.title.text isEqual:@"Mix"] && title.alpha == 0 && holder.alpha == 0);
    HARNESS_CHECK([parts.surface.backgroundColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(parts.surface.hidden == (style == 3));
    HARNESS_CHECK([parts.title.textColor isEqual:style == 5 ? UIColor.whiteColor : UIColor.blackColor]);
    HARNESS_CHECK([parts.detail.textColor isEqual:style == 5 ? UIColor.whiteColor : UIColor.grayColor]);
    if (style == 5) {
        HARNESS_CHECK(CGRectEqualToRect(parts.cover.frame, card.bounds) && parts.shade && parts.cap);
        HARNESS_CHECK(!parts.shade.hidden && !parts.cap.hidden && [parts.eyebrow.textColor isEqual:UIColor.whiteColor]);
        HARNESS_CHECK([parts.eyebrow.text isEqual:@"Playlist"] && [parts.detail.text isEqual:@"Artist"]);
    } else if (style == 2) {
        HARNESS_CHECK(parts.record && CGRectGetMaxX(parts.record.frame) > CGRectGetMaxX(parts.cover.frame));
        HARNESS_CHECK(CGRectGetMaxX(parts.title.frame) < CGRectGetMinX(parts.cover.frame));
        card.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        HARNESS_CHECK(SGRHomeStyleLargeCard(card));
        HARNESS_CHECK(CGRectGetMinX(parts.record.frame) < CGRectGetMinX(parts.cover.frame));
        HARNESS_CHECK(CGRectGetMinX(parts.title.frame) > CGRectGetMaxX(parts.cover.frame));
    } else {
        HARNESS_CHECK(CGRectGetMinY(parts.title.frame) >= CGRectGetMaxY(parts.cover.frame));
        if (style == 3) {
            HARNESS_CHECK(parts.back.superlayer == card.layer && parts.middle.superlayer == card.layer);
            HARNESS_CHECK(parts.back.frame.origin.y < parts.middle.frame.origin.y && parts.middle.frame.origin.y < parts.cover.frame.origin.y);
        }
    }
    SGRThemeStyle = NULL;
    SGRSetTokenTheme(nil);
    SGRHomeResetLargeCard(card);
    HARNESS_CHECK([parts.title.textColor isEqual:UIColor.whiteColor] && [parts.surface.backgroundColor isEqual:UIColor.orangeColor]);
    HARNESS_CHECK([parts.detail.textColor isEqual:(style == 5 || style == 2) ? UIColor.whiteColor : SGRStockSecondary()]);
    objc_setAssociatedObject(shelf.collectionViewLayout, &kLargeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    HARNESS_CHECK(!SGRHomeStyleLargeCard(card) && title.alpha == 1 && detail.alpha == 1 && holder.alpha == 1);
    HARNESS_CHECK(!SGRHomeLargeCardCover(card));
    HARNESS_CHECK(!parts.back.superlayer && !parts.middle.superlayer && !parts.surface.superview && !parts.cover.superview);
    HARNESS_CHECK(card.subviews.count == 3 && !card.layer.masksToBounds && !card.layer.cornerRadius);
}

static void checkPreview(UIWindow *window) {
    SGModPage *page = (id)SGRHomeSettingsPage();
    SGModRow *row = nil;
    for (SGModRow *candidate in page.sections.firstObject.rows)
        if ([candidate.menuKey isEqual:SGRKeyHomeTopPicksStyle]) row = candidate;
    HARNESS_CHECK([row.title isEqual:@"Card style"] && [row.waitsOn isEqual:SGRKeyHomeTopPicks]);
    HARNESS_CHECK(row.menu.count == 6 && row.menuFallback == 0 && row.needsRestart);
    window.rootViewController = page;
    [window makeKeyAndVisible];
    [window layoutIfNeeded];
    SGRPagePreview *preview = (id)SGFirstView(page.view, ^BOOL(UIView *v) { return [v isKindOfClass:SGRPagePreview.class]; });
    SGRTopPickMiniature *body = (id)SGFirstView(preview, ^BOOL(UIView *v) { return [v isKindOfClass:SGRTopPickMiniature.class]; });
    HARNESS_CHECK(body.window && preview.topTint && body.record.hidden && body.shade.hidden && body.back.hidden);
    CGFloat classic = body.bounds.size.width;
    HARNESS_CHECK(CGRectGetMinY(body.bar.frame) > CGRectGetMaxY(body.cover.frame));
    SGSetInt(row.menuKey, 2);
    HARNESS_AWAIT(!body.record.hidden);
    HARNESS_CHECK(body.bounds.size.width > body.bounds.size.height && CGRectGetMaxX(body.record.frame) > CGRectGetMaxX(body.cover.frame));
    SGSetInt(row.menuKey, 3);
    HARNESS_AWAIT(!body.middle.hidden && !body.back.hidden);
    HARNESS_CHECK(body.record.hidden && [body.backgroundColor isEqual:UIColor.clearColor] && body.cover.frame.origin.y > 0);
    SGSetInt(row.menuKey, 4);
    HARNESS_AWAIT(body.middle.hidden && body.bounds.size.width > classic);
    HARNESS_CHECK(body.cover.frame.origin.y == 0 && CGRectGetMinY(body.bar.frame) > CGRectGetMaxY(body.cover.frame));
    SGSetInt(row.menuKey, 5);
    HARNESS_AWAIT(!body.shade.hidden);
    HARNESS_CHECK(CGRectEqualToRect(body.cover.frame, body.bounds) && CGRectContainsRect(body.shade.frame, body.bar.frame));
    SGSetEnabled(SGRKeyHomeTopPicksColour, NO);
    HARNESS_AWAIT(!preview.topTint);
    SGSetInt(row.menuKey, 1);
    HARNESS_AWAIT(body.shade.hidden && body.bounds.size.width == classic);
    SGSetInt(SGRKeyHomeLayout, SGRLayoutShowcase);
    SGSetInt(row.menuKey, 0);
    HARNESS_AWAIT(!body.record.hidden);
}

@interface TopPicksScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation TopPicksScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.traitOverrides.displayScale = 2;
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults removePersistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
        NSInteger style = [defaults integerForKey:@"harness.style"];
        SGSetInt(SGRKeyHomeTopPicksStyle, style);
        checkCard(style);
        if (style == 1) {
            checkSizes();
            checkPreview(self.window);
        }
        [defaults removePersistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
        printf("PASS Top picks %ld\n", (long)style);
        fflush(NULL);
        exit(0);
    }];
}
@end
@interface TopPicksApp : UIResponder <UIApplicationDelegate>
@end
@implementation TopPicksApp
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(TopPicksApp.class)); }
}
