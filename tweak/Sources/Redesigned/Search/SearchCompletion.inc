static const CGFloat kPillHeight = 34, kPillsHeight = 50;
static const CGFloat kArrowSide = 24, kArrowGap = 8, kLeastRoom = 24;
static char kPillGlassKey, kPillsKey;

@interface SGRSearchPill : UIButton
@property(nonatomic, weak) UIView *row;
@end
@implementation SGRSearchPill
- (void)openSuggestion {
    UIView *row = self.row;
    if (!row || ![row.accessibilityIdentifier isEqual:kSuggestionRow]) return;
    UICollectionViewCell *cell = containingCell(row);
    if (!objc_getAssociatedObject(cell, &kPillNatural) || cell.superview != self.superview.superview.superview) return;
    if ([suggestionLabel(row).text isEqual:self.configuration.attributedTitle.string]) SGRActivate(row);
}
@end

@interface SGRSearchPills : UIScrollView
@end

@implementation SGRSearchPills {
    NSArray<SGRSearchPill *> *_pills;
    NSArray<NSString *> *_titles;
    NSString *_typed;
    CGSize _placedIn;
    BOOL _placedRTL;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.showsHorizontalScrollIndicator = NO;
    self.alwaysBounceHorizontal = YES;
    self.contentInset = UIEdgeInsetsMake(0, SGRSideMargin, 0, SGRSideMargin);
    self.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    return self;
}

static NSAttributedString *pillTitle(NSString *text, NSString *typed) {
    UIFont *font = searchFont(UIFontTextStyleSubheadline, UIFontWeightMedium);
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:SGRPrimary()}];
    if (typed.length) {
        NSRange start = [text rangeOfString:typed options:NSCaseInsensitiveSearch | NSAnchoredSearch];
        if (start.location != NSNotFound) [title addAttribute:NSForegroundColorAttributeName value:SGRSecondary() range:start];
    }
    return title;
}

static void glassPill(UIButton *pill) {
    SGRGlassCapsuleInside(pill, &kPillGlassKey, pill.bounds.size, pill.highlighted);
}

- (void)showRows:(NSArray<UIView *> *)rows titles:(NSArray<NSString *> *)titles typed:(NSString *)typed {
    BOOL same = [titles isEqualToArray:_titles];
    if (same) {
        [_pills enumerateObjectsUsingBlock:^(SGRSearchPill *pill, NSUInteger i, BOOL *stop) { pill.row = rows[i]; }];
        if ([typed isEqualToString:_typed]) return;
    }
    _titles = [titles copy];
    _typed = [typed copy];
    NSMutableArray<SGRSearchPill *> *pills = [NSMutableArray arrayWithArray:_pills ?: @[]];
    while (pills.count > titles.count) {
        [pills.lastObject removeFromSuperview];
        [pills removeLastObject];
    }
    while (pills.count < titles.count) {
        UIButtonConfiguration *look = UIButtonConfiguration.plainButtonConfiguration;
        look.contentInsets = NSDirectionalEdgeInsetsMake(0, 16, 0, 16);
        look.titleLineBreakMode = NSLineBreakByTruncatingTail;
        SGRSearchPill *pill = [SGRSearchPill buttonWithType:UIButtonTypeCustom];
        pill.configuration = look;
        [pill addTarget:pill action:@selector(openSuggestion) forControlEvents:UIControlEventTouchUpInside];
        pill.configurationUpdateHandler = ^(UIButton *button) { glassPill(button); };
        [self addSubview:pill];
        [pills addObject:pill];
    }
    [pills enumerateObjectsUsingBlock:^(SGRSearchPill *pill, NSUInteger i, BOOL *stop) {
        pill.row = rows[i];
        UIButtonConfiguration *look = pill.configuration;
        look.attributedTitle = pillTitle(titles[i], typed);
        pill.configuration = look;
    }];
    _pills = pills;
    if (same) return;
    self.contentOffset = CGPointMake(-self.contentInset.left, 0);
    _placedIn = CGSizeZero;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (CGSizeEqualToSize(_placedIn, self.bounds.size) && rtl == _placedRTL) return;
    BOOL reset = CGSizeEqualToSize(_placedIn, CGSizeZero) || rtl != _placedRTL;
    _placedRTL = rtl;
    _placedIn = self.bounds.size;
    CGFloat x = 0, y = round((self.bounds.size.height - kPillHeight) / 2);
    CGFloat room = self.bounds.size.width - 2 * SGRSideMargin;
    for (UIButton *pill in rtl ? _pills.reverseObjectEnumerator.allObjects : _pills) {
        CGFloat wide = MIN(ceil([pill sizeThatFits:CGSizeMake(CGFLOAT_MAX, kPillHeight)].width), room);
        CGRect frame = CGRectMake(x, y, wide, kPillHeight);
        if (!CGRectEqualToRect(pill.frame, frame)) pill.frame = frame;
        glassPill(pill);
        x += wide + SGRGrid;
    }
    CGSize size = CGSizeMake(MAX(0, x - SGRGrid), self.bounds.size.height);
    if (rtl && room > size.width) {
        for (UIButton *pill in _pills) pill.frame = CGRectOffset(pill.frame, room - size.width, 0);
        size.width = room;
    }
    if (!CGSizeEqualToSize(self.contentSize, size)) self.contentSize = size;
    if (reset) self.contentOffset = CGPointMake((rtl ? size.width - room : 0) - self.contentInset.left, 0);
}
@end

static void unfold(UICollectionViewCell *cell) {
    if (!objc_getAssociatedObject(cell, &kPillNatural)) return;
    SGRSearchPills *pills = objc_getAssociatedObject(cell, &kPillsKey);
    [pills removeFromSuperview];
    objc_setAssociatedObject(cell, &kPillsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRRestoreCell(cell, &kPillNatural);
}

static BOOL suggestionShown(UIView *view, UICollectionViewCell *cell, UIView *root) {
    if (objc_getAssociatedObject(cell, &kPillNatural)) return SGShownUnder(view, cell.contentView) && SGShownUnder(cell, root);
    return SGShownUnder(view, root);
}
