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
#define SGR_TRACK_LINKS_RESTYLE 1
#import "track-only.h"

static NSString *const firstURI = @"spotify:track:0000000000000000000001";
@interface SGAlbumQueuePage : NSObject @end
@implementation SGAlbumQueuePage
+ (NSString *)albumURI:(id)controller { return @"spotify:album:0000000000000000000001"; }
@end
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return [NSURL fileURLWithPath:@(getenv("ORDINAL_CACHE"))]; }
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    if (body) {
        HARNESS_CHECK(SGRAlbumUsesSpotifyCounts());
        NSData *any = SGPBSerialize(@[SGPBString(1, @"fixture.PlayCount"), SGPBBytes(2, SGPBSerialize(@[SGPBVarint(3, 45289155)]))]);
        NSData *entry = SGPBSerialize(@[SGPBString(2, firstURI), SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])), SGPBBytes(3, any)]);
        done(SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, 185), SGPBBytes(3, entry)]))]), 200, nil);
        return ^{};
    }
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
const CGFloat SGRSideMargin = 16, SGRRadiusArtwork = 12, SGRRadiusCover = 8;
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRReduceMotion(void) { return NO; }
BOOL SGRIncreaseContrast(void) { return NO; }
UIColor *SGRAccent(void) { return UIColor.greenColor; }
UIColor *SGRSecondary(void) { return UIColor.lightGrayColor; }
UIColor *SGRHairline(void) { return UIColor.grayColor; }
CGRect SGRSettledPlayerRect(UIWindow *window) { return CGRectNull; }
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    if (SGRAlbumUsesSpotifyCounts()) return [UIFont systemFontOfSize:12 weight:weight];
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

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell
@property (nonatomic) CGFloat releaseHeight;
@end
@implementation _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attrs {
    if (![self.reuseIdentifier isEqual:@"release"]) return [super preferredLayoutAttributesFittingAttributes:attrs];
    UICollectionViewLayoutAttributes *next = [attrs copy];
    next.size = CGSizeMake(attrs.size.width, self.releaseHeight);
    return next;
}
- (void)layoutSubviews {
    if ([self.reuseIdentifier isEqual:@"release"]) return [super layoutSubviews];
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
    if (self.subviews.firstObject.translatesAutoresizingMaskIntoConstraints) self.subviews.firstObject.frame = self.bounds;
}
@end
@interface FixtureStatefulAnimationView : UIView @end
@implementation FixtureStatefulAnimationView @end

@interface SPTEncoreLabel : UIView @end
@implementation SPTEncoreLabel
- (void)layoutSubviews { [super layoutSubviews]; }
@end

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

static UIView *trackRow(UICollectionViewCell *cell) {
    UIView *track = child(cell.contentView, RetrievalListStructuredData.class, cell.bounds, nil);
    UIView *slot = child(track, CreativeWorkRowSlotElementUI.class, track.bounds, nil);
    UIView *pad = child(slot, HorizontallyPaddedElementUI.class, slot.bounds, nil);
    return child(pad, _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class, pad.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
}

static UILabel *intrinsicLabel(UIView *container, CGFloat inset, NSString *identifier, NSString *text, CGFloat pointSize) {
    UIView *owner = child(container, SPTEncoreLabel.class, container.bounds, identifier);
    UILabel *label = child(owner, UILabel.class, owner.bounds, nil);
    label.text = text;
    label.font = [UIFont systemFontOfSize:pointSize];
    // Encore's wrapper takes its height from the inner label, not the allocated row height.
    owner.translatesAutoresizingMaskIntoConstraints = label.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [owner.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:inset],
        [owner.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [owner.topAnchor constraintEqualToAnchor:container.topAnchor],
        [label.leadingAnchor constraintEqualToAnchor:owner.leadingAnchor],
        [label.trailingAnchor constraintEqualToAnchor:owner.trailingAnchor],
        [label.topAnchor constraintEqualToAnchor:owner.topAnchor],
        [label.bottomAnchor constraintEqualToAnchor:owner.bottomAnchor],
    ]];
    return label;
}

@interface ReleaseLayout : UICollectionViewCompositionalLayout <UICollectionViewDataSource>
@property (nonatomic) NSUInteger queries;
@property (nonatomic) BOOL singleShortRow;
@property (nonatomic, copy) NSArray<NSNumber *> *rowHeights;
@end
@implementation ReleaseLayout
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 400; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    _TtC12Element_List18CollectionViewCell *cell = [list dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
    cell.releaseHeight = self.singleShortRow ? (path.item ? 90 : 60) : self.rowHeights[path.item % self.rowHeights.count].doubleValue;
    return cell;
}
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    self.queries++;
    return [super layoutAttributesForItemAtIndexPath:path];
}
@end

