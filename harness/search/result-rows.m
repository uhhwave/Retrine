// The results page's rows (Redesigned/Search/SearchResultColor.x): the top result on its card and nothing of it left
// on a row that stops being the top, covers rounded but an artist's circle kept, and the live suggestions inked by
// what is typed under a hairline.
#import "result-mocks.h"
#import "../harness-wait.h"
#import "Redesigned/Kit/SGRRestingCovers.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Core/SGGlassTouch.h"
#import "Core/SGLegacyGlass.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

BOOL SGRedesignAvailable(void) { return !getenv("SEARCH_LEGACY_GLASS"); }
BOOL SGGlassTouchEnabled(UIView *pane) { return YES; }
static BOOL attached;
UIVisualEffect *SGRGlassEffect(void) { return [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]; }
void SGShapeGlass(UIView *pane, CGFloat radius, BOOL capsule) {
    HARNESS_CHECK(capsule);
    pane.layer.cornerRadius = radius;
}
@interface _TtCO22Reprise_LiquidGlassKit11LiquidGlass15FrostedChipView : UIVisualEffectView @end
@implementation _TtCO22Reprise_LiquidGlassKit11LiquidGlass15FrostedChipView {
    UIVisualEffect *_installed;
}
// The command-line process has no UIWindow for UIKit's backdrop renderer.
- (UIVisualEffect *)effect { return _installed; }
- (void)setEffect:(UIVisualEffect *)effect { _installed = effect; }
- (UIWindow *)window { return attached ? (UIWindow *)(id)self : nil; }
- (void)layoutSubviews {}
@end
@implementation SGLegacyGlassView
- (UIWindow *)window { return attached ? (UIWindow *)(id)self : super.window; }
- (void)setSolidFill:(UIColor *)fill {}
@end

UIView *SGRGlassCapsuleInside(UIView *control, const void *key, CGSize size, BOOL prominent) {
    if ([control isKindOfClass:UIButton.class]) {
        UIView *glass = objc_getAssociatedObject(control, key);
        if (!glass) {
            glass = [[UIVisualEffectView alloc] initWithEffect:SGRGlassEffect()];
            objc_setAssociatedObject(control, key, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [control insertSubview:glass atIndex:0];
        }
        glass.frame = (CGRect){CGPointZero, size};
        return glass;
    }
    HARNESS_CHECK(!SGRedesignAvailable());
    UIView *pane = control.subviews.firstObject;
    HARNESS_CHECK([pane isKindOfClass:SGLegacyGlassView.class]);
    SGGlassInteractive(control, pane);
    return pane;
}

__attribute__((objc_runtime_name("EncoreConsumerMobile_BaseKit.FilterChipView")))
@interface SearchFilterChip : UIView @end
@implementation SearchFilterChip
- (UIWindow *)window { return attached ? (UIWindow *)(id)self : super.window; }
@end

@interface ChipFinger : NSObject
@property(nonatomic, weak) UIView *view;
@end
@implementation ChipFinger
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(47.5, 13.5); }
@end

@interface ChipPan : UIPanGestureRecognizer @end
@implementation ChipPan
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateChanged; }
@end

@interface ChipStrip : UICollectionView
@property(nonatomic, strong) ChipPan *drag;
@end
@implementation ChipStrip
- (UIPanGestureRecognizer *)panGestureRecognizer { return self.drag ?: super.panGestureRecognizer; }
@end

static SearchFilterChip *filterChip(UICollectionView *strip, CGFloat x, CGFloat height, NSString *text) {
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(x, 0, 95, height)];
    cell.clipsToBounds = YES;
    [strip addSubview:cell];
    SearchFilterChip *chip = [[SearchFilterChip alloc] initWithFrame:cell.bounds];
    [cell.contentView addSubview:chip];
    UIView *pill = [[UIView alloc] initWithFrame:chip.bounds];
    pill.layer.cornerRadius = height / 2;
    pill.clipsToBounds = YES;
    [chip addSubview:pill];
    UIView *frosted = [[UIView alloc] initWithFrame:pill.bounds];
    frosted.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    frosted.backgroundColor = UIColor.whiteColor;
    [pill addSubview:frosted];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(pill.bounds, 16, 7)];
    label.font = [UIFont systemFontOfSize:13];
    label.text = text;
    [frosted addSubview:label];
    [chip layoutSubviews];
    return chip;
}

static void renderPillLayer(CALayer *layer, uint8_t alpha[90][285], CGPoint origin) {
    CGContextRef context = CGBitmapContextCreate(alpha, 285, 90, 8, 285, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    HARNESS_CHECK(context);
    CGContextTranslateCTM(context, 0, 90);
    CGContextScaleCTM(context, 3, -3);
    CGContextTranslateCTM(context, origin.x, origin.y);
    [layer renderInContext:context];
    CGContextRelease(context);
}

static void checkPill(SearchFilterChip *chip, CGFloat expectedLabelHeight) {
    UIView *label = chip.subviews.lastObject.subviews.firstObject.subviews.firstObject;
    CGRect text = [label convertRect:label.bounds toView:chip.superview];
    HARNESS_CHECK(fabs(CGRectGetMidY(text) - 13.5) < 0.01);
    HARNESS_CHECK(fabs(CGRectGetHeight(text) - expectedLabelHeight) < 0.01);
    uint8_t alpha[90][285] = {};
    CGPoint origin = [chip convertPoint:CGPointZero toView:chip.superview];
    renderPillLayer(chip.layer, alpha, origin);
    // Catalyst's renderInContext: does not composite layer masks.
    if (chip.layer.mask) {
        uint8_t mask[90][285] = {};
        renderPillLayer(chip.layer.mask, mask, [chip convertPoint:chip.layer.mask.frame.origin toView:chip.superview]);
        for (int y = 0; y < 90; ++y)
            for (int x = 0; x < 285; ++x) alpha[y][x] = alpha[y][x] * mask[y][x] / 255;
    }
    HARNESS_CHECK(alpha[0][142] == 255 && alpha[80][142] == 255 && alpha[81][142] == 0);
    HARNESS_CHECK(alpha[0][28] == 0 && alpha[80][28] == 0 && alpha[40][28] == 255);
}

static void pressFilter(ChipStrip *strip, SearchFilterChip *chip) {
    UIView *pane = [[SGLegacyGlassView alloc] initWithFrame:chip.bounds];
    [chip insertSubview:pane atIndex:0];
    attached = YES;
    [chip layoutSubviews];
    UIGestureRecognizer *touch = chip.gestureRecognizers.firstObject;
    HARNESS_CHECK(touch);
    ChipFinger *finger = [ChipFinger new];
    finger.view = chip;
    NSSet *touches = [NSSet setWithObject:finger];
    UIView *label = chip.subviews.lastObject.subviews.firstObject.subviews.firstObject;
    UIEvent *event = [UIEvent new];
    for (int scroll = 0; scroll <= 1; ++scroll) {
        [touch touchesBegan:touches withEvent:event];
        if (scroll) [chip layoutSubviews];
        CGRect text = [label convertRect:label.bounds toView:chip.superview];
        HARNESS_CHECK(CGRectGetHeight(text) > 47.0 / 3 && fabs(CGRectGetMidY(text) - 13.5) < 0.01);
        if (scroll) {
            strip.drag = [ChipPan new];
            [touch touchesMoved:touches withEvent:event];
            strip.drag = nil;
        } else [touch touchesEnded:touches withEvent:event];
        HARNESS_CHECK(CATransform3DIsIdentity(chip.layer.sublayerTransform));
        checkPill(chip, 47.0 / 3);
    }
    attached = NO;
    NSLog(@"PASS Search filter legacy press and scroll cancellation");
}

static void searchFilters(void) {
    SearchPage page = searchPage();
    UIView *filters = [[UIView alloc] initWithFrame:CGRectMake(0, 85, 300, 35)];
    filters.accessibilityIdentifier = @"Components.UI.FiltersView";
    [page.header addSubview:filters];
    ChipStrip *strip = [[ChipStrip alloc] initWithFrame:CGRectMake(0, 8, 300, 27)
                                               collectionViewLayout:[UICollectionViewFlowLayout new]];
    strip.accessibilityIdentifier = @"Layout.CollectionView";
    [filters addSubview:strip];
    checkPill(filterChip(strip, 0, 27, @"곡"), 13);
    strip.contentSize = CGSizeMake(600, 27);
    strip.contentOffset = CGPointMake(300, 0);
    SearchFilterChip *genre = filterChip(strip, 470, 89.0 / 3, @"장르 및 무드");
    checkPill(genre, 47.0 / 3);
    UIVisualEffectView *frost = [_TtCO22Reprise_LiquidGlassKit11LiquidGlass15FrostedChipView new];
    frost.frame = genre.bounds;
    [genre insertSubview:frost atIndex:0];
    attached = YES;
    mockReduceTransparency = YES;
    [frost layoutSubviews];
    HARNESS_CHECK(!frost.effect);
    mockReduceTransparency = NO;
    [frost layoutSubviews];
    attached = NO;
    if (SGRedesignAvailable()) {
        HARNESS_CHECK(frost.effect && fabs(frost.layer.cornerRadius - 89.0 / 6) < 0.01);
        checkPill(genre, 47.0 / 3);
    } else HARNESS_CHECK(!frost.effect);
    [frost removeFromSuperview];
    strip.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [genre layoutSubviews];
    checkPill(genre, 47.0 / 3);
    if (!SGRedesignAvailable()) pressFilter(strip, genre);
    genre.bounds = CGRectMake(0, 0, 95, 27);
    genre.center = CGPointMake(47.5, 13.5);
    UIView *pill = genre.subviews.lastObject;
    pill.frame = genre.bounds;
    pill.layer.cornerRadius = 13.5;
    pill.subviews.firstObject.subviews.firstObject.frame = CGRectInset(pill.bounds, 16, 7);
    [genre layoutSubviews];
    checkPill(genre, 13);
    NSLog(@"PASS Search filter chips");
}

static const CGRect kRow = {{0, 0}, {300, 64}};

@interface ResultRow : NSObject
@property(nonatomic, strong) _TtC12Element_List18CollectionViewCell *cell;
@property(nonatomic, strong) Cover *cover;
@property(nonatomic, strong) UILabel *title;
@property(nonatomic, strong) UILabel *subtitle;
@end
@implementation ResultRow
@end

static UIFont *spotifyFont;
static UIColor *spotifyGray;

// A result as the list draws it: a 48pt cover 16pt in, the title and under it the kind and the artist.
static ResultRow *resultRow(UICollectionView *list, CGFloat coverRadius) {
    ResultRow *row = [ResultRow new];
    row.cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:kRow];
    [list addSubview:row.cell];
    row.cover = [[Cover alloc] initWithFrame:CGRectMake(16, 8, 48, 48)];
    row.cover.layer.cornerRadius = coverRadius;
    [row.cell.contentView addSubview:row.cover];
    row.title = [[UILabel alloc] initWithFrame:CGRectMake(76, 12, 200, 20)];
    row.title.text = @"Title";
    row.title.font = spotifyFont;
    row.title.textColor = UIColor.whiteColor;
    row.subtitle = [[UILabel alloc] initWithFrame:CGRectMake(76, 34, 200, 18)];
    row.subtitle.text = @"Album, Artist";
    row.subtitle.font = spotifyFont;
    row.subtitle.textColor = spotifyGray;
    for (UIView *v in @[row.title, row.subtitle]) [row.cell.contentView addSubview:v];
    return row;
}

