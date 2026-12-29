// The hairline under a playlist's track row (applyRow in Redesigned/Playlist/PlaylistRows.x): a 402x64 Encore.ListRow
// with its 48pt artwork 16pt in from the leading edge (trees/clean/playlist/02.txt). Left to right the line runs from
// 12pt after the artwork to 16pt short of the right edge; right to left the artwork is on the right and the line runs
// from 16pt in from the left edge to 12pt before the artwork. This file includes the generated rows source to reach the
// static function. Exits nonzero on the first failed check.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#ifdef SGR_PLAYLIST_APP
#import "../shared/bars-check.h"
#import "../shared/bars-player.h"
#import "Redesigned/Kit/SGRRestyle.h"

static id coldAllocation(id cls, SEL cmd) { HARNESS_FAIL(@"cold OFF allocated playing bars"); }
static IMP savedAlloc;
@interface BarsCoverController : UIViewController <UIPopoverPresentationControllerDelegate>
@end
@implementation BarsCoverController
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller
                                                              traitCollection:(UITraitCollection *)traits { return UIModalPresentationNone; }
@end

static void checkCoveredRow(UIView *bars, dispatch_block_t then) {
    UIWindow *window = bars.window;
    CALayer *bar = bars.layer.sublayers.firstObject;
    HARNESS_CHECK(window.isKeyWindow && bar.animationKeys.count);
    BarsCoverController *cover = [BarsCoverController new];
    cover.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [window.rootViewController presentViewController:cover animated:NO completion:^{
        UIViewController *tip = [UIViewController new];
        tip.modalPresentationStyle = UIModalPresentationPopover;
        tip.preferredContentSize = CGSizeMake(80, 44);
        tip.popoverPresentationController.delegate = cover;
        tip.popoverPresentationController.sourceView = cover.view;
        tip.popoverPresentationController.sourceRect = CGRectMake(100,60,1,1);
        tip.popoverPresentationController.permittedArrowDirections = UIPopoverArrowDirectionUp;
        [cover presentViewController:tip animated:NO completion:^{
            CGRect mark = [bars convertRect:bars.bounds toView:window];
            HARNESS_CHECK(window.isKeyWindow && bars.window == window && cover.view.window == window);
            HARNESS_CHECK(CGRectContainsRect([cover.view convertRect:cover.view.bounds toView:window], mark));
            HARNESS_CHECK(!CGRectIntersectsRect([tip.view convertRect:tip.view.bounds toView:window], mark));
            SGRPlayingBarsVisibilityChanged();
            HARNESS_CHECK(!bar.animationKeys.count);
            [window.rootViewController dismissViewControllerAnimated:NO completion:^{
                SGRPlayingBarsVisibilityChanged();
                HARNESS_CHECK(bar.animationKeys.count);
                then();
            }];
        }];
    }];
}
void playlistBarsCold(void) {
    HARNESS_CHECK(![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayingBars]);
    Class cls = object_getClass(SGRPlayingBarsView.class);
    savedAlloc = class_getMethodImplementation(cls, @selector(alloc));
    class_addMethod(cls, @selector(alloc), (IMP)coldAllocation, "@@:");
}
void playlistBarsCheck(UIView *cell, UIView *neighbor, UIView *art, UIImageView *host) {
    SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
    UIView *stack = [[UIView alloc] initWithFrame:art.superview.bounds];
    [art.superview addSubview:stack];
    UIView *wrapper = barsSignal(stack, YES);
    UIView *inactive = barsSignal(SGRFindByIdentifier(neighbor, @"Encore.ListRow", NULL), NO);
    BarsFixtureStatefulAnimationView *paint = (id)wrapper.subviews.firstObject;
    for (UIView *v in @[cell,neighbor]) { [v setNeedsLayout]; [v layoutIfNeeded]; }
    HARNESS_CHECK(!barsIn(cell) && !paint.alphaWrites);
    class_replaceMethod(object_getClass(SGRPlayingBarsView.class), @selector(alloc), savedAlloc, "@@:");
    barsToggle(YES);
    SGRPlayingBarsView *bars = barsIn(cell);
    HARNESS_CHECK(bars && bars.superview == art.superview && CGRectEqualToRect(bars.frame, art.frame));
    HARNESS_CHECK(!barsIn(neighbor) && inactive.alpha == 0 && inactive.subviews.firstObject.alpha == .625);
    UIImageView *latest = nil;
    for (UIColor *color in @[UIColor.redColor, UIColor.orangeColor]) {
        [latest removeFromSuperview];
        latest = [[UIImageView alloc] initWithFrame:host.bounds];
        latest.backgroundColor = color;
        [host addSubview:latest];
        [cell setNeedsLayout]; [cell layoutIfNeeded];
        HARNESS_CHECK(barsIn(cell) == bars && paint.alpha == 0 && wrapper.alpha == .75);
        HARNESS_CHECK([art.superview.subviews indexOfObject:art] < [art.superview.subviews indexOfObject:bars]);
    }
    dispatch_block_t transfer = ^{
        barsToggle(NO);
        HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625 && host.subviews.lastObject == latest);
        stack.hidden = YES;
        wrapper.alpha = 1;
        barsToggle(YES);
        HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
        stack.hidden = NO;
        stack.alpha = 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!barsIn(cell) && wrapper.alpha == 1 && paint.alpha == .625);
            stack.alpha = 1;
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(barsIn(cell) && paint.alpha == 0);
                SGRFixturePlayingTrack(@"spotify:track:0000000000000000000001");
                wrapper.alpha = 0;
                inactive.bounds = CGRectMake(0,0,12,12);
                inactive.alpha = .75;
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
                    HARNESS_CHECK(barsIn(neighbor) && inactive.subviews.firstObject.alpha == 0);
                    wrapper.alpha = 1;
                    inactive.bounds = CGRectZero;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        HARNESS_CHECK(barsIn(cell) && paint.alpha == 0 && !barsIn(neighbor) && inactive.subviews.firstObject.alpha == .625);
                        wrapper.alpha = 0;
                        [(UICollectionViewCell *)cell prepareForReuse];
                        cell.accessibilityIdentifier = @"Playlist.NonTrack";
                        dispatch_async(dispatch_get_main_queue(), ^{
                            HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
                            barsToggle(NO);
                            NSLog(@"[harness] PASS playlist playing bars");
                            exit(0);
                        });
                    });
                });
            });
        });
    };
    checkAccentDelivery(bars, NO, ^{ checkCoveredRow(bars, transfer); });
}
#else
#include "gen/PlaylistRows.m"

