#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/Player/PlayerState.h"
#import "PodcastChapters.h"

NSNotificationName const SGPodcastChaptersDidLoadNotification = @"SGPodcastChaptersDidLoadNotification";
enum { kPodcastSegments = 4, kEpisodeV4 = 12, kHtmlDescription = 13, kDisplaySegments = 38 };
static const NSInteger kStartToleranceMs = 1000, kEndToleranceMs = 2000;
static const NSUInteger kCachedEpisodes = 100, kTraceLimit = 120;
static const NSTimeInterval kRetryAfter = 3, kFailedCooldown = 10;
static NSMutableArray<NSString *> *trace;

@implementation SGPodcastChapter
@end

void SGPodcastChapterTrace(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *entry = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    @synchronized (SGPodcastChapter.class) {
        if (!trace) trace = [NSMutableArray array];
        [trace addObject:entry];
        if (trace.count > kTraceLimit) [trace removeObjectAtIndex:0];
    }
}

static SGPodcastChapter *chapter(NSString *title, NSInteger start, NSInteger end) {
    SGPodcastChapter *ch = [SGPodcastChapter new];
    ch.title = title ?: @"";
    ch.startMs = start;
    ch.endMs = end;
    return ch;
}

static BOOL wholeEpisode(SGPodcastChapter *ch, NSInteger duration) {
    return ch.startMs <= kStartToleranceMs && (ch.endMs <= 0 || (duration > 0 && labs(ch.endMs - duration) <= kEndToleranceMs));
}

static NSArray *finalize(NSMutableArray<SGPodcastChapter *> *items, NSInteger duration) {
    [items sortUsingComparator:^NSComparisonResult(SGPodcastChapter *a, SGPodcastChapter *b) {
        return [@(a.startMs) compare:@(b.startMs)];
    }];
    NSMutableArray *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < items.count; i++) {
        SGPodcastChapter *ch = items[i];
        BOOL last = i + 1 == items.count;
        NSInteger limit = last ? duration : items[i + 1].startMs;
        if (!last && limit == ch.startMs) continue;
        if (ch.endMs <= ch.startMs || (limit > ch.startMs && ch.endMs > limit)) ch.endMs = limit;
        if (ch.endMs > ch.startMs || (last && !limit)) [result addObject:ch];
    }
    if (result.count == 1 && wholeEpisode(result.firstObject, duration)) return @[];
    return result;
}

static NSArray *segments(NSArray *fields, BOOL display, NSInteger duration) {
    NSMutableArray *chapters = [NSMutableArray array], *candidates = [NSMutableArray array];
    SGPBField *decoration = SGPBFirst(fields, 5);
    BOOL decorated = display && (decoration.wire || decoration.varint);
    NSInteger cursor = 0;
    for (SGPBField *field in fields) {
        if (field.number != 2 || field.wire != 2) continue;
        NSArray *part = SGPBParse(field.payload);
        uint64_t type = SGPBFirst(part, display ? 2 : 5).varint;
        SGPBField *offset = SGPBFirst(part, display ? 4 : 2);
        NSInteger start = offset && !offset.wire && (int32_t)offset.varint >= 0 ? (int32_t)offset.varint : cursor;
        NSInteger end = (int32_t)SGPBFirst(part, display ? 5 : 3).varint;
        NSInteger span = (int32_t)SGPBFirst(part, display ? 3 : 4).varint;
        if (end <= start) end = span > 0 ? start + span : 0;
        if (end > start) cursor = end;
        NSString *title = SGPBText(SGPBFirst(part, 6));
        if (type == (display ? 3 : 4)) [chapters addObject:chapter(title, start, end)];
        else if (decorated && type <= 1 && (title.length || SGPBText(SGPBFirst(part, 10)).length))
            [candidates addObject:chapter(title, start, end)];
    }
    return finalize(chapters.count ? chapters : candidates, duration);
}

