// The results page's wash (Redesigned/Search/SearchResultColor.x): the top result's color in the list and above it,
// one gradient across both, and every way it goes stale dropped.
#import "result-mocks.h"
#import "../harness-wait.h"

static SearchPage page;

static UIView *upperWash(void) {
    UIView *first = page.root.subviews.firstObject;
    return first == page.header || first == page.page ? nil : first;
}

static CAGradientLayer *gradient(UIView *wash) {
    CAGradientLayer *layer = (id)wash.layer.sublayers.firstObject;
    HARNESS_CHECK([layer isKindOfClass:CAGradientLayer.class]);
    return layer;
}

static CGFloat stopAlpha(UIView *wash, NSUInteger index) {
    NSArray *colors = gradient(wash).colors;
    return CGColorGetAlpha((__bridge CGColorRef)(index == NSNotFound ? colors.lastObject : colors[index]));
}

static void expectStops(UIView *wash, UIColor *color) {
    NSArray *colors = gradient(wash).colors;
    HARNESS_CHECK(colors.count > 2);
    CGFloat previous = 1;
    for (id stop in colors) {
        CGColorRef c = (__bridge CGColorRef)stop;
        HARNESS_CHECK(CGColorEqualToColor(CGColorCreateCopyWithAlpha(c, 1), CGColorCreateCopyWithAlpha(color.CGColor, 1)));
        HARNESS_CHECK(CGColorGetAlpha(c) <= previous + 1e-9);
        previous = CGColorGetAlpha(c);
    }
}

// The list's stretch and the one over the header and the chips, both of `color`: full at the top of the screen,
// 0.8536 (the cosine ease a quarter of the way) where the list starts 160pt down with the fade 480pt past it, gone by
// the list's foot, and no step where the two meet.
static void expectColor(UIColor *color) {
    UICollectionView *list = page.list;
    UIView *lower = list.backgroundView, *upper = upperWash();
    HARNESS_CHECK(lower);
    HARNESS_CHECK(upper);
    HARNESS_CHECK(CGRectEqualToRect(upper.frame, CGRectMake(0, 0, kPageWidth, kListTop)));
    HARNESS_CHECK(!upper.userInteractionEnabled && !lower.userInteractionEnabled);
    expectStops(lower, color);
    expectStops(upper, color);
    HARNESS_CHECK(fabs(stopAlpha(upper, 0) - 1) < 1e-6);
    HARNESS_CHECK(fabs(stopAlpha(upper, NSNotFound) - 0.8535533906) < 1e-6);
    HARNESS_CHECK(fabs(stopAlpha(lower, 0) - 0.8535533906) < 1e-6);
    HARNESS_CHECK(stopAlpha(lower, NSNotFound) == 0);
    HARNESS_CHECK(page.scrim.hidden);
}

static void expectNone(void) {
    HARNESS_CHECK(!page.list.backgroundView);
    HARNESS_CHECK(!upperWash());
    HARNESS_CHECK(!page.scrim.hidden);
}

static UICollectionViewCell *rowWith(NSString *identifier) {
    UICollectionViewCell *cell = [_TtC12Element_List18CollectionViewCell new];
    UIView *row = [UIView new];
    row.accessibilityIdentifier = identifier;
    [cell.contentView addSubview:row];
    return cell;
}