@interface FreeTierPlaylistRowsController : UIViewController @end
@implementation FreeTierPlaylistRowsController @end

__attribute__((objc_runtime_name("_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell")))
@interface PlaylistElementCell : UICollectionViewCell
@property(nonatomic, copy) NSString *fixtureIdentifier;
@end
@implementation PlaylistElementCell
- (NSString *)reuseIdentifier { return self.fixtureIdentifier; }
@end

@interface PaperPalette : SGRThemePalette @end
@implementation PaperPalette
- (UIColor *)primary { return UIColor.blackColor; }
- (UIColor *)hairline { return UIColor.lightGrayColor; }
- (UIColor *)card { return UIColor.whiteColor; }
- (UIColor *)canvas { return UIColor.whiteColor; }
@end

@interface LightPalette : PaperPalette @end
@implementation LightPalette
- (UIColor *)primary { return [UIColor colorWithRed:21./255 green:23./255 blue:26./255 alpha:1]; }
@end

extern void bindShapes(NSArray<UIView *> *shapes, SGRThemePalette *palette);

static const size_t pixelScale = 2;

static void checkPixel(CGContextRef bitmap, size_t x, size_t y, unsigned rgb) {
    const uint8_t *pixel = CGBitmapContextGetData(bitmap);
    pixel += pixelScale * (y * CGBitmapContextGetBytesPerRow(bitmap) + x * 4);
    printf("(%zu,%zu)=%u,%u,%u ", x, y, pixel[0], pixel[1], pixel[2]);
    HARNESS_CHECK(abs(pixel[0] - (int)(rgb >> 16)) <= 2 && abs(pixel[1] - (int)(rgb >> 8 & 255)) <= 2 &&
                  abs(pixel[2] - (int)(rgb & 255)) <= 2 && pixel[3] == 255);
}

