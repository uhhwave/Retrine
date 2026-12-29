#import "SGRKaraokeViewPrivate.h"
#import "LyricsText.h"
#import "TranslationStatusView.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Settings/SGPageStyle.h"

// The lines with what was made here taken off, as copies: a translator skips a line with a translation, and the
// page's lines keep theirs until the new one is in.
static NSArray<SGKaraokeLine *> *withoutMade(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<SGKaraokeLine *> *sent = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) {
        if (!line.translationMade) {
            [sent addObject:line];
            continue;
        }
        SGKaraokeLine *copy = [line copy];
        copy.translation = nil;
        copy.translationMade = NO;
        [sent addObject:copy];
    }
    return sent;
}

@implementation SGRKaraokeView (Translations)

- (void)loadSavedTranslationThen:(void (^)(void))done {
    NSString *track = _track, *language = SGLyricsGeminiLanguage();
    NSArray *lines = _lines;
    __weak SGRKaraokeView *weakSelf = self;
    SGLyricsLoadTranslation(track, language, lines, ^BOOL {
        SGRKaraokeView *view = weakSelf;
        return view && view->_lines == lines && [view->_track isEqual:track] &&
            [SGLyricsGeminiLanguage() isEqual:language];
    }, done);
}

- (void)countTranslations {
    _hasTranslation = _untranslated = _madeTranslation = NO;
    for (SGKaraokeLine *line in _lines) {
        _hasTranslation = _hasTranslation || line.translation.length;
        _untranslated = _untranslated || (!line.translation.length && SGRLyricsHasWords(line));
        _madeTranslation = _madeTranslation || (line.translationMade && line.translation.length);
    }
}

#pragma mark - automatic translation's note

// Only for the song and language on screen, with translations shown; nothing for the preview or a restored result,
// which has no snapshot. A finished translation needs no note, and neither does an ended one whose lines are all
// translated by now (a source's translations coming in late): the lines are read again here rather than trusting
// _untranslated, since lines shared with the other view can take translations without this view recounting.
- (void)refreshTranslationStatus {
    if (!_status) return;
    NSString *language = SGLyricsGeminiLanguage();
    SGRAutoTranslationProgress *progress = nil;
    if (!_sample && self.window && _lines.count && _track.length && language.length && SGFlag(SGRKeyLyricsTranslation, NO))
        progress = SGRAutoTranslationProgressFor(_track, language);
    if (progress.phase == SGRAutoTranslationPhaseComplete) progress = nil;
    if (progress && progress.phase != SGRAutoTranslationPhaseRunning) {
        BOOL untranslated = NO;
        for (SGKaraokeLine *line in _lines) {
            if (!line.translation.length && SGRLyricsHasWords(line)) { untranslated = YES; break; }
        }
        if (!untranslated) progress = nil;
    }
    [_status showProgress:progress track:_track language:language];
    [self updateStatusInteraction];
}

- (void)updateStatusInteraction {
    _statusBox.userInteractionEnabled = _status.showsNote && !_extrasHidden;
}

- (void)translationProgressChanged:(NSNotification *)note {
    if (_sample || !_status || !SGViewForegroundActive(self)) return;
    if (note.object && ![note.object isEqual:_track]) return;
    NSString *language = note.userInfo[@"language"];
    if (language && ![language isEqual:SGLyricsGeminiLanguage()]) return;
    [self refreshTranslationStatus];
}

// The note's Retry, for the song and language it was drawn for: a note left from another song or language does nothing.
- (void)retryTranslationOf:(NSString *)track language:(NSString *)language {
    if (!_sample && [track isEqual:_track] && [language isEqual:SGLyricsGeminiLanguage()] && SGRAutoTranslationRetry(track, language))
        [self queueAutomaticTranslation];
    [self refreshTranslationStatus];
}

// Settle source/rule updates before requesting. No work is scheduled by the display link's per-frame path.
- (void)queueAutomaticTranslation {
    if (_autoQueued || _sample || !SGViewForegroundActive(self) || !_lines.count || !SGRAutoTranslationEnabled()) return;
    SGRAutoTranslationRevision(); // Install settings/store observers even while translation display is hidden.
    _autoQueued = YES;
    __weak SGRKaraokeView *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRKaraokeView *view = weakSelf;
        if (!view) return;
        view->_autoQueued = NO;
        [view automaticTranslationIfNeeded];
    });
}
- (void)autoTranslationSettingsChanged {
    [self offerExtras];
    [self queueAutomaticTranslation];
}

