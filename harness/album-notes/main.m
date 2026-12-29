#import "catalog-boundary.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Redesigned/Album/AlbumNotes.h"
#import "Redesigned/Album/AlbumSpotifyCounts.h"
#import "Redesigned/Album/Album.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface MockRetrievalListStructuredDataView : UIView @end
@implementation MockRetrievalListStructuredDataView @end

static NSInteger placement = 1;
static NSUInteger recomputations, pageWalks, batchWraps;
void SGRAlbumNotesTestDidRecompute(void) { recomputations++; }
void SGRAlbumNotesTestDidWrapBatch(void) { batchWraps++; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return placement == -1 ? fallback : placement; }
NSString *SGL(NSString *key, NSString *english) { return [key isEqual:@"menu.more"] ? @"더 보기" : english; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return UIColor.grayColor; }
UIColor *SGRPageSecondary(void) { return UIColor.grayColor; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGEnabled(NSString *key) { return ![key isEqual:SGRKeyAlbumHideConcerts]; }
BOOL SGHidden(NSString *key) { return SGFlag(key, NO); }
void SGPrefsChanged(void) {} // Fixture preferences are read directly, without a cache.
BOOL SGClassNamed(Class cls, NSString *name) { return [NSStringFromClass(cls) containsString:name]; }
BOOL SGClassIs(Class cls, NSString *name) { return [NSStringFromClass(cls) isEqualToString:name]; }
void SGRHoldContent(UICollectionViewCell *cell, CGRect frame) { cell.contentView.frame = frame; }
void SGRRestoreCell(UICollectionViewCell *cell, const void *key) {
    objc_setAssociatedObject(cell, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void SGPresentDark(UIViewController *controller) {}
@interface PresentRecorder : UIViewController
@property (nonatomic, strong) UIViewController *shown;
@end
@implementation PresentRecorder
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    self.shown = controller;
}
@end
static PresentRecorder *presenter;
UIViewController *SGTopController(void) { return presenter; }
static UIView *rowProbe;
static NSUInteger walkVisits, searchVisits;
void SGForEachView(UIView *view, void (^visit)(UIView *)) {
    if (!view) return;
    if (rowProbe == view) walkVisits++;
    visit(view);
    for (UIView *child in view.subviews) SGForEachView(child, visit);
}
NSString *SGRFirstLabelText(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    for (UIView *child in view.subviews) { NSString *text = SGRFirstLabelText(child); if (text.length) return text; }
    return nil;
}
UIView *SGRAlbumPageOf(UIView *view) {
    pageWalks++;
    while (view.superview) view = view.superview;
    return view;
}
UIView *SGFirstView(UIView *view, BOOL (^match)(UIView *)) {
    if (!view) return nil;
    if (rowProbe == view) searchVisits++;
    if (match(view)) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = SGFirstView(sub, match);
        if (found) return found;
    }
    return nil;
}
UIView *SGRFindByIdentifier(UIView *view, NSString *identifier, const void *key) {
    return SGFirstView(view, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:identifier]; });
}

// Spotify supplies each live cell's index path. The same eight cells can carry
// thirty tracks, exactly as recycling does on a long album.
@interface NotesCell : UICollectionViewCell
@property (nonatomic, strong) NSIndexPath *trackPath;
@end
@implementation NotesCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    return [attributes copy];
}
- (void)layoutSubviews {
    [super layoutSubviews];
}
@end
@interface NotesCollection : UICollectionView
@property (nonatomic, copy) NSArray<NSNumber *> *snapshotCounts;
@property (nonatomic, strong) id receivedCompletion;
@end
@implementation NotesCollection
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell { return ((NotesCell *)cell).trackPath; }
- (NSInteger)numberOfSections { return self.snapshotCounts.count; }
- (NSInteger)numberOfItemsInSection:(NSInteger)section { return [self.snapshotCounts[section] integerValue]; }
- (void)layoutSubviews {}
- (void)reloadData {}
- (void)reloadItemsAtIndexPaths:(NSArray<NSIndexPath *> *)paths {}
- (void)reloadSections:(NSIndexSet *)sections {}
- (void)performBatchUpdates:(void (NS_NOESCAPE ^)(void))updates completion:(void (^)(BOOL))completion {
    self.receivedCompletion = completion;
    if (updates) updates();
    if (completion) completion(YES);
}
@end

@interface NotesStack : UIStackView
@property (nonatomic, weak) SGRAlbumNoteView *visibleNote;
@end
@implementation NotesStack
- (void)willRemoveSubview:(UIView *)subview {
    CHECK(subview != self.visibleNote);
    [super willRemoveSubview:subview];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    CHECK([self.visibleNote.notes[@"short"] length] > 0);
}
- (void)expectContinuousNoteDuring:(dispatch_block_t)updates {
    SGRAlbumNoteView *note = (SGRAlbumNoteView *)self.arrangedSubviews[1];
    CHECK([note isKindOfClass:SGRAlbumNoteView.class]);
    self.visibleNote = note;
    [note addObserver:self forKeyPath:@"notes" options:NSKeyValueObservingOptionInitial context:NULL];
    updates();
    [note removeObserver:self forKeyPath:@"notes"];
    CHECK(self.arrangedSubviews[1] == note);
    self.visibleNote = nil;
}
@end

@interface NotesPage : NSObject
@property (nonatomic, strong) UIView *page, *header;
@property (nonatomic, strong) NotesStack *stack;
@property (nonatomic, strong) NotesCollection *list;
@property (nonatomic, strong) NotesCell *footer;
@property (nonatomic, strong) UILabel *count;
@end
@implementation NotesPage @end

static NotesPage *openPage(NSUInteger count, NSString *uri) {
    NotesPage *fixture = [NotesPage new];
    fixture.page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 800)];
    fixture.page.traitOverrides.displayScale = 2;
    fixture.stack = [[NotesStack alloc] initWithFrame:fixture.page.bounds];
    fixture.stack.axis = UILayoutConstraintAxisVertical;
    [fixture.page addSubview:fixture.stack];
    fixture.header = [UIView new];
    [fixture.stack addArrangedSubview:fixture.header];
    UILabel *metadata = [UILabel new];
    metadata.accessibilityIdentifier = @"Components.UI.MetadataRow";
    metadata.text = @"앨범 • 31. 1. 2025";
    [fixture.header addSubview:metadata];
    fixture.list = [[NotesCollection alloc] initWithFrame:CGRectMake(0, 0, 390, 400)
        collectionViewLayout:[UICollectionViewFlowLayout new]];
    fixture.list.snapshotCounts = @[@(count)];
    [fixture.stack addArrangedSubview:fixture.list];
    fixture.footer = [[NotesCell alloc] initWithFrame:CGRectMake(0, 0, 390, 44)];
    [fixture.list addSubview:fixture.footer];
    fixture.count = [UILabel new];
    fixture.count.accessibilityIdentifier = @"Album.ConsumptionExperience";
    fixture.count.text = [NSString stringWithFormat:@"%lu곡 • 1시간 24분", (unsigned long)count];
    [fixture.footer.contentView addSubview:fixture.count];
    SGRAlbumNotesUpdate(fixture.header, fixture.page, @"Fixture Echo", @"Signals", uri);
    return fixture;
}
static NotesPage *makePage(NSUInteger count) {
    NotesPage *fixture = openPage(count, nil);
    [fixture.footer layoutSubviews];
    return fixture;
}
static NotesCell *slot(NotesPage *fixture) {
    NotesCell *cell = [[NotesCell alloc] initWithFrame:CGRectMake(0, 0, 390, 56)];
    [fixture.list addSubview:cell];
    return cell;
}
static UILabel *addTrackLabel(UIView *parent, NSString *identifier, NSString *text) {
    UILabel *label = [UILabel new];
    label.accessibilityIdentifier = identifier;
    label.text = text;
    [parent addSubview:label];
    return label;
}
static void showTrackAt(NotesCell *cell, NSUInteger section, NSUInteger index, NSString *title, NSString *badgeIdentifier) {
    cell.trackPath = [NSIndexPath indexPathForItem:index inSection:section];
    for (UIView *old in cell.contentView.subviews) [old removeFromSuperview];
    UIView *payload = [MockRetrievalListStructuredDataView new];
    [cell.contentView addSubview:payload];
    UIView *row = [UIView new];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    [payload addSubview:row];
    addTrackLabel(row, @"EncoreConsumerMobile.View.Granular.Title", title);
    if (badgeIdentifier) {
        UIView *badge = [UIView new];
        badge.accessibilityIdentifier = badgeIdentifier;
        [row addSubview:badge];
    }
    [cell layoutSubviews];
}
static void showTrack(NotesCell *cell, NSUInteger index, NSString *title, NSString *badgeIdentifier) {
    showTrackAt(cell, 0, index, title, badgeIdentifier);
}

