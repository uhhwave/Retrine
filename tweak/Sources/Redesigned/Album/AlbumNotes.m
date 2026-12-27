#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Album.h"
#import "AlbumNotes.h"
#import "SGREditorial.h"
#import "AlbumSpotifyCounts.h"

static const CGFloat kSide = 20, kVertical = 12;
static char kNotesKey, kFooterNoteKey;
char SGRAlbumNotesCollectionOwnerKey;

SGRAlbumNotesPlace SGRAlbumNotesWhere(void) {
    NSInteger place = SGInt(SGRKeyAlbumNotesPlace, SGRAlbumNotesUnderTracks);
    return place >= SGRAlbumNotesUnderPlay && place <= SGRAlbumNotesOff ? place : SGRAlbumNotesUnderTracks;
}

@implementation SGRAlbumNoteView {
    UILabel *_label;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _label = [UILabel new];
    _label.numberOfLines = 0;
    [self addSubview:_label];
    self.isAccessibilityElement = YES;
    [self addTarget:self action:@selector(openNote) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)updateText {
    NSString *summary = _notes[@"short"], *full = _notes[@"standard"];
    BOOL more = full.length && ![full isEqual:summary];
    UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:self.traitCollection];
    _label.attributedText = SGREditorialPreview(summary, font, more, NO);
    self.userInteractionEnabled = more;
    self.accessibilityLabel = summary;
    self.accessibilityTraits = more ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    self.accessibilityHint = more ? SGL(@"settings.album.notes.open", @"Read the full album note") : nil;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (void)setNotes:(NSDictionary *)notes {
    _notes = [notes copy];
    [self updateText];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (_notes && (![previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory] ||
                   previous.accessibilityContrast != self.traitCollection.accessibilityContrast))
        [self updateText];
}
- (CGFloat)heightForWidth:(CGFloat)width {
    if (!_notes || width <= 2 * kSide) return 0;
    return ceil([_label sizeThatFits:CGSizeMake(width - 2 * kSide, CGFLOAT_MAX)].height) + 2 * kVertical;
}
- (CGSize)intrinsicContentSize {
    return CGSizeMake(UIViewNoIntrinsicMetric, [self heightForWidth:self.superview.bounds.size.width]);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _label.frame = CGRectInset(self.bounds, kSide, kVertical);
}
- (void)openNote {
    if (!self.userInteractionEnabled || ![_notes[@"standard"] length]) return;
    SGRPresentEditorial(SGL(@"settings.album.notes.title", @"Album notes"), _notes[@"standard"]);
}
@end

@interface SGRAlbumNotesState : NSObject
@property (nonatomic) SGRAlbumNotesPlace place;
@property (nonatomic, copy) NSString *identity;
@property (nonatomic, copy) NSString *artist, *album;
@property (nonatomic, weak) UIView *header;
@property (nonatomic, weak) UIView *page;
@property (nonatomic, copy) NSDictionary *edition;
@property (nonatomic, copy) NSDictionary *displayedEdition;
@property (nonatomic, copy) NSString *genre;
@property (nonatomic, copy) dispatch_block_t redrawMetadata;
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, NSDictionary *> *tracks;
@property (nonatomic) NSUInteger explicitTracks;
@property (nonatomic, strong) NSNumber *trackCount, *releaseYear;
@property (nonatomic, strong) SGRAlbumTrackIndex *index;
@property (nonatomic, strong) NSNumber *metadataRating;
@property (nonatomic, copy) NSString *consumptionText;
@property (nonatomic, weak) UICollectionView *trackList;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *itemCounts;
@property (nonatomic) NSUInteger snapshotDepth;
@property (nonatomic) BOOL snapshotInvalidated;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, strong) SGRAlbumNoteView *view;
@property (nonatomic, strong) NSMutableSet<NSString *> *diagnostics;
@end
@implementation SGRAlbumNotesState @end

// Only URI-backed evidence survives reopening. Rows can disappear together during a list reload.
static NSString *lastRatedIdentity;
static SGRAlbumTrackIndex *lastRatedIndex;
static NSNumber *lastRating;

