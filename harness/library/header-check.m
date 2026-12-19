#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Library/Library.h"
#import "Redesigned/Search/Search.h"

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return YES; }
BOOL SGMotionAppleMusicOn(void) { return YES; }
NSString *const SGRSearchListIdentifier = @"BrowsePage.ContentScrollView";
void SGRSearchCloseGap(UICollectionView *list) {}

@interface Page : UIView
@property UIEdgeInsets exclusions;
@end
@implementation Page
- (UIEdgeInsets)safeAreaInsets { return self.exclusions; }
@end

@interface _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView : Page @end
@implementation _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView @end
@interface _TtC28YourLibrary_YourLibraryXImpl21YourLibraryHeaderView : UIView @end
@implementation _TtC28YourLibrary_YourLibraryXImpl21YourLibraryHeaderView @end
@interface _TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView : UIView @end
@implementation _TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView @end
@interface _TtC22YourLibrary_FolderImpl10FolderView : Page @end
@implementation _TtC22YourLibrary_FolderImpl10FolderView @end
@interface _TtC22YourLibrary_FolderImpl16FolderHeaderView : UIView @end
@implementation _TtC22YourLibrary_FolderImpl16FolderHeaderView @end
@interface _TtC21Browse_BrowsePageImpl24BrowsePageViewController : UIViewController @end
@implementation _TtC21Browse_BrowsePageImpl24BrowsePageViewController @end

@interface BrowseRow : UIStackView
@property CGRect settledFrame;
@end
@implementation BrowseRow
- (void)layoutSubviews {
    self.frame = self.settledFrame;
    [super layoutSubviews];
}
@end

static UIView *button(UIView *row, NSString *name, CGFloat x) {
    UIView *view = [[UIControl alloc] initWithFrame:CGRectMake(x, 0, 48, 48)];
    view.accessibilityIdentifier = name;
    [row addSubview:view];
    return view;
}

static UIView *largeTitle(UIView *header) {
    for (UIView *view in header.subviews)
        if (view.accessibilityTraits & UIAccessibilityTraitHeader) return view;
    HARNESS_FAIL(@"no large title on %@", header);
}

static CGRect pill(UIView *row, UIView *page) {
    UIView *pane = SGFirstView(row, ^BOOL(UIView *view) { return SGRIsGlassShape(view) && !view.hidden; });
    HARNESS_CHECK(pane && SGShownUnder(pane, row));
    return [pane convertRect:pane.bounds toView:page];
}

static void expectRow(Page *page, NSArray<UIView *> *items, BOOL rtl) {
    CGFloat left = page.exclusions.left, right = 390 - page.exclusions.right;
    for (UIView *view in items) {
        CGRect frame = [view convertRect:view.bounds toView:page];
        if (CGRectIsEmpty(frame) || CGRectGetMinX(frame) < left || CGRectGetMaxX(frame) > right)
            HARNESS_FAIL(@"%@ at %@ outside free span %.1f..%.1f", view, NSStringFromCGRect(frame), left, right);
        if (rtl) right = CGRectGetMinX(frame);
        else left = CGRectGetMaxX(frame);
    }
}

static void expectLibrary(Page *page, UIView *header, NSArray<UIView *> *buttons, BOOL rtl) {
    UIView *title = largeTitle(header);
    NSMutableArray *ordered = [NSMutableArray arrayWithObject:title];
    if (SGRLibraryCompact()) [ordered addObject:SGRLibraryMenuButton(header)];
    [ordered addObjectsFromArray:buttons];
    expectRow(page, ordered, rtl);
    UIView *first = buttons.firstObject, *last = buttons.lastObject;
    CGRect glass = pill(first.superview, page);
    CGRect ends = CGRectUnion([first convertRect:first.bounds toView:page], [last convertRect:last.bounds toView:page]);
    HARNESS_CHECK(CGRectEqualToRect(glass, CGRectInset(ends, 2, 2)));
    HARNESS_CHECK((rtl ? CGRectGetMinX(ends) - page.exclusions.left : 390 - page.exclusions.right - CGRectGetMaxX(ends)) == 8);
    HARNESS_CHECK((rtl ? 390 - page.exclusions.right - CGRectGetMaxX(title.frame) : CGRectGetMinX(title.frame) - page.exclusions.left) == 16);
}