NSURL *SGDataRoot(NSSearchPathDirectory directory) { return CatalogRoot; }

static NSString *const cleanURI = @"spotify:album:0000000000000000000001";
static NSString *const explicitURI = @"spotify:album:0000000000000000000002";
static NSString *const first = @"spotify:track:0000000000000000000001";
static NSString *const last = @"spotify:track:0000000000000000000002";

static SGPBField *ratingEntry(NSString *uri, NSUInteger status, NSString *type, NSArray *fields) {
    NSData *any = SGPBSerialize(@[SGPBString(1, type), SGPBBytes(2, SGPBSerialize(fields))]);
    NSData *entry = SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, status)])),
                                   SGPBString(2, uri), SGPBBytes(3, any)]);
    return SGPBBytes(3, entry);
}

static NSString *const trackType = @"type.googleapis.com/spotify.metadata.Track";
static NSData *ratings(NSArray *entries) {
    NSMutableArray *array = [NSMutableArray arrayWithObject:SGPBVarint(2, 10)];
    [array addObjectsFromArray:entries];
    return SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(array))]);
}

static SGSpotifyMetadataReply replyToBatch;
static NSUInteger spotifyRequests;
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    spotifyRequests++;
    if (body) {
        CHECK([path isEqual:SGSpotifyExtendedMetadataPath]);
        CHECK(SGPBParse(body).count == 2);
        replyToBatch = done;
    } else {
        BOOL clean = [path isEqual:SGSpotifyAlbumMetadataPath(cleanURI)];
        CHECK(clean || [path isEqual:SGSpotifyAlbumMetadataPath(explicitURI)]);
        NSMutableArray *tracks = [NSMutableArray array];
        for (NSUInteger i = 0; i < (clean ? 25 : 21); ++i) [tracks addObject:@{@"uri": first}];
        NSDictionary *album = @{@"date": @{@"year": @2025},
            @"disc": @[@{@"track": tracks}, @{@"track": @[@{@"uri": last}]}]};
        done([NSJSONSerialization dataWithJSONObject:album options:0 error:nil], 200, nil);
    }
    return ^{};
}

static void answerBatch(NSNumber *rating) {
    CatalogWait(^BOOL { return replyToBatch != nil; });
    NSArray *lastFields = rating ? @[SGPBVarint(9, rating.boolValue)] : @[SGPBString(2, @"Second")];
    replyToBatch(ratings(@[ratingEntry(first, 200, trackType, @[SGPBString(2, @"First")]),
                           ratingEntry(last, 200, trackType, lastFields)]), 200, nil);
    replyToBatch = nil;
}

static NotesPage *startGenreLookup(UILabel *rendered) {
    placement = SGRAlbumNotesOff;
    CatalogFlags = @{SGRKeyAlbumCompactMetadata:@YES, SGRKeyAlbumGenre:@YES};
    NotesPage *page = makePage(22);
    [page.header addObserver:page forKeyPath:@"tag" options:0 context:NULL];
    CHECK(object_getClass(page.header) != page.header.class);
    [page.header addSubview:rendered];
    SGRAlbumDisplayMetadata(@[@"앨범 • 31. 1. 2025"], page.page, rendered.font, 300, ^(NSString *line) {
        rendered.text = line;
    });
    showTrack(slot(page), 0, @"First", @"Components.UI.ExplicitIcon");
    CHECK([rendered.text isEqual:@"앨범 · 2025"]);
    return page;
}

static void checkMetadataLine(void) {
    placement = SGRAlbumNotesOff;
    NSArray *parts = @[@"앨범", @"•", @"2025년 1월 31일"];
    UIFont *font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    CHECK([SGRAlbumMetadataLine(parts, nil, font, 300) isEqual:@"앨범 • 2025년 1월 31일"]);
    UIView *rtlPage = [UIView new];
    rtlPage.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    CHECK([SGRAlbumJoinedMetadata((@[@"Album", @"2025"]), rtlPage) isEqual:@"\u200f\u2068Album\u2069 \u20682025\u2069"]);
    NSUInteger requests = spotifyRequests, searches = CatalogSearches;
    CatalogFlags = @{SGRKeyAlbumCompactMetadata:@YES};
    NotesPage *local = openPage(5, cleanURI);
    [local.footer layoutSubviews];
    CHECK(!SGRAlbumNotesEdition(local.page).count && spotifyRequests == requests && CatalogSearches == searches);
    for (NSArray *pair in @[
        @[@[@"Album", @"December 3, 2022"], @"Album · 2022"],
        @[@[@"Single • 2024"], @"Single · 2024"],
        @[@[@"2023年", @"EP"], @"EP · 2023"],
        @[@[@"Álbum · 4 de mayo de 2021"], @"Álbum · 2021"],
        @[@[@"Сингл", @"2020 г."], @"Сингл · 2020"],
        @[@[@"Đĩa đơn", @"2019"], @"Đĩa đơn · 2019"],
        @[@[@"专辑", @"2020年1月"], @"专辑 · 2020"],
        @[@[@"Album", @"Single", @"2022"], @"Album Single 2022"],
        @[@[@"EP", @"2021 • 2022"], @"EP 2021 • 2022"],
        @[@[@"5 songs", @"2022"], @"5 songs 2022"],
        @[@[@"Album"], @"Album"]
    ]) CHECK([SGRAlbumMetadataLine(pair[0], local.page, font, 300) isEqual:pair[1]]);
    CatalogFlags = @{SGRKeyAlbumCompactMetadata:@YES, SGRKeyAlbumGenre:@YES};
    NotesPage *page = makePage(22);
    CHECK([SGRAlbumMetadataLine(parts, page.page, font, 300) isEqual:@"앨범 · 2025"]);
    showTrack(slot(page), 0, @"First", @"Components.UI.ExplicitIcon");
    CHECK([SGRAlbumMetadataLine(parts, page.page, font, 300) isEqual:@"Alternative · 앨범 · 2025"]);
    CHECK([SGRAlbumMetadataLine(parts, page.page, font, 90) isEqual:@"앨범 · 2025"]);
    CHECK(page.stack.arrangedSubviews.count == 2 && CatalogSearches == searches);
    CatalogFlags = @{SGRKeyAlbumGenre:@YES};
    CHECK([SGRAlbumMetadataLine(parts, page.page, font, 360) isEqual:@"Alternative · 앨범 • 2025년 1월 31일"]);
    page.count.text = @"25 songs";
    [page.footer layoutSubviews];
    CHECK([SGRAlbumMetadataLine(parts, page.page, font, 360) isEqual:@"앨범 • 2025년 1월 31일"]);
    CatalogFlags = nil;
    placement = SGRAlbumNotesUnderTracks;
}