static void noteDiagnostic(SGRAlbumNotesState *state, NSString *event, NSString *detail) {
    NSMutableSet *logged = state.diagnostics;
    if (SGLogFirst(&logged, event))
        SGLog(@"album notes: %@ by %@: %@", state.album ?: @"(pending)", state.artist ?: @"(pending)", detail);
    state.diagnostics = logged;
}

static SGRAlbumNotesState *stateOf(UIView *page) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(page, &kNotesKey);
    if (!state && page) {
        state = [SGRAlbumNotesState new];
        state.page = page;
        state.view = [SGRAlbumNoteView new];
        state.tracks = [NSMutableDictionary dictionary];
        state.edition = @{};
        objc_setAssociatedObject(page, &kNotesKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void placeUnderPlay(UIView *header, SGRAlbumNotesState *state) {
    SGRAlbumNoteView *note = state.view;
    if (!note.notes || SGRAlbumNotesWhere() != SGRAlbumNotesUnderPlay) return;
    // The page's existing scrolling stack owns header/list ordering. Add one
    // self-sizing arranged sibling after the header, not an overlay on its controls.
    for (UIView *element = header; element.superview; element = element.superview) {
        if (![element.superview isKindOfClass:UIStackView.class]) continue;
        UIStackView *stack = (UIStackView *)element.superview;
        NSUInteger index = [stack.arrangedSubviews indexOfObjectIdenticalTo:element];
        if (index == NSNotFound) continue;
        if (note.superview != stack) {
            [note removeFromSuperview];
            [stack insertArrangedSubview:note atIndex:index + 1];
            noteDiagnostic(state, @"header-attached", @"display: Under Play attached after header");
        }
        [note invalidateIntrinsicContentSize];
        return;
    }
    noteDiagnostic(state, @"header-no-stack", @"display deferred: Under Play has no header stack");
}

static NSNumber *metadataYear(NSArray<NSString *> *parts, BOOL *conflict) {
    NSNumber *year = nil;
    static NSRegularExpression *years;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        years = [NSRegularExpression regularExpressionWithPattern:@"(?<![0-9])[0-9]{4}(?![0-9])" options:0 error:nil];
    });
    for (NSString *text in parts) {
        for (NSTextCheckingResult *match in [years matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
            NSNumber *found = @([[text substringWithRange:match.range] integerValue]);
            if (year && ![year isEqual:found]) {
                if (conflict) *conflict = YES;
                return nil;
            }
            year = found;
        }
    }
    return year;
}

static NSNumber *yearInHeader(UIView *header) {
    UIView *metadata = SGRFindByIdentifier(header, @"Components.UI.MetadataRow", NULL);
    NSMutableArray *parts = [NSMutableArray array];
    SGForEachView(metadata, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).text) [parts addObject:((UILabel *)view).text];
    });
    return metadataYear(parts, NULL);
}

