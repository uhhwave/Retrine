#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import "Redesigned/Kit/SGRCoverRead.h"
#import "Album.h"
#import "AlbumSpotifyCounts.h"
#import "../shared/bars-player.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "track-only.h"

static NSString *const firstURI = @"spotify:track:0000000000000000000001";
@interface SGAlbumQueuePage : NSObject @end
@implementation SGAlbumQueuePage
+ (NSString *)albumURI:(id)controller { return @"spotify:album:0000000000000000000001"; }
@end
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return [NSURL fileURLWithPath:@(getenv("ORDINAL_CACHE"))]; }
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    HARNESS_CHECK(!body);
    NSDictionary *album = @{@"disc": @[@{@"track": @[@{@"uri": firstURI}, @{@"uri": @"spotify:track:0000000000000000000002"}]}]};
    done([NSJSONSerialization dataWithJSONObject:album options:0 error:nil], 200, nil);
    return ^{};
}
NSUInteger SGRAlbumPlayCount(NSString *album, NSString *title) { return [title isEqual:@"First"] || [title hasPrefix:@"Everything is romantic"] ? 12 : 0; }
void SGRAlbumPlaysMarkMenu(NSString *album, NSString *title) { HARNESS_FAIL(@"unexpected menu"); }
void SGRAlbumPlaysMarkSpotifyMenu(NSString *uri, SGRAlbumCountPage *page) { HARNESS_FAIL(@"unexpected Spotify menu"); }
NSNotificationName const SGRAlbumPlayCountsDidChangeNotification = @"FixtureCounts";
NSNotificationName const SGRFieldColorDidChangeNotification = @"FixtureField";
NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"FixturePlayer";
const CGFloat SGRSideMargin = 16, SGRRadiusArtwork = 12;
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRReduceMotion(void) { return NO; }
BOOL SGRIncreaseContrast(void) { return NO; }
UIColor *SGRAccent(void) { return UIColor.greenColor; }
UIColor *SGRSecondary(void) { return UIColor.lightGrayColor; }
UIColor *SGRHairline(void) { return UIColor.grayColor; }
CGRect SGRSettledPlayerRect(UIWindow *window) { return CGRectNull; }
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    return [UIFont preferredFontForTextStyle:style];
}
UIFont *SGMonospacedDigitsFont(UIFont *font) { return [UIFont monospacedDigitSystemFontOfSize:font.pointSize weight:UIFontWeightRegular]; }
UIColor *SGRAlbumFieldColor(UIView *view) { return nil; }
UIColor *SGRAlbumResolvedColor(UIView *view) { return nil; }
void SGRFieldStyleTrack(UIView *cell, UILabel *title, UIView *indicator, UIView *bars, UIView *row, UIColor *color) {}
void SGRFieldForgetTrack(UIView *cell) {}
SGRLab SGRLabFromRGB(CGFloat red, CGFloat green, CGFloat blue) { return (SGRLab){0}; }
void SGRLabToRGB(SGRLab lab, CGFloat *red, CGFloat *green, CGFloat *blue) { *red = *green = *blue = 0; }
SGRLab SGRLabInSRGB(CGFloat L, CGFloat c, CGFloat hue) { return (SGRLab){L, 0, 0}; }

@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end
UIView *SGRAlbumPageOf(UIView *view) {
    for (; view; view = view.superview)
        if ([view isKindOfClass:_TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView.class]) return view;
    return nil;
}