static UIView *cardOf(ResultRow *row) {
    UIView *first = row.cell.subviews.firstObject;
    return first == row.cell.contentView ? nil : first;
}

static BOOL isBold(UILabel *label) { return (label.font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold) != 0; }

static void expectCard(ResultRow *row) {
    UIView *card = cardOf(row);
    HARNESS_CHECK(card);
    // 8pt round the cover at the leading edge and as far in at the trailing one, the card radius, continuous.
    HARNESS_CHECK(CGRectEqualToRect(card.frame, CGRectMake(8, 0, 284, 64)));
    HARNESS_CHECK(card.layer.cornerRadius == 16);
    HARNESS_CHECK([card.layer.cornerCurve isEqual:kCACornerCurveContinuous]);
    HARNESS_CHECK(!card.userInteractionEnabled && card.accessibilityElementsHidden);
    // Solid, not glass, so the same under Reduce Transparency.
    HARNESS_CHECK(CGColorGetAlpha(card.backgroundColor.CGColor) == 1);
    HARNESS_CHECK(![card isKindOfClass:UIVisualEffectView.class] && !card.subviews.count);
    HARNESS_CHECK(isBold(row.title));
    HARNESS_CHECK([row.subtitle.textColor isEqual:SGRSecondary()]);
    HARNESS_CHECK(textContrastOn(SGRSecondary(), card.backgroundColor) >= (mockIncreaseContrast ? 7 : 4.5));
}

static void expectPlain(ResultRow *row) {
    HARNESS_CHECK(!cardOf(row));
    HARNESS_CHECK(!isBold(row.title));
    HARNESS_CHECK([row.title.font isEqual:spotifyFont]);
    HARNESS_CHECK([row.subtitle.textColor isEqual:spotifyGray]);
}

static void layOut(UICollectionView *list, NSArray<ResultRow *> *rows) {
    [list layoutSubviews];
    for (ResultRow *row in rows) [row.cell layoutSubviews];
}

static NSUInteger inkCopies, inkWrites;

@interface RowBranch : UIView
@property(nonatomic) NSUInteger visits;
@end
@implementation RowBranch
- (NSArray<UIView *> *)subviews {
    self.visits++;
    return super.subviews;
}
@end

static void measureRow(void) {
    SearchPage page = searchPage();
    page.list.accessibilityIdentifier = @"search.results";
    ResultRow *row = resultRow(page.list, 6);
    RowBranch *branch = [RowBranch new];
    [row.cell.contentView addSubview:branch];
    branch.visits = 0;
    [row.cell layoutSubviews];
    NSUInteger first = branch.visits;
    branch.visits = 0;
    for (int i = 0; i < 3; i++) [row.cell layoutSubviews];
    NSLog(@"Result subtree visits: first %lu, three unchanged %lu", (unsigned long)first, (unsigned long)branch.visits);
    HARNESS_CHECK(first == 1 && branch.visits == 3);
}

@interface MeasuredText : NSAttributedString
@property(nonatomic, copy) NSAttributedString *source;
@end
@implementation MeasuredText
- (NSString *)string { return self.source.string; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range {
    return [self.source attributesAtIndex:index effectiveRange:range];
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    inkCopies++;
    return [self.source mutableCopyWithZone:zone];
}
@end

// Both label discovery walks inspect an empty label and continue; counting subviews also includes UIKit layout.
@interface EmptySuggestionLabel : UILabel
@property(nonatomic) NSUInteger reads;
@end
@implementation EmptySuggestionLabel
- (NSString *)text {
    self.reads++;
    return @"";
}
@end

@interface SuggestionLabel : UILabel @end
@implementation SuggestionLabel
- (NSAttributedString *)attributedText {
    NSAttributedString *drawn = super.attributedText;
    if (!drawn) return nil;
    MeasuredText *text = [MeasuredText new];
    text.source = drawn;
    return text;
}
- (void)setAttributedText:(NSAttributedString *)text {
    inkWrites++;
    [super setAttributedText:text];
}
@end

@interface SuggestionRow : UIView
@property(nonatomic) BOOL opened;
@end
@implementation SuggestionRow
- (BOOL)accessibilityActivate { self.opened = YES; return YES; }
@end

static UICollectionViewCell *suggestionCell(UICollectionView *list, NSString *text, UILabel **label) {
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 300, 52)];
    [list addSubview:cell];
    UIView *row = [[SuggestionRow alloc] initWithFrame:cell.bounds];
    row.accessibilityIdentifier = @"Components.UI.AutocompleteRowSearch";
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, 20, 20)];
    UILabel *query = [[SuggestionLabel alloc] initWithFrame:CGRectMake(52, 16, 200, 20)];
    query.text = text;
    query.textColor = UIColor.whiteColor;
    for (UIView *v in @[glyph, query]) [row addSubview:v];
    [cell.contentView addSubview:row];
    *label = query;
    return cell;
}

