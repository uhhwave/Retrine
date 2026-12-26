#import "Core/SGCore.h"
#import "SGRWide.h"
#import "SGRHeaderInfo.h"
#import "SGRSideways.h"
#import "SGRPageTitle.h"
#import "SGRRestyle.h"
#import <objc/message.h>

static const CGFloat kWidePage = 700, kRoomyPage = 900;
static const CGFloat kSide = 20, kRoomySide = 40;
static const CGFloat kCover = 340, kLeastCover = 140, kLeastText = 280;
static const CGFloat kGap = 48, kRowInset = 16, kLeastSongs = 300;
static const CGFloat kAbove = 8, kBetween = 20;
static const CGFloat kCornerTop = 16, kCorner = 44;

SGRWideSides SGRWideSidesFor(CGSize page, UIEdgeInsets safe, CGRect fold) {
    CGFloat room = page.width - safe.left - safe.right;
    if (room < kWidePage || room <= page.height) return (SGRWideSides){0};
    if (fold.size.width > 0 && CGRectGetMinX(fold) - safe.left >= kLeastSongs && page.width - safe.right - CGRectGetMaxX(fold) >= kLeastSongs) {
        CGFloat half = CGRectGetMinX(fold) - safe.left, cover = MIN(kCover, half - 2 * kSide);
        return (SGRWideSides){CGRectGetMaxX(fold), safe.left + round((half - cover) / 2), cover};
    }
    CGFloat leading = safe.left + (room < kRoomyPage ? kSide : kRoomySide);
    return (SGRWideSides){leading + kCover + kGap - kRowInset, leading, kCover};
}

// The SDK used to build the tweak can predate reserved regions.
static CGRect foldIn(UIView *page) {
    SEL regions = NSSelectorFromString(@"reservedRegionsOfKind:options:");
    if (![page respondsToSelector:regions]) return CGRectZero;
    id kind = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"UIViewReservedRegionKind"), NSSelectorFromString(@"divisionRegionKind"));
    const NSUInteger includeInactive = 1;
    for (id region in ((NSArray *(*)(id, SEL, id, NSUInteger))objc_msgSend)(page, regions, kind, includeInactive)) {
        CGRect fold = [[region valueForKey:@"frame"] CGRectValue];
        if (fold.size.height <= fold.size.width) continue;
        if (SGRRightToLeft(page)) fold.origin.x = page.bounds.size.width - CGRectGetMaxX(fold);
        return fold;
    }
    return CGRectZero;
}

static SGRWideSides sidesOf(UIView *page) {
    CGSize size = page.bounds.size;
    if (size.width < kWidePage || size.width <= size.height || SGRSideways(page)) return (SGRWideSides){0};
    UIEdgeInsets safe = page.safeAreaInsets;
    if (SGRRightToLeft(page)) safe = UIEdgeInsetsMake(safe.top, safe.right, safe.bottom, safe.left);
    return SGRWideSidesFor(size, safe, foldIn(page));
}

static BOOL barAtSide(UIView *page) {
    UIEdgeInsets side = SGRSideInsets(page);
    return fabs(side.left - side.right) >= 1;
}

static CGFloat coverTop(UIView *page) {
    return (barAtSide(page) ? kCornerTop : page.safeAreaInsets.top) + kAbove;
}

static CGFloat songsTop(UIView *page) {
    return barAtSide(page) ? kCornerTop + kCorner + 4 : coverTop(page);
}

static char kOneColumnKey;

BOOL SGRIsWide(UIView *page) {
    if (!page || objc_getAssociatedObject(page, &kOneColumnKey)) return NO;
    return page.window ? sidesOf(page).pane > 0 : [SGRWidePane on:page] != nil;
}

