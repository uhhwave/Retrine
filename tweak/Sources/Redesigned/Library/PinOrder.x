#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/VitrineDJ/SGDJMessages.h"
#import "SGPinOrder.h"
#import "SGRLibraryFilter.h"
#import "Library.h"

// Local to the installation, not part of a settings export.
static NSString *const kOrders = @"retrine.library.pinOrder";
static NSHashTable *lists;
static dispatch_queue_t updates;
static NSMutableDictionary<NSString *, NSArray<NSString *> *> *orders;
static SGRLibraryRemovals *removedCounts;
static NSArray<NSString *> *wholeOrder;
static SGAccountScope *account;

static void save(NSArray<NSString *> *order) {
    if (!account || [order isEqual:orders[account.key]]) return;
    orders[account.key] = order;
    NSDictionary *snapshot = orders.copy;
    // Defaults observers run synchronously and must never run under the list lock.
    dispatch_async(updates, ^{ [NSUserDefaults.standardUserDefaults setObject:snapshot forKey:kOrders]; });
}

@interface SGPinnedList : NSObject
@property (nonatomic) SGPinList kind;
@property (nonatomic) SGPinHidden hidden;
@property (nonatomic, copy) BOOL (^next)(NSData *);
@property (nonatomic, copy) NSArray<SGPin *> *pins;
@end

static void accountChanged(void) {
    @synchronized (lists) {
        SGAccountScope *current = SGAccountScope.current;
        if (account == current) return;
        if (account) [lists removeAllObjects];
        removedCounts = [SGRLibraryRemovals new];
        account = current;
        wholeOrder = nil;
    }
}

@implementation SGPinnedList {
    NSData *_answer;
}
- (BOOL)take:(NSData *)answer replay:(BOOL)replay {
    @synchronized (self) {
        NSData *changed = nil;
        @synchronized (lists) {
            accountChanged();
            if (replay && (!account || ![lists containsObject:self])) return NO;
            if ([lists containsObject:self]) {
                NSArray<SGPin *> *pins;
                NSArray<NSString *> *complete;
                NSArray *stored = account ? orders[account.key] : nil;
                changed = SGPinOrderAnswer(answer, stored, _hidden, &pins, &complete);
                _answer = answer;
                _pins = pins;
                if (!replay && _kind == SGPinListWhole && complete.count) {
                    wholeOrder = complete;
                    if (stored) save(wholeOrder);
                }
            }
        }
        return _next(changed ?: answer);
    }
}
- (void)replay {
    @synchronized (self) {
        if (_answer) [self take:_answer replay:YES];
    }
}
@end

static void showOrder(void) {
    dispatch_async(updates, ^{
        NSArray *live;
        @synchronized (lists) { live = lists.allObjects; }
        for (SGPinnedList *list in live) [list replay];
    });
}

%hook SPTEsperantoCosmosTransport
- (id)callStream:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(BOOL (^)(NSData *))next {
    if (![method isEqualToString:@"StreamAll"] || ![service isEqualToString:@"spotify.your_library_esperanto.proto.YourLibraryService"]) return %orig;
    BOOL hideLiked = SGFlag(SGRKeyLibraryHideLikedSongs, NO);
    BOOL hideEpisodes = SGFlag(SGRKeyLibraryHideYourEpisodes, NO);
    BOOL hideLocal = SGFlag(SGRKeyLibraryHideLocalFiles, NO);
    BOOL filtering = hideLiked || hideEpisodes || hideLocal;
    SGPinList kind = SGPinListOf(payload);
    if (!filtering && kind == SGPinListOther) return %orig;

    NSData *listKey = filtering ? SGRLibraryFilterListKey(payload) : nil;
    uint64_t skip = filtering ? SGRLibraryRequestSkip(payload) : 0;
    uint64_t priorRemoved = 0;
    __weak SGRLibraryRemovals *history = nil;
    if (listKey) {
        @synchronized (lists) {
            accountChanged();
            history = removedCounts;
            priorRemoved = [removedCounts beforeSkip:skip list:listKey];
        }
        if (priorRemoved > 0) {
            payload = SGRLibraryShiftRequestSkip(payload, priorRemoved) ?: payload;
        }
    }

    BOOL (^display)(NSData *) = next;
    if (filtering) {
        display = ^BOOL(NSData *answer) {
            NSUInteger droppedMain = 0;
            NSData *filtered = SGRLibraryFilterAnswer(answer, hideLiked, hideEpisodes, hideLocal,
                                                      priorRemoved, &droppedMain, NULL);
            if (listKey) {
                @synchronized (lists) { [history record:droppedMain atSkip:skip priorRemoved:priorRemoved list:listKey]; }
            }
            return next(filtered ?: answer);
        };
    }
    SGPinnedList *list = nil;
    if (kind != SGPinListOther) {
        list = [SGPinnedList new];
        list.kind = kind;
        list.hidden = (SGPinHidden){hideLiked, hideEpisodes, hideLocal};
        list.next = display;
        @synchronized (lists) {
            accountChanged();
            [lists addObject:list];
        }
    }

    return %orig(service, method, payload, ^BOOL(NSData *answer) {
        if (![answer isKindOfClass:NSData.class]) return next(answer);
        return list ? [list take:answer replay:NO] : display(answer);
    });
}
%end

