// Album redesign: everything under the track list dropped but what the album itself says.
//
// Spotify closes an album page with a run of sections the server sends -- more by the artist, related music
// videos, concerts, merch, you might also like -- and more of them whenever it likes. None of them is the
// album. So the rule is not a list of their names, which would be a list in one language that the next
// section walks past: every one of those cells reports no height, and only two are kept.
//
// Tree (trees/clean/album/04.txt:979-2576). Everything under the tracks comes as an Element_List cell whose
// content is an ElementContentView over Album_PageImpl.FooterStructuredData -- the headings, the carousels,
// the merch cards, the 16pt spacers between them, and the two worth keeping:
//
//     Album.ConsumptionExperience   "22 songs • 1hr 24min", the line the Music app puts under a track list
//     Album.Copyright               the © and ℗ lines, which are the label's and stay
//
// The tracks themselves are the same cell class over RetrievalListStructuredData and are never touched here.
//
// A section comes back when its switch is off (AlbumSettings.m). Which one a cell is in is read the way the
// native look's Album.x reads it: the nearest heading above it, by its English or confirmed Korean title.
// More by and You might also like are the same carousel of cards. Unrecognized headings follow the last switch. With every
// switch on, which is how they come, nothing is read and the rule is the one above.
//
// A dropped cell is 0 tall, but what it holds keeps the height it measured at, hidden and cut off by the
// cell: Spotify's content squeezed to 0 with the cell breaks its own required constraints on every layout
// pass, which is what held the main thread where dropped sections scrolled in on Home (2026-09-17). The two
// kept cells are given the gap the spacers used to draw and their content is pinned under it.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefit.h"
#import "Album.h"
#import "AlbumNotes.h"

// Over the album's own line, and between it and the copyright: the spacers they sat between are gone.
static const CGFloat kLead = 16;

static char kSettledKey, kFooterMutationsKey;
static NSHashTable<UICollectionView *> *sg_footerLists;

static inline const void *footerOrigKey(void) { return sel_registerName("sgr_albumFooterOrigText"); }
static inline const void *footerAppliedKey(void) { return sel_registerName("sgr_albumFooterAppliedText"); }

static NSUInteger footerFilterMask(void) {
    return (SGHidden(SGRKeyAlbumHideDate) ? 1u : 0u) |
           (SGHidden(SGRKeyAlbumHideCount) ? 2u : 0u) |
           (SGHidden(SGRKeyAlbumHideLength) ? 4u : 0u) |
           (SGHidden(SGRKeyAlbumHideLabel) ? 8u : 0u);
}

static void recordFooterMutation(UICollectionViewCell *cell, UIView *view) {
    NSMapTable *mutations = objc_getAssociatedObject(cell, &kFooterMutationsKey);
    if (!mutations) {
        mutations = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                         valueOptions:NSPointerFunctionsStrongMemory];
        objc_setAssociatedObject(cell, &kFooterMutationsKey, mutations, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![mutations objectForKey:view]) [mutations setObject:@(view.hidden) forKey:view];
}

