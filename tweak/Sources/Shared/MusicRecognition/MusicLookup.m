#import "MusicResults.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/LyricsSources/LyricsSources.h"

void SGMusicResolve(SGMusicMatch *song, void (^done)(NSString *uri)) {
    if (song.trackURI) { done(song.trackURI); return; }
    SGSpotifySearch(@"track", [NSString stringWithFormat:@"%@ %@", song.title, song.artist], ^(NSData *answer) {
        done(SGMusicTrackURI(answer, song));
    });
}

void SGMusicLyrics(SGMusicMatch *song, void (^done)(SGLyricsResult *result, BOOL offline)) {
    void (^deliver)(SGLyricsResult *) = ^(SGLyricsResult *result) {
        if (result.karaokeLines.count && !result.texts.count) {
            result = SGLyricsSnapshot(result);
            NSArray *starts, *texts;
            SGLyricsPageLines(result.karaokeLines, &starts, &texts);
            result.starts = starts;
            result.texts = texts;
        }
        done(result, !result.texts.count && SGLyricsRemotePathBlocked());
    };
    if (song.trackURI) {
        NSString *trackID = [song.trackURI substringFromIndex:@"spotify:track:".length];
        SGLyricsNoteTrackNames(trackID, song.title, song.artist);
        SGLyricsFetch(trackID, deliver);
        return;
    }
    if (!SGLyricsEnabled() || ![SGLyricsOrder() containsObject:@"lrclib"]) {
        deliver(nil);
        return;
    }
    SGLrcLibSearch(song.title, song.artist, 0, ^(NSArray<NSDictionary *> *records) {
        for (NSDictionary *record in records) {
            if (SGLyricsSongRank(song.title, song.artist, record[@"title"], @[record[@"artist"]]) != 3) continue;
            SGLyricsResult *result = SGLrcLibRecordResult(record[@"record"]);
            if (result) { deliver(result); return; }
        }
        deliver(nil);
    });
}