static NSString *releaseType(NSArray<NSString *> *parts) {
    static NSRegularExpression *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = [NSRegularExpression regularExpressionWithPattern:
            @"(?:^|[•·‧])\\s*(album|álbum|single|ep|compilation|recopilatorio|sencillo|singolo|"
             "앨범|싱글|컴필레이션|专辑|專輯|单曲|單曲|合辑|合輯|迷你专辑|迷你專輯|альбом|сингл|сборник|"
             "мини-альбом|đĩa đơn|tuyển tập|アルバム|シングル)(?=\\s*(?:$|[•·‧]|[0-9]))"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSString *type = nil;
    for (NSString *part in parts) {
        for (NSTextCheckingResult *match in [types matchesInString:part options:0 range:NSMakeRange(0, part.length)]) {
            if (type) return nil;
            type = [part substringWithRange:[match rangeAtIndex:1]];
        }
    }
    return type;
}

NSString *SGRAlbumJoinedMetadata(NSArray<NSString *> *parts, UIView *page) {
    if (!parts.count) return nil;
    if (!SGRRightToLeft(page)) return [parts componentsJoinedByString:@" "];
    return [NSString stringWithFormat:@"\u200f\u2068%@\u2069", [parts componentsJoinedByString:@"\u2069 \u2068"]];
}

NSString *SGRAlbumMetadataLine(NSArray<NSString *> *parts, UIView *page, UIFont *font, CGFloat width) {
    if (!parts.count) return nil;
    BOOL hideType = SGHidden(SGRKeyAlbumHideType), hideYear = SGHidden(SGRKeyAlbumHideYear);
    BOOL rtl = SGRRightToLeft(page);
    NSString *line = (hideType || hideYear) ? SGRAlbumFilterMetadataLine(parts, hideType, hideYear, rtl) : SGRAlbumJoinedMetadata(parts, page);
    SGRAlbumNotesState *state = objc_getAssociatedObject(page, &kNotesKey);
    BOOL compact = SGFlag(SGRKeyAlbumCompactMetadata, NO);
    NSString *genre = SGFlag(SGRKeyAlbumGenre, NO) ? state.genre : nil;
    if (!compact && !genre) return line;
    BOOL conflict = NO;
    NSNumber *year = metadataYear(parts, &conflict);
    if (conflict) return line;
    NSString *type = compact && year.integerValue > 0 ? releaseType(parts) : nil;
    if (type) {
        if (!hideType && !hideYear) line = SGRAlbumJoinedMetadata(@[type, @"·", year.stringValue], page);
        else if (!hideType && hideYear) line = SGRAlbumJoinedMetadata(@[type], page);
        else if (hideType && !hideYear) line = SGRAlbumJoinedMetadata(@[year.stringValue], page);
        else line = nil;
    }
    if (!genre || !font) return line;
    if (!line.length) return genre;
    NSString *candidate = [NSString stringWithFormat:rtl ? @"\u200f\u2068%@\u2069 · %@" : @"%@ · %@", genre, line];
    if ([candidate rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) return line;
    NSDictionary *attributes = @{NSFontAttributeName:font};
    CGSize size = [candidate sizeWithAttributes:attributes];
    return ceil(size.width) <= width && ceil(size.height) == ceil([line sizeWithAttributes:attributes].height) ? candidate : line;
}

void SGRAlbumDisplayMetadata(NSArray<NSString *> *parts, UIView *page, UIFont *font, CGFloat width,
                             void (^display)(NSString *line)) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(page, &kNotesKey);
    if (state && font && SGFlag(SGRKeyAlbumGenre, NO)) {
        __weak UIView *weakPage = page;
        state.redrawMetadata = ^{
            display(SGRAlbumMetadataLine(parts, weakPage, font, width));
        };
        state.redrawMetadata();
    } else {
        display(SGRAlbumMetadataLine(parts, page, font, width));
    }
}

static void setGenre(SGRAlbumNotesState *state, NSString *genre) {
    if (state.genre == genre || [state.genre isEqual:genre]) return;
    state.genre = genre;
    if (state.redrawMetadata) state.redrawMetadata();
}

static NSNumber *countInText(NSString *consumption) {
    // The consumption owner puts the count before the duration. Korean 9.1.90
    // prefixes the unit ("곡 14개"), unlike the older "14곡" representation.
    if ([consumption hasPrefix:@"곡 "]) consumption = [consumption substringFromIndex:2];
    NSNumberFormatter *numbers = [NSNumberFormatter new];
    numbers.numberStyle = NSNumberFormatterDecimalStyle;
    numbers.locale = NSLocale.currentLocale;
    NSMutableCharacterSet *digits = [NSCharacterSet.decimalDigitCharacterSet mutableCopy];
    [digits addCharactersInString:numbers.groupingSeparator ?: @""];
    NSScanner *scanner = [NSScanner scannerWithString:consumption];
    NSString *countText = nil;
    if ([scanner scanCharactersFromSet:digits intoString:&countText]) {
        NSNumber *count = [numbers numberFromString:countText];
        if (count.integerValue > 0) return count;
    }
    return nil;
}

static void updatePlacement(SGRAlbumNotesState *state) {
    SGRAlbumNotesPlace place = SGRAlbumNotesWhere();
    if (state.place == place) return;
    state.place = place;
    if (!state.view.notes) return;
    [state.view removeFromSuperview];
    SGRAlbumNotesChanged(state.page);
}

static void displayNote(SGRAlbumNotesState *state, NSDictionary *notes) {
    if (state.view.notes == notes || [state.view.notes isEqual:notes]) return;
    state.displayedEdition = notes ? state.edition : nil;
    state.view.notes = notes;
    if (!notes) [state.view removeFromSuperview];
    if (state.place != SGRAlbumNotesOff) SGRAlbumNotesChanged(state.page);
}

// Counters make this independent of the number of tracks already seen. Called
// only for a changed entry, count/year, or album identity, never ordinary layout.
static BOOL updateEdition(SGRAlbumNotesState *state) {
#ifdef SG_ALBUM_NOTES_TEST_PROBE
    extern void SGRAlbumNotesTestDidRecompute(void);
    SGRAlbumNotesTestDidRecompute();
#endif
    NSMutableDictionary *edition = [NSMutableDictionary dictionary];
    NSNumber *count = state.index ? @(state.index.trackCount) : state.trackCount;
    NSNumber *year = state.index.releaseYear ?: state.releaseYear;
    if (count && (!state.trackCount || [state.trackCount isEqual:count])) edition[@"trackCount"] = count;
    if (year && (!state.releaseYear || [state.releaseYear isEqual:year])) edition[@"releaseYear"] = year;
    NSUInteger expected = [edition[@"trackCount"] unsignedIntegerValue];
    BOOL complete = expected > 0 && state.tracks.count == expected;
    NSNumber *rowRating = state.explicitTracks ? @YES : complete ? @NO : nil;
    NSNumber *ratingEvidence = state.metadataRating ?: rowRating;
    if (ratingEvidence && (!rowRating || [rowRating isEqual:ratingEvidence])) edition[@"explicit"] = ratingEvidence;
    // A reload can withdraw row evidence without contradicting the displayed edition.
    // Never feed that edition back into matching the new snapshot.
    NSDictionary *shown = state.displayedEdition;
    if (shown && ((count && ![edition[@"trackCount"] isEqual:shown[@"trackCount"]]) ||
                  (year && ![edition[@"releaseYear"] isEqual:shown[@"releaseYear"]]) ||
                  (ratingEvidence && ![edition[@"explicit"] isEqual:shown[@"explicit"]])))
        displayNote(state, nil);
    // This owner runs only when evidence changes, not on an ordinary layout.
    // Coverage can grow while the effective rating remains unknown or explicit.
    NSString *rating = edition[@"explicit"] ? ([edition[@"explicit"] boolValue] ? @"explicit" : @"clean") : @"unknown";
    SGLog(@"album notes: %@ by %@: rating=%@ seen=%lu/%@ explicitRows=%lu rebuilding=%d",
        state.album ?: @"(pending)", state.artist ?: @"(pending)", rating,
        (unsigned long)state.tracks.count, edition[@"trackCount"] ?: @"unknown",
        (unsigned long)state.explicitTracks, !complete);
    if ([state.edition isEqual:edition]) return NO;
    state.edition = edition;
    return YES;
}

static void detachTrackList(SGRAlbumNotesState *state) {
    if (objc_getAssociatedObject(state.trackList, &SGRAlbumNotesCollectionOwnerKey) == state)
        objc_setAssociatedObject(state.trackList, &SGRAlbumNotesCollectionOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    state.trackList = nil;
}

static void forgetLastRating(void) {
    lastRatedIdentity = nil;
    lastRatedIndex = nil;
    lastRating = nil;
}

static void disableNotes(UIView *page) {
    forgetLastRating();
    SGRAlbumNotesState *state = objc_getAssociatedObject(page, &kNotesKey);
    if (!state) return;
    detachTrackList(state);
    objc_setAssociatedObject(page, &kNotesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    setGenre(state, nil);
    displayNote(state, nil);
    state.page = nil;
}

static BOOL needsEdition(void) {
    return SGRAlbumNotesWhere() != SGRAlbumNotesOff || SGFlag(SGRKeyAlbumGenre, NO);
}

static BOOL acceptsResults(SGRAlbumNotesState *state) {
    if (!state.page) return NO;
    if (needsEdition()) return YES;
    disableNotes(state.page);
    return NO;
}

static void refreshNote(UIView *page, SGRAlbumNotesState *state) {
    NSUInteger generation = ++state.generation;
    setGenre(state, nil);
    if (!needsEdition()) return;
    NSString *reason = !state.identity.length ? @"missing identity" : !state.edition[@"trackCount"] ? @"missing or conflicting Spotify trackCount" :
        !state.edition[@"releaseYear"] ? @"missing or conflicting Spotify releaseYear" : !state.edition[@"explicit"] ? @"unknown Spotify rating" : nil;
    if (reason) {
        noteDiagnostic(state, reason, [@"refuse: " stringByAppendingString:reason]);
        return;
    }
    noteDiagnostic(state, @"catalog-request", @"page evidence ready; requesting shared catalog record (independent of cached motion cover)");
    __weak UIView *weakPage = page;
    __weak SGRAlbumNotesState *weakState = state;
    SGMotionAlbumNotes(state.artist, state.album, state.edition, ^(NSDictionary *metadata) {
        SGRAlbumNotesState *current = weakState;
        if (!weakPage || !acceptsResults(current)) return;
        if (current.generation != generation) {
            noteDiagnostic(current, @"stale-result", @"discard: stale catalog result");
            return;
        }
        setGenre(current, metadata[@"genre"]);
        NSDictionary *notes = metadata[@"short"] ? metadata : nil;
        noteDiagnostic(current, notes ? @"accepted" : @"catalog-refused",
            notes ? @"accept: note ready" : @"refuse: catalog supplied no eligible note (see catalog diagnostic)");
        updatePlacement(current);
        displayNote(current, notes);
        placeUnderPlay(current.header, current);
    });
}

static void loadEdition(SGRAlbumNotesState *state, NSString *uri) {
    NSString *identity = state.identity;
    __weak SGRAlbumNotesState *weakState = state;
    SGRAlbumCountsStore *store = SGRAlbumSpotifyCountsStore();
    [store loadTrackIndex:uri completion:^(SGRAlbumTrackIndex *index) {
        SGRAlbumNotesState *current = weakState;
        if (!acceptsResults(current) || !index || ![current.identity isEqual:identity]) return;
        if (current.index && (![current.index.tracks isEqual:index.tracks] ||
            current.index.trackCount != index.trackCount || ![current.index.releaseYear isEqual:index.releaseYear])) {
            if (current.index == lastRatedIndex) forgetLastRating();
            current.metadataRating = nil;
        }
        current.index = index;
        if (updateEdition(current)) refreshNote(current.page, current);
        [store loadExplicitRating:index completion:^(NSNumber *rating) {
            SGRAlbumNotesState *live = weakState;
            if (!acceptsResults(live) || !rating || live.index != index) return;
            if (index.releaseYear) {
                lastRatedIdentity = identity;
                lastRatedIndex = index;
                lastRating = rating;
            }
            live.metadataRating = rating;
            if (updateEdition(live)) refreshNote(live.page, live);
        }];
    }];
}

static NSMutableDictionary<NSNumber *, NSNumber *> *itemCounts(UICollectionView *list, NSDictionary *known) {
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    for (NSNumber *section in known)
        counts[section] = section.integerValue < list.numberOfSections ? @([list numberOfItemsInSection:section.integerValue]) : @(-1);
    return counts;
}

// Only URI-bound metadata survives a new collection snapshot.
static void resetSnapshot(UIView *page, SGRAlbumNotesState *state, NSString *reason) {
    if (state.snapshotDepth && state.snapshotInvalidated) return;
    state.snapshotInvalidated = state.snapshotDepth > 0;
    SGLog(@"album notes: %@ by %@: reset track evidence: %@", state.album, state.artist, reason);
    [state.tracks removeAllObjects];
    state.explicitTracks = 0;
    state.trackCount = nil;
    state.consumptionText = nil;
    if (updateEdition(state)) refreshNote(page, state);
}

void SGRAlbumNotesObserveSnapshot(UICollectionView *list) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey);
    UIView *page = state.page;
    if (!page || state.trackList != list || state.snapshotDepth) return;
    NSMutableDictionary *counts = itemCounts(list, state.itemCounts);
    if ([state.itemCounts isEqual:counts]) return;
    state.itemCounts = counts;
    resetSnapshot(page, state, @"track section counts changed");
}

void SGRAlbumNotesWillChangeSnapshot(UICollectionView *list) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey);
    UIView *page = state.page;
    if (!page || state.trackList != list) return;
    if (state.snapshotDepth++ == 0) state.snapshotInvalidated = NO;
}

