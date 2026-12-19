// ALSong, the Korean desktop player's catalog: SOAP over plain HTTP, its only transport, answering
// LRC that stacks the original, a pronunciation and a Korean translation on one stamp. The first is
// the sung line, the others become its pronunciation and translation, so a Japanese song reads as
// ALSong shows it: three lines to a row. Envelope and client key as the ALSong client sends them.
#import "Core/SGCore.h"
#import "LyricsSources.h"

static NSString *const kAlsongEndpoint = @"http://lyrics.alsong.co.kr/alsongwebservice/service1.asmx";
// The client key every ALSong build sends; not a user credential.
static NSString *const kAlsongEncData =
    @"7c2d15b8f51ac2f3b2a37d7a445c3158455defb8a58d621eb77a3ff8ae4921318e49cefe24e515f79892a4c29c9a3e20"
    @"4358698c1cfe79c151c04f9561e945096ccd1d1c0a8d8f265a2f3fa7995939b21d8f663b246bbc433c7589da7e680475"
    @"24b80e16f9671b6ea0faaf9d6cde1b7dbcf1b89aa8a1d67a8bbc566664342e12";
// How many of the best named matches are downloaded to be held against the track's length.
static const NSUInteger kAlsongCandidates = 3;
// A sheet may end this far past the track and still be the same recording (outro stamps).
static const NSInteger kAlsongOverrunMs = 8000;
static const NSUInteger kAlsongMaxLRCChars = 256 * 1024;
static const NSUInteger kAlsongMaxInputRows = 12000;
static const NSUInteger kAlsongMaxLineChars = 4096;
static const NSUInteger kAlsongMaxExpandedRows = 4000;
static const NSUInteger kAlsongMaxExpandedEntries = 12000;
static const NSUInteger kAlsongMaxExpandedChars = 256 * 1024;

@interface SGAlsongXML : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSString *responseName;
@property (nonatomic, copy) NSString *resultName;
@property (nonatomic) BOOL isSearch;
@property (nonatomic) NSMutableArray<NSMutableDictionary *> *items;
@property (nonatomic) NSMutableDictionary *fields;
@property (nonatomic) NSMutableDictionary *item;
@property (nonatomic) NSMutableString *text;
@property (nonatomic) NSUInteger nodes, depth, responseDepth, resultDepth, outputDepth, itemDepth;
@property (nonatomic) BOOL fault, inEnvelope, inBody, sawResponse, sawResult, unexpectedChild;
@end

static NSString *xmlLocalName(NSString *name) {
    NSRange colon = [name rangeOfString:@":"];
    return colon.location == NSNotFound ? name : [name substringFromIndex:NSMaxRange(colon)];
}

@implementation SGAlsongXML
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)name namespaceURI:(NSString *)uri qualifiedName:(NSString *)qualified attributes:(NSDictionary *)attributes {
    if (++self.nodes > 20000) { [parser abortParsing]; return; }
    self.depth++;
    NSString *local = xmlLocalName(name);
    if ([local isEqualToString:@"Fault"]) { self.fault = YES; [parser abortParsing]; return; }
    if (self.depth == 1) {
        self.inEnvelope = [local isEqualToString:@"Envelope"];
        if (!self.inEnvelope) { self.unexpectedChild = YES; [parser abortParsing]; }
        return;
    }
    if (self.depth == 2 && self.inEnvelope) { self.inBody = [local isEqualToString:@"Body"]; return; }
    if (self.depth == 3 && self.inBody) {
        if (!self.sawResponse && [local isEqualToString:self.responseName]) {
            self.sawResponse = YES;
            self.responseDepth = self.depth;
        } else {
            self.unexpectedChild = YES;
            [parser abortParsing];
        }
        return;
    }
    if (!self.responseDepth || self.depth <= self.responseDepth) return;
    if (self.depth == self.responseDepth + 1) {
        if ([local isEqualToString:self.resultName]) {
            self.sawResult = YES;
            self.resultDepth = self.depth;
            self.text = self.isSearch ? nil : [NSMutableString string];
        } else if (self.isSearch && [local isEqualToString:@"ST_SEARCHLYRIC_LIST"]) {
            if (self.items.count >= 200) { [parser abortParsing]; return; }
            self.item = [NSMutableDictionary dictionary];
            self.itemDepth = self.depth;
        } else if (!self.isSearch && [local isEqualToString:@"output"]) {
            self.outputDepth = self.depth;
        } else if (!self.isSearch && [local isEqualToString:@"lyric"]) {
            self.text = [NSMutableString string];
        } else {
            self.unexpectedChild = YES;
            [parser abortParsing];
        }
        return;
    }
    if (self.itemDepth) {
        if (self.depth == self.itemDepth + 1) self.text = [NSMutableString string];
        else self.text = nil;
        return;
    }
    if (self.outputDepth) {
        if (self.depth == self.outputDepth + 1) self.text = [NSMutableString string];
        else self.text = nil;
        return;
    }
    if (self.resultDepth && self.depth == self.resultDepth + 1) {
        if (self.isSearch) {
            if ([local isEqualToString:@"ST_SEARCHLYRIC_LIST"]) {
                if (self.items.count >= 200) { [parser abortParsing]; return; }
                self.item = [NSMutableDictionary dictionary];
                self.itemDepth = self.depth;
                self.text = nil;
            } else {
                self.unexpectedChild = YES;
                [parser abortParsing];
            }
        } else {
            self.text = [NSMutableString string];
        }
    } else {
        self.text = nil;
    }
}
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)text {
    if (!self.text) {
        if (self.isSearch && !self.itemDepth && (self.resultDepth || self.responseDepth)
            && [text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet.invertedSet].location != NSNotFound) {
            self.unexpectedChild = YES;
            [parser abortParsing];
        }
        return;
    }
    if (self.text.length + text.length > 262144) { [parser abortParsing]; return; }
    [self.text appendString:text];
}
- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)data {
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) { [parser abortParsing]; return; }
    [self parser:parser foundCharacters:text];
}
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)name namespaceURI:(NSString *)uri qualifiedName:(NSString *)qualified {
    NSString *local = xmlLocalName(name);
    if (self.itemDepth && self.depth == self.itemDepth) {
        if (self.item) [self.items addObject:self.item];
        self.item = nil;
        self.itemDepth = 0;
    } else if (self.text) {
        BOOL inItemField = self.itemDepth && self.depth == self.itemDepth + 1;
        BOOL inOutputField = !self.itemDepth && self.outputDepth && self.depth == self.outputDepth + 1;
        BOOL inResultField = !self.itemDepth && self.resultDepth && (self.depth == self.resultDepth + 1 || (!self.isSearch && self.depth == self.resultDepth));
        BOOL inDirectLyric = !self.itemDepth && !self.resultDepth && !self.outputDepth && self.responseDepth && self.depth == self.responseDepth + 1 && [local isEqualToString:@"lyric"];
        if (inItemField || inOutputField || inResultField || inDirectLyric) {
            NSMutableDictionary *into = self.item ?: self.fields;
            if (!into[local]) into[local] = [self.text copy];
        }
    }
    self.text = nil;
    if (self.depth == self.outputDepth) self.outputDepth = 0;
    if (self.depth == self.resultDepth) self.resultDepth = 0;
    if (self.depth == self.responseDepth) self.responseDepth = 0;
    if (self.depth == 2) self.inBody = NO;
    if (self.depth == 1) self.inEnvelope = NO;
    if (self.depth) self.depth--;
}
@end