static void library(UIEdgeInsets insets, BOOL rtl) {
    Page *page = [[_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.exclusions = insets;
    UIView *header = [[_TtC28YourLibrary_YourLibraryXImpl21YourLibraryHeaderView alloc] initWithFrame:CGRectMake(0, 0, 390, 142)];
    header.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    [page addSubview:header];
    header.traitOverrides.displayScale = 2;
    UIView *filters = [[_TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView alloc]
        initWithFrame:CGRectMake(0, 95, 390, 47)];
    [header addSubview:filters];
    UIButton *category = [[UIButton alloc] initWithFrame:CGRectMake(rtl ? 278 : 16, 4, 96, 38)];
    category.accessibilityLabel = @"Albums";
    [filters addSubview:category];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(8, 47, 378, 48)];
    row.semanticContentAttribute = rtl ? UISemanticContentAttributeForceLeftToRight : UISemanticContentAttributeForceRightToLeft;
    [header addSubview:row];
    UIView *face = button(row, @"Components.UI.SideDrawerButton", 0);
    UIView *recents = button(row, @"YourLibraryHeader.recents", 230);
    recents.hidden = YES;
    UIView *download = button(row, @"YourLibraryHeader.downloadCenter", 242);
    download.frame = CGRectMake(242, 4, 40, 40);
    UIView *search = button(row, @"YourLibraryHeader.search", 282);
    UIView *plus = button(row, @"YourLibraryHeader.plus", 330);
    NSArray *three = @[search, plus, face], *four = @[recents, search, plus, face];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    expectLibrary(page, header, @[download, search, plus, face], rtl);
    CALayer *band = nil;
    for (CALayer *layer in header.layer.sublayers)
        if (layer.zPosition < 0 && layer.sublayers.count) band = layer;
    HARNESS_CHECK(band && CGRectEqualToRect(band.sublayers.lastObject.frame, CGRectMake(16, 141.5, 358, 0.5)));
    CGPoint tap = [filters convertPoint:category.center toView:header];
    HARNESS_CHECK([header hitTest:tap withEvent:nil] == category && [category.accessibilityLabel isEqual:@"Albums"]);
    filters.hidden = YES;
    [page layoutSubviews];
    HARNESS_CHECK(band.hidden);
    filters.hidden = NO;
    [page layoutSubviews];
    HARNESS_CHECK(!band.hidden);
    if (SGRLibraryCompact()) {
        UICollectionView *chips = [[UICollectionView alloc] initWithFrame:filters.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
        chips.accessibilityIdentifier = @"Layout.CollectionView";
        [filters insertSubview:chips atIndex:0];
        button(page, @"YourLibraryContent.sort", 0);
        button(page, @"YourLibraryContent.gridToggle", 120);
        [page layoutSubviews];
        HARNESS_CHECK(band.hidden && filters.accessibilityElementsHidden && [header hitTest:tap withEvent:nil] != category);
        [chips removeFromSuperview];
        [page layoutSubviews];
        HARNESS_CHECK(!band.hidden && !filters.accessibilityElementsHidden && [header hitTest:tap withEvent:nil] == category);
        face.bounds = CGRectMake(0, 0, 48, 40);
        [row layoutIfNeeded];
        CGRect menu = SGRLibraryMenuButton(header).frame;
        HARNESS_CHECK(menu.size.height == 48 && CGRectGetMidY(menu) == CGRectGetMidY(row.frame));
        face.bounds = CGRectMake(0, 0, 48, 48);
    }
    recents.hidden = NO;
    [row layoutIfNeeded];
    expectLibrary(page, header, @[recents, download, search, plus, face], rtl);
    download.hidden = YES;
    [row layoutIfNeeded];
    expectLibrary(page, header, four, rtl);
    recents.bounds = CGRectZero;
    [row layoutIfNeeded];
    expectLibrary(page, header, three, rtl);
    recents.bounds = CGRectMake(0, 0, 40, 48);
    recents.center = search.center;
    [row layoutIfNeeded];
    expectLibrary(page, header, four, rtl);
    recents.alpha = 0;
    [row layoutIfNeeded];
    expectLibrary(page, header, three, rtl);
    recents.alpha = 1;
    [row layoutIfNeeded];
    expectLibrary(page, header, four, rtl);
    row.transform = CGAffineTransformMakeScale(-1, 1);
    search.transform = CGAffineTransformMakeScale(1.25, 1);
    [row setNeedsLayout];
    [row layoutIfNeeded];
    expectLibrary(page, header, four, rtl);
    HARNESS_CHECK([search convertRect:search.bounds toView:page].size.width == 60);
    recents.hidden = YES;
    UIView *replacement = button(row, @"YourLibraryHeader.recents", 230);
    [row layoutIfNeeded];
    expectLibrary(page, header, @[replacement, search, plus, face], rtl);
}

static void retiredControl(void) {
    CALayer *layer;
    __weak UIView *retired;
    @autoreleasepool {
        Page *page = [[_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
        UIView *header = [[_TtC28YourLibrary_YourLibraryXImpl21YourLibraryHeaderView alloc] initWithFrame:CGRectMake(0, 0, 390, 142)];
        [page addSubview:header];
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(8, 47, 378, 48)];
        [header addSubview:row];
        UIView *search = button(row, @"YourLibraryHeader.search", 282);
        [page setNeedsLayout];
        [page layoutIfNeeded];
        HARNESS_CHECK(CGRectGetMaxX(SGFrameIn(search, header)) == 382);
        layer = search.layer;
        retired = search;
        [search removeFromSuperview];
    }
    HARNESS_CHECK(!retired);
    layer.hidden = YES;
    layer.bounds = CGRectZero;
}

static void folder(UIEdgeInsets insets, BOOL rtl) {
    Page *page = [[_TtC22YourLibrary_FolderImpl10FolderView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.exclusions = insets;
    UIView *header = [[_TtC22YourLibrary_FolderImpl16FolderHeaderView alloc] initWithFrame:CGRectMake(0, 0, 390, 142)];
    header.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    [page addSubview:header];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 47, 390, 48)];
    [header addSubview:row];
    UIView *back = button(row, @"YourLibraryFolderHeader.back", rtl ? 334 : 8);
    UIView *more = button(row, @"YourLibraryFolderHeader.contextMenu", 240);
    UIView *plus = button(row, @"YourLibraryFolderHeader.plus", 288);
    UIView *play = button(row, @"YourLibraryFolderHeader.play", 336);
    [page setNeedsLayout];
    [page layoutIfNeeded];
    expectRow(page, @[back, largeTitle(header), more, plus, play], rtl);
    HARNESS_CHECK(CGRectEqualToRect(pill(row, page), CGRectInset(CGRectUnion(SGFrameIn(more, page), SGFrameIn(plus, page)), 2, 2)));
    HARNESS_CHECK((rtl ? CGRectGetMinX(play.frame) - insets.left : 390 - insets.right - CGRectGetMaxX(play.frame)) == 8);
}

static void browse(UIEdgeInsets insets, BOOL rtl, BOOL flush) {
    UIViewController *controller = [_TtC21Browse_BrowsePageImpl24BrowsePageViewController new];
    Page *page = [[Page alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    controller.view = page;
    page.exclusions = insets;
    page.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:page.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.accessibilityIdentifier = SGRSearchListIdentifier;
    [page addSubview:list];
    UIView *face = [UIView new], *camera = [UIView new];
    face.accessibilityIdentifier = @"Components.UI.SideDrawerButton";
    camera.accessibilityIdentifier = @"SearchToolBar.AccessoryItem.ScannablesButton";
    [face.widthAnchor constraintEqualToConstant:32].active = YES;
    [camera.widthAnchor constraintEqualToConstant:40].active = YES;
    BrowseRow *row = [[BrowseRow alloc] initWithArrangedSubviews:@[face, [UIView new], camera]];
    row.settledFrame = CGRectMake(16, 47, 358, 48);
    if (flush) {
        UIView *toolbar = [[UIView alloc] initWithFrame:UIEdgeInsetsInsetRect(page.bounds, insets)];
        toolbar.semanticContentAttribute = page.semanticContentAttribute;
        [page addSubview:toolbar];
        row.settledFrame = CGRectMake(0, 47, toolbar.bounds.size.width, 48);
        [toolbar addSubview:row];
    } else [page addSubview:row];
    row.frame = CGRectMake(96, 47, 198, 48);
    row.accessibilityIdentifier = @"SearchToolBar.Header";
    [controller viewDidLayoutSubviews];
    UIView *title = largeTitle(row);
    if (UIEdgeInsetsEqualToEdgeInsets(insets, UIEdgeInsetsZero)) {
        HARNESS_CHECK(face.frame.origin.x == 326 && title.frame.origin.x == 0 && title.frame.size.width == (camera.alpha ? 270 : 318));
        rtl = NO;
    }
    CGRect avatar = SGFrameIn(face, page);
    CGFloat clearance = rtl ? CGRectGetMinX(avatar) - insets.left : 390 - insets.right - CGRectGetMaxX(avatar);
    HARNESS_CHECK(clearance == 16);
    if (SGHidden(SGRKeySearchSpotifyCodes)) {
        expectRow(page, @[title, camera, face], rtl);
        CGRect glass = pill(row, page);
        HARNESS_CHECK(CGRectGetMinX(glass) >= insets.left + 12 && CGRectGetMaxX(glass) <= 390 - insets.right - 12);
        HARNESS_CHECK(CGRectContainsRect(glass, CGRectInset(SGFrameIn(camera, page), 0, 2)));
        HARNESS_CHECK(CGRectContainsRect(glass, CGRectInset(SGFrameIn(face, page), 0, 2)));
    } else expectRow(page, @[title, face], rtl);
}

static void corners(BOOL rtl) {
    Page *page = [[Page alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    static char moreKey, downloadKey;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 390, 44)];
    [page addSubview:title];
    UIButton *source = [UIButton new];
    [page addSubview:source];
    for (NSNumber *edge in @[@59, @-59, @0]) {
        CGFloat left = MAX(0, -edge.doubleValue), right = 390 - MAX(0, edge.doubleValue);
        page.exclusions = UIEdgeInsetsMake(0, left, 0, 390 - right);
        UIView *more = SGRPinnedMore(page, &moreKey, source);
        UIView *download = SGRPinnedDownload(page, &downloadKey, source);
        SGRLayoutPinnedTitle(page, title, title);
        expectRow(page, @[title, download, more], rtl);
        HARNESS_CHECK(more.frame.origin.x == (rtl ? left + 16 : right - 60));
        HARNESS_CHECK((rtl ? CGRectGetMinX(download.frame) - CGRectGetMaxX(more.frame) :
                              CGRectGetMinX(more.frame) - CGRectGetMaxX(download.frame)) == 0);
    }
}

int main(void) {
    @autoreleasepool {
        retiredControl();
        for (NSNumber *direction in @[@NO, @YES]) {
            BOOL rtl = direction.boolValue;
            for (NSNumber *edge in @[@0, @59, @-59]) {
                UIEdgeInsets insets = UIEdgeInsetsMake(0, MAX(0, -edge.doubleValue), 0, MAX(0, edge.doubleValue));
                library(insets, rtl);
                folder(insets, rtl);
                browse(insets, rtl, NO);
                if (rtl ? insets.left : insets.right) browse(insets, rtl, YES);
            }
            corners(rtl);
        }
        printf("PASS Library%s, folder, Browse%s and pinned corners: portrait, 59 left/right, LTR/RTL\n",
               SGRLibraryCompact() ? " compact" : "", SGHidden(SGRKeySearchSpotifyCodes) ? " with camera" : "");
    }
}