void SGRAlbumNotesWillReload(UICollectionView *list) {
    SGRAlbumNotesWillChangeSnapshot(list);
    SGRAlbumNotesState *state = objc_getAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey);
    if (!state.page || state.trackList != list) return;
    resetSnapshot(state.page, state, @"reloadData");
    [state.itemCounts removeAllObjects];
}

void SGRAlbumNotesWillChangeItems(UICollectionView *list, NSArray<NSIndexPath *> *paths) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey);
    if (!state.page || state.trackList != list) return;
    for (NSIndexPath *path in paths) {
        if (!state.itemCounts[@(path.section)]) continue;
        resetSnapshot(state.page, state, @"track items updated");
        return;
    }
}

void SGRAlbumNotesWillChangeSections(UICollectionView *list, NSIndexSet *sections, BOOL shiftsFollowing) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey);
    if (!state.page || state.trackList != list) return;
    for (NSNumber *section in state.itemCounts.allKeys) {
        if (![sections containsIndex:section.unsignedIntegerValue] &&
            !(shiftsFollowing && sections.firstIndex <= section.unsignedIntegerValue)) continue;
        resetSnapshot(state.page, state, @"track sections updated or shifted");
        [state.itemCounts removeAllObjects];
        return;
    }
}

void SGRAlbumNotesDidChangeSnapshot(UICollectionView *list) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey);
    if (!state.page || state.trackList != list || !state.snapshotDepth) return;
    if (--state.snapshotDepth == 0) {
        // No-op/header/footer batches must not destroy track coverage. Targeted
        // mutation hooks cover same-count track changes; this catches count changes.
        if (state.snapshotInvalidated) state.itemCounts = itemCounts(list, state.itemCounts);
        else SGRAlbumNotesObserveSnapshot(list);
        state.snapshotInvalidated = NO;
        [list setNeedsLayout];
    }
}