static NSUInteger passes, rowPasses, titlePasses, hierarchyChanges, animatedPasses, geometryAnimations, resizeAnimations;
static __weak CALayer *watchRow, *watchCell;
@interface CALayer (OrdinalProbe) @end
@implementation CALayer (OrdinalProbe)
- (void)ordinal_addAnimation:(CAAnimation *)animation forKey:(NSString *)key {
    if (watchRow && [animation isKindOfClass:CAPropertyAnimation.class]) {
        NSString *path = ((CAPropertyAnimation *)animation).keyPath;
        if ([path hasPrefix:@"transform"] || [path hasPrefix:@"bounds"] || [path hasPrefix:@"position"]) {
            if (self == watchCell) resizeAnimations++;
            for (CALayer *layer = self; layer; layer = layer.superlayer)
                if (layer == watchRow) {
                    geometryAnimations++;
                    NSLog(@"%@ animation %@ additive=%d", self.delegate.class, path, ((CAPropertyAnimation *)animation).additive);
                }
        }
    }
    [self ordinal_addAnimation:animation forKey:key];
}
@end

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    if (++passes > 32) HARNESS_FAIL(@"cell failed to settle");
    if (UIView.inheritedAnimationDuration > 0) animatedPasses++;
    [super layoutSubviews];
}
@end

@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    if (++rowPasses > 32) HARNESS_FAIL(@"row failed to settle");
    [super layoutSubviews];
}
- (void)didAddSubview:(UIView *)view {
    [super didAddSubview:view];
    hierarchyChanges++;
    for (UIView *v = self; v; v = v.superview)
        if ([v isKindOfClass:UICollectionViewCell.class]) [v setNeedsLayout];
}
@end

@interface RetrievalListStructuredData : UIView @end
@implementation RetrievalListStructuredData @end
@interface CreativeWorkRowSlotElementUI : UIView @end
@implementation CreativeWorkRowSlotElementUI @end
@interface HorizontallyPaddedElementUI : UIView @end
@implementation HorizontallyPaddedElementUI @end
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView : UIView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView @end
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView : UIView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView
- (void)layoutSubviews {
    if (++titlePasses > 32) HARNESS_FAIL(@"title failed to settle");
    [super layoutSubviews];
    self.subviews.firstObject.frame = self.bounds;
}
@end
@interface FixtureStatefulAnimationView : UIView @end
@implementation FixtureStatefulAnimationView @end

@interface AlbumSource : NSObject <UICollectionViewDataSource>
@property (nonatomic, copy) void (^configure)(UICollectionViewCell *);
@end
@implementation AlbumSource
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [list dequeueReusableCellWithReuseIdentifier:@"track" forIndexPath:path];
    if (self.configure) self.configure(cell);
    return cell;
}
@end

static id child(UIView *parent, Class cls, CGRect frame, NSString *identifier) {
    UIView *v = [[cls alloc] initWithFrame:frame];
    v.accessibilityIdentifier = identifier;
    [parent addSubview:v];
    return v;
}
static id find(UIView *parent, Class cls) {
    for (UIView *v in parent.subviews) if ([v isKindOfClass:cls]) return v;
    return nil;
}
static void layout(UICollectionViewCell *cell) {
    passes = rowPasses = titlePasses = 0;
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    if (cell.layer.needsLayout) [cell layoutIfNeeded];
    HARNESS_CHECK(!cell.layer.needsLayout);
}

