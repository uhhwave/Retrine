// QQ Music, for the Mandarin, Cantonese and other Asian songs the rest have no timed lyrics for.
// QRC supplies real word clocks; when it cannot be read, the existing plain LRC request remains.
// Searched by title and artist, and a recording is only taken when its title
// is the track's, one of its singers is the track's artist and its length is about the track's, so a
// cover or a namesake by someone else is passed over.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import <zlib.h>

static NSString *const kAPI = @"https://u.y.qq.com/cgi-bin/musicu.fcg";
static const NSInteger kLengthSlack = 6;
static const NSUInteger kTrackLimit = 4;
static NSString *const kLyricRequest = @"music.musichallSong.PlayLyricInfo.GetPlayLyricInfo";

static NSDictionary *headers(void) {
    return @{@"Referer": @"https://y.qq.com/", @"User-Agent": SGLyricsBrowserAgent, @"Accept": @"application/json"};
}

static void ask(SGLyricsRequestContext *context, NSString *name, NSDictionary *request, id (^transform)(id), void (^done)(id reply)) {
    NSDictionary *body = @{@"comm": @{@"ct": @"19", @"cv": @"1859", @"uin": @"0"}, name: request};
    SGLyricsPostJSONTransformIn(context, [NSURL URLWithString:kAPI], headers(), body, ^id(id root) {
        id reply = SGLyricsField(root, name), data = SGLyricsField(reply, @"data");
        if (![SGLyricsField(root, @"code") isEqual:@0] || ![SGLyricsField(reply, @"code") isEqual:@0] ||
            ![data isKindOfClass:NSDictionary.class]) {
            [context noteFailure:YES];
            return nil;
        }
        return transform(data);
    }, done);
}

static void smartbox(SGLyricsRequestContext *context, NSString *key, NSString *section, void (^done)(NSArray *)) {
    NSURL *url = SGLyricsURL(@"https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg", @{@"key": key, @"format": @"json"});
    SGLyricsGetJSONTransformIn(context, url, headers(), ^id(id root) {
        id list = SGLyricsField(SGLyricsField(SGLyricsField(root, @"data"), section), @"itemlist");
        if (![SGLyricsField(root, @"code") isEqual:@0] || ![SGLyricsField(root, @"subcode") isEqual:@0] ||
            ![list isKindOfClass:NSArray.class]) {
            [context noteFailure:YES];
            return nil;
        }
        return list;
    }, done);
}

static void verifyTracks(SGLyricsRequestContext *context, NSArray *ids, NSDictionary *artists, NSString *title,
                         NSString *artist, NSInteger seconds, void (^done)(NSNumber *)) {
    NSMutableArray *types = [NSMutableArray array];
    for (NSUInteger i = 0; i < ids.count; i++) [types addObject:@0];
    ask(context, @"req", @{@"module": @"music.trackInfo.UniformRuleCtrl", @"method": @"CgiGetTrackInfo",
        @"param": @{@"ids": ids, @"types": types}}, ^id(id data) {
        id tracks = data[@"tracks"];
        if (![tracks isKindOfClass:NSArray.class]) { [context noteFailure:YES]; return nil; }
        NSNumber *best = nil;
        NSInteger closest = NSIntegerMax;
        for (NSDictionary *track in tracks) {
            if (![ids containsObject:SGLyricsField(track, @"id")]) continue;
            if (![SGLyricsMatchKey(track[@"name"]) isEqual:title] && ![SGLyricsMatchKey(track[@"title"]) isEqual:title]) continue;
            double interval = 0;
            SGLyricsNumber(track[@"interval"], &interval);
            NSInteger distance = seconds > 0 && interval > 0 ? labs((NSInteger)interval - seconds) : NSIntegerMax;
            if ((distance != NSIntegerMax && distance > kLengthSlack) || (best && distance >= closest)) continue;
            id singers = track[@"singer"];
            for (id singer in [singers isKindOfClass:NSArray.class] ? singers : @[]) {
                NSString *identifier = SGLyricsDecimalID(SGLyricsField(singer, @"id"));
                if (SGLyricsSameArtist(SGLyricsField(singer, @"name"), artist) ||
                    (identifier && artists[identifier])) {
                    best = track[@"id"];
                    closest = distance;
                    break;
                }
            }
        }
        return best;
    }, done);
}