NSDictionary *SGRAlbumNotesEdition(UIView *page) {
    SGRAlbumNotesState *state = objc_getAssociatedObject(page, &kNotesKey);
    return state.edition ?: @{};
}

void SGRAlbumNotesUpdate(UIView *header, UIView *page, NSString *artist, NSString *album, NSString *albumURI) {
    if (!page) return;
    if (!needsEdition()) {
        disableNotes(page);
        return;
    }
    SGRAlbumNotesState *state = stateOf(page);
    state.redrawMetadata = nil;
    updatePlacement(state);
    NSString *identity = artist.length && album.length ? [NSString stringWithFormat:@"%@\n%@\n%@", artist, album, albumURI ?: @""] : @"";
    BOOL changedIdentity = ![state.identity isEqual:identity];
    if (changedIdentity) state.diagnostics = nil;
    if (changedIdentity && state.identity.length) {
        displayNote(state, nil);
        [state.tracks removeAllObjects];
        state.explicitTracks = 0;
        state.trackCount = state.releaseYear = nil;
        state.index = nil;
        state.metadataRating = nil;
        state.consumptionText = nil;
        detachTrackList(state);
        state.itemCounts = nil;
        state.snapshotDepth = 0;
        state.snapshotInvalidated = NO;
    }
    if (changedIdentity) {
        state.identity = identity;
        if ([lastRatedIdentity isEqual:identity]) {
            state.index = lastRatedIndex;
            state.metadataRating = lastRating;
        }
    }
    state.artist = artist;
    state.album = album;
    state.header = header;
    if (changedIdentity) {
        noteDiagnostic(state, @"placement", [NSString stringWithFormat:@"placement=%@",
            state.place == SGRAlbumNotesUnderPlay ? @"Under Play" : @"Under tracks"]);
    }
    NSNumber *year = yearInHeader(header);
    BOOL changedYear = year && ![state.releaseYear isEqual:year];
    if (changedYear) state.releaseYear = year;
    if (changedIdentity || changedYear)
        noteDiagnostic(state, year ? @"year-found" : @"year-missing",
            [NSString stringWithFormat:@"Spotify releaseYear=%@ source=header Components.UI.MetadataRow", year ?: @"unknown"]);
    if (changedIdentity || changedYear) {
        BOOL changedEdition = updateEdition(state);
        if (changedIdentity || changedEdition) refreshNote(page, state);
        if (changedIdentity && identity.length && albumURI) loadEdition(state, albumURI);
    }
    placeUnderPlay(header, state);
}