- (BOOL)automaticTranslationVisible {
    return _languageReady && !_sample && _lines.count && SGFlag(SGRKeyLyricsTranslation, NO) &&
        [self visibleForTranslationOf:_track] && SGRLyricsTranslationAllowed(_track, _detectedLanguage);
}
- (void)automaticTranslationIfNeeded {
    if (![self automaticTranslationVisible]) return;
    if (!SGRLyricsShouldTranslate(_foreign)) return;
    [self loadSavedTranslationThen:^{ [self automaticTranslationAfterSavedLoad]; }];
}
- (void)automaticTranslationAfterSavedLoad {
    if (![self automaticTranslationVisible] || !SGRLyricsShouldTranslate(_foreign)) return;
    NSString *language = SGLyricsGeminiLanguage();
    [self countTranslations];
    if (!SGRAutoTranslationEnabled() || !_untranslated || SGRTranslationJobRunning(_track, language)) return;
    BOOL available = NO;
    for (NSNumber *provider in SGRAutoTranslationOrder()) available = available || SGRAutoTranslationAvailable(provider.integerValue, language);
    if (!available) {
        SGRAutoTranslationUnavailable(_track, language);
        return;
    }
    NSUInteger revision = SGRAutoTranslationClaim(_track, language, _lines);
    if (!revision) return;
    __weak SGRKaraokeView *weakSelf = self;
    [self translateWith:^(NSArray *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
        SGRAutoTranslateInOrder(lines, track, to, revision, ^BOOL {
            SGRKaraokeView *view = weakSelf;
            return view && [view->_track isEqual:track] && [view automaticTranslationVisible];
        }, progress, done);
    } again:NO track:_track language:language automaticRevision:revision];
}

// The song's lines into the Lyrics page's language, or the phone's: each line without a translation, or with one
// made here, takes the translator's. The whole song goes, for the sense; asked again, with what was made here taken
// off, and the page keeps that until the new one is in. Translations are switched on as it is asked, and only then,
// so hiding them while it works stands. An answer a newer one, a removal or another language overtook changes nothing.
- (void)translateWith:(SGRTranslator)translator again:(BOOL)again track:(NSString *)asked language:(NSString *)askedIn {
    if (![_track isEqual:asked] || ![SGLyricsGeminiLanguage() isEqual:askedIn]) return;
    SGRAutoTranslationSuppress(asked, askedIn); // An explicit manual choice owns this song for the session.
    [self translateWith:translator again:again track:asked language:askedIn automaticRevision:0];
}
- (void)translateWith:(SGRTranslator)translator again:(BOOL)again track:(NSString *)asked language:(NSString *)askedIn automaticRevision:(NSUInteger)automaticRevision {
    NSArray<SGKaraokeLine *> *lines = _lines;
    NSString *track = _track, *language = SGLyricsGeminiLanguage();
    if (![track isEqualToString:asked] || ![language isEqualToString:askedIn]) return;   // a menu from before the song or the language changed
    BOOL had = SGLyricsHasTranslations(lines);
    __weak SGRKaraokeView *origin = self;
    NSUInteger page = _translationPage;
    SGRTranslateLyrics(lines, track, language, automaticRevision,
    ^(NSArray *sent, NSString *song, NSString *to, SGRTranslated progress, SGRTranslated done) {
        translator(again ? withoutMade(sent) : sent, song, to, progress, done);
    }, ^{
        if (!automaticRevision && !SGFlag(SGRKeyLyricsTranslation, NO)) SGRSetLyricsTextShown(SGRLyricsTextTranslation, YES);
    }, ^(NSArray<NSString *> *translations, NSString *error) {
        SGRKaraokeView *view = origin;
        if (error && !automaticRevision && view && view->_translationPage == page && [view->_track isEqual:track]) {
            BOOL needsDownload = [error isEqualToString:@"retrine.translation.languagesMissing"];
            NSString *detail = needsDownload ? SGL(@"settings.translation.download.message", @"Download the song's language and your translation language in Settings > Apps > Translate > Languages, then try again.") : error;
            NSString *message = had ? [NSString stringWithFormat:@"%@\n\n%@", detail, SGL(@"settings.lyricstools.translation.kept", @"Lines that could not be translated keep their previous translation.")] : detail;
            NSString *title = needsDownload ? SGL(@"settings.translation.download.title", @"Language Not Downloaded") : (translations ? SGL(@"settings.translation.partial.title", @"Partly Translated") : SGL(@"settings.translation.none.title", @"No Translation"));
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                           message:message preferredStyle:UIAlertControllerStyleAlert];
            if (needsDownload) {
                [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
                UIAlertAction *open = [UIAlertAction actionWithTitle:SGL(@"settings.translation.download.open", @"Open Settings") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    [SGOnDeviceTranslation openTranslateSettings];
                }];
                [alert addAction:open];
                alert.preferredAction = open;
            } else {
                [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
            }
            view->_translationAlert = alert;
            [view presentPendingTranslationAlert];
        }
    });
}