static BOOL shows(UIView *view, NSString *name) {
    if (!name.length) return NO;
    if ([view.accessibilityLabel hasPrefix:name]) return YES;
    for (UIView *child in view.subviews) if (shows(child, name)) return YES;
    return NO;
}

static BOOL namedOnScreen(SGPin *pin) {
    if (!pin.name.length || [pin.uri isEqualToString:SGDJPlaylistURI]) return YES;
    for (NSString *kind in @[@"spotify:playlist:", @"spotify:album:", @"spotify:artist:", @"spotify:show:"])
        if ([pin.uri hasPrefix:kind]) return NO;
    return YES;
}

static UIView *pinIcon(UIView *cell) {
    static char kIcon;
    return SGFindIdentifier(cell, @"Components.UI.PinIcon", &kIcon);
}

static BOOL showsPin(UIView *cell) {
    UIView *icon = pinIcon(cell);
    return icon && SGShownUnder(icon, cell);
}

// Filtered and unfiltered lists can both be live. Check the actual visible rows, not just their indexes.
static NSArray<SGPin *> *pinsOf(UICollectionView *view) {
    if (![view.accessibilityIdentifier isEqualToString:SGRLibraryListIdentifier] || !view.numberOfSections) return nil;
    NSMutableArray<NSArray<SGPin *> *> *shown = [NSMutableArray array];
    @synchronized (lists) {
        if (!account || account != SGAccountScope.current) return nil;
        for (SGPinnedList *list in lists) if (list.pins.count > 1) [shown addObject:list.pins];
    }
    NSInteger items = [view numberOfItemsInSection:0];
    NSArray<SGPin *> *found = nil;
    for (NSArray<SGPin *> *pins in shown) {
        if ((NSInteger)pins.count > items || pins.count <= found.count) continue;
        BOOL seen = NO, same = YES;
        for (NSIndexPath *path in view.indexPathsForVisibleItems) {
            if (path.section || path.item >= (NSInteger)pins.count) continue;
            SGPin *pin = pins[path.item];
            UIView *cell = [view cellForItemAtIndexPath:path];
            BOOL matches = shows(cell, pin.name);
            if ((pinIcon(cell) && !showsPin(cell)) || (!matches && !namedOnScreen(pin))) { same = NO; break; }
            if (matches || showsPin(cell)) seen = YES;
        }
        if (seen && same) found = pins;
    }
    return found;
}

static BOOL movePin(NSArray<SGPin *> *pins, NSInteger from, NSInteger to) {
    if (from == to || to < 0 || to >= (NSInteger)pins.count) return NO;
    @synchronized (lists) {
        if (!account || account != SGAccountScope.current) return NO;
        BOOL live = NO;
        for (SGPinnedList *list in lists) if (list.pins == pins) { live = YES; break; }
        if (!live) return NO;
        NSMutableArray *shown = [[pins valueForKey:@"uri"] mutableCopy];
        [shown removeObjectAtIndex:from];
        [shown insertObject:pins[from].uri atIndex:to];
        save(SGPinOrderMoved(orders[account.key] ?: wholeOrder ?: @[], shown, pins[from].uri));
    }
    showOrder();
    return YES;
}

@interface SGPinDrag : NSObject
@property (nonatomic, weak) UICollectionView *source;
@property (nonatomic, strong) NSArray<SGPin *> *pins;
@property (nonatomic) NSInteger from;
@end
@implementation SGPinDrag
@end

static SGPinDrag *dragIn(id<UIDropSession> session) {
    id drag = session.localDragSession.items.firstObject.localObject;
    return [drag isKindOfClass:SGPinDrag.class] ? drag : nil;
}

static BOOL accepts(SGPinDrag *drag, UICollectionView *view, NSIndexPath *path) {
    return drag.source == view && path && !path.section && path.item < (NSInteger)drag.pins.count;
}

