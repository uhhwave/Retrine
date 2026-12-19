#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Lyrics/Lyrics.h"
#import "TranslationBatches.h"
#import "TranslationMemo.h"

static SGTranslationMemo sg_done;

NSString *SGGoogleTargetLanguage(NSString *tag) {
    if (![tag isKindOfClass:NSString.class] || !tag.length || tag.length > 64) return nil;
    NSString *clean = [tag stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    NSArray *parts = [clean.lowercaseString componentsSeparatedByString:@"-"];
    for (NSString *part in parts) {
        if (!part.length || [part rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789"] invertedSet]].location != NSNotFound) return nil;
    }
    NSString *base = parts.firstObject;
    if ([base isEqualToString:@"zh"]) {
        if ([parts containsObject:@"hans"]) return @"zh-CN";
        if ([parts containsObject:@"hant"]) return @"zh-TW";
    }
    if ([base isEqualToString:@"he"]) return @"iw";
    if ([base isEqualToString:@"nb"]) return @"no";
    return clean;
}

BOOL SGGoogleKeepsLine(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return NO;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return NO;
    if ([trimmed stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"♪ \t"]].length == 0) return YES;
    if (trimmed.length < 3 || ![trimmed hasPrefix:@"["] || ![trimmed hasSuffix:@"]"]) return NO;
    NSString *inside = [trimmed substringWithRange:NSMakeRange(1, trimmed.length - 2)];
    return [inside rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"[]\r\n"]].location == NSNotFound;
}

NSArray<NSString *> *SGLyricsWebTexts(NSArray<SGKaraokeLine *> *lines, NSUInteger maxCharacters,
                                    NSMutableArray **send, NSMutableArray **out, BOOL *tooLong) {
    *tooLong = NO;
    if (![lines isKindOfClass:NSArray.class] || lines.count > 2000) return nil;
    NSMutableArray *texts = [NSMutableArray array];
    *send = [NSMutableArray array]; *out = [NSMutableArray array];
    NSUInteger total = 0;
    for (id line in lines) {
        if (![line isKindOfClass:SGKaraokeLine.class]) return nil;
        NSString *text = SGKaraokeLineText(line) ?: @"";
        total += text.length;
        if (text.length > maxCharacters || total > 128000) { *tooLong = YES; return nil; }
        BOOL keep = SGGoogleKeepsLine(text);
        [texts addObject:text]; [*send addObject:keep ? @"" : text]; [*out addObject:keep ? text : @""];
    }
    return texts;
}

NSString *SGGoogleTranslationTextIn(id root) {
    if (![root isKindOfClass:NSArray.class] || ![root count]) return nil;
    id segments = root[0];
    if (![segments isKindOfClass:NSArray.class] || ![segments count] || [segments count] > 4096) return nil;
    NSMutableString *text = [NSMutableString string];
    for (id segment in segments) {
        if (![segment isKindOfClass:NSArray.class] || ![segment count]) return nil;
        id translated = segment[0];
        if (![translated isKindOfClass:NSString.class] || [translated length] > 128000 - text.length) return nil;
        [text appendString:translated];
    }
    return [text copy];
}

static NSArray<NSString *> *googleLines(NSString *text) {
    // CRLF is one boundary, just as LF is. Do not trim: a missing or extra line needs another request.
    text = [[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    return [text componentsSeparatedByString:@"\n"];
}

NSArray<NSString *> *SGGoogleTranslationLinesIn(id root, NSUInteger count) {
    if (!count || count > 2000) return nil;
    NSArray *lines = googleLines(SGGoogleTranslationTextIn(root));
    return lines.count == count ? lines : nil;
}

NSData *SGGoogleTranslationForm(NSString *text, NSString *languageTag) {
    NSString *target = SGGoogleTargetLanguage(languageTag);
    if (!target || ![text isKindOfClass:NSString.class] || text.length > 3500) return nil;
    // Only unreserved bytes stay literal, so &, +, =, line breaks and non-Latin scripts cannot become fields.
    NSCharacterSet *safe = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    NSString *encoded = [text stringByAddingPercentEncodingWithAllowedCharacters:safe];
    NSString *language = [target stringByAddingPercentEncodingWithAllowedCharacters:safe];
    if (!encoded || !language) return nil;
    return [[NSString stringWithFormat:@"client=gtx&sl=auto&tl=%@&dt=t&q=%@", language, encoded] dataUsingEncoding:NSUTF8StringEncoding];
}

static NSString *unreadable(void) {
    return SGL(@"settings.translation.google.error.unreadable", @"Google Translate's answer could not be read. Try again.");
}
static NSString *disabled(void) {
    return SGL(@"settings.translation.google.error.disabled", @"Turn on Google Translate in Lyrics › Translation & AI first.");
}

@interface SGGoogleTranslation : SGTranslationBatchJob
- (void)advance;
@end

@implementation SGGoogleTranslation
- (void)advance {
    if (!SGFlag(SGKeyLyricsGoogleTranslate, NO)) { [self finish:nil error:disabled()]; return; }
    NSArray<NSNumber *> *indices = [self nextBatchJoiningLines:YES];
    if (!indices) return;
    NSMutableArray *texts = [NSMutableArray array];
    for (NSNumber *index in indices) [texts addObject:self.texts[index.unsignedIntegerValue]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://translate.googleapis.com/translate_a/single"]];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 60;
    [request setValue:@"application/x-www-form-urlencoded; charset=UTF-8" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = SGGoogleTranslationForm([texts componentsJoinedByString:@"\n"], self.target);
    if (!request.HTTPBody) { [self fail:unreadable()]; return; }
    SGTranslationSend(self.transport, request, YES, ^BOOL { return SGFlag(SGKeyLyricsGoogleTranslate, NO); }, ^(NSData *data, NSInteger status, NSError *error) {
        if (!SGFlag(SGKeyLyricsGoogleTranslate, NO)) { [self finish:nil error:disabled()]; return; }
        NSString *problem = nil;
        if (error) problem = SGL(@"settings.translation.google.error.unreachable", @"Google Translate could not be reached.");
        else if (status == 429 || (status >= 500 && status <= 599)) problem = SGL(@"settings.translation.google.error.busy", @"Google Translate is busy right now. Try again in a minute.");
        else if (status != 200) problem = [NSString stringWithFormat:SGL(@"settings.translation.google.error.status", @"Google Translate did not translate the song (%ld)."), (long)status];
        SGLog(@"google translate: %lu lines, status %ld", (unsigned long)indices.count, (long)status);
        if (problem) { [self fail:problem]; return; }
        id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *text = SGGoogleTranslationTextIn(root);
        NSArray *translated = text && indices.count == 1 ? @[text] : googleLines(text);
        if ([self take:translated indices:indices unreadable:unreadable()]) [self advance];
    });
}
@end

// Runs the batches for texts already checked. `memo` is the song and language a kept answer belongs to; text that
// is not a song's lyrics passes nil, and nothing is kept for it.
static void startGoogle(NSString *target, NSArray<NSString *> *texts, NSMutableArray *out,
                        NSArray<NSArray<NSNumber *> *> *batches, NSString *memo, SGTranslationTransport transport, SGLyricsTranslated done) {
    SGGoogleTranslation *job = [SGGoogleTranslation new];
    job.transport = transport;
    job.target = target; job.texts = texts; job.out = out; job.batches = [batches mutableCopy];
    job.done = ^(NSArray *translated, NSString *problem) {
        if (translated && !problem && memo) {
            SGTranslationMemoSave(&sg_done, memo, @{@"texts": [texts copy], @"translations": translated});
        }
        done(translated, problem);
    };
    [job advance];
}

void SGLyricsTranslateWithGoogle(NSString *trackID, NSArray<SGKaraokeLine *> *lines, NSString *languageTag,
                                void (^done)(NSArray<NSString *> *, NSString *)) {
    SGGoogleTranslateLyrics(trackID, lines, languageTag, nil, done);
}
void SGGoogleTranslateLyrics(NSString *trackID, NSArray *lines, NSString *languageTag, SGTranslationTransport transport, SGLyricsTranslated done) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!SGFlag(SGKeyLyricsGoogleTranslate, NO)) { done(nil, disabled()); return; }
        NSString *target = SGGoogleTargetLanguage(languageTag);
        if (!target) { done(nil, SGL(@"settings.translation.google.error.language", @"Choose a valid language for Google Translate.")); return; }
        NSMutableArray *send, *out;
        BOOL tooLong;
        NSArray *texts = SGLyricsWebTexts(lines, 3500, &send, &out, &tooLong);
        if (!texts) { done(nil, tooLong ? SGL(@"settings.translation.google.error.toolong", @"The song is too long to send to Google Translate.") : unreadable()); return; }
        NSArray *batches = SGLyricsTranslationBatches(send, 2000, 3500);
        if (!batches) { done(nil, unreadable()); return; }
        NSString *memo = trackID ? [NSString stringWithFormat:@"%@|%@", trackID, languageTag] : nil;
        NSArray *cached = SGTranslationMemoRead(&sg_done, memo, texts, nil, nil);
        if (cached) { done(cached, nil); return; }
        startGoogle(target, texts, out, batches, memo, transport, done);
    });
}

// Text that is not a song's lyrics: the same endpoint and batching, with nothing kept for a later call.
void SGGoogleTranslateTexts(NSArray<NSString *> *texts, NSString *languageTag, void (^done)(NSArray<NSString *> *, NSString *)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!SGFlag(SGKeyLyricsGoogleTranslate, NO)) { done(nil, disabled()); return; }
        NSString *target = SGGoogleTargetLanguage(languageTag);
        if (!target) { done(nil, SGL(@"settings.translation.google.error.language", @"Choose a valid language for Google Translate.")); return; }
        const NSUInteger maxTextUTF16Units = 3500;
        SGLyricsTranslateSegments(texts, maxTextUTF16Units, SGProseSegmentUTF16, ^(NSArray *segments, void (^finish)(NSArray *, NSString *)) {
            NSArray *batches = SGLyricsTranslationBatches(segments, 2000, maxTextUTF16Units);
            if (!batches) { finish(nil, unreadable()); return; }
            NSMutableArray *out = [NSMutableArray array];
            for (NSUInteger i = 0; i < segments.count; i++) [out addObject:@""];
            startGoogle(target, segments, out, batches, nil, nil, finish);
        }, done);
    });
}

SGModRow *SGGoogleTranslateRow(void) {
    SGModRow *row = SGOptionRow(SGL(@"settings.translation.google.title", @"Google Translate"),
        SGL(@"settings.translation.google.subtitle", @"Sends the song's lyrics to Google Translate's public web endpoint"), SGKeyLyricsGoogleTranslate);
    row.changed = ^(BOOL on) {
        SGLyricsTranslationServiceSettingsChanged();
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsTranslationsDidChangeNotification object:nil];
        });
    };
    return row;
}
