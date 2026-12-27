#import "SGArtistAIBadge.h"

BOOL SGArtistAINativeMarker(NSString *marker) {
    if (![marker localizedCaseInsensitiveContainsString:@"ai"]) return NO;
    return [marker rangeOfString:@"(?i)(?<![\\p{L}\\d])ai[ ._-]*persona(?:[ ._-]*badge)?(?![\\p{L}\\d])"
                          options:NSRegularExpressionSearch].location != NSNotFound;
}

BOOL SGArtistAIDisclosed(NSString *text) {
    if (!text.length) return NO;
    static NSRegularExpression *disclosure, *negative, *visual;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        negative = [NSRegularExpression regularExpressionWithPattern:
            @"\\b(?:(?:no|not|never|anti|without|zero|non|(?:is|are|do|does)n['’]t)[\\s-]+(?:(?:an?|using|made|created|generated|with|any|use|of|suno|udio)\\s+)*ai\\b|human[\\s-]*made\\b|ai[\\s-]*free\\b)"
             "|\\b(?:oppos(?:e[ds]?|ing|ition)|against|(?:reject|boycott|avoid)(?:s|ed|ing)?)\\b[^.!?]*\\bai\\b"
             "|(?:ai|인공지능).{0,24}(?:아닙|아니|않|없)"
            options:NSRegularExpressionCaseInsensitive error:nil];
        visual = [NSRegularExpression regularExpressionWithPattern:
            @"\\b(?:covers?|art|artworks?|visuals?|videos?|photos?|photographs?|photography|images?|illustrations?|graphics?|animations?)\\b"
            options:NSRegularExpressionCaseInsensitive error:nil];
        disclosure = [NSRegularExpression regularExpressionWithPattern:
            @"\\b(?:ai[\\s-]+(?:generated[\\s-]+(?:music|artist)|artist|music project|band|singer)"
             "|(?:^|(?:music|songs?|albums?|tracks?|vocals?|project|artist|band|singer)\\s+(?:(?:is|was|are|were)\\s+)?)"
             "(?:(?:created|made|generated) (?:with|using) (?:suno |udio )?ai|(?:suno|udio) ai)$)\\b"
             "|\\b(?:ai|인공지능)\\s+(?:아티스트|생성\\s*음악)(?:입니다|예요|이에요)?\\b"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSRange range = NSMakeRange(0, text.length);
    if ([negative firstMatchInString:text options:0 range:range]) return NO;
    for (NSString *line in [text componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@".!?\n"]]) {
        NSString *sentence = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSRange part = NSMakeRange(0, sentence.length);
        if (![visual firstMatchInString:sentence options:0 range:part] &&
            [disclosure firstMatchInString:sentence options:0 range:part]) return YES;
    }
    return NO;
}

BOOL SGArtistIsAI(NSString *uri, NSDictionary *overrides, BOOL native, BOOL disclosed) {
    NSNumber *override = uri ? overrides[uri] : nil;
    return override && SGArtistAIOverrideValid(uri, override) ? override.boolValue : native || disclosed;
}

void SGArtistSetAIOverride(NSString *uri, BOOL marked) {
    if (!SGSpotifyValidURI(uri, @"artist")) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *overrides = [[defaults dictionaryForKey:SGKeyArtistAIOverrides] mutableCopy] ?: [NSMutableDictionary dictionary];
    overrides[uri] = @(marked);
    [defaults setObject:overrides forKey:SGKeyArtistAIOverrides];
}