static void checkOpening(UIView *page, dispatch_block_t finished) {
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                heightDimension:[NSCollectionLayoutDimension estimatedDimension:64]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    UICollectionViewLayout *spec = [[UICollectionViewCompositionalLayout alloc] initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:page.bounds collectionViewLayout:spec];
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"track"];
    AlbumSource *source = [AlbumSource new];
    BOOL counted = !SGFlag(SGRKeyAlbumTrackNumbers, NO);
    __block UILabel *artist, *title;
    source.configure = ^(UICollectionViewCell *cell) {
        UIView *track = child(cell.contentView, RetrievalListStructuredData.class, cell.bounds, nil);
        UIView *slot = child(track, CreativeWorkRowSlotElementUI.class, track.bounds, nil);
        UIView *pad = child(slot, HorizontallyPaddedElementUI.class, slot.bounds, nil);
        UIView *row = child(pad, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class, pad.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
        UIView *box = child(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 310, 22), nil);
        title = child(box, UILabel.class, box.bounds, nil);
        title.text = counted ? @"First" : @"Second";
        UIView *line = child(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 34, 310, 20), nil);
        line.clipsToBounds = YES;
        artist = child(line, UILabel.class, CGRectMake(counted ? 16 : 0, 0, counted ? 294 : 160, 20), @"RetrievalRowElementUI.Subtitle.Label");
        artist.text = @"fakemink, Ecco2k, Mechatok";
        if (counted) child(line, UIView.class, CGRectMake(0, 4, 12, 12), @"Components.UI.ExplicitIcon");
        child(row, UIControl.class, CGRectMake(280, 8, 48, 48), @"Components.UI.ContextMenuButton-0000000000000000000001");
    };
    list.dataSource = source;
    [page addSubview:list];
    [list layoutIfNeeded];
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    CGRect credit = [artist convertRect:artist.bounds toView:cell];
    CGFloat height = cell.bounds.size.height;
    HARNESS_CHECK(height > 64 && CGRectContainsRect(cell.bounds, credit) && !artist.superview.clipsToBounds);
    HARNESS_CHECK(credit.size.height >= 2 * artist.font.lineHeight && credit.size.height < 3 * artist.font.lineHeight);
    HARNESS_CHECK(CGRectGetMaxY([title convertRect:title.bounds toView:cell]) < CGRectGetMinY(credit));
    if (!counted) {
        [list removeFromSuperview];
        finished();
        return;
    }
    UIViewController *host = page.window.rootViewController;
    UIViewController *sheet = [UIViewController new];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    UIButton *share = child(sheet.view, UIButton.class, CGRectMake(16, 60, 56, 56), nil);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:UIApplicationUserDidTakeScreenshotNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        [host presentViewController:sheet animated:NO completion:^{
            for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                                     UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification])
                [NSNotificationCenter.defaultCenter postNotificationName:name object:UIApplication.sharedApplication];
            HarnessWhen(@"share button accepts input after foreground", ^BOOL{
                CGPoint point = [share.superview convertPoint:share.center toView:share.window];
                return [share.window hitTest:point withEvent:nil] == share;
            }, ^{
                [sheet dismissViewControllerAnimated:NO completion:^{
                    HARNESS_CHECK(!host.presentedViewController && cell.window && source == list.dataSource);
                    HARNESS_CHECK(cell.bounds.size.height == height && CGRectEqualToRect(credit, [artist convertRect:artist.bounds toView:cell]));
                    [list removeFromSuperview];
                    finished();
                }];
            });
        }];
    }];
    [center postNotificationName:UIApplicationUserDidTakeScreenshotNotification object:UIApplication.sharedApplication];
    [center removeObserver:observer];
}