static SGAlsongXML *alsongXML(NSData *data, NSString *action) {
    if (!data.length || data.length > 2 * 1024 * 1024 || memchr(data.bytes, '\0', data.length)) return nil;
    // No DTDs: disabling external resolution alone still permits internal entity expansion.
    NSString *source = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!source || [source rangeOfString:@"<!DOCTYPE" options:NSCaseInsensitiveSearch].location != NSNotFound) return nil;
    SGAlsongXML *reader = [SGAlsongXML new];
    reader.responseName = [action stringByAppendingString:@"Response"];
    reader.resultName = [action stringByAppendingString:@"Result"];
    reader.isSearch = [action isEqualToString:@"GetResembleLyricList2"];
    reader.items = [NSMutableArray array];
    reader.fields = [NSMutableDictionary dictionary];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.shouldResolveExternalEntities = NO;
    parser.delegate = reader;
    return [parser parse] && !reader.fault && reader.sawResponse && !reader.unexpectedChild ? reader : nil;
}

static NSString *alsongSanitizeXML(NSString *text) {
    static NSCharacterSet *illegal;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0x00, 0x09)];
        [set addCharactersInRange:NSMakeRange(0x0B, 0x02)];
        [set addCharactersInRange:NSMakeRange(0x0E, 0x12)];
        illegal = [set copy];
    });
    if (!text.length || [text rangeOfCharacterFromSet:illegal].location == NSNotFound) return text ?: @"";
    return [[text componentsSeparatedByCharactersInSet:illegal] componentsJoinedByString:@""];
}

static NSData *alsongEnvelope(NSString *action, NSString *ns, NSArray<NSArray<NSString *> *> *parameters) {
    NSMutableString *xml = [NSMutableString stringWithString:
        @"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
        @"<soap:Envelope xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" "
        @"xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\" xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\">"];
    [xml appendFormat:@"<soap:Body><%@ xmlns=\"%@\"><encData>%@</encData>", action, ns, kAlsongEncData];
    for (NSArray<NSString *> *pair in parameters) {
        NSString *value = [alsongSanitizeXML(pair[1]) stringByReplacingOccurrencesOfString:@"]]>" withString:@"]]]]><![CDATA[>"];
        [xml appendFormat:@"<%@><![CDATA[%@]]></%@>", pair[0], value, pair[0]];
    }
    [xml appendFormat:@"</%@></soap:Body></soap:Envelope>", action];
    return [xml dataUsingEncoding:NSUTF8StringEncoding];
}

static SGLyricsRequestContext *alsongChildContext(SGLyricsRequestContext *parent) {
    SGLyricsRequestContext *child = [SGLyricsRequestContext childOf:parent];
    __weak SGLyricsRequestContext *weakChild = child;
    [parent onCancel:^{ [weakChild cancelRequests]; }];
    return child;
}

// The service answers under either namespace depending on the mirror; the first one first.
static void alsongCall(SGLyricsRequestContext *context, NSString *action, NSArray *parameters, NSUInteger namespaceIndex,
                       NSTimeInterval maxRateLimit, id (^transform)(SGAlsongXML *),
                       void (^done)(id value, BOOL failed, NSTimeInterval rateLimitUntil)) {
    if (context.cancelled) return;
    NSArray *namespaces = @[@"ALSongWebServer", @"ALSongWebService"];
    NSString *ns = namespaces[namespaceIndex];
    NSData *body = alsongEnvelope(action, ns, parameters);
    if (!body) { done(nil, YES, maxRateLimit); return; }
    SGLyricsRequestContext *attempt = alsongChildContext(context);
    NSDictionary *headers = @{@"Content-Type": @"text/xml; charset=utf-8", @"User-Agent": @"gSOAP/2.7",
                              @"SOAPAction": [NSString stringWithFormat:@"%@/%@", ns, action]};
    SGLyricsSourceRequestIn(attempt, [NSURL URLWithString:kAlsongEndpoint], headers, body,
        ^(NSData *data, NSInteger status) {
        NSTimeInterval rateLimit = MAX(maxRateLimit, attempt.rateLimitUntil);
        [attempt finishRequests];
        if (context.cancelled) return;
        SGLyricsTransform(^id {
            if (context.cancelled) return nil;
            SGAlsongXML *reader = status == 200 ? alsongXML(data, action) : nil;
            return reader ? transform(reader) : nil;
        }, ^(id result) {
            if (context.cancelled) return;
            if (!result) {
                if (namespaceIndex + 1 < namespaces.count)
                    alsongCall(context, action, parameters, namespaceIndex + 1, rateLimit, transform, done);
                else
                    done(nil, YES, rateLimit);
                return;
            }
            done(result, NO, 0);
        });
    });
}

