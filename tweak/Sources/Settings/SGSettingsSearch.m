#import "SGSettingsSearch.h"
#import "SGSettingsIndex.h"
#import "SGPageStyle.h"
#import "Core/SGCore.h"
#import <stdatomic.h>
#import "SGRestartBar.h"

static char kSearchKey;

// Defaults notify on the writing thread, possibly before SGInt's memo has been invalidated.
static id storedAccent(void) {
    return [NSUserDefaults.standardUserDefaults objectForKey:SGRedesignedUI() ? SGRKeyAccent : SGKeyAccent] ?: NSNull.null;
}

static const CGFloat kBarHeight = 48, kBarGap = 8, kCloseGap = 10, kBarWidest = 480;
static char kCapsulePane, kClosePane;

// The field in a glass capsule. While a search is on, a round close button stands beside it.
@interface SGModSearchBar : UIView
@property (nonatomic, strong, readonly) UITextField *field;
@property (nonatomic, strong, readonly) UIButton *close;
@property (nonatomic) BOOL active;
@end

@implementation SGModSearchBar {
    UIView *_capsule;
    UIImageView *_icon;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    _capsule = [UIView new];
    [self addSubview:_capsule];
    _field = [UITextField new];
    _field.font = SGCappedFont(SGSearchFont(), 24);
    _field.adjustsFontForContentSizeCategory = YES;
    _field.textColor = SGPagePrimary();
    _field.tintColor = SGGreen();
    _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:SGL(@"settings.search.placeholder", @"Search")
        attributes:@{NSForegroundColorAttributeName: SGGrey()}];
    _field.autocorrectionType = UITextAutocorrectionTypeNo;
    _field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _field.clearButtonMode = UITextFieldViewModeWhileEditing;
    _field.returnKeyType = UIReturnKeySearch;
    _field.accessibilityLabel = SGL(@"settings.search.accessibility", @"Search Retrine settings");
    _field.accessibilityIdentifier = @"retrine.settings.search.field";
    // Beside the field rather than its leftView, which stays on the left in a right-to-left layout.
    _icon = SGSymbolView(@"magnifyingglass", 17, UIImageSymbolWeightMedium, 20);
    _icon.tintColor = SGPagePrimary();
    [_capsule addSubview:_icon];
    [_capsule addSubview:_field];
    _close = [UIButton buttonWithType:UIButtonTypeSystem];
    [_close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    _close.tintColor = SGPagePrimary();
    _close.accessibilityLabel = SGL(@"settings.search.close", @"Close settings search");
    _close.accessibilityIdentifier = @"retrine.settings.search.close";
    _close.alpha = 0;
    [self addSubview:_close];
    return self;
}

- (void)setActive:(BOOL)active {
    if (_active == active) return;
    _active = active;
    void (^change)(void) = ^{
        self->_close.alpha = active;
        [self setNeedsLayout];
        [self layoutIfNeeded];
    };
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    if (active && !still && _close.alpha == 0) _close.transform = CGAffineTransformMakeScale(0.6, 0.6);
    [UIView animateWithDuration:still ? 0.2 : 0.35 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_close.transform = active || still ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.6, 0.6);
        if (still) self->_close.alpha = active;
        else change();
    } completion:nil];
    if (still) [UIView performWithoutAnimation:^{ [self setNeedsLayout]; [self layoutIfNeeded]; }];
}