static void restoreFooterLabels(UICollectionViewCell *cell) {
    NSMapTable<UIView *, NSNumber *> *mutations = objc_getAssociatedObject(cell, &kFooterMutationsKey);
    if (!mutations) return;
    objc_setAssociatedObject(cell, &kFooterMutationsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *v in mutations.keyEnumerator) {
        v.hidden = [mutations objectForKey:v].boolValue;
        if (![v isKindOfClass:UILabel.class]) continue;
        UILabel *label = (UILabel *)v;
        NSString *orig = objc_getAssociatedObject(label, footerOrigKey());
        if (!orig) continue;
        NSString *applied = objc_getAssociatedObject(label, footerAppliedKey());
        if (applied && ([label.text isEqualToString:applied] || (!label.text && !applied.length))) {
            label.text = orig;
        }
        objc_setAssociatedObject(label, footerOrigKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label, footerAppliedKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void refreshFooterLists(void) {
    for (UICollectionView *list in sg_footerLists.allObjects) {
        NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
        for (UICollectionViewCell *cell in list.visibleCells) {
            UIView *content = cell.contentView.subviews.firstObject;
            if (!SGRAlbumFooterContent(content)) continue;
            NSIndexPath *path = [list indexPathForCell:cell];
            if (!path) continue;
            restoreFooterLabels(cell);
            if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
            [paths addObject:path];
        }
        if (paths.count) SGRRefitItems(list, paths);
    }
}

void SGRAlbumNotesChanged(UIView *page) {
    SGForEachView(page, ^(UIView *view) {
        if (![view isKindOfClass:UICollectionViewCell.class] || !objc_getAssociatedObject(view, &kSettledKey)) return;
        UICollectionViewCell *cell = (UICollectionViewCell *)view;
        if (!SGRFindByIdentifier(cell.contentView, @"Album.Copyright", NULL)) return;
        UIView *parent = cell.superview;
        while (parent && ![parent isKindOfClass:UICollectionView.class]) parent = parent.superview;
        UICollectionView *list = (UICollectionView *)parent;
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path) return;
        SGRRestoreCell(cell, &kSettledKey);
        SGRRefitItems(list, @[path]);
    });
}

// The two the album says about itself, restyled as it is kept: Spotify draws both in white, and under a
// track list they are a footnote, not a line to read. Respects the granular footer hide toggles.
static BOOL isKept(UIView *content, UICollectionViewCell *cell, CGFloat width) {
    UIView *consumption = SGRFindByIdentifier(content, @"Album.ConsumptionExperience", NULL);
    UIView *copyright = consumption ? nil : SGRFindByIdentifier(content, @"Album.Copyright", NULL);
    UIView *kept = consumption ?: copyright;
    if (!kept) return NO;
    if (copyright) {
        BOOL hideLabel = SGHidden(SGRKeyAlbumHideLabel);
        if (hideLabel) {
            CGFloat notesHeight = cell ? SGRAlbumNotesFooterHeight(cell, width) : 0;
            if (notesHeight <= 0) {
                restoreFooterLabels(cell);
                return NO;
            }
            recordFooterMutation(cell, copyright);
            copyright.hidden = YES;
            return YES;
        }
        restoreFooterLabels(cell);
        SGForEachView(copyright, ^(UIView *v) {
            if (![v isKindOfClass:UILabel.class]) return;
            UILabel *label = (UILabel *)v;
            if (![label.textColor isEqual:SGRPageSecondary()]) label.textColor = SGRPageSecondary();
        });
        return YES;
    }
    BOOL hideDate = SGHidden(SGRKeyAlbumHideDate);
    BOOL hideCount = SGHidden(SGRKeyAlbumHideCount);
    BOOL hideLength = SGHidden(SGRKeyAlbumHideLength);
    BOOL filter = hideDate || hideCount || hideLength;
    if (!filter) restoreFooterLabels(cell);
    __block BOOL anyVisible = NO;
    __block BOOL sawLabel = NO;
    SGForEachView(consumption, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)v;
        NSString *original = SGRAlbumUnfilteredLabelText(label);
        if (!original.length) return;
        sawLabel = YES;
        if (![label.textColor isEqual:SGRPageSecondary()]) label.textColor = SGRPageSecondary();
        if (!filter) {
            anyVisible = YES;
            return;
        }
        NSString *filtered = SGRAlbumFilterFooterText(original, hideDate, hideCount, hideLength);
        recordFooterMutation(cell, label);
        objc_setAssociatedObject(label, footerOrigKey(), original, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSString *shownText = filtered ?: @"";
        objc_setAssociatedObject(label, footerAppliedKey(), shownText, OBJC_ASSOCIATION_COPY_NONATOMIC);
        if (![label.text isEqualToString:shownText]) label.text = shownText;
        label.hidden = !filtered.length;
        if (filtered.length) anyVisible = YES;
    });
    return !sawLabel || anyVisible;
}

// The height a settled cell answers at: what it measured plus the gap over it, or nothing at all when dropped.
static CGFloat settledHeight(CGFloat natural, CGFloat lead) {
    return lead > 0 ? natural + lead : 0;
}

// The content laid at `lead` down the cell, at the height it measured at, and the cell sized for both.
// Kept on the cell with the width and the text size it was measured at, so its own passes, which size the
// content to the cell again, do not undo it, and a second ask at that width answers without measuring it.
static void settle(UICollectionViewCell *cell, CGFloat natural, CGFloat lead, CGFloat width, NSString *textSize, NSUInteger mask) {
    UIView *content = cell.contentView;
    objc_setAssociatedObject(cell, &kSettledKey, @[@(natural), @(lead), @(width), textSize ?: @"", @(mask)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRHoldContent(cell, CGRectMake(0, lead, cell.bounds.size.width, natural));
    BOOL dropped = lead == 0;
    if (content.hidden != dropped) content.hidden = dropped;
    if (!cell.clipsToBounds) cell.clipsToBounds = YES;
    cell.accessibilityElementsHidden = dropped;
    SGRAlbumNotesLayoutFooter(cell);
}

#pragma mark - the switches

static const struct { __unsafe_unretained NSString *title, *key; BOOL prefix; __unsafe_unretained NSString *korean; } kSections[] = {
    {@"More by ", SGRKeyAlbumHideMoreBy, YES, @"의 곡 더 보기"},
    {@"Related Music Videos", SGRKeyAlbumHideVideos, NO},
    {@"Concerts", SGRKeyAlbumHideConcerts, NO, @"콘서트"},
    {@"Merch", SGRKeyAlbumHideMerch, NO, @"굿즈"},
    {@"You might also like", SGRKeyAlbumHideYouMightLike, NO, @"이건 어떠세요"},
};
static const NSInteger kOther = sizeof(kSections) / sizeof(kSections[0]);

// What a cell is to the sections, kept per list by index path: a heading's section is its index in kSections
// or kOther.
static const NSInteger kNoHeading = -1, kBoundary = -2;

// Bit i set when section i is switched back on, bit kOther for the rest; read once, as switches are.
static NSUInteger shownSections(void) {
    static NSUInteger shown = NSUIntegerMax;
    if (shown != NSUIntegerMax) return shown;
    shown = 0;
    for (NSInteger i = 0; i < kOther; i++) {
        if (!SGEnabled(kSections[i].key)) shown |= 1u << i;
    }
    if (!SGEnabled(SGRKeyAlbumHideOther)) shown |= 1u << kOther;
    return shown;
}

static NSInteger sectionTitled(NSString *title) {
    for (NSInteger i = 0; i < kOther; i++) {
        NSString *wanted = kSections[i].title;
        BOOL match = kSections[i].prefix
            ? [title.lowercaseString hasPrefix:wanted.lowercaseString]
            : [title caseInsensitiveCompare:wanted] == NSOrderedSame;
        if (match) return i;
        NSString *korean = kSections[i].korean;
        if (korean && (kSections[i].prefix ? [title hasSuffix:korean] : [title isEqual:korean])) return i;
    }
    return kOther;
}

// The section a heading opens, by any of its labels, or kNoHeading. Concerts may come under Spotify's events
// heading (Components.UI.EventsSectionHeadingHome), so any SectionHeadingHome counts.
static NSInteger headingIn(UIView *content) {
    __block BOOL heading = NO;
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    SGForEachView(content, ^(UIView *v) {
        if ([v.accessibilityIdentifier containsString:@"SectionHeadingHome"] ||
            SGClassNamed(v.class, @"SectionHeadingHome")) heading = YES;
        NSString *title = [v isKindOfClass:UILabel.class] ? ((UILabel *)v).text : v.accessibilityLabel;
        if (title.length) [titles addObject:title];
    });
    if (!heading) return kNoHeading;
    for (NSString *title in titles) {
        NSInteger section = sectionTitled(title);
        if (section != kOther) return section;
    }
    return kOther;
}

static char kFooterCellsKey, kFooterRefitKey;

// The nearest heading at or above `path`, or kNoHeading under the album's own line, before anything above it
// is known, or with no list.
static NSInteger sectionOf(NSDictionary<NSIndexPath *, NSNumber *> *cells, NSIndexPath *path) {
    for (NSInteger item = path.item; item >= 0; item--) {
        NSNumber *cell = cells[[NSIndexPath indexPathForItem:item inSection:path.section]];
        if (!cell || cell.integerValue == kBoundary) return kNoHeading;
        if (cell.integerValue != kNoHeading) return cell.integerValue;
    }
    return kNoHeading;
}

static void refitFooter(UICollectionView *list, NSIndexPath *path) {
    NSMutableSet *pending = objc_getAssociatedObject(list, &kFooterRefitKey);
    if (pending) {
        [pending addObject:path];
        return;
    }
    pending = [NSMutableSet setWithObject:path];
    objc_setAssociatedObject(list, &kFooterRefitKey, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionView *current = weakList;
        if (objc_getAssociatedObject(current, &kFooterRefitKey) != pending) return;
        objc_setAssociatedObject(current, &kFooterRefitKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRRefitItems(current, pending.allObjects);
    });
}

// Measured followers marked kNoHeading depend on this gap, up to the next heading or boundary.
static void refitFollowers(UICollectionView *list, NSDictionary *cells, NSIndexPath *path) {
    for (NSInteger item = path.item + 1; ; item++) {
        NSIndexPath *next = [NSIndexPath indexPathForItem:item inSection:path.section];
        if ([cells[next] integerValue] != kNoHeading) break;
        refitFooter(list, next);
    }
}

static BOOL sectionVisible(NSDictionary *cells, NSIndexPath *path) {
    NSInteger section = sectionOf(cells, path);
    return section != kNoHeading && (shownSections() & (1u << section));
}

static void forgetFooterItems(UICollectionView *list, NSArray<NSIndexPath *> *paths, BOOL shifts) {
    NSMutableDictionary *cells = objc_getAssociatedObject(list, &kFooterCellsKey);
    if (!cells) return;
    NSMutableSet *pending = objc_getAssociatedObject(list, &kFooterRefitKey);
    if (!shifts) {
        for (NSIndexPath *path in paths) {
            if (sectionVisible(cells, path)) refitFollowers(list, cells, path);
            [cells removeObjectForKey:path];
            [pending removeObject:path];
        }
        return;
    }
    for (NSIndexPath *path in cells.allKeys) {
        for (NSIndexPath *first in paths) {
            if (path.section != first.section || path.item < first.item) continue;
            [cells removeObjectForKey:path];
            [pending removeObject:path];
            break;
        }
    }
}

static void forgetFooterSections(UICollectionView *list, NSIndexSet *sections, BOOL shifts) {
    NSMutableDictionary *cells = objc_getAssociatedObject(list, &kFooterCellsKey);
    if (!cells) return;
    NSMutableSet *pending = objc_getAssociatedObject(list, &kFooterRefitKey);
    for (NSIndexPath *path in cells.allKeys) {
        if (shifts ? path.section < sections.firstIndex : ![sections containsIndex:path.section]) continue;
        [cells removeObjectForKey:path];
        [pending removeObject:path];
    }
}

// Records what the cell is and answers whether its section is switched back on.
static BOOL shown(UICollectionViewCell *cell, UIView *content, NSIndexPath *path, BOOL kept) {
    NSUInteger switched = shownSections();
    UICollectionView *list = nil;
    for (UIView *v = cell.superview; v && !list; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) list = (UICollectionView *)v;
    }
    if (!switched || !list || !path) return NO;
    NSMutableDictionary *cells = objc_getAssociatedObject(list, &kFooterCellsKey);
    if (!cells) {
        cells = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, &kFooterCellsKey, cells, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [objc_getAssociatedObject(list, &kFooterRefitKey) removeObject:path];
    NSInteger kind = kept ? kBoundary : headingIn(content);
    BOOL previous = sectionVisible(cells, path);
    if (cells[path] && [cells[path] integerValue] == kind) return previous;
    cells[path] = @(kind);
    BOOL visible = sectionVisible(cells, path);
    if (visible != previous) refitFollowers(list, cells, path);
    return visible;
}

static NSMutableSet<NSString *> *sg_loggedMessages;
#define kLogFormat @"redesign album: %@"

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UIView *content = cell.contentView.subviews.firstObject;
    // Cells are reused across kinds, and one settled before can hold a track row now.
    if (!SGRAlbumFooterContent(content) || !SGRAlbumPageOf(cell)) {
        SGRAlbumNotesForgetFooter(cell);
        restoreFooterLabels(cell);
        if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
        return %orig;
    }
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) {
            [sg_footerLists addObject:(UICollectionView *)v];
            break;
        }
    }
    // Asked again at the width and text size it was settled at: the content is pinned, so measuring it again
    // answers another height every pass and the list never settles. Answer what was settled instead, unless
    // what the cell is has changed since -- a switch turned back on, or the content swapped under it.
    NSArray *settled = objc_getAssociatedObject(cell, &kSettledKey);
    NSString *textSize = cell.traitCollection.preferredContentSizeCategory ?: @"";
    NSUInteger mask = footerFilterMask();
    if (settled && ABS(attributes.size.width - [settled[2] doubleValue]) <= 0.5 && [(NSString *)settled[3] isEqual:textSize] &&
        settled.count >= 5 && [settled[4] unsignedIntegerValue] == mask) {
        BOOL kept = [settled[1] doubleValue] > 0;
        // shown() records what the cell is for its section and reads what the switches say, as its own %orig
        // path does on every pass, so re-asking it here costs no more than the measure the cache replaces.
        BOOL stillKept = isKept(content, cell, attributes.size.width);
        BOOL visible = shown(cell, content, attributes.indexPath, stillKept);
        BOOL holds = kept == stillKept && !visible;
        CGFloat notesHeight = SGRAlbumNotesFooterHeight(cell, attributes.size.width);
        if (kept && fabs([settled[1] doubleValue] - (kLead + notesHeight)) > 0.5) holds = NO;
        if (holds) {
            UICollectionViewLayoutAttributes *again = [attributes copy];
            again.size = CGSizeMake(attributes.size.width, settledHeight([settled[0] doubleValue], [settled[1] doubleValue]));
            return again;
        }
        SGRRestoreCell(cell, &kSettledKey);
    }
    BOOL keptNow = isKept(content, cell, attributes.size.width);
    UICollectionViewLayoutAttributes *result = %orig;
    CGFloat natural = MAX(1, result.size.height);
    CGFloat width = attributes.size.width;
    if (keptNow) {
        shown(cell, content, attributes.indexPath, YES);
        CGFloat notesHeight = SGRAlbumNotesFooterHeight(cell, width);
        CGFloat lead = kLead + notesHeight;
        BOOL copyrightHidden = SGHidden(SGRKeyAlbumHideLabel) && SGRFindByIdentifier(content, @"Album.Copyright", NULL) != nil;
        CGFloat bodyHeight = copyrightHidden ? 0 : natural;
        settle(cell, bodyHeight, lead, width, textSize, mask);
        result.size = CGSizeMake(result.size.width, bodyHeight + lead);
        SGLogOnce(&sg_loggedMessages, @"the album's own line and its copyright kept under the tracks", kLogFormat);
    } else if (shown(cell, content, attributes.indexPath, NO)) {
        if (objc_getAssociatedObject(cell, &kSettledKey)) SGRRestoreCell(cell, &kSettledKey);
        SGLogOnce(&sg_loggedMessages, @"a section under the tracks shown, its switch off", kLogFormat);
    } else {
        settle(cell, natural, 0, width, textSize, mask);
        result.size = CGSizeMake(result.size.width, 0);
        SGLogOnce(&sg_loggedMessages, @"the sections under the tracks dropped", kLogFormat);
    }
    return result;
}