static void typing(NSArray<void (^)(void)> *updates) {
    _TtC18Search_FeatureImpl29TouchCancellingCollectionView *list = page.list;
    page.page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    UICollectionViewCell *row = [_TtC12Element_List18CollectionViewCell new];
    Cover *cover = [Cover new];
    [row.contentView addSubview:cover];
    list.first = row;
    expected = cover.image = picture();
    [list layoutSubviews];
    take()(UIColor.redColor);
    NSArray<UIView *> *stretches = @[upperWash(), list.backgroundView];
    // UIKit needs a real scene to attach subviews; report a window only once the background is in place.
    list.visiblePaths = @[];
    for (void (^update)(void) in updates) {
        NSUInteger asked = list.countQueries;
        update();
        HARNESS_CHECK(list.countQueries == asked);
        expectColor(UIColor.redColor);
        [list layoutSubviews];
        expectColor(UIColor.redColor);
    }
    [list reloadData];
    [row prepareForReuse];
    list.first = nil;
    [list layoutSubviews];
    expectColor(UIColor.redColor);
    list.first = row;
    UIImage *original = cover.image;
    cover.image = nil;
    [list layoutSubviews];
    expectColor(UIColor.redColor);
    cover.image = nil;
    expectColor(UIColor.redColor);
    Cover *placeholder = [Cover new];
    [row.contentView addSubview:placeholder];
    [placeholder reportAttachment];
    expectColor(UIColor.redColor);
    cover.image = original;
    expectColor(UIColor.redColor);
    expected = picture();
    cover.image = expected;
    take()(UIColor.redColor);
    HARNESS_CHECK(upperWash() == stretches.firstObject && list.backgroundView == stretches.lastObject);
    for (UIView *stretch in stretches) HARNESS_CHECK(![gradient(stretch) animationForKey:@"colors"]);

    NSArray *old = @[gradient(upperWash()).colors, gradient(list.backgroundView).colors];
    [list reloadSections:[NSIndexSet indexSetWithIndex:0]];
    expected = cover.image = picture();
    [list layoutSubviews];
    expectColor(UIColor.redColor);
    take()(UIColor.blueColor);
    expectColor(UIColor.blueColor);
    for (NSUInteger i = 0; i < stretches.count; i++) {
        CABasicAnimation *fade = (id)[gradient(stretches[i]) animationForKey:@"colors"];
        HARNESS_CHECK([fade.fromValue isEqual:old[i]] && fade.duration == SGRCrossfade && fade.timingFunction);
    }
    expected = picture();
    cover.image = expected;
    take()(UIColor.greenColor);
    expectColor(UIColor.greenColor);
    for (UIView *stretch in stretches) {
        CABasicAnimation *fade = (id)[gradient(stretch) animationForKey:@"colors"];
        HARNESS_CHECK(fade && CGColorGetAlpha((__bridge CGColorRef)[fade.fromValue firstObject]) > 0);
    }
    mockReduceMotion = YES;
    expected = picture();
    cover.image = expected;
    take()(UIColor.redColor);
    expectColor(UIColor.redColor);
    for (UIView *stretch in stretches) HARNESS_CHECK(![gradient(stretch) animationForKey:@"colors"]);
    mockReduceMotion = NO;
    list.visiblePaths = nil;

    // Two concurrent searches: one placeholder gets its picture while the other stays empty.
    SearchPage filled = page;
    cover.image = nil;
    expectColor(UIColor.redColor);
    expected = picture();
    cover.image = expected;
    take()(UIColor.greenColor);
    expectColor(UIColor.greenColor);

    page = searchPage();
    page.page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    UICollectionViewCell *first = [_TtC12Element_List18CollectionViewCell new];
    Cover *prior = [Cover new];
    [first.contentView addSubview:prior];
    page.list.first = first;
    expected = prior.image = picture();
    [page.list layoutSubviews];
    take()(UIColor.blueColor);
    expectColor(UIColor.blueColor);
    [page.list reloadData];
    UICollectionViewCell *bare = [_TtC12Element_List18CollectionViewCell new];
    Cover *missing = [Cover new];
    [bare.contentView addSubview:missing];
    page.list.first = bare;
    [page.list layoutSubviews];
    expectColor(UIColor.blueColor);
    missing.image = nil;
    expectColor(UIColor.blueColor);
    HARNESS_CHECK(HarnessRunUntil(^BOOL {
        missing.image = nil;
        return !page.list.backgroundView;
    }));
    expectNone();
    page = filled;
    expectColor(UIColor.greenColor);

    [list reloadData];
    list.empty = YES;
    [list layoutSubviews];
    expectNone();
    list.empty = NO;
}

