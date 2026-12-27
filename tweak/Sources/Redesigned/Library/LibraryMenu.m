// Compact library's menu (Library.h): with the root's filter chips hidden, a button in the header whose menu
// reaches what the chips and the list's sort row offer, through Spotify's own controls. Nothing here keeps a sort
// order, a view or a filter of its own: each item finds Spotify's control as the menu opens and fires it the way a
// tap does, so Spotify's sheet, its list and its chips' model stay the only ones.
//
// The controls, by Spotify's identifiers and class names (Spotify 9.1.x): the sort row's
// sort button YourLibraryContent.sort and its list or grid toggle YourLibraryContent.gridToggle, in the list
// (YourLibraryContent.collectionView), which reuses them away as it scrolls; a grid card is
// Components.UI.CardLibrary; the chips are a collection view, Layout.CollectionView, under
// YourLibraryHeaderContentFiltersView, and while a filter is on its first cell is a clear chip, a cell whose class
// name holds ClearChip, which the chips' delegate clears on selection.
//
// When something the menu needs is missing, the chips stay: SGRLibraryMenuStandsIn answers NO until the page's sort
// and view controls have been seen, while a filter is on with no clear chip to clear it, and for good on a page
// where something the menu fired could not be found.
//
// Nothing the sort row says is kept: Spotify changes it from its own sheet, in a cell the list may have put away, so
// what was read once may no longer be so. The menu names the order only while the row is on screen to read it from.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Library.h"
#import "Redesigned/Theme/SGRTheme.h"

static NSString *const kSortID = @"YourLibraryContent.sort";
static NSString *const kViewID = @"YourLibraryContent.gridToggle";
static NSString *const kCardID = @"Components.UI.CardLibrary";
static NSString *const kChipsID = @"Layout.CollectionView";
static NSString *const kClearChipMarker = @"ClearChip";

// On the chips' view: their collection, found last. On the page: that the sort row and the toggle have been seen, and
// a failure.
static char kChipsKey, kSortSeenKey, kViewSeenKey, kFailedKey, kFilterRestoredKey, kLayoutSyncedKey;
// On the chips' collection: whether a filter of theirs could be cleared at the page's last look. On the list: the
// identifier of the sort row's control to fire once the list is back at its top.
static char kClearableKey, kPendingKey;
// On the header: the menu button.
static char kButtonKey;

BOOL SGRLibraryCompact(void) {
    static BOOL compact;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ compact = SGFlag(SGRKeyLibraryHideChips, NO); });
    return compact;
}

BOOL SGRLibraryKeepFilter(void) {
    return SGFlag(SGRKeyLibraryKeepFilter, NO);
}

BOOL SGRLibrarySearchStays(void) {
    return SGFlag(SGRKeyLibrarySearchStays, NO);
}

#pragma mark - Spotify's controls

static UIView *filtersOf(UIView *page) {
    return SGRChildNamed(SGRLibraryRootHeaderIn(page), @"YourLibraryHeaderContentFiltersView");
}

static UICollectionView *chipsIn(UIView *filters) {
    UIView *found = filters ? SGRFindByIdentifier(filters, kChipsID, &kChipsKey) : nil;
    return [found isKindOfClass:UICollectionView.class] ? (UICollectionView *)found : nil;
}

static BOOL shown(UIView *view, UIView *root) {
    for (UIView *up = view; up && up != root; up = up.superview) if (up.hidden || up.alpha < 0.01) return NO;
    return YES;
}

// One of the sort row's controls while it is on the page, looked for afresh each time and never under a hidden view:
// a cell the list has put away for reuse stays in it, hidden, its control no longer the row's.
static UIView *liveIn(UIView *root, BOOL (^match)(UIView *)) {
    if (root.hidden || root.alpha < 0.01) return nil;
    if (match(root)) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = liveIn(sub, match);
        if (found) return found;
    }
    return nil;
}

static UIView *liveControl(UIView *root, NSString *identifier) {
    return liveIn(root, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqualToString:identifier];
    });
}