static void checkReleaseScroll(UIView *host, CGFloat scale) {
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                heightDimension:[NSCollectionLayoutDimension estimatedDimension:90]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    ReleaseLayout *spec = [[ReleaseLayout alloc] initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 390, 300) collectionViewLayout:spec];
    list.traitOverrides.displayScale = scale;
    spec.rowHeights = scale == 3 ? @[@(54 + 1.0/3), @(65 + 1.0/3), @(60 + 1.0/3)] : @[@60];
    list.accessibilityIdentifier = @"Releases.Page.CollectionView";
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"release"];
    list.dataSource = spec;
    [host addSubview:list];
    [list layoutIfNeeded];
    clock_t start = clock();
    for (NSInteger i = 1; i <= 200; i++) @autoreleasepool {
        list.contentOffset = CGPointMake(0, i * 60);
        [list layoutIfNeeded];
    }
    NSLog(@"200 releases at %.0fx: %lu attribute queries in %.1f CPU ms", scale, (unsigned long)spec.queries, 1000.0 * (clock() - start) / CLOCKS_PER_SEC);
    NSUInteger queries = spec.queries;
    if (queries > 200 * 5) HARNESS_FAIL(@"self-sizing queried more than one viewport per row: %lu", (unsigned long)queries);
    void (^checkHeights)(void) = ^{
        for (NSInteger i = 0; i < 200; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:i inSection:0];
            CGFloat expected = scale == 3 ? ((CGFloat[]){163, 196, 181})[i % 3] : 120;
            HARNESS_CHECK(round([spec layoutAttributesForItemAtIndexPath:path].size.height * scale) == expected);
        }
    };
    checkHeights();
    [spec invalidateLayout];
    [list layoutIfNeeded];
    checkHeights();
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    spec.singleShortRow = YES;
    list.contentOffset = CGPointZero;
    [list reloadData];
    [list layoutIfNeeded];
    list.contentOffset = CGPointMake(0, 900);
    [list layoutIfNeeded];
    HARNESS_CHECK(![list cellForItemAtIndexPath:first] && [spec layoutAttributesForItemAtIndexPath:first].size.height == 60);
    NSIndexPath *visible = list.indexPathsForVisibleItems.firstObject;
    _TtC12Element_List18CollectionViewCell *cell = (id)[list cellForItemAtIndexPath:visible];
    UICollectionViewLayoutAttributes *old = [spec layoutAttributesForItemAtIndexPath:visible];
    HARNESS_CHECK(old.size.height == 90);
    cell.releaseHeight = 120;
    [cell preferredLayoutAttributesFittingAttributes:old];
    // Resetting row zero to its estimate adds exactly the 30pt requested by the visible cell.
    [spec invalidateLayout];
    [list layoutIfNeeded];
    HARNESS_CHECK([spec layoutAttributesForItemAtIndexPath:first].size.height == 60);
    HARNESS_CHECK([spec layoutAttributesForItemAtIndexPath:visible].size.height == 120);
    [list removeFromSuperview];
}

static UICollectionView *openingList(CGRect frame, CGFloat estimate) {
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                heightDimension:[NSCollectionLayoutDimension estimatedDimension:estimate]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    UICollectionViewLayout *spec = [[UICollectionViewCompositionalLayout alloc] initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:frame collectionViewLayout:spec];
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"track"];
    return list;
}

