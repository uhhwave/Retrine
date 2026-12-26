#import "BulkSession.h"
#import "Core/SGLocalize.h"
#import "Shared/LyricsSources/RetryAfter.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsTranslation/TranslationInventory.h"
#import "Shared/LyricsTranslation/TranslationLanguage.h"

static const NSTimeInterval kSpotifySpacingSeconds = 0.25, kTranslatorSpacingSeconds = 1;
static const NSTimeInterval kMaxPauseSeconds = 120;
static const NSUInteger kRetryLimit = 3;

BOOL SGRBulkPaid(SGRAutoTranslator provider) {
    return provider == SGRAutoTranslatorDeepL || provider == SGRAutoTranslatorGemini ||
           provider == SGRAutoTranslatorClaude || provider == SGRAutoTranslatorOpenAI;
}

static BOOL quotaExhausted(NSInteger status, NSData *data) {
    if (status == 456 || status == 402) return YES;
    if (status < 400 || !data.length) return NO;
    id body = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    id error = [body isKindOfClass:NSDictionary.class] ? body[@"error"] : nil;
    if (![error isKindOfClass:NSDictionary.class]) return NO;
    NSString *message = error[@"message"];
    if (status == 429 && [error[@"status"] isEqual:@"RESOURCE_EXHAUSTED"]) {
        BOOL perMinute = NO;
        if ([error[@"details"] isKindOfClass:NSArray.class]) for (id detail in error[@"details"]) {
            if (![detail isKindOfClass:NSDictionary.class] || ![detail[@"violations"] isKindOfClass:NSArray.class]) continue;
            for (id violation in detail[@"violations"]) {
                NSString *limit = [violation isKindOfClass:NSDictionary.class] ? violation[@"quotaId"] : nil;
                if (![limit isKindOfClass:NSString.class]) continue;
                if ([limit containsString:@"PerDay"]) return YES;
                if ([limit containsString:@"PerMinute"]) perMinute = YES;
            }
        }
        if ([message isKindOfClass:NSString.class] && !perMinute &&
            ![message localizedCaseInsensitiveContainsString:@"per minute"] &&
            ([message localizedCaseInsensitiveContainsString:@"billing"] ||
             [message localizedCaseInsensitiveContainsString:@"daily quota"] ||
             [message localizedCaseInsensitiveContainsString:@"quota exhausted"])) return YES;
    }
    return [error[@"code"] isEqual:@"insufficient_quota"] || [error[@"type"] isEqual:@"insufficient_quota"] ||
        [error[@"code"] isEqual:@"billing_hard_limit_reached"] ||
        ([message isKindOfClass:NSString.class] && [message localizedCaseInsensitiveContainsString:@"credit balance is too low"]);
}

