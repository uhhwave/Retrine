// What SearchResultColor.x is built against in the results harnesses (result-color.m, result-rows.m): the Kit's tokens
// at the values SGRTokens.h states (the card's lift is this harness's own, steeper than the Kit's, so the card's
// contrast hold has work to do), a palette that answers when the test says, and the Search page's classes by
// Spotify's names, laid out as a container page holding the header controller's view and the results page.
#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Search/Search.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Shared/ArtistProfile/SGArtistFollow.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlace.h"
NSNotificationName const SGAppBackgroundChanged = @"SGAppBackgroundChanged";
static SGBackgroundMode backgroundMode;
SGBackgroundMode SGBackgroundEffectiveMode(void) { return backgroundMode; }
SGRThemePalette *SGRThemeForPage(NSString *page) { return nil; }
UIColor *SGRFlatControlFill(void) { return [UIColor colorWithWhite:0.18 alpha:1]; }
static BOOL mockReduceTransparency;
BOOL SGRReduceTransparency(void) { return mockReduceTransparency; }
SGRThemePalette *(*SGRThemeForView)(UIView *);
void (*SGRThemeStyle)(UIView *, UIColor *, UIColor *);

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGEnabled(NSString *key) {
    if ([key isEqual:SGRKeySearchResultColor]) return !getenv("SEARCH_NO_WASH");
    return !getenv("SEARCH_PLAIN");
}
BOOL SGLogFirst(NSMutableSet<NSString *> *__strong *logged, NSString *key) { return NO; }
void SGRHoldContent(UICollectionViewCell *cell, CGRect frame) {
    cell.contentView.autoresizingMask &= ~UIViewAutoresizingFlexibleHeight;
    cell.contentView.frame = frame;
}
void SGRReleaseContent(UICollectionViewCell *cell, UIViewAutoresizing resizing) {
    cell.contentView.autoresizingMask = resizing;
    cell.contentView.frame = cell.bounds;
}
void SGRRestoreCell(UICollectionViewCell *cell, const void *key) {
    objc_setAssociatedObject(cell, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRReleaseContent(cell, UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight);
    cell.contentView.hidden = cell.clipsToBounds = NO;
}
const CGFloat SGRSideMargin = 16;
const CGFloat SGRHeaderColumn = 672;
UIColor *SGRTertiary(void) { return [UIColor colorWithWhite:1 alpha:0.4]; }
UIColor *SGRSolidGlassFill(void) { return UIColor.darkGrayColor; }
BOOL SGRAppTurns(void) { return NO; }
BOOL SGRSideways(UIView *view) { return NO; }
NSString *SGL(NSString *key, NSString *english) { return english; }
const CGFloat SGRGlassCircleSize = 44;
const CGFloat SGRGrid = 8;

static BOOL mockIncreaseContrast, mockReduceMotion;
const NSTimeInterval SGRCrossfade = 0.35;
const CGFloat SGRRadiusThumb = 6, SGRRadiusCard = 16;
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
const CGFloat SGRActionHeight = 44, SGRRadiusHeaderCover = 10;
void SGRPlainCheckOnGlass(UIButton *button, BOOL on) {}
UIView *SGRGlassInside(UIView *control, const void *key, CGFloat side) {
    UIView *glass = objc_getAssociatedObject(control, key);
    if (!glass) {
        glass = [[UIView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
        objc_setAssociatedObject(control, key, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [control insertSubview:glass atIndex:0];
    }
    return glass;
}
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
SPTPlayerState *SGPlayerState(void) { return nil; }
id SGPlayer(void) { return nil; }
BOOL SGPlayContext(NSString *context) { return NO; }
BOOL SGArtistFollowing(UIView *owner, NSString *identity, BOOL *following, dispatch_block_t changed) { return NO; }
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSString.class] ? uri : [uri isKindOfClass:NSURL.class] ? [(NSURL *)uri absoluteString] : nil; }
@implementation SGRMirrorButton {
    __weak UIView *_source;
}
- (UIView *)source { return _source; }
- (void)setFlat:(BOOL)flat {}
- (void)refreshSymbolTint {}
- (void)showSymbol:(NSString *)symbol label:(NSString *)label action:(dispatch_block_t)action {}
- (void)feedFrom:(UIView *)source { _source = source; }
@end
UIColor *SGRSecondary(void) { return [UIColor colorWithWhite:1 alpha:mockIncreaseContrast ? 0.80 : 0.65]; }
UIColor *SGRHairline(void) { return [UIColor colorWithWhite:1 alpha:mockIncreaseContrast ? 0.20 : 0.12]; }
UIColor *SGRNeutralField(void) { return [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1]; }
UIColor *SGRElevated(UIColor *field) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [field getRed:&r green:&g blue:&b alpha:&a];
    return [UIColor colorWithRed:r + (1 - r) * 0.4 green:g + (1 - g) * 0.4 blue:b + (1 - b) * 0.4 alpha:1];
}
BOOL SGRIncreaseContrast(void) { return mockIncreaseContrast; }
BOOL SGRReduceMotion(void) { return mockReduceMotion; }

@interface Cover : UIImageView
@property(nonatomic, copy) void (^changed)(UIImageView *);
- (void)reportAttachment;
@end
@implementation Cover {
    BOOL _reportingAttachment;
}
- (UIWindow *)window { return _reportingAttachment ? (UIWindow *)(id)self : super.window; }
- (void)reportAttachment {
    // The command-line harness supplies the window arrival without creating a Catalyst scene.
    _reportingAttachment = YES;
    [self didMoveToWindow];
    _reportingAttachment = NO;
}
- (void)setImage:(UIImage *)image { [super setImage:image]; if (_changed) _changed(self); }
@end
BOOL SGRObserveImageForKey(UIImageView *view, const void *key, void (^changed)(UIImageView *)) {
    if ([view isKindOfClass:Cover.class]) ((Cover *)view).changed = changed;
    return YES;
}

static NSMutableArray<void (^)(UIColor *)> *pending;
static UIImage *expected;
@interface Palette : SGRPalette
@property(nonatomic, strong) UIColor *fieldColor;
@end
@implementation Palette
@synthesize fieldColor;
@end
@implementation SGRPalette
@dynamic fieldColor, backdrop, flowColors;
+ (void)paletteForImage:(UIImage *)image request:(SGRPaletteRequest)request completion:(void (^)(SGRPalette *))completion {
    HARNESS_CHECK(image == expected);
    expected = nil;
    [pending addObject:^(UIColor *color) {
        Palette *palette = [Palette new];
        palette.fieldColor = color;
        completion(palette);
    }];
}
+ (void)tintForImage:(UIImage *)image surface:(UIColor *)surface strong:(BOOL)strong completion:(void (^)(UIColor *))completion {
    HARNESS_FAIL(@"the results read no tint");
}
@end

static void (^take(void))(UIColor *) {
    HARNESS_CHECK(pending.count == 1);
    void (^completion)(UIColor *) = pending.firstObject;
    [pending removeAllObjects];
    return completion;
}

static UIImage *picture(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 2;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48, 48) format:format] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [c fillRect:CGRectMake(0, 0, 48, 48)];
    }];
}

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    return [attributes copy];
}
@end
@interface _TtC18Search_FeatureImpl20HeaderViewController : UIViewController @end
@implementation _TtC18Search_FeatureImpl20HeaderViewController @end
@interface _TtCO22Reprise_LiquidGlassKit11LiquidGlass12GradientView : UIView @end
@implementation _TtCO22Reprise_LiquidGlassKit11LiquidGlass12GradientView @end