static NSString *plainText(NSString *text) {
    NSString *lines = [text stringByReplacingOccurrencesOfString:@"</?(?:p|div|li|tr|br|h[1-6]|blockquote)\\b[^>]*>" withString:@"\n"
        options:NSRegularExpressionSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, text.length)];
    NSMutableString *plain = [[lines stringByReplacingOccurrencesOfString:@"<[^>]+>" withString:@""
        options:NSRegularExpressionSearch range:NSMakeRange(0, lines.length)] mutableCopy];
    NSDictionary *named = @{@"amp": @"&", @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"nbsp": @" "};
    NSRegularExpression *entities = [NSRegularExpression regularExpressionWithPattern:@"&(amp|lt|gt|quot|apos|nbsp|#x[0-9a-fA-F]+|#[0-9]+);" options:0 error:nil];
    for (NSTextCheckingResult *match in [entities matchesInString:plain options:0 range:NSMakeRange(0, plain.length)].reverseObjectEnumerator) {
        NSString *key = [plain substringWithRange:[match rangeAtIndex:1]], *replacement = named[key];
        if ([key hasPrefix:@"#"]) {
            BOOL hex = [key hasPrefix:@"#x"];
            unsigned long n = strtoul(key.UTF8String + (hex ? 2 : 1), NULL, hex ? 16 : 10);
            if (!n || n > 0x10ffff || (n >= 0xd800 && n <= 0xdfff)) continue;
            UTF32Char value = (UTF32Char)n;
            replacement = [[NSString alloc] initWithBytes:&value length:sizeof(value) encoding:NSUTF32LittleEndianStringEncoding];
        }
        if (replacement) [plain replaceCharactersInRange:match.range withString:replacement];
    }
    return plain;
}