// ALSong's LRC as lines: every text on a stamp, in order. `<br>` counts as a line break, which some
// older sheets use instead of newlines.
static NSArray<NSDictionary *> *alsongRows(NSString *lrc) {
    if (lrc.length > kAlsongMaxLRCChars) return nil;
    NSString *body = [lrc stringByReplacingOccurrencesOfString:@"<br\\s*/?>" withString:@"\n"
        options:NSRegularExpressionSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, lrc.length)];
    NSArray<NSString *> *rows = [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (rows.count > kAlsongMaxInputRows) return nil;
    NSInteger offsetMs = SGLyricsLRCOffsetMs(rows);
    NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *byStamp = [NSMutableDictionary dictionary];
    NSUInteger totalStamps = 0, expandedEntries = 0, expandedChars = 0;
    for (NSString *row in rows) {
        NSArray<NSTextCheckingResult *> *stamps = [SGLyricsLRCStamp() matchesInString:row options:0 range:NSMakeRange(0, row.length)];
        // Only the stamps a line opens with are its own; one further in is part of the words.
        NSUInteger end = 0;
        NSMutableArray<NSNumber *> *at = [NSMutableArray array];
        for (NSTextCheckingResult *stamp in stamps) {
            if (!SGLyricsLRCContinuesPrefix(row, end, stamp)) break;
            end = NSMaxRange(stamp.range);
            if (++totalStamps > kAlsongMaxExpandedEntries) return nil;
            NSInteger ms = SGLyricsLRCStampMs(row, stamp);
            if (ms < 0 || ms > SGKaraokeMaxTimeMs) return nil;
            [at addObject:@(ms)];
        }
        if (!at.count) continue;
        NSString *text = [[row substringFromIndex:end]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (text.length > kAlsongMaxLineChars) return nil;
        for (NSNumber *ms in at) {
            NSMutableArray *texts = byStamp[ms];
            if (!texts) {
                if (byStamp.count >= kAlsongMaxExpandedRows) return nil;
                byStamp[ms] = texts = [NSMutableArray array];
            }
            if (text.length && ![texts containsObject:text]) {
                if (++expandedEntries > kAlsongMaxExpandedEntries) return nil;
                if (expandedChars + text.length > kAlsongMaxExpandedChars) return nil;
                expandedChars += text.length;
                [texts addObject:text];
            }
        }
    }
    NSMutableArray *sorted = [NSMutableArray arrayWithCapacity:byStamp.count];
    for (NSNumber *at in [byStamp.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSInteger start = MAX(0, at.integerValue - offsetMs);
        if (start > SGKaraokeMaxTimeMs) return nil;
        [sorted addObject:@{@"at": @(start), @"texts": byStamp[at]}];
    }
    return sorted;
}

SGLyricsResult *SGAlsongResult(NSString *lrc) {
    NSArray<NSDictionary *> *rows = alsongRows(lrc);
    if (!rows.count) return nil;
    NSMutableArray *starts = [NSMutableArray array], *texts = [NSMutableArray array];
    // Distinct stacks can land on zero together. Pair by sung row, not adjusted time.
    NSMutableArray<NSArray<NSString *> *> *sung = [NSMutableArray array];
    for (NSDictionary *row in rows) {
        NSArray<NSString *> *said = row[@"texts"];
        [starts addObject:row[@"at"]];
        [texts addObject:said.firstObject ?: @""];
        if (said.count && ![said.firstObject isEqual:@"♪"]) [sung addObject:said];
    }
    NSArray<SGKaraokeLine *> *lines = SGKaraokeEstimatedLines(starts, texts);
    for (NSUInteger i = 0; i < lines.count; i++) {
        SGKaraokeLine *line = lines[i];
        NSArray<NSString *> *stack = sung[i];
        if (stack.count < 2) continue;
        // Original, pronunciation, translation; a sheet with only two lines translates.
        if (stack.count >= 3) line.pronunciation = SGLyricsPronunciation(nil, stack[1], line);
        line.translation = stack.lastObject;
        line.translationLanguage = @"ko";
    }
    return SGLyricsResultWithLines(lines, @"ALSong");
}

#pragma mark - what ALSong is asked

NSString *SGAlsongSearchTitle(NSString *title) {
    static NSRegularExpression *gloss, *otherScript;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // "未完成タイムリミッター - Mikansei Time": a wholly Latin name after one in another script.
        gloss = [NSRegularExpression regularExpressionWithPattern:
            @"\\s+[-–—~/|]\\s+[\\p{Script=Latin}\\p{N}\\s'’!?.,:&()\\[\\]-]+$" options:0 error:nil];
        otherScript = [NSRegularExpression regularExpressionWithPattern:
            @"[\\p{Script=Han}\\p{Script=Hiragana}\\p{Script=Katakana}\\p{Script=Hangul}]" options:0 error:nil];
    });
    NSString *name = SGLyricsWithoutGuests(title);
    NSTextCheckingResult *tail = [gloss firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
    if (tail) {
        NSString *head = [name substringToIndex:tail.range.location];
        NSString *suffix = SGLyricsFoldedText([name substringWithRange:tail.range]);
        if ([otherScript numberOfMatchesInString:head options:0 range:NSMakeRange(0, head.length)] &&
            !SGLyricsRecordingTag(suffix)) name = head;
    }
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // A title that was only packaging is asked as it was given.
    return name.length ? name : [title ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// A hit by title alone is only the track when its length is this close.
static const NSInteger kCatalogSlackMs = 5000;

// Apple's catalogue spelling of the track (the lyrs-eggsong plugin's Shazam step, through the
// public iTunes Search API): Spotify shows a Korean listener "나나오 아카리" where ALSong files
// "ナナヲアカリ". Title and artist first, trusting the top hit; then the title alone, only
// believed when its length matches. done(nil, nil) when nothing is found. Main queue.
static void alsongCatalogName(SGLyricsRequestContext *context, NSString *title, NSString *artist, NSInteger trackMs,
                              void (^done)(NSString *, NSString *)) {
    if (context.cancelled) return;
    static NSRegularExpression *kana;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kana = [NSRegularExpression regularExpressionWithPattern:@"[\\p{Script=Hiragana}\\p{Script=Katakana}]" options:0 error:nil]; });
    NSString *both = [NSString stringWithFormat:@"%@ %@", title, artist ?: @""];
    BOOL japanese = [kana numberOfMatchesInString:both options:0 range:NSMakeRange(0, both.length)] > 0;
    NSArray *countries = japanese ? @[@"JP", @"KR"] : @[@"KR", @"JP", @"US"];
    NSMutableArray<NSArray *> *asks = [NSMutableArray array];   // @[term, titleOnly, country]
    if (artist.length) for (NSString *country in countries) [asks addObject:@[both, @NO, country]];
    if (trackMs > 0) for (NSString *country in countries) [asks addObject:@[title, @YES, country]];
    // Optional iTunes spelling lookup runs in an isolated child context so its errors/429s never taint ALSong.
    SGLyricsRequestContext *catalog = alsongChildContext(context);
    __block void (^next)(NSUInteger);
    __block __weak void (^weakNext)(NSUInteger);
    weakNext = next = ^(NSUInteger index) {
        if (context.cancelled) { [catalog finishRequests]; return; }
        if (index >= asks.count) { [catalog finishRequests]; done(nil, nil); return; }
        NSArray *ask = asks[index];
        NSURLComponents *url = [NSURLComponents componentsWithString:@"https://itunes.apple.com/search"];
        url.queryItems = @[[NSURLQueryItem queryItemWithName:@"term" value:ask[0]],
                           [NSURLQueryItem queryItemWithName:@"media" value:@"music"],
                           [NSURLQueryItem queryItemWithName:@"entity" value:@"song"],
                           [NSURLQueryItem queryItemWithName:@"limit" value:@"10"],
                           [NSURLQueryItem queryItemWithName:@"country" value:ask[2]]];
        BOOL titleOnly = [ask[1] boolValue];
        void (^again)(NSUInteger) = weakNext;
        SGLyricsGetJSONTransformIn(catalog, url.URL, @{@"Accept": @"application/json"}, ^id(id reply) {
            if (context.cancelled) return nil;
            NSArray *songs = [reply isKindOfClass:NSDictionary.class] && [reply[@"results"] isKindOfClass:NSArray.class] ? reply[@"results"] : @[];
            NSDictionary *pick = nil;
            for (NSDictionary *song in songs) {
                if (![song isKindOfClass:NSDictionary.class] || ![song[@"trackName"] isKindOfClass:NSString.class]) continue;
                NSInteger length = [song[@"trackTimeMillis"] respondsToSelector:@selector(integerValue)] ? [song[@"trackTimeMillis"] integerValue] : 0;
                if (trackMs <= 0 || labs(length - trackMs) <= kCatalogSlackMs) { pick = song; break; }
            }
            if (!pick && !titleOnly) {
                for (NSDictionary *song in songs)
                    if ([song isKindOfClass:NSDictionary.class] && [song[@"trackName"] isKindOfClass:NSString.class]) { pick = song; break; }
            }
            if (!pick) return nil;
            NSString *name = SGAlsongSearchTitle(pick[@"trackName"]);
            NSString *by = [pick[@"artistName"] isKindOfClass:NSString.class] ? pick[@"artistName"] : @"";
            return @[name ?: @"", by];
        }, ^(NSArray<NSString *> *picked) {
            if (context.cancelled) { [catalog finishRequests]; return; }
            if (picked) {
                [catalog finishRequests];
                done(picked[0], picked[1]);
                return;
            }
            if (again) again(index + 1);
        });
    };
    next(0);
}

// How long the original-name lookup may hold up ALSong's answer.
static const NSTimeInterval kOriginalNameSeconds = 2;

static BOOL alsongJapanese(NSString *text) {
    return [text rangeOfString:@"[\\p{Script=Han}\\p{Script=Hiragana}\\p{Script=Katakana}]" options:NSRegularExpressionSearch].location != NSNotFound;
}

static BOOL alsongLatin(NSString *text) {
    return [text rangeOfString:@"(?!\\p{Latin})\\p{L}" options:NSRegularExpressionSearch].location == NSNotFound;
}

// Whether a name the catalogue answers may be the one asked: one in another script always may, as that
// is what is looked for, but two Latin names have to agree.
static BOOL alsongMayName(NSString *found, NSString *asked) {
    if (alsongJapanese(found) || !alsongLatin(asked)) return YES;
    NSString *f = SGLyricsMatchKey(found), *a = SGLyricsMatchKey(asked);
    return !f.length || !a.length || [f containsString:a] || [a containsString:f];
}

// The Japanese names of a track Spotify shows translated or romanized ("Blue Bird" by "Ikimonogakari"
// is "ブルーバード" by "いきものがかり"), from Apple's Japanese store, which finds songs by either. Only a
// song of the track's length counts. done(nil, nil) for none, or for names already Japanese. Main queue.
static void alsongOriginalName(SGLyricsRequestContext *context, NSString *title, NSString *artist, NSInteger trackMs,
                               void (^done)(NSString *, NSString *)) {
    if (context.cancelled) return;
    if (trackMs <= 0 || (alsongJapanese(title) && alsongJapanese(artist ?: @""))) { done(nil, nil); return; }
    NSURL *url = SGLyricsURL(@"https://itunes.apple.com/search", @{
        @"term": artist.length ? [NSString stringWithFormat:@"%@ %@", title, artist] : title,
        @"media": @"music", @"entity": @"song", @"limit": @"10", @"country": @"JP", @"lang": @"ja_jp"});
    SGLyricsGetJSONTransformIn(context, url, @{@"Accept": @"application/json"}, ^id(id reply) {
        NSArray *songs = [reply isKindOfClass:NSDictionary.class] && [reply[@"results"] isKindOfClass:NSArray.class] ? reply[@"results"] : @[];
        NSMutableArray<NSDictionary *> *fitting = [NSMutableArray array];
        for (NSDictionary *song in songs) {
            if (![song isKindOfClass:NSDictionary.class]) continue;
            NSString *name = song[@"trackName"], *by = song[@"artistName"];
            id length = song[@"trackTimeMillis"];
            if (![name isKindOfClass:NSString.class] || !name.length || ![by isKindOfClass:NSString.class] || !by.length || ![length isKindOfClass:NSNumber.class]) continue;
            if (labs([length integerValue] - trackMs) <= kCatalogSlackMs && alsongMayName(name, title) && alsongMayName(by, artist ?: @""))
                [fitting addObject:song];
        }
        NSDictionary *pick = fitting.firstObject;
        if (!pick) return nil;
        // Covers sell beside the song: one by the artist asked, as written or read out, goes first.
        for (NSDictionary *song in fitting) {
            NSString *by = song[@"artistName"];
            NSString *latin = [by stringByApplyingTransform:NSStringTransformToLatin reverse:NO] ?: @"";
            latin = [latin stringByApplyingTransform:NSStringTransformStripDiacritics reverse:NO] ?: latin;
            if (SGLyricsSameArtist(by, artist ?: @"") || SGLyricsSameArtist(latin, artist ?: @"")) { pick = song; break; }
        }
        // The same song is often sold under both names ("Idol" and "アイドル").
        if (!alsongJapanese(pick[@"trackName"])) for (NSDictionary *song in fitting) {
            if (alsongJapanese(song[@"trackName"]) && [song[@"artistName"] isEqualToString:pick[@"artistName"]]) { pick = song; break; }
        }
        // The Japanese store writes foreign artists in katakana, which says nothing with a Latin title.
        BOOL named = [pick[@"artistName"] rangeOfString:@"[\\p{Script=Han}\\p{Script=Hiragana}]" options:NSRegularExpressionSearch].length > 0;
        if (!(alsongJapanese(pick[@"trackName"]) || named)) return nil;
        return @[SGAlsongSearchTitle(pick[@"trackName"]), pick[@"artistName"]];
    }, ^(NSArray<NSString *> *names) {
        if (!context.cancelled) done(names.firstObject, names.lastObject);
    });
}

static NSInteger lastStampMs(SGLyricsResult *result) {
    return result.karaokeLines.count ? result.karaokeLines.lastObject.start : 0;
}

static NSInteger alsongScore(NSDictionary *record, NSString *title, NSString *artist) {
    NSString *t = SGLyricsMatchKey(record[@"title"] ?: @""), *a = SGLyricsMatchKey(record[@"artist"] ?: @"");
    NSString *goalT = SGLyricsMatchKey(title ?: @""), *goalA = SGLyricsMatchKey(SGLyricsLeadArtist(artist ?: @"") ?: @"");
    NSInteger score = 0;
    if (t.length && goalT.length) {
        if ([t isEqualToString:goalT]) score += 50;
        else if ([t containsString:goalT] || [goalT containsString:t]) score += 20;
    }
    if (a.length && goalA.length) {
        if ([a isEqualToString:goalA]) score += 30;
        else if ([a containsString:goalA] || [goalA containsString:a]) score += 10;
    }
    return score;
}

// How surely a record is the track, by any of the names it goes by (@[title, artist] each).
typedef NS_ENUM(NSInteger, SGAlsongMatch) { SGAlsongMatchGuess, SGAlsongMatchTitle, SGAlsongMatchNamed };

static SGAlsongMatch alsongMatch(NSDictionary *record, NSArray<NSArray<NSString *> *> *names) {
    // A catalogue alias can translate the title, not change the recording requested.
    NSString *found = SGAlsongSearchTitle(record[@"title"]);
    NSString *key = SGLyricsMatchKey(SGLyricsBareTitle(found));
    if (!key.length) return SGAlsongMatchGuess;
    BOOL titled = NO, telling = NO, by = NO;
    for (NSArray<NSString *> *name in names) {
        NSString *bare = SGLyricsBareTitle(SGAlsongSearchTitle(name[0]));
        NSString *titleKey = SGLyricsMatchKey(bare);
        if (SGLyricsSameTitle(found, name[0])) {
            titled = YES;
            // A title alone tells a song apart when it is a long one; "Lemon" is anyone's.
            telling |= titleKey.length >= (alsongJapanese(bare) ? 4u : 8u);
        }
        by |= SGLyricsSameArtist(record[@"artist"], name[1]);
    }
    return titled && by ? SGAlsongMatchNamed : titled && telling ? SGAlsongMatchTitle : SGAlsongMatchGuess;
}

// The records scored by every name the track goes by, each once, best first.
static NSArray<NSDictionary *> *alsongRanked(NSArray<NSDictionary *> *records, NSArray<NSArray<NSString *> *> *names) {
    NSMutableArray *ranked = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *record in records) {
        if ([seen containsObject:record[@"id"]]) continue;
        [seen addObject:record[@"id"]];
        if (![SGLyricsTitleVersion(record[@"title"]) isEqual:SGLyricsTitleVersion(names.firstObject[0])]) continue;
        SGAlsongMatch match = alsongMatch(record, names);
        NSInteger score = 0;
        for (NSArray<NSString *> *name in names) score = MAX(score, alsongScore(record, name[0], name[1]));
        NSMutableDictionary *entry = [record mutableCopy];
        entry[@"match"] = @(match);
        entry[@"score"] = @(score + (match == SGAlsongMatchNamed ? 100 : 0));
        [ranked addObject:entry];
    }
    [ranked sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
        NSComparisonResult match = [y[@"match"] compare:x[@"match"]];
        return match ?: [y[@"score"] compare:x[@"score"]];
    }];
    return ranked;
}