static UIColor *inkAt(UILabel *label, NSUInteger index) {
    return [label.attributedText attribute:NSForegroundColorAttributeName atIndex:index effectiveRange:NULL];
}

static CALayer *hairlineOf(UICollectionViewCell *cell) {
    for (CALayer *layer in cell.layer.sublayers) if (!layer.delegate) return layer;
    return nil;
}

static void expectCoverTeardown(UICollectionView *list) {
    __weak UICollectionViewCell *cell;
    __weak Cover *cover;
    __weak CALayer *layer;
    @autoreleasepool {
        ResultRow *row = resultRow(list, 0);
        [row.cell layoutSubviews];
        row.cover.layer.cornerRadius = 0;
        HARNESS_CHECK(row.cover.layer.cornerRadius == 6);
        cell = row.cell;
        cover = row.cover;
        layer = row.cover.layer;
        [row.cell removeFromSuperview];
        row = nil;
    }
    HARNESS_CHECK(!cell && !cover);
    // Commit the layer removals made by UIView teardown when the pool drained.
    [CATransaction flush];
    HARNESS_CHECK(!layer);
}

static void expectLateCovers(UICollectionView *list, UIImage *art) {
    ResultRow *late = resultRow(list, 0);
    [late.cover removeFromSuperview];
    [late.cell layoutSubviews];
    UIView *holder = [[UIView alloc] initWithFrame:late.cover.frame];
    holder.clipsToBounds = YES;
    [late.cell.contentView addSubview:holder];
    late.cover.frame = holder.bounds;
    [holder addSubview:late.cover];
    [late.cover reportAttachment];
    HARNESS_CHECK(late.cover.layer.cornerRadius == 6 && holder.layer.cornerRadius == 6);
    HARNESS_CHECK([late.cover.layer.cornerCurve isEqual:kCACornerCurveContinuous] && late.cover.clipsToBounds);

    ResultRow *sizing = resultRow(list, 0);
    UIView *wrapper = [UIView new];
    [sizing.cell.contentView addSubview:wrapper];
    sizing.cover.frame = CGRectZero;
    [wrapper addSubview:sizing.cover];
    [sizing.cell layoutSubviews];
    sizing.cover.frame = CGRectMake(0, 0, 48, 48);
    [sizing.cover layoutSubviews];
    HARNESS_CHECK(sizing.cover.layer.cornerRadius == 6);
    wrapper.frame = holder.frame;
    [wrapper layoutSubviews];
    HARNESS_CHECK(wrapper.layer.cornerRadius == 6 && [wrapper.layer.cornerCurve isEqual:kCACornerCurveContinuous]);

    sizing.cover.image = art;
    sizing.cover.layer.cornerRadius = 0;
    wrapper.layer.cornerRadius = 0;
    HARNESS_CHECK(sizing.cover.layer.cornerRadius == 6 && wrapper.layer.cornerRadius == 6);

    Cover *avatar = [[Cover alloc] initWithFrame:holder.frame];
    avatar.layer.cornerRadius = 24;
    [late.cell.contentView addSubview:avatar];
    [avatar reportAttachment];
    avatar.image = art;
    HARNESS_CHECK(avatar.layer.cornerRadius == 24);

    UICollectionView *other = [[UICollectionView alloc] initWithFrame:list.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    ResultRow *outside = resultRow(other, 0);
    [outside.cell layoutSubviews];
    [outside.cover reportAttachment];
    outside.cover.image = art;
    HARNESS_CHECK(outside.cover.layer.cornerRadius == 0 && !outside.cover.clipsToBounds);
}

@interface QueryField : UITextView
@property(nonatomic) BOOL composing;
@property(nonatomic) BOOL editing;
@end
@implementation QueryField
- (BOOL)isFirstResponder { return self.editing; }
- (UITextRange *)markedTextRange { return self.composing ? self.selectedTextRange : nil; }
- (CGRect)caretRectForPosition:(UITextPosition *)position { return CGRectMake(110, 9, 2, 26); }
- (NSWritingDirection)baseWritingDirectionForPosition:(UITextPosition *)position inDirection:(UITextStorageDirection)direction {
    return NSWritingDirectionNatural;
}
@end

static UIButton *actionIn(UIView *host, NSString *name) {
    return (UIButton *)SGFirstView(host, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIButton.class] && [v.accessibilityLabel isEqual:name] && !v.hidden;
    });
}

// A command-line Catalyst process has no UIApplication to dispatch target/action.
static void tap(UIButton *button) {
    for (id target in button.allTargets) {
        for (NSString *name in [button actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]) {
            SEL action = NSSelectorFromString(name);
            void (*send)(id, SEL) = (void *)[target methodForSelector:action];
            send(target, action);
        }
    }
}

static CGFloat placeRow(UICollectionViewCell *cell, NSInteger item) {
    NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:0];
    UICollectionViewLayoutAttributes *attributes = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:path];
    attributes.frame = cell.frame;
    attributes = [cell preferredLayoutAttributesFittingAttributes:attributes];
    [cell applyLayoutAttributes:attributes];
    cell.frame = attributes.frame;
    [cell layoutSubviews];
    return cell.bounds.size.height;
}

@interface Search11ElementView : UIView @end
@implementation Search11ElementView @end
extern SGRRestingPicture searchPicture;
extern SGRRestingAlbum searchAlbum;

static void drainMainQueue(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    HARNESS_CHECK(HarnessRunUntil(^BOOL { return drained; }));
}

@interface CoverSession : NSObject
@property(nonatomic, copy) dispatch_block_t deliver;
@end
@implementation CoverSession
- (id)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completion {
    self.deliver = ^{
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:200 HTTPVersion:nil headerFields:nil];
        completion(UIImagePNGRepresentation(picture()), response, nil);
        drainMainQueue();
    };
    return self;
}
- (void)resume {}
@end

static void reconfiguredCover(SearchPage page, ResultRow *row, UIView *track) {
    CoverSession *session = [CoverSession new];
    Method shared = class_getClassMethod(NSURLSession.class, @selector(sharedSession));
    IMP fake = imp_implementationWithBlock(^id(id receiver) { return session; });
    IMP original = method_setImplementation(shared, fake);
    track.accessibilityValue = @"spotify:track:first";
    track.accessibilityHint = @"https://example.invalid/first";
    [row.cell layoutSubviews];
    HARNESS_CHECK(session.deliver);
    session.deliver();
    UIImageView *overlay = (id)row.cover.subviews.firstObject;
    HARNESS_CHECK([overlay isKindOfClass:UIImageView.class] && overlay.image);
    track.accessibilityHint = @"https://example.invalid/second";
    session.deliver = nil;
    [row.cell layoutSubviews];
    HARNESS_CHECK(!overlay.image && session.deliver);
    dispatch_block_t late = session.deliver;
    session.deliver = nil;
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    [page.list reconfigureItemsAtIndexPaths:@[path]];
    track.accessibilityValue = @"spotify:track:second";
    [page.list layoutSubviews];
    HARNESS_CHECK(session.deliver);
    late();
    HARNESS_CHECK(!overlay.image);
    session.deliver();
    HARNESS_CHECK(overlay.image);
    [page.list reconfigureItemsAtIndexPaths:@[path]];
    HARNESS_CHECK(!overlay.image);
    track.accessibilityHint = @"";
    [page.list layoutSubviews];
    method_setImplementation(shared, original);
    imp_removeBlock(fake);
}

@interface ResultLayout : UICollectionViewFlowLayout
@property(nonatomic) BOOL invalidated;
@end
@implementation ResultLayout
- (void)invalidateLayout {
    self.invalidated = YES;
    [super invalidateLayout];
}
@end