void SGRAlbumNotesObserveCell(UICollectionViewCell *cell) {
    if (!needsEdition()) return;
    UIView *page = SGRAlbumPageOf(cell);
    if (!page) return;
    UIView *content = cell.contentView.subviews.firstObject;
    SGRAlbumNotesState *state = stateOf(page);
    if (state.snapshotDepth) return; // cells may still hold the previous batch's content
    BOOL changed = NO;
    if (SGClassNamed(content.class, @"RetrievalListStructuredData")) {
        UICollectionView *list = nil;
        for (UIView *parent = cell.superview; parent && !list; parent = parent.superview)
            if ([parent isKindOfClass:UICollectionView.class]) list = (UICollectionView *)parent;
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path) {
            noteDiagnostic(state, @"track-no-index", @"track deferred: collection index path unavailable");
            return;
        }
        if (state.trackList != list) {
            if (state.itemCounts.count) resetSnapshot(page, state, @"track collection changed");
            detachTrackList(state);
            state.trackList = list;
            objc_setAssociatedObject(list, &SGRAlbumNotesCollectionOwnerKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            state.itemCounts = [NSMutableDictionary dictionary];
            noteDiagnostic(state, @"track-owner", [NSString stringWithFormat:@"track collection associated: %@", NSStringFromClass(list.class)]);
        }
        if (path.section >= list.numberOfSections || path.item >= [list numberOfItemsInSection:path.section]) return;
        NSNumber *section = @(path.section), *count = @([list numberOfItemsInSection:path.section]);
        NSNumber *oldCount = state.itemCounts[section];
        state.itemCounts[section] = count;
        if (oldCount && ![oldCount isEqual:count]) resetSnapshot(page, state, @"track section count changed at cell");
        UIView *row = SGRFindByIdentifier(content, @"Components.UI.RetrievalRowElementUI_Loaded", NULL)
                   ?: SGRFindByIdentifier(content, @"Components.UI.RetrievalRowElementUI", NULL);
        if (!row) return;
        __block UIView *granularTitle = nil, *loadedTitle = nil;
        __block UIView *subtitle = nil, *granularSubtitle = nil;
        __block BOOL explicit = NO;
        SGForEachView(row, ^(UIView *view) {
            NSString *identifier = view.accessibilityIdentifier;
            if (!granularTitle && [identifier isEqualToString:@"EncoreConsumerMobile.View.Granular.Title"])
                granularTitle = view;
            else if (!subtitle && [identifier isEqualToString:@"RetrievalRowElementUI.Subtitle.Label"])
                subtitle = view;
            else if (!granularSubtitle && [identifier isEqualToString:@"EncoreConsumerMobile.View.Granular.Subtitle"])
                granularSubtitle = view;
            else if (!explicit && ([identifier isEqualToString:@"Components.UI.19andOverIcon"] ||
                                   [identifier isEqualToString:@"Components.UI.ExplicitIcon"]))
                explicit = YES;
            if (!granularTitle && !loadedTitle && SGClassIs(view.class, @"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView"))
                loadedTitle = view;
        });
        NSString *title = SGRFirstLabelText(granularTitle ?: loadedTitle);
        if (!title.length) return; // a placeholder cannot prove clean or erase known evidence
        NSString *artist = SGRFirstLabelText(subtitle ?: granularSubtitle) ?: @"";
        NSDictionary *old = state.tracks[path];
        BOOL sameTrack = [old[@"title"] isEqual:title] && [old[@"artist"] isEqual:artist];
        if (old && !sameTrack) {
            // A same-count replacement/reorder can evade the count signature.
            // Never combine its new title with the old snapshot's other paths.
            resetSnapshot(page, state, @"track title/artist changed at index path");
            old = nil;
        }
        if (sameTrack) explicit |= [old[@"explicit"] boolValue];
        if (sameTrack && explicit == [old[@"explicit"] boolValue]) return;
        // Recycling within the same snapshot leaves prior track evidence intact.
        if ([old[@"explicit"] boolValue]) state.explicitTracks--;
        if (explicit) state.explicitTracks++;
        state.tracks[path] = @{@"title": title, @"artist": artist, @"explicit": @(explicit)};
        changed = YES;
    } else {
        UIView *consumption = SGRFindByIdentifier(content, @"Album.ConsumptionExperience", NULL);
        if (!consumption) return;
        __block NSString *text = nil;
        SGFirstView(consumption, ^BOOL(UIView *v) {
            if (![v isKindOfClass:UILabel.class]) return NO;
            NSString *raw = SGRAlbumUnfilteredLabelText((UILabel *)v);
            if (raw.length) text = raw;
            return text != nil;
        });
        text = text ?: @"";
        if ([state.consumptionText isEqual:text]) return;
        state.consumptionText = text;
        NSNumber *count = countInText(text);
        noteDiagnostic(state, count ? @"count-found" : @"count-missing",
            [NSString stringWithFormat:@"Spotify trackCount=%@ source=Album.ConsumptionExperience text=\"%@\"", count ?: @"unknown", text]);
        if (count && ![state.trackCount isEqual:count]) {
            state.trackCount = count;
            changed = YES;
        }
    }
    if (changed && updateEdition(state)) refreshNote(page, state);
}

