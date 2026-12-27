// Search redesign: pure helpers for suggestions mode resolution, content-kind classification, and hide inheritance.
// Foundation-only so host unit tests include it directly.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGRSearchSuggestionsMode) {
    SGRSearchSuggestionsChips = 0,
    SGRSearchSuggestionsRows = 1,
    SGRSearchSuggestionsOff = 2,
    SGRSearchSuggestionsCount,
};

typedef NS_ENUM(NSInteger, SGRSearchContentKind) {
    SGRSearchContentUnknown = 0,
    SGRSearchContentSong,
    SGRSearchContentArtist,
    SGRSearchContentAlbum,
    SGRSearchContentPlaylist,
    SGRSearchContentPodcast,
    SGRSearchContentAudiobook,
    SGRSearchContentProfile,
    SGRSearchContentGenre,
    SGRSearchContentCard,
};

static inline SGRSearchSuggestionsMode SGRSearchResolveSuggestionsMode(NSNumber *storedSuggestions, BOOL legacyCompletion) {
    if ([storedSuggestions isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)storedSuggestions) != CFBooleanGetTypeID()) {
        NSInteger raw = storedSuggestions.integerValue;
        if (raw >= SGRSearchSuggestionsChips && raw < SGRSearchSuggestionsCount) return (SGRSearchSuggestionsMode)raw;
    }
    return legacyCompletion ? SGRSearchSuggestionsChips : SGRSearchSuggestionsRows;
}

static inline BOOL SGRSearchSuggestionsModeValid(id value) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double d = [value doubleValue];
    NSInteger raw = [value integerValue];
    return isfinite(d) && d == (double)raw && raw >= SGRSearchSuggestionsChips && raw < SGRSearchSuggestionsCount;
}

static inline BOOL SGRSearchResolveHidesKind(SGRSearchContentKind kind, NSNumber *storedOverride, BOOL homeHidePodcasts) {
    if ([storedOverride isKindOfClass:NSNumber.class]) return storedOverride.boolValue;
    if (kind == SGRSearchContentPodcast || kind == SGRSearchContentAudiobook) return homeHidePodcasts;
    return NO;
}

static inline SGRSearchContentKind SGRSearchClassifyResult(NSString *identifier, NSString *subtitleText) {
    NSString *ident = identifier.lowercaseString ?: @"";
    if (ident.length) {
        if ([ident containsString:@"trackrow"]) return SGRSearchContentSong;
        if ([ident containsString:@"artistrow"]) return SGRSearchContentArtist;
        if ([ident containsString:@"albumrow"]) return SGRSearchContentAlbum;
        if ([ident containsString:@"playlistrow"]) return SGRSearchContentPlaylist;
        if ([ident containsString:@"audiobookrow"] || [ident containsString:@"audiobook"]) return SGRSearchContentAudiobook;
        if ([ident containsString:@"podcastrow"] || [ident containsString:@"showrow"] || [ident containsString:@"episoderow"]) return SGRSearchContentPodcast;
        if ([ident containsString:@"profilerow"] || [ident containsString:@"userrow"]) return SGRSearchContentProfile;
        if ([ident containsString:@"genrerow"] || [ident containsString:@"categorycard"]) return SGRSearchContentGenre;
        if ([ident containsString:@"editorialcard"] || [ident containsString:@"featuringcard"] || [ident containsString:@"promocard"]) return SGRSearchContentCard;
    }
    NSString *sub = [subtitleText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    if (!sub.length) return SGRSearchContentUnknown;
    NSRange bullet = [sub rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"•·‧"]];
    NSString *head = bullet.location == NSNotFound ? sub : [[sub substringToIndex:bullet.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!head.length) return SGRSearchContentUnknown;

    static NSSet<NSString *> *songs, *artists, *albums, *playlists, *podcasts, *audiobooks, *profiles, *genres;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        songs = [NSSet setWithArray:@[@"song", @"track", @"곡", @"曲", @"歌曲", @"canción", @"titre", @"brano", @"трек"]];
        artists = [NSSet setWithArray:@[@"artist", @"아티스트", @"アーティスト", @"艺人", @"藝人", @"artista", @"artiste", @"künstler", @"исполнитель"]];
        albums = [NSSet setWithArray:@[@"album", @"single", @"ep", @"compilation", @"앨범", @"싱글", @"アルバム", @"シングル", @"专辑", @"專輯", @"单曲", @"單曲", @"álbum", @"альбом"]];
        playlists = [NSSet setWithArray:@[@"playlist", @"플레이리스트", @"プレイリスト", @"歌单", @"播放清單", @"плейлист"]];
        podcasts = [NSSet setWithArray:@[@"podcast", @"podcast & show", @"episode", @"show", @"팟캐스트", @"에피소드", @"ポッドキャスト", @"エピソード", @"播客", @"单集", @"單集", @"подкаст", @"выпуск"]];
        audiobooks = [NSSet setWithArray:@[@"audiobook", @"오디오북", @"オーディオブック", @"有声书", @"有聲書", @"audiolibro", @"livre audio", @"hörbuch", @"аудиокнига"]];
        profiles = [NSSet setWithArray:@[@"profile", @"user", @"프로필", @"プロフィール", @"个人资料", @"個人檔案", @"perfil", @"profil", @"профиль"]];
        genres = [NSSet setWithArray:@[@"genre", @"mood", @"장르", @"ジャンル", @"流派", @"género", @"жанр"]];
    });

    if ([songs containsObject:head]) return SGRSearchContentSong;
    if ([artists containsObject:head]) return SGRSearchContentArtist;
    if ([albums containsObject:head]) return SGRSearchContentAlbum;
    if ([playlists containsObject:head]) return SGRSearchContentPlaylist;
    if ([podcasts containsObject:head]) return SGRSearchContentPodcast;
    if ([audiobooks containsObject:head]) return SGRSearchContentAudiobook;
    if ([profiles containsObject:head]) return SGRSearchContentProfile;
    if ([genres containsObject:head]) return SGRSearchContentGenre;
    return SGRSearchContentUnknown;
}
