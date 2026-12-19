#import "ArtistControls.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Core/SGViewTree.h"

@interface SGArtistHeaderSlot : UIView
@property (nonatomic, strong) UIView *nativeHeader;
@property (nonatomic, weak) SGArtistControls *controls;
@end

@implementation SGArtistHeaderSlot
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.nativeHeader.bounds.size.height;
    self.nativeHeader.frame = CGRectMake(0, 0, width, height);
    self.controls.frame = CGRectMake(0, height, width, self.bounds.size.height - height);
}
@end

@implementation SGArtistControls {
    dispatch_block_t _changed;
    __weak UITableView *_table;
    __weak SGArtistHeaderSlot *_wrapper;
    __weak UIView *_overlay;
    BOOL _pinned;
    BOOL _dismissOnDrag;
}

- (instancetype)initWithList:(SGArtistList *)list changed:(dispatch_block_t)changed {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _list = list;
    _changed = [changed copy];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tintColor = UIColor.labelColor;
    self.accessibilityIdentifier = @"Retrine.ArtistLiked.Controls";
    _field = [UISearchTextField new];
    _field.placeholder = SGL(@"settings.search.placeholder", @"Search");
    _field.text = list.query;
    _field.keyboardAppearance = UIKeyboardAppearanceDark;
    _field.returnKeyType = UIReturnKeySearch;
    _field.clearButtonMode = UITextFieldViewModeWhileEditing;
    _field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _field.adjustsFontForContentSizeCategory = YES;
    _field.delegate = self;
    [_field addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged | UIControlEventEditingDidEnd];
    [self addSubview:_field];

    _sort = [UIButton buttonWithType:UIButtonTypeSystem];
    _sort.tintColor = UIColor.labelColor;
    [_sort setImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] forState:UIControlStateNormal];
    _sort.accessibilityLabel = SGL(@"liked.sort", @"Sort by");
    NSArray *titles = @[SGL(@"liked.recent", @"Recently Added"), SGL(@"settings.edit_info.field.title", @"Title"),
                        SGL(@"settings.edit_info.field.artist", @"Artist"), SGL(@"settings.edit_info.field.album", @"Album")];
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIAction *action = [UIAction actionWithTitle:titles[i] image:nil identifier:nil handler:^(UIAction *sender) {
            SGArtistControls *controls = weakSelf;
            if (!controls) return;
            controls.list.order = i;
            controls.sort.accessibilityValue = sender.title;
            controls->_changed();
        }];
        action.state = list.order == i ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    _sort.accessibilityValue = titles[list.order];
    _sort.menu = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsSingleSelection children:actions];
    _sort.showsMenuAsPrimaryAction = YES;
    [self addSubview:_sort];
    return self;
}

- (void)searchChanged {
    NSString *query = _field.text ?: @"";
    if (_field.markedTextRange || [_list.query isEqualToString:query]) return;
    _list.query = query;
    _changed();
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat button = 44, margin = 12;
    CGRect area = CGRectInset(UIEdgeInsetsInsetRect(self.bounds, UIEdgeInsetsMake(0, self.safeAreaInsets.left, 0, self.safeAreaInsets.right)), margin, 0);
    _sort.frame = CGRectMake(rtl ? area.origin.x : CGRectGetMaxX(area) - button, 0, button, area.size.height);
    _field.frame = CGRectMake(area.origin.x + (rtl ? button : 0), 6, area.size.width - button, area.size.height - 12);
}

- (void)sizeHeader:(UITraitCollection *)traits {
    UITableView *table = _table;
    _field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:traits];
    CGFloat height = MAX(48, ceil(_field.font.lineHeight) + 22);
    UIView *header = _wrapper ?: self;
    header.frame = CGRectMake(0, 0, table.bounds.size.width, _wrapper.nativeHeader.bounds.size.height + height);
    table.tableHeaderView = header;
    [self position];
}

- (void)categoryChanged:(NSNotification *)note {
    if (_table.tableHeaderView != (_wrapper ?: self)) return;
    UIContentSizeCategory category = note.userInfo[UIContentSizeCategoryNewValueKey];
    [self sizeHeader:[UITraitCollection traitCollectionWithPreferredContentSizeCategory:category]];
}

- (void)installOnTable:(UITableView *)table page:(UIView *)page {
    _table = table;
    _pinned = SGFlag(SGKeyArtistSearchPinned, NO);
    _dismissOnDrag = table.keyboardDismissMode == UIScrollViewKeyboardDismissModeNone;
    if (_dismissOnDrag) table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    SGArtistHeaderSlot *wrapper = nil;
    if (_pinned || table.tableHeaderView) {
        wrapper = [SGArtistHeaderSlot new];
        wrapper.autoresizesSubviews = NO;
        wrapper.nativeHeader = table.tableHeaderView;
        if (!_pinned) {
            wrapper.controls = self;
            [wrapper addSubview:self];
        }
    }
    if (_pinned) {
        static char headerKey;
        _overlay = SGFindIdentifier(page, @"PL.Header", &headerKey);
        self.backgroundColor = UIColor.systemBackgroundColor;
        [page addSubview:self];
    }
    _wrapper = wrapper;
    [self sizeHeader:table.traitCollection];
    // UITableView removes its previous header when replacing the slot.
    if (wrapper.nativeHeader) [wrapper insertSubview:wrapper.nativeHeader atIndex:0];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(categoryChanged:)
        name:UIContentSizeCategoryDidChangeNotification object:nil];
}

- (void)position {
    if (!_pinned) return;
    UITableView *table = _table;
    UIView *page = self.superview, *header = _overlay;
    SGArtistHeaderSlot *slot = _wrapper;
    self.hidden = !slot || table.tableHeaderView != slot;
    if (self.hidden) return;
    CGRect viewport = [table convertRect:table.bounds toView:page];
    CGRect spacer = [table convertRect:slot.frame toView:page];
    CGFloat nativeHeight = slot.nativeHeader.bounds.size.height;
    CGFloat top = MAX(CGRectGetMinY(viewport), CGRectGetMinY(page.bounds) + page.safeAreaInsets.top);
    if (!header.hidden && header.alpha > 0 && [header isDescendantOfView:page] && ![header isDescendantOfView:table]) {
        CGRect overlay = [header convertRect:header.bounds toView:page];
        if (CGRectIntersectsRect(viewport, overlay)) top = MAX(top, CGRectGetMaxY(overlay));
    }
    self.frame = CGRectMake(viewport.origin.x, MAX(top, spacer.origin.y + nativeHeight),
                            viewport.size.width, spacer.size.height - nativeHeight);
}

- (void)detach {
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIContentSizeCategoryDidChangeNotification object:nil];
    [_field resignFirstResponder];
    UITableView *table = _table;
    if (_dismissOnDrag && table.keyboardDismissMode == UIScrollViewKeyboardDismissModeOnDrag)
        table.keyboardDismissMode = UIScrollViewKeyboardDismissModeNone;
    if (table.tableHeaderView == (_wrapper ?: self)) {
        [_wrapper.nativeHeader removeFromSuperview];
        table.tableHeaderView = _wrapper.nativeHeader;
    }
    [self removeFromSuperview];
    if (_pinned) {
        self.backgroundColor = nil;
        self.hidden = NO;
        _overlay = nil;
        _pinned = NO;
    }
    _wrapper = nil;
    _table = nil;
}
@end
