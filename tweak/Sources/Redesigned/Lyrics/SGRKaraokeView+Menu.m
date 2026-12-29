#import "SGRKaraokeViewPrivate.h"
#import "LyricsText.h"
#import "SongLanguage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/LyricsPiP/LyricsPiP.h"
#import "Shared/LyricsSources/LyricsSources.h"

// The lines' text for a translator, "" for a line with no words or a translation already.
static NSArray<NSString *> *textsOf(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<NSString *> *texts = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) [texts addObject:SGRLyricsHasWords(line) && !line.translation.length ? SGKaraokeLineText(line) ?: @"" : @""];
    return texts;
}

@implementation SGRKaraokeView (Menu)

// The button shows only for a song with a pronunciation or a translation to show, and its menu only
// what the song has: a switch for each, reading what tapping it will do.
- (void)offerExtras {
    if (!SGViewForegroundActive(self)) {
        _pendingExtras = YES;
        return;
    }
    _pendingExtras = NO;
    NSString *language = SGLyricsGeminiLanguage();
    BOOL gemini = SGGeminiKeySet(), onDevice = SGFlag(SGKeyLyricsTranslateOnDevice, YES) && SGOnDeviceTranslation.translationAvailable;
    BOOL intelligence = SGFlag(SGKeyLyricsAppleIntelligence, YES) && [SGOnDeviceTranslation appleIntelligenceAvailable:language];
    // A translator is offered only for a song in another language than the one it would translate into.
    BOOL deepl = SGDeepLKeySet(), google = SGFlag(SGKeyLyricsGoogleTranslate, NO), openai = SGOpenAIKeySet();
    BOOL bing = SGFlag(SGKeyLyricsBingTranslate, NO), claude = SGClaudeKeySet();
    BOOL anyTranslator = gemini || onDevice || intelligence || deepl || google || bing || openai || claude;
    BOOL translatable = SGRLyricsShouldTranslate(_foreign) && _untranslated && anyTranslator;
    // Sync and Search LRCLIB are there for every song with lines, so the button is too; its glyph says
    // translate only while it has a pronunciation or a translation to offer.
    BOOL pipOffered = SGRedesignedUI() && SGLyricsPiPEnabled() && !_sample;
    BOOL offered = (_lines || pipOffered) && !_sample && _track.length &&
        SGRPlayerElement(SGRKeyLyricsOptionsStyle) != SGRPlayerElementHidden;
    BOOL languages = _hasSpoken || _hasTranslation || translatable;
    if (!offered) {
        _extrasBox.hidden = YES;
        [self refreshTranslationStatus];
        [self setNeedsLayout];
        return;
    }
    if (!_extras) {
        // The Kit's glass, as the mic across from it has (setExtrasHidden:), which turns solid under Reduce
        // Transparency, with a plain button over it.
        _extrasBox = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kExtrasSide, kExtrasSide)];
        _extrasBox.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.image = [UIImage systemImageNamed:SGTranslateSymbol()];
        config.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:kExtrasGlyph weight:UIImageSymbolWeightSemibold];
        config.baseForegroundColor = UIColor.whiteColor;
        _extras = [UIButton buttonWithConfiguration:config primaryAction:nil];
        _extras.frame = _extrasBox.bounds;
        _extras.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _extras.showsMenuAsPrimaryAction = YES;
        _extras.preferredMenuElementOrder = UIContextMenuConfigurationElementOrderFixed;
        _extras.accessibilityLabel = SGL(@"settings.lyricstools.menu.label", @"Lyrics options");
        [_extrasBox addSubview:_extras];
        [self addSubview:_extrasBox];
        self.extrasHidden = _extrasHidden;
    }
    // While a translation is worked out the glyph turns into a spinner, and the menu has nothing to ask a second time.
    BOOL translating = SGRTranslationJobRunning(_track, language) || (_asking && _asking == _lines);
    UIButtonConfiguration *config = _extras.configuration;
    NSString *glyph = languages ? SGTranslateSymbol() : @"ellipsis";
    if (config.showsActivityIndicator != translating || ![_extrasGlyph isEqualToString:glyph]) {
        config.showsActivityIndicator = translating;
        config.image = [UIImage systemImageNamed:glyph];
        _extrasGlyph = glyph;
        _extras.configuration = config;
        _extras.accessibilityValue = translating ? SGL(@"settings.lyricstools.menu.translating", @"Translating") : nil;
    }
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    if (pipOffered) {
        BOOL close = SGLyricsPiPActive() || SGLyricsPiPStarting();
        __weak SGRKaraokeView *weakSelf = self;
        [items addObject:[UIAction actionWithTitle:close ? SGL(@"settings.lyrics.pip.close", @"Close Picture in Picture")
                                                        : SGL(@"settings.lyrics.pip.show", @"Show in Picture in Picture")
            image:[UIImage systemImageNamed:close ? @"pip.exit" : @"pip.enter"] identifier:nil
            handler:^(UIAction *action) { SGLyricsPiPToggle(weakSelf); }]];
    }
    // With readings enabled the style already shows the provider's pronunciation in that slot.
    if (_hasSpoken && !SGFlag(SGKeyLyricsRomanised, NO)) {
        BOOL on = SGFlag(SGRKeyLyricsPronunciation, NO);
        [items addObject:[UIAction actionWithTitle:on ? SGL(@"settings.lyricstools.menu.pronunciation.hide", @"Hide Pronunciation")
                                                      : SGL(@"settings.lyricstools.menu.pronunciation.show", @"Show Pronunciation")
                                             image:[UIImage systemImageNamed:@"character.phonetic"] identifier:nil
                                           handler:^(UIAction *action) { SGRSetLyricsTextShown(SGRLyricsTextPronunciation, !on); }]];
    }
    // A switch of what shows, for every song; Remove Translation below is what takes this song's away.
    if (_hasTranslation || (SGRAutoTranslationEnabled() && SGRLyricsShouldTranslate(_foreign))) {
        BOOL on = SGFlag(SGRKeyLyricsTranslation, NO);
        UIAction *shown = [UIAction actionWithTitle:on ? SGL(@"settings.lyricstools.menu.translation.hide", @"Hide Translation")
                                                       : SGL(@"settings.lyricstools.menu.translation.show", @"Show Translation")
                                              image:[UIImage systemImageNamed:@"character.bubble"] identifier:nil
                                            handler:^(UIAction *action) { SGRSetLyricsTextShown(SGRLyricsTextTranslation, !on); }];
        shown.subtitle = SGL(@"settings.lyricstools.menu.translation.scope", @"For all songs");
        [items addObject:shown];
    }
    // Also for a song a source translated in part, as Musixmatch's community often has: the rest is filled in.
    // Said in each item: whether the song's words stay on the phone. Once a translation was made here, the same
    // items go under Translate Again, which replaces it with another service's.
    // Each item keeps the song and language it was offered for: a menu left open while the song changes acts on
    // that song or not at all.
    BOOL again = _madeTranslation;
    NSString *menuTrack = _track;
    if (!translating && (again ? anyTranslator : translatable)) {
        __weak SGRKaraokeView *weakSelf = self;
        NSMutableArray<UIMenuElement *> *translators = [NSMutableArray array];
        void (^offer)(NSString *, NSString *, NSString *, SGRTranslator) = ^(NSString *title, NSString *glyph, NSString *subtitle, SGRTranslator translator) {
            UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:glyph] identifier:nil
                                                 handler:^(UIAction *action) { [weakSelf translateWith:translator again:again track:menuTrack language:language]; }];
            action.subtitle = subtitle;
            [translators addObject:action];
        };
        if (onDevice) {
            offer(SGL(@"settings.translation.ondevice.title", @"Translate on iPhone"), SGTranslateSymbol(), SGL(@"settings.lyricstools.menu.ondevice.subtitle", @"Apple's Translate, on this iPhone"),
                  ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
                [SGOnDeviceTranslation translate:textsOf(lines) to:to from:weakSelf done:done];
            });
        }
        if (intelligence) {
            // symbol: Apple Intelligence translates from iOS 26 on
            offer(SGL(@"settings.lyricstools.menu.intelligence", @"Translate with Apple Intelligence"), @"apple.intelligence", SGL(@"settings.lyrics.auto_translation.intelligence.note", @"On this iPhone"),
                  ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
                [SGOnDeviceTranslation translateWithAppleIntelligence:textsOf(lines) to:to song:SGLyricsSongName(track) progress:^(NSArray<NSString *> *soFar) { progress(soFar, nil); } done:done];
            });
        }
        if (gemini) offer(SGL(@"settings.lyricstools.menu.gemini", @"Translate with Gemini"), @"sparkles", SGL(@"settings.lyricstools.menu.gemini.subtitle", @"Sends the lyrics to Google"), ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
            SGLyricsTranslateWithGemini(track, lines, to, done);
        });
        if (deepl) offer(SGL(@"settings.lyricstools.menu.deepl", @"Translate with DeepL"), @"character.book.closed",
                         SGL(@"settings.lyricstools.menu.deepl.subtitle", @"Sends the lyrics to DeepL"),
                         ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
            SGLyricsTranslateWithDeepL(track, lines, to, done);
        });
        if (google) offer(SGL(@"settings.lyricstools.menu.google", @"Translate with Google"), @"globe",
                          SGL(@"settings.lyricstools.menu.google.subtitle", @"Sends the lyrics to Google Translate"),
                          ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
            SGLyricsTranslateWithGoogle(track, lines, to, done);
        });
        if (bing) offer(SGL(@"settings.lyricstools.menu.bing", @"Translate with Bing"), @"globe.americas",
                        SGL(@"settings.lyricstools.menu.bing.subtitle", @"Sends the lyrics to Bing Translator"),
                        ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
            SGLyricsTranslateWithBing(track, lines, to, done);
        });
        if (claude) offer(SGL(@"settings.lyricstools.menu.claude", @"Translate with Claude"), @"sparkle",
                          SGL(@"settings.lyricstools.menu.claude.subtitle", @"Sends the lyrics to Anthropic"),
                          ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
            SGLyricsTranslateWithClaude(track, lines, to, done);
        });
        if (openai) offer(SGL(@"settings.lyricstools.menu.openai", @"Translate with your AI service"), @"cpu",
                          [NSString stringWithFormat:@"%@ · %@", SGL(@"settings.translation.ai.openai.title", @"OpenAI-compatible"),
                           SGL(@"settings.lyricstools.menu.openai.subtitle", @"Sends the lyrics to the service you set")],
                          ^(NSArray<SGKaraokeLine *> *lines, NSString *track, NSString *to, SGRTranslated progress, SGRTranslated done) {
            SGLyricsTranslateWithOpenAI(track, lines, to, done);
        });
        if (again) {
            UIMenu *menu = [UIMenu menuWithTitle:SGL(@"settings.lyricstools.menu.retranslate", @"Translate Again")
                                           image:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath"] identifier:nil options:0 children:translators];
            menu.subtitle = SGL(@"settings.lyricstools.menu.retranslate.subtitle", @"Replaces the translation made here");
            [items addObject:menu];
        } else [items addObjectsFromArray:translators];
    }
    // Also while a translation is worked out, which it stops.
    if (_madeTranslation) {
        __weak SGRKaraokeView *weakSelf = self;
        UIAction *remove = [UIAction actionWithTitle:SGL(@"settings.lyricstools.menu.translation.remove", @"Remove Translation")
                                               image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                             handler:^(UIAction *action) {
            SGAskToErase(SGL(@"settings.lyricstools.menu.translation.remove.confirm.title", @"Remove This Translation?"),
                         SGL(@"settings.lyricstools.menu.translation.remove.confirm.message", @"The song is translated again the next time you ask."),
                         SGL(@"common.remove", @"Remove"),
                         ^{ [weakSelf removeTranslationOf:menuTrack language:language]; });
        }];
        remove.attributes = UIMenuElementAttributesDestructive;
        remove.subtitle = SGL(@"settings.lyricstools.menu.translation.remove.subtitle", @"This song only");
        [items addObject:remove];
    }
    // An AI service the user set up writes how each line sounds, or explains the lines a listener would miss.
    NSArray<NSNumber *> *services = SGLyricsAIAvailable();
    BOOL asking = _asking && _asking == _lines;
    if (services.count && !asking) {
        __weak SGRKaraokeView *weakSelf = self;
        NSMutableArray<UIMenuElement *> *pronounce = [NSMutableArray array], *explain = [NSMutableArray array];
        for (NSNumber *service in services) {
            SGLyricsAI ai = service.integerValue;
            NSString *name = SGLyricsAIName(ai);
            [pronounce addObject:[UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
                [weakSelf askAI:ai notes:NO track:menuTrack language:language];
            }]];
            [explain addObject:[UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
                [weakSelf askAI:ai notes:YES track:menuTrack language:language];
            }]];
        }
        UIMenu *spoken = [UIMenu menuWithTitle:SGL(@"settings.lyricstools.menu.pronounce", @"Write Pronunciation") image:[UIImage systemImageNamed:@"waveform"]
                                    identifier:nil options:0 children:pronounce];
        spoken.subtitle = [NSString stringWithFormat:SGL(@"settings.lyricstools.menu.pronounce.subtitle", @"Sends the lyrics to %@"),
                           services.count == 1 ? SGLyricsAIName(services.firstObject.integerValue) : SGL(@"settings.lyricstools.menu.ai.service", @"the service you pick")];
        [items addObject:spoken];
        if (SGFlag(SGKeyLyricsCulturalNotes, NO)) {
            if (_hasNotes) {
                [items addObject:[UIAction actionWithTitle:SGL(@"settings.lyricstools.menu.notes.hide", @"Hide Cultural Notes") image:[UIImage systemImageNamed:@"text.bubble"]
                                                identifier:nil handler:^(UIAction *action) {
                    SGSetEnabled(SGKeyLyricsCulturalNotes, NO);
                    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsTranslationsDidChangeNotification object:nil];
                }]];
            } else {
                UIMenu *notes = [UIMenu menuWithTitle:SGL(@"settings.lyricstools.menu.notes", @"Explain References") image:[UIImage systemImageNamed:@"text.bubble"]
                                           identifier:nil options:0 children:explain];
                notes.subtitle = SGL(@"settings.lyricstools.menu.notes.subtitle", @"Notes under the lines that need them");
                [items addObject:notes];
            }
        }
    }
    // The song's own tools, under the languages: its timing, and which lyrics it gets. Asked as the menu opens, so
    // the heading names the timing and the source as they are then, which settle after the lines come in.
    NSString *track = _track;
    __weak SGRKaraokeView *weakSelf = self;
    UIDeferredMenuElement *tools = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        completion(@[[SGRKaraokeView songToolsFor:track view:weakSelf]]);
    }];
    UIMenu *songLanguage = SGRSongLanguageMenu(track, _detectedLanguage, nil);
    NSMutableArray<UIMenuElement *> *groups = [NSMutableArray array];
    if (items.count) [groups addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:items]];
    [groups addObject:songLanguage];
    [groups addObject:tools];
    _extras.menu = [UIMenu menuWithChildren:groups];
    _extrasBox.hidden = _lines && !_languageReady && translatable && !SGHidden(SGKeyLyricsTranslateEverySong);
    [self refreshTranslationStatus];
    [self setNeedsLayout];
}

