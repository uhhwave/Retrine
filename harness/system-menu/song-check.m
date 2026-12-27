#import "Shared/Player/SongMenu.h"
#import "Shared/Player/SongMenuAlbum.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"

static SGSpotifyMetadataReply respond;
static NSString *requestedURI;
static BOOL cancelled;

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    NSArray *entity = SGPBParse(SGPBFirst(SGPBParse(body), 2).payload);
    requestedURI = SGPBText(SGPBFirst(entity, 1));
    respond = done;
    return ^{ cancelled = YES; };
}

#import "song-reply.h"

static void check(BOOL ok, NSString *message) {
    if (!ok) {
        NSLog(@"FAILED: %@", message);
        exit(1);
    }
}

int main(void) {
    @autoreleasepool {
        NSString *one = @"spotify:track:0VjIjW4GlUZAMYd2vXMi3b", *two = @"spotify:track:0000000000000000000002";
        NSString *contextual = [one stringByAppendingString:@"?context=spotify:playlist:37i9dQZF1F5p3rmiWPIYgZ&rowId=abc#row"];
        check(SGSongMenuTrack(one) && SGSongMenuTrack(@"spotify:local:A:B:C:1"), @"catalog and local songs");
        check(SGSongMenuTrack(contextual), @"Liked Songs contextual track");
        NSString *local = @"spotify:local:A#B:Album:Why?:180";
        check([SGSongMenuCanonicalURI(local) isEqual:local] &&
              [SGSongMenuCanonicalURI([local stringByAppendingString:@"?context=spotify:playlist:list"]) isEqual:local],
              @"local tag punctuation survives removal of context after duration");
        check(!SGSongMenuTrack(@"spotify:track:short?track=spotify:track:0VjIjW4GlUZAMYd2vXMi3b"), @"context cannot repair a malformed ID");
        for (NSString *kind in @[@"episode", @"album", @"playlist", @"artist", @"user", @"show", @"audiobook"])
            check(!SGSongMenuTrack([NSString stringWithFormat:@"spotify:%@:0000000000000000000001?track=%@", kind, one]), kind);
        NSString *first = SGSongMenuSubtitle(@"A • B", @"Record");
        check([first isEqual:@"A • B • Record"], @"bullet in artist name");
        check([SGSongMenuSubtitle(first, @"Record") isEqual:@"A • B • Record"], @"already shown album on layout");
        check(!SGSongMenuSubtitle(@"A", nil) && !SGSongMenuSubtitle(@"A", @"  "), @"no blank suffix");
        SGSongMenuAlbum *lookup = [SGSongMenuAlbum new];
        __block NSMutableArray *shown = [NSMutableArray array];
        void (^show)(SGSongMenuRecord *) = ^(SGSongMenuRecord *record) {
            [shown addObject:SGSongMenuSubtitle(record.albumArtist, record.album)];
        };
        [lookup load:one completion:show];
        check(respond != nil, @"missing lookup");
        respond(songReply(one, @"A"), 200, nil);
        [lookup load:two completion:show];
        check(cancelled, @"reuse cancels old request");
        cancelled = NO;
        respond(songReply(two, @"A"), 200, nil);
        [lookup cancel];
        check(cancelled, @"dismissal cancels transfer");
        [lookup load:one completion:show];
        respond(songReply(two, @"A"), 200, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            check(!shown.count, @"dismissed, stale or wrong-track response was shown");
            [lookup load:contextual completion:show];
            check([requestedURI isEqual:one], @"TRACK_V4 receives only the bare catalog URI");
            respond(songReply(one, @"A"), 200, nil);
            dispatch_async(dispatch_get_main_queue(), ^{
                check([shown isEqual:@[@"A • Record"]], @"matching TRACK_V4 album excludes track guests");
                [lookup load:one completion:show];
                check([shown isEqual:@[@"A • Record", @"A • Record"]], @"bare track shares contextual lookup cache");
                [SGSongMenuAlbum loadTrack:one completion:^(SGSongMenuRecord *record) {
                    check([record.trackArtist isEqual:@"A, B"], @"cached track credit keeps the guest for blocking");
                }];
                puts("song menu album: passed");
                exit(0);
            });
        });
    }
    dispatch_main();
}