static void checkPlaceholder(UIWindow *window) {
    FreeTierPlaylistRowsController *page = [FreeTierPlaylistRowsController new];
    page.traitOverrides.displayScale = pixelScale;
    page.view.frame = CGRectMake(0, 0, 402, 704);
    [window addSubview:page.view];
    UIView *backdrop = [[UIView alloc] initWithFrame:page.view.bounds];
    [page.view addSubview:backdrop];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:backdrop.frame
                                               collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.backgroundColor = UIColor.clearColor;
    list.clipsToBounds = YES;
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [page.view addSubview:list];
    [list layoutIfNeeded];
    PlaylistElementCell *cell = [[PlaylistElementCell alloc] initWithFrame:CGRectMake(0, 0, 402, 64)];
    [list addSubview:cell];
    HARNESS_CHECK(cell.window == window);
    UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
    [cell.contentView addSubview:row];
    UIView *art = [[UIView alloc] initWithFrame:CGRectMake(16, 8, 48, 48)];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(76, 14, 162, 14)];
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(76, 36, 100, 14)];
    UIColor *paint = [UIColor colorWithRed:31./255 green:31./255 blue:31./255 alpha:1];
    NSArray<UIView *> *shapes = @[art, title, subtitle];
    for (UIView *shape in shapes) {
        shape.backgroundColor = paint;
        shape.layer.cornerRadius = shape == art ? 4 : 7;
        [row addSubview:shape];
    }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(NULL, 402 * pixelScale, 704 * pixelScale, 8, 0, space,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(bitmap);
    CGContextTranslateCTM(bitmap, 0, CGBitmapContextGetHeight(bitmap));
    CGContextScaleCTM(bitmap, pixelScale, -(CGFloat)pixelScale);
    for (NSNumber *top in @[@0, @640]) {
        cell.frame = CGRectMake(0, top.doubleValue, 402, 64);
        cell.fixtureIdentifier = @"SPTFreeTierPlaylistPlaceholderCellIdentifier";
        row.accessibilityIdentifier = @"Components.UI.RetrievalRowLoadingElementUI";
        for (id canvas in @[@0x2d282c, @0, [PaperPalette new], [LightPalette new]]) {
            SGRThemePalette *paper = [canvas isKindOfClass:PaperPalette.class] ? canvas : nil;
            unsigned rgb = paper ? 0xffffff : [canvas unsignedIntValue];
            backdrop.backgroundColor = [UIColor colorWithRed:(rgb >> 16)/255. green:(rgb >> 8 & 255)/255.
                                                        blue:(rgb & 255)/255. alpha:1];
            if (paper) {
                [cell prepareForReuse];
                [cell removeFromSuperview];
                SGRSetTokenTheme(@{@"": paper});
                [list addSubview:cell];
                bindShapes(shapes, paper);
                for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:paper.canvas]);
            }
            [cell layoutSubviews];
            NSArray *first = [shapes valueForKey:@"backgroundColor"];
            [cell layoutSubviews];
            HARNESS_CHECK([[shapes valueForKey:@"backgroundColor"] isEqual:first]);
            [title.layer displayIfNeeded];
            [subtitle.layer displayIfNeeded];
            HARNESS_CHECK(art.layer.cornerRadius == 4 && title.layer.cornerRadius == 7 && subtitle.layer.cornerRadius == 7);
            [page.view.layer renderInContext:bitmap];
            unsigned expected = [paper isKindOfClass:LightPalette.class] ? 0xe3e3e4 :
                                paper ? 0xe0e0e0 : rgb ? 0x464245 : 0x1f1f1f;
            size_t y = top.unsignedIntegerValue;
            checkPixel(bitmap, 40, y + 32, expected);
            checkPixel(bitmap, 100, y + 21, expected);
            checkPixel(bitmap, 100, y + 43, expected);
            checkPixel(bitmap, 100, y + 32, rgb);
            puts("");
            if (paper) {
                if (y) {
                    [cell prepareForReuse];
                    for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:UIColor.whiteColor]);
                }
                bindShapes(shapes, nil);
                if (y) {
                    for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:paint]);
                    [cell layoutSubviews];
                    HARNESS_CHECK(CGColorEqualToColor(art.layer.backgroundColor,
                                                       [paper.primary colorWithAlphaComponent:0.12].CGColor));
                }
                SGRSetTokenTheme(nil);
                if (!y) for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:SGRStockHairline()]);
                [cell prepareForReuse];
                for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:paint]);
            }
        }
        [cell layoutSubviews];
        subtitle.backgroundColor = UIColor.redColor;
        [cell prepareForReuse];
        HARNESS_CHECK([art.backgroundColor isEqual:paint] && [title.backgroundColor isEqual:paint] &&
                      [subtitle.backgroundColor isEqual:UIColor.redColor]);
        subtitle.backgroundColor = paint;
        [cell layoutSubviews];
        [cell removeFromSuperview];
        [cell layoutSubviews];
        for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:paint]);
        [list addSubview:cell];
    }
    CGContextRelease(bitmap);
    [cell layoutSubviews];
    cell.fixtureIdentifier = @"track";
    cell.accessibilityIdentifier = @"Playlist.ItemCell";
    row.accessibilityIdentifier = @"Encore.ListRow";
    art.accessibilityIdentifier = @"Encore.ImageView";
    [cell layoutSubviews];
    for (UIView *shape in shapes) HARNESS_CHECK([shape.backgroundColor isEqual:paint]);
    CALayer *line = row.layer.sublayers.lastObject;
    HARNESS_CHECK(CGRectEqualToRect(line.frame, CGRectMake(76, 63.5, 310, 0.5)) && !line.hidden);
    [cell prepareForReuse];
    title.accessibilityIdentifier = @"Track.Row.Content.Title";
    title.lineBreakMode = NSLineBreakByClipping;
    [cell layoutSubviews];
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail);
    [row removeFromSuperview];
    UIView *next = [[UIView alloc] initWithFrame:cell.bounds];
    next.accessibilityIdentifier = @"Encore.ListRow";
    [cell.contentView addSubview:next];
    [cell layoutSubviews];
    HARNESS_CHECK(CGRectEqualToRect(next.layer.sublayers.lastObject.frame, CGRectMake(16, 63.5, 370, 0.5)));
}