static void checkCrowded(UIView *page) {
    UICollectionView *list = openingList(CGRectMake(0, 0, 428, 300), 60);
    __attribute__((objc_precise_lifetime)) AlbumSource *source = [AlbumSource new];
    __block UILabel *artist, *title;
    __block UIView *heart, *badge, *download, *menu, *inner;
    __block BOOL lateCount = NO;
    NSString *known = @"Components.UI.ContextMenuButton-0000000000000000000001";
    __block CGFloat pointSize = 0;
    void (^bindCredits)(void) = ^{
        title.text = @"Everything is romantic featuring caroline polachek";
        title.font = [UIFont systemFontOfSize:pointSize];
        artist.attributedText = [[NSAttributedString alloc] initWithString:@"Charli xcx, Addison Rae, A. G. Cook, Caroline Polachek"
                                                               attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:pointSize - 1]}];
    };
    source.configure = ^(UICollectionViewCell *cell) {
        if (!cell.contentView.subviews.count) {
            UIView *row = trackRow(cell);
            UIView *box = child(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 10, 288, 20), nil);
            title = intrinsicLabel(box, 0, nil, @"Mean girls featuring julian casablancas", 17);
            UIView *line = child(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 34, 288, 16), nil);
            artist = intrinsicLabel(line, 34, @"RetrievalRowElementUI.Subtitle.Label", @"Charli xcx, Julian Casablancas", 13);
            badge = child(line, UIView.class, CGRectMake(17, 1, 13, 13), @"Components.UI.ExplicitIcon");
            inner = child(line, UIView.class, CGRectMake(0, 1, 13, 13), @"Encore.StackView");
            download = [[UIView alloc] initWithFrame:inner.bounds];
            download.accessibilityIdentifier = @"Components.UI.DownloadIcon";
            if (lateCount) [inner addSubview:download];
            heart = child(row, UIControl.class, CGRectMake(324, 6, 48, 48), @"Components.UI.AddToButton");
            menu = child(row, UIControl.class, CGRectMake(372, 6, 48, 48), nil);
        }
        heart.hidden = badge.hidden = download.hidden = !lateCount;
        menu.accessibilityIdentifier = lateCount && !pointSize ? @"Components.UI.ContextMenuButton-0000000000000000000002" : known;
        if (pointSize) bindCredits();
    };
    list.dataSource = source;
    [page addSubview:list];
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    NSArray *(^geometry)(UICollectionView *) = ^NSArray *(UICollectionView *collection) {
        UICollectionViewCell *cell = [collection cellForItemAtIndexPath:path];
        UILabel *count = find(heart.superview, UILabel.class);
        HARNESS_CHECK([count.text isEqual:@"Spotify plays: 45,289,155"]);
        CGRect heading = [title convertRect:title.bounds toView:cell], credit = [artist convertRect:artist.bounds toView:cell];
        CGRect plays = [count convertRect:count.bounds toView:cell];
        CGRect saved = [heart convertRect:heart.bounds toView:cell], more = [menu convertRect:menu.bounds toView:cell];
        HARNESS_CHECK(!CGRectIntersectsRect(plays, saved) && !CGRectIntersectsRect(plays, more));
        if (!download.hidden) {
            CGRect arrow = [download convertRect:download.bounds toView:cell];
            HARNESS_CHECK(CGRectGetWidth(arrow) == 16 && CGRectGetMidX(saved) - CGRectGetMidX(arrow) == 24);
            HARNESS_CHECK(CGRectGetMaxX(heading) <= CGRectGetMinX(arrow) && CGRectGetMaxX(credit) <= CGRectGetMinX(arrow));
            HARNESS_CHECK(CGRectGetMaxX(plays) <= CGRectGetMinX(arrow) - 8 && fabs(CGRectGetMidY(arrow) - CGRectGetMidY(cell.bounds)) < 1);
            UIImageView *picture = find(heart.superview, UIImageView.class);
            CGRect mark = [picture convertRect:picture.bounds toView:cell];
            HARNESS_CHECK(picture.image && badge.alpha == 0 && CGSizeEqualToSize(mark.size, CGSizeMake(12, 12)) &&
                          CGRectGetMinX(heading) == CGRectGetMinX(credit));
            HARNESS_CHECK(CGRectGetMinX(mark) > CGRectGetMinX(heading) && CGRectGetMinX(mark) <= CGRectGetMaxX(heading) + 4 &&
                          CGRectGetMaxX(mark) <= CGRectGetMinX(arrow));
            HARNESS_CHECK(fabs(CGRectGetMidY(mark) - CGRectGetMinY(heading) - title.font.lineHeight / 2) < 1);
        }
        HARNESS_CHECK(!cell.layer.needsLayout && !collection.layer.needsLayout && title.numberOfLines == 0 && artist.numberOfLines == (pointSize ? 0 : 1));
        if (!CGRectContainsRect(cell.bounds, heading) || CGRectGetMaxY(heading) > CGRectGetMinY(credit) ||
            CGRectGetMaxY(credit) > CGRectGetMinY(plays) || !CGRectContainsRect(cell.bounds, plays))
            HARNESS_FAIL(@"%.0fpt row %@ heading %@ credit %@ plays %@", pointSize, NSStringFromCGRect(cell.bounds),
                         NSStringFromCGRect(heading), NSStringFromCGRect(credit), NSStringFromCGRect(plays));
        return @[[NSValue valueWithCGRect:cell.bounds], [NSValue valueWithCGRect:heading],
                 [NSValue valueWithCGRect:credit], [NSValue valueWithCGRect:plays],
                 [NSValue valueWithCGRect:saved], [NSValue valueWithCGRect:more]];
    };
    NSArray *first = nil;
    for (NSNumber *late in @[@NO, @YES]) {
        lateCount = late.boolValue;
        passes = rowPasses = titlePasses = 0;
        if (lateCount) [list reloadData];
        [list layoutIfNeeded];
        UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
        UIView *row = heart.superview;
        UILabel *count = find(row, UILabel.class);
        if (lateCount) HARNESS_CHECK(!count);
        else {
            geometry(list);
            HARNESS_CHECK(!SGFlag(SGRKeyAlbumTrackNumbers, NO) && !SGEnabled(SGRKeyAlbumHideTrackArtists));
            HARNESS_CHECK(inner.window && !cell.layer.needsLayout);
            download.hidden = NO;
            [inner addSubview:download];
            HARNESS_CHECK(cell.layer.needsLayout);
            [list layoutIfNeeded];
            CGRect icon = [download convertRect:download.bounds toView:row];
            HARNESS_CHECK(CGRectGetMaxX(icon) + 4 == CGRectGetMinX(menu.frame) && CGRectGetMidY(icon) == CGRectGetMidY(row.bounds));
        }
        menu.accessibilityIdentifier = known;
        heart.hidden = badge.hidden = download.hidden = NO;
        [row setNeedsLayout];
        [row layoutIfNeeded];
        [list layoutIfNeeded];
        printf("Crowded album lateCount=%d cell=%lu row=%lu title=%lu height=%.1f\n", lateCount, (unsigned long)passes,
               (unsigned long)rowPasses, (unsigned long)titlePasses, cell.bounds.size.height);
        if (!lateCount) first = geometry(list);
        else HARNESS_CHECK([geometry(list) isEqual:first]);
    }
    __block UICollectionView *current = list;
    NSArray *sizes = @[@13, @17, @13];
    __block NSUInteger next = 0;
    HarnessWhen(@"collection applies rebound album heights", ^BOOL{
        UICollectionViewCell *cell = [current cellForItemAtIndexPath:path];
        UICollectionViewLayoutAttributes *attributes = [current layoutAttributesForItemAtIndexPath:path];
        if (current.layer.needsLayout || cell.layer.needsLayout ||
            cell.bounds.size.height != [cell preferredLayoutAttributesFittingAttributes:attributes].size.height) return NO;
        if (next) {
            NSArray *updated = geometry(current);
            [current removeFromSuperview];
            current = openingList(current.frame, 60);
            current.dataSource = source;
            [page addSubview:current];
            [current layoutIfNeeded];
            NSArray *fresh = geometry(current);
            if (![updated isEqual:fresh]) HARNESS_FAIL(@"rebound %.0fpt geometry %@ differs from fresh %@", pointSize, updated, fresh);
            printf("Rebound %.0fpt album geometry matches fresh: %s\n", pointSize, [fresh.firstObject description].UTF8String);
        }
        if (next == sizes.count) return YES;
        passes = rowPasses = titlePasses = 0;
        pointSize = [sizes[next++] doubleValue];
        bindCredits();
        [[current cellForItemAtIndexPath:path] setNeedsLayout];
        return NO;
    }, ^{
        puts("PASS intrinsic album wrapping and late counts");
        exit(0);
    });
}

