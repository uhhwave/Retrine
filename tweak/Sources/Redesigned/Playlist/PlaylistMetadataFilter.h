// Playlist & Liked Songs redesign: pure helpers for metadata token filtering, Liked row subtitles, and edit validation.
// Foundation-only so host unit tests include it directly.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGRLikedRowLine) {
    SGRLikedRowLineArtist = 0,
    SGRLikedRowLineArtistAlbum = 1,
    SGRLikedRowLineArtistDate = 2,
    SGRLikedRowLineCount,
};

static inline NSString *sgr_plTrim(NSString *text) {
    if (!text.length) return nil;
    NSString *clean = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return clean.length ? clean : nil;
}

static inline NSArray<NSString *> *sgr_plSplitBullets(NSString *line) {
    static NSRegularExpression *sep;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sep = [NSRegularExpression regularExpressionWithPattern:@"\\s*[•·‧]\\s*" options:0 error:NULL];
    });
    NSString *clean = sgr_plTrim(line);
    if (!clean) return @[];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    NSUInteger cursor = 0;
    for (NSTextCheckingResult *match in [sep matchesInString:clean options:0 range:NSMakeRange(0, clean.length)]) {
        NSString *piece = sgr_plTrim([clean substringWithRange:NSMakeRange(cursor, match.range.location - cursor)]);
        if (piece) [tokens addObject:piece];
        cursor = NSMaxRange(match.range);
    }
    NSString *tail = sgr_plTrim([clean substringFromIndex:cursor]);
    if (tail) [tokens addObject:tail];
    return tokens;
}

static inline BOOL sgr_plIsSavesToken(NSString *token) {
    static NSRegularExpression *savesRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        savesRe = [NSRegularExpression regularExpressionWithPattern:
            @"(?:\\b(?:saves?|likes?|enregistrements?|guardados?|salvataggi|mal\\s+gespeichert|сохранени[ейя])\\b|"
             "저장|좋아요|保存|いいね|收藏|讚|赞)"
            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [savesRe firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline BOOL sgr_plIsDurationToken(NSString *token) {
    static NSRegularExpression *durRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        durRe = [NSRegularExpression regularExpressionWithPattern:
            @"(?:[0-9]+\\s*(?:hrs?|hours?|mins?|minutes?|secs?|seconds?|std\\.?|sek\\.?|heures?|minutos?|segundos?|ore|minuti|ч\\.?|мин\\.?|сек\\.?|시간|분|초|時間|分|秒|小时|小時|分钟|分鐘)|"
             "\\b[0-9]+\\s*[hms]\\b|[0-9]+:[0-9]{2})"
            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [durRe firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline BOOL sgr_plIsCountToken(NSString *token) {
    static NSRegularExpression *countRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        countRe = [NSRegularExpression regularExpressionWithPattern:
            @"(?:(?:[0-9][0-9.,\\s]*)\\s*(?:songs?|tracks?|episodes?|items?|titres?|canciones|canción|canções|brani|titel|lieder?|трек(?:а|ов)?|bài\\s*hát|เพลง|lagu|곡|曲|首)|"
             "(?:곡|트랙|songs?|tracks?)\\s*[0-9][0-9.,\\s]*개?)"
            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [countRe firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline NSString *SGRPlaylistFilterLengthLine(NSString *line, BOOL hideSaves, BOOL hideCount, BOOL hideLength) {
    NSString *trimmed = sgr_plTrim(line);
    if (!trimmed) return nil;
    if (!hideSaves && !hideCount && !hideLength) return trimmed;
    NSArray<NSString *> *tokens = sgr_plSplitBullets(trimmed);
    NSMutableArray<NSString *> *kept = [NSMutableArray arrayWithCapacity:tokens.count];
    for (NSString *token in tokens) {
        if (hideSaves && sgr_plIsSavesToken(token)) continue;
        if (hideLength && sgr_plIsDurationToken(token)) continue;
        if (hideCount && sgr_plIsCountToken(token)) continue;
        [kept addObject:token];
    }
    return kept.count ? [kept componentsJoinedByString:@" • "] : nil;
}

static inline SGRLikedRowLine SGRLikedRowLineFromInteger(NSInteger raw) {
    return raw >= SGRLikedRowLineArtist && raw < SGRLikedRowLineCount ? (SGRLikedRowLine)raw : SGRLikedRowLineArtist;
}

static inline BOOL SGRLikedRowLineValid(id value) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double d = [value doubleValue];
    NSInteger raw = [value integerValue];
    return isfinite(d) && d == (double)raw && raw >= SGRLikedRowLineArtist && raw < SGRLikedRowLineCount;
}

static inline NSString *SGRLikedFormatSubtitle(NSString *artist, NSString *album, NSString *dateAdded, SGRLikedRowLine mode) {
    NSString *a = sgr_plTrim(artist);
    NSString *extra = nil;
    if (mode == SGRLikedRowLineArtistAlbum) extra = sgr_plTrim(album);
    else if (mode == SGRLikedRowLineArtistDate) extra = sgr_plTrim(dateAdded);
    if (a.length && extra.length) return [NSString stringWithFormat:@"%@ • %@", a, extra];
    if (a.length) return a;
    return extra.length ? extra : nil;
}

static inline BOOL sgr_validPlaylistURI(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return NO;
    static NSString *const prefix = @"spotify:playlist:";
    if (![uri hasPrefix:prefix]) return NO;
    NSString *ident = [uri substringFromIndex:prefix.length];
    if (ident.length != 22) return NO;
    for (NSUInteger i = 0; i < ident.length; i++) {
        unichar c = [ident characterAtIndex:i];
        BOOL ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
        if (!ok) return NO;
    }
    return YES;
}

enum { SGRPlaylistEditLimit = 500, SGRPlaylistFieldLimit = 2000 };

static inline BOOL SGRPlaylistEntryValid(id key, id fields) {
    if (!sgr_validPlaylistURI(key) || ![fields isKindOfClass:NSDictionary.class]) return NO;
    if (![fields count] || [fields count] > 2) return NO;
    for (id field in fields) {
        if (![field isKindOfClass:NSString.class]) return NO;
        if (![field isEqual:@"name"] && ![field isEqual:@"description"]) return NO;
        NSString *text = fields[field];
        if (![text isKindOfClass:NSString.class] || text.length > SGRPlaylistFieldLimit) return NO;
    }
    return YES;
}

static inline BOOL SGRPlaylistEditsValid(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *dict = (NSDictionary *)value;
    if (dict.count > SGRPlaylistEditLimit) return NO;
    for (id key in dict) if (!SGRPlaylistEntryValid(key, dict[key])) return NO;
    return YES;
}

static inline NSDictionary *SGRPlaylistValidEdits(id raw) {
    if (![raw isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *edits = [NSMutableDictionary dictionary];
    for (id key in raw) {
        if (!SGRPlaylistEntryValid(key, raw[key])) continue;
        edits[key] = raw[key];
    }
    return [edits copy];
}