@interface MarkerProbe : UIView
@property(nonatomic) NSUInteger reads;
@end
@implementation MarkerProbe
- (NSString *)accessibilityIdentifier {
    _reads++;
    return [super accessibilityIdentifier];
}
@end

static CGRect hairlineOf(BOOL rtl, NSString *identifier) {
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 64)];
    UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
    row.accessibilityIdentifier = identifier;
    cell.semanticContentAttribute = row.semanticContentAttribute = direction;
    [cell addSubview:row];
    UIView *art = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 402 - 16 - 48 : 16, 8, 48, 48)];
    art.accessibilityIdentifier = @"Encore.ImageView";
    [row addSubview:art];
    row.traitOverrides.displayScale = 3;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 6, 370, 22)];
    title.accessibilityIdentifier = @"Track.Row.Content.Title";
    title.lineBreakMode = NSLineBreakByClipping;
    [row addSubview:title];
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 31, 370, 20)];
    subtitle.accessibilityIdentifier = @"Track.Row.Content.Subtitle";
    [row addSubview:subtitle];
    UIView *menu = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 16 : 342, 10, 44, 44)];
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
    [row addSubview:menu];
    MarkerProbe *probe = [MarkerProbe new];
    [row addSubview:probe];
    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 312 : 76, 34, 14, 14)];
    badge.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
    [row addSubview:badge];
    UIView *signal = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 310 : 76, 9, 16, 16)];
    signal.accessibilityIdentifier = @"Components.UI.PlayIndicator";
    [row addSubview:signal];
    HARNESS_CHECK(applyRow(cell, rowParts(cell)));
    HARNESS_CHECK(CGRectEqualToRect(title.frame, CGRectMake(rtl ? 68 : 96, 6, 238, 22)));
    HARNESS_CHECK(CGRectEqualToRect(subtitle.frame, CGRectMake(rtl ? 68 : 94, 31, 240, 20)));
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail && [subtitle.textColor isEqual:SGRPageSecondary()]);
    badge.hidden = signal.hidden = YES;
    probe.reads = 0;
    HARNESS_CHECK(applyRow(cell, rowParts(cell)) && probe.reads == 0);
    HARNESS_CHECK(title.frame.size.width == 258 && subtitle.frame.size.width == 258);
    UIView *holder = [[UIView alloc] initWithFrame:row.bounds];
    [row addSubview:holder];
    HARNESS_CHECK(applyRow(cell, rowParts(cell)));
    UIView *age = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 86 : 300, 20, 16, 20)];
    age.accessibilityIdentifier = @"Components.UI.19andOverIcon";
    [holder addSubview:age];
    HARNESS_CHECK(applyRow(cell, rowParts(cell)));
    HARNESS_CHECK(CGRectEqualToRect(title.frame, CGRectMake(rtl ? 106 : 76, 6, 220, 22)));
    HARNESS_CHECK(CGRectEqualToRect(subtitle.frame, CGRectMake(rtl ? 106 : 76, 31, 220, 20)));
    holder.hidden = YES;
    HARNESS_CHECK(applyRow(cell, rowParts(cell)));
    HARNESS_CHECK(title.frame.size.width == 258 && subtitle.frame.size.width == 258);
    [age removeFromSuperview];
    UIView *replacement = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 106 : 280, 31, 16, 16)];
    replacement.accessibilityIdentifier = age.accessibilityIdentifier;
    [row addSubview:replacement];
    HARNESS_CHECK(applyRow(cell, rowParts(cell)));
    HARNESS_CHECK(title.frame.size.width == 258 && subtitle.frame.size.width == 200);
    title.transform = subtitle.transform = CGAffineTransformMakeScale(0.9, 0.9);
    probe.reads = 0;
    HARNESS_CHECK(applyRow(cell, rowParts(cell)) && probe.reads == 0);
    CALayer *line = nil;
    for (CALayer *layer in row.layer.sublayers) if (CGRectGetHeight(layer.frame) < 1) line = layer;
    if (!line || line.hidden || CGRectGetWidth(line.frame) < 1)
        HARNESS_FAIL(@"%@: the row has no hairline (%@)", rtl ? @"right to left" : @"left to right", line ? NSStringFromCGRect(line.frame) : @"none");
    HARNESS_CHECK(CGColorEqualToColor(line.backgroundColor, SGRHairline().CGColor));
    return line.frame;
}

