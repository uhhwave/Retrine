#import "Shared/Player/SGFollowing.h"
#import "../harness-fail.h"

static NSString *const album = @"spotify:album:a";
static SGMoment *song(int number, double seconds) {
    SGMoment *m = [SGMoment new];
    m.context = album;
    m.track = [NSString stringWithFormat:@"spotify:track:%d", number];
    m.title = [NSString stringWithFormat:@"Song %d", number];
    if (number < 10) {
        m.nextTrack = [NSString stringWithFormat:@"spotify:track:%d", number + 1];
        m.nextTitle = [NSString stringWithFormat:@"Song %d", number + 1];
    }
    m.position = seconds;
    m.duration = 200;
    m.playing = m.fromContext = YES;
    return m;
}

static void following(void) {
    SGFollowing *f = [SGFollowing new];
    [f went:nil to:song(1, 0) at:100];
    SGMoment *paused = song(1, 20);
    paused.playing = NO;
    [f went:song(1, 20) to:paused at:120];
    HARNESS_CHECK([f settledAt:500] == 20 && !SGWasSettled(paused, 90));
    [f went:paused to:song(1, 20) at:500];
    HARNESS_CHECK(!SGWasSettled(song(1, 29), [f settledAt:509]));
    HARNESS_CHECK(SGWasSettled(song(1, 30), [f settledAt:510]));
    HARNESS_CHECK(!SGWasSettled(song(1, 190), 190));
    [f went:song(1, 50) to:song(3, 0) at:530];
    HARNESS_CHECK(!f.inOrder && [f settledAt:532] == 2);
    SGMoment *queued = song(8, 0);
    queued.fromContext = NO;
    [f went:song(3, 199) to:queued at:729];
    HARNESS_CHECK(!f.inOrder);
    [f went:queued to:song(4, 0) at:929];
    [f went:song(4, 189) to:song(5, 0) at:1118];
    HARNESS_CHECK(f.inOrder && [f settledAt:1119] == 190);
    [f went:song(5, 20) to:song(7, 0) at:1138];
    HARNESS_CHECK(f.inOrder && [f settledAt:1140] == 2);
    SGMoment *other = song(1, 0);
    other.context = @"spotify:playlist:p";
    [f went:song(7, 199) to:other at:1337];
    HARNESS_CHECK(!f.inOrder && [f settledAt:1340] == 3);
}

static void taps(void) {
    SGMoment *m = song(1, 0);
    HARNESS_CHECK(SGIsStrayTap(m, YES, @"album"));
    HARNESS_CHECK(!SGIsStrayTap(m, NO, @"album"));
    HARNESS_CHECK(!SGIsStrayTap(m, YES, @"search"));
    for (NSString *uri in @[@"spotify:search:x", @"spotify:internal:radio:1", @"spotify:track:3"]) {
        m.context = uri;
        HARNESS_CHECK(!SGIsStrayTap(m, YES, nil));
    }
    m.context = album;
    m.track = @"spotify:ad:a";
    HARNESS_CHECK(!SGIsStrayTap(m, YES, @"album"));
    m.track = @"spotify:episode:e";
    HARNESS_CHECK(!SGIsStrayTap(m, YES, @"show"));
}

static void places(void) {
    double now = 1e9;
    NSDictionary *kept = SGAlbumPlacesLeft(nil, @"one", song(4, 61.8), now);
    NSDictionary *p = SGAlbumPlaceIn(kept, @"one", album, now + 41 * 86400);
    HARNESS_CHECK([p[@"track"] isEqual:@"spotify:track:4"] && [p[@"title"] isEqual:@"Song 4"] && [p[@"seconds"] isEqual:@61]);
    HARNESS_CHECK(!SGAlbumPlaceIn(kept, @"two", album, now));
    HARNESS_CHECK(!SGAlbumPlaceIn(kept, nil, album, now));
    HARNESS_CHECK(!SGAlbumPlaceIn(kept, @"one", album, now + 43 * 86400));
    SGMoment *m = song(5, 9);
    HARNESS_CHECK(SGAlbumPlacesLeft(kept, nil, m, now) == kept);
    m.context = @"spotify:playlist:p";
    HARNESS_CHECK(SGAlbumPlacesLeft(kept, @"one", m, now) == kept);
    m.context = album;
    m.shuffled = YES;
    HARNESS_CHECK(SGAlbumPlacesLeft(kept, @"one", m, now) == kept);
    m.shuffled = m.fromContext = NO;
    for (SGMoment *moment in @[m, song(5, 190)]) {
        p = SGAlbumPlaceIn(SGAlbumPlacesLeft(kept, @"one", moment, now), @"one", album, now);
        HARNESS_CHECK([p[@"track"] isEqual:@"spotify:track:6"] && [p[@"seconds"] isEqual:@0]);
    }
    HARNESS_CHECK(!SGAlbumPlacesLeft(kept, @"one", song(10, 5), now).count);
    m = song(2, 5);
    m.title = nil;
    HARNESS_CHECK(!SGAlbumPlaceIn(SGAlbumPlacesLeft(nil, @"one", m, now), @"one", album, now));
    NSDictionary *many = nil;
    for (int i = 0; i < 130; i++) {
        m = song(2, 5);
        m.context = [NSString stringWithFormat:@"spotify:album:%d", i];
        many = SGAlbumPlacesLeft(many, @"one", m, now + i);
    }
    HARNESS_CHECK(many.count == 100);
    HARNESS_CHECK(!SGAlbumPlaceIn(many, @"one", @"spotify:album:29", now + 130));
    HARNESS_CHECK(SGAlbumPlaceIn(many, @"one", @"spotify:album:30", now + 130));
    HARNESS_CHECK([NSPropertyListSerialization propertyList:many isValidForFormat:NSPropertyListBinaryFormat_v1_0]);
}

int main(void) { @autoreleasepool {
    following();
    taps();
    places();
    HARNESS_CHECK([SGPlaceTime(134.9) isEqual:@"2:14"] && [SGPlaceTime(0) isEqual:@"0:00"] && [SGPlaceTime(3734) isEqual:@"1:02:14"]);
    puts("PASS: listening time, stray taps and album places");
    return 0;
} }
