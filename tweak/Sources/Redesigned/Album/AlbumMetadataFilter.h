// Album redesign: pure header/footer metadata token filtering. Foundation-only so host tests include it directly.
#import <Foundation/Foundation.h>

static inline NSString *sgr_albumTrim(NSString *text) {
    if (!text.length) return nil;
    static NSCharacterSet *marks;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];
        [set addCharactersInString:@"\u200e\u200f\u2066\u2067\u2068\u2069"];
        marks = [set copy];
    });
    NSString *clean = [text stringByTrimmingCharactersInSet:marks];
    return clean.length ? clean : nil;
}

static inline BOOL sgr_albumIsBulletOnly(NSString *token) {
    static NSCharacterSet *bullets;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bullets = [NSCharacterSet characterSetWithCharactersInString:@"•·‧|—–-., "];
    });
    return token.length > 0 && [token stringByTrimmingCharactersInSet:bullets].length == 0;
}

static inline NSArray<NSString *> *sgr_albumSplitBullets(NSArray<NSString *> *parts) {
    static NSRegularExpression *sep;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sep = [NSRegularExpression regularExpressionWithPattern:@"\\s*[•·‧]\\s*" options:0 error:NULL];
    });
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *part in parts) {
        if (![part isKindOfClass:NSString.class]) continue;
        NSString *clean = sgr_albumTrim(part);
        if (!clean || sgr_albumIsBulletOnly(clean)) continue;
        NSUInteger cursor = 0;
        for (NSTextCheckingResult *match in [sep matchesInString:clean options:0 range:NSMakeRange(0, clean.length)]) {
            NSString *piece = sgr_albumTrim([clean substringWithRange:NSMakeRange(cursor, match.range.location - cursor)]);
            if (piece && !sgr_albumIsBulletOnly(piece)) [tokens addObject:piece];
            cursor = NSMaxRange(match.range);
        }
        NSString *tail = sgr_albumTrim([clean substringFromIndex:cursor]);
        if (tail && !sgr_albumIsBulletOnly(tail)) [tokens addObject:tail];
    }
    return tokens;
}

static inline BOOL sgr_albumIsReleaseTypeToken(NSString *token) {
    static NSRegularExpression *exactType;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        exactType = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:album|álbum|single|ep|mini-album|compilation|recopilatorio|sencillo|singolo|"
             "앨범|싱글|컴필레이션|专辑|專輯|单曲|單曲|合辑|合輯|迷你专辑|迷你專輯|альбом|сингл|сборник|"
             "мини-альбом|đĩa đơn|tuyển tập|アルバム|シングル|ミニアルバム)$"
            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [exactType firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline BOOL sgr_albumHasFourDigitYear(NSString *token) {
    static NSRegularExpression *yearRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        yearRe = [NSRegularExpression regularExpressionWithPattern:@"(?<![0-9])(?:1[89]|2[01])[0-9]{2}(?![0-9])" options:0 error:NULL];
    });
    return [yearRe firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline NSString *sgr_albumStripInlineTypeOrYear(NSString *token, BOOL hideType, BOOL hideYear) {
    static NSRegularExpression *leadingType, *trailingYear;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        leadingType = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:album|álbum|single|ep|mini-album|compilation|recopilatorio|sencillo|singolo|"
             "앨범|싱글|컴필레이션|专辑|專輯|单曲|單曲|合辑|合輯|迷你专辑|迷你專輯|альбом|сингл|сборник|"
             "мини-альбом|đĩa đơn|tuyển tập|アルバム|シングル|ミニアルバム)(?:\\s+|\\s*[,•·‧-]\\s*)"
            options:NSRegularExpressionCaseInsensitive error:NULL];
        trailingYear = [NSRegularExpression regularExpressionWithPattern:
            @"(?:\\s+|\\s*[,•·‧-]\\s*)(?:1[89]|2[01])[0-9]{2}$"
            options:0 error:NULL];
    });
    NSString *result = token;
    if (hideType) {
        if (sgr_albumIsReleaseTypeToken(result)) return nil;
        NSString *stripped = sgr_albumTrim([leadingType stringByReplacingMatchesInString:result options:0 range:NSMakeRange(0, result.length) withTemplate:@""]);
        if (stripped.length && ![stripped isEqualToString:result]) result = stripped;
    }
    if (hideYear && result.length) {
        if (sgr_albumHasFourDigitYear(result)) {
            NSString *stripped = sgr_albumTrim([trailingYear stringByReplacingMatchesInString:result options:0 range:NSMakeRange(0, result.length) withTemplate:@""]);
            if (stripped.length && ![stripped isEqualToString:result] && !sgr_albumHasFourDigitYear(stripped)) {
                result = stripped;
            } else {
                return nil;
            }
        }
    }
    return result.length && !sgr_albumIsBulletOnly(result) ? result : nil;
}