static void filteredTop(void) {
    SearchPage page = searchPage();
    ResultLayout *layout = [ResultLayout new];
    page.list.collectionViewLayout = layout;
    page.list.accessibilityIdentifier = @"search.results";
    ResultRow *song = resultRow(page.list, 0), *album = resultRow(page.list, 0);
    page.list.banner = song.cell;
    page.list.first = album.cell;
    song.cell.contentView.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    album.cell.contentView.accessibilityIdentifier = @"Components.UI.AlbumRowSearch";
    RowBranch *branch = [RowBranch new];
    [song.cell.contentView addSubview:branch];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = [defaults volatileDomainForName:NSArgumentDomain] ?: @{};
    NSMutableDictionary *settings = saved.mutableCopy;
    settings[SGRKeySearchHideSongs] = @YES;
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:settings forName:NSArgumentDomain];
    // A preference edit takes effect at notification delivery, never in the middle of a fitting pass.
    branch.visits = 0;
    HARNESS_CHECK(placeRow(song.cell, 0) == 148 && branch.visits == 1);
    [page.list layoutSubviews];
    layout.invalidated = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
    drainMainQueue();
    HARNESS_CHECK(layout.invalidated);
    song.cell.frame = kRow;
    HARNESS_CHECK(placeRow(song.cell, 0) == 0);
    HARNESS_CHECK(placeRow(album.cell, 1) == 148);
    album.cover.image = expected = picture();
    [page.list layoutSubviews];
    take()(UIColor.greenColor);
    HARNESS_CHECK(page.list.backgroundView && cardOf(album) && !cardOf(song));
    page.list.bannerUnmaterialized = YES;
    ResultRow *inserted = resultRow(page.list, 0);
    inserted.cell.contentView.accessibilityIdentifier = @"Components.UI.ArtistRowSearch";
    page.list.suggestion = inserted.cell;
    [page.list insertItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:1 inSection:0]]];
    HARNESS_CHECK(placeRow(inserted.cell, 1) == 148);
    inserted.cover.image = expected = picture();
    [page.list layoutSubviews];
    take()(UIColor.blueColor);
    HARNESS_CHECK(page.list.backgroundView && cardOf(inserted) && !cardOf(album));
    layout.invalidated = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
    drainMainQueue();
    HARNESS_CHECK(!layout.invalidated);
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:saved forName:NSArgumentDomain];
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
    drainMainQueue();
}

