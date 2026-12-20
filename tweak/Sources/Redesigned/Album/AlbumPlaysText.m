// Presentation shared by the two count sources; unknown remote counts never become zeroes.
#import "Core/SGCore.h"
#import "Album.h"
#import "Shared/SpotifyMetadata/SGStreamNumber.h"

NSString *SGRAlbumPlaysText(NSUInteger plays) {
    return plays ? [NSString stringWithFormat:SGL(@"settings.album.play_counts.your_count", @"Your plays: %@"), SGStreamNumber(@(plays))] : nil;
}

NSString *SGRAlbumSpotifyPlaysText(NSNumber *plays) {
    return plays ? [NSString stringWithFormat:SGL(@"settings.album.play_counts.spotify_count", @"Spotify plays: %@"), SGStreamNumber(plays)] : nil;
}
