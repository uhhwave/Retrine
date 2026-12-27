// Artist redesign: pure helpers for liked songs style validation, listener visibility, and section classification.
// Foundation-only so host unit tests include it directly.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGRArtistLikedStyle) {
    SGRArtistLikedStylePill = 0,
    SGRArtistLikedStyleHeader = 1,
    SGRArtistLikedStyleCovers = 2,
    SGRArtistLikedStylePopular = 3,
    SGRArtistLikedStyleCount,
};

typedef NS_ENUM(NSInteger, SGRArtistSectionKind) {
    SGRArtistSectionUnknown = 0,
    SGRArtistSectionPopular,
    SGRArtistSectionLatest,
    SGRArtistSectionAlbums,
    SGRArtistSectionSingles,
    SGRArtistSectionCompilations,
    SGRArtistSectionAppearsOn,
};

static inline SGRArtistLikedStyle SGRArtistLikedStyleFromInteger(NSInteger raw) {
    return raw >= SGRArtistLikedStylePill && raw < SGRArtistLikedStyleCount ? (SGRArtistLikedStyle)raw : SGRArtistLikedStylePill;
}

static inline BOOL SGRArtistLikedStyleValid(id value) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double d = [value doubleValue];
    NSInteger raw = [value integerValue];
    return isfinite(d) && d == (double)raw && raw >= SGRArtistLikedStylePill && raw < SGRArtistLikedStyleCount;
}

static inline BOOL SGRArtistShouldShowListenersInHeader(BOOL hideListeners, BOOL listenersInAbout, BOOL hideAbout) {
    if (hideListeners) return NO;
    if (listenersInAbout && !hideAbout) return NO;
    return YES;
}

static inline BOOL SGRArtistShouldHideLikedListRow(BOOL hideLikedPill, SGRArtistLikedStyle style) {
    return hideLikedPill || style == SGRArtistLikedStyleHeader || style == SGRArtistLikedStylePopular;
}

static inline NSString *sgr_artistNormHeading(NSString *heading) {
    if (!heading.length) return nil;
    NSString *clean = [heading stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!clean.length) return nil;
    return clean.precomposedStringWithCanonicalMapping.lowercaseString;
}

static inline SGRArtistSectionKind SGRArtistClassifyHeading(NSString *heading) {
    NSString *norm = sgr_artistNormHeading(heading);
    if (!norm.length) return SGRArtistSectionUnknown;

    static NSSet<NSString *> *popular, *latest, *albums, *singles, *compilations, *appears;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        popular = [NSSet setWithArray:@[
            @"popular", @"인기", @"人気", @"热门", @"熱門", @"populares", @"populaire",
            @"beliebt", @"popolari", @"популярные", @"populer", @"phổ biến", @"ยอดนิยม"
        ]];
        latest = [NSSet setWithArray:@[
            @"latest release", @"latest releases", @"최신 발매", @"최신 음악", @"最新リリース",
            @"最新发布", @"最新發布", @"último lanzamiento", @"últimos lanzamientos",
            @"dernière sortie", @"neueste veröffentlichung", @"ultima uscita", @"последний релиз"
        ]];
        albums = [NSSet setWithArray:@[
            @"albums", @"album", @"앨범", @"アルバム", @"专辑", @"專輯", @"álbumes", @"álbuns",
            @"alben", @"альбомы", @"álbum"
        ]];
        singles = [NSSet setWithArray:@[
            @"singles and eps", @"singles & eps", @"singles", @"eps", @"싱글 및 ep", @"싱글",
            @"シングルとep", @"シングル", @"单曲和 ep", @"單曲與 ep", @"单曲", @"單曲",
            @"sencillos y ep", @"singles et ep", @"singles und eps", @"singoli ed ep", @"синглы и ep"
        ]];
        compilations = [NSSet setWithArray:@[
            @"compilations", @"컴필레이션", @"コンピレーション", @"合辑", @"合輯",
            @"recopilatorios", @"compilações", @"сборники", @"compilation"
        ]];
        appears = [NSSet setWithArray:@[
            @"appears on", @"참여 앨범", @"参加作品", @"收录于", @"收錄於",
            @"aparece en", @"apparaît sur", @"erscheint auf", @"appare su", @"присутствует на"
        ]];
    });

    if ([popular containsObject:norm]) return SGRArtistSectionPopular;
    if ([latest containsObject:norm]) return SGRArtistSectionLatest;
    if ([albums containsObject:norm]) return SGRArtistSectionAlbums;
    if ([singles containsObject:norm]) return SGRArtistSectionSingles;
    if ([compilations containsObject:norm]) return SGRArtistSectionCompilations;
    if ([appears containsObject:norm]) return SGRArtistSectionAppearsOn;
    return SGRArtistSectionUnknown;
}

static inline NSString *SGRArtistLikedCompactLabel(NSString *title, NSString *subtitle) {
    NSString *first = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *second = [subtitle stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (second.length) {
        static NSRegularExpression *digits;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            digits = [NSRegularExpression regularExpressionWithPattern:@"[0-9]+" options:0 error:NULL];
        });
        if ([digits firstMatchInString:second options:0 range:NSMakeRange(0, second.length)]) return second;
    }
    if (first.length) return first;
    return second.length ? second : nil;
}