// The translation made here for the song and language the menu was offered for deleted, and any job for it with it:
// in every lyrics view of that song the lines go back to what the lyrics came with.
- (void)removeTranslationOf:(NSString *)track language:(NSString *)language {
    if (!track.length || !language.length) return;
    SGRAutoTranslationSuppress(track, language);
    SGLyricsDeleteTranslationWithCompletion(track, language, ^(NSError *error) {
        if (error) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.lyricstools.menu.translation.remove", @"Remove Translation")
                message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        }
    });
    SGRForgetTranslationJob(track, language);
    SGRTranslationChanged(track, language, kTranslationRemoved);
}

// A translation of this song started, stopped, was saved or was removed, from this view or the other. Its lines are
// synced only for the language this view asks in; the menu follows either way.
- (void)translationDidChange:(NSNotification *)note {
    if (!_lines || _sample || ![note.object isEqual:_track]) return;
    NSString *language = SGLyricsGeminiLanguage();
    if (![note.userInfo[kTranslationLanguage] isEqual:language]) [self offerExtras];
    else if (note.userInfo[kTranslationRemoved]) {
        // Removal owns the live state immediately; disk completion must not clear a newer answer.
        for (SGKaraokeLine *line in _lines) {
            if (!line.translationMade) continue;
            line.translation = nil;
            line.translationMade = NO;
        }
        [self countTranslations];
        [self offerExtras];
        [self restyle];
    } else if (note.userInfo[kTranslationLines]) {
        [self loadSavedTranslationThen:^{
            [self countTranslations];
            [self restyle];
        }];
    } else [self offerExtras];
}

// A rule kept for the song's language sets the translation and pronunciation switches as the song comes in,
// once per song, so a pick made from the menu afterwards stands until the next one.
- (NSString *)songLanguage {
    return (_sample ? nil : SGLyricsTrackLanguage(_track)) ?: _detectedLanguage;
}

- (void)analyzeLanguage {
    NSUInteger request = ++_languageRequest;
    NSArray *lines = _lines;
    NSString *track = _track, *target = SGLyricsGeminiLanguage();
    _languageReady = NO;
    _foreign = YES; // Too little evidence counts as foreign; no automatic request starts before the answer.
    _detectedLanguage = nil;
    __block BOOL immediate = YES;
    __weak SGRKaraokeView *weakSelf = self;
    SGRAnalyzeLyricsLanguage(lines, target, ^(BOOL foreign, NSString *detected) {
        SGRKaraokeView *view = weakSelf;
        if (!view || request != view->_languageRequest || lines != view->_lines ||
            ![track isEqual:view->_track] || ![target isEqual:SGLyricsGeminiLanguage()]) return;
        view->_foreign = foreign;
        view->_detectedLanguage = detected;
        view->_languageReady = YES;
        if (!view->_sample) [view followLanguageRule];
        if (immediate) return;
        // First presentation waits for the same language/style the synchronous path used.
        // Already rendered lines remain in place; language work never clears them or resets scrolling.
        if (!view->_tops) [view rebuild];
        else [view restyle];
        [view offerExtras];
        [view askMeanings];
        [view queueAutomaticTranslation];
    });
    immediate = NO;
}

- (void)followLanguageRule {
    // Once per song for every lyrics view there is: the player's and the full screen page's each have one, and the
    // second opened must not undo a switch flipped by hand in the first.
    static NSString *ruled;
    // Only the view showing the song that plays: one left behind on another song must not mark that song applied.
    if (!_track || ![_track isEqualToString:SGKaraokePlayingTrack()] || [ruled isEqualToString:_track]) return;
    ruled = _track;
    NSString *track = _track;
    NSString *language = [self songLanguage];
    BOOL translation = NO, pronunciation = NO;
    if (!language || !SGLyricsLanguageRule(language, &translation, &pronunciation)) return;
    SGLog(@"karaoke: %@ is in %@, which shows %@translation and %@pronunciation", _track, language,
          translation ? @"" : @"no ", pronunciation ? @"" : @"no ");
    // Posted after this pass, so the restyle the switches ask for measures the lines this pass has timed.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![SGKaraokePlayingTrack() isEqualToString:track]) return;   // the song moved on meanwhile
        if (SGFlag(SGRKeyLyricsTranslation, NO) != translation) SGRSetLyricsTextShown(SGRLyricsTextTranslation, translation);
        if (SGFlag(SGRKeyLyricsPronunciation, NO) != pronunciation) SGRSetLyricsTextShown(SGRLyricsTextPronunciation, pronunciation);
    });
}