static void checkRatingBoundaries(void) {
    SGRAlbumTrackIndex *index = [SGRAlbumTrackIndex fromMetadata:[NSJSONSerialization dataWithJSONObject:
        @{@"disc": @[@{@"track": @[@{@"uri": first}, @{@"uri": last}]}]} options:0 error:nil]];
    SGPBField *one = ratingEntry(first, 200, trackType, @[SGPBVarint(9, 0)]);
    NSArray *omitted = @[SGPBString(2, @"Second")];
    for (NSArray *entries in @[
        @[one],
        @[one, ratingEntry(last, 404, trackType, omitted)],
        @[one, ratingEntry(last, 200, @"type.googleapis.com/spotify.metadata.Album", omitted)],
        @[one, ratingEntry(last, 200, trackType, @[])],
        @[one, ratingEntry(last, 200, trackType, @[SGPBString(9, @"false")])],
        @[one, ratingEntry(last, 200, trackType, @[SGPBVarint(9, 0), SGPBVarint(9, 1)])],
        @[one, ratingEntry(last, 200, trackType, omitted), ratingEntry(last, 200, trackType, @[SGPBVarint(9, 1)])]
    ]) {
        __block BOOL rejected = NO;
        [SGRAlbumSpotifyCountsStore() loadExplicitRating:index completion:^(NSNumber *rating) {
            CHECK(!rating);
            rejected = YES;
        }];
        CatalogWait(^BOOL { return replyToBatch != nil; });
        replyToBatch(ratings(entries), 200, nil);
        replyToBatch = nil;
        CatalogWait(^BOOL { return rejected; });
    }
    puts("album notes: incomplete, non-200, non-Track, empty, malformed and conflicting rating data refused");
}

static void checkIndexRowCoverage(void) {
    placement = SGRAlbumNotesUnderPlay;
    NotesPage *page = openPage(26, cleanURI);
    CatalogWait(^BOOL { return replyToBatch != nil; });
    NotesCell *row = slot(page);
    for (NSUInteger i = 0; i < 25; ++i) showTrack(row, i, @"Clean", nil);
    CHECK(!SGRAlbumNotesEdition(page.page)[@"explicit"]);
    showTrack(row, 25, @"Last", nil);
    CHECK([SGRAlbumNotesEdition(page.page)[@"explicit"] isEqual:@NO]);
    [page.stack expectContinuousNoteDuring:^{
        [page.list reloadData];
        CHECK(!SGRAlbumNotesEdition(page.page)[@"explicit"]);
        SGRAlbumNotesUpdate(page.header, page.page, @"Fixture Echo", @"Signals", cleanURI);
        for (NSUInteger i = 0; i < 26; ++i) showTrack(row, i, @"Clean", nil);
        CHECK([SGRAlbumNotesEdition(page.page)[@"explicit"] isEqual:@NO]);
    }];
    page.count.text = @"27 songs";
    [page.footer layoutSubviews];
    CHECK(!SGRAlbumNotesEdition(page.page)[@"explicit"] && page.stack.arrangedSubviews.count == 2);
    page.count.text = @"26 songs";
    [page.footer layoutSubviews];
    [page.stack expectContinuousNoteDuring:^{
        [page.list reloadData];
        answerBatch(@NO);
        CatalogWait(^BOOL { return [SGRAlbumNotesEdition(page.page)[@"explicit"] isEqual:@NO]; });
    }];
    puts("album notes: cold reload held the note through row and rating recovery; conflicting count refused");
}

static void checkRetainedAlbum(void) {
    placement = SGRAlbumNotesUnderPlay;
    NotesPage *page = openPage(26, cleanURI);
    CatalogWait(^BOOL { return replyToBatch != nil; });
    CHECK([SGRAlbumNotesEdition(page.page)[@"trackCount"] isEqual:@26]);
    // A metadata callback can see the changed preference before the header reflows.
    placement = SGRAlbumNotesOff;
    answerBatch(@NO);
    CatalogWait(^BOOL { return SGRAlbumNotesEdition(page.page).count == 0; });
    CHECK(page.stack.arrangedSubviews.count == 2);

    placement = SGRAlbumNotesUnderPlay;
    SGRAlbumNotesUpdate(page.header, page.page, @"Fixture Echo", @"Signals", cleanURI);
    answerBatch(@NO);
    CatalogWait(^BOOL { return page.stack.arrangedSubviews.count == 3; });
    SGRAlbumNoteView *note = (SGRAlbumNoteView *)page.stack.arrangedSubviews[1];
    CHECK([note.notes[@"short"] isEqual:@"The clean alternate."] && note.userInteractionEnabled);

    NotesPage *reopened = openPage(26, cleanURI);
    CHECK(reopened.stack.arrangedSubviews.count == 3);
    CatalogWait(^BOOL { return replyToBatch != nil; });
    NotesCell *track = slot(reopened);
    for (NSUInteger i = 0; i < 26; ++i) showTrack(track, i, @"Clean", nil);
    [reopened.stack expectContinuousNoteDuring:^{ [reopened.list reloadData]; }];
    answerBatch(@NO);

    placement = SGRAlbumNotesUnderTracks;
    SGRAlbumNotesUpdate(page.header, page.page, @"Fixture Echo", @"Signals", cleanURI);
    CHECK(!note.superview && page.stack.arrangedSubviews.count == 2);
    NotesCell *footer = slot(page);
    UILabel *copyright = [UILabel new];
    copyright.accessibilityIdentifier = @"Album.Copyright";
    [footer.contentView addSubview:copyright];
    CHECK(SGRAlbumNotesFooterHeight(footer, 390) > 0 && note.superview == footer);

    placement = SGRAlbumNotesUnderPlay;
    SGRAlbumNotesUpdate(page.header, page.page, @"Fixture Echo", @"Signals", cleanURI);
    CHECK(page.stack.arrangedSubviews[1] == note && SGRAlbumNotesFooterHeight(footer, 390) == 0);
    showTrack(slot(page), 0, @"First", nil);
    placement = SGRAlbumNotesOff;
    SGRAlbumNotesUpdate(page.header, page.page, @"Fixture Echo", @"Signals", cleanURI);
    CHECK(page.stack.arrangedSubviews.count == 2 && !note.superview);
    CHECK(!note.notes && !note.userInteractionEnabled && !note.accessibilityHint);
    [page.list reloadData];
    [page.footer layoutSubviews];
    CHECK(!SGRAlbumNotesEdition(page.page).count && !replyToBatch);
    puts("album notes: retained album discarded in-flight evidence, resumed, moved and disabled passed");
}