static void dress(UIView *host, const void *pane) {
    CGFloat radius = kBarHeight / 2;
    UIView *glass = SGGlassFor(host, pane);
    glass.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    glass.frame = host.bounds;
    SGShapeGlass(glass, radius, YES);
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled();
    glass.hidden = solid;
    host.backgroundColor = solid ? UIColor.systemGray5Color : nil;
    host.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.2].CGColor;   // or it is one with the cards under it
    host.layer.borderWidth = solid ? 1 : 0;
    host.layer.cornerRadius = radius;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, close = kBarHeight + kCloseGap;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _capsule.frame = CGRectMake(rtl && _active ? close : 0, 0, MAX(1, width - (_active ? close : 0)), kBarHeight);
    CGFloat inside = _capsule.bounds.size.width, icon = 24, text = 44, end = 12;
    _field.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentNatural;
    _icon.center = CGPointMake(rtl ? inside - icon : icon, kBarHeight / 2);
    _field.frame = CGRectMake(rtl ? end : text, 0, MAX(1, inside - text - end), kBarHeight);
    _close.bounds = CGRectMake(0, 0, kBarHeight, kBarHeight);   // its transform is the animation's
    _close.center = CGPointMake(rtl ? kBarHeight / 2 : width - kBarHeight / 2, kBarHeight / 2);
    dress(_capsule, &kCapsulePane);
    dress(_close, &kClosePane);
    SGGlassFor(_capsule, &kCapsulePane).accessibilityIdentifier = @"retrine.settings.search.glass";
}

@end

@interface SGSettingsResults () <UITextFieldDelegate>
@property (nonatomic, weak) SGModPage *owner;
@property (atomic, strong) id idleAccent;   // nil while the index needs change notifications
@end

@implementation SGSettingsResults {
    SGModSearchBar *_bar;
    BOOL _barShown;
    CGFloat _keyboardTop, _barsRoom, _floatingRoom, _playerWidth, _playerHost;
    SGSettingsIndex *_index;
    NSString *_query;                   // the field's text, folded; nil until the field is first asked
    NSString *_shownQuery;              // the query the table was last scrolled to the top for
    NSArray<SGSettingsHit *> *_hits;
    NSArray<SGSettingsHit *> *_recents;   // the recent places the rows read so far hold
    UILabel *_none;
    __weak UIButton *_clear;
    id _defaultsObserver;
    NSDictionary<NSString *, id> *_prefsSnapshot;
    BOOL _prefsDirty;
    BOOL _reloadScheduled;
    NSUInteger _reloadToken;
    atomic_bool _defaultsCheckPending;
}

- (instancetype)initWithOwner:(SGModPage *)page {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(styleSearch:) name:SGPageThemeDidChange object:nil];
    __weak typeof(self) weakSelf = self;
    self.idleAccent = storedAccent();
    _defaultsObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults queue:nil
        usingBlock:^(NSNotification *note) {
            __strong SGSettingsResults *strongSelf = weakSelf;
            if (!strongSelf) return;
            id accent = strongSelf.idleAccent;
            if (accent && [accent isEqual:storedAccent()]) return;
            if (atomic_exchange_explicit(&strongSelf->_defaultsCheckPending, true, memory_order_acq_rel)) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf handleDefaultsChanged];
            });
        }];
    _owner = page;
    page.tableView.accessibilityIdentifier = @"retrine.settings.root";
    page.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _bar = [SGModSearchBar new];
    _bar.field.delegate = self;
    [_bar.field addTarget:self action:@selector(queryChanged) forControlEvents:UIControlEventEditingChanged];
    [_bar.close addTarget:self action:@selector(closeSearch) forControlEvents:UIControlEventTouchUpInside];
    page.tableView.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:SGL(@"settings.search.action", @"Search settings") actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
        return [weakSelf.field becomeFirstResponder];
    }]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playerBarMoved) name:SGPlayerBarMovedNotification object:nil];
    [self styleSearch:nil];
    return self;
}

- (void)dealloc {
    [_bar removeFromSuperview];
    [_index stop];
    [NSNotificationCenter.defaultCenter removeObserver:_defaultsObserver];
}

- (void)styleSearch:(NSNotification *)note {
    UIColor *accent = SGGreen();
    _bar.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    _bar.field.overrideUserInterfaceStyle = _bar.overrideUserInterfaceStyle;
    _bar.field.textColor = _bar.close.tintColor = SGPagePrimary();
    _bar.field.tintColor = accent;
    _bar.field.keyboardAppearance = SGPageKeyboard();
    [_bar setNeedsLayout];
    SGDressTable(self.tableView);
    self.overrideUserInterfaceStyle = _bar.overrideUserInterfaceStyle;
    [self.tableView reloadData];
    _clear.tintColor = accent;
    _none.textColor = SGGrey();
}

