#import "BulkSession.h"
#import "Core/SGLocalize.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/AIServicesInternal.h"

NSUInteger SGRBulkCredentialGeneration(SGRAutoTranslator provider) {
    switch (provider) {
        case SGRAutoTranslatorDeepL: return SGDeepLCredentialGeneration();
        case SGRAutoTranslatorGemini: return SGLyricsCredentialGeneration(SGLyricsAIGemini);
        case SGRAutoTranslatorClaude: return SGLyricsCredentialGeneration(SGLyricsAIClaude);
        case SGRAutoTranslatorOpenAI: return SGLyricsCredentialGeneration(SGLyricsAIOpenAI);
        default: return 0;
    }
}

void SGRBulkTranslate(SGRBulkSession *session, NSArray<SGKaraokeLine *> *copies, void (^done)(BOOL)) {
    NSString *track = session.track.trackID, *language = session.language;
    SGTranslationTransport transport = ^(NSURLRequest *request, BOOL (^allowed)(void), SGTranslationReply receive) {
        if (![session settingsCurrent]) return;
        if (!allowed()) { [session settingsChanged]; return; }
        [session send:request translating:YES done:receive];
    };
    __block BOOL took = NO;
    SGRAutoTranslated progress = ^(NSArray *partial, NSString *problem) {
        if ([session settingsCurrent] && partial.count == copies.count && SGRTakeTranslations(partial, copies)) took = YES;
    };
    SGLyricsTranslated complete = ^(NSArray *answer, NSString *error) {
        if (![session settingsCurrent]) return;
        if ([error isEqual:SGLyricsKeyChangedProblem()]) { [session settingsChanged]; return; }
        NSString *fatal = nil;
        if (!session.message && SGRTranslationFailureOf(error) == SGRAutoTranslationFailureAuthentication) fatal = error;
        if ([error isEqual:@"retrine.translation.languagesMissing"])
            fatal = SGL(@"settings.translation.download.message", @"Download the song's language and your translation language in Settings > Apps > Translate > Languages, then try again.");
        BOOL aligned = answer.count == copies.count;
        if (aligned && SGRTakeTranslations(answer, copies)) took = YES;
        void (^finish)(BOOL) = ^(BOOL success) {
            if (fatal) [session stop:fatal];
            else done(success);
        };
        if (!took) { finish(NO); return; }
        BOOL completeSong = aligned && !error;
        for (SGKaraokeLine *line in copies) if (!line.translation.length) completeSong = NO;
        SGLyricsSaveTranslationWithCompletion(track, language, copies, ^(BOOL durable, NSError *failure) {
            if (!session.active) return;
            if (!durable) {
                [session stop:SGL(@"bulk.storage", @"Could not save the translation. Check free space and retry unsaved results in Saved Translations.")];
                return;
            }
            finish(completeSong);
        });
        SGRTranslationChanged(track, language, kTranslationLines);
    };
    switch (session.provider) {
        case SGRAutoTranslatorGoogle: SGGoogleTranslateLyrics(nil, copies, language, transport, complete); break;
        case SGRAutoTranslatorBing: SGBingTranslateLyrics(nil, copies, language, transport, complete); break;
        case SGRAutoTranslatorDeepL: SGDeepLTranslateLyrics(nil, copies, language, transport, complete); break;
        case SGRAutoTranslatorGemini: SGGeminiTranslateLyrics(nil, copies, language, SGLyricsReplyIndexed, transport, complete); break;
        case SGRAutoTranslatorClaude: SGClaudeTranslateLyrics(nil, copies, language, SGLyricsReplyIndexed, transport, complete); break;
        case SGRAutoTranslatorOpenAI: SGOpenAITranslateLyrics(nil, copies, language, SGLyricsReplyIndexed, transport, complete); break;
        default:
            SGRTranslateUsing(session.provider, copies, track, language, YES, progress, complete);
            break;
    }
}
