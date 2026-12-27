#import "../harness-fail.h"
#import "Redesigned/Album/AlbumCountdown.h"
#import "Shared/Home/SGFollowingItem.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"
#import "Shared/ArtistProfile/SGArtistAIBadge.h"

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"Unexpected metadata request");
}

static void following(void) {
    for (NSString *identifier in @[@"spotify:episode:123", @"PodcastEpisodeCard", @"Components.Audiobook",
        @"Home.LiveEventCard", @"ConcertRow", @"merch", @"promo-card", @"playlist-card", @"EditorialPromo",
        @"spotify:show:123", @"spotify:chapter:123"]) {
        if (!SGFollowingNonRelease(identifier)) HARNESS_FAIL(@"Non-release visible: %@", identifier);
    }
    for (NSString *identifier in @[@"spotify:album:123", @"TrackCard", @"MusicReleaseRow", @"album", @"SGRFollowingShelf",
        @"LiveAlbum", @"Home.Unknown"]) {
        if (SGFollowingNonRelease(identifier)) HARNESS_FAIL(@"Unexpectedly hidden: %@", identifier);
    }
    SGSpotifyRelease *item = [SGSpotifyRelease new];
    item.kind = SGSingles;
    item.uri = @"spotify:album:0000000000000000000001";
    item.title = @"The Interview";
    NSDictionary *hidden = @{item.uri:@[item.title, @"Artist"]};
    NSDictionary *byArtist = @{@"spotify:artist:0000000000000000000001":hidden};
    HARNESS_CHECK([SGSpotifyVisibleFollowing(@[item], YES, @{}, @{}) isEqual:@[item]]);
    HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], NO, hidden, @{}).count);
    HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], YES, @{}, byArtist).count);
    NSString *alternate = @"spotify:album:0000000000000000000002";
    item.editions = [NSSet setWithObjects:item.uri, alternate, nil];
    NSDictionary *alternateHidden = @{alternate:@[item.title, @"Artist"]};
    NSDictionary *alternateByArtist = @{@"spotify:artist:0000000000000000000001":alternateHidden};
    HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], NO, alternateHidden, @{}).count);
    HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], YES, @{}, alternateByArtist).count);
    HARNESS_CHECK(SGSpotifyVisibleFollowing(@[item], NO, @{}, alternateByArtist).count == 1);
    item.kind = SGCompilations;
    HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], YES, @{}, @{}).count);
    HARNESS_CHECK(SGSpotifyVisibleFollowing(@[item], NO, @{}, @{}).count == 1);
    item.kind = SGAlbums;
    item.title = @"Album (Audio Commentary)";
    HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], YES, @{}, @{}).count);
    item.title = @"Album";
    for (NSString *uri in @[@"spotify:album:short", @"spotify:episode:0000000000000000000001"]) {
        item.uri = uri;
        HARNESS_CHECK(!SGSpotifyVisibleFollowing(@[item], YES, @{}, @{}).count);
    }
    puts("PASS Following metadata");
}

