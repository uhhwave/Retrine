#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "../harness-fail.h"
#import "Redesigned/Home/HomeRules.h"
#import "Redesigned/Library/SGRLibraryHelpers.h"
#import "Redesigned/Library/SGRLibraryFilter.h"
#import "Redesigned/Album/AlbumMetadataFilter.h"
#import "Redesigned/Artist/ArtistSectionRules.h"
#import "Redesigned/Playlist/PlaylistMetadataFilter.h"
#import "Redesigned/Search/SearchRules.h"
#import "Shared/AdBlock/Protobuf.h"

static SGPBField *pbVarint(uint32_t number, uint64_t value) {
    SGPBField *f = [SGPBField new];
    f.number = number;
    f.wire = 0;
    f.varint = value;
    return f;
}

static SGPBField *pbBytes(uint32_t number, NSData *data) {
    SGPBField *f = [SGPBField new];
    f.number = number;
    f.wire = 2;
    f.payload = data ?: [NSData data];
    return f;
}

static SGPBField *pbString(uint32_t number, NSString *text) {
    return pbBytes(number, [text dataUsingEncoding:NSUTF8StringEncoding]);
}

static SGPBField *pbEntity(uint32_t fieldNumber, NSString *uri, BOOL pinned) {
    NSMutableArray<SGPBField *> *info = [NSMutableArray arrayWithObject:pbString(3, uri)];
    if (pinned) [info addObject:pbVarint(7, 1)];
    NSData *entity = SGPBSerialize(@[pbBytes(1, SGPBSerialize(info))]);
    return pbBytes(fieldNumber, entity);
}