// Section 0 is `first` alone, or `suggestion` then `first`, or with `banner` ahead of both; split, the suggestion is
// a section of its own.
@interface _TtC18Search_FeatureImpl29TouchCancellingCollectionView : UICollectionView
@property(nonatomic) BOOL empty;
@property(nonatomic, copy) NSArray<NSIndexPath *> *visiblePaths;
@property(nonatomic) BOOL suggestionsOnly;
@property(nonatomic) BOOL splitSections;
@property(nonatomic) BOOL emptyFirstSection;
@property(nonatomic, strong) UICollectionViewCell *banner;
@property(nonatomic) BOOL bannerUnmaterialized;
@property(nonatomic, strong) UICollectionViewCell *first;
@property(nonatomic, strong) UICollectionViewCell *suggestion;
// How often the list was asked how many sections or items it has.
@property(nonatomic) NSUInteger countQueries;
@property(nonatomic) NSUInteger visibleQueries;
- (void)reportWindow:(BOOL)attached;
@end
@implementation _TtC18Search_FeatureImpl29TouchCancellingCollectionView {
    BOOL _attached;
}
- (void)layoutSubviews {}
- (NSArray<UICollectionViewCell *> *)visibleCells { return _first ? @[_first] : @[]; }
- (void)didMoveToWindow {}
- (void)reloadData {}
- (void)reloadItemsAtIndexPaths:(NSArray *)paths {}
- (void)reconfigureItemsAtIndexPaths:(NSArray *)paths {}
- (void)insertItemsAtIndexPaths:(NSArray *)paths {}
- (void)deleteItemsAtIndexPaths:(NSArray *)paths {}
- (void)moveItemAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {}
- (void)reloadSections:(NSIndexSet *)sections {}
- (void)insertSections:(NSIndexSet *)sections {}
- (void)deleteSections:(NSIndexSet *)sections {}
- (void)moveSection:(NSInteger)from toSection:(NSInteger)to {}
- (NSArray *)indexPathsForVisibleItems { _visibleQueries++; return _visiblePaths ?: @[]; }
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell {
    for (NSIndexPath *path in _visiblePaths) if ([self cellForItemAtIndexPath:path] == cell) return path;
    return nil;
}
- (UIWindow *)window { return _attached || _visiblePaths ? (UIWindow *)(id)self : super.window; }
- (void)reportWindow:(BOOL)attached {
    _attached = attached;
    [self didMoveToWindow];
    _attached = NO;
}
- (NSInteger)numberOfSections {
    _countQueries++;
    return _splitSections ? 2 : 1;
}
- (NSInteger)numberOfItemsInSection:(NSInteger)s {
    _countQueries++;
    if (_empty || (!s && _emptyFirstSection)) return 0;
    return _splitSections && (!s || _suggestionsOnly) ? 1 : 10;
}
- (UICollectionViewCell *)cellForItemAtIndexPath:(NSIndexPath *)path {
    if (_splitSections) return !path.section || _suggestionsOnly ? _suggestion : path.item == 0 ? _first : nil;
    if (_bannerUnmaterialized && path.item == 0) return nil;
    NSMutableArray<UICollectionViewCell *> *order = [NSMutableArray array];
    for (UICollectionViewCell *cell in @[_banner ?: NSNull.null, _suggestion ?: NSNull.null, _first ?: NSNull.null])
        if ((id)cell != NSNull.null) [order addObject:cell];
    if (!_first) [order addObject:(id)NSNull.null];
    id cell = path.item < (NSInteger)order.count ? order[path.item] : nil;
    return cell == NSNull.null ? nil : cell;
}
@end

