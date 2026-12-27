#import "Core/SGCore.h"
#import "LyricsSourceState.h"
#import "LyricsCache.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Settings/SGPageStyle.h"
#import "Headers/SPTPlayer.h"

static NSMutableDictionary<NSString *, NSString *> *sg_credits;
static SGLyricsRecency sg_creditOrder;
// Spotify's own has_lyrics per track, as its metadata said. The player's metadata is read many
// times a second while a list scrolls, so a value already noted costs one lookup and no write.
static NSMutableDictionary<NSString *, NSNumber *> *sg_spotifyHas;
static SGLyricsRecency sg_spotifyHasOrder = {.limit = 200, .ttl = SGLyricsMemoSeconds};

void SGLyricsInitializeMetadata(NSUInteger keptTracks) {
    sg_credits = [NSMutableDictionary dictionary];
    sg_creditOrder.limit = keptTracks;
    sg_spotifyHas = [NSMutableDictionary dictionary];
}

NSInteger SGLyricsSpotifyHas(NSString *trackID) {
    SGLyricsSourcesSetUp();
    if (!trackID) return -1;
    @synchronized (sg_spotifyHas) {
        NSNumber *has = SGLyricsCacheGet(sg_spotifyHas, &sg_spotifyHasOrder, trackID);
        return has ? has.integerValue : -1;
    }
}

void SGLyricsNoteSpotifyHas(NSString *trackID, BOOL has) {
    SGLyricsSourcesSetUp();
    if (!trackID.length) return;
    @synchronized (sg_spotifyHas) {
        NSNumber *noted = sg_spotifyHas[trackID];
        if (noted && noted.boolValue == has && [NSDate.date timeIntervalSinceDate:sg_spotifyHasOrder.saved[trackID]] < SGLyricsMemoSeconds) return;
        SGLyricsCachePut(sg_spotifyHas, &sg_spotifyHasOrder, trackID, @(has));
    }
}

// The player knows every track it has played by name, which is what every source but Musixmatch
// searches by. The track is looked up by id rather than compared with the one playing now: a lyrics
// request often lands a beat before the player moves on to its track, and comparing then left the
// query nameless. A track the player has not reported starts with nothing, and the first source
// that matches by id fills the rest in.
// Main queue. Small: a name is only needed until the track's walk has started.
static NSMutableDictionary<NSString *, NSArray<NSString *> *> *sg_names;
static SGLyricsRecency sg_nameOrder = {.limit = 64};

void SGLyricsNoteTrackNames(NSString *trackID, NSString *title, NSString *artist) {
    if (!trackID.length || !title.length || !artist.length) return;
    if (!sg_names) sg_names = NSMutableDictionary.dictionary;
    SGLyricsCachePut(sg_names, &sg_nameOrder, trackID, @[title, artist]);
}

SGLyricsQuery *SGLyricsQueryFor(NSString *trackID) {
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.trackID = trackID;
    // A local file is named by its own key: its tags, and the names the user gave it over them.
    NSDictionary *local = SGLocalFileInfo(trackID);
    if (local) {
        query.title = local[@"title"];
        query.artist = local[@"artist"];
        query.album = local[@"album"];
        query.seconds = [local[@"seconds"] integerValue];
        return query;
    }
    SPTPlayerTrack *track = SGKaraokeTrackFor(trackID);
    if (!track) {
        NSArray<NSString *> *names = SGLyricsCacheGet(sg_names, &sg_nameOrder, trackID);
        query.title = names.firstObject;
        query.artist = names.lastObject;
        return query;
    }
    query.title = track.trackTitle;
    query.artist = track.artistName;
    NSDictionary<NSString *, NSString *> *metadata = track.metadata;
    query.video = [metadata[@"media.type"] isEqual:@"video"];
    // With "every track" on, the metadata hook has just noted Spotify's own verdict and forced has_lyrics on;
    // off, nothing notes it and has_lyrics is Spotify's own.
    id has = metadata[@"has_lyrics"];
    if (has && SGLyricsSpotifyHas(trackID) < 0) SGLyricsNoteSpotifyHas(trackID, [@"true" isEqual:has]);
    id album = metadata[@"album_title"];
    id length = metadata[@"duration"];
    if ([album isKindOfClass:NSString.class]) query.album = album;
    if ([length respondsToSelector:@selector(integerValue)]) query.seconds = [length integerValue] / 1000;
    // Read as Spotify's own -[NSDictionary spt_metadata_isExplicit] does. A track the player has only the id of has no length either.
    id explicit = metadata[@"is_explicit"];
    query.clean = length && !([explicit respondsToSelector:@selector(boolValue)] && [explicit boolValue]);
    if (metadata) query.mark = [NSString stringWithFormat:@"%@, %@ length", explicit ?: @"not there", length ? @"with a" : @"no"];
    return query;
}

NSString *SGLyricsRawCreditFor(NSString *trackID) {
    SGLyricsSourcesSetUp();
    @synchronized (sg_credits) { return trackID ? SGLyricsCacheGet(sg_credits, &sg_creditOrder, trackID) : nil; }
}

NSString *SGLyricsCreditFor(NSString *trackID) {
    return SGLyricsRawCreditFor(NSThread.isMainThread ? SGKaraokeLinesTrack(trackID) : trackID);
}

void SGLyricsSetCredit(NSString *trackID, NSString *name) {
    SGLyricsSourcesSetUp();
    if (!trackID.length) return;
    @synchronized (sg_credits) {
        SGLyricsCachePut(sg_credits, &sg_creditOrder, trackID, name ?: @"Spotify");
    }
}

void SGLyricsForgetCredit(NSString *trackID) {
    @synchronized (sg_credits) { SGLyricsCacheRemove(sg_credits, &sg_creditOrder, trackID); }
}

void SGLyricsOpenCreditLinks(NSArray<SGLyricsLink *> *links, UIView *from) {
    if (!links.count) return;
    if (links.count == 1) {
        [UIApplication.sharedApplication openURL:links.firstObject.url options:@{} completionHandler:nil];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (SGLyricsLink *link in links) {
        NSURL *url = link.url;
        [sheet addAction:[UIAlertAction actionWithTitle:link.title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = from;
    sheet.popoverPresentationController.sourceRect = from.bounds;
    SGPresentDark(sheet);
    [SGTopController() presentViewController:sheet animated:YES completion:nil];
}
