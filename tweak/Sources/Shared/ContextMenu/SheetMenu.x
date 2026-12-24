#import <objc/runtime.h>
#import "Core/SGViewTree.h"
#import "SheetMenu.h"
#import "MenuLayout.h"
#import "SGRContextMenuRows.h"

// 9.2.2's TableBinder supplies priority and list actions around a separate, optional
// signalling row. The action lives on the control produced for the original path.
enum { Priority, Signalling, List, SectionCount };
@interface SGSheetMenu : NSObject
@property (nonatomic, weak) id binder;
@property (nonatomic, copy) NSArray<NSArray *> *paths;
@property (nonatomic, copy) NSDictionary<NSString *, UIAction *> *actions;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *ink;
@property (nonatomic) CGFloat height, titleStart;
@property (nonatomic) CGRect icon;
@property (nonatomic) BOOL installing;
@property (nonatomic, strong) CADisplayLink *discovery;
@end
@implementation SGSheetMenu
- (void)dealloc { [_discovery invalidate]; }
@end

static char kMenu;

BOOL SGSheetMenuRead(UITableView *table) {
    SGSheetMenu *menu = objc_getAssociatedObject(table, &kMenu);
    return menu && menu.binder == table.dataSource;
}

BOOL SGSheetMenuWillReload(UITableView *table) {
    SGSheetMenu *menu = objc_getAssociatedObject(table, &kMenu);
    if (menu.installing) return NO;
    if (menu) objc_setAssociatedObject(table, &kMenu, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

static void reloadPaths(UITableView *table, SGSheetMenu *menu, NSArray *paths) {
    menu.paths = paths;
    menu.installing = YES;
    [table reloadData];
    menu.installing = NO;
}

void SGSheetMenuDidDisappear(UITableView *table) {
    SGSheetMenu *menu = objc_getAssociatedObject(table, &kMenu);
    if (!menu) return;
    // UIKit also caches the filtered section counts and cells across presentations.
    if (menu.paths && menu.binder == table.dataSource) reloadPaths(table, menu, nil);
    objc_setAssociatedObject(table, &kMenu, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSDictionary *readItem(UITableView *table, NSIndexPath *path) {
    SGRSheetRow *row = SGRContextMenuReadRow(table, path, NO);
    return @{@"title": row.title ?: @"", @"identifier": row.identifier ?: @""};
}

// The default layout leaves every Spotify path in place. Only the editor needs
// the offscreen labels, and shared identifiers must be recorded as one group.
@interface SGSheetDiscovery : NSObject
@property (nonatomic, weak) UITableView *table;
@property (nonatomic, copy) NSString *layoutKey;
@property (nonatomic, copy) NSArray<NSIndexPath *> *paths;
@property (nonatomic, strong) NSMutableArray *items;
@property (nonatomic, strong) NSMutableIndexSet *missing;
@end
@implementation SGSheetDiscovery
- (void)readNext:(CADisplayLink *)link {
    UITableView *table = self.table;
    SGSheetMenu *menu = objc_getAssociatedObject(table, &kMenu);
    if (menu.discovery != link || menu.binder != table.dataSource || !table.window) {
        [link invalidate];
        return;
    }
    NSUInteger index = self.missing.firstIndex;
    [self.missing removeIndex:index];
    self.items[index] = readItem(table, self.paths[index]);
    if (self.missing.count) return;
    [link invalidate];
    if (objc_getAssociatedObject(table, &kMenu) == menu) SGRRecordMenuRows(self.layoutKey, @[self.items]);
}
@end

static NSArray *orderedPaths(NSString *layoutKey, NSArray<NSDictionary *> *items, NSArray<NSIndexPath *> *paths, NSDictionary *actions) {
    SGRMenuLayout *layout = SGRMenuLayoutForKey(layoutKey);
    if (!actions.count && SGRMenuLayoutIsDefault(layoutKey, layout)) return nil;
    NSCountedSet *ids = SGRStoredMenuIdentifiers(layoutKey, @[items], nil);
    NSMutableDictionary *slots = [NSMutableDictionary dictionary];
    NSMutableArray *others = [NSMutableArray array];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *item = items[i];
        NSString *key = SGRSpotifyMenuKey(layoutKey, item[@"title"], item[@"identifier"], ids);
        if ([layout[@"hidden"] containsObject:key]) continue;
        if (![layout[@"main"] containsObject:key]) [others addObject:paths[i]];
        else {
            if (!slots[key]) slots[key] = [NSMutableArray array];
            [slots[key] addObject:paths[i]];
        }
    }
    slots[@"spotify"] = others;
    for (NSString *key in actions) slots[key] = @[key];
    NSMutableArray *ordered = [NSMutableArray array];
    for (NSString *key in layout[@"main"]) if (slots[key]) [ordered addObjectsFromArray:slots[key]];
    return ordered.count && ![ordered isEqual:paths] ? ordered : nil;
}

static CGRect leadingFrame(UIView *view, UIView *content) {
    CGRect frame = [view convertRect:view.bounds toView:content];
    if (content.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
        frame.origin.x = CGRectGetWidth(content.bounds) - CGRectGetMaxX(frame);
    return frame;
}

static void measureNeighbor(SGSheetMenu *menu, UITableView *table, NSArray *ordered, NSArray *paths, NSArray *items) {
    NSUInteger slot = [ordered indexOfObjectPassingTest:^BOOL(id row, NSUInteger index, BOOL *stop) {
        return [row isKindOfClass:NSString.class];
    }];
    if (slot == NSNotFound) return;
    NSUInteger nearest = NSNotFound;
    for (UITableViewCell *cell in table.visibleCells) {
        NSIndexPath *path = [table indexPathForCell:cell];
        if (!path || path.section == Signalling) continue;
        NSUInteger index = [ordered indexOfObject:path];
        // Before reload the only visible rows may be ones the layout hides.
        if (index == NSNotFound && nearest < ordered.count) continue;
        NSUInteger distance = index == NSNotFound ? ordered.count : MAX(slot, index) - MIN(slot, index);
        if (!CGRectIsEmpty(menu.icon) && distance >= nearest) continue;
        NSString *title = items[[paths indexOfObject:path]][@"title"];
        UIView *content = cell.contentView;
        UILabel *word = (id)SGFirstView(content, ^BOOL(UIView *view) {
            return [view isKindOfClass:UILabel.class] && SGRContextMenuShows(view) &&
                ((UILabel *)view).enabled && title.length && [((UILabel *)view).text isEqual:title];
        });
        if (!word || CGRectIsEmpty(word.bounds) || CGRectIsEmpty(content.bounds)) continue;
        CGFloat start = CGRectGetMinX(leadingFrame(word, content));
        UIView *glyph = SGFirstView(content, ^BOOL(UIView *view) {
            if (!SGRContextMenuShows(view) || CGRectIsEmpty(view.bounds)) return NO;
            if (![view isKindOfClass:UIImageView.class] && ![view.accessibilityIdentifier isEqual:@"Encore.IconView"] &&
                !SGClassEndsWith(view.class, @"SPTEncoreIconView")) return NO;
            return CGRectGetMaxX(leadingFrame(view, content)) <= start;
        });
        if (!glyph && (distance >= nearest || (!CGRectIsEmpty(menu.icon) && nearest < ordered.count))) continue;
        nearest = distance;
        menu.height = CGRectGetHeight(content.bounds);
        menu.titleStart = start;
        menu.icon = glyph ? leadingFrame(glyph, content) : CGRectZero;
        menu.font = word.font;
        menu.ink = word.textColor;
    }
}

void SGSheetMenuUpdate(UITableView *table, NSString *layoutKey, NSDictionary<NSString *, UIAction *> *actions) {
    id binder = table.dataSource;
    if (![binder isMemberOfClass:%c(_TtCE24ContextMenu_InternalImplO23ContextMenu_InternalAPI15ContextMenuItem11TableBinder)]
        || table.delegate != binder || table.numberOfSections != SectionCount || SGSheetMenuRead(table)) return;
    NSInteger priority = [table numberOfRowsInSection:Priority];
    if (!priority && ![table numberOfRowsInSection:List]) return;
    SGSheetMenu *menu = [SGSheetMenu new];
    menu.binder = binder;
    objc_setAssociatedObject(table, &kMenu, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSMutableArray *items = [NSMutableArray array], *paths = [NSMutableArray array];
    BOOL standard = SGRMenuLayoutIsDefault(layoutKey, SGRMenuLayoutForKey(layoutKey));
    NSSet *visible = standard ? [NSSet setWithArray:table.indexPathsForVisibleRows] : nil;
    NSMutableIndexSet *missing = [NSMutableIndexSet indexSet];
    BOOL readable = NO;
    for (NSInteger section = 0; section < SectionCount; section++) {
        if (section == Signalling) continue;
        for (NSInteger index = 0; index < [table numberOfRowsInSection:section]; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
            NSDictionary *item;
            if (standard && ![visible containsObject:path]) {
                [missing addIndex:paths.count];
                item = @{};
            } else {
                item = readItem(table, path);
                if ([item[@"title"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) readable = YES;
            }
            [paths addObject:path];
            [items addObject:item];
        }
    }
    if (objc_getAssociatedObject(table, &kMenu) != menu) return;
    if (!readable) {
        SGSheetMenuWillReload(table);
        return;
    }
    if (missing.count) {
        SGSheetDiscovery *catalog = [SGSheetDiscovery new];
        catalog.table = table;
        catalog.layoutKey = layoutKey;
        catalog.paths = paths;
        catalog.items = items;
        catalog.missing = missing;
        menu.discovery = [CADisplayLink displayLinkWithTarget:catalog selector:@selector(readNext:)];
        [menu.discovery addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else SGRRecordMenuRows(layoutKey, @[items]);
    NSArray *ordered = orderedPaths(layoutKey, items, paths, actions);
    if (!ordered || objc_getAssociatedObject(table, &kMenu) != menu) return;
    menu.actions = actions;
    measureNeighbor(menu, table, ordered, paths, items);
    if (objc_getAssociatedObject(table, &kMenu) != menu) return;
    NSUInteger first = MIN((NSUInteger)priority, ordered.count);
    reloadPaths(table, menu, @[[ordered subarrayWithRange:NSMakeRange(0, first)], @[],
                              [ordered subarrayWithRange:NSMakeRange(first, ordered.count - first)]]);
    [table invalidateIntrinsicContentSize];
}

static UITableViewCell *actionCell(UITableView *table, NSString *identifier) {
    UITableViewCell *cell = [UITableViewCell new];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.backgroundColor = UIColor.clearColor;
    SGSheetMenu *style = objc_getAssociatedObject(table, &kMenu);
    __weak UITableView *weakTable = table;
    __weak SGSheetMenu *weakMenu = style;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        SGSheetMenu *menu = weakMenu;
        UITableView *live = weakTable;
        if (menu && live.window && menu == objc_getAssociatedObject(live, &kMenu) && menu.binder == live.dataSource)
            [(UIControl *)action.sender sendAction:menu.actions[identifier]];
    }] forControlEvents:UIControlEventPrimaryActionTriggered];
    UILabel *word = [UILabel new];
    UIAction *item = style.actions[identifier];
    word.text = item.title;
    word.font = style.font ?: [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:table.traitCollection];
    word.textColor = style.ink ?: UIColor.labelColor;
    UIImageView *glyph = [UIImageView new];
    glyph.contentMode = UIViewContentModeScaleAspectFit;
    // Installing the symbol first lets an enclosing animation interpolate from UIKit's default tint.
    glyph.tintColor = word.textColor;
    glyph.image = item.image;
    [button addSubview:glyph];
    [button addSubview:word];
    button.accessibilityLabel = word.text;
    button.accessibilityIdentifier = identifier;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    glyph.translatesAutoresizingMaskIntoConstraints = word.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *content = cell.contentView;
    [content addSubview:button];
    CGFloat margin = table.layoutMargins.left;
    CGFloat height = style.height ?: MAX(44, ceil(word.font.lineHeight) + margin);
    CGRect icon = style.icon;
    if (CGRectIsEmpty(icon)) {
        CGFloat side = ceil(word.font.lineHeight);
        icon = CGRectMake(margin, (height - side) / 2, side, side);
    }
    CGFloat start = style.titleStart >= CGRectGetMaxX(icon) ? style.titleStart : CGRectGetMaxX(icon) + margin;
    NSLayoutConstraint *sizing = [button.heightAnchor constraintEqualToConstant:height];
    sizing.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        sizing,
        [glyph.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:CGRectGetMinX(icon)],
        [glyph.centerYAnchor constraintEqualToAnchor:button.centerYAnchor constant:CGRectGetMidY(icon) - height / 2],
        [glyph.widthAnchor constraintEqualToConstant:CGRectGetWidth(icon)],
        [glyph.heightAnchor constraintEqualToConstant:CGRectGetHeight(icon)],
        [word.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:start],
        [word.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-margin],
        [word.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [button.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [button.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [button.topAnchor constraintEqualToAnchor:content.topAnchor],
        [button.bottomAnchor constraintEqualToAnchor:content.bottomAnchor]
    ]];
    return cell;
}

static NSArray *sourcePaths(id binder, UITableView *table, NSInteger section) {
    SGSheetMenu *menu = objc_getAssociatedObject(table, &kMenu);
    return menu.binder == binder && section != Signalling ? menu.paths[section] : nil;
}

%hook _TtCE24ContextMenu_InternalImplO23ContextMenu_InternalAPI15ContextMenuItem11TableBinder
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    NSArray *paths = sourcePaths(self, table, section);
    return paths ? paths.count : %orig;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    NSArray *paths = sourcePaths(self, table, path.section);
    id source = paths ? paths[path.row] : path;
    if ([source isKindOfClass:NSString.class]) return actionCell(table, source);
    return %orig(table, source);
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    NSArray *paths = sourcePaths(self, table, path.section);
    id source = paths ? paths[path.row] : path;
    if ([source isKindOfClass:NSIndexPath.class]) %orig(table, cell, source);
}
%end