static UICollectionViewCell *clearChipIn(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker] && shown(cell, chips)) return cell;
    }
    return nil;
}

// A chip drawn as chosen: its cell selected, or a control or element inside it that says so.
static BOOL selectedChip(UICollectionViewCell *cell) {
    __block BOOL chosen = cell.selected;
    SGForEachView(cell, ^(UIView *view) {
        if (chosen) return;
        chosen = (view.accessibilityTraits & UIAccessibilityTraitSelected) || ([view isKindOfClass:UIControl.class] && ((UIControl *)view).selected);
    });
    return chosen;
}

static void themeControl(UIView *control, BOOL chip, BOOL selected) {
    if (!control.window || !SGRThemeStyle) return;
    SGRThemePalette *palette = SGRThemeForPage(@"library");
    UICollectionViewCell *cell = [control isKindOfClass:UICollectionViewCell.class] ? (id)control : nil;
    UIView *content = cell.contentView;
    UIView *pill = chip ? SGFirstView(control, ^BOOL(UIView *view) {
        return view != cell && view != content && view.layer.cornerRadius > 0 &&
               ![view isKindOfClass:UIImageView.class] && ![view isKindOfClass:UILabel.class];
    }) : nil;
    if (chip && !pill) {
        if (content.layer.cornerRadius > 0) pill = content;
        else if (control.layer.cornerRadius > 0) pill = control;
    }
    BOOL chosen = selected && pill;
    UIColor *ink = chosen ? palette.card : palette.primary;
    SGForEachView(control, ^(UIView *view) {
        UIColor *fill = view == pill ? (chosen ? palette.accent : palette.card)
                      : (view == cell || view == content) ? UIColor.clearColor : nil;
        SGRThemeStyle(view, ink, fill);
    });
}

static void themeChips(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        BOOL clear = [NSStringFromClass(cell.class) containsString:kClearChipMarker];
        themeControl(cell, YES, !clear && selectedChip(cell));
    }
}

void SGRLibraryThemeFilters(UIView *filters) {
    if (!SGRThemeStyle || !filters.window) return;
    UICollectionView *chips = chipsIn(filters);
    if (chips) themeChips(chips);
    else SGForEachView(filters, ^(UIView *view) {
        if ([view isKindOfClass:UIButton.class]) themeControl(view, YES, ((UIButton *)view).selected);
    });
}

void SGRLibraryThemeControl(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier isEqual:SGRLibraryListIdentifier]) SGRLibraryThemeList(view);
    else if ([identifier isEqual:kSortID] || [identifier isEqual:kViewID] || SGRLibraryHeaderAction(identifier))
        themeControl(view, NO, NO);
    else if ([view isKindOfClass:SGClassOnce(objc_lookUpClass("_TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView"))])
        SGRLibraryThemeFilters(view);
}

static void liveControls(UIView *root, UIView *__strong *sort, UIView *__strong *toggle) {
    liveIn(root, ^BOOL(UIView *view) {
        NSString *identifier = view.accessibilityIdentifier;
        if (!*sort && [identifier isEqualToString:kSortID]) *sort = view;
        if (!*toggle && [identifier isEqualToString:kViewID]) *toggle = view;
        return *sort && *toggle;
    });
}

void SGRLibraryThemeList(UIView *list) {
    if (!SGRThemeStyle || !list.window) return;
    UIColor *canvas = SGRThemeForPage(@"library").canvas;
    SGRThemeStyle(list, nil, canvas);
    UIView *page = SGRLibraryPageAbove(list);
    if (page) {
        for (UIView *v = list.superview; v != page.superview; v = v.superview)
            SGRThemeStyle(v, nil, canvas);
    }
    UIView *sort = nil, *toggle = nil;
    liveControls(list, &sort, &toggle);
    themeControl(sort, NO, NO);
    themeControl(toggle, NO, NO);
}