static void checkBeforeScrolling(void) {
    placement = SGRAlbumNotesOff;
    NotesPage *off = openPage(26, cleanURI);
    CHECK(!SGRAlbumNotesEdition(off.page).count);
    placement = SGRAlbumNotesUnderPlay;
    CatalogFlags = @{SGRKeyAlbumCompactMetadata:@YES};
    NotesPage *page = openPage(26, nil);
    UILabel *metadata = (UILabel *)SGRFindByIdentifier(page.header, @"Components.UI.MetadataRow", NULL);
    metadata.text = @"Album";
    SGRAlbumNotesUpdate(page.header, page.page, @"Fixture Echo", @"Signals", cleanURI);
    CHECK([SGRAlbumMetadataLine(@[metadata.text], page.page, nil, 300) isEqual:@"Album"]);
    answerBatch(nil);
    CatalogWait(^BOOL { return page.stack.arrangedSubviews.count == 3; });
    CHECK([SGRAlbumNotesEdition(page.page)[@"releaseYear"] isEqual:@2025]);
    CHECK([SGRAlbumMetadataLine(@[metadata.text], page.page, nil, 300) isEqual:@"Album"]);
    CHECK([SGRAlbumMetadataLine(@[@"Album • May 3, 2024"], page.page, nil, 300) isEqual:@"Album · 2024"]);
    CatalogFlags = nil;
    SGRAlbumNoteView *note = (SGRAlbumNoteView *)page.stack.arrangedSubviews[1];
    CHECK([note.notes[@"short"] isEqual:@"The clean alternate."]);
    UILabel *label = note.subviews.firstObject;
    CHECK([label.text isEqual:@"The clean alternate.\u00a0더 보기"]);
    CHECK([note.accessibilityLabel isEqual:@"The clean alternate."] && note.accessibilityHint.length);
    NSAttributedString *text = label.attributedText;
    CHECK([[text attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:UIColor.grayColor]);
    CHECK([[text attribute:NSForegroundColorAttributeName atIndex:text.length-1 effectiveRange:NULL] isEqual:UIColor.whiteColor]);
    CGFloat narrow = [note heightForWidth:152];
    CHECK(narrow > note.intrinsicContentSize.height);
    note.frame = CGRectMake(0, 0, 152, narrow);
    [note layoutSubviews];
    CHECK(CGRectContainsRect(note.bounds, label.frame));
    CHECK([label sizeThatFits:CGSizeMake(label.bounds.size.width, CGFLOAT_MAX)].height <= label.bounds.size.height);
    showTrack(slot(page), 0, @"Explicit", @"Components.UI.ExplicitIcon");
    CHECK(page.stack.arrangedSubviews.count == 2);
    CHECK(!SGRAlbumNotesEdition(page.page)[@"explicit"]);

    placement = SGRAlbumNotesUnderTracks;
    NotesPage *footerPage = openPage(22, explicitURI);
    answerBatch(@YES);
    NotesCell *footer = slot(footerPage);
    UILabel *copyright = [UILabel new];
    copyright.accessibilityIdentifier = @"Album.Copyright";
    [footer.contentView addSubview:copyright];
    CatalogWait(^BOOL { return SGRAlbumNotesFooterHeight(footer, 152) > 0; });
    CHECK(SGRAlbumNotesFooterHeight(footer, 152) > SGRAlbumNotesFooterHeight(footer, 390));
    CHECK(footerPage.stack.arrangedSubviews.count == 2);
    SGRAlbumNoteView *footerNote = footer.subviews.lastObject;
    CHECK([footerNote.notes[@"short"] isEqual:@"Bright & spare.\n\nA second paragraph."]);
    placement = SGRAlbumNotesUnderPlay;
    NotesPage *returned = openPage(26, cleanURI);
    CatalogWait(^BOOL { return replyToBatch != nil; });
    NotesCell *row = slot(returned);
    for (NSUInteger i = 0; i < 26; ++i) showTrack(row, i, @"Clean", nil);
    [returned.stack expectContinuousNoteDuring:^{ [returned.list reloadData]; }];
    answerBatch(@YES);
    CatalogWait(^BOOL { return [SGRAlbumNotesEdition(returned.page)[@"explicit"] isEqual:@YES]; });
    CHECK(returned.stack.arrangedSubviews.count == 2);
    placement = SGRAlbumNotesUnderTracks;
    puts("album notes: A-B-A reload preserved the note until a conflicting rating arrived");
    puts("album notes: pre-scroll clean and explicit editions, both placements, localized inline action and wrapping passed");
}

static Class deviceClass(NSString *name, Class base) {
    Class cls = NSClassFromString(name);
    if (!cls) { cls = objc_allocateClassPair(base, name.UTF8String, 0); objc_registerClassPair(cls); }
    return cls;
}

@interface FooterLayout : UICollectionViewCompositionalLayout
@property (nonatomic, copy) NSArray<NSIndexPath *> *invalidated;
@end
@implementation FooterLayout
- (void)invalidateLayoutWithContext:(UICollectionViewLayoutInvalidationContext *)context {
    if (context.invalidatedItemIndexPaths.count) self.invalidated = context.invalidatedItemIndexPaths;
}
@end

static CGFloat footerHeight(NotesCell *cell) {
    UICollectionViewLayoutAttributes *attributes = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:cell.trackPath];
    attributes.size = cell.bounds.size;
    return [cell preferredLayoutAttributesFittingAttributes:attributes].size.height;
}