// One search, its matches as records best first: id, title, artist, album, score. nil means failure.
static void alsongSearchIn(SGLyricsRequestContext *context, NSString *title, NSString *requestArtist, NSString *scoreArtist,
                           NSMutableSet *emptyNames,
                           void (^done)(NSArray<NSDictionary *> *records, NSTimeInterval rateLimitUntil)) {
    // The same normalized SOAP search can occur in an alias waterfall and a name-only retry.
    NSArray *identity = @[alsongSanitizeXML(title), alsongSanitizeXML(requestArtist)];
    if ([emptyNames containsObject:identity]) { done(@[], 0); return; }
    alsongCall(context, @"GetResembleLyricList2", @[@[@"title", title ?: @""], @[@"artist", requestArtist ?: @""], @[@"pageNo", @"1"]], 0, 0,
        ^id(SGAlsongXML *reader) {
            NSMutableArray *records = [NSMutableArray array];
            NSMutableSet *seen = [NSMutableSet set];
            for (NSDictionary *item in reader.items) {
                NSString *identifier = SGLyricsDecimalID(item[@"lyricID"]);
                if (!identifier || [seen containsObject:identifier]) continue;
                [seen addObject:identifier];
                NSDictionary *entry = @{@"id": identifier, @"title": item[@"title"] ?: @"",
                                        @"artist": item[@"artist"] ?: @"", @"album": item[@"album"] ?: @""};
                NSInteger score = alsongScore(entry, title, scoreArtist);
                [records addObject:@{@"id": identifier, @"title": entry[@"title"],
                                     @"artist": entry[@"artist"], @"album": entry[@"album"], @"score": @(score)}];
            }
            [records sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
                return [y[@"score"] compare:x[@"score"]];
            }];
            return records;
        }, ^(id value, BOOL failed, NSTimeInterval rateLimitUntil) {
            if (context.cancelled) return;
            if (!failed && value && ![value count]) [emptyNames addObject:identity];
            done(failed ? nil : value, rateLimitUntil);
        });
}