NSArray<SGPodcastChapter *> *SGPodcastChaptersInDescription(NSString *text, NSInteger duration) {
    if (![text containsString:@":"]) return @[];
    NSRegularExpression *line = [NSRegularExpression regularExpressionWithPattern:
        @"^\\s*(?:[-*•·—–]\\s*)?(?:\\[(\\d{1,3}:\\d{2}(?::\\d{2})?)\\]|\\((\\d{1,3}:\\d{2}(?::\\d{2})?)\\)|(\\d{1,3}:\\d{2}(?::\\d{2})?))[\\s\\-–—:|·•]+(.+)$" options:0 error:nil];
    NSMutableArray<SGPodcastChapter *> *chapters = [NSMutableArray array];
    for (NSString *raw in [plainText(text) componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSTextCheckingResult *match = [line firstMatchInString:raw options:0 range:NSMakeRange(0, raw.length)];
        if (!match) continue;
        NSRange stamp = [match rangeAtIndex:1];
        if (stamp.location == NSNotFound) stamp = [match rangeAtIndex:2];
        if (stamp.location == NSNotFound) stamp = [match rangeAtIndex:3];
        NSArray<NSString *> *parts = [[raw substringWithRange:stamp] componentsSeparatedByString:@":"];
        NSInteger seconds = parts.lastObject.integerValue, minutes = parts[parts.count - 2].integerValue;
        if (seconds >= 60 || (parts.count == 3 && minutes >= 60)) continue;
        if (parts.count == 3) minutes += 60 * parts.firstObject.integerValue;
        NSInteger start = (minutes * 60 + seconds) * 1000;
        if ((duration > 0 && start >= duration) || (chapters.count && start <= chapters.lastObject.startMs)) continue;
        NSString *title = [[raw substringWithRange:[match rangeAtIndex:4]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([title rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location == NSNotFound) continue;
        title = [title stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, title.length)];
        if (title.length > 120) title = [title substringToIndex:[title rangeOfComposedCharacterSequenceAtIndex:120].location];
        [chapters addObject:chapter(title, start, 0)];
    }
    return chapters.count >= 3 ? finalize(chapters, duration) : @[];
}

NSData *SGPodcastChaptersRequest(NSString *uri) {
    return SGSpotifyExtensionRequest(@[uri], @[@(kDisplaySegments), @(kPodcastSegments), @(kEpisodeV4), @(kHtmlDescription)]);
}

static NSArray *message(NSArray *fields, uint32_t number) {
    NSData *payload = SGPBFirst(fields, number).payload;
    return payload ? SGPBParse(payload) : nil;
}

static BOOL matches(NSString *type, NSString *suffix) {
    return [type isEqual:suffix] || [type hasSuffix:[@"/" stringByAppendingString:suffix]];
}

NSArray<SGPodcastChapter *> *SGPodcastChaptersInReply(NSData *reply, NSString *uri, BOOL *answered) {
    BOOL known = NO, failed = NO;
    NSArray *display = nil, *podcast = nil, *episode = nil, *html = nil;
    NSInteger displayDuration = 0, podcastDuration = 0;
    for (SGPBField *field in SGPBParse(reply)) {
        if (field.number != 2 || field.wire != 2) continue;
        NSArray *array = SGPBParse(field.payload);
        uint64_t kind = SGPBFirst(array, 2).varint;
        BOOL primary = kind == kDisplaySegments || kind == kPodcastSegments;
        if (kind && !primary && kind != kEpisodeV4 && kind != kHtmlDescription) continue;
        uint64_t status = SGPBFirst(message(array, 1), 1).varint;
        if (status && status != 200) { failed |= primary; continue; }
        for (SGPBField *item in array) {
            if (item.number != 3 || item.wire != 2) continue;
            NSArray *data = SGPBParse(item.payload);
            NSString *entity = SGPBText(SGPBFirst(data, 2));
            if (entity.length && ![entity isEqual:uri]) continue;
            uint64_t code = SGPBFirst(message(data, 1), 1).varint;
            if (code == 204 || code == 404) { known |= primary; continue; }
            if (code && code != 200) { failed |= primary; continue; }
            NSArray *any = message(data, 3);
            if (!any) { known |= primary && code == 200; continue; }
            NSString *type = SGPBText(SGPBFirst(any, 1));
            NSArray *value = message(any, 2);
            if (matches(type, @"spotify.displaysegments.v1.DisplaySegmentsExtension")) {
                known |= value != nil || !SGPBFirst(any, 2).payload.length;
                displayDuration = (int32_t)SGPBFirst(value, 3).varint;
                display = segments(value, YES, displayDuration);
            } else if (matches(type, @"spotify.podcast_segments.PodcastSegments")) {
                known |= value != nil || !SGPBFirst(any, 2).payload.length;
                podcastDuration = (int32_t)SGPBFirst(value, 7).varint;
                podcast = segments(value, NO, podcastDuration);
            } else if (kind == kEpisodeV4 || matches(type, @"spotify.metadata.Episode")) episode = value;
            else if (kind == kHtmlDescription || matches(type, @"spotify.podcast.extensions.PodcastHtmlDescription")) html = value;
        }
    }
    NSArray *result = display.count ? display : podcast;
    if (!result.count) {
        uint32_t rawDuration = (uint32_t)SGPBFirst(episode, 7).varint;
        NSInteger duration = displayDuration ?: podcastDuration ?: (int32_t)((rawDuration >> 1) ^ (0u - (rawDuration & 1u)));
        result = SGPodcastChaptersInDescription(SGPBText(SGPBFirst(episode, 64)), duration);
        if (!result.count) result = SGPodcastChaptersInDescription(SGPBText(SGPBFirst(html, 2)), duration);
    }
    BOOL success = result.count || (known && !failed);
    if (answered) *answered = success;
    return success ? result : nil;
}

static NSCache<NSString *, NSArray *> *cache;
static NSCache<NSString *, NSDate *> *failures;
static NSMutableSet<NSString *> *pending;

NSArray<SGPodcastChapter *> *SGPodcastChaptersForURI(NSString *uri) {
    return [uri hasPrefix:@"spotify:episode:"] ? [cache objectForKey:uri] : nil;
}
BOOL SGPodcastChaptersFailedForURI(NSString *uri) {
    return uri && [failures objectForKey:uri].timeIntervalSinceNow > 0;
}

static void request(NSString *uri, BOOL retry) {
    SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, SGPodcastChaptersRequest(uri), ^(NSData *data, NSInteger status, NSError *error) {
        NSArray *items = status == 200 && !error && data.length ? SGPodcastChaptersInReply(data, uri, NULL) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL offline = [error.domain isEqual:NSURLErrorDomain] && (error.code == NSURLErrorNotConnectedToInternet ||
                error.code == NSURLErrorNetworkConnectionLost || error.code == NSURLErrorTimedOut);
            if (retry && !offline && (!status || status >= 500 || status == 401 || status == 429)) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRetryAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ request(uri, NO); });
                return;
            }
            [pending removeObject:uri];
            if (items) [cache setObject:items forKey:uri];
            else [failures setObject:[NSDate dateWithTimeIntervalSinceNow:kFailedCooldown] forKey:uri];
            SGPodcastChapterTrace(@"chapters: status=%ld count=%lu failed=%d", (long)status, (unsigned long)items.count, !items);
            [NSNotificationCenter.defaultCenter postNotificationName:SGPodcastChaptersDidLoadNotification object:uri userInfo:items ? nil : @{@"failed": @YES}];
        });
    });
}