static BOOL filterOn(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) return YES;
        if (selectedChip(cell)) return YES;
    }
    return NO;
}

static NSString *shownText(UIView *root);
static NSString *readOut(UIView *chip);

static NSString *activeFilterTitle(UICollectionView *chips) {
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) continue;
        if (!selectedChip(cell)) continue;
        NSString *title = SGRLibraryNormalizedFilterTitle(shownText(cell));
        if (!title.length) title = SGRLibraryNormalizedFilterTitle(readOut(cell));
        if (title.length) return title;
    }
    return nil;
}

static void recordFilterIfKeeping(UIView *page, UICollectionView *chips, BOOL selected) {
    if (!SGRLibraryKeepFilter() || !page) return;
    if (!objc_getAssociatedObject(page, &kFilterRestoredKey)) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (selected) {
        NSString *title = activeFilterTitle(chips);
        if (title.length && ![[defaults stringForKey:SGRKeyLibrarySavedFilter] isEqualToString:title]) {
            [defaults setObject:title forKey:SGRKeyLibrarySavedFilter];
        }
    } else if ([defaults objectForKey:SGRKeyLibrarySavedFilter]) {
        [defaults removeObjectForKey:SGRKeyLibrarySavedFilter];
    }
}

void SGRLibraryRestoreSavedFilter(UIView *page, UIView *filters) {
    if (!SGRLibraryKeepFilter() || !page || !page.window || !filters) return;
    if (objc_getAssociatedObject(page, &kFilterRestoredKey)) return;
    UICollectionView *chips = chipsIn(filters);
    if (!chips || !chips.visibleCells.count) return;
    if (filterOn(chips)) {
        objc_setAssociatedObject(page, &kFilterRestoredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        recordFilterIfKeeping(page, chips, YES);
        return;
    }
    NSString *saved = SGRLibraryNormalizedFilterTitle([NSUserDefaults.standardUserDefaults stringForKey:SGRKeyLibrarySavedFilter]);
    objc_setAssociatedObject(page, &kFilterRestoredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!saved.length) return;
    for (UICollectionViewCell *cell in chips.visibleCells) {
        if ([NSStringFromClass(cell.class) containsString:kClearChipMarker]) continue;
        NSString *candidate = shownText(cell) ?: readOut(cell);
        if (!SGRLibraryFilterMatches(saved, candidate)) continue;
        NSIndexPath *path = [chips indexPathForCell:cell];
        id<UICollectionViewDelegate> delegate = chips.delegate;
        if (!path || ![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) return;
        __weak UICollectionView *weakChips = chips;
        dispatch_async(dispatch_get_main_queue(), ^{
            UICollectionView *live = weakChips;
            id<UICollectionViewDelegate> liveDelegate = live.delegate;
            if (!live || ![liveDelegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) return;
            if (path.section >= live.numberOfSections || path.item >= [live numberOfItemsInSection:path.section]) return;
            [liveDelegate collectionView:live didSelectItemAtIndexPath:path];
        });
        return;
    }
}

void SGRLibraryResetSavedFilterRestore(UIView *page) {
    if (page) objc_setAssociatedObject(page, &kFilterRestoredKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// A toggle can reload just the chips while the sort controls are scrolled under them.
void SGRLibraryWatchFilterChanges(UIView *filters) {
    static char selectionKey;
    UICollectionView *chips = chipsIn(filters);
    if (!chips || objc_getAssociatedObject(chips, &selectionKey)) return;
    __weak UIView *weakFilters = filters;
    if (!SGRObserveLayout(chips, ^(UIView *view) {
        UICollectionView *collection = (id)view;
        if (SGRThemeStyle) themeChips(collection);
        UIView *band = weakFilters;
        UIView *page = SGRLibraryPageAbove(band);
        if (page && band) SGRLibraryRestoreSavedFilter(page, band);
        if (collection.tracking || collection.decelerating ||
            ![collection.indexPathsForVisibleItems containsObject:[NSIndexPath indexPathForItem:0 inSection:0]]) return;
        NSNumber *before = objc_getAssociatedObject(collection, &selectionKey);
        BOOL selected = filterOn(collection);
        if (selected) recordFilterIfKeeping(page, collection, YES);
        if (before.boolValue == selected) return;
        objc_setAssociatedObject(collection, &selectionKey, @(selected), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!selected) recordFilterIfKeeping(page, collection, NO);
        if (!page || band.hidden || band.alpha < 0.01) return;
        UIScrollView *list = SGRLibraryListIn(page);
        if (SGRThemeStyle) SGRLibraryThemeList(list);
        if (!list || list.tracking || list.dragging || list.decelerating) return;
        UIView *sort = liveControl(list, kSortID);
        if (sort && CGRectIntersectsRect(SGFrameIn(sort, page), SGFrameIn(band, page)))
            list.contentOffset = CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top);
    })) return;
    objc_setAssociatedObject(chips, &selectionKey, @(filterOn(chips)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// No filter on, or one the clear chip clears.
static BOOL clearable(UICollectionView *chips) {
    return !filterOn(chips) || clearChipIn(chips) != nil;
}

// What VoiceOver reads for a chip: the first name it or a view inside it gives.
static NSString *readOut(UIView *chip) {
    __block NSString *name = nil;
    SGForEachView(chip, ^(UIView *view) {
        if (!name.length) name = view.accessibilityLabel;
    });
    return name;
}

// The first text a label shows under `root`, a hidden one not counting.
static NSString *shownText(UIView *root) {
    if (root.hidden || root.alpha < 0.01) return nil;
    if ([root isKindOfClass:UILabel.class]) {
        NSString *text = [((UILabel *)root).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length) return text;
    }
    for (UIView *sub in root.subviews) {
        NSString *text = shownText(sub);
        if (text) return text;
    }
    return nil;
}

// What the sort row says its order is: the text it shows, else what it reads out.
static NSString *sortName(UIView *sort) {
    NSString *name = shownText(sort);
    if (!name.length) name = sort.accessibilityValue.length ? sort.accessibilityValue : sort.accessibilityLabel;
    return name ?: @"";
}

static void noteSeen(UIView *page, UIView *sort, UIView *toggle) {
    if (sort) objc_setAssociatedObject(page, &kSortSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (toggle) objc_setAssociatedObject(page, &kViewSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL seen(UIView *page, const void *key) {
    return objc_getAssociatedObject(page, key) != nil;
}

typedef NS_ENUM(NSInteger, SGRLibraryView) {
    SGRLibraryViewUnknown,
    SGRLibraryViewList,
    SGRLibraryViewGrid,
};

// Grid while a card of Spotify's grid is on screen, list while an item that is no card is; unknown with no item
// (an empty library, a list still loading), the sort row's own cell not counting as one.
static SGRLibraryView currentView(UIView *page, UIView *sort) {
    UIScrollView *list = SGRLibraryListIn(page);
    if (![list isKindOfClass:UICollectionView.class]) return SGRLibraryViewUnknown;
    BOOL item = NO;
    for (UICollectionViewCell *cell in ((UICollectionView *)list).visibleCells) {
        if (sort && [sort isDescendantOfView:cell]) continue;
        __block BOOL card = NO;
        SGForEachView(cell, ^(UIView *view) {
            if (!card && [view.accessibilityIdentifier isEqualToString:kCardID]) card = YES;
        });
        if (card) return SGRLibraryViewGrid;
        item = YES;
    }
    return item ? SGRLibraryViewList : SGRLibraryViewUnknown;
}

// The page's chips come back, for good on this page.
static void giveUp(UIView *page, NSString *what) {
    SGLog(@"redesign library: %@ not found, the chips stay", what);
    objc_setAssociatedObject(page, &kFailedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [page setNeedsLayout];
}

static BOOL atTop(UIScrollView *list) {
    return list.contentOffset.y <= -list.adjustedContentInset.top + 0.5;
}

// Fires the sort row's control `identifier`: in place while the row is on screen. The list reuses the row away once
// it scrolls out of sight, so a row not on screen is brought back the way the user would bring it back: the list
// scrolls to its top, in sight, and stays there, and the control fires once it is (SGRLibraryCollectionLaidOut), so
// Spotify's sheet or its new view opens over the row it came from.
static void fireRow(UIView *page, NSString *identifier) {
    UIView *control = liveControl(page, identifier);
    if (control) {
        SGRActivate(control);
        return;
    }
    UIScrollView *list = SGRLibraryListIn(page);
    if (!list || atTop(list)) {
        giveUp(page, identifier);
        return;
    }
    objc_setAssociatedObject(list, &kPendingKey, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [list setContentOffset:CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top) animated:!SGRReduceMotion()];
    [list layoutIfNeeded];
}

// What fireRow left for the list, once it is back at its top. A finger on the list before then takes it over, and
// the control is not fired.
static void firePending(UICollectionView *list) {
    NSString *identifier = objc_getAssociatedObject(list, &kPendingKey);
    if (!identifier) return;
    if (list.isTracking) {
        objc_setAssociatedObject(list, &kPendingKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }
    if (!atTop(list)) return;
    objc_setAssociatedObject(list, &kPendingKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    UIView *page = SGRLibraryPageAbove(list);
    UIView *control = page ? liveControl(page, identifier) : nil;
    if (!control) {
        if (page) giveUp(page, identifier);
        return;
    }
    // Out of the list's pass: what the control does (a sheet, the list reloaded in its other view) is not done in
    // the middle of laying the list out.
    dispatch_async(dispatch_get_main_queue(), ^{ SGRActivate(control); });
}

void SGRLibraryCollectionLaidOut(UICollectionView *view) {
    firePending(view);
    static Class listClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ listClass = objc_getClass("_TtC21YourLibrary_CommonKit25YourLibraryCollectionView"); });
    if (listClass && [view isKindOfClass:listClass]) {
        if (view.isTracking || view.isDecelerating) return;
        UIView *page = SGRLibraryPageAbove(view);
        if (!page || objc_getAssociatedObject(page, &kFailedKey)) return;
        BOOL needSort = !seen(page, &kSortSeenKey), needView = !seen(page, &kViewSeenKey);
        if (!needSort && !needView) return;
        UIView *sort = nil, *toggle = nil;
        if (needSort && needView) liveControls(view, &sort, &toggle);
        else if (needSort) sort = liveControl(view, kSortID);
        else toggle = liveControl(view, kViewID);
        noteSeen(page, sort, toggle);
        if (seen(page, &kSortSeenKey) && seen(page, &kViewSeenKey)) [page setNeedsLayout];
        return;
    }
    NSNumber *was = objc_getAssociatedObject(view, &kClearableKey);
    if (!was) return;
    BOOL now = clearable(view);
    if (now == was.boolValue) return;
    objc_setAssociatedObject(view, &kClearableKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [SGRLibraryPageAbove(view) setNeedsLayout];
}

// Clears the filter the way a tap on Spotify's clear chip does: the chips' delegate told the chip was selected.
static void clearFilter(UIView *page) {
    if (SGRLibraryKeepFilter()) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLibrarySavedFilter];
    }
    UICollectionView *chips = chipsIn(filtersOf(page));
    UICollectionViewCell *chip = clearChipIn(chips);
    NSIndexPath *path = chip ? [chips indexPathForCell:chip] : nil;
    id<UICollectionViewDelegate> delegate = chips.delegate;
    if (!path || ![delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
        giveUp(page, @"the clear chip");
        return;
    }
    [delegate collectionView:chips didSelectItemAtIndexPath:path];
}

// The page remembers which family (grid or not) it last matched Spotify's view to, so a layout chosen in Settings
// after the page appeared is matched once on its next pass, and one chosen from the menu, which flips the view
// itself, is not flipped again.
void SGRLibrarySyncLayoutToggleIfNeeded(UIView *page) {
    if (!page || !page.window) return;
    id storedObj = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLibraryLayout];
    if (!SGRLibraryLayoutValid(storedObj)) return;
    BOOL wantGrid = SGRLibraryLayoutIsGrid(SGRLibraryLayoutFromObject(storedObj));
    NSNumber *synced = objc_getAssociatedObject(page, &kLayoutSyncedKey);
    if (synced && synced.boolValue == wantGrid) return;
    UIView *sort = nil, *toggle = nil;
    liveControls(page, &sort, &toggle);
    if (!toggle) return;
    SGRLibraryView view = currentView(page, sort);
    if (view == SGRLibraryViewUnknown) return;
    objc_setAssociatedObject(page, &kLayoutSyncedKey, @(wantGrid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL isGrid = view == SGRLibraryViewGrid;
    if (wantGrid == isGrid) return;
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *owner = weakPage;
        if (owner) fireRow(owner, kViewID);
    });
}

#pragma mark - the menu

static UIImage *symbol(NSString *name) {
    return [UIImage systemImageNamed:name];
}

static UIMenu *section(NSArray<UIMenuElement *> *children) {
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:children];
}

static NSString *layoutTitle(SGRLibraryLayout layout) {
    switch (layout) {
        case SGRLibraryLayoutCompact: return SGL(@"settings.library.layout.compact", @"Compact");
        case SGRLibraryLayoutGrid: return SGL(@"settings.library.menu.grid", @"Grid");
        case SGRLibraryLayoutSmallGrid: return SGL(@"settings.library.layout.small_grid", @"Small grid");
        default: return SGL(@"settings.library.menu.list", @"List");
    }
}

static NSString *layoutSymbol(SGRLibraryLayout layout) {
    switch (layout) {
        case SGRLibraryLayoutCompact: return @"line.3.horizontal";
        case SGRLibraryLayoutGrid: return @"square.grid.2x2";
        case SGRLibraryLayoutSmallGrid: return @"square.grid.3x3";
        default: return @"list.bullet";
    }
}

NSArray<UIMenuElement *> *SGRLibraryMenuElements(UIView *page) {
    // The page looks again first: a filter the chips or the list took on since its last pass may be one the menu
    // cannot clear, and then the chips are back by the time the menu is.
    [page setNeedsLayout];
    [page layoutIfNeeded];

    NSMutableArray<UIMenuElement *> *elements = [NSMutableArray array];
    __weak UIView *weakPage = page;
    UIView *sort = nil, *toggle = nil;
    liveControls(page, &sort, &toggle);
    noteSeen(page, sort, toggle);

    if (seen(page, &kSortSeenKey)) {
        UIAction *action = [UIAction actionWithTitle:SGL(@"settings.library.menu.sort", @"Sort") image:symbol(@"arrow.up.arrow.down")
                                          identifier:nil handler:^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) fireRow(owner, kSortID);
        }];
        NSString *order = sort ? sortName(sort) : nil;
        if (order.length) action.subtitle = order;
        [elements addObject:section(@[action])];
    }

    if (seen(page, &kViewSeenKey)) {
        void (^flip)(UIAction *) = ^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) fireRow(owner, kViewID);
        };
        SGRLibraryView view = currentView(page, sort);
        if (view == SGRLibraryViewUnknown) {
            NSString *toggleName = toggle.accessibilityLabel;
            NSString *title = toggleName.length ? toggleName : SGL(@"settings.library.menu.change_view", @"Change view");
            [elements addObject:section(@[[UIAction actionWithTitle:title image:symbol(@"square.grid.2x2") identifier:nil handler:flip]])];
        } else {
            BOOL currentlyGrid = view == SGRLibraryViewGrid;
            SGRLibraryLayout active = SGRLibraryEffectiveLayout(SGRLibraryLayoutStored(), currentlyGrid);
            NSMutableArray<UIAction *> *views = [NSMutableArray arrayWithCapacity:4];
            for (SGRLibraryLayout option = SGRLibraryLayoutList; option <= SGRLibraryLayoutSmallGrid; option++) {
                BOOL current = option == active;
                BOOL needsToggle = SGRLibraryLayoutIsGrid(option) != currentlyGrid;
                UIAction *action = [UIAction actionWithTitle:layoutTitle(option)
                                                       image:symbol(layoutSymbol(option))
                                                  identifier:nil
                                                     handler:^(UIAction *a) {
                    if (current) return;
                    UIView *owner = weakPage;
                    if (owner) objc_setAssociatedObject(owner, &kLayoutSyncedKey, @(SGRLibraryLayoutIsGrid(option)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    SGSetInt(SGRKeyLibraryLayout, option);
                    [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
                    if (owner && needsToggle) fireRow(owner, kViewID);
                }];
                action.state = current ? UIMenuElementStateOn : UIMenuElementStateOff;
                [views addObject:action];
            }
            [elements addObject:section(views)];
        }
    }

    UICollectionViewCell *chip = clearChipIn(chipsIn(filtersOf(page)));
    if (chip) {
        NSString *spoken = readOut(chip);
        NSString *title = spoken.length ? spoken : SGL(@"settings.library.menu.clear_filter", @"Clear filter");
        UIAction *clear = [UIAction actionWithTitle:title image:symbol(@"xmark") identifier:nil handler:^(UIAction *a) {
            UIView *owner = weakPage;
            if (owner) clearFilter(owner);
        }];
        [elements addObject:section(@[clear])];
    }
    return elements;
}

BOOL SGRLibraryMenuStandsIn(UIView *page, UIView *filters) {
    if (objc_getAssociatedObject(page, &kFailedKey)) return NO;
    UICollectionView *chips = chipsIn(filters);
    if (!chips) return NO;
    // Watched from here on (SGRLibraryCollectionLaidOut), with what it says now.
    BOOL canClear = clearable(chips);
    objc_setAssociatedObject(chips, &kClearableKey, @(canClear), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Looked for until both have been seen; after that the menu looks as it opens.
    if (!seen(page, &kSortSeenKey) || !seen(page, &kViewSeenKey)) {
        UIView *sort = nil, *toggle = nil;
        liveControls(page, &sort, &toggle);
        noteSeen(page, sort, toggle);
        if (!seen(page, &kSortSeenKey) || !seen(page, &kViewSeenKey)) return NO;
    }
    return canClear;
}

UIButton *SGRLibraryMenuButton(UIView *header) {
    UIButton *button = objc_getAssociatedObject(header, &kButtonKey);
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        // Spotify's header glyphs are 24pt in their 48pt buttons; a symbol at 20pt draws that size.
        UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular];
        UIImage *image = [UIImage systemImageNamed:@"line.3.horizontal.decrease" withConfiguration:size];
        [button setImage:image forState:UIControlStateNormal];
        button.tintColor = SGRPrimary();
        // The menu takes the appearance of its button; Spotify's pages are dark whatever the system is.
        button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        button.accessibilityLabel = SGL(@"settings.library.menu.a11y", @"Sort and view");
        button.accessibilityHint = SGL(@"settings.library.menu.hint", @"Sorts the library, changes its view or clears its filter");
        // A glyph that keeps its size at every text size shows larger on a long press, as a bar's buttons do.
        button.showsLargeContentViewer = YES;
        button.largeContentTitle = button.accessibilityLabel;
        button.largeContentImage = image;
        [button addInteraction:[UILargeContentViewerInteraction new]];
        __weak UIView *weakHeader = header;
        button.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            UIView *page = SGRLibraryPageAbove(weakHeader);
            completion(page ? SGRLibraryMenuElements(page) : @[]);
        }]]];
        button.showsMenuAsPrimaryAction = YES;
        objc_setAssociatedObject(header, &kButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.superview != header) [header addSubview:button];
    return button;
}