int main(void) { @autoreleasepool {
    pending = [NSMutableArray new];
    page = searchPage();
    _TtC18Search_FeatureImpl29TouchCancellingCollectionView *list = page.list;
    UIView *results = page.page;
    list.accessibilityIdentifier = @"search.results";
    UICollectionViewCell *row = [_TtC12Element_List18CollectionViewCell new];
    Cover *cover = [Cover new];
    [row.contentView addSubview:cover];
    list.first = row;
    [list layoutSubviews];
    expectNone();
    UIImage *a = picture(), *b = picture();
    expected = a;
    cover.image = a;
    take()(UIColor.redColor);
    expectColor(UIColor.redColor);
    for (int frame = 0; frame < 3; frame++) [list layoutSubviews];
    HARNESS_CHECK(pending.count == 0);
    list.first = nil;
    [list layoutSubviews];
    expectColor(UIColor.redColor);
    [row prepareForReuse];
    row = [_TtC12Element_List18CollectionViewCell new];
    cover = [Cover new];
    [row.contentView addSubview:cover];
    list.first = row;
    [list layoutSubviews];
    expectColor(UIColor.redColor);
    cover.image = a;
    expectColor(UIColor.redColor);
    expected = b;
    cover.image = b;
    void (^stale)(UIColor *) = take();
    list.first = nil;
    [row prepareForReuse];
    stale(UIColor.blueColor);
    expectColor(UIColor.redColor);
    list.first = row;
    expected = b;
    [list layoutSubviews];
    stale = take();
    [list reloadData];
    expectColor(UIColor.redColor);
    cover.image = a;
    [list layoutSubviews];
    stale(UIColor.blueColor);
    expectColor(UIColor.redColor);
    Cover *replacement = [Cover new];
    replacement.image = b;
    expected = b;
    [row.contentView addSubview:replacement];
    [replacement reportAttachment];
    [cover removeFromSuperview];
    take()(UIColor.blueColor);
    expectColor(UIColor.blueColor);
    Cover *late = [Cover new];
    [row.contentView addSubview:late];
    [late reportAttachment];
    expected = a;
    late.image = a;
    void (^loaded)(UIColor *) = take();
    [replacement removeFromSuperview];
    loaded(UIColor.redColor);
    expectColor(UIColor.redColor);
    cover = late;
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
    expectColor(UIColor.redColor);
    list.accessibilityIdentifier = nil;
    results.accessibilityIdentifier = @"FilterSERPViewController";
    cover.image = b;
    expected = b;
    [list layoutSubviews];
    take()(UIColor.blueColor);
    expectColor(UIColor.blueColor);

    // Another filter chip: Spotify reloads the list, and nothing of the last filter's color waits for the new one.
    [list reloadData];
    expectNone();
    expected = b;
    [list layoutSubviews];
    void (^chip)(UIColor *) = take();
    expectNone();
    chip(UIColor.greenColor);
    expectColor(UIColor.greenColor);

    // Another tab, or the page popped by Cancel: the list leaves the window and everything goes at once, a read
    // still out included; back on screen, the color is read again.
    expected = a;
    late.image = a;
    void (^away)(UIColor *) = take();
    [list reportWindow:NO];
    expectNone();
    away(UIColor.redColor);
    expectNone();
    [list reportWindow:YES];
    expected = a;
    [list layoutSubviews];
    take()(UIColor.redColor);
    expectColor(UIColor.redColor);

    // Clearing the query: the results give way to recent searches, and the color goes with them.
    list.suggestion = rowWith(@"Components.UI.RecentItemRowSearch");
    list.splitSections = list.suggestionsOnly = YES;
    [list layoutSubviews];
    expectNone();
    list.splitSections = list.suggestionsOnly = NO;

    results.accessibilityIdentifier = @"AutocompleteSERPViewController";
    UICollectionViewCell *query = rowWith(@"Components.UI.AutocompleteRowSearch");
    list.suggestion = query;
    [list reloadData];
    expected = a;
    [list layoutSubviews];
    take()(UIColor.greenColor);
    expectColor(UIColor.greenColor);
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
    expectColor(UIColor.greenColor);
    UICollectionViewCell *next = [_TtC12Element_List18CollectionViewCell new];
    Cover *nextCover = [Cover new];
    [next.contentView addSubview:nextCover];
    list.first = next;
    [list layoutSubviews];
    expectColor(UIColor.greenColor);
    nextCover.image = a;
    expectColor(UIColor.greenColor);
    list.first = row;
    [list reloadData];
    [list layoutSubviews];
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:1 inSection:0]]];
    expectColor(UIColor.greenColor);
    list.first = nil;
    [list layoutSubviews];
    expectNone();
    list.splitSections = YES;
    list.first = row;
    [list reloadData];
    expected = a;
    [list layoutSubviews];
    take()(UIColor.greenColor);
    expectColor(UIColor.greenColor);
    list.emptyFirstSection = YES;
    list.first = nil;
    [list layoutSubviews];
    expectColor(UIColor.greenColor);
    list.emptyFirstSection = NO;
    list.first = row;
    expected = b;
    late.image = b;
    void (^dropped)(UIColor *) = take();
    list.suggestionsOnly = YES;
    [list layoutSubviews];
    expectNone();
    dropped(UIColor.redColor);
    expectNone();
    list.suggestionsOnly = NO;
    late.image = a;
    expected = a;
    [list layoutSubviews];
    list.suggestionsOnly = YES;
    take()(UIColor.blueColor);
    expectNone();
    list.suggestionsOnly = NO;
    list.splitSections = NO;
    list.suggestion = nil;
    results.accessibilityIdentifier = @"FilterSERPViewController";

    // A filter chip with no results.
    expected = a;
    [list layoutSubviews];
    take()(UIColor.greenColor);
    [list reloadData];
    list.empty = YES;
    list.first = nil;
    [list layoutSubviews];
    expectNone();
    list.empty = NO;

    // The top result's row scrolled away and recycled: scrolling alone, or an update to another item, keeps its
    // color; any update reaching its item or its section clears both stretches at once, decided without asking the
    // list for its counts, which run ahead of it while UIKit applies the update.
    NSIndexPath *topItem = [NSIndexPath indexPathForItem:0 inSection:0], *other = [NSIndexPath indexPathForItem:5 inSection:0];
    NSIndexSet *topSection = [NSIndexSet indexSetWithIndex:0];
    NSArray<void (^)(void)> *updates = @[
        ^{ [list reloadData]; },
        ^{ [list reconfigureItemsAtIndexPaths:@[topItem]]; },
        ^{ [list reloadItemsAtIndexPaths:@[topItem]]; },
        ^{ [list deleteItemsAtIndexPaths:@[topItem]]; },
        ^{ [list insertItemsAtIndexPaths:@[topItem]]; },
        ^{ [list moveItemAtIndexPath:topItem toIndexPath:[NSIndexPath indexPathForItem:3 inSection:0]]; },
        ^{ [list reloadSections:topSection]; },
        ^{ [list deleteSections:topSection]; },
        ^{ [list insertSections:topSection]; },
        ^{ [list moveSection:0 toSection:1]; },
    ];
    typing(updates);
    results.accessibilityIdentifier = @"FilterSERPViewController";
    for (void (^update)(void) in updates) {
        UICollectionViewCell *shown = [_TtC12Element_List18CollectionViewCell new];
        Cover *art = [Cover new];
        art.image = a;
        [shown.contentView addSubview:art];
        list.first = shown;
        [list reloadData];
        expected = a;
        [list layoutSubviews];
        take()(UIColor.redColor);
        expectColor(UIColor.redColor);
        list.first = nil;
        [list layoutSubviews];
        [shown prepareForReuse];
        [list layoutSubviews];
        expectColor(UIColor.redColor);
        [list reconfigureItemsAtIndexPaths:@[other]];
        [list insertItemsAtIndexPaths:@[other]];
        expectColor(UIColor.redColor);
        NSUInteger asked = list.countQueries;
        update();
        HARNESS_CHECK(list.countQueries == asked);
        expectNone();
        HARNESS_CHECK(pending.count == 0);
    }

    // Typing replaces the shown result A with a result B whose cover is already loaded, without a reload. B's cover
    // is taken away before its color is read: A's color does not stay behind for B, and B's late read is dropped.
    results.accessibilityIdentifier = @"AutocompleteSERPViewController";
    list.suggestion = rowWith(@"Components.UI.AutocompleteRowSearch");
    list.first = row;
    [list reloadData];
    expected = late.image;
    [list layoutSubviews];
    take()(UIColor.redColor);
    expectColor(UIColor.redColor);
    UICollectionViewCell *replacing = [_TtC12Element_List18CollectionViewCell new];
    Cover *replacingCover = [Cover new];
    replacingCover.image = late.image == a ? b : a;
    [replacing.contentView addSubview:replacingCover];
    list.first = replacing;
    expected = replacingCover.image;
    [list layoutSubviews];
    void (^held)(UIColor *) = take();
    replacingCover.image = nil;
    expectNone();
    held(UIColor.blueColor);
    expectNone();
    HARNESS_CHECK(pending.count == 0);

    // A reload binds a different top; neither unloading nor recycling it may leave the old song behind.
    for (NSNumber *recycle in @[@NO, @YES]) {
        list.first = row;
        expected = late.image;
        [list layoutSubviews];
        take()(UIColor.redColor);
        [list reloadData];
        [row prepareForReuse];
        replacingCover.image = b;
        list.first = replacing;
        expected = b;
        [list layoutSubviews];
        expectColor(UIColor.redColor);
        void (^cancelled)(UIColor *) = take();
        if (recycle.boolValue) [replacing prepareForReuse];
        else replacingCover.image = nil;
        expectNone();
        cancelled(UIColor.blueColor);
        expectNone();
    }

    list.first = row;
    expected = late.image;
    [list layoutSubviews];
    take()(UIColor.redColor);
    [list reloadData];
    list.first = [_TtC12Element_List18CollectionViewCell new];
    [list layoutSubviews];
    expectNone();

    // An incoming cover can finish loading before layout, while the previous view is still in the row.
    list.first = row;
    expected = late.image;
    [list layoutSubviews];
    take()(UIColor.redColor);
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:1 inSection:0]]];
    Cover *incoming = [Cover new];
    [row.contentView addSubview:incoming];
    [incoming reportAttachment];
    expected = incoming.image = picture();
    [list layoutSubviews];
    [late removeFromSuperview];
    expectColor(UIColor.redColor);
    take()(UIColor.blueColor);
    expectColor(UIColor.blueColor);
    late = incoming;

    // Only the first recent searches are on screen; trailing cells have not been requested yet.
    [list reloadData];
    list.suggestion = rowWith(@"Components.UI.RecentItemRowSearch");
    list.first = rowWith(@"Components.UI.RecentItemRowSearch");
    [list layoutSubviews];
    expectNone();
    list.suggestion = nil;
    results.accessibilityIdentifier = @"FilterSERPViewController";

    // Whatever the artwork, the wash is never lighter than the field the palette made of it (SGRPalette.h): white
    // keeps 8:1 and SGRSecondary 4.5:1 over its brightest stop on the black page, for a black, a white, a yellow and
    // a vivid blue cover.
    list.first = row;
    for (UIColor *artwork in @[UIColor.blackColor, UIColor.whiteColor, UIColor.yellowColor, [UIColor colorWithRed:0 green:0.3 blue:1 alpha:1]]) {
        UIColor *field = fieldFrom(artwork);
        [list reloadData];
        expected = late.image;
        [list layoutSubviews];
        take()(field);
        expectColor(field);
        UIColor *brightest = [UIColor colorWithCGColor:(__bridge CGColorRef)gradient(upperWash()).colors.firstObject];
        CGFloat r = 0, g = 0, bl = 0, al = 0;
        [brightest getRed:&r green:&g blue:&bl alpha:&al];
        UIColor *drawn = [UIColor colorWithRed:r * al green:g * al blue:bl * al alpha:1];
        HARNESS_CHECK(textContrastOn(UIColor.whiteColor, drawn) > 8);
        HARNESS_CHECK(textContrastOn(SGRSecondary(), drawn) >= 4.5);
    }
    NSLog(@"PASS Search wash");
    return 0;
} }
#import "Redesigned/Kit/SGRGlass.h"
UIView *SGRGlassCapsuleInside(UIView *control, const void *key, CGSize size, BOOL prominent) {
    HARNESS_FAIL(@"unexpected suggestion glass in the wash harness");
}