void SGPodcastChaptersPrefetch(NSString *uri) {
    if (![uri hasPrefix:@"spotify:episode:"]) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGPodcastChaptersPrefetch(uri); });
        return;
    }
    if (!pending) {
        pending = [NSMutableSet set];
        cache = [NSCache new];
        failures = [NSCache new];
        cache.countLimit = failures.countLimit = kCachedEpisodes;
    }
    if ([pending containsObject:uri] || SGPodcastChaptersForURI(uri) || SGPodcastChaptersFailedForURI(uri)) return;
    [pending addObject:uri];
    request(uri, YES);
}

SGPodcastChapter *SGPodcastChapterAt(SPTPlayerState *state, NSInteger positionMs) {
    NSString *uri = SGURIString(state.track.URI);
    if (![uri hasPrefix:@"spotify:episode:"]) return nil;
    NSInteger duration = llround(state.duration * 1000);
    NSArray<SGPodcastChapter *> *items = SGPodcastChaptersForURI(uri);
    SGPodcastChapter *current = nil;
    if (items) {
        current = items.firstObject;
        for (SGPodcastChapter *item in items) {
            if (item.startMs > positionMs) break;
            current = item;
        }
        if (!current || (items.count == 1 && wholeEpisode(current, duration))) return nil;
    } else {
        NSDictionary *meta = state.track.metadata;
        id start = meta[@"chapter.start_position_in_milliseconds"], end = meta[@"chapter.end_position_in_milliseconds"];
        if (![start respondsToSelector:@selector(integerValue)] || ![end respondsToSelector:@selector(integerValue)]) return nil;
        current = chapter(meta[@"chapter.title"], [start integerValue], [end integerValue]);
        if (current.startMs < 0 || current.endMs <= current.startMs || (positionMs >= 0 && positionMs < current.startMs)) return nil;
    }
    BOOL last = !items || current == items.lastObject;
    if (duration > current.startMs && (!current.endMs || current.endMs > duration))
        current = chapter(current.title, current.startMs, duration);
    if (!items && wholeEpisode(current, duration)) return nil;
    return !current.endMs || positionMs < current.endMs || (last && positionMs == current.endMs) ? current : nil;
}

NSString *SGPodcastChaptersDiagnosticsText(void) {
    if (!NSThread.isMainThread) {
        __block NSString *text;
        dispatch_sync(dispatch_get_main_queue(), ^{ text = SGPodcastChaptersDiagnosticsText(); });
        return text;
    }
    NSString *uri = SGURIString(SGPlayerState().track.URI);
    @synchronized (SGPodcastChapter.class) {
        return [NSString stringWithFormat:@"track=%@ cached=%lu\n%@", [uri hasPrefix:@"spotify:episode:"] ? uri : @"-",
            (unsigned long)SGPodcastChaptersForURI(uri).count, [trace componentsJoinedByString:@"\n"] ?: @""];
    }
}