// The title and artist first; when they find nothing, the title alone, as the ALSong client does: a
// channel name is very often not how ALSong spells the artist. Keeps failure, server-empty, and
// matching-rejected outcomes distinct, and ranks title-only hits against the original artist too.
static void alsongSpelled(SGLyricsRequestContext *context, NSString *title, NSString *artist,
                          NSMutableSet *emptyNames,
                          void (^done)(NSArray<NSDictionary *> *records, BOOL hadFailure, BOOL serverEmpty, NSTimeInterval maxRateLimit)) {
    alsongSearchIn(context, title, artist, artist, emptyNames, ^(NSArray *records, NSTimeInterval rl1) {
        if (context.cancelled) return;
        if (records.count) { done(records, NO, NO, 0); return; }
        BOOL failed1 = records == nil;
        if (!artist.length) { done(records, failed1, !failed1, rl1); return; }
        alsongSearchIn(context, title, @"", artist, emptyNames, ^(NSArray *alone, NSTimeInterval rl2) {
            if (context.cancelled) return;
            BOOL failed2 = alone == nil;
            BOOL hadFailure = failed1 || failed2;
            NSTimeInterval maxRL = MAX(rl1, rl2);
            NSMutableArray *named = [NSMutableArray array];
            for (NSDictionary *record in alone) {
                if (alsongScore(record, title, @"") > 0) [named addObject:record];
            }
            if (named.count) done(named, hadFailure, NO, maxRL);
            else if (hadFailure) done(nil, YES, NO, maxRL);
            else done(@[], NO, alone.count == 0, 0);
        });
    });
}

