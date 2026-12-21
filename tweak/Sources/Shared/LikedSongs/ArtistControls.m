#import "ArtistControls.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Core/SGViewTree.h"
#import "Settings/SGEffectiveAccent.h"
#import "Settings/SGModPage.h"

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

@interface SGArtistControls () <SGEffectiveAccentConsumer>
@end

@implementation SGArtistControls {
    SGAccentReader _accent;
    dispatch_block_t _changed;
    __weak UITableView *_table;
    __weak SGArtistHeaderSlot *_wrapper;
    __weak UIView *_overlay;
    __weak NSLayoutConstraint *_emptyTop;
    __weak UILabel *_emptyLabel;
    NSString *_nativeText;
    NSAttributedString *_nativeAttributedText;
    NSInteger _nativeLines;
    NSString *_searchMessage;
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
    [NSNotificationCenter.defaultCenter postNotificationName:SGEffectiveAccentRequested object:self];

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

- (void)observeAccent:(SGAccentReader)reader notification:(NSNotificationName)notification {
    _accent = reader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accentChanged:) name:notification object:nil];
    [self accentChanged:nil];
}

- (void)accentChanged:(NSNotification *)note {
    _field.tintColor = SGColorRGB(_accent());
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

- (BOOL)matchesTable:(UITableView *)table {
    return table == _table && table.tableHeaderView == (_wrapper ?: self) &&
        _pinned == SGFlag(SGKeyArtistSearchPinned, NO);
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

- (void)updateEmptyMessage:(UIView *)state {
    NSString *query = state && SGLikedNormalized(_list.query).length
        ? [_list.query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
    UILabel *label = query ? (UILabel *)SGFirstView(state, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class];
    }) : nil;
    UILabel *previous = _emptyLabel;
    if (_searchMessage && (previous != label || ![previous.text isEqualToString:_searchMessage])) {
        previous.numberOfLines = _nativeLines;
        if ([previous.text isEqualToString:_searchMessage]) {
            if (_nativeAttributedText) previous.attributedText = _nativeAttributedText;
            else previous.text = _nativeText;
        }
        _emptyLabel = nil;
        _nativeText = nil;
        _nativeAttributedText = nil;
        _searchMessage = nil;
    }
    if (!label) return;
    NSString *message = [NSString stringWithFormat:SGL(@"liked.search.no_results", @"No results found for “%@”."), query];
    if ([_searchMessage isEqualToString:message]) return;
    if (!_searchMessage) {
        _emptyLabel = label;
        _nativeText = label.text;
        _nativeAttributedText = label.attributedText;
        _nativeLines = label.numberOfLines;
        label.numberOfLines = 0;
    }
    _searchMessage = message;
    if (_nativeAttributedText.length) {
        NSDictionary *attributes = [_nativeAttributedText attributesAtIndex:0 effectiveRange:NULL];
        label.attributedText = [[NSAttributedString alloc] initWithString:message attributes:attributes];
    } else {
        label.text = message;
    }
}

- (void)position {
    UITableView *table = _table;
    SGArtistHeaderSlot *slot = _wrapper;
    BOOL installed = table.tableHeaderView == (slot ?: self);
    if (_pinned) self.hidden = !installed;
    UIView *footer = table.tableFooterView;
    UIView *state = footer.subviews.firstObject;
    BOOL artistEmpty = installed && footer.superview == table &&
        [state.accessibilityIdentifier isEqualToString:@"EmptyState.CollectionArtist"];
    if (!artistEmpty || _emptyTop.firstItem != footer) _emptyTop.active = NO;
    [self updateEmptyMessage:artistEmpty ? state : nil];
    if (!installed) return;
    // Spotify constrains the empty footer horizontally and sizes it from its child, but leaves y free.
    if (artistEmpty && !_emptyTop.active && [_wrapper ?: self isDescendantOfView:table]) {
        NSLayoutConstraint *top = [footer.topAnchor constraintEqualToAnchor:self.bottomAnchor];
        _emptyTop = top;
        top.active = YES;
    }
    if (!_pinned) return;
    UIView *page = self.superview;
    if (![_overlay isDescendantOfView:page]) {
        static char headerKey;
        _overlay = SGFindIdentifier(page, @"PL.Header", &headerKey);
    }
    UIView *header = _overlay;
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
    _emptyTop.active = NO;
    [self updateEmptyMessage:nil];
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