- (void)handleDefaultsChanged {
    atomic_store_explicit(&_defaultsCheckPending, false, memory_order_release);
    if (!_index || !self.keysUp) {
        _prefsDirty = _index != nil;
        self.idleAccent = storedAccent();
    } else {
        [self readChangedPages];
    }
    if (![_bar.field.tintColor isEqual:SGGreen()]) [self styleSearch:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_prefsDirty) [self readChangedPages];
}

// The field is showing its results, over its page.
- (BOOL)keysUp {
    return _index != nil && self.view.window != nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _none = [UILabel new];
    _none.text = SGL(@"settings.search.none", @"No Results");
    _none.textColor = SGGrey();
    _none.textAlignment = NSTextAlignmentCenter;
}

- (UITextField *)field { return _bar.field; }

- (void)queryChanged {
    NSString *query = [SGSearchFold(_bar.field.text) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _query = [query copy];
    // A field nobody typed in reads the pages only when it has stored places to find among them; a typed query
    // matches the pages read before it as they are, and the pages still to be read join them.
    if ((!_index || _prefsDirty) && (query.length || SGSearchRecents().count) && [self readChangedPages]) return;
    [self showResults];
}

#pragma mark - the table

// From the foot of the page to the bottom of the field: the tab bar, the player bar and the restart bar, or the keyboard.
- (CGFloat)liftOver:(CGFloat)room {
    UITableView *table = self.owner.tableView;
    CGFloat bars = room + table.safeAreaInsets.bottom + MAX(kBarGap, SGRestartBarRoom(table));
    return MAX(bars, _keyboardTop > 0 ? _keyboardTop + kBarGap : 0);
}

// Inside the player's animation, on its way into the minimized tab bar's row or back.
- (void)playerBarMoved {
    if (!_bar.window || !self.owner.tableView.window) return;
    SGBarBottomInsetForView(self.owner.tableView, &_floatingRoom);
    [self placeSearch];
    [_bar layoutIfNeeded];
}

// As wide as the player above the tab bar, also while that is in the minimized bar's row, or as the cards where there is
// no such player: the native look, an iPad's width, a phone on its side.
- (CGFloat)searchWidthIn:(UIView *)host {
    CGFloat width = host.bounds.size.width;
    if (host.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassCompact
        && host.traitCollection.verticalSizeClass != UIUserInterfaceSizeClassCompact) {
        CGRect row = SGPlayerBarRow ? SGPlayerBarRow(host) : CGRectNull;
        if (!CGRectIsNull(row)) {
            _playerWidth = CGRectGetWidth(row);
            _playerHost = width;
        }
        if (_playerWidth > 0 && _playerHost == width) return _playerWidth;
    }
    UIEdgeInsets margins = self.owner.tableView.layoutMargins;
    return MIN(width - 2 * MAX(16, MAX(margins.left, margins.right)), kBarWidest);
}

- (void)placeSearch {
    UIView *host = _bar.superview;
    if (!host) return;
    CGSize room = host.bounds.size;
    CGFloat x, width;
    if (!SGPageBarSpan(host, self.owner.tableView, kBarWidest, &x, &width)) {
        width = [self searchWidthIn:host];
        x = (room.width - width) / 2;
    }
    if (width <= 0) return;
    CGRect frame = CGRectMake(x, room.height - [self liftOver:_floatingRoom] - kBarHeight, width, kBarHeight);
    if (!CGRectEqualToRect(_bar.frame, frame)) _bar.frame = frame;
}

// Over the page rather than in it, as the restart bar is: a table scrolls a focused field in it above the keyboard, and
// would take its rows along. It fades with the page's push or pop.
- (void)showBar:(BOOL)shown {
    UIView *host = self.owner.navigationController.view ?: self.owner.tableView.superview;
    if (shown && _bar.superview != host) {
        _bar.alpha = 0;
        _barsRoom = SGBarBottomInsetForView(self.owner.tableView, &_floatingRoom);
        [host addSubview:_bar];
        [UIView performWithoutAnimation:^{ [self placeSearch]; }];
    }
    SGModSearchBar *bar = _bar;
    void (^settled)(void) = ^{
        bar.alpha = self->_barShown;
        if (!self->_barShown) [bar removeFromSuperview];
    };
    _barShown = shown;
    if (![self.owner.transitionCoordinator animateAlongsideTransition:^(id context) { bar.alpha = shown; }
                                                    completion:^(id context) { settled(); }]) settled();
}
- (void)keyboardChanged:(NSNotification *)note {
    if (!self.owner.isViewLoaded || !self.owner.view.window) return;
    BOOL hiding = [note.name isEqualToString:UIKeyboardWillHideNotification];
    if (!hiding && !_bar.field.isFirstResponder) return;
    UIWindow *window = self.owner.view.window;
    CGRect screenFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect frame = [self.owner.tableView convertRect:[window convertRect:screenFrame fromWindow:nil] fromView:window];
    CGRect visible = self.owner.tableView.bounds;
    // Floating keyboards do not cover the bottom edge; do not throw away the rest of the table.
    CGFloat covered = !hiding && CGRectGetMaxY(frame) >= CGRectGetMaxY(visible) - 1 ? MAX(0, CGRectGetMaxY(visible) - CGRectGetMinY(frame)) : 0;
    if (covered == _keyboardTop) return;
    _keyboardTop = covered;
    UIViewAnimationOptions curve = [note.userInfo[UIKeyboardAnimationCurveUserInfoKey] unsignedIntegerValue] << 16;
    [UIView animateWithDuration:[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue] delay:0
                        options:curve | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ [self placeSearch]; } completion:nil];
    [self updateSettingsInsets];
}