// The cell's own passes size the content to the cell again.
- (void)layoutSubviews {
    %orig;
    SGRAlbumNotesObserveCell((UICollectionViewCell *)self);
    NSArray *settled = objc_getAssociatedObject(self, &kSettledKey);
    if (settled) settle((UICollectionViewCell *)self, [settled[0] doubleValue], [settled[1] doubleValue],
                        [settled[2] doubleValue], (NSString *)settled[3],
                        settled.count >= 5 ? [settled[4] unsignedIntegerValue] : footerFilterMask());
}

- (void)prepareForReuse {
    restoreFooterLabels((UICollectionViewCell *)self);
    %orig;
    SGRAlbumNotesForgetFooter((UICollectionViewCell *)self);
    if (objc_getAssociatedObject(self, &kSettledKey)) SGRRestoreCell((UICollectionViewCell *)self, &kSettledKey);
}
%end

%hook UICollectionView
- (void)layoutSubviews {
    if (!objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey)) {
        %orig;
        return;
    }
    SGRAlbumNotesObserveSnapshot((UICollectionView *)self);
    %orig;
}
- (void)reloadData {
    if (objc_getAssociatedObject(self, &kFooterCellsKey)) {
        objc_setAssociatedObject(self, &kFooterCellsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &kFooterRefitKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey)) {
        %orig;
        return;
    }
    SGRAlbumNotesWillReload((UICollectionView *)self);
    %orig;
    SGRAlbumNotesDidChangeSnapshot((UICollectionView *)self);
}
- (void)insertItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    forgetFooterItems((UICollectionView *)self, paths, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, paths);
    %orig;
}
- (void)deleteItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    forgetFooterItems((UICollectionView *)self, paths, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, paths);
    %orig;
}
- (void)reloadItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {
    forgetFooterItems((UICollectionView *)self, paths, NO);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, paths);
    %orig;
}
- (void)moveItemAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (objc_getAssociatedObject(self, &kFooterCellsKey))
        forgetFooterItems((UICollectionView *)self, @[from, to], YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeItems((UICollectionView *)self, @[from, to]);
    %orig;
}
- (void)insertSections:(NSIndexSet *)sections {
    forgetFooterSections((UICollectionView *)self, sections, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, YES);
    %orig;
}
- (void)deleteSections:(NSIndexSet *)sections {
    forgetFooterSections((UICollectionView *)self, sections, YES);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, YES);
    %orig;
}
- (void)reloadSections:(NSIndexSet *)sections {
    forgetFooterSections((UICollectionView *)self, sections, NO);
    if (objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey))
        SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, NO);
    %orig;
}
- (void)moveSection:(NSInteger)from toSection:(NSInteger)to {
    BOOL notes = objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey) != nil;
    if (notes || objc_getAssociatedObject(self, &kFooterCellsKey)) {
        NSIndexSet *sections = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(MIN(from, to), MAX(from, to) - MIN(from, to) + 1)];
        forgetFooterSections((UICollectionView *)self, sections, NO);
        if (notes) SGRAlbumNotesWillChangeSections((UICollectionView *)self, sections, NO);
    }
    %orig;
}
- (void)performBatchUpdates:(void (^)(void))updates completion:(void (^)(BOOL))completion {
    if (!objc_getAssociatedObject(self, &SGRAlbumNotesCollectionOwnerKey)) {
        %orig;
        return;
    }
#ifdef SG_ALBUM_NOTES_TEST_PROBE
    extern void SGRAlbumNotesTestDidWrapBatch(void);
    SGRAlbumNotesTestDidWrapBatch();
#endif
    UICollectionView *list = (UICollectionView *)self;
    SGRAlbumNotesWillChangeSnapshot(list);
    %orig(updates, ^(BOOL finished) {
        SGRAlbumNotesDidChangeSnapshot(list);
        if (completion) completion(finished);
    });
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_footerLists = [NSHashTable weakObjectsHashTable];
    __block NSUInteger lastMask = footerFilterMask();
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPrefsChanged();
            NSUInteger mask = footerFilterMask();
            if (mask == lastMask) return;
            lastMask = mask;
            refreshFooterLists();
        });
    }];
    Class collection = UICollectionView.class;
    Class cell = NSClassFromString(@"_TtC12Element_List18CollectionViewCell");
#ifdef SG_ALBUM_NOTES_TEST_PROBE
    // Run these same hooks against deterministic collection/cell boundaries on
    // the host, without Spotify's classes or UIKit's animated data source.
    collection = NSClassFromString(@"NotesCollection");
    cell = NSClassFromString(@"NotesCell");
#endif
    %init(UICollectionView = collection, _TtC12Element_List18CollectionViewCell = cell);
#ifndef SG_ALBUM_NOTES_TEST_PROBE
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell"]);
#endif
}