static void checkHomeRules(void) {
    HARNESS_CHECK(SGRHomeSectionOrderValid(@[SGRHomeSectionIDCustomShortcuts, SGRHomeSectionIDShortcuts, @"Recents"]));
    HARNESS_CHECK(!SGRHomeSectionOrderValid(@[@"Recents", @"Recents"]));
    HARNESS_CHECK(!SGRHomeSectionOrderValid(@[@""]));
    HARNESS_CHECK(!SGRHomeSectionOrderValid(@[@"Bad\nShelf"]));
    HARNESS_CHECK(!SGRHomeSectionOrderValid(@"not-an-array"));

    NSArray<NSString *> *applied = SGRHomeApplySectionOrder(
        @[SGRHomeSectionIDShortcuts, @"Recents", @"Jump back in", @"New shelf"],
        @[@"Jump back in", @"Stale shelf", SGRHomeSectionIDShortcuts]);
    NSArray<NSString *> *expected = @[@"Jump back in", SGRHomeSectionIDShortcuts, @"Recents", @"New shelf"];
    HARNESS_CHECK([applied isEqualToArray:expected]);

    NSArray *identities = @[NSNull.null, @"A", @"B", NSNull.null, @"C"];
    NSArray<NSNumber *> *indices = SGRHomeOrderedSectionIndices(identities, @[@"C", @"A"]);
    NSArray<NSNumber *> *expectedIndices = @[@0, @4, @1, @3, @2];
    HARNESS_CHECK([indices isEqualToArray:expectedIndices]);

    NSUInteger slot = SGRHomeCustomShortcutsSlotIndex(@[@"A", @"B", @"C"], @[@"B", SGRHomeSectionIDCustomShortcuts, @"A"]);
    HARNESS_CHECK(slot == 1);

    HARNESS_CHECK([SGRHomeNormalizeShortcutTarget(SGRHomeShortcutTargetListeningStats) isEqualToString:SGRHomeShortcutTargetListeningStats]);
    HARNESS_CHECK([SGRHomeNormalizeShortcutTarget(@"https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc")
                   isEqualToString:@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"]);
    HARNESS_CHECK([SGRHomeNormalizeShortcutTarget(@"https://open.spotify.com/intl-ko/collection/tracks/")
                   isEqualToString:@"spotify:collection:tracks"]);
    HARNESS_CHECK([SGRHomeNormalizeShortcutTarget(@"spotify://playlist/37i9dQZF1DXcBWIGoYBM5M")
                   isEqualToString:@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"]);
    HARNESS_CHECK(SGRHomeNormalizeShortcutTarget(@"http://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M") == nil);
    HARNESS_CHECK(SGRHomeNormalizeShortcutTarget(@"https://evil.example.com/playlist/37i9dQZF1DXcBWIGoYBM5M") == nil);
    HARNESS_CHECK(SGRHomeNormalizeShortcutTarget(@"https://open.spotify.com/playlist/../tracks") == nil);

    HARNESS_CHECK(SGRHomeShortcutRowsValid(@0));
    HARNESS_CHECK(SGRHomeShortcutRowsValid(@2));
    HARNESS_CHECK(SGRHomeShortcutRowsValid(@3));
    HARNESS_CHECK(SGRHomeShortcutRowsValid(@4));
    HARNESS_CHECK(!SGRHomeShortcutRowsValid(@1));
    HARNESS_CHECK(!SGRHomeShortcutRowsValid(@5));
    HARNESS_CHECK(!SGRHomeShortcutRowsValid(@YES));
    HARNESS_CHECK(!SGRHomeShortcutRowsValid(@2.5));
    HARNESS_CHECK(SGRHomeClampShortcutRows(-1) == 0);
    HARNESS_CHECK(SGRHomeClampShortcutRows(1) == 2);
    HARNESS_CHECK(SGRHomeClampShortcutRows(9) == 4);
    HARNESS_CHECK(SGRHomeCustomShortcutsRowCount(0, 2) == 0);
    HARNESS_CHECK(SGRHomeCustomShortcutsRowCount(5, 0) == 1);
    HARNESS_CHECK(SGRHomeCustomShortcutsRowCount(5, 4) == 3);

    NSDictionary *validShortcut = @{
        SGRHomeShortcutKeyID: @"sc-1",
        SGRHomeShortcutKeyTitle: @"Liked Songs",
        SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetLikedSongs,
        SGRHomeShortcutKeySymbol: @"heart.fill",
    };
    HARNESS_CHECK(SGRHomeCustomShortcutsValid(@[validShortcut]));
    HARNESS_CHECK(!SGRHomeCustomShortcutsValid(@[validShortcut, validShortcut]));
    HARNESS_CHECK(!SGRHomeCustomShortcutsValid(@[@{
        SGRHomeShortcutKeyID: @"sc-2",
        SGRHomeShortcutKeyTitle: @"Bad",
        SGRHomeShortcutKeyTarget: @"https://evil.com/x",
        SGRHomeShortcutKeySymbol: @"link",
    }]));
    printf("PASS Home rules\n");
}

static void checkLibraryRules(void) {
    HARNESS_CHECK(SGRLibraryLayoutValid(@0) && SGRLibraryLayoutValid(@3));
    HARNESS_CHECK(!SGRLibraryLayoutValid(@4) && !SGRLibraryLayoutValid(@(-1)) && !SGRLibraryLayoutValid(@YES) && !SGRLibraryLayoutValid(@1.5));
    HARNESS_CHECK(SGRLibraryUnderNameValid(@0) && SGRLibraryUnderNameValid(@2));
    HARNESS_CHECK(!SGRLibraryUnderNameValid(@3) && !SGRLibraryUnderNameValid(@NO) && !SGRLibraryUnderNameValid(@0.5));

    HARNESS_CHECK(SGRLibraryLayoutIsGrid(SGRLibraryLayoutGrid));
    HARNESS_CHECK(SGRLibraryLayoutIsGrid(SGRLibraryLayoutSmallGrid));
    HARNESS_CHECK(!SGRLibraryLayoutIsGrid(SGRLibraryLayoutList));
    HARNESS_CHECK(!SGRLibraryLayoutIsGrid(SGRLibraryLayoutCompact));
    HARNESS_CHECK(SGRLibraryEffectiveLayout(SGRLibraryLayoutSmallGrid, YES) == SGRLibraryLayoutSmallGrid);
    HARNESS_CHECK(SGRLibraryEffectiveLayout(SGRLibraryLayoutCompact, YES) == SGRLibraryLayoutGrid);
    HARNESS_CHECK(SGRLibraryEffectiveLayout(SGRLibraryLayoutCompact, NO) == SGRLibraryLayoutCompact);
    HARNESS_CHECK(SGRLibraryEffectiveLayout(SGRLibraryLayoutSmallGrid, NO) == SGRLibraryLayoutList);

    HARNESS_CHECK(SGRLibrarySmallGridColumns(390) == 4);
    HARNESS_CHECK(SGRLibrarySmallGridColumns(1024) > 4);
    CGSize item = SGRLibrarySmallGridItemSize(390, 14, YES);
    HARNESS_CHECK(item.width > 60 && item.height > item.width);

    HARNESS_CHECK([SGRLibraryMetadataText(@"Playlist • Retrine", SGRLibraryUnderNameTypeAndCreator) isEqualToString:@"Playlist • Retrine"]);
    HARNESS_CHECK([SGRLibraryMetadataText(@"Playlist • Retrine", SGRLibraryUnderNameCreator) isEqualToString:@"Retrine"]);
    HARNESS_CHECK([SGRLibraryMetadataText(@"플레이리스트 · 오늘", SGRLibraryUnderNameCreator) isEqualToString:@"오늘"]);
    HARNESS_CHECK(SGRLibraryMetadataText(@"Playlist • Retrine", SGRLibraryUnderNameNothing) == nil);

    HARNESS_CHECK(SGRLibraryFilterMatches(@"  Playlists ", @"playlists"));
    HARNESS_CHECK(!SGRLibraryFilterMatches(@"Playlists", @"Albums"));

    HARNESS_CHECK(SGRLibraryShouldHideURI(@"spotify:collection:tracks", YES, NO, NO));
    HARNESS_CHECK(SGRLibraryShouldHideURI(@"spotify:user:alice:collection:tracks?foo=1", YES, NO, NO));
    HARNESS_CHECK(SGRLibraryShouldHideURI(@"spotify:collection:your-episodes", NO, YES, NO));
    HARNESS_CHECK(SGRLibraryShouldHideURI(@"spotify:local-files", NO, NO, YES));
    HARNESS_CHECK(!SGRLibraryShouldHideURI(@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M", YES, YES, YES));

    NSData *req = SGPBSerialize(@[pbBytes(1, SGPBSerialize(@[pbString(2, @"filter"), pbVarint(11, 20), pbVarint(12, 50)]))]);
    HARNESS_CHECK(SGRLibraryRequestSkip(req) == 20);
    NSData *shifted = SGRLibraryShiftRequestSkip(req, 2);
    HARNESS_CHECK(SGRLibraryRequestSkip(shifted) == 22);
    HARNESS_CHECK([SGRLibraryFilterListKey(req) isEqualToData:SGRLibraryFilterListKey(shifted)]);

    NSData *resp = SGPBSerialize(@[
        pbBytes(1, SGPBSerialize(@[pbVarint(17, 10), pbVarint(18, 2)])),
        pbEntity(2, @"spotify:collection:tracks", YES),
        pbEntity(2, @"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M", NO),
        pbEntity(3, @"spotify:local-files", YES),
    ]);
    NSUInteger remMain = 0, remPins = 0;
    NSData *filtered = SGRLibraryFilterAnswer(resp, YES, NO, YES, 0, &remMain, &remPins);
    HARNESS_CHECK(filtered != nil && remMain == 1 && remPins == 2);
    NSArray<SGPBField *> *outFields = SGPBParse(filtered);
    NSArray<SGPBField *> *outHeader = SGPBParse(SGPBFirst(outFields, 1).payload);
    HARNESS_CHECK(SGPBFirst(outHeader, 17).varint == 9);
    HARNESS_CHECK(SGPBFirst(outHeader, 18).varint == 0);
    SGRLibraryRemovals *pages = [SGRLibraryRemovals new];
    NSData *key = SGRLibraryFilterListKey(req);
    [pages record:remMain atSkip:0 priorRemoved:0 list:key];
    [pages record:1 atSkip:10 priorRemoved:1 list:key];
    [pages record:1 atSkip:10 priorRemoved:1 list:key];
    HARNESS_CHECK([pages beforeSkip:10 list:key] == 1);
    uint64_t prior = [pages beforeSkip:20 list:key];
    HARNESS_CHECK(SGRLibraryRequestSkip(SGRLibraryShiftRequestSkip(req, prior)) == 22);
    filtered = SGRLibraryFilterAnswer(resp, YES, NO, YES, prior, &remMain, NULL);
    outHeader = SGPBParse(SGPBFirst(SGPBParse(filtered), 1).payload);
    HARNESS_CHECK(SGPBFirst(outHeader, 17).varint == 7);
    [pages record:remMain atSkip:20 priorRemoved:prior list:key];
    [pages record:1 atSkip:10 priorRemoved:1 list:key];
    HARNESS_CHECK([pages beforeSkip:30 list:key] == 3);
    [pages record:0 atSkip:10 priorRemoved:1 list:key];
    HARNESS_CHECK([pages beforeSkip:30 list:key] == 1);
    HARNESS_CHECK([pages beforeSkip:30 list:NSData.data] == 0);
    [pages record:1 atSkip:9 priorRemoved:1 list:key];
    [pages record:0 atSkip:0 priorRemoved:0 list:key];
    HARNESS_CHECK([pages beforeSkip:10 list:key] == 0);
    [pages record:1 atSkip:9 priorRemoved:1 list:key];
    HARNESS_CHECK([pages beforeSkip:10 list:key] == 0);
    [pages record:1 atSkip:10 priorRemoved:0 list:key];
    HARNESS_CHECK([pages beforeSkip:19 list:key] == 1);
    __weak NSData *releasedKey;
    @autoreleasepool {
        NSData *search = [SGPBSerialize(@[pbString(13, @"A previously viewed search term")]) copy];
        releasedKey = search;
        [pages record:1 atSkip:0 priorRemoved:0 list:search];
        [pages record:0 atSkip:0 priorRemoved:0 list:search];
    }
    HARNESS_CHECK(!releasedKey);
    printf("PASS Library rules\n");
}

static void checkAlbumArtistPlaylistSearchRules(void) {
    // Album
    NSString *albumMeta = SGRAlbumFilterMetadataLine(@[@"Album • 2024"], YES, NO, NO);
    HARNESS_CHECK([albumMeta isEqualToString:@"2024"]);
    HARNESS_CHECK([SGRAlbumFilterMetadataLine(@[@"싱글 • 2025"], NO, YES, NO) isEqualToString:@"싱글"]);
    HARNESS_CHECK(SGRAlbumFilterMetadataLine(@[@"Album", @"2024"], YES, YES, NO) == nil);
    NSString *footer = SGRAlbumFilterFooterText(@"October 4, 2024\n12 songs • 44 min 10 sec", YES, NO, YES);
    HARNESS_CHECK([footer isEqualToString:@"12 songs"]);

    // Artist
    HARNESS_CHECK(SGRArtistLikedStyleValid(@0) && SGRArtistLikedStyleValid(@3));
    HARNESS_CHECK(!SGRArtistLikedStyleValid(@4) && !SGRArtistLikedStyleValid(@YES) && !SGRArtistLikedStyleValid(@1.5));
    HARNESS_CHECK(SGRArtistShouldShowListenersInHeader(NO, NO, NO));
    HARNESS_CHECK(!SGRArtistShouldShowListenersInHeader(YES, NO, NO));
    HARNESS_CHECK(!SGRArtistShouldShowListenersInHeader(NO, YES, NO));
    HARNESS_CHECK(SGRArtistShouldShowListenersInHeader(NO, YES, YES));
    HARNESS_CHECK(!SGRArtistShouldHideLikedListRow(NO, SGRArtistLikedStylePill));
    HARNESS_CHECK(!SGRArtistShouldHideLikedListRow(NO, SGRArtistLikedStyleCovers));
    HARNESS_CHECK(SGRArtistShouldHideLikedListRow(NO, SGRArtistLikedStyleHeader));
    HARNESS_CHECK(SGRArtistShouldHideLikedListRow(NO, SGRArtistLikedStylePopular));
    HARNESS_CHECK(SGRArtistShouldHideLikedListRow(YES, SGRArtistLikedStylePill));
    HARNESS_CHECK(SGRArtistClassifyHeading(@"Popular") == SGRArtistSectionPopular);
    HARNESS_CHECK(SGRArtistClassifyHeading(@"최신 발매") == SGRArtistSectionLatest);
    HARNESS_CHECK(SGRArtistClassifyHeading(@"Singles & EPs") == SGRArtistSectionSingles);
    HARNESS_CHECK(SGRArtistClassifyHeading(@"Appears On") == SGRArtistSectionAppearsOn);
    HARNESS_CHECK([SGRArtistLikedCompactLabel(@"Liked Songs", @"8 songs") isEqualToString:@"8 songs"]);

    // Playlist & Liked Songs
    NSString *plLine = SGRPlaylistFilterLengthLine(@"120 saves • 25 songs • 1 hr 12 min", YES, NO, YES);
    HARNESS_CHECK([plLine isEqualToString:@"25 songs"]);
    HARNESS_CHECK(SGRLikedRowLineValid(@0) && SGRLikedRowLineValid(@2));
    HARNESS_CHECK(!SGRLikedRowLineValid(@3) && !SGRLikedRowLineValid(@YES) && !SGRLikedRowLineValid(@0.25));
    HARNESS_CHECK([SGRLikedFormatSubtitle(@"Artist", @"Album", @"2d ago", SGRLikedRowLineArtist) isEqualToString:@"Artist"]);
    HARNESS_CHECK([SGRLikedFormatSubtitle(@"Artist", @"Album", @"2d ago", SGRLikedRowLineArtistAlbum) isEqualToString:@"Artist • Album"]);
    HARNESS_CHECK([SGRLikedFormatSubtitle(@"Artist", @"Album", @"2d ago", SGRLikedRowLineArtistDate) isEqualToString:@"Artist • 2d ago"]);
    HARNESS_CHECK(SGRPlaylistEditsValid(@{@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M": @{@"name": @"Focus", @"description": @"Deep work"}}));
    HARNESS_CHECK(!SGRPlaylistEditsValid(@{@"spotify:album:37i9dQZF1DXcBWIGoYBM5M": @{@"name": @"Bad"}}));
    HARNESS_CHECK(!SGRPlaylistEditsValid(@{@"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M": @{@"extra": @"Bad"}}));

    // Search
    HARNESS_CHECK(SGRSearchSuggestionsModeValid(@0) && SGRSearchSuggestionsModeValid(@2));
    HARNESS_CHECK(!SGRSearchSuggestionsModeValid(@3) && !SGRSearchSuggestionsModeValid(@NO) && !SGRSearchSuggestionsModeValid(@1.2));
    HARNESS_CHECK(SGRSearchResolveSuggestionsMode(nil, YES) == SGRSearchSuggestionsChips);
    HARNESS_CHECK(SGRSearchResolveSuggestionsMode(nil, NO) == SGRSearchSuggestionsRows);
    HARNESS_CHECK(SGRSearchResolveSuggestionsMode(@(SGRSearchSuggestionsOff), YES) == SGRSearchSuggestionsOff);
    HARNESS_CHECK(SGRSearchResolveHidesKind(SGRSearchContentPodcast, nil, YES));
    HARNESS_CHECK(!SGRSearchResolveHidesKind(SGRSearchContentPodcast, @NO, YES));
    HARNESS_CHECK(!SGRSearchResolveHidesKind(SGRSearchContentSong, nil, YES));
    HARNESS_CHECK(SGRSearchClassifyResult(@"Search.TrackRow", nil) == SGRSearchContentSong);
    HARNESS_CHECK(SGRSearchClassifyResult(nil, @"팟캐스트 • 채널") == SGRSearchContentPodcast);
    HARNESS_CHECK(SGRSearchClassifyResult(nil, @"Audiobook • Author") == SGRSearchContentAudiobook);
    printf("PASS Album/Artist/Playlist/Search rules\n");
}

int main(void) {
    @autoreleasepool {
        checkHomeRules();
        checkLibraryRules();
        checkAlbumArtistPlaylistSearchRules();
    }
    return 0;
}