- (void)updateSettingsInsets {
    UITableView *table = self.owner.tableView;
    // A detached page cannot measure the bars. Dropping their room here scrolls the last rows up.
    if (!table.window) return;
    SGHideRestartBar(self.owner, self.active);   // the search field and the keyboard take its place
    _barsRoom = SGBarBottomInsetForView(table, &_floatingRoom);
    UITableView *results = self.tableView;
    if (self.active) {
        // The results are a sibling, not the navigation controller's scroll view, so UIKit can give them no top inset.
        results.frame = UIEdgeInsetsInsetRect(table.frame, UIEdgeInsetsMake(table.adjustedContentInset.top, 0, 0, 0));
        SGFitPageColumn(self);
        results.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
        table = results;
    }
    SGPlaceRestartBar(table, _floatingRoom);
    UIEdgeInsets inset = table.contentInset;
    // Less what the system adds: the safe area, and the keyboard while it is up.
    CGFloat bottom = MAX(0, [self liftOver:_barsRoom] + kBarHeight + kBarGap - (table.adjustedContentInset.bottom - inset.bottom));
    if (inset.bottom == bottom) return;
    inset.bottom = bottom;
    table.contentInset = inset;
    table.verticalScrollIndicatorInsets = inset;
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
}

- (void)layoutSearch {
    [self updateSettingsInsets];
    [self placeSearch];
    _none.font = SGTitleFont();
}

- (BOOL)textFieldShouldBeginEditing:(UITextField *)field {
    self.active = YES;
    return YES;
}

- (void)closeSearch {
    self.active = NO;
}

- (void)setActive:(BOOL)active {
    if (_active == active) return;
    _active = active;
    _bar.active = active;
    UITableView *table = self.owner.tableView;
    if (active) {
        [table.superview insertSubview:self.tableView aboveSubview:table];
        table.accessibilityElementsHidden = YES;
    } else {
        [_bar.field resignFirstResponder];
        _bar.field.text = @"";
        _keyboardTop = 0;
        [self.tableView removeFromSuperview];
        table.accessibilityElementsHidden = NO;
        [_index stop];
        _index = nil;
        self.idleAccent = storedAccent();
        _shownQuery = nil;
        _prefsSnapshot = nil;
        _prefsDirty = NO;
        _reloadScheduled = NO;
        _reloadToken++;
        _hits = _recents = nil;
    }
    [self layoutSearch];
    if (active) [self queryChanged];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        UITableView *list = active ? self.tableView : table;
        [list layoutIfNeeded];
        NSArray *rows = list.visibleCells;
        for (UIView *row in rows) row.alpha = 0;
        [UIView animateWithDuration:0.23 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            for (UIView *row in rows) row.alpha = 1;
        } completion:nil];
    }
}