static void search(SGLyricsRequestContext *context, NSString *title, NSString *lead, NSInteger seconds,
                   NSArray *verified, NSDictionary *resolved, void (^done)(NSNumber *)) {
    NSString *canonical = resolved.count == 1 ? resolved.allValues.firstObject : nil;
    NSString *key = verified ? [NSString stringWithFormat:@"%@ %@", title, canonical.length ? canonical : lead] : title;
    NSString *titleKey = SGLyricsMatchKey(title);
    smartbox(context, key, @"song", ^(NSArray *items) {
        if (!items) { done(nil); return; }
        NSMutableArray *ids = [NSMutableArray array];
        BOOL resolveArtist = NO;
        for (id item in items) {
            if (![SGLyricsMatchKey(SGLyricsField(item, @"name")) isEqual:titleKey]) continue;
            NSString *identifier = SGLyricsDecimalID(item[@"id"]);
            if (!identifier) continue;
            NSNumber *songID = @(identifier.longLongValue);
            if ([verified containsObject:songID] || [ids containsObject:songID]) continue;
            [ids addObject:songID];
            if (!SGLyricsSameArtist(item[@"singer"], lead)) resolveArtist = YES;
            if (ids.count == kTrackLimit) break;
        }
        if (!ids.count) {
            if (!verified) { search(context, title, lead, seconds, ids, resolved, done); return; }
            if (!verified.count && !items.count) context.emptyNameSearch = SGQQMusicAsk;
            done(nil);
            return;
        }
        void (^verify)(NSDictionary *) = ^(NSDictionary *artists) {
            verifyTracks(context, ids, artists, titleKey, lead, seconds, ^(NSNumber *song) {
                if (!song && !verified && !context.failed) search(context, title, lead, seconds, ids, artists, done);
                else done(song);
            });
        };
        if (resolveArtist && !resolved) {
            smartbox(context, lead, @"singer", ^(NSArray *artists) {
                if (!artists) { done(nil); return; }
                NSMutableDictionary *names = [NSMutableDictionary dictionary];
                for (id item in artists) {
                    NSString *name = SGLyricsField(item, @"name");
                    if (artists.count != 1 && ![SGLyricsMatchKey(name) isEqual:SGLyricsMatchKey(lead)]) continue;
                    NSString *identifier = SGLyricsDecimalID(SGLyricsField(item, @"id"));
                    if (identifier) names[identifier] = [name isKindOfClass:NSString.class] ? name : @"";
                }
                verify(names);
            });
        } else verify(resolved);
    });
}

// QRC's LyricContent is an XML attribute, including literal newlines. Preserve those before XML
// attribute normalization, and let the XML reader decode entities without resolving external ones.
@interface SGQQContentReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSString *content;
@end
@implementation SGQQContentReader
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    self.content = attributes[@"text"];
}
@end

static const NSUInteger kQRCMaxBytes = 1 << 20;

static NSArray<SGKaraokeLine *> *qrcLines(NSString *text) {
    NSRange marker = [text rangeOfString:@"LyricContent=\""];
    if (marker.location == NSNotFound) return nil;
    NSUInteger from = NSMaxRange(marker);
    NSRange end = [text rangeOfString:@"\"" options:0 range:NSMakeRange(from, text.length - from)];
    if (end.location == NSNotFound) return nil;
    NSString *attribute = [text substringWithRange:NSMakeRange(from, end.location - from)];
    attribute = [[attribute stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"]
        stringByReplacingOccurrencesOfString:@"\n" withString:@"&#10;"];
    NSXMLParser *xml = [[NSXMLParser alloc] initWithData:
        [[NSString stringWithFormat:@"<q text=\"%@\"/>", attribute] dataUsingEncoding:NSUTF8StringEncoding]];
    SGQQContentReader *reader = [SGQQContentReader new];
    xml.delegate = reader;
    xml.shouldResolveExternalEntities = NO;
    if (![xml parse] || !reader.content.length) return nil;
    static NSRegularExpression *header, *clock, *tag;
    static NSCharacterSet *nonDigits;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        header = [NSRegularExpression regularExpressionWithPattern:@"^\\[(\\d+),(\\d+)\\]" options:0 error:nil];
        // Recognize clock tuples before validating their fields; skipping a malformed tuple would
        // silently turn it into the next timed word's text.
        clock = [NSRegularExpression regularExpressionWithPattern:@"\\(([^(),]*),([^()]*)\\)" options:0 error:nil];
        nonDigits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
        tag = [NSRegularExpression regularExpressionWithPattern:@"^\\[[A-Za-z]+:.*\\]$" options:0 error:nil];
    });
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *row in [reader.content componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (!row.length || [tag firstMatchInString:row options:0 range:NSMakeRange(0, row.length)]) continue;
        NSTextCheckingResult *head = [header firstMatchInString:row options:0 range:NSMakeRange(0, row.length)];
        if (!head) return nil;
        double start, duration;
        if (!SGLyricsNumber([row substringWithRange:[head rangeAtIndex:1]], &start) ||
            !SGLyricsNumber([row substringWithRange:[head rangeAtIndex:2]], &duration) ||
            start + duration > SGKaraokeMaxTimeMs) return nil;
        NSUInteger cursor = NSMaxRange(head.range);
        NSArray *clocks = [clock matchesInString:row options:0 range:NSMakeRange(cursor, row.length - cursor)];
        NSMutableArray *pieces = [NSMutableArray array];
        double previous = start;
        for (NSTextCheckingResult *match in clocks) {
            NSString *raw = [row substringWithRange:NSMakeRange(cursor, match.range.location - cursor)];
            NSString *atText = [row substringWithRange:[match rangeAtIndex:1]];
            NSString *lengthText = [row substringWithRange:[match rangeAtIndex:2]];
            double at, length;
            if (!raw.length || [atText rangeOfCharacterFromSet:nonDigits].location != NSNotFound ||
                [lengthText rangeOfCharacterFromSet:nonDigits].location != NSNotFound ||
                !SGLyricsNumber(atText, &at) || !SGLyricsNumber(lengthText, &length) ||
                at < previous || at + length > SGKaraokeMaxTimeMs) return nil;
            SGKaraokePiece *piece = [SGKaraokePiece new];
            piece.text = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            piece.spaceBefore = [NSCharacterSet.whitespaceCharacterSet characterIsMember:[raw characterAtIndex:0]];
            piece.spaceAfter = [NSCharacterSet.whitespaceCharacterSet characterIsMember:[raw characterAtIndex:raw.length - 1]];
            piece.start = (NSInteger)at;
            piece.end = (NSInteger)(at + length);
            [pieces addObject:piece];
            previous = at;
            cursor = NSMaxRange(match.range);
        }
        if (cursor != row.length || !pieces.count) return nil;
        SGKaraokeLine *line = SGKaraokePieceLine(pieces, (NSInteger)start, (NSInteger)(start + duration));
        if (!line) return nil;
        line.timing = SGKaraokeTimingWords;
        [lines addObject:line];
    }
    return lines.count ? lines : nil;
}

