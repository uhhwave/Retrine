#import "MusicResults.h"
#import "Shared/VitrineDJ/SGDJRequest.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

NSString *SGMusicTrackURI(NSData *answer, SGMusicMatch *song) {
    for (SGDJFound *result in SGDJFoundIn(answer)) {
        if (!SGSpotifyValidURI(result.uri, @"track") || [result.name caseInsensitiveCompare:song.title] != NSOrderedSame) continue;
        for (NSString *artist in result.artists)
            if ([artist caseInsensitiveCompare:song.artist] == NSOrderedSame) return result.uri;
        if ([[result.artists componentsJoinedByString:@", "] caseInsensitiveCompare:song.artist] == NSOrderedSame) return result.uri;
    }
    return nil;
}

NSURL *SGMusicSearchURI(SGMusicMatch *song) {
    if (!song) return [NSURL URLWithString:@"spotify:search"];
    NSString *words = [NSString stringWithFormat:@"%@ %@", song.title, song.artist];
    NSString *encoded = [words stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    return [NSURL URLWithString:[@"spotify:search:" stringByAppendingString:encoded]];
}

enum { historyLimit = 30 };
NSNotificationName const SGMusicHistoryChanged = @"SGMusicHistoryChanged";
NSArray<NSDictionary *> *SGMusicHistory(NSUserDefaults *store) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *entry in [store arrayForKey:SGKeyMusicHistory]) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"title"] isKindOfClass:NSString.class] ||
            ![entry[@"artist"] isKindOfClass:NSString.class]) continue;
        NSString *uri = entry[@"uri"];
        if (!SGSpotifyValidURI(uri, @"track")) {
            SGMusicMatch *song = [SGMusicMatch new];
            song.title = entry[@"title"];
            song.artist = entry[@"artist"];
            if (![SGMusicSearchURI(song).absoluteString isEqual:uri]) continue;
        }
        [items addObject:entry];
        if (items.count == historyLimit) break;
    }
    return items;
}

void SGMusicRemember(NSUserDefaults *store, SGMusicMatch *song) {
    NSMutableArray *items = [NSMutableArray arrayWithObject:@{@"title":song.title, @"artist":song.artist,
        @"uri":song.trackURI ?: SGMusicSearchURI(song).absoluteString}];
    for (NSDictionary *entry in SGMusicHistory(store)) {
        if ([entry[@"title"] isEqual:song.title] && [entry[@"artist"] isEqual:song.artist]) continue;
        [items addObject:entry];
        if (items.count == historyLimit) break;
    }
    [store setObject:items forKey:SGKeyMusicHistory];
    [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHistoryChanged object:store];
}
void SGMusicClear(NSUserDefaults *store) {
    [store removeObjectForKey:SGKeyMusicHistory];
    [NSNotificationCenter.defaultCenter postNotificationName:SGMusicHistoryChanged object:store];
}