static void checkFooterHeadingReload(void) {
    FooterLayout *layout = [[FooterLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
        return nil;
    }];
    NotesCollection *list = [[NotesCollection alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    list.snapshotCounts = @[@2];
    NotesCell *heading = [[NotesCell alloc] initWithFrame:CGRectMake(0, 0, 390, 44)];
    NotesCell *follower = [[NotesCell alloc] initWithFrame:CGRectMake(0, 0, 390, 96)];
    heading.trackPath = [NSIndexPath indexPathForItem:0 inSection:0];
    follower.trackPath = [NSIndexPath indexPathForItem:1 inSection:0];
    for (NotesCell *cell in @[heading, follower]) {
        [list addSubview:cell];
        [cell.contentView addSubview:[deviceClass(@"MockAlbum_PageImpl20FooterStructuredData", UIView.class) new]];
    }
    UILabel *label = [UILabel new];
    label.accessibilityIdentifier = @"Components.UI.SectionHeadingHome";
    [heading.contentView.subviews.firstObject addSubview:label];
    CHECK(footerHeight(follower) == 0);
    for (NSString *title in @[@"Concerts", @"Merch"]) {
        layout.invalidated = nil;
        [list performBatchUpdates:^{
            [list reloadItemsAtIndexPaths:@[heading.trackPath]];
        } completion:nil];
        label.text = title;
        footerHeight(heading);
        __block BOOL drained = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
        CatalogWait(^BOOL { return drained; });
        CHECK([layout.invalidated containsObject:follower.trackPath]);
        CHECK(footerHeight(follower) == ([title isEqual:@"Concerts"] ? 96 : 0));
    }
}

static UIView *loadedTitleView(void) {
    return [deviceClass(@"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView", UIView.class) new];
}

static void checkTrackEvidence(void) {
    NotesPage *fixture = makePage(2);
    NotesCell *cell = slot(fixture);
    showTrack(cell, 0, @"Song", @"Components.UI.19andOverIcon");
    UIView *payload = cell.contentView.subviews.firstObject;
    UIView *row = payload.subviews.firstObject;
    for (UIView *child in row.subviews) [child removeFromSuperview];
    UIView *unrelated = [deviceClass(@"UnrelatedTitleView", UIView.class) new];
    [row addSubview:unrelated];
    addTrackLabel(unrelated, nil, @"Wrong title");
    UIView *fallback = loadedTitleView();
    [row addSubview:fallback];
    UILabel *fallbackLabel = addTrackLabel(fallback, nil, @"Song");
    [cell layoutSubviews];
    CHECK([SGRAlbumNotesEdition(fixture.page)[@"explicit"] isEqual:@YES]);
    fallbackLabel.text = @"Other song";
    [cell layoutSubviews];
    CHECK(SGRAlbumNotesEdition(fixture.page)[@"explicit"] == nil);

    UIView *loading = [UIView new];
    loading.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI";
    [payload insertSubview:loading atIndex:0];
    UILabel *loadingTitle = addTrackLabel(loading, @"EncoreConsumerMobile.View.Granular.Title", @"Loading");
    addTrackLabel(row, @"EncoreConsumerMobile.View.Granular.Subtitle", @"Wrong artist");
    UILabel *title = addTrackLabel(row, @"EncoreConsumerMobile.View.Granular.Title", @"Song");
    UILabel *artist = addTrackLabel(row, @"RetrievalRowElementUI.Subtitle.Label", @"Artist");
    addTrackLabel(row, title.accessibilityIdentifier, @"Later song");
    addTrackLabel(row, artist.accessibilityIdentifier, @"Later artist");
    UIView *badge = [UIView new];
    badge.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
    badge.hidden = YES;
    [row addSubview:badge];
    [cell layoutSubviews];
    CHECK([SGRAlbumNotesEdition(fixture.page)[@"explicit"] isEqual:@YES]);
    [badge removeFromSuperview];

    // The first child is below the row lookup and outside either label extraction.
    rowProbe = unrelated;
    walkVisits = searchVisits = 0;
    NSUInteger before = recomputations;
    SGRAlbumNotesObserveCell(cell);
    rowProbe = nil;
    CHECK(walkVisits == 1 && searchVisits == 0);
    CHECK(recomputations == before);
    title.text = @"";
    [cell layoutSubviews];
    CHECK([SGRAlbumNotesEdition(fixture.page)[@"explicit"] isEqual:@YES]);
    [row removeFromSuperview];
    loadingTitle.text = @"Song";
    UILabel *loadingArtist = addTrackLabel(loading, @"EncoreConsumerMobile.View.Granular.Subtitle", @"Artist");
    [cell layoutSubviews];
    CHECK([SGRAlbumNotesEdition(fixture.page)[@"explicit"] isEqual:@YES]);
    loadingArtist.text = @"Replacement";
    [cell layoutSubviews];
    CHECK(SGRAlbumNotesEdition(fixture.page)[@"explicit"] == nil);
    puts("album notes: exact fallback, row and label priorities, placeholder, artist replacement; one evidence walk, no repeated searches");
}

// Structure recorded on Korean 9.1.90: the loaded TitleView has no Granular
// identifier; its label and explicit badge remain evidence even when dimmed.
static void showDeviceTrack(NotesCell *cell) {
    object_setClass(cell, deviceClass(@"_TtC12Element_List18CollectionViewCell", NotesCell.class));
    cell.trackPath = [NSIndexPath indexPathForItem:5 inSection:0];
    UIView *payload = [deviceClass(@"_TtGC13Element_UIKit18ElementContentViewV12Element_List14ItemIdentifierGCS_14AnyBaseElementOC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateViewP10$10acf475c27RetrievalListStructuredDataOS_9NeedsData__", UIView.class) new];
    [cell.contentView addSubview:payload];
    UIView *row = [deviceClass(@"_TtGC27ListUXPlatform_ListSwipeKit9SwipeViewOV36CreativeWorkPlatform_RetrievalRowKit19RetrievalRowElement5Event_", UIView.class) new];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    [payload addSubview:row];
    UIView *title = loadedTitleView();
    [row addSubview:title];
    UIView *encore = [deviceClass(@"SPTEncoreLabel", UIView.class) new];
    encore.accessibilityIdentifier = @"Encore.Label";
    [title addSubview:encore];
    UILabel *text = [UILabel new];
    text.accessibilityIdentifier = @"Encore.Label-internal";
    text.text = @"Escape From LA";
    text.alpha = .30;
    [encore addSubview:text];
    UIView *badges = [deviceClass(@"_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView", UIView.class) new];
    badges.alpha = .30;
    [row addSubview:badges];
    UIView *badge = [deviceClass(@"_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge", UIView.class) new];
    badge.accessibilityIdentifier = @"Components.UI.19andOverIcon";
    [badges addSubview:badge];
    UILabel *artist = [UILabel new];
    artist.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label";
    artist.text = @"The Weeknd";
    [row addSubview:artist];
    [cell layoutSubviews];
}

@interface NSLocale (NotesFixtureLocale)
+ (NSLocale *)notesFixtureCurrentLocale;
@end
@implementation NSLocale (NotesFixtureLocale)
+ (NSLocale *)notesFixtureCurrentLocale { return [NSLocale localeWithLocaleIdentifier:@"en_US"]; }
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        method_exchangeImplementations(class_getClassMethod(NSLocale.class, @selector(currentLocale)),
                                       class_getClassMethod(NSLocale.class, @selector(notesFixtureCurrentLocale)));
        CHECK(argc == 2);
        CatalogStart(@(argv[1]));
        CHECK(([@{@"album\n4\nthe weeknd\nafter hours":
            @{@"url": @"https://fixture.invalid/after-hours/clip.mp4", @"at": NSDate.date}}
            writeToURL:SGMotionTestAlbumAnswersFile() atomically:YES]));
        NSArray *records = CatalogFixture[@"results"][@"albums"][@"data"];
        NSDictionary *edition = @{@"trackCount": @22, @"releaseYear": @2025, @"explicit": @YES};
        NSDictionary *deluxe = @{@"trackCount": @26, @"releaseYear": @2025, @"explicit": @YES};
        NSDictionary *notes = SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", edition);
        CHECK([notes[@"short"] isEqual:@"Bright & spare.\n\nA second paragraph."]);
        NSMutableDictionary *genreOnly = [records[0][@"attributes"] mutableCopy];
        [genreOnly removeObjectForKey:@"editorialNotes"];
        NSArray *noNotes = @[@{@"attributes":genreOnly}];
        CHECK([SGMotionAlbumNotesIn(noNotes, @"Fixture Echo", @"Signals", edition)[@"genre"] isEqual:@"Alternative"]);
        genreOnly[@"genreNames"] = @[@" Music ", @"Musique", @"Música", @"音楽", @"音乐", @"음악", @"Музыка", @"Nhạc"];
        CHECK(!SGMotionAlbumNotesIn(noNotes, @"Fixture Echo", @"Signals", edition));
        NSMutableDictionary *singleNoteRecord = [genreOnly mutableCopy];
        NSArray *oneForm = @[@{@"attributes":singleNoteRecord}];
        singleNoteRecord[@"editorialNotes"] = @{@"short":@"Brief only."};
        NSDictionary *brief = SGMotionAlbumNotesIn(oneForm, @"Fixture Echo", @"Signals", edition);
        CHECK([brief[@"short"] isEqual:@"Brief only."] && [brief[@"standard"] isEqual:@"Brief only."]);
        singleNoteRecord[@"editorialNotes"] = @{@"standard":@"<p>First paragraph.</p><p>More detail.</p>"};
        NSDictionary *whole = SGMotionAlbumNotesIn(oneForm, @"Fixture Echo", @"Signals", edition);
        CHECK([whole[@"short"] isEqual:@"First paragraph."] && [whole[@"standard"] isEqual:@"First paragraph.\n\nMore detail."]);
        CHECK([notes[@"standard"] isEqual:@"A full account of the record.\n\n“Signals” — in detail.\n\nAnother line."]);
        CHECK([SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals (Deluxe)", deluxe)[@"short"] isEqual:@"The expanded edition."]);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals (Remastered)", edition) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Someone Else", @"Signals", edition) == nil);
        CHECK(SGMotionAlbumNotesIn([records arrayByAddingObject:records[0]], @"Fixture Echo", @"Signals", edition) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Quiet", edition) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"trackCount": @26}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"trackCount": @22, @"releaseYear": @2024}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"releaseYear": @2025, @"explicit": @NO}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"releaseYear": @2025}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"trackCount": @22}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"trackCount": @22, @"releaseYear": @2025}) == nil);
        CHECK(SGMotionAlbumNotesIn(@[records[0]], @"Fixture Echo", @"Signals", @{@"trackCount": @22, @"releaseYear": @2025}) == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", @{@"trackCount": @22, @"releaseYear": @2025, @"explicit": @NO}) == nil);
        CHECK([SGMotionEditorialText(@"<p>&lt;b&gt; &#x1F3B5; &quot;music&quot;</p><script>bad()</script><p>Next&nbsp;line</p>")
               isEqual:@"<b> 🎵 \"music\"\n\nNext line"]);
        CHECK(SGMotionEditorialText(NSNull.null) == nil);
        CHECK(SGMotionEditorialText([@"x" stringByPaddingToLength:65537 withString:@"x" startingAtIndex:0]) == nil);

        placement = -1; CHECK(SGRAlbumNotesWhere() == SGRAlbumNotesUnderTracks);
        placement = 0; CHECK(SGRAlbumNotesWhere() == SGRAlbumNotesUnderPlay);
        placement = 1; CHECK(SGRAlbumNotesWhere() == SGRAlbumNotesUnderTracks);
        placement = 2; CHECK(SGRAlbumNotesWhere() == SGRAlbumNotesOff);
        placement = 42; CHECK(SGRAlbumNotesWhere() == SGRAlbumNotesUnderTracks);
        placement = 1;

        __block NSUInteger done = 0;
        UILabel *rendered = [UILabel new];
        NotesPage *genrePage = startGenreLookup(rendered);
        // Only Deluxe has a unique title. The two plain Signals releases cannot be
        // distinguished by the presence of motion, but their notes have edition facts.
        SGMotionAlbumCover(@"Fixture Echo", @"Signals (Deluxe)", 720, ^(NSURL *file) {
            CHECK([file.path isEqual:@"/fixture/clip.mp4"]); done++;
        });
        SGMotionAlbumNotes(@"Fixture Echo", @"Signals", edition, ^(NSDictionary *value) {
            CHECK([value[@"short"] isEqual:@"Bright & spare.\n\nA second paragraph."]); done++;
        });
        CatalogWait(^BOOL { return done == 2 && [rendered.text isEqual:@"Alternative · 앨범 · 2025"]; });
        genrePage.count.text = @"25 songs";
        [genrePage.footer layoutSubviews];
        CHECK([rendered.text isEqual:@"앨범 · 2025"]);
        [genrePage.header removeObserver:genrePage forKeyPath:@"tag"];
        CatalogFlags = nil;
        placement = SGRAlbumNotesUnderTracks;
        puts("album metadata: KVO header received uncached genre and invalidation without a layout pass");
        CHECK(CatalogSearches == 1);
        __block BOOL ambiguous = NO;
        SGMotionAlbumCover(@"Fixture Echo", @"Signals", 720, ^(NSURL *file) {
            CHECK(file == nil); ambiguous = YES;
        });
        CatalogWait(^BOOL { return ambiguous; });
        SGMotionAlbumNotes(@"Fixture Echo", @"Signals (Deluxe)", deluxe, ^(NSDictionary *value) {
            CHECK([value[@"short"] isEqual:@"The expanded edition."]); done++;
        });
        CHECK(done == 3 && CatalogSearches == 1);
        checkMetadataLine();
        checkRatingBoundaries();
        checkIndexRowCoverage();
        checkRetainedAlbum();
        checkBeforeScrolling();

        // The production Logos hooks, not a duplicate implementation, run on
        // these fixture classes. Unowned collections must forward unchanged.
        NotesCollection *unrelated = [[NotesCollection alloc] initWithFrame:CGRectZero
            collectionViewLayout:[UICollectionViewFlowLayout new]];
        CHECK(objc_getAssociatedObject(unrelated, &SGRAlbumNotesCollectionOwnerKey) == nil);
        __block BOOL updatesRan = NO, completionRan = NO;
        void (^completion)(BOOL) = ^(BOOL finished) { completionRan = finished; };
        pageWalks = batchWraps = 0;
        [unrelated layoutSubviews];
        [unrelated reloadData];
        [unrelated performBatchUpdates:^{ updatesRan = YES; } completion:completion];
        CHECK(pageWalks == 0 && batchWraps == 0);
        CHECK(updatesRan && completionRan && unrelated.receivedCompletion == completion);

        NotesPage *longAlbum = makePage(30);
        NSMutableArray<NotesCell *> *slots = [NSMutableArray array];
        for (NSUInteger index = 0; index < 8; index++) [slots addObject:slot(longAlbum)];
        for (NSUInteger index = 0; index < 30; index++) {
            showTrack(slots[index % 8], index, [NSString stringWithFormat:@"Track %lu", (unsigned long)index], nil);
            if (index < 29) CHECK(SGRAlbumNotesEdition(longAlbum.page)[@"explicit"] == nil);
        }
        CHECK([SGRAlbumNotesEdition(longAlbum.page)[@"explicit"] isEqual:@NO]);
        NSUInteger before = recomputations;
        for (NSUInteger index = 0; index < 100; index++) [slots[index % 8] layoutSubviews];
        CHECK(recomputations == before);
        // A title replacement at a known path invalidates the whole snapshot,
        // even without a reload notification or item-count change.
        showTrack(slots[0], 0, @"Replacement", nil);
        CHECK(SGRAlbumNotesEdition(longAlbum.page)[@"explicit"] == nil);
        [longAlbum.footer layoutSubviews];
        showTrack(slots[1], 1, @"Track 1", nil);
        CHECK(SGRAlbumNotesEdition(longAlbum.page)[@"explicit"] == nil);

        // Inserting a disc header shifts C into a previously unseen index.
        // Without snapshot invalidation, old A/B/C plus shifted C falsely cover
        // all four tracks before the explicit D has ever been seen.
        NotesPage *shifted = makePage(4);
        NotesCell *shiftSlot = slot(shifted);
        showTrack(shiftSlot, 0, @"A", nil);
        showTrack(shiftSlot, 1, @"B", nil);
        showTrack(shiftSlot, 2, @"C", nil);
        shifted.list.snapshotCounts = @[@5];
        [shifted.list layoutSubviews];
        [shifted.footer layoutSubviews];
        showTrack(shiftSlot, 3, @"C", nil);
        CHECK(SGRAlbumNotesEdition(shifted.page)[@"explicit"] == nil);
        showTrack(shiftSlot, 0, @"A", nil);
        showTrack(shiftSlot, 2, @"B", nil);
        CHECK(SGRAlbumNotesEdition(shifted.page)[@"explicit"] == nil);
        showTrack(shiftSlot, 4, @"D", @"Components.UI.19andOverIcon");
        CHECK([SGRAlbumNotesEdition(shifted.page)[@"explicit"] isEqual:@YES]);

        NotesPage *discs = makePage(6);
        discs.list.snapshotCounts = @[@5, @6]; // headers and gaps are not tracks
        NotesCell *discSlot = slot(discs);
        showTrackAt(discSlot, 0, 1, @"Disc 1 A", nil);
        showTrackAt(discSlot, 0, 3, @"Disc 1 B", nil);
        showTrackAt(discSlot, 0, 4, @"Disc 1 C", nil);
        showTrackAt(discSlot, 1, 1, @"Disc 2 A", nil);
        showTrackAt(discSlot, 1, 3, @"Disc 2 B", nil);
        CHECK(SGRAlbumNotesEdition(discs.page)[@"explicit"] == nil);
        showTrackAt(discSlot, 1, 5, @"Disc 2 C", nil);
        CHECK([SGRAlbumNotesEdition(discs.page)[@"explicit"] isEqual:@NO]);

        NotesPage *reloaded = makePage(2);
        NotesCell *reloadSlot = slot(reloaded);
        showTrack(reloadSlot, 0, @"Old A", nil);
        showTrack(reloadSlot, 1, @"Old B", nil);
        CHECK([SGRAlbumNotesEdition(reloaded.page)[@"explicit"] isEqual:@NO]);
        CHECK(objc_getAssociatedObject(reloaded.list, &SGRAlbumNotesCollectionOwnerKey) != nil);
        pageWalks = batchWraps = 0;
        [reloaded.list reloadData]; // same counts, new titles
        CHECK(SGRAlbumNotesEdition(reloaded.page)[@"explicit"] == nil);
        CHECK(pageWalks == 0);
        [reloaded.footer layoutSubviews];
        showTrack(reloadSlot, 0, @"New A", nil);
        CHECK(SGRAlbumNotesEdition(reloaded.page)[@"explicit"] == nil);
        showTrack(reloadSlot, 1, @"New B", @"Components.UI.19andOverIcon");
        CHECK([SGRAlbumNotesEdition(reloaded.page)[@"explicit"] isEqual:@YES]);
        pageWalks = batchWraps = 0;
        [reloaded.list performBatchUpdates:nil completion:nil];
        CHECK([SGRAlbumNotesEdition(reloaded.page)[@"explicit"] isEqual:@YES]);
        CHECK(pageWalks == 0 && batchWraps == 1);
        [reloaded.list performBatchUpdates:^{
            [reloaded.list reloadItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]]];
        } completion:nil];
        CHECK(SGRAlbumNotesEdition(reloaded.page)[@"explicit"] == nil);
        puts("album notes: real collection hooks: unrelated 0 walks / 0 wraps; reload and targeted track batches invalidate, no-op batches preserve evidence");

        checkTrackEvidence();
        NotesPage *loading = makePage(14);
        loading.list.snapshotCounts = @[@1, @14, @4];
        NotesCell *loadingSlot = slot(loading);
        showTrackAt(loadingSlot, 1, 0, @"Alone Again", @"Components.UI.19andOverIcon");
        [loading.list reloadData]; // Spotify starts a new lazy-loaded track snapshot
        CHECK(SGRAlbumNotesEdition(loading.page)[@"trackCount"] == nil);
        showTrackAt(loadingSlot, 1, 0, @"Alone Again", @"Components.UI.19andOverIcon");
        CHECK([SGRAlbumNotesEdition(loading.page)[@"explicit"] isEqual:@YES]);
        // Header/footer counts change without changing any track index.
        loading.list.snapshotCounts = @[@2, @14, @99];
        [loading.list layoutSubviews];
        CHECK([SGRAlbumNotesEdition(loading.page)[@"explicit"] isEqual:@YES]);
        [loading.list performBatchUpdates:^{
            [loading.list reloadSections:[NSIndexSet indexSetWithIndex:0]];
            loading.list.snapshotCounts = @[@2, @14, @3];
            [loading.list reloadSections:[NSIndexSet indexSetWithIndex:2]];
        } completion:nil];
        CHECK([SGRAlbumNotesEdition(loading.page)[@"explicit"] isEqual:@YES]);
        loading.count.text = @"곡 14개 • 56분";
        [loading.footer layoutSubviews];
        CHECK([SGRAlbumNotesEdition(loading.page)[@"trackCount"] isEqual:@14]);
        CHECK([SGRAlbumNotesEdition(loading.page)[@"explicit"] isEqual:@YES]);
        puts("album notes: lazy snapshot + explicit row + non-track signature/batch changes + unknown-to-14 count ends explicit");

        NotesPage *cleanPage = makePage(26);
        NotesCell *cleanSlot = slot(cleanPage);
        for (NSUInteger index = 0; index < 25; index++)
            showTrack(cleanSlot, index, [NSString stringWithFormat:@"Track %lu", (unsigned long)index], nil);
        NSDictionary *partial = SGRAlbumNotesEdition(cleanPage.page);
        CHECK(partial[@"explicit"] == nil);
        CHECK(SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", partial) == nil);
        showTrack(cleanSlot, 25, @"Last track", nil);
        NSDictionary *clean = SGRAlbumNotesEdition(cleanPage.page);
        CHECK([SGMotionAlbumNotesIn(records, @"Fixture Echo", @"Signals", clean)[@"short"] isEqual:@"The clean alternate."]);
        NSMutableDictionary *unrated = [records[2] mutableCopy];
        NSMutableDictionary *unratedAttributes = [unrated[@"attributes"] mutableCopy];
        [unratedAttributes removeObjectForKey:@"contentRating"];
        unrated[@"attributes"] = unratedAttributes;
        CHECK([SGMotionAlbumNotesIn(@[unrated], @"Fixture Echo", @"Signals", clean)[@"short"] isEqual:@"The clean alternate."]);

        placement = 0;
        NotesPage *fixture = makePage(22);
        NotesCell *track = slot(fixture);
        showTrack(track, 0, @"First", @"Components.UI.19andOverIcon");
        CHECK([SGRAlbumNotesEdition(fixture.page) isEqual:edition]);
        CHECK(fixture.stack.arrangedSubviews.count == 3);
        SGRAlbumNoteView *note = (SGRAlbumNoteView *)fixture.stack.arrangedSubviews[1];
        CHECK([note isKindOfClass:SGRAlbumNoteView.class]);
        CHECK(note.isAccessibilityElement && (note.accessibilityTraits & UIAccessibilityTraitButton));
        // The explicit row goes offscreen and its cell now draws a clean track.
        showTrack(track, 1, @"Second", nil);
        CHECK([SGRAlbumNotesEdition(fixture.page)[@"explicit"] isEqual:@YES]);
        CHECK(fixture.stack.arrangedSubviews[1] == note && note.notes != nil);
        // A tap on the note presents the full note over the page, not only styles it. The harness has no
        // UIApplication to deliver a control's actions, so the tap's registered action is called directly.
        presenter = [PresentRecorder new];
        NSArray<NSString *> *tapActions = [note actionsForTarget:note forControlEvent:UIControlEventTouchUpInside];
        CHECK(tapActions.count == 1);
        ((void (*)(id, SEL))objc_msgSend)(note, NSSelectorFromString(tapActions.firstObject));
        CHECK([presenter.shown isKindOfClass:UINavigationController.class]);
        presenter.shown = nil;
        for (NSDictionary *summary in @[@{@"short": @"Only"}, @{@"short": @"Only", @"standard": @"Only"}]) {
            note.notes = summary;
            CHECK([((UILabel *)note.subviews.firstObject).text isEqual:@"Only"]);
            CHECK(note.accessibilityTraits == UIAccessibilityTraitStaticText && !note.accessibilityHint);
            ((void (*)(id, SEL))objc_msgSend)(note, NSSelectorFromString(tapActions.firstObject));
            CHECK(!presenter.shown);
        }
        fixture.count.text = @"26곡 • 1시간 34분";
        [fixture.footer layoutSubviews];
        CHECK(fixture.stack.arrangedSubviews.count == 2);
        fixture.count.text = @"22곡 • 1시간 24분";
        [fixture.footer layoutSubviews];
        CHECK(fixture.stack.arrangedSubviews.count == 3);
        CHECK(CatalogSearches == 1);
        SGRAlbumNotesUpdate(fixture.header, fixture.page, @"Fixture Echo", @"Signals (Remastered)", nil);
        CHECK(SGRAlbumNotesEdition(fixture.page)[@"explicit"] == nil);
        CHECK(fixture.stack.arrangedSubviews.count == 2);
        placement = 1;
        SGRAlbumNotesUpdate(fixture.header, fixture.page, @"Fixture Echo", @"Signals", nil);
        [fixture.footer layoutSubviews];
        showTrack(track, 0, @"First", @"Components.UI.19andOverIcon");
        NotesCell *footer = slot(fixture);
        UILabel *copyright = [UILabel new];
        copyright.accessibilityIdentifier = @"Album.Copyright";
        [footer.contentView addSubview:copyright];
        CHECK(SGRAlbumNotesFooterHeight(footer, 390) > 0);
        CHECK(fixture.stack.arrangedSubviews.count == 2);
        UIView *footerNote = footer.subviews.lastObject;
        UIView *overlay = [UIView new];
        [footer addSubview:overlay];
        CHECK(SGRAlbumNotesFooterHeight(footer, 390) > 0 && footer.subviews.lastObject == overlay);
        copyright.accessibilityIdentifier = @"Album.ConsumptionExperience";
        CHECK(SGRAlbumNotesFooterHeight(footer, 390) == 0 && footerNote.superview == nil);
        placement = 2;
        CHECK(SGRAlbumNotesFooterHeight(footer, 390) == 0);

        // Device facts: Korean Spotify 9.1.90 prefixes the count's unit.
        // Editorial copy is synthetic; only identity/count/date/rating model
        // the reported After Hours page. Header metadata uses the same date.
        placement = 0;
        NSUInteger searchesBeforeAfterHours = CatalogSearches;
        __block BOOL cachedCover = NO;
        SGMotionAlbumCover(@"The Weeknd", @"After Hours", 720, ^(NSURL *file) {
            CHECK([file.path isEqual:@"/fixture/clip.mp4"]); cachedCover = YES;
        });
        CHECK(cachedCover && CatalogSearches == searchesBeforeAfterHours);
        NotesPage *afterHours = makePage(14);
        object_setClass(afterHours.list, deviceClass(@"_TtC32CreativeWorkPlatform_TemplateKitP33_5F894CA2C02A3F3767683E90D6AA015014CollectionView", NotesCollection.class));
        ((UILabel *)SGRFindByIdentifier(afterHours.header, @"Components.UI.MetadataRow", NULL)).text = @"앨범 • 2020년 3월 20일";
        SGRAlbumNotesUpdate(afterHours.header, afterHours.page, @"The Weeknd", @"After Hours", nil);
        afterHours.count.text = @"곡 14개 • 56분";
        [afterHours.footer layoutSubviews];
        showDeviceTrack(slot(afterHours));
        CHECK(objc_getAssociatedObject(afterHours.list, &SGRAlbumNotesCollectionOwnerKey) != nil);
        CHECK(([SGRAlbumNotesEdition(afterHours.page) isEqual:@{@"trackCount": @14, @"releaseYear": @2020, @"explicit": @YES}]));
        CatalogWait(^BOOL { return afterHours.stack.arrangedSubviews.count == 3; });
        CHECK(CatalogSearches == searchesBeforeAfterHours + 1);
        SGRAlbumNoteView *afterHoursNote = (SGRAlbumNoteView *)afterHours.stack.arrangedSubviews[1];
        CHECK([afterHoursNote.notes[@"short"] isEqual:@"Fixture note for the device album."]);
        placement = 1;
        NotesCell *afterHoursCopyright = slot(afterHours);
        UILabel *afterHoursLabel = [UILabel new];
        afterHoursLabel.accessibilityIdentifier = @"Album.Copyright";
        [afterHoursCopyright.contentView addSubview:afterHoursLabel];
        CHECK(SGRAlbumNotesFooterHeight(afterHoursCopyright, 390) > 0);

        placement = SGRAlbumNotesUnderPlay;
        NotesPage *refused = makePage(22);
        NotesCell *explicitRow = slot(refused);
        showTrack(explicitRow, 0, @"First", @"Components.UI.ExplicitIcon");
        CHECK(refused.stack.arrangedSubviews.count == 3);
        [refused.list reloadData];
        __block BOOL cleared = NO;
        SGMotionCacheClear(^(BOOL complete) { CHECK(complete); cleared = YES; });
        CatalogWait(^BOOL { return cleared; });
        NSDictionary *original = CatalogFixture;
        CatalogFixture = @{@"results": @{@"albums": @{@"data": noNotes}}};
        [refused.footer layoutSubviews];
        showTrack(explicitRow, 0, @"First", @"Components.UI.ExplicitIcon");
        CHECK(refused.stack.arrangedSubviews.count == 3);
        CatalogWait(^BOOL { return refused.stack.arrangedSubviews.count == 2; });
        CatalogFixture = original;
        puts("album notes: same-edition catalog refusal removed the retained note");

        SGMotionAlbumNotes(@"Fixture Echo", @"Quiet", edition, ^(NSDictionary *value) { CHECK(value == nil); done++; });
        CatalogWait(^BOOL { return done == 4; });
        CatalogStatus = 503;
        SGMotionAlbumNotes(@"Fixture Echo", @"Offline", edition, ^(NSDictionary *value) { CHECK(value == nil); done++; });
        CatalogWait(^BOOL { return done == 5; });
        CatalogWait(^BOOL {
            NSDictionary *saved = [NSDictionary dictionaryWithContentsOfURL:SGMotionTestAlbumAnswersFile()];
            for (NSString *key in saved)
                if ([key hasPrefix:@"album-records\n"] && [key hasSuffix:@"\nfixture echo\nquiet"]) return YES;
            return NO;
        });
        checkFooterHeadingReload();
        CatalogFinish();
        puts("album notes: insertion shifts, multi-disc gaps, same-count reload/batch and changed-title snapshot invalidation passed");
        puts("album notes: 30 tracks / 8 recycled cells become clean; offscreen explicit persists; 100 unchanged layouts / 0 recomputations passed");
        puts("album notes: catalog, rating, edition, placement, HTML, shared request and offline checks passed");
        puts("album notes: After Hours Korean prefix count/date, explicit badge, cached-cover-only metadata lookup and both placements passed");
    }
    return 0;
}