// What an AI service wrote for the song before, in the notation and the language asked now, laid back over its
// lines: a pronunciation where the source has none, a note where the line has one.
- (void)takeSavedAI {
    NSString *notation = [NSString stringWithFormat:@"%ld", (long)SGInt(SGKeyLyricsPronunciationNotation, 0)];
    NSString *language = SGLyricsGeminiLanguage();
    NSDictionary<NSString *, NSString *> *spoken = SGLyricsAIValues(@"pronunciation", _track, notation);
    NSDictionary<NSString *, NSString *> *notes = !SGFlag(SGKeyLyricsCulturalNotes, NO) ? nil
        : SGLyricsAIValues(@"notes", _track, language);
    for (SGKaraokeLine *line in _lines) {
        NSString *text = SGKaraokeLineText(line);
        if (!text.length) continue;
        // A source's own pronunciation stays; one an AI service wrote follows what is saved now, in the notation set
        // now, and goes with it when the saved answers are deleted.
        NSString *sound = SGKaraokeLineValue(spoken, line);
        if (line.pronunciation && !line.pronunciationMade) {
        } else if (sound.length) {
            SGKaraokeLine *made = SGLyricsPronunciation(nil, sound, line);
            if (made && ![SGKaraokeLineText(made) isEqualToString:SGKaraokeLineText(line.pronunciation)]) {
                line.pronunciation = made;
                line.pronunciationMade = YES;
            }
        } else if (line.pronunciationMade) {
            // Taken off once nothing for the song in the notation set covers the line any more: the saved answers
            // were deleted, or the notation changed.
            line.pronunciation = nil;
            line.pronunciationMade = NO;
        }
        NSString *note = SGKaraokeLineValue(notes, line);
        if (note.length && ![line.note isEqualToString:note]) {
            line.note = note;
        }
        if (!note.length && line.note) {
            line.note = nil;
        }
    }
    _hasSpoken = _hasNotes = NO;
    for (SGKaraokeLine *line in _lines) {
        _hasSpoken = _hasSpoken || line.pronunciation || line.backing.pronunciation;
        _hasNotes = _hasNotes || line.note.length;
    }
}

- (void)aiResultsChanged:(NSNotification *)note {
    if (_sample || !_lines || (note.object && ![note.object isEqual:_track])) return;
    [self takeSavedAI];   // Recount even when another view already mutated these same objects.
    [self restyle];
}

// Asks the service for the song's pronunciation or its notes, keeps the answer for the song, and shows it.
- (void)askAI:(SGLyricsAI)service notes:(BOOL)notes track:(NSString *)asked language:(NSString *)askedIn {
    if (![_track isEqualToString:asked] || ![SGLyricsGeminiLanguage() isEqualToString:askedIn]) return;
    NSArray<SGKaraokeLine *> *lines = _lines;
    NSString *track = _track, *language = SGLyricsGeminiLanguage();
    NSString *notation = [NSString stringWithFormat:@"%ld", (long)SGInt(SGKeyLyricsPronunciationNotation, 0)];
    if (!lines.count || _asking == lines) return;
    _asking = lines;
    [self offerExtras];
    // The service keeps what it was given for the song (AIServices.m); the lines read it back from there.
    void (^answered)(NSArray<NSString *> *, NSString *) = ^(NSArray<NSString *> *values, NSString *error) {
        if (self->_asking == lines) self->_asking = nil;
        NSString *currentNotation = [NSString stringWithFormat:@"%ld", (long)SGInt(SGKeyLyricsPronunciationNotation, 0)];
        BOOL sameContext = lines == self->_lines && [track isEqual:self->_track] &&
            [language isEqual:SGLyricsGeminiLanguage()] && (notes || [notation isEqual:currentNotation]);
        if (values.count == lines.count && sameContext) {
            [self takeSavedAI];
            [self restyle];
        }
        [self offerExtras];
        if (!sameContext || !error) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:notes ? SGL(@"settings.lyricstools.notes.failed", @"No Notes")
                                                                                     : SGL(@"settings.lyricstools.pronounce.failed", @"No Pronunciation")
                                                                       message:error preferredStyle:UIAlertControllerStyleAlert];
        SGPresentDark(alert);
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    };
    if (!notes && !SGFlag(SGRKeyLyricsPronunciation, NO)) SGRSetLyricsTextShown(SGRLyricsTextPronunciation, YES);
    if (notes) SGLyricsAINotes(service, track, lines, language, answered);
    else SGLyricsAIPronounce(service, track, lines, answered);
}

// Saved translations deleted, the target language changed, or Translate any song switched: sync and redraw.
- (void)translationsChanged {
    if (!_lines) return;
    if (!SGViewForegroundActive(self)) {
        _pendingTranslations = YES;
        _pendingRestyle = YES;
        return;
    }
    [self timeLines];
    [self restyle];
}

@end