// Timing and source belong to the displayed sheet; adjustments belong to the song.
+ (UIMenu *)songToolsFor:(NSString *)track view:(SGRKaraokeView *)view {
    UIAction *sync = [UIAction actionWithTitle:SGL(@"settings.lyricstools.panel", @"Lyrics source & sync") image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil
                                       handler:^(UIAction *action) { SGRShowLyricsSync(track); }];
    sync.subtitle = SGRLyricsSyncSummary(track);
    NSMutableArray<UIMenuElement *> *children = [NSMutableArray array];
    // Only the lines this view shows for the same song say anything about timing.
    NSArray<SGKaraokeLine *> *lines = view && [view->_track isEqual:track] ? view->_lines : nil;
    NSString *heading = @"";
    if (lines.count) {
        SGKaraokeTiming timing = SGKaraokeLinesTiming(lines);
        BOOL estimates = SGFlag(SGKeyLyricsSimulateWords, NO);
        NSString *kind = timing == SGKaraokeTimingWords ? SGL(@"settings.lyricstools.menu.timing.words", @"Synced word by word")
            : timing == SGKaraokeTimingLine ? (estimates ? SGL(@"settings.lyricstools.menu.timing.estimated", @"Synced by line, words estimated")
                                                         : SGL(@"settings.lyricstools.menu.timing.line", @"Synced by line"))
            : SGL(@"settings.lyricstools.menu.timing.plain", @"Not synced");
        NSString *source = SGLyricsCreditFor(track);
        heading = source.length ? [NSString stringWithFormat:SGL(@"settings.lyricstools.menu.timing.source", @"%@ · from %@"), kind, source] : kind;
        if (timing == SGKaraokeTimingLine) {
            UIAction *estimate = [UIAction actionWithTitle:SGL(@"settings.lyricstools.menu.simulate_words", @"Simulate Word Timing")
                                                     image:[UIImage systemImageNamed:@"wand.and.rays"] identifier:nil handler:^(UIAction *action) {
                SGSetEnabled(SGKeyLyricsSimulateWords, !estimates);
                [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsWordTimingDidChangeNotification object:nil];
            }];
            estimate.state = estimates ? UIMenuElementStateOn : UIMenuElementStateOff;
            estimate.subtitle = SGL(@"settings.lyricstools.menu.simulate_words.scope", @"For all songs");
            [children addObject:estimate];
        }
    }
    [children addObject:sync];
    return [UIMenu menuWithTitle:heading image:nil identifier:nil options:UIMenuOptionsDisplayInline children:children];
}

// The Lyrics page's switch or the menu's: the lines are measured again and crossfaded, the estimated words swept or not.
- (void)wordTimingChanged {
    BOOL sweeps = SGFlag(SGKeyLyricsSimulateWords, NO);
    if (sweeps == _sweepsEstimates) return;
    _sweepsEstimates = sweeps;
    [self restyle];
}

@end