// Query ALSong with the given spelling, and with the track's Japanese names when it has been given Latin ones:
// ALSong often holds a Japanese song twice, and the sheet under its own name is the one with the pronunciation
// and translation. Apple's other spellings only after a valid zero result.
static void alsongWaterfall(SGLyricsRequestContext *context, NSString *title, NSString *artist, NSInteger trackMs,
                            BOOL allowCatalog, NSMutableSet *emptyNames,
                            void (^done)(NSArray<NSDictionary *> *records, BOOL hadFailure, BOOL serverEmpty, NSTimeInterval maxRateLimit)) {
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kOriginalNameSeconds * NSEC_PER_SEC));
    alsongSpelled(context, title, artist, emptyNames, ^(NSArray *records, BOOL hadFailure, BOOL serverEmpty, NSTimeInterval maxRL) {
        if (context.cancelled) return;
        NSArray<NSString *> *given = @[title, artist ?: @""];
        if (records) records = alsongRanked(records, @[given]);
        BOOL named = [records.firstObject[@"match"] integerValue] == SGAlsongMatchNamed;
        if (hadFailure || !allowCatalog || (named && !alsongLatin(title))) {
            done(records, hadFailure, serverEmpty, maxRL);
            return;
        }
        void (^otherSpelling)(void) = ^{
            if (records.count || !serverEmpty) { done(records, NO, serverEmpty, maxRL); return; }
            alsongCatalogName(context, title, artist, trackMs, ^(NSString *catalogTitle, NSString *catalogArtist) {
                if (context.cancelled) return;
                if (!catalogTitle.length
                    || ([catalogTitle isEqualToString:title] && [catalogArtist isEqualToString:artist ?: @""])) {
                    done(@[], NO, YES, 0);
                    return;
                }
                alsongSpelled(context, catalogTitle, catalogArtist, emptyNames, ^(NSArray *found, BOOL failed, BOOL empty, NSTimeInterval rl) {
                    done(found ? alsongRanked(found, @[given, @[catalogTitle, catalogArtist ?: @""]]) : nil, failed, empty, rl);
                });
            });
        };
        // With usable records, both optional requests share a deadline so there is time to fetch the sheet.
        SGLyricsRequestContext *lookup = alsongChildContext(context);
        [lookup onCancel:^{ if (!context.cancelled) otherSpelling(); }];
        dispatch_after(records.count ? deadline : dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kOriginalNameSeconds * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [lookup cancelRequests]; });
        alsongOriginalName(lookup, title, artist, trackMs, ^(NSString *originalTitle, NSString *originalArtist) {
            NSArray<NSString *> *original = originalTitle.length ? @[originalTitle, originalArtist ?: @""] : nil;
            if (!original || [original isEqualToArray:given]) { [lookup finishRequests]; otherSpelling(); return; }
            if (!records.count) [lookup finishRequests];
            alsongSpelled(records.count ? lookup : context, originalTitle, originalArtist, emptyNames, ^(NSArray *found, BOOL failed, BOOL empty, NSTimeInterval rl) {
                if (context.cancelled) return;
                if (records.count) {
                    [lookup finishRequests];
                    if (failed || !found.count) { otherSpelling(); return; }
                }
                found = [found subarrayWithRange:NSMakeRange(0, MIN(found.count, (NSUInteger)15))];
                NSArray *both = alsongRanked([found ?: @[] arrayByAddingObjectsFromArray:records ?: @[]], @[given, original]);
                if (both.count) done(both, failed, NO, rl);
                else if (failed) done(nil, YES, NO, rl);
                else otherSpelling();
            });
        });
    });
}