static void measuredResults(BOOL typing) {
    SearchPage page = searchPage();
    // The mock window cannot supply UIKit's inherited tint to the pill's button configuration.
    page.list.tintColor = UIColor.whiteColor;
    if (typing) page.page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    else page.list.accessibilityIdentifier = @"search.results";
    BOOL plain = getenv("SEARCH_PLAIN") != NULL;
    QueryField *field = [[QueryField alloc] initWithFrame:CGRectMake(0, 0, 270, 44)];
    if (typing) {
        [page.field removeFromSuperview];
        field.accessibilityIdentifier = @"SearchBarSearch.TextField";
        [page.header addSubview:field];
        field.editing = YES;
        field.text = @"Bl";
        field.selectedRange = NSMakeRange(2, 0);
        field.font = [UIFont systemFontOfSize:17];
        UILabel *first, *second;
        page.list.banner = suggestionCell(page.list, @"Bladee", &first);
        page.list.suggestion = suggestionCell(page.list, @"Blue", &second);
        EmptySuggestionLabel *probe = [EmptySuggestionLabel new];
        [first.superview insertSubview:probe belowSubview:first];
        page.list.visiblePaths = @[[NSIndexPath indexPathForItem:0 inSection:0], [NSIndexPath indexPathForItem:1 inSection:0]];
        probe.reads = 0;
        HARNESS_CHECK(placeRow(page.list.banner, 0) == (plain ? 52 : 50));
        if (!plain && probe.reads != 1) HARNESS_FAIL(@"Chip label discovery: %lu reads, expected one", (unsigned long)probe.reads);
        HARNESS_CHECK(placeRow(page.list.suggestion, 1) == (plain ? 52 : 0));
        [page.list layoutSubviews];
        UIButton *hint = actionIn(page.header, @"Complete search");
        if (plain) HARNESS_CHECK(!hint && !page.list.banner.contentView.hidden);
        else {
            HARNESS_CHECK([hint.currentTitle isEqual:@"adee"] && [hint.currentTitleColor isEqual:SGRTertiary()]);
            HARNESS_CHECK([field.accessibilityCustomActions.firstObject.name isEqual:@"Complete to Bladee"]);
            [hint layoutSubviews];
            HARNESS_CHECK(SGFirstView(hint, ^BOOL(UIView *view) {
                return [view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image && view.bounds.size.width == 24;
            }));
            HARNESS_CHECK(page.list.banner.contentView.hidden && page.list.suggestion.contentView.hidden);
            UIScrollView *pills = (id)page.list.banner.subviews.lastObject;
            HARNESS_CHECK([pills isKindOfClass:UIScrollView.class]);
            pills.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
            pills.bounds = (CGRect){pills.bounds.origin, {320, 50}};
            [pills layoutSubviews];
            UIButton *blue = (id)SGFirstView(pills, ^BOOL(UIView *view) { return [view isKindOfClass:UIButton.class]; });
            HARNESS_CHECK([blue.configuration.attributedTitle.string isEqual:@"Blue"]);
            HARNESS_CHECK(CGRectGetMaxX(blue.frame) - pills.contentOffset.x == 304);
            HARNESS_CHECK(SGFirstView(blue, ^BOOL(UIView *view) { return [view isKindOfClass:UIVisualEffectView.class] && view.bounds.size.height == 34; }));
            tap(blue);
            HARNESS_CHECK(((SuggestionRow *)second.superview).opened && !((SuggestionRow *)first.superview).opened);
            tap(hint);
            HARNESS_CHECK([field.text isEqual:@"Bladee"]);
        }
        page.list.visiblePaths = nil;
    }
    ResultRow *row = resultRow(page.list, 0);
    page.list.first = row.cell;
    UIView *track = [[Search11ElementView alloc] initWithFrame:row.cell.bounds];
    track.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    [row.cell.contentView addSubview:track];
    CGRect original = row.cover.frame;
    UIView *holder = nil;
    if (typing) {
        holder = [[UIView alloc] initWithFrame:original];
        holder.clipsToBounds = YES;
        [track addSubview:holder];
        row.cover.frame = holder.bounds;
    }
    [holder ?: track addSubview:row.cover];
    UIView *column = [[UIView alloc] initWithFrame:CGRectMake(76, 0, 160, 64)];
    [track addSubview:column];
    for (UILabel *label in @[row.title, row.subtitle]) {
        UIView *line = [[UIView alloc] initWithFrame:label.frame];
        line.accessibilityIdentifier = @"Encore.Label";
        [column addSubview:line];
        [line addSubview:label];
    }
    HARNESS_CHECK(placeRow(row.cell, typing ? 2 : 0) == (plain ? 64 : 148));
    row.cover.image = expected = picture();
    [page.list layoutSubviews];
    take()(UIColor.blueColor);
    HARNESS_CHECK((page.list.backgroundView == nil) == (getenv("SEARCH_NO_WASH") != NULL));
    if (plain) HARNESS_CHECK(!cardOf(row));
    else {
        HARNESS_CHECK(CGRectEqualToRect(cardOf(row).frame, CGRectMake(0, 0, 300, 140)));
        HARNESS_CHECK(searchPicture && searchPicture(row.cell) == row.cover && searchAlbum);
        SGRRestingCover *motion = searchAlbum(row.cell);
        HARNESS_CHECK([motion.link isEqual:@"spotify:album:0000000000000000000001"] && [motion.title isEqual:@"Album"] &&
                      [motion.artist isEqual:@"Artist"] && motion.movesOnNextPage);
        CGRect visible = SGFrameIn(row.cover, row.cell);
        if (holder) {
            HARNESS_CHECK(holder.clipsToBounds && fabs(holder.layer.cornerRadius - 4.0) < 0.01);
            visible = CGRectIntersection(visible, SGFrameIn(holder, row.cell));
        } else {
            HARNESS_CHECK(row.cover.clipsToBounds && fabs(row.cover.layer.cornerRadius - 4.0) < 0.01);
        }
        HARNESS_CHECK(CGRectEqualToRect(visible, CGRectMake(16, 4, 120, 120)) && column.alpha == 0);
        HARNESS_CHECK(SGFirstView(track, ^BOOL(UIView *view) {
            return view.superview == track && [view isKindOfClass:UILabel.class] &&
                   [((UILabel *)view).text isEqual:@"Title"] && ((UILabel *)view).font.pointSize > 15;
        }));
        row.cell.frame = CGRectMake(0, 0, 1024, 148);
        [row.cell layoutSubviews];
        HARNESS_CHECK(CGRectEqualToRect(cardOf(row).frame, CGRectMake(0, 0, 1024, 148)));
        if (!typing && !getenv("SEARCH_NO_WASH")) reconfiguredCover(page, row, track);
    }
    if (getenv("SEARCH_NO_WASH")) {
        page.list.first = resultRow(page.list, 0).cell;
        [page.list layoutSubviews];
    } else [row.cell prepareForReuse];
    HARNESS_CHECK(!cardOf(row) && column.alpha == 1);
    if (!plain) HARNESS_CHECK(!searchPicture(row.cell));
    HARNESS_CHECK(CGAffineTransformIsIdentity(row.cover.transform) && CGRectEqualToRect(SGFrameIn(row.cover, track), original));
    if (holder) HARNESS_CHECK(CGAffineTransformIsIdentity(holder.transform) && CGRectEqualToRect(holder.frame, original));
    if (typing) {
        [page.list.banner prepareForReuse];
        HARNESS_CHECK(!page.list.banner.contentView.hidden);
    }
}

static void completion(void) {
    SearchPage page = searchPage();
    page.page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    [page.field removeFromSuperview];
    QueryField *field = [[QueryField alloc] initWithFrame:CGRectMake(0, 0, 270, 44)];
    field.accessibilityIdentifier = @"SearchBarSearch.TextField";
    [page.header addSubview:field];
    field.editing = YES;
    field.text = @"Bl";
    field.selectedRange = NSMakeRange(2, 0);
    field.font = [UIFont systemFontOfSize:17];
    field.adjustsFontForContentSizeCategory = YES;
    UILabel *first, *second;
    page.list.suggestion = suggestionCell(page.list, @"bladee", &first);
    page.list.first = suggestionCell(page.list, @"Blue", &second);
    page.list.visiblePaths = @[[NSIndexPath indexPathForItem:1 inSection:0], [NSIndexPath indexPathForItem:0 inSection:0]];
    [page.list layoutSubviews];
    UIButton *hint = actionIn(page.header, @"Complete search");
    HARNESS_CHECK([hint.currentTitle isEqual:@"adee"] && [hint.accessibilityValue isEqual:@"Bladee"]);
    HARNESS_CHECK(hint.isAccessibilityElement && (hint.accessibilityTraits & UIAccessibilityTraitButton));
    HARNESS_CHECK(CGRectGetMinX(hint.frame) > 112 && CGRectGetMaxX(hint.frame) <= 270);
    inkCopies = inkWrites = 0;
    [page.list.suggestion layoutSubviews];
    [page.list.first layoutSubviews];
    HARNESS_CHECK(inkCopies == 2 && inkWrites == 2);
    NSLog(@"Initial ink: %lu mutable copies, %lu writes", (unsigned long)inkCopies, (unsigned long)inkWrites);
    inkCopies = inkWrites = page.list.visibleQueries = 0;
    for (int pass = 0; pass < 3; pass++) {
        [page.list layoutSubviews];
        for (int burst = 0; burst < 4; burst++) {
            [page.list.first layoutSubviews];
            [page.list.suggestion layoutSubviews];
        }
    }
    NSLog(@"3 passes, 24 cell layouts: %lu visible queries, %lu mutable copies, %lu writes",
          (unsigned long)page.list.visibleQueries, (unsigned long)inkCopies, (unsigned long)inkWrites);
    HARNESS_CHECK(page.list.visibleQueries <= 3 && !inkCopies && !inkWrites);
    HARNESS_CHECK(!hint.hidden && [hint.currentTitle isEqual:@"adee"]);
    HARNESS_CHECK([inkAt(first, 1) isEqual:SGRPrimary()] && [inkAt(first, 2) isEqual:SGRSecondary()]);
    UIView *query = first.superview;
    [first removeFromSuperview];
    first = [[SuggestionLabel alloc] initWithFrame:second.frame];
    first.text = @"Bloom";
    [query addSubview:first];
    [page.list layoutSubviews];
    HARNESS_CHECK([hint.currentTitle isEqual:@"oom"]);
    first.hidden = YES;
    [page.list layoutSubviews];
    HARNESS_CHECK([hint.currentTitle isEqual:@"ue"]);
    first.hidden = NO;
    first.text = @"bladee";
    [field removeFromSuperview];
    field = [[QueryField alloc] initWithFrame:field.frame];
    field.accessibilityIdentifier = @"SearchBarSearch.TextField";
    field.editing = YES;
    field.text = @"Bl";
    field.font = [UIFont systemFontOfSize:17];
    field.selectedRange = NSMakeRange(2, 0);
    [page.header addSubview:field];
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.superview);
    hint = actionIn(page.header, @"Complete search");
    HARNESS_CHECK([hint.currentTitle isEqual:@"adee"]);
    field.text = @"Blu";
    field.selectedRange = NSMakeRange(3, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidChangeNotification object:field];
    HARNESS_CHECK(!hint.hidden && [hint.currentTitle isEqual:@"e"]);
    HARNESS_CHECK([inkAt(first, 5) isEqual:SGRPrimary()] && [inkAt(second, 2) isEqual:SGRPrimary()] &&
                  [inkAt(second, 3) isEqual:SGRSecondary()]);
    field.text = @"Bl";
    field.selectedRange = NSMakeRange(2, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidChangeNotification object:field];
    mockIncreaseContrast = YES;
    [page.list.suggestion layoutSubviews];
    HARNESS_CHECK([inkAt(first, 2) isEqual:[UIColor colorWithWhite:1 alpha:0.80]]);
    mockIncreaseContrast = NO;
    [page.list.suggestion layoutSubviews];
    HARNESS_CHECK([inkAt(first, 2) isEqual:[UIColor colorWithWhite:1 alpha:0.65]]);
    UIFont *font = [UIFont italicSystemFontOfSize:19];
    first.attributedText = [[NSAttributedString alloc] initWithString:@"bladee" attributes:@{
        NSFontAttributeName:font, NSKernAttributeName:@2, NSForegroundColorAttributeName:UIColor.redColor
    }];
    [page.list.suggestion layoutSubviews];
    HARNESS_CHECK([inkAt(first, 0) isEqual:SGRPrimary()] && [inkAt(first, 2) isEqual:SGRSecondary()]);
    HARNESS_CHECK([[first.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:font]);
    HARNESS_CHECK([[first.attributedText attribute:NSKernAttributeName atIndex:2 effectiveRange:NULL] isEqual:@2]);
    NSIndexPath *zero = page.list.visiblePaths.lastObject, *one = page.list.visiblePaths.firstObject;
    UICollectionViewCell *original = page.list.suggestion;
    page.list.suggestion = page.list.first;
    page.list.first = original;
    [page.list moveItemAtIndexPath:one toIndexPath:zero];
    [page.list.suggestion layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    page.list.first = page.list.suggestion;
    page.list.suggestion = original;
    [page.list layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"adee"]);
    [page.list reconfigureItemsAtIndexPaths:@[zero]];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    first.text = @"";
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    first.text = @"bladee";
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"adee"]);
    [page.list reconfigureItemsAtIndexPaths:@[zero]];
    first.superview.accessibilityIdentifier = @"Components.UI.RecentItemRowSearch";
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    first.superview.accessibilityIdentifier = @"Components.UI.AutocompleteRowSearch";
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"adee"]);
    first.text = @"The Black Keys";
    [page.list.first layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    first.text = @"bladee";
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"adee"]);
    first.hidden = YES;
    [page.list.first layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    first.hidden = NO;
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"adee"]);
    page.list.visiblePaths = @[one];
    [page.list.first layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    page.list.visiblePaths = @[one, zero];
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"adee"]);
    [page.list reloadData];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    [page.list layoutSubviews];
    hint = actionIn(page.header, @"Complete search");
    HARNESS_CHECK([hint.currentTitle isEqual:@"adee"]);
    CGPoint point = hint.center;
    HARNESS_CHECK([page.header hitTest:point withEvent:nil] == hint);
    field.selectedRange = NSMakeRange(1, 0);
    HARNESS_CHECK(hint.hidden && [[page.header hitTest:point withEvent:nil] isDescendantOfView:field]);
    field.selectedRange = NSMakeRange(2, 0);
    HARNESS_CHECK(!hint.hidden);
    field.selectedTextRange = [field textRangeFromPosition:field.beginningOfDocument toPosition:field.endOfDocument];
    HARNESS_CHECK(hint.hidden && [[page.header hitTest:point withEvent:nil] isDescendantOfView:field]);
    field.selectedRange = NSMakeRange(2, 0);
    HARNESS_CHECK(!hint.hidden && [field.text isEqual:@"Bl"]);
    first.text = @"The Black Keys";
    tap(hint);
    HARNESS_CHECK(hint.hidden && [field.text isEqual:@"Bl"]);
    [page.list.suggestion layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    HARNESS_CHECK([inkAt(first, 0) isEqual:SGRSecondary()] && [inkAt(first, 4) isEqual:SGRPrimary()]);
    [page.list.suggestion prepareForReuse];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").accessibilityValue isEqual:@"Blue"]);
    [page.list.first prepareForReuse];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    field.selectedRange = NSMakeRange(0, 0);
    field.selectedRange = NSMakeRange(2, 0);
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    [page.list layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"ue"]);
    second.text = @"Bl";
    [page.list layoutSubviews];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    first.text = @"bladee";
    [page.list layoutSubviews];
    hint = actionIn(page.header, @"Complete search");
    tap(hint);
    HARNESS_CHECK([field.text isEqual:@"Bladee"] && hint.hidden);
    field.font = [UIFont systemFontOfSize:23];
    field.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    first.text = @"ابجد";
    field.text = @"اب";
    field.selectedRange = NSMakeRange(2, 0);
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.hidden && CGRectGetMaxX(hint.frame) < 110 && hint.titleLabel.font.pointSize == 23);
    field.text = @"한";
    first.text = @"한국";
    field.selectedRange = NSMakeRange(1, 0);
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.hidden && [hint.currentTitle isEqual:@"국"]);
    field.composing = YES;
    tap(hint);
    [page.list layoutSubviews];
    HARNESS_CHECK(hint.hidden && [field.text isEqual:@"한"] && field.markedTextRange);
    field.composing = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidChangeNotification object:field];
    HARNESS_CHECK(!hint.hidden);
    first.text = @"대한민국";
    [page.list layoutSubviews];
    HARNESS_CHECK(hint.hidden);
    first.text = @"한국";
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.hidden);
    field.text = @"";
    HARNESS_CHECK(hint.hidden);
    field.text = @"한";
    field.selectedRange = NSMakeRange(1, 0);
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.hidden);
    field.editing = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UITextViewTextDidEndEditingNotification object:field];
    HARNESS_CHECK(hint.hidden);
    field.editing = YES;
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.hidden);
    page.list.visiblePaths = @[];
    [page.list layoutSubviews];
    HARNESS_CHECK(!hint.superview);
    page.list.visiblePaths = @[[NSIndexPath indexPathForItem:0 inSection:0]];
    [page.list layoutSubviews];
    HARNESS_CHECK(actionIn(page.header, @"Complete search"));
    page.list.visiblePaths = nil;
    [page.list reportWindow:NO];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    page.list.visiblePaths = @[zero];
    [page.list reportWindow:YES];
    [page.list layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"국"]);
    [original prepareForReuse];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    first.text = @"한국어";
    [original layoutSubviews];
    HARNESS_CHECK([actionIn(page.header, @"Complete search").currentTitle isEqual:@"국어"]);
    HARNESS_CHECK([inkAt(first, 0) isEqual:SGRPrimary()] && [inkAt(first, 1) isEqual:SGRSecondary()]);
    page.list.visiblePaths = nil;
    [original removeFromSuperview];
    [original layoutSubviews];
    HARNESS_CHECK(!actionIn(page.header, @"Complete search"));
    NSLog(@"PASS inline completion");
}