static inline NSArray<NSString *> *SGRAlbumFilterMetadataParts(NSArray<NSString *> *parts, BOOL hideType, BOOL hideYear) {
    if (!parts.count) return @[];
    NSArray<NSString *> *tokens = sgr_albumSplitBullets(parts);
    if (!hideType && !hideYear) return tokens;
    NSMutableArray<NSString *> *kept = [NSMutableArray arrayWithCapacity:tokens.count];
    for (NSString *token in tokens) {
        NSString *filtered = sgr_albumStripInlineTypeOrYear(token, hideType, hideYear);
        if (filtered.length) [kept addObject:filtered];
    }
    return kept;
}

static inline NSString *SGRAlbumFilterMetadataLine(NSArray<NSString *> *parts, BOOL hideType, BOOL hideYear, BOOL rtl) {
    NSArray<NSString *> *kept = SGRAlbumFilterMetadataParts(parts, hideType, hideYear);
    if (!kept.count) return nil;
    if (!rtl) return [kept componentsJoinedByString:@" • "];
    return [NSString stringWithFormat:@"\u200f\u2068%@\u2069", [kept componentsJoinedByString:@"\u2069 • \u2068"]];
}

static inline BOOL sgr_albumIsDurationToken(NSString *token) {
    static NSRegularExpression *durRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        durRe = [NSRegularExpression regularExpressionWithPattern:
            @"(?:[0-9]+\\s*(?:hrs?|hours?|mins?|minutes?|secs?|seconds?|std\\.?|sek\\.?|heures?|minutos?|segundos?|ore|minuti|secondi|ч\\.?|мин\\.?|сек\\.?|시간|분|초|時間|分|秒|小时|小時|分钟|分鐘|秒钟|秒鐘)|"
             "\\b[0-9]+\\s*[hms]\\b|[0-9]+:[0-9]{2})"
            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [durRe firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline BOOL sgr_albumIsSongCountToken(NSString *token) {
    static NSRegularExpression *countRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        countRe = [NSRegularExpression regularExpressionWithPattern:
            @"(?:(?:[0-9][0-9.,\\s]*)\\s*(?:songs?|tracks?|titres?|canciones|canción|canções|canção|brani|brano|titel|lieder?|трек(?:а|ов)?|bài\\s*hát|เพลง|lagu|곡|曲|首)|"
             "(?:곡|트랙|songs?|tracks?)\\s*[0-9][0-9.,\\s]*개?)"
            options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [countRe firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline BOOL sgr_albumIsDateToken(NSString *token) {
    if (sgr_albumIsDurationToken(token) || sgr_albumIsSongCountToken(token)) return NO;
    if (sgr_albumHasFourDigitYear(token)) return YES;
    static NSRegularExpression *numericDate;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        numericDate = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:[0-9]{1,2}[./-][0-9]{1,2}(?:[./-][0-9]{2,4})?|[0-9]{4}년\\s*[0-9]{1,2}월\\s*[0-9]{1,2}일|[0-9]{4}年[0-9]{1,2}月[0-9]{1,2}日)$"
            options:0 error:NULL];
    });
    return [numericDate firstMatchInString:token options:0 range:NSMakeRange(0, token.length)] != nil;
}

static inline NSString *SGRAlbumFilterFooterText(NSString *text, BOOL hideDate, BOOL hideCount, BOOL hideLength) {
    NSString *trimmed = sgr_albumTrim(text);
    if (!trimmed) return nil;
    if (!hideDate && !hideCount && !hideLength) return trimmed;
    NSArray<NSString *> *lines = [trimmed componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSMutableArray<NSString *> *keptLines = [NSMutableArray arrayWithCapacity:lines.count];
    for (NSString *line in lines) {
        NSArray<NSString *> *tokens = sgr_albumSplitBullets(@[line]);
        NSMutableArray<NSString *> *keptTokens = [NSMutableArray arrayWithCapacity:tokens.count];
        for (NSString *token in tokens) {
            if (hideLength && sgr_albumIsDurationToken(token)) continue;
            if (hideCount && sgr_albumIsSongCountToken(token)) continue;
            if (hideDate && sgr_albumIsDateToken(token)) continue;
            [keptTokens addObject:token];
        }
        if (keptTokens.count) [keptLines addObject:[keptTokens componentsJoinedByString:@" • "]];
    }
    return keptLines.count ? [keptLines componentsJoinedByString:@"\n"] : nil;
}