static NSString *const kAlsongEmptyLyric = @"Retrine.Alsong.EmptyLyric";

void SGAlsongSheetIn(SGLyricsRequestContext *context, NSString *identifier, void (^done)(SGLyricsResult *)) {
    if (context.cancelled) return;
    NSString *decimal = SGLyricsDecimalID(identifier);
    if (!decimal) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil); });
        return;
    }
    alsongCall(context, @"GetLyricByID2", @[@[@"lyricID", decimal]], 0, 0, ^id(SGAlsongXML *reader) {
        NSString *lyric = reader.fields[@"lyric"];
        if (!lyric) return nil;
        NSString *trimmed = [lyric stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!trimmed.length) return kAlsongEmptyLyric;
        return SGAlsongResult(lyric) ?: NSNull.null;
    }, ^(id value, BOOL failed, NSTimeInterval rateLimitUntil) {
        if (context.cancelled) return;
        if (failed) {
            [context noteFailure:YES];
            if (rateLimitUntil > 0) context.rateLimitUntil = MAX(context.rateLimitUntil, rateLimitUntil);
            done(nil);
            return;
        }
        if (value == kAlsongEmptyLyric) {
            context.definiteMiss = YES;
            done(nil);
            return;
        }
        done([value isKindOfClass:SGLyricsResult.class] ? value : nil);
    });
}

SGLyricsRequestContext *SGAlsongSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *records)) {
    SGLyricsRequestContext *context = [SGLyricsRequestContext new];
    context.userInitiated = YES;
    NSString *askedTitle = [title ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *askedArtist = [artist ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!askedTitle.length) {
        [context finishRequests];
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(@[]); });
        return context;
    }
    alsongWaterfall(context, askedTitle, askedArtist, seconds * 1000, YES, [NSMutableSet set],
        ^(NSArray<NSDictionary *> *records, BOOL hadFailure, BOOL serverEmpty, NSTimeInterval maxRL) {
        if (context.cancelled) return;
        NSUInteger count = MIN(records.count, (NSUInteger)30);
        NSMutableArray<NSDictionary *> *publicRecords = [NSMutableArray arrayWithCapacity:count];
        for (NSUInteger i = 0; i < count; i++) {
            NSDictionary *entry = records[i];
            [publicRecords addObject:@{@"id": entry[@"id"], @"title": entry[@"title"],
                                       @"artist": entry[@"artist"], @"album": entry[@"album"]}];
        }
        [context finishRequests];
        done(publicRecords);
    });
    return context;
}

void SGAlsongGetID(NSString *identifier, void (^done)(SGLyricsResult *result)) {
    SGLyricsRequestContext *context = [SGLyricsRequestContext new];
    context.userInitiated = YES;
    SGAlsongSheetIn(context, identifier, ^(SGLyricsResult *result) {
        [context finishRequests];
        done(result);
    });
}

// 2: pronunciation + translation, 1: translation only, 0: bare.
static NSInteger alsongSheetRichness(SGLyricsResult *sheet) {
    BOOL hasPron = NO, hasTrans = NO;
    for (SGKaraokeLine *line in sheet.karaokeLines) {
        if (line.pronunciation) hasPron = YES;
        if (line.translation.length) hasTrans = YES;
        if (hasPron && hasTrans) return 2;
    }
    return hasTrans ? 1 : 0;
}