static void dates(void) {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    NSDate *now = [calendar dateWithEra:1 year:2027 month:5 day:14 hour:23 minute:59 second:0 nanosecond:0];
    NSDate *expected = [calendar dateWithEra:1 year:2027 month:5 day:15 hour:0 minute:0 second:0 nanosecond:0];
    for (NSString *label in @[@"Album · May 15, 2027", @"Releases May 15, 2027", @"Coming 2027-05-15",
        @"将于2027年5月15日发行", @"2027년 5월 15일 발매", @"Sale el 15 de mayo de 2027",
        @"Sortie le 15 mai 2027 • Album", @"Vychází 15. 5. 2027", @"Uscita il 15 maggio 2027",
        @"Релиз 15 мая 2027 года", @"Вихід 15 травня 2027 року", @"Vychází 15. května 2027",
        @"2027년 5월 15일", @"2027年5月15日", @"15. 5. 2027", @"2027. 5. 15.", @"May 15, 2027 • Single"]) {
        if (![SGRAlbumLabelDate(label, now) isEqual:expected]) HARNESS_FAIL(@"Incorrect release date: %@", label);
    }
    for (NSString *label in @[@"2027", @"3:45", @"Album · 2028", @"2027-02-29", @"2027-05-14", @"2007-05-15", @"2027-05",
        @"Sale el 15 de mayo de 2026", @"将于2027年2月29日发行", @"Sortie le 31 avril 2028"]) {
        if (SGRAlbumLabelDate(label, now)) HARNESS_FAIL(@"Spurious release date: %@", label);
    }
    HARNESS_CHECK([SGRAlbumLabelDate(@"Release · 2030-01-01T09:00:00+09:00", now) timeIntervalSince1970] == 1893456000);
    HARNESS_CHECK(SGRReleaseDaysUntil(@"2027-05-15", now) == 1);
    HARNESS_CHECK(SGRReleaseDaysUntil(@"2027-05-14", now) == 0);
    HARNESS_CHECK(SGRReleaseDaysUntil(@"2027-06", now) == 0);
    HARNESS_CHECK(SGRReleaseDaysUntil(@"2027-06-31", now) == 0);
    puts("PASS release dates");
}

static void artists(void) {
    for (NSString *text in @[@"AI-generated music", @"AI artist", @"AI-generated artist", @"virtual AI artist",
        @"AI music project", @"AI band", @"AI singer", @"Created with AI.", @"made with AI", @"generated using AI",
        @"Suno AI", @"Udio AI", @"인공지능 아티스트", @"AI 아티스트입니다", @"AI 생성 음악",
        @"Our tracks were made with AI.", @"Visuals by Sam. Music created with AI."]) {
        if (!SGArtistAIDisclosed(text)) HARNESS_FAIL(@"Missing disclosure: %@", text);
    }
    for (NSString *text in @[@"Ai Otsuka", @"Rain", @"Said", @"LAIKA", @"A.I.M.", @"Thai artist", @"AI artistry",
        @"No AI-generated music", @"Not an AI artist", @"anti-AI band", @"Human-made. AI artist?",
        @"without AI. Created with AI?", @"zero AI music project", @"AI 아티스트가 아닙니다",
        @"AI", @"We oppose AI-generated music", @"Our cover art was created with AI",
        @"Against AI artists and AI-generated music", @"We reject AI music projects and AI bands",
        @"Boycott AI-generated music", @"We avoid using AI-generated music",
        @"Artwork created with AI", @"Album art made with AI", @"Visuals generated using AI",
        @"Music video created with AI", @"Photos generated with AI", @"Cover art made with Suno AI",
        @"never made with Suno AI", @"I don’t use AI-generated music"]) {
        if (SGArtistAIDisclosed(text)) HARNESS_FAIL(@"Incorrect disclosure: %@", text);
    }
    HARNESS_CHECK(SGArtistAINativeMarker(@"ImageHeaderView.AIPersonaBadge"));
    HARNESS_CHECK(SGArtistAINativeMarker(@"AI persona"));
    HARNESS_CHECK(!SGArtistAINativeMarker(@"ImageHeaderView.VerifiedBadge"));
    NSString *uri = @"spotify:artist:0000000000000000000001";
    HARNESS_CHECK(SGArtistIsAI(uri, @{}, YES, NO));
    HARNESS_CHECK(SGArtistIsAI(uri, @{}, NO, YES));
    HARNESS_CHECK(SGArtistAIOverridesValid(@{uri:@YES}));
    HARNESS_CHECK(!SGArtistAIOverridesValid(@{uri:@1}));
    HARNESS_CHECK(!SGArtistAIOverridesValid(@{@"spotify:artist:short":@NO}));
    HARNESS_CHECK(SGArtistIsAI(uri, @{uri:@YES}, NO, NO));
    HARNESS_CHECK(!SGArtistIsAI(uri, @{uri:@NO}, YES, YES));
    puts("PASS artist AI disclosures and overrides");
}

int main(void) {
    @autoreleasepool {
        following();
        dates();
        artists();
    }
    return 0;
}