// The search page: the container's view (the root, 300x800) holds the header controller's view 120pt tall with
// Spotify's scrim and its field in it, and 40pt under it the results page around the list, which starts 160pt down.
typedef struct {
    UIView *root;
    UIViewController *container;
    UIView *header;
    UIView *scrim;
    UITextView *field;
    UIView *page;
    _TtC18Search_FeatureImpl29TouchCancellingCollectionView *list;
} SearchPage;

static const CGFloat kPageWidth = 300, kPageHeight = 800, kHeaderHeight = 120, kListTop = 160;

static SearchPage searchPage(void) {
    SearchPage page;
    page.container = [UIViewController new];
    page.root = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kPageWidth, kPageHeight)];
    page.container.view = page.root;
    _TtC18Search_FeatureImpl20HeaderViewController *header = [_TtC18Search_FeatureImpl20HeaderViewController new];
    [page.container addChildViewController:header];
    page.header = header.view;
    page.header.frame = CGRectMake(0, 0, kPageWidth, kHeaderHeight);
    [page.root addSubview:page.header];
    UIView *wrapper = [[UIView alloc] initWithFrame:page.header.bounds];
    page.scrim = [[_TtCO22Reprise_LiquidGlassKit11LiquidGlass12GradientView alloc] initWithFrame:wrapper.bounds];
    [wrapper addSubview:page.scrim];
    [page.header addSubview:wrapper];
    page.field = [UITextView new];
    page.field.accessibilityIdentifier = @"SearchBarSearch.TextField";
    [page.header addSubview:page.field];
    [header didMoveToParentViewController:page.container];
    page.page = [[UIView alloc] initWithFrame:CGRectMake(0, kListTop, kPageWidth, kPageHeight - kListTop)];
    [page.root addSubview:page.page];
    page.list = [[_TtC18Search_FeatureImpl29TouchCancellingCollectionView alloc] initWithFrame:page.page.bounds
                                                                         collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page.page addSubview:page.list];
    return page;
}

// WCAG 2's relative luminance and contrast, for colors over black.
static CGFloat channel(CGFloat c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }
static CGFloat luminanceOf(UIColor *color, UIColor *under) {
    CGFloat r = 0, g = 0, b = 0, a = 0, ur = 0, ug = 0, ub = 0, ua = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    [under getRed:&ur green:&ug blue:&ub alpha:&ua];
    return 0.2126 * channel(r * a + ur * (1 - a)) + 0.7152 * channel(g * a + ug * (1 - a)) + 0.0722 * channel(b * a + ub * (1 - a));
}
static CGFloat contrastOf(CGFloat a, CGFloat b) { return (MAX(a, b) + 0.05) / (MIN(a, b) + 0.05); }
// The contrast of `text` over the opaque `surface`.
static CGFloat textContrastOn(UIColor *text, UIColor *surface) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [surface getRed:&r green:&g blue:&b alpha:&a];
    HARNESS_CHECK(a == 1);
    CGFloat tr = 0, tg = 0, tb = 0, ta = 0;
    [text getRed:&tr green:&tg blue:&tb alpha:&ta];
    UIColor *ink = [UIColor colorWithRed:tr * ta + r * (1 - ta) green:tg * ta + g * (1 - ta) blue:tb * ta + b * (1 - ta) alpha:1];
    return contrastOf(luminanceOf(ink, UIColor.blackColor), luminanceOf(surface, UIColor.blackColor));
}
// A field color as SGRPalette.h promises one: the hue of `artwork` at saturation at most 0.55 and luminance 0.07.
static UIColor *fieldFrom(UIColor *artwork) {
    CGFloat h = 0, s = 0, v = 0, a = 0;
    [artwork getHue:&h saturation:&s brightness:&v alpha:&a];
    s = MIN(s, 0.55);
    CGFloat dark = 0, light = 1;
    for (int i = 0; i < 40; i++) {
        CGFloat mid = (dark + light) / 2;
        if (luminanceOf([UIColor colorWithHue:h saturation:s brightness:mid alpha:1], UIColor.blackColor) <= 0.07) dark = mid;
        else light = mid;
    }
    return [UIColor colorWithHue:h saturation:s brightness:dark alpha:1];
}