%hook _TtC28YourLibrary_YourLibraryXImpl28YourLibraryContentViewBinder
- (NSArray<UIDragItem *> *)collectionView:(UICollectionView *)view itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)path {
    NSArray<SGPin *> *pins = path.section ? nil : pinsOf(view);
    if (path.item >= (NSInteger)pins.count) {
        if (showsPin([view cellForItemAtIndexPath:path])) return @[];
        return %orig;
    }
    SGPinDrag *drag = [SGPinDrag new];
    drag.source = view;
    drag.pins = pins;
    drag.from = path.item;
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[NSItemProvider new]];
    item.localObject = drag;
    return @[item];
}
- (UIDragPreviewParameters *)collectionView:(UICollectionView *)view dragPreviewParametersForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [view cellForItemAtIndexPath:path];
    if (!cell || path.section || path.item >= (NSInteger)pinsOf(view).count) return %orig;
    UIDragPreviewParameters *preview = [UIDragPreviewParameters new];
    preview.backgroundColor = UIColor.secondarySystemBackgroundColor;
    BOOL listRow = cell.bounds.size.width > 200 && showsPin(cell);
    CGRect plate = listRow ? CGRectInset(cell.bounds, 8, 2) : CGRectInset(cell.bounds, -4, -4);
    CGFloat radius = listRow ? 12 : (SGRLibraryLayoutStored() == SGRLibraryLayoutSmallGrid ? 8 : 10);
    preview.visiblePath = [UIBezierPath bezierPathWithRoundedRect:plate cornerRadius:radius];
    return preview;
}
- (BOOL)collectionView:(UICollectionView *)view canHandleDropSession:(id<UIDropSession>)session {
    SGPinDrag *drag = dragIn(session);
    if (drag) return drag.source == view;
    return %orig;
}
- (UICollectionViewDropProposal *)collectionView:(UICollectionView *)view dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)path {
    SGPinDrag *drag = dragIn(session);
    if (!drag) return %orig;
    if (!accepts(drag, view, path)) return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
    return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UICollectionViewDropIntentInsertAtDestinationIndexPath];
}
- (void)collectionView:(UICollectionView *)view performDropWithCoordinator:(id<UICollectionViewDropCoordinator>)coordinator {
    SGPinDrag *drag = dragIn(coordinator.session);
    if (!drag) {
        %orig;
        return;
    }
    NSIndexPath *path = coordinator.destinationIndexPath;
    if (!accepts(drag, view, path)) return;
    if (path.item != drag.from && !movePin(drag.pins, drag.from, path.item)) return;
    [coordinator dropItem:coordinator.items.firstObject.dragItem toItemAtIndexPath:path];
}
%end

static NSArray<SGPin *> *pinsAround(UICollectionViewCell *cell, NSInteger *at) {
    UIView *view = cell.superview;
    while (view && ![view isKindOfClass:UICollectionView.class]) view = view.superview;
    NSIndexPath *path = [(UICollectionView *)view indexPathForCell:cell];
    NSArray<SGPin *> *pins = path && !path.section ? pinsOf((UICollectionView *)view) : nil;
    *at = path.item;
    return *at < (NSInteger)pins.count ? pins : nil;
}

static NSArray<UIAccessibilityCustomAction *> *movesOf(UICollectionViewCell *cell) {
    NSInteger at;
    if (!pinsAround(cell, &at)) return @[];
    __weak UICollectionViewCell *weakCell = cell;
    UIAccessibilityCustomAction *(^action)(NSString *, NSInteger) = ^(NSString *name, NSInteger by) {
        return [[UIAccessibilityCustomAction alloc] initWithName:name actionHandler:^BOOL(UIAccessibilityCustomAction *custom) {
            NSInteger from;
            NSArray<SGPin *> *now = pinsAround(weakCell, &from);
            return movePin(now, from, from + by);
        }];
    };
    return @[action(SGL(@"library.pin.move_earlier", @"Move earlier"), -1), action(SGL(@"library.pin.move_later", @"Move later"), 1)];
}

%hook _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
- (void)layoutSubviews {
    %orig;
    if (!UIAccessibilityIsVoiceOverRunning() && !UIAccessibilityIsSwitchControlRunning()) return;
    static char kMoves;
    UICollectionViewCell *cell = (id)self;
    UIView *item = SGFirstView(cell.contentView, ^BOOL(UIView *view) {
        NSString *name = view.accessibilityIdentifier;
        return view.accessibilityLabel.length && ([name hasSuffix:@".Row.Library"] || [name isEqualToString:@"Shortcut.Card.Home"] || [name isEqualToString:@"Components.UI.CardLibrary"]);
    });
    if (!item) return;
    NSArray *before = objc_getAssociatedObject(item, &kMoves) ?: @[], *ours = movesOf(cell);
    if (!before.count && !ours.count) return;
    NSMutableArray *all = [item.accessibilityCustomActions mutableCopy] ?: [NSMutableArray array];
    [all removeObjectsInArray:before];
    [all addObjectsFromArray:ours];
    item.accessibilityCustomActions = all;
    objc_setAssociatedObject(item, &kMoves, ours, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    lists = [NSHashTable weakObjectsHashTable];
    orders = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kOrders] mutableCopy] ?: [NSMutableDictionary dictionary];
    removedCounts = [SGRLibraryRemovals new];
    updates = dispatch_queue_create("retrine.library.pinOrder", DISPATCH_QUEUE_SERIAL);
    [NSNotificationCenter.defaultCenter addObserverForName:SGAccountDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        accountChanged();
        showOrder();
    }];
    %init;
    SGRequireClasses(@[@"_TtC28YourLibrary_YourLibraryXImpl28YourLibraryContentViewBinder", @"SPTEsperantoCosmosTransport"]);
}