static void checkOpening(UIView *page, dispatch_block_t finished) {
    UICollectionView *list = openingList(page.bounds, 64);
    AlbumSource *source = [AlbumSource new];
    BOOL counted = !SGFlag(SGRKeyAlbumTrackNumbers, NO);
    __block UILabel *artist, *title;
    source.configure = ^(UICollectionViewCell *cell) {
        UIView *row = trackRow(cell);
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

static void checkWrappedGap(UILabel *title, UIImageView *badge, BOOL rtl) {
    HARNESS_CHECK(title.numberOfLines == 0 && title.bounds.size.width == 290 && title.bounds.size.height > title.font.lineHeight);
    CGFloat scale = title.traitCollection.displayScale;
    size_t w = title.bounds.size.width * scale, h = floor(title.font.lineHeight * scale);
    NSMutableData *image = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(image.mutableBytes, w, h, 8, w * 4, space,
        kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(ctx);
    CGContextTranslateCTM(ctx, 0, h);
    CGContextScaleCTM(ctx, scale, -scale);
    [title.layer renderInContext:ctx];
    CGContextRelease(ctx);
    const uint8_t *bytes = image.bytes;
    CGRect ink = CGRectNull;
    for (size_t i = 0; i < w * h; i++)
        if (bytes[4 * i + 3]) ink = CGRectUnion(ink, CGRectMake(i % w, 0, 1, 1));
    HARNESS_CHECK(!CGRectIsNull(ink) && badge.image);
    CGRect mark = [badge convertRect:badge.bounds toView:title];
    CGFloat gap = rtl ? CGRectGetMinX(ink) / scale - CGRectGetMaxX(mark) : CGRectGetMinX(mark) - CGRectGetMaxX(ink) / scale;
    if (fabs(gap - 4) > 1 / scale) HARNESS_FAIL(@"wrapped title RTL=%d has %.2fpt after the first line", rtl, gap);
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

    CGRect beforeDownload = count.frame;
    UIView *download = child(line, UIView.class, CGRectMake(0, 4, 13, 16), @"Components.UI.DownloadIcon");
    [line setNeedsLayout];
    [line layoutIfNeeded];
    [cell layoutIfNeeded];
    CGRect arrow = [download convertRect:download.bounds toView:row];
    HARNESS_CHECK(CGSizeEqualToSize(arrow.size, CGSizeMake(16, 16)) && CGSizeEqualToSize(picture.bounds.size, CGSizeMake(12, 12)));
    HARNESS_CHECK(CGRectGetMaxX(arrow) + 4 == CGRectGetMinX(menu.frame) && CGRectGetMidY(arrow) == 32);
    HARNESS_CHECK(count.superview && count.numberOfLines == 1 && CGRectGetMaxX(count.frame) <= CGRectGetMinX(arrow) - 4);
    [download removeFromSuperview];
    [cell layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(count.frame, beforeDownload) && CGAffineTransformIsIdentity(download.transform));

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
    picture = find(row, UIImageView.class);
    CGRect icon = [picture convertRect:picture.bounds toView:cell];
    HARNESS_CHECK(picture.image && badge.alpha == 0 && CGRectContainsRect(cell.bounds, icon));
    HARNESS_CHECK(CGRectGetMaxX(heading) + 16 == CGRectGetMinX(count.frame) - 8);
    HARNESS_CHECK(CGRectGetMaxX(icon) <= CGRectGetMinX(count.frame) - 8 && CGRectGetMinX(heading) == CGRectGetMinX(credit));
    HARNESS_CHECK(fabs(CGRectGetMidY(icon) - CGRectGetMinY(heading) - 11) <= .5);
    if (numbers) HARNESS_CHECK(CGRectGetMaxX(number.frame) < CGRectGetMinX(heading));
    for (UIView *v in @[menu, count])
        HARNESS_CHECK(fabs(CGRectGetMidY([v convertRect:v.bounds toView:cell]) - expanded / 2) <= .5);
    HARNESS_CHECK([cell preferredLayoutAttributesFittingAttributes:natural].size.height == expanded);
    title.center = CGPointMake(title.center.x, title.center.y + 1);
    layout(cell);
    HARNESS_CHECK(CGRectEqualToRect([title convertRect:title.bounds toView:cell], heading) &&
                  [cell preferredLayoutAttributesFittingAttributes:natural].size.height == expanded);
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
    signal.hidden = YES;
    cell.bounds = CGRectMake(0, 0, 390, 64);
    if (!numbers) {
        CGRect original = box.frame;
        UIFont *font = title.font;
        NSLineBreakStrategy strategy = title.lineBreakStrategy;
        box.frame = CGRectMake(16, 8, 306, 22);
        title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        title.lineBreakStrategy = NSLineBreakStrategyPushOut;
        title.text = @"Sherane a.k.a Master Splinter’s Daughter";
        for (int rtl = 0; rtl <= 1; rtl++) {
            title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
            layout(cell);
            checkWrappedGap(title, find(row, UIImageView.class), rtl);
        }
        [cell prepareForReuse];
        box.frame = original;
        title.font = font;
        title.lineBreakStrategy = strategy;
        title.textAlignment = NSTextAlignmentNatural;
    }
    badge.hidden = YES;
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
        CGPoint baseline = line.center;
        CGFloat (^creditGap)(void) = ^CGFloat {
            return CGRectGetMinY([artist convertRect:artist.bounds toView:row]) - CGRectGetMaxY([title convertRect:title.bounds toView:row]);
        };
        CGFloat gap = creditGap();
        HARNESS_CHECK(gap == 4);
        for (NSString *song in @[@"One Of The Girls\n(with JENNIE, Lily Rose Depp)", @"Fill The Void\n(with Lily Rose Depp,\nRamsey)"]) {
            title.text = song;
            layout(cell);
            CGFloat growth = title.bounds.size.height - box.bounds.size.height;
            HARNESS_CHECK(growth > 0 && fabs(creditGap() - gap) <= 1);
            line.center = CGPointMake(baseline.x, baseline.y + growth);
            [line setNeedsLayout];
            [line layoutIfNeeded];
            [cell layoutIfNeeded];
            HARNESS_CHECK(fabs(creditGap() - gap) <= 1);
            line.center = baseline;
        }
        title.text = @"Brief";
        layout(cell);
        HARNESS_CHECK(title.numberOfLines == 1 && fabs(creditGap() - gap) <= 1 && CGAffineTransformIsIdentity(line.transform));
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
        artist.text = @"Artist, Guest";
        artist.frame = CGRectMake(rtl ? 0 : 16, 0, line.bounds.size.width - 16, 20);
        download.frame = CGRectMake(rtl ? line.bounds.size.width - 14 : 0, 3, 14, 14);
        [line addSubview:download];
        title.attributedText = playing;
        layout(cell);
        CGRect text = [title convertRect:title.bounds toView:row];
        NSParagraphStyle *applied = [title.attributedText attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        HARNESS_CHECK(title.numberOfLines == 0 && title.bounds.size.height >= [title sizeThatFits:CGSizeMake(text.size.width, CGFLOAT_MAX)].height);
        HARNESS_CHECK(rtl ? CGRectGetMaxX(text) - applied.firstLineHeadIndent == 324 : CGRectGetMinX(text) + applied.firstLineHeadIndent == 36);
        HARNESS_CHECK(rtl ? CGRectGetMaxX(text) - applied.headIndent == 324 : CGRectGetMinX(text) + applied.headIndent == 36);
        CGRect guest = [artist convertRect:artist.bounds toView:row];
        if (artist.alpha != 1 || (rtl ? CGRectGetMaxX(guest) != 324 : CGRectGetMinX(guest) != 36))
            HARNESS_FAIL(@"Playing guest RTL=%d alpha=%.1f title %@ guest %@ line %@ shift %@", rtl, artist.alpha,
                         NSStringFromCGRect(text), NSStringFromCGRect(guest), NSStringFromCGRect(line.frame), NSStringFromCGAffineTransform(artist.transform));
        HARNESS_CHECK(rtl ? CGRectGetMaxX(guest) < CGRectGetMinX(number.frame) : CGRectGetMinX(guest) > CGRectGetMaxX(number.frame));
        CGFloat gap = CGRectGetMinY(guest) - CGRectGetMaxY(text);
        CGFloat middle = CGRectGetMinY(text) + 11;
        CGPoint top = box.center, bottom = line.center;
        box.center = CGPointMake(top.x, top.y - 9);
        line.center = CGPointMake(bottom.x, bottom.y + 12);
        layout(cell);
        CGRect settled = [title convertRect:title.bounds toView:row];
        CGRect moved = [artist convertRect:artist.bounds toView:row];
        HARNESS_CHECK(gap == 4 && fabs(CGRectGetMinY(moved) - CGRectGetMaxY(settled) - gap) <= 1);
        HARNESS_CHECK(CGRectGetMinY(settled) == CGRectGetMinY(text) && fabs(CGRectGetMidY(number.frame) - middle) <= .5);
        UIView *playingMark = bars ? find(row, SGRPlayingBarsView.class) : signal;
        HARNESS_CHECK(playingMark && fabs(CGRectGetMidY([playingMark convertRect:playingMark.bounds toView:row]) - middle) <= .5);
        box.center = top;
        line.center = bottom;
        [download removeFromSuperview];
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
    if (SGRAlbumUsesSpotifyCounts()) {
        host.traitOverrides.displayScale = 3;
        [SGRAlbumSpotifyCountsStore() loadAlbum:[SGAlbumQueuePage albumURI:host] completion:^(NSDictionary *counts) {
            checkCrowded(page);
        }];
    } else if (!SGFlag(SGRKeyAlbumTrackNumbers, NO)) dispatch_async(dispatch_get_main_queue(), ^{
        checkReleaseScroll(host.view, 2);
        checkReleaseScroll(host.view, 3);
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