@interface StockSave : UIButton @end
@implementation StockSave
- (void)sendActionsForControlEvents:(UIControlEvents)events {
    if (events == UIControlEventTouchUpInside) self.selected = YES;
}
@end

static UIView *saveIn(UIView *host) {
    return SGFirstView(host, ^BOOL(UIView *v) {
        return [v.accessibilityLabel isEqual:@"Add to playlist"];
    });
}

static void checkSavePosition(UIButton *stock, CGFloat x) {
    UIView *slot = stock.superview, *plate = slot.subviews.firstObject;
    CGPoint center = CGPointMake(x, 24);
    HARNESS_CHECK(plate != stock && CGPointEqualToPoint(plate.center, center));
    HARNESS_CHECK(CGPointEqualToPoint([stock convertPoint:CGPointMake(9, 24) toView:slot], center));
}

static void layoutSave(SearchPage page, ResultRow *row, UIButton *stock, CGFloat x) {
    UIView *slot = stock.superview;
    [row.cell setNeedsLayout];
    [row.cell layoutIfNeeded];
    checkSavePosition(stock, x);
    [slot setNeedsLayout];
    [slot layoutIfNeeded];
    checkSavePosition(stock, x);
    [page.list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
    HARNESS_CHECK(CGRectGetMidX(stock.frame) == 25);
    layOut(page.list, @[row]);
    [row.cell layoutIfNeeded];
    checkSavePosition(stock, x);
    [row.cell prepareForReuse];
    HARNESS_CHECK(CGRectGetMidX(stock.frame) == 25);
    layOut(page.list, @[row]);
    [row.cell layoutIfNeeded];
    checkSavePosition(stock, x);
    ResultRow *other = resultRow(page.list, 0);
    page.list.first = other.cell;
    [page.list layoutSubviews];
    HARNESS_CHECK(!cardOf(row));
    checkSavePosition(stock, 25);
    page.list.first = row.cell;
    layOut(page.list, @[row]);
    checkSavePosition(stock, x);
}

static void saveTrack(void) {
    SearchPage page = searchPage();
    page.list.accessibilityIdentifier = @"search.results";
    ResultRow *row = resultRow(page.list, 0);
    page.list.first = row.cell;
    UIView *host = row.cell.contentView;
    UIControl *track = [[UIControl alloc] initWithFrame:host.bounds];
    track.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    [host addSubview:track];
    UIButton *menu = [UIButton new];
    menu.frame = CGRectMake(210, 8, 48, 48);
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
    [track addSubview:menu];
    UIView *slot = [[UIView alloc] initWithFrame:CGRectMake(250, 8, 50, 48)];
    slot.accessibilityIdentifier = @"Components.TrackRowSearch.SaveButton";
    [track addSubview:slot];
    UIButton *stock = [StockSave new];
    stock.translatesAutoresizingMaskIntoConstraints = NO;
    stock.accessibilityIdentifier = @"Components.UI.AddToButton";
    [slot addSubview:stock];
    [NSLayoutConstraint activateConstraints:@[
        [stock.centerXAnchor constraintEqualToAnchor:slot.centerXAnchor],
        [stock.centerYAnchor constraintEqualToAnchor:slot.centerYAnchor],
        [stock.widthAnchor constraintEqualToConstant:18],
        [stock.heightAnchor constraintEqualToAnchor:slot.heightAnchor]
    ]];
    UIView *forwarder = [[UIView alloc] initWithFrame:slot.bounds];
    [slot addSubview:forwarder];
    layOut(page.list, @[row]);
    layoutSave(page, row, stock, 18);
    UIView *button = saveIn(host);
    HARNESS_CHECK(button.isAccessibilityElement && (button.accessibilityTraits & UIAccessibilityTraitButton));
    HARNESS_CHECK(CGRectEqualToRect(button.frame, CGRectMake(250, 8, 50, 48)));
    UIView *plate = slot.subviews.firstObject;
    HARNESS_CHECK(CGRectGetMaxX(cardOf(row).frame) - CGRectGetMaxX(SGFrameIn(plate, row.cell)) == 6);
    HARNESS_CHECK(CGRectContainsRect(slot.bounds, plate.frame));
    HARNESS_CHECK(textContrastOn(UIColor.whiteColor, slot.subviews.firstObject.backgroundColor) >= 4.5);
    [row.cell layoutIfNeeded];
    backgroundMode = SGBackgroundPhoto;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
    [row.cell layoutIfNeeded];
    UIView *card = cardOf(row);
    CGFloat film = CGColorGetAlpha(card.layer.backgroundColor);
    HARNESS_CHECK(film > 0 && film < 1 && CGColorGetAlpha(slot.subviews.firstObject.layer.backgroundColor) == film);
    mockReduceTransparency = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [row.cell layoutIfNeeded];
    HARNESS_CHECK(CGColorGetAlpha(card.layer.backgroundColor) == 1 && CGColorGetAlpha(slot.subviews.firstObject.layer.backgroundColor) == 1);
    mockReduceTransparency = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [row.cell layoutIfNeeded];
    HARNESS_CHECK(CGColorGetAlpha(card.layer.backgroundColor) == film);
    mockIncreaseContrast = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    [row.cell layoutIfNeeded];
    HARNESS_CHECK(CGColorGetAlpha(card.layer.backgroundColor) == 1 && textContrastOn(SGRSecondary(), card.backgroundColor) >= 7);
    mockIncreaseContrast = NO;
    backgroundMode = SGBackgroundDefault;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
    [row.cell layoutIfNeeded];
    expectCard(row);
    HARNESS_CHECK([host hitTest:CGPointMake(100, 32) withEvent:nil] == track);
    HARNESS_CHECK([host hitTest:CGPointMake(230, 32) withEvent:nil] == menu);
    HARNESS_CHECK([host hitTest:button.center withEvent:nil] == forwarder);
    HARNESS_CHECK([button.accessibilityValue isEqual:@"Not saved"]);
    HARNESS_CHECK([button accessibilityActivate] && stock.selected);
    HARNESS_CHECK([button.accessibilityValue isEqual:@"Saved"] && (button.accessibilityTraits & UIAccessibilityTraitSelected));
    stock.selected = NO;
    stock.enabled = NO;
    HARNESS_CHECK(!(button.accessibilityTraits & UIAccessibilityTraitSelected) && ![button accessibilityActivate]);
    [page.list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
    HARNESS_CHECK(!button.superview && slot.subviews.firstObject == stock);
    HARNESS_CHECK(CGRectGetMidX(stock.frame) == 25);
    row.cell.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    slot.frame = CGRectMake(0, 8, 50, 48);
    menu.frame = CGRectMake(42, 8, 48, 48);
    stock.enabled = YES;
    [row.cell layoutSubviews];
    layoutSave(page, row, stock, 32);
    UIView *next = saveIn(host);
    HARNESS_CHECK(CGRectEqualToRect(next.frame, CGRectMake(0, 8, 50, 48)) && ![button accessibilityActivate]);
    plate = slot.subviews.firstObject;
    HARNESS_CHECK(CGRectGetMinX(SGFrameIn(plate, row.cell)) - CGRectGetMinX(cardOf(row).frame) == 6);
    HARNESS_CHECK([host hitTest:next.center withEvent:nil] == forwarder);
    UIView *query = [UIView new];
    UILabel *label = [UILabel new];
    label.text = @"Blue";
    [query addSubview:label];
    [host addSubview:query];
    query.accessibilityIdentifier = @"Components.UI.AutocompleteRowSearch";
    [row.cell layoutSubviews];
    HARNESS_CHECK(!saveIn(host) && hairlineOf(row.cell) && !hairlineOf(row.cell).hidden);
    query.accessibilityIdentifier = @"Components.UI.RecentItemRowSearch";
    [row.cell layoutSubviews];
    HARNESS_CHECK(!saveIn(host) && hairlineOf(row.cell).hidden);
    [query removeFromSuperview];
    [row.cell layoutSubviews];
    next = saveIn(host);
    HARNESS_CHECK(next.isAccessibilityElement);
    [row.cell prepareForReuse];
    HARNESS_CHECK(!next.superview);
    for (NSString *kind in @[@"Components.UI.AutocompleteRowSearch", @"Components.UI.RecentItemRowSearch", @"Components.UI.ArtistRowSearch"]) {
        track.accessibilityIdentifier = kind;
        [row.cell layoutSubviews];
        HARNESS_CHECK(!saveIn(host));
    }
    track.accessibilityIdentifier = @"Components.UI.TrackRowSearch";
    row.cell.frame = CGRectMake(0, 0, 300, 160);
    [row.cell layoutSubviews];
    HARNESS_CHECK(!saveIn(host));
    row.cell.frame = kRow;
    page.list.accessibilityIdentifier = nil;
    [row.cell layoutSubviews];
    HARNESS_CHECK(!saveIn(host));
    NSLog(@"PASS track quick-add");
}

int main(void) { @autoreleasepool {
    [[UITraitCollection traitCollectionWithDisplayScale:3] performAsCurrentTraitCollection:^{ searchFilters(); }];
    if (!SGRedesignAvailable()) return 0;
    pending = [NSMutableArray new];
    spotifyFont = [UIFont systemFontOfSize:15];
    spotifyGray = [UIColor colorWithWhite:0.7 alpha:1];
    [[UITraitCollection traitCollectionWithDisplayScale:2] performAsCurrentTraitCollection:^{
        measuredResults(YES);
        measuredResults(NO);
    }];
    if (getenv("SEARCH_PLAIN") || getenv("SEARCH_NO_WASH")) return 0;
    [[UITraitCollection traitCollectionWithDisplayScale:2] performAsCurrentTraitCollection:^{
        measureRow();
        filteredTop();
        completion();
        saveTrack();
    }];
    SearchPage page = searchPage();
    _TtC18Search_FeatureImpl29TouchCancellingCollectionView *list = page.list;
    page.page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    UIImage *art = picture();

    // Typing: a suggestion over the top result. The suggestion stays a suggestion; the result below it is the top.
    UILabel *typed = nil;
    UICollectionViewCell *suggestion = suggestionCell(list, @"Taylor Swift", &typed);
    page.field.text = @"tay";
    ResultRow *album = resultRow(list, 0);
    list.suggestion = suggestion;
    list.first = album.cell;
    layOut(list, @[album]);
    [suggestion layoutSubviews];
    expectCard(album);
    album.cover.center = CGPointMake(150, 32);
    [album.cell layoutSubviews];
    album.cover.center = CGPointMake(40, 32);
    HARNESS_CHECK(CGRectEqualToRect(cardOf(album).frame, CGRectMake(8, 0, 284, 64)));
    UIColor *neutralCard = cardOf(album).backgroundColor;
    HARNESS_CHECK(suggestion.subviews.firstObject == suggestion.contentView);
    // The square cover takes the thumbnail radius, continuous, and clips to it.
    HARNESS_CHECK(album.cover.layer.cornerRadius == 6 && album.cover.layer.masksToBounds);
    HARNESS_CHECK([album.cover.layer.cornerCurve isEqual:kCACornerCurveContinuous]);
    expectLateCovers(list, art);
    expectCoverTeardown(list);

    // The suggestion: what matches the typing in SGRPrimary, the rest in SGRSecondary, the text and its font Spotify's.
    HARNESS_CHECK([typed.text isEqual:@"Taylor Swift"]);
    HARNESS_CHECK([inkAt(typed, 0) isEqual:SGRPrimary()] && [inkAt(typed, 2) isEqual:SGRPrimary()]);
    HARNESS_CHECK([inkAt(typed, 3) isEqual:SGRSecondary()] && [inkAt(typed, 11) isEqual:SGRSecondary()]);
    // A hairline from the text's leading edge to the trailing edge, at the foot of the row.
    CALayer *line = hairlineOf(suggestion);
    HARNESS_CHECK(line && !line.hidden);
    HARNESS_CHECK(CGRectGetMinX(line.frame) == 52 && CGRectGetMaxX(line.frame) == 300);
    HARNESS_CHECK(CGRectGetMaxY(line.frame) == 52 && line.frame.size.height <= 1);
    HARNESS_CHECK(CGColorEqualToColor(line.backgroundColor, SGRHairline().CGColor));
    page.field.text = @"zzz";
    [suggestion layoutSubviews];
    HARNESS_CHECK([inkAt(typed, 0) isEqual:SGRPrimary()] && [inkAt(typed, 11) isEqual:SGRPrimary()]);

    // The cover's color arrives: the card follows it and keeps SGRSecondary at AA.
    expected = art;
    album.cover.image = art;
    take()(fieldFrom(UIColor.yellowColor));
    expectCard(album);
    UIColor *yellowCard = cardOf(album).backgroundColor;
    // Never darker than it must be: one shade lighter loses the contrast.
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [yellowCard getRed:&r green:&g blue:&b alpha:&a];
    UIColor *lighter = [UIColor colorWithRed:MIN(1, r * 1.02) green:MIN(1, g * 1.02) blue:MIN(1, b * 1.02) alpha:1];
    HARNESS_CHECK(textContrastOn(SGRSecondary(), lighter) < 4.5);

    // Increase Contrast holds the card to AAA.
    mockIncreaseContrast = YES;
    layOut(list, @[album]);
    expectCard(album);
    mockIncreaseContrast = NO;
    layOut(list, @[album]);
    expectCard(album);

    // Spotify configures the title again: the bold face follows its new font.
    UIFont *bigger = [UIFont systemFontOfSize:17];
    album.title.font = bigger;
    [album.cell layoutSubviews];
    HARNESS_CHECK(isBold(album.title) && album.title.font.pointSize == 17);
    album.title.font = spotifyFont;
    [album.cell layoutSubviews];

    // Typing on: an artist takes the top without a reload. The album row loses the card and all it did; the
    // artist's circle stays a circle, on the image or on a holder of its size.
    ResultRow *artist = resultRow(list, 24);
    list.first = artist.cell;
    layOut(list, @[album, artist]);
    expectPlain(album);
    expectCard(artist);
    HARNESS_CHECK([cardOf(artist).backgroundColor isEqual:yellowCard]);
    HARNESS_CHECK(artist.cover.layer.cornerRadius == 24);
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(16, 8, 48, 48)];
    holder.layer.cornerRadius = 24;
    [artist.cover removeFromSuperview];
    artist.cover.frame = holder.bounds;
    artist.cover.layer.cornerRadius = 0;
    [holder addSubview:artist.cover];
    [artist.cell.contentView addSubview:holder];
    [artist.cell layoutSubviews];
    HARNESS_CHECK(artist.cover.layer.cornerRadius == 0 && holder.layer.cornerRadius == 24);
    expectCard(artist);

    // The top row recycled for another item: nothing of the card is left on it.
    [artist.cell prepareForReuse];
    expectPlain(artist);
    list.first = nil;
    [list layoutSubviews];
    expectPlain(artist);

    // Reuse and reconfiguration keep the surface until the next cover resolves.
    list.first = album.cell;
    layOut(list, @[album]);
    expectCard(album);
    list.visiblePaths = @[];
    [list reloadData];
    HARNESS_CHECK([cardOf(album).backgroundColor isEqual:yellowCard]);
    layOut(list, @[album]);
    [list reconfigureItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:1 inSection:0]]];
    HARNESS_CHECK([cardOf(album).backgroundColor isEqual:yellowCard]);
    album.cover.image = nil;
    layOut(list, @[album]);
    album.cover.image = nil;
    HARNESS_CHECK([cardOf(album).backgroundColor isEqual:yellowCard]);
    album.cover.image = art;
    HARNESS_CHECK([cardOf(album).backgroundColor isEqual:yellowCard]);
    expected = picture();
    album.cover.image = expected;
    HARNESS_CHECK([cardOf(album).backgroundColor isEqual:yellowCard]);
    take()(fieldFrom(UIColor.blueColor));
    expectCard(album);
    UIView *card = cardOf(album);
    CABasicAnimation *fade = (id)[card.layer animationForKey:@"backgroundColor"];
    HARNESS_CHECK(fade.duration == SGRCrossfade && fade.timingFunction);
    HARNESS_CHECK(CGColorEqualToColor((__bridge CGColorRef)fade.fromValue, yellowCard.CGColor));
    HARNESS_CHECK(![card.backgroundColor isEqual:yellowCard]);
    [list reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:1 inSection:0]]];
    [album.cell prepareForReuse];
    expectPlain(album);
    layOut(list, @[album]);
    HARNESS_CHECK([cardOf(album).layer animationForKey:@"backgroundColor"]);
    mockReduceMotion = YES;
    expected = art;
    album.cover.image = art;
    take()(fieldFrom(UIColor.yellowColor));
    HARNESS_CHECK([cardOf(album).backgroundColor isEqual:yellowCard] && ![cardOf(album).layer animationForKey:@"backgroundColor"]);
    mockReduceMotion = NO;
    list.visiblePaths = nil;
    expectCard(album);

    // The suggestion's cell reused for a result: no hairline, no ink of the suggestion's, and an un-elevated row.
    [typed.superview removeFromSuperview];
    ResultRow *plain = [ResultRow new];
    plain.cell = (_TtC12Element_List18CollectionViewCell *)suggestion;
    UILabel *plainTitle = [[UILabel alloc] initWithFrame:CGRectMake(76, 12, 200, 20)];
    plainTitle.text = @"Another";
    [suggestion.contentView addSubview:plainTitle];
    [suggestion layoutSubviews];
    HARNESS_CHECK(hairlineOf(suggestion).hidden);
    HARNESS_CHECK(!cardOf(plain));

    // A banner ahead of the results is not the top result: the row under it is.
    page.page.accessibilityIdentifier = nil;
    list.accessibilityIdentifier = @"search.results";
    list.suggestion = nil;
    UICollectionViewCell *banner = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 300, 180)];
    UIImageView *poster = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, 268, 148)];
    [banner.contentView addSubview:poster];
    [list addSubview:banner];
    list.banner = banner;
    [list reloadData];
    expected = album.cover.image = picture();
    layOut(list, @[album]);
    take()(fieldFrom(UIColor.redColor));
    [banner layoutSubviews];
    expectCard(album);
    HARNESS_CHECK(banner.subviews.firstObject == banner.contentView && poster.layer.cornerRadius == 0);

    // Typing replaces the shown result with one whose cover is already loaded, and that cover is taken away before
    // its color is read: the new top's card goes back to the neutral surface, neither keeping the last result's
    // color nor taking the dropped read's.
    page.page.accessibilityIdentifier = @"AutocompleteSERPViewController";
    list.accessibilityIdentifier = nil;
    list.banner = nil;
    UILabel *unused = nil;
    list.suggestion = suggestionCell(list, @"Bladee", &unused);
    [list reloadData];
    expected = album.cover.image = art;
    layOut(list, @[album]);
    take()(fieldFrom(UIColor.yellowColor));
    expectCard(album);
    HARNESS_CHECK(![cardOf(album).backgroundColor isEqual:neutralCard]);
    ResultRow *replacing = resultRow(list, 0);
    UIImage *otherArt = picture();
    replacing.cover.image = otherArt;
    [list reloadData];
    list.first = replacing.cell;
    expected = otherArt;
    layOut(list, @[album, replacing]);
    void (^held)(UIColor *) = take();
    expectPlain(album);
    expectCard(replacing);
    HARNESS_CHECK([cardOf(replacing).backgroundColor isEqual:yellowCard]);
    replacing.cover.image = nil;
    HARNESS_CHECK([cardOf(replacing).backgroundColor isEqual:neutralCard]);
    held(fieldFrom(UIColor.blueColor));
    layOut(list, @[replacing]);
    HARNESS_CHECK([cardOf(replacing).backgroundColor isEqual:neutralCard]);
    HARNESS_CHECK(!list.backgroundView);

    // Leaving the page takes the active top row's card with the wash, and gives its title and lines back.
    expectCard(replacing);
    [list reportWindow:NO];
    expectPlain(replacing);
    expectPlain(album);
    NSLog(@"PASS Search rows");
    return 0;
} }