CGFloat SGRAlbumNotesFooterHeight(UICollectionViewCell *cell, CGFloat width) {
    SGRAlbumNotesState *state = nil;
    if (SGRAlbumNotesWhere() == SGRAlbumNotesUnderTracks &&
        SGRFindByIdentifier(cell.contentView, @"Album.Copyright", NULL))
        state = objc_getAssociatedObject(SGRAlbumPageOf(cell), &kNotesKey);
    SGRAlbumNoteView *note = state.view.notes ? state.view : nil;
    if (objc_getAssociatedObject(cell, &kFooterNoteKey) != note) {
        SGRAlbumNotesForgetFooter(cell);
        objc_setAssociatedObject(cell, &kFooterNoteKey, note, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!note) return 0;
    if (note.superview != cell) {
        noteDiagnostic(state, @"footer-attached", @"display: Under tracks attached to Album.Copyright");
        [cell addSubview:note];
    }
    return [note heightForWidth:width];
}

void SGRAlbumNotesLayoutFooter(UICollectionViewCell *cell) {
    SGRAlbumNoteView *note = objc_getAssociatedObject(cell, &kFooterNoteKey);
    if (note.superview == cell) {
        CGFloat height = [note heightForWidth:cell.bounds.size.width];
        note.frame = CGRectMake(0, cell.contentView.frame.origin.y - height, cell.bounds.size.width, height);
    }
}

void SGRAlbumNotesForgetFooter(UICollectionViewCell *cell) {
    UIView *note = objc_getAssociatedObject(cell, &kFooterNoteKey);
    if (note.superview == cell) [note removeFromSuperview];
    objc_setAssociatedObject(cell, &kFooterNoteKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