static void expect(NSString *what, CGRect line, CGFloat from, CGFloat to) {
    if (fabs(CGRectGetMinX(line) - from) > 0.01 || fabs(CGRectGetMaxX(line) - to) > 0.01) {
        HARNESS_FAIL(@"%@: the hairline spans %.1f..%.1f, expected %.1f..%.1f", what, CGRectGetMinX(line), CGRectGetMaxX(line), from, to);
    }
    NSLog(@"[harness] %@: hairline %.1f..%.1f", what, CGRectGetMinX(line), CGRectGetMaxX(line));
}

@interface RowsScene : UIResponder <UIWindowSceneDelegate> @end
@implementation RowsScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    checkPlaceholder([[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene]);
    puts("[harness] PASS rows");
    exit(0);
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        HARNESS_CHECK(SGRedesignedUI());
#ifdef SGR_PLAYLIST_DETAIL
        extern void checkPlaylistDetails(void);
        checkPlaylistDetails();
        [NSNotificationCenter.defaultCenter postNotificationName:SGWillRestartNotification object:nil];
#endif
        expect(@"left to right", hairlineOf(NO, @"Encore.ListRow"), 76, 386);
        expect(@"right to left", hairlineOf(YES, @"Encore.ListRow"), 16, 326);
        expect(@"liked artist", hairlineOf(NO, @"Track.Row"), 76, 386);
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
#endif