@implementation SGRBulkSession {
    NSArray<SGRBulkTrack *> *_queue;
    NSUInteger _retries, _generation, _revision, _token;
}
- (BOOL)active { return _stage != SGRBulkCancelled && _stage != SGRBulkFinished; }
- (void)releaseTrack {
    if (_token) SGREndTranslationJob(_track.trackID, _language, _token);
    _token = 0;
    _track = nil;
}
- (void)finish:(SGRBulkStage)stage message:(NSString *)message {
    if (!self.active) return;
    _stage = stage;
    _message = message;
    _pause = 0;
    if (_cancelWork) _cancelWork();
    self.cancelWork = nil;
    [self releaseTrack];
    _queue = nil;
    _changed();
}
- (void)cancel { [self finish:SGRBulkCancelled message:nil]; }
- (void)stop:(NSString *)message {
    if (message && _track) _failed++;
    [self finish:SGRBulkFinished message:message];
}
- (void)settingsChanged {
    [self finish:SGRBulkFinished message:SGL(@"bulk.changed", @"The translator, API key or language changed. Check your settings and start again.")];
}
- (BOOL)settingsCurrent {
    if (!self.active) return NO;
    if ((_token && !SGLyricsTranslationIsCurrent(_track.trackID, _language, _token)) ||
        _generation != SGRBulkCredentialGeneration(_provider) || _revision != SGRAutoTranslationRevision() ||
        !SGRAutoTranslationAvailable(_provider, _language)) {
        [self settingsChanged];
        return NO;
    }
    return YES;
}
- (void)wait:(NSTimeInterval)seconds then:(dispatch_block_t)next {
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer) {
        self.cancelWork = nil;
        if (!self.active) return;
        next();
    }];
    self.cancelWork = ^{ [timer invalidate]; };
}
- (void)backoff:(NSTimeInterval)minimum retry:(dispatch_block_t)retry {
    _pause = MAX(minimum, (NSTimeInterval)(2U << _retries));
    _retries++;
    [self wait:_pause then:^{
        self->_pause = 0;
        self.changed();
        retry();
    }];
    _changed();
}
- (void)send:(NSURLRequest *)request translating:(BOOL)translating done:(SGRBulkHTTPReply)done {
    if (!self.active) return;
    // During a song, Spotify supplies optional metadata and fallback lyrics. Only page loads require it.
    BOOL optional = !translating && self.stage == SGRBulkRunning;
    if (!request) {
        if (optional) done(nil, 0, nil);
        else [self spotifyUnavailable];
        return;
    }
    [self wait:translating ? kTranslatorSpacingSeconds : kSpotifySpacingSeconds then:^{
        if (translating && ![self settingsCurrent]) return;
        SGLyricsRequestContext *source = optional ? [SGLyricsRequestContext new] : nil;
        if (source && SGLyricsSkipRateLimitedHost(source, request.URL)) { done(nil, 0, nil); return; }
        NSURLSessionDataTask *task = SGBoundedRequestTask(request, request.timeoutInterval, ^(NSData *data, NSURLResponse *response, NSError *error) {
            [source noteResponse:response error:error];
            NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
            NSInteger status = http.statusCode;
            BOOL retry = !source && (status == 408 || status == 429 || (status >= 500 && status < 600));
            NSTimeInterval minimum = retry ? SGRetryAfterSeconds(http, 0) : 0;
            BOOL quota = translating && quotaExhausted(status, data);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self.active) return;
                self.cancelWork = nil;
                if (translating && ![self settingsCurrent]) return;
                if (translating && [error.domain isEqual:NSURLErrorDomain] &&
                    (error.code == NSURLErrorNotConnectedToInternet || error.code == NSURLErrorNetworkConnectionLost))
                    self->_message = SGL(@"settings.translation.models.error.offline", @"This iPhone has no connection to that service right now.");
                else if (quota) self->_message = SGL(@"bulk.quota", @"Your translation quota or credit is used up. Check your provider account.");
                else if (status == 401 || status == 403) {
                    if (optional) { done(nil, status, error); return; }
                    if (!translating) { [self spotifyUnavailable]; return; }
                    self->_message = SGL(@"bulk.auth", @"The translator refused access. Check your API key or account.");
                } else if (retry && (self->_retries == kRetryLimit || minimum > kMaxPauseSeconds)) {
                    self->_message = SGL(@"bulk.busy", @"The service is still busy. Please try again later.");
                    if (!translating) { [self stop:self.message]; return; }
                } else if (retry) {
                    [self backoff:minimum retry:^{ [self send:request translating:translating done:done]; }];
                    return;
                }
                // Finish the provider before stopping: earlier batches may still need a durable save.
                done(self.message ? nil : data, status, error);
            });
        });
        self.cancelWork = ^{ [task cancel]; };
        [task resume];
    }];
}
- (void)spotifyUnavailable {
    [self stop:SGL(@"bulk.spotify", @"Spotify access is unavailable. Play a song online, then try again.")];
}
- (void)load:(NSString *)uri language:(NSString *)language {
    if (!self.active) return;
    _language = [language copy];
    for (NSNumber *value in SGRAutoTranslationOrder()) {
        if (SGRAutoTranslationAvailable(value.integerValue, language)) { _provider = value.integerValue; break; }
    }
    if (!_provider) {
        [self stop:SGL(@"bulk.setup", @"Enable or configure a translator for this language in Settings › Lyrics › Translation & AI.")];
        return;
    }
    _revision = SGRAutoTranslationRevision();
    _generation = SGRBulkCredentialGeneration(_provider);
    [self page:[[SGRBulkTracks alloc] initWithURI:uri]];
}
- (void)page:(SGRBulkTracks *)list {
    _retries = 0;
    [self send:SGRBulkSpotifyRequest(list.nextURL) translating:NO done:^(NSData *data, NSInteger status, NSError *error) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            id json = !error && status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            BOOL valid = [list consume:json];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self.active) return;
                if (!valid) { [self stop:SGL(@"bulk.load_error", @"Spotify could not load the complete track list. Try again.")]; return; }
                self->_pages = list.pageCount;
                self->_total = list.tracks.count;
                self.changed();
                if (list.nextURL) [self page:list];
                else if (!list.tracks.count) [self stop:SGL(@"bulk.empty", @"No Spotify songs were found.")];
                else [self scan:list.tracks];
            });
        });
    }];
}
- (void)inventory:(NSArray *)tracks done:(void (^)(NSSet *))done {
    NSProgress *read = SGLyricsSavedTracks(tracks, _language, ^(NSSet *saved) {
        if (!self.active) return;
        self.cancelWork = nil;
        if (!saved) { [self stop:SGL(@"bulk.read_error", @"Saved translations could not be checked. Try again after unlocking your iPhone.")]; return; }
        done(saved);
    });
    self.cancelWork = ^{ [read cancel]; };
}
- (void)scan:(NSArray<SGRBulkTrack *> *)tracks {
    [self inventory:[tracks valueForKey:@"trackID"] done:^(NSSet *saved) {
        if (![self settingsCurrent]) return;
        NSMutableArray *pending = [NSMutableArray array];
        for (SGRBulkTrack *track in tracks) if (![saved containsObject:track.trackID]) [pending addObject:track];
        self->_queue = pending;
        self->_saved = saved.count;
        self->_remaining = pending.count;
        if (!pending.count) { [self stop:SGL(@"bulk.all_saved", @"All songs already have a saved translation in this language.")]; return; }
        self->_stage = SGRBulkConfirm;
        self.changed();
    }];
}
- (void)confirm {
    if (_stage != SGRBulkConfirm || ![self settingsCurrent]) return;
    _stage = SGRBulkRunning;
    _sourceRetryAt = [NSMutableDictionary dictionary];
    [self advance];
}
- (void)advance {
    [self releaseTrack];
    if (_current == _remaining) { [self stop:nil]; return; }
    if (![self settingsCurrent]) return;
    _retries = 0;
    _track = _queue[_current++];
    _changed();
    [self inventory:@[_track.trackID] done:^(NSSet *saved) {
        if (saved.count) { self->_saved++; [self advance]; return; }
        SGRBulkLyrics(self, ^(NSArray *lines, BOOL failed) {
            if (!self.active) return;
            if (failed) { self->_failed++; [self advance]; return; }
            NSMutableArray *words = [NSMutableArray array];
            for (SGKaraokeLine *line in lines) if (SGRLyricsHasWords(line)) [words addObject:line];
            if (!words.count) { self->_skipped++; [self advance]; return; }
            SGRAnalyzeLyricsLanguage(words, self.language, ^(BOOL foreign, NSString *detected) {
                if (![self settingsCurrent]) return;
                NSMutableArray *texts = [NSMutableArray arrayWithCapacity:words.count];
                for (SGKaraokeLine *line in words) [texts addObject:[SGKaraokeLineText(line) copy]];
                [SGTranslationLanguage analyze:texts target:self.language foreign:foreign detected:detected
                                          done:^(BOOL mixedForeign, NSString *source) {
                    if (![self settingsCurrent]) return;
                    if (!SGRLyricsShouldTranslate(mixedForeign) || !SGRLyricsTranslationAllowed(self.track.trackID, source)) {
                        self->_skipped++; [self advance]; return;
                    }
                    [self translate:words];
                }];
            });
        });
    }];
}
- (void)translate:(NSArray *)lines {
    [self inventory:@[_track.trackID] done:^(NSSet *saved) {
        if (![self settingsCurrent]) return;
        if (saved.count) { self->_saved++; [self advance]; return; }
        self->_token = SGRBeginTranslationJob(self.track.trackID, self.language);
        if (!self->_token) { self->_skipped++; [self advance]; return; }
        SGRTranslationChanged(self.track.trackID, self.language, nil);
        SGRBulkTranslate(self, lines, ^(BOOL success) {
            if (!self.active) return;
            if (self.message) { [self stop:self.message]; return; }
            if (success) self->_translated++;
            else self->_failed++;
            [self advance];
        });
    }];
}
@end