static void check(UIView *page) {
    BOOL numbers = SGFlag(SGRKeyAlbumTrackNumbers, NO), bars = SGRPlayingBarsEnabled();
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                heightDimension:[NSCollectionLayoutDimension absoluteDimension:64]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    UICollectionViewLayout *layoutSpec = [[UICollectionViewCompositionalLayout alloc] initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:page.bounds collectionViewLayout:layoutSpec];
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"track"];
    __attribute__((objc_precise_lifetime)) AlbumSource *source = [AlbumSource new];
    list.dataSource = source;
    [page addSubview:list];
    [list layoutIfNeeded];
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    HARNESS_CHECK(cell && cell.window && cell.bounds.size.height == 64);
    UIView *track = child(cell.contentView, RetrievalListStructuredData.class, cell.bounds, nil);
    UIView *slot = child(track, CreativeWorkRowSlotElementUI.class, track.bounds, nil);
    UIView *pad = child(slot, HorizontallyPaddedElementUI.class, slot.bounds, nil);
    UIView *row = child(pad, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class, pad.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
    UIView *box = child(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 310, 22), nil);
    UILabel *title = child(box, UILabel.class, box.bounds, nil);
    title.text = @"First";
    UIView *line = child(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 34, 310, 20), nil);
    UILabel *artist = child(line, UILabel.class, CGRectMake(16, 0, 294, 20), @"RetrievalRowElementUI.Subtitle.Label");
    artist.text = @"Artist";
    UIView *badge = child(line, UIView.class, CGRectMake(0, 4, 12, 12), @"Components.UI.ExplicitIcon");
    badge.backgroundColor = UIColor.grayColor;
    UIView *menu = child(row, UIControl.class, CGRectMake(334, 8, 48, 48), @"Components.UI.ContextMenuButton-0000000000000000000001");
    UIView *signal = child(row, UIView.class, CGRectMake(52, 8, 14, 14), @"Components.UI.PlayIndicator");
    UIView *paint = child(signal, FixtureStatefulAnimationView.class, signal.bounds, nil);
    signal.hidden = YES;
    layout(cell);
    Class ordinal = NSClassFromString(@"SGROrdinal");
    UILabel *number = find(row, ordinal);
    if (numbers) {
        HARNESS_CHECK(number);
        HARNESS_CHECK([number.text isEqual:@"1"] && number.frame.origin.x == 16 && number.frame.size.width == 14);
    } else HARNESS_CHECK(!number);
    UILabel *count = nil;
    for (UILabel *v in row.subviews)
        if ([v isKindOfClass:UILabel.class] && [v.text isEqual:@"Your plays: 12"]) count = v;
    UIImageView *picture = find(row, UIImageView.class);
    HARNESS_CHECK(count && CGRectGetMaxX(count.frame) < menu.frame.origin.x && picture.image && badge.alpha == 0);
    HARNESS_CHECK([title convertRect:title.bounds toView:row].origin.x == (numbers ? 36 : 16));
    HARNESS_CHECK(CGRectGetMaxX([artist convertRect:artist.bounds toView:row]) < count.frame.origin.x);

    UICollectionViewLayoutAttributes *natural = [layoutSpec layoutAttributesForItemAtIndexPath:path];
    HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:natural].size.height == 64);
    box.clipsToBounds = line.clipsToBounds = YES;
    CGRect originalMenu = menu.frame;
    menu.frame = CGRectMake(220, 8, 48, 48);
    title.text = @"Everything is romantic featuring caroline polachek";
    layout(cell);
    CGFloat taller = [cell preferredLayoutAttributesFittingAttributes:natural].size.height;
    HARNESS_CHECK(taller > 64 && title.numberOfLines == 0 && title.bounds.size.height >= 5 * title.font.lineHeight);
    artist.text = @"Charli xcx, Addison Rae, A. G. Cook, The 1975, Jon Hopkins, Caroline Polachek";
    layout(cell);
    CGFloat expanded = [cell preferredLayoutAttributesFittingAttributes:natural].size.height;
    HARNESS_CHECK(expanded > taller && artist.numberOfLines == 0 && artist.bounds.size.height >= 5 * artist.font.lineHeight);
    printf("Your plays: 12 numbered=%d widths=%.1f/%.1f lines=%.0f/%.0f height=%.1f\n", numbers,
           title.bounds.size.width, artist.bounds.size.width, round(title.bounds.size.height / title.font.lineHeight),
           round(artist.bounds.size.height / artist.font.lineHeight), expanded);
    cell.bounds = CGRectMake(0, 0, 390, expanded);
    layout(cell);
    [box setNeedsLayout];
    [box layoutIfNeeded];
    CGRect heading = [title convertRect:title.bounds toView:cell], credit = [artist convertRect:artist.bounds toView:cell];
    HARNESS_CHECK(!box.clipsToBounds && !line.clipsToBounds && CGRectContainsRect(cell.bounds, heading) && CGRectContainsRect(cell.bounds, credit));
    HARNESS_CHECK(CGRectGetMaxY(heading) < CGRectGetMinY(credit) && CGRectGetMaxX(credit) < count.frame.origin.x);
    CGRect icon = [badge convertRect:badge.bounds toView:cell];
    HARNESS_CHECK(!find(row, UIImageView.class) && badge.alpha == 1 && CGRectContainsRect(cell.bounds, icon));
    HARNESS_CHECK(CGRectGetMaxX(heading) == CGRectGetMinX(count.frame) - 8);
    HARNESS_CHECK(CGRectGetMaxY(heading) < CGRectGetMinY(icon) && CGRectGetMaxX(icon) < CGRectGetMinX(credit));
    HARNESS_CHECK(CGRectGetMidY(icon) > CGRectGetMinY(credit) && CGRectGetMidY(icon) < CGRectGetMinY(credit) + artist.font.lineHeight);
    if (numbers) HARNESS_CHECK(CGRectGetMaxX(number.frame) < CGRectGetMinX(heading));
    for (UIView *v in @[menu, count])
        HARNESS_CHECK(fabs(CGRectGetMidY([v convertRect:v.bounds toView:cell]) - expanded / 2) <= .5);
    HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:natural].size.height == expanded);
    menu.frame = originalMenu;
    artist.text = @"Artist";
    title.text = @"First";
    layout(cell);
    HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:natural].size.height == 64);
    cell.bounds = CGRectMake(0, 0, 390, 64);
    layout(cell);
    HARNESS_CHECK(box.clipsToBounds && line.clipsToBounds && title.numberOfLines == 1 && artist.numberOfLines == 1);
    picture = find(row, UIImageView.class);
    HARNESS_CHECK(picture.image && badge.alpha == 0);
    SGRAlbumSetArtist(page, @"Artist");
    layout(cell);
    UICollectionViewLayoutAttributes *attr = [cell preferredLayoutAttributesFittingAttributes:[layoutSpec layoutAttributesForItemAtIndexPath:path]];
    HARNESS_CHECK(attr.size.height == 52 && artist.alpha == 0);
    HARNESS_CHECK(CGRectGetMidY([title convertRect:title.bounds toView:row]) == 32);
    HARNESS_CHECK(CGRectGetMidY(picture.frame) == 32 && CGRectGetMaxX(picture.frame) < count.frame.origin.x);
    if (numbers) HARNESS_CHECK(fabs(CGRectGetMidY(number.frame) - 32) <= .5);
    [box setNeedsLayout];
    [box layoutIfNeeded];
    HARNESS_CHECK(CGRectGetMaxX([title convertRect:title.bounds toView:row]) < count.frame.origin.x);

    signal.hidden = NO;
    SGRFixturePlayingTrack(firstURI);
    Method add = class_getInstanceMethod(CALayer.class, @selector(addAnimation:forKey:));
    Method probe = class_getInstanceMethod(CALayer.class, @selector(ordinal_addAnimation:forKey:));
    method_exchangeImplementations(add, probe);
    watchCell = cell.layer;
    watchRow = row.layer;
    hierarchyChanges = animatedPasses = 0;
    [UIView animateWithDuration:0.3 animations:^{
        cell.bounds = CGRectMake(0, 0, 390, 52);
        layout(cell);
    }];
    method_exchangeImplementations(add, probe);
    HARNESS_CHECK(resizeAnimations && animatedPasses && passes <= 3 && rowPasses <= 3 && titlePasses <= 3);
    if (geometryAnimations || hierarchyChanges)
        HARNESS_FAIL(@"%lu geometry animations, %lu insertions", (unsigned long)geometryAnimations, (unsigned long)hierarchyChanges);
    HARNESS_CHECK(cell.contentView.frame.origin.y == -6 && cell.contentView.bounds.size.height == 64);
    printf("ordinal=%d bars=%d resize: cell=%lu row=%lu title=%lu geometry animations=%lu\n",
           numbers, bars, (unsigned long)passes, (unsigned long)rowPasses, (unsigned long)titlePasses, (unsigned long)geometryAnimations);
    if (bars) {
        UIView *mark = find(row, SGRPlayingBarsView.class);
        HARNESS_CHECK(mark && CGRectEqualToRect(mark.frame, number.frame) && paint.alpha == 0 && number.alpha == 0);
    } else if (numbers) {
        HARNESS_CHECK(!number.text.length && CGRectGetMidX(signal.frame) == 23 && CGRectGetMidY(signal.frame) == 32);
    }
    [cell prepareForReuse];
    HARNESS_CHECK(!number.superview && !count.superview && !picture.superview && !find(row, SGRPlayingBarsView.class));
    HARNESS_CHECK(artist.alpha == 1 && paint.alpha == 1 && badge.alpha == 1 && CGAffineTransformIsIdentity(signal.transform));
    HARNESS_CHECK(CGRectEqualToRect(title.frame, box.bounds) && CGRectEqualToRect(artist.frame, CGRectMake(16, 0, 294, 20)));
    HARNESS_CHECK(CGAffineTransformIsIdentity(line.transform));

    SGRFixturePlayingTrack(nil);
    signal.hidden = badge.hidden = YES;
    cell.bounds = CGRectMake(0, 0, 390, 64);
    NSString *longSong = @"I might say something stupid featuring the 1975 and Jon Hopkins";
    if (!numbers) {
        title.text = longSong;
        for (NSUInteger pass = 0; pass < 2; pass++) {
            layout(cell);
            HARNESS_CHECK(!count.superview && !picture.superview && !find(row, ordinal) && artist.alpha == 0);
            HARNESS_CHECK(title.numberOfLines == 0 && title.bounds.size.height > 22);
            HARNESS_CHECK(CGRectGetMidY([title convertRect:title.bounds toView:cell]) == 32);
        }
        title.text = @"Brief";
        layout(cell);
        HARNESS_CHECK(title.numberOfLines == 1 && CGRectEqualToRect(title.bounds, box.bounds));
        HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:natural].size.height == 52);
        artist.text = @"Guest";
        layout(cell);
        HARNESS_CHECK(artist.alpha == 1 && CGAffineTransformIsIdentity(title.transform) && CGRectEqualToRect(title.frame, box.bounds));
        artist.text = @"Artist";
        title.text = longSong;
        layout(cell);
        UICollectionViewLayoutAttributes *narrow = [natural copy];
        narrow.size = CGSizeMake(320, 64);
        [cell preferredLayoutAttributesFittingAttributes:narrow];
        HARNESS_CHECK(title.numberOfLines == 1 && CGRectEqualToRect(title.frame, box.bounds) && CGAffineTransformIsIdentity(title.transform));
        layout(cell);
        HARNESS_CHECK(title.numberOfLines == 0 && CGRectGetMidY([title convertRect:title.bounds toView:cell]) == 32);
        [cell prepareForReuse];
        HARNESS_CHECK(CGRectEqualToRect(title.frame, box.bounds) && title.numberOfLines == 1 && CGAffineTransformIsIdentity(title.transform));
    }
    void (^checkPlaying)(BOOL) = ^(BOOL rtl) {
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.firstLineHeadIndent = 16;
        style.baseWritingDirection = rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        NSAttributedString *playing = [[NSAttributedString alloc] initWithString:longSong attributes:@{
            NSFontAttributeName: title.font, NSParagraphStyleAttributeName: style
        }];
        signal.hidden = NO;
        SGRFixturePlayingTrack(rtl ? @"spotify:track:0000000000000000000002" : firstURI);
        title.attributedText = playing;
        layout(cell);
        CGRect text = [title convertRect:title.bounds toView:row];
        NSParagraphStyle *applied = [title.attributedText attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        HARNESS_CHECK(title.numberOfLines == 0 && title.bounds.size.height >= [title sizeThatFits:CGSizeMake(text.size.width, CGFLOAT_MAX)].height);
        HARNESS_CHECK(rtl ? CGRectGetMaxX(text) - applied.firstLineHeadIndent == 324 : CGRectGetMinX(text) + applied.firstLineHeadIndent == 36);
        HARNESS_CHECK(rtl ? CGRectGetMaxX(text) - applied.headIndent == 324 : CGRectGetMinX(text) + applied.headIndent == 36);
        signal.hidden = YES;
        SGRFixturePlayingTrack(nil);
        if (!rtl) {
            title.attributedText = [[NSAttributedString alloc] initWithString:longSong attributes:@{NSFontAttributeName: title.font}];
            layout(cell);
            NSParagraphStyle *plain = [title.attributedText attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
            HARNESS_CHECK(plain.headIndent == 0 && CGRectGetMinX([title convertRect:title.bounds toView:row]) == 36);
        }
        [cell prepareForReuse];
        NSParagraphStyle *original = [title.attributedText attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        HARNESS_CHECK(original.headIndent == 0 && original.firstLineHeadIndent == (rtl ? 16 : 0));
        title.attributedText = nil;
    };
    if (numbers) checkPlaying(NO);
    title.text = @"Second";
    artist.text = @"Guest";
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
    row.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    cell.bounds = CGRectMake(0, 0, 360, 64);
    row.frame = cell.bounds;
    box.frame = CGRectMake(60, 8, 284, 22);
    line.frame = CGRectMake(60, 34, 284, 20);
    artist.frame = line.bounds;
    menu.frame = CGRectMake(8, 8, 48, 48);
    layout(cell);
    HARNESS_CHECK(artist.alpha == 1 && !count.superview && CGAffineTransformIsIdentity(title.transform));
    HARNESS_CHECK(CGRectGetMaxX([title convertRect:title.bounds toView:row]) == (numbers ? 324 : 344));
    HARNESS_CHECK(CGRectGetMaxX([artist convertRect:artist.bounds toView:row]) == (numbers ? 324 : 344));
    if (numbers) HARNESS_CHECK([number.text isEqual:@"2"] && CGRectGetMaxX(number.frame) == 344);
    title.text = @"Second song with a very long title and additional guest credits";
    artist.text = @"Several guest artists, the 1975, Charli xcx, Jon Hopkins";
    layout(cell);
    HARNESS_CHECK(title.numberOfLines == 0 && artist.numberOfLines == 0);
    HARNESS_CHECK(CGRectGetMaxX([title convertRect:title.bounds toView:row]) == (numbers ? 324 : 344));
    HARNESS_CHECK(CGRectGetMaxX([artist convertRect:artist.bounds toView:row]) == (numbers ? 324 : 344));
    [cell prepareForReuse];
    HARNESS_CHECK(title.numberOfLines == 1 && artist.numberOfLines == 1 && CGAffineTransformIsIdentity(line.transform));
    if (numbers) checkPlaying(YES);
    title.text = @"Second";
    artist.text = @"Guest";
    row.frame = CGRectMake(0, 0, 390, 64);
    box.frame = CGRectMake(60, 8, 314, 22);
    [row setNeedsLayout];
    [row layoutIfNeeded];
    [cell layoutIfNeeded];
    HARNESS_CHECK(CGRectGetMaxX([title convertRect:title.bounds toView:row]) == (numbers ? 354 : 374));
    [track removeFromSuperview];
    [cell.contentView addSubview:[UIView new]];
    layout(cell);
    HARNESS_CHECK(!number.superview && CGRectEqualToRect(title.frame, box.bounds) && CGAffineTransformIsIdentity(line.transform));
    puts("PASS ordinal geometry, credits, compact fit, badge, playback, count, RTL, resize and reuse");
    exit(0);
}

@interface OrdinalScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation OrdinalScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    [self.window makeKeyAndVisible];
    UIViewController *host = [UIViewController new];
    self.window.rootViewController = host;
    host.traitOverrides.displayScale = 2;
    host.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    UIView *page = child(host.view, _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView.class, CGRectMake(0, 0, 390, 300), nil);
    SGRAlbumSetTitle(page, @"Album");
    if (!SGFlag(SGRKeyAlbumTrackNumbers, NO)) dispatch_async(dispatch_get_main_queue(), ^{
        checkOpening(page, ^{ check(page); });
    });
    else [SGRAlbumSpotifyCountsStore() loadTrackIndex:[SGAlbumQueuePage albumURI:host] completion:^(SGRAlbumTrackIndex *index) {
        HARNESS_CHECK(index.trackCount == 2);
        checkOpening(page, ^{ check(page); });
    }];
}
@end
@interface OrdinalApp : UIResponder <UIApplicationDelegate> @end
@implementation OrdinalApp @end
int main(int argc, char **argv) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        HARNESS_FAIL(@"album ordinal layout did not finish");
    });
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(OrdinalApp.class));
    }
}