#pragma mark - reading the pages

// Counters, badges, imported files and search history don't change which settings are indexed.
- (NSDictionary<NSString *, id> *)retrinePrefsSnapshot {
    NSString *domain = NSBundle.mainBundle.bundleIdentifier;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *source = domain ? [store persistentDomainForName:domain] : store.dictionaryRepresentation;
    NSMutableDictionary<NSString *, id> *prefs = [NSMutableDictionary dictionary];
    [source enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, BOOL *stop) {
        if (![key hasPrefix:@"spotifyglass."] || [key isEqualToString:SGKeySearchRecents] ||
            [key isEqualToString:@"spotifyglass.adblock.counts"] || [key isEqualToString:@"spotifyglass.privacy.counts"] ||
            [key isEqualToString:SGKeySeenNew] || [key isEqualToString:@"spotifyglass.localfiles.imported"]) return;
        prefs[key] = value;
    }];
    return prefs;
}

// The pages are read again from the page itself, which is what a changed setting needs: a row whose switch was
// flipped elsewhere comes or goes. What is read stays shown while it is read again.
- (BOOL)readChangedPages {
    self.idleAccent = nil;
    _prefsDirty = NO;
    NSDictionary *current = [self retrinePrefsSnapshot];
    if ([current isEqualToDictionary:_prefsSnapshot]) return NO;
    _prefsSnapshot = current;
    [_index stop];
    _reloadScheduled = NO;
    _reloadToken++;
    _index = [SGSettingsIndex new];
    __weak typeof(self) weakSelf = self;
    _index.grew = ^{ [weakSelf scheduleShowResults]; };
    [_index startWithRoot:self.owner];
    [self showResults];
    [_index scheduleStep];
    return YES;
}

// Coalesce intermediate index steps so opening search does not reload the table on every page pass,
// while flushing immediately when indexing completes.
- (void)scheduleShowResults {
    if (!_index.running) {
        _reloadScheduled = NO;
        _reloadToken++;
        [self showResults];
        return;
    }
    if (_reloadScheduled) return;
    _reloadScheduled = YES;
    NSUInteger token = ++_reloadToken;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(50 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        __strong SGSettingsResults *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_reloadScheduled || strongSelf->_reloadToken != token) return;
        strongSelf->_reloadScheduled = NO;
        if (strongSelf->_index) [strongSelf showResults];
    });
}

// What the pages read so far hold, shown at once, and again as passes add to it. A field with nothing typed
// shows the recent places alone, and says nothing when there are none.
- (void)showResults {
    _reloadScheduled = NO;
    _reloadToken++;
    BOOL newQuery = ![(_shownQuery ?: @"") isEqualToString:_query ?: @""];
    _shownQuery = [_query copy];
    NSArray<SGSettingsHit *> *nextHits;
    NSArray<SGSettingsHit *> *nextRecents;
    if (_query.length) {
        nextHits = [_index hitsForQuery:_query] ?: @[];
        nextRecents = @[];
    } else {
        nextHits = @[];
        nextRecents = [_index recentHits] ?: @[];
    }
    // "No Results" only once every page has been read: before that, the rows a later pass brings are still coming.
    UIView *nextBackground = _query.length && !nextHits.count && !_index.running ? _none : nil;
    if (!newQuery && [_hits isEqualToArray:nextHits] && [_recents isEqualToArray:nextRecents]
        && self.tableView.backgroundView == nextBackground) {
        return;
    }
    _hits = nextHits;
    _recents = nextRecents;
    self.tableView.backgroundView = nextBackground;
    [self.tableView reloadData];
    // A new query reads from its best match down; a pass that adds to the same one leaves the page where it is.
    if (newQuery) self.tableView.contentOffset = CGPointMake(0, -self.tableView.adjustedContentInset.top);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)(section == 0 ? _recents.count : _hits.count);
}