SGLyricsResult *SGQQMusicResult(id payload) {
    NSString *encoded = SGLyricsString(payload, ((kQRCMaxBytes + 2) / 3) * 4);
    NSData *bytes = encoded ? [[NSData alloc] initWithBase64EncodedString:encoded options:0] : nil;
    if (!bytes.length || bytes.length > kQRCMaxBytes) return nil;
    // Supported crypt=0 payloads are UTF-8 or zlib, not the encrypted QRC file format.
    const uint8_t *header = bytes.bytes;
    BOOL zipped = bytes.length >= 2 && (header[0] & 15) == Z_DEFLATED &&
        (header[0] >> 4) <= 7 && ((header[0] << 8) + header[1]) % 31 == 0;
    NSString *text;
    if (zipped) {
        NSMutableData *expanded = [NSMutableData dataWithLength:kQRCMaxBytes];
        uLongf length = kQRCMaxBytes;
        if (uncompress(expanded.mutableBytes, &length, bytes.bytes, bytes.length) != Z_OK) return nil;
        expanded.length = length;
        text = [[NSString alloc] initWithData:expanded encoding:NSUTF8StringEncoding];
    } else text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
    if (!text.length) return nil;
    NSArray *lines = qrcLines(text);
    return lines ? SGLyricsResultWithLines(lines, nil) : SGLyricsLRCResult(text);
}

static void lyricsFor(SGLyricsRequestContext *context, NSNumber *song, BOOL qrc, void (^done)(SGLyricsResult *)) {
    ask(context, kLyricRequest, @{@"module": @"music.musichallSong.PlayLyricInfo", @"method": @"GetPlayLyricInfo",
        @"param": @{@"crypt": @0, @"qrc": qrc ? @1 : @0, @"songID": song}},
        ^id(id data) {
            id payload = data[@"lyric"];
            SGLyricsResult *result = SGQQMusicResult(payload);
            if (!qrc && payload && payload != NSNull.null && ![payload isEqual:@""] && !result) [context noteFailure:YES];
            return result;
        }, ^(SGLyricsResult *result) {
            if (!result && qrc) { lyricsFor(context, song, NO, done); return; }
            SGLog(@"qqmusic: %lu timed lines", (unsigned long)result.karaokeLines.count);
            done(result);
        });
}

SGLyricsAsk SGQQMusicAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGQQMusicAsk(query, done); }); return; }
    NSString *lead = SGLyricsLeadArtist(query.artist);
    if (!SGLyricsMatchKey(query.title).length || !SGLyricsMatchKey(lead).length) {
        done(nil);
        return;
    }
    SGLyricsRequestContext *context = query.requestContext ?: [SGLyricsRequestContext new];
    search(context, query.title, lead, query.seconds, nil, nil, ^(NSNumber *song) {
        if (!song) {
            SGLog(@"qqmusic: no matching recording");
            done(nil);
            return;
        }
        lyricsFor(context, song, YES, done);
    });
};