static NSLayoutConstraint *leadingOf(UIView *view) {
    static char kLeadingKey;
    NSLayoutConstraint *leading = objc_getAssociatedObject(view, &kLeadingKey);
    if (leading.active) return leading;
    for (NSLayoutConstraint *c in view.superview.constraints) {
        if (c.firstItem == view && c.firstAttribute == NSLayoutAttributeLeading && c.secondItem == view.superview) {
            objc_setAssociatedObject(view, &kLeadingKey, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return c;
        }
    }
    return nil;
}

@implementation SGRWidePane {
    __weak UIPanGestureRecognizer *_drag;
    __weak UIView *_dragged;
    NSMapTable<NSLayoutConstraint *, NSNumber *> *_constants;
    NSArray<NSLayoutConstraint *> *_songs;
    UIView *_noTitle, *_titleBefore;
    CGFloat _songsTop;
}

+ (instancetype)on:(UIView *)page {
    return objc_getAssociatedObject(page, SGRWidePaneKey());
}

+ (instancetype)fit:(UIView *)page songs:(NSArray<UIView *> *)songs list:(UIScrollView *)list {
    SGRWidePane *pane = [self on:page];
    if (!page.window) return pane;
    if (!SGRIsWide(page)) {
        [pane leave:page];
        return nil;
    }
    NSMutableArray<NSLayoutConstraint *> *edges = [NSMutableArray array];
    for (UIView *view in songs) {
        NSLayoutConstraint *edge = leadingOf(view);
        if (edge) [edges addObject:edge];
        else if (view == songs.firstObject) {
            SGLog(@"redesign: %@ is not pinned to its page's leading edge; the page keeps one column", view.accessibilityIdentifier);
            objc_setAssociatedObject(page, &kOneColumnKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [pane leave:page];
            return nil;
        }
    }
    if (!edges.count) return pane;
    if (!pane) {
        pane = [SGRWidePane new];
        objc_setAssociatedObject(page, SGRWidePaneKey(), pane, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [page addSubview:pane];
    }
    pane->_songs = edges;
    UIPanGestureRecognizer *drag = list.panGestureRecognizer;
    if (drag && drag.view != page) {
        if (pane->_drag.view == page) [pane->_dragged addGestureRecognizer:pane->_drag];
        pane->_drag = drag;
        pane->_dragged = drag.view;
        [page addGestureRecognizer:drag];
    }
    UINavigationItem *item = SGRNavigationPage(page).navigationItem;
    if (item && item.titleView != pane->_noTitle) {
        pane->_titleBefore = item.titleView;
        item.titleView = pane->_noTitle;
    }
    return pane;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _constants = [NSMapTable weakToStrongObjectsMapTable];
        _noTitle = [UIView new];
    }
    return self;
}

- (void)set:(NSLayoutConstraint *)constraint to:(CGFloat)constant {
    if (!constraint) return;
    if (![_constants objectForKey:constraint]) [_constants setObject:@(constraint.constant) forKey:constraint];
    if (constraint.constant != constant) constraint.constant = constant;
}

- (void)leave:(UIView *)page {
    for (NSLayoutConstraint *constraint in _constants) constraint.constant = [_constants objectForKey:constraint].doubleValue;
    if (_drag.view == page) [_dragged addGestureRecognizer:_drag];
    UINavigationItem *item = SGRNavigationPage(page).navigationItem;
    if (item.titleView == _noTitle) item.titleView = _titleBefore;
    objc_setAssociatedObject(page, SGRWidePaneKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self removeFromSuperview];
}

- (void)layOut:(SGRHeaderInfo *)info {
    UIView *page = self.superview;
    if (!page.window) return;
    SGRWideSides sides = sidesOf(page);
    CGSize size = page.bounds.size;
    CGFloat top = coverTop(page), room = size.height - page.safeAreaInsets.bottom - top;
    CGFloat side = sides.cover, width, text;
    // Narrowing the text can wrap a line; take that height back out of the cover.
    do {
        width = MIN(sides.cover, MAX(kLeastText, side));
        text = [info contentHeightForWidth:width] + SGRHeaderInfoBottom;
        side = MAX(kLeastCover, MIN(side, floor(room - kBetween - text)));
    } while (width > MAX(kLeastText, side));
    _width = foldIn(page).size.width > 0 ? sides.pane : sides.pane - (sides.cover - width);
    _songsTop = songsTop(page);
    BOOL rtl = SGRRightToLeft(page);
    CGRect frame = CGRectMake(rtl ? size.width - _width : 0, 0, _width, size.height);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    CGRect words = CGRectMake(rtl ? _width - sides.leading - width : sides.leading, top + side + kBetween, width, text);
    if (!CGRectEqualToRect(info.frame, words)) info.frame = words;
    _cover = CGRectMake(rtl ? _width - sides.leading - side : sides.leading, top, side, side);
    for (NSLayoutConstraint *edge in _songs) [self set:edge to:_width];
}

CGFloat SGRWideSongsTop(UIView *page) {
    SGRWidePane *pane = [SGRWidePane on:page];
    return page.window || !pane ? songsTop(page) : pane->_songsTop;
}
@end