// The recents' heading sits over their card; the results have none, only the gap a section with no heading keeps.
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return _recents.count ? SGSectionHeaderHeight() : CGFLOAT_MIN;
    return SGSectionGap;
}

// No note under either card: the two sections are one list to the eye.
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

// The recents' heading, with the way to forget them beside it; the results need none.
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    if (section != 0 || !_recents.count) return nil;
    UIView *header = SGSectionHeader(table, SGL(@"settings.search.recent.header", @"Recently Opened"));
    UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
    _clear = clear;
    [clear setTitle:SGL(@"settings.search.recent.clear", @"Clear") forState:UIControlStateNormal];
    clear.titleLabel.font = SGSubtitleFont();
    clear.tintColor = SGAccentMark();
    clear.translatesAutoresizingMaskIntoConstraints = NO;
    [clear addTarget:self action:@selector(clearRecents) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:clear];
    [NSLayoutConstraint activateConstraints:@[
        [clear.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [clear.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [clear.widthAnchor constraintGreaterThanOrEqualToConstant:44],
        [clear.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [header.heightAnchor constraintGreaterThanOrEqualToAnchor:clear.heightAnchor],
        [header.subviews.firstObject.trailingAnchor constraintLessThanOrEqualToAnchor:clear.leadingAnchor constant:-8],
    ]];
    return header;
}

- (void)clearRecents {
    SGSearchForgetRecents();
    [self showResults];
}

// The row as it reads on its page, its trail where its subtitle would be, under the tile of the page it is in.
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    NSArray<SGSettingsHit *> *hits = path.section == 0 ? _recents : _hits;
    SGSettingsHit *hit = hits[(NSUInteger)path.row];
    UITableViewCell *cell = SGDequeueCell(table, @"hit");
    NSString *where = hit.trail.count ? [hit.trail componentsJoinedByString:@" › "] : self.owner.title;
    SGFillCell(cell, hit.title, where, nil, nil);
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    content.image = hit.symbol ? (hit.tint ? SGTileImageTinted(hit.symbol, hit.tint) : SGTileImage(hit.symbol)) : nil;
    cell.contentConfiguration = content;
    SGSeparatorFrom(cell, hit.symbol ? SGTileRowInset : 16);
    cell.accessoryView = SGChevronView();
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

// Where the results led is remembered before the page it opens is built, so a row opened again moves to the front.
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGSettingsHit *hit = (path.section == 0 ? _recents : _hits)[(NSUInteger)path.row];
    // A row whose place says nothing (its page or the row has no name) opens all the same, it is just not remembered.
    [_index rememberPlace:hit.place];
    self.active = NO;
    SGModPage *owner = self.owner;
    UINavigationController *nav = owner.navigationController;
    if (nav ? nav.topViewController != owner : !owner.viewIfLoaded.window) return;
    UIViewController *page = hit.open ? hit.open() : nil;
    if (!page) {
        [owner revealRowTitled:hit.title identifier:hit.place.lastObject];
        return;
    }
    if (!hit.opens && [page isKindOfClass:SGModPage.class]) [(SGModPage *)page revealRowTitled:hit.title identifier:hit.place.lastObject];
    SGMarkVisitedPageSeen(page);
    SGShowPage(owner, page);
}

@end

SGSettingsResults *SGSettingsSearchField(SGModPage *page) {
    return objc_getAssociatedObject(page, &kSearchKey);
}

void SGSettingsSearchAttach(SGModPage *page) {
    SGSettingsResults *results = [[SGSettingsResults alloc] initWithOwner:page];
    objc_setAssociatedObject(page, &kSearchKey, results, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