static BOOL alsongSheetFits(SGLyricsResult *sheet, NSInteger trackMs) {
    return trackMs <= 0 || lastStampMs(sheet) <= trackMs + kAlsongOverrunMs;
}

// Whether the sheet is the track's, rather than the nearest thing ALSong has: it fits the length, and
// title and artist both match, or a telling title does and the sheet runs through most of the track.
static BOOL alsongSure(NSDictionary *candidate, SGLyricsResult *sheet, NSInteger trackMs) {
    if (!alsongSheetFits(sheet, trackMs)) return NO;
    SGAlsongMatch match = [candidate[@"match"] integerValue];
    if (match == SGAlsongMatchNamed) return YES;
    return match == SGAlsongMatchTitle && trackMs > 0 && lastStampMs(sheet) * 10 >= trackMs * 6;
}

// The best few matches in turn; among fitting sheets, certainty wins, then name score, then
// pronunciation + translation > translation only > bare, then stable server order.
static void alsongFetch(SGLyricsRequestContext *context, NSArray<NSDictionary *> *candidates, NSUInteger index,
                        NSInteger trackMs, SGLyricsResult *bestFitting, NSInteger bestScore, NSInteger bestRichness,
                        SGLyricsResult *bestOverrun, BOOL anyFailed, BOOL allDefiniteMiss, NSTimeInterval maxRL,
                        void (^done)(SGLyricsResult *)) {
    if (context.cancelled) return;
    NSUInteger limit = MIN(candidates.count, kAlsongCandidates);
    BOOL stopEarly = NO;
    if (bestFitting && index < limit) {
        NSInteger nextScore = [candidates[index][@"score"] integerValue];
        BOOL guess = [candidates[index][@"match"] integerValue] == SGAlsongMatchGuess;
        stopEarly = (!bestFitting.doubtful || guess) &&
            (nextScore < bestScore || (nextScore == bestScore && bestRichness >= 2) || (!bestFitting.doubtful && guess));
    }
    if (index >= limit || stopEarly) {
        SGLyricsResult *winner = bestFitting ?: bestOverrun;
        if (winner) {
            done(winner);
            return;
        }
        if (anyFailed) {
            [context noteFailure:YES];
            if (maxRL > 0) context.rateLimitUntil = MAX(context.rateLimitUntil, maxRL);
        } else if (allDefiniteMiss && candidates.count <= kAlsongCandidates) {
            context.definiteMiss = YES;
        }
        done(nil);
        return;
    }
    NSDictionary *candidate = candidates[index];
    NSInteger score = [candidate[@"score"] integerValue];
    SGLyricsRequestContext *sheetContext = alsongChildContext(context);
    SGAlsongSheetIn(sheetContext, candidate[@"id"], ^(SGLyricsResult *sheet) {
        BOOL sheetFailed = sheetContext.failed;
        BOOL sheetDefiniteMiss = sheetContext.definiteMiss;
        NSTimeInterval sheetRL = sheetContext.rateLimitUntil;
        [sheetContext finishRequests];
        if (context.cancelled) return;
        SGLyricsResult *nextFitting = bestFitting;
        NSInteger nextScore = bestScore;
        NSInteger nextRichness = bestRichness;
        SGLyricsResult *nextOverrun = bestOverrun;
        if (sheet) {
            sheet.doubtful = !alsongSure(candidate, sheet, trackMs);
            if (alsongSheetFits(sheet, trackMs)) {
                NSInteger richness = alsongSheetRichness(sheet);
                if (!nextFitting || (nextFitting.doubtful != sheet.doubtful ? !sheet.doubtful :
                    score > nextScore || (score == nextScore && richness > nextRichness))) {
                    nextFitting = sheet;
                    nextScore = score;
                    nextRichness = richness;
                }
            } else if (!nextOverrun || labs(lastStampMs(sheet) - trackMs) < labs(lastStampMs(nextOverrun) - trackMs)) {
                nextOverrun = sheet;
            }
        }
        alsongFetch(context, candidates, index + 1, trackMs, nextFitting, nextScore, nextRichness,
                    nextOverrun, anyFailed || sheetFailed, allDefiniteMiss && sheetDefiniteMiss,
                    MAX(maxRL, sheetRL), done);
    });
}

static void alsongAskWith(SGLyricsQuery *query, NSMutableSet *emptyNames, void (^done)(SGLyricsResult *)) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ alsongAskWith(query, emptyNames, done); });
        return;
    }
    SGLyricsRequestContext *context = query.requestContext;
    if (context.cancelled) return;
    NSString *asked = SGAlsongSearchTitle(query.title);
    if (!asked.length) { done(nil); return; }
    NSString *artist = query.artist ?: @"";
    NSInteger trackMs = query.seconds * 1000;
    BOOL allowCatalog = !emptyNames;
    if (!emptyNames) emptyNames = [NSMutableSet set];
    alsongWaterfall(context, asked, artist, trackMs, allowCatalog, emptyNames,
        ^(NSArray<NSDictionary *> *records, BOOL hadFailure, BOOL serverEmpty, NSTimeInterval maxRL) {
        if (context.cancelled) return;
        if (!records.count) {
            if (hadFailure) {
                [context noteFailure:YES];
                if (maxRL > 0) context.rateLimitUntil = MAX(context.rateLimitUntil, maxRL);
            } else if (serverEmpty) {
                context.emptyNameSearch = ^(SGLyricsQuery *again, void (^answer)(SGLyricsResult *)) {
                    alsongAskWith(again, emptyNames, answer);
                };
            } else {
                context.definiteMiss = YES;
            }
            done(nil);
            return;
        }
        alsongFetch(context, records, 0, trackMs, nil, NSIntegerMin, -1, nil, hadFailure, YES, maxRL, done);
    });
}

SGLyricsAsk SGAlsongAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
    alsongAskWith(query, nil, done);
};
