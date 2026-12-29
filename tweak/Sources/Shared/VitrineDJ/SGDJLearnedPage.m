// "What the DJ learned": what Retrine DJ thinks the listener likes, what that rests on, and what they told it.
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "SGDJLearning.h"
#import "SGDJTasteBackup.h"
#import "SGDJOrder.h"
#import "SGDJRequest.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/SGRowMenu.h"

@interface SGDJLearned : SGModPage
@end

static BOOL isArtist(NSString *subject) { return [subject hasPrefix:@"spotify:artist:"]; }

static NSString *traitName(NSString *trait) {
    NSDictionary<NSString *, NSString *> *names = @{
        @"calm": SGL(@"settings.dj.retrine.calm_songs", @"Calm songs"), @"energetic": SGL(@"settings.dj.retrine.energetic_songs", @"Energetic songs"),
        @"happy": SGL(@"settings.dj.retrine.happy_songs", @"Happy songs"), @"sad": SGL(@"settings.dj.retrine.sad_songs", @"Sad songs"),
        @"dark": SGL(@"settings.dj.retrine.dark_songs", @"Dark songs"), @"romantic": SGL(@"settings.dj.retrine.romantic_songs", @"Romantic songs"),
        @"slow": SGL(@"settings.dj.retrine.slow_songs", @"Slow songs"), @"medium": SGL(@"settings.dj.retrine.songs_at_a_medium_tempo", @"Songs at a medium tempo"),
        @"fast": SGL(@"settings.dj.retrine.fast_songs", @"Fast songs"), @"Latin": SGL(@"settings.dj.retrine.latin_songs", @"Latin songs"), @"Classical": SGL(@"settings.dj.retrine.classical_music", @"Classical music"),
    };
    return names[trait] ?: [SGL(@"settings.dj.retrine.genre_songs", @"{genre} songs") stringByReplacingOccurrencesOfString:@"{genre}" withString:trait];
}

// Of one of SGDJSong's `numbers`, nil for another trait.
static NSString *numberName(NSString *trait) {
    NSArray<NSString *> *parts = [trait componentsSeparatedByString:@":"];
    if (parts.count < 2) return nil;
    NSString *what = parts[0], *point = parts[1];
    NSString *(^with)(NSString *, NSString *, NSString *) = ^(NSString *text, NSString *mark, NSString *value) { return [text stringByReplacingOccurrencesOfString:mark withString:value]; };
    if ([what isEqualToString:@"year"]) return with(SGL(@"settings.dj.retrine.songs_from_around_year", @"Songs from around {year}"), @"{year}", point);
    if ([what isEqualToString:@"language"]) {
        if ([point isEqualToString:@"zxx"]) return SGL(@"settings.dj.retrine.songs_without_words", @"Songs without words");
        NSString *language = [[NSLocale localeWithLocaleIdentifier:SGLanguage()] localizedStringForLanguageCode:point];
        return with(SGL(@"settings.dj.retrine.song_language", @"Song language: {language}"), @"{language}", language ?: point);
    }
    if ([what isEqualToString:@"played"]) {
        NSArray<NSString *> *names = @[
            SGL(@"settings.dj.retrine.little_known_songs", @"Little-known songs"),
            SGL(@"settings.dj.retrine.fairly_well_known_songs", @"Fairly well-known songs"),
            SGL(@"settings.dj.retrine.very_well_known_songs", @"Very well-known songs"),
        ];
        return names[(NSUInteger)MIN(2, MAX(0, point.integerValue))];
    }
    double slow = SGDJBeatsAt(point.integerValue);
    NSString *(^beats)(double) = ^(double each) { return [NSString stringWithFormat:@"%.0f", each]; };
    return with(with(SGL(@"settings.dj.retrine.songs_at_about_bpm", @"Songs at about {slow} or {fast} beats per minute"), @"{slow}", beats(slow)), @"{fast}", beats(2 * slow));
}

static NSString *nameOf(NSString *subject, NSString *name) {
    if (SGDJIsTrait(subject)) return numberName([subject substringFromIndex:SGDJTraitPrefix.length]) ?: traitName([subject substringFromIndex:SGDJTraitPrefix.length]);
    if (![subject hasPrefix:@"kind:"]) return name.length ? name : subject;
    NSInteger kind = [subject substringFromIndex:5].integerValue;
    NSArray<NSString *> *names = @[SGL(@"settings.dj.retrine.your_daylist", @"Your daylist"), SGL(@"settings.dj.reason.known", @"Songs you know"), SGL(@"settings.dj.retrine.new_music", @"New music"),
                                   SGL(@"settings.dj.retrine.your_mixes", @"Your mixes"), SGL(@"settings.dj.reason.popular", @"Popular songs"), SGL(@"settings.dj.retrine.radios", @"Radios"),
                                   SGL(@"settings.dj.retrine.holiday_music", @"Holiday music"), SGL(@"settings.dj.retrine.the_best_of_the_year", @"The best of the year")];
    return kind >= 0 && kind < SGDJKinds ? names[(NSUInteger)kind] : subject;
}

static NSString *evidence(SGDJThought *thought) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if ([thought.subject hasPrefix:@"spotify:playlist:"]) [parts addObject:SGL(@"settings.pixie.category.playlist", @"Playlist")];
    if (thought.songs) [parts addObject:[NSString stringWithFormat:SGL(@"settings.dj.retrine.songs_played_lu_skipped_lu", @"Songs played: %lu, skipped: %lu"), (unsigned long)thought.songs, (unsigned long)thought.skipped]];
    if (thought.saved) [parts addObject:[NSString stringWithFormat:SGL(@"settings.dj.retrine.songs_liked_or_added_to_a_playlist_lu", @"Songs liked or added to a playlist: %lu"), (unsigned long)thought.saved]];
    return [parts componentsJoinedByString:@"\n"];
}

static NSString *titleOf(NSString *subject, SGDJWord word) {
    switch (word) {
        case SGDJWordMore: return SGL(@"settings.dj.retrine.more_often", @"More often");
        case SGDJWordLess: return isArtist(subject) ? SGL(@"settings.dj.retrine.leave_out", @"Leave out") : SGL(@"settings.dj.retrine.less_often", @"Less often");
        case SGDJWordWrong: return SGL(@"settings.dj.retrine.no_preference", @"No preference");
        case SGDJWordNone: return SGL(@"settings.dj.retrine.let_the_dj_decide", @"Let the DJ decide");
    }
    return @"";   // of a newer version
}

// `does`, unless another account signs in before the listener has chosen: it was not that one's taste they saw.
static void (^forThisAccount(void (^does)(void)))(void) {
    SGAccountScope *account = SGAccountScope.current;
    return ^{ if (account && account == SGAccountScope.current) does(); };
}

// A row whose tap opens `menu`: `value`, when there is one, before the up and down arrows of a pull-down.
static SGModRow *menuRow(NSString *title, NSString *subtitle, NSString *value, UIMenu *menu) {
    SGModRow *row = SGActionRow(title, subtitle, nil);
    row.cell = ^UITableViewCell *(UITableView *table) {
        UITableViewCell *cell = SGDequeueCell(table, @"djMenu");
        SGFillCell(cell, title, subtitle, nil, nil);
        UIButton *end = SGMenuButton(title, value ?: @"", NO, @[]);
        end.userInteractionEnabled = NO;   // the whole row opens the menu
        if (value) SGEndWithMenu(cell, end, value);
        else cell.accessoryView = end;
        SGRowMenu(cell, subtitle.length ? [NSString stringWithFormat:@"%@, %@", title, subtitle] : title, value, menu);
        return cell;
    };
    return row;
}

@implementation SGDJLearned

- (instancetype)init {
    if (!(self = [super initWithTitle:SGL(@"settings.dj.retrine.what_the_dj_learned", @"What the DJ learned") intro:nil sections:@[] footer:nil])) return nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
    [self accountChanged];
    return self;
}

- (void)accountChanged {
    SGDJLearningTurns();
    if (!SGDJTasteNow()) [self fill];
    __weak SGDJLearned *page = self;
    SGDJLearningBegin(^{ [page fill]; });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self fill];
}

- (void)fill {
    SGDJTaste *taste = SGDJTasteNow();   // nil until Spotify says who is signed in, which it does while the DJ is on
    NSMutableArray<SGModRow *> *likes = [NSMutableArray array], *skips = [NSMutableArray array], *told = [NSMutableArray array];
    __weak SGDJLearned *page = self;
    for (SGDJThought *thought in [taste thoughtsAt:NSDate.date.timeIntervalSince1970]) {
        SGModRow *row = menuRow(nameOf(thought.subject, thought.name), evidence(thought), nil, [self menuFor:thought.subject name:thought.name]);
        [thought.likes ? likes : skips addObject:row];
    }
    NSDictionary<NSString *, NSDictionary *> *words = SGDJTold();
    for (NSString *subject in [words keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"at"] compare:a[@"at"]]; }]) {
        NSString *name = words[subject][@"name"], *word = titleOf(subject, [words[subject][@"word"] integerValue]);
        [told addObject:menuRow(nameOf(subject, name), nil, word, [self menuFor:subject name:name])];
    }
    SGModRow *add = SGWithSymbol(SGActionRow(SGL(@"settings.dj.retrine.add_an_artist", @"Add an artist"), nil, ^{ [page askArtist]; }), @"plus");
    add.color = SGGreen();
    [told addObject:add];

    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithArray:@[
        SGNotedSection(nil, @[SGSwitchRow(SGL(@"settings.dj.retrine.learn_from_what_i_play", @"Learn from what I play"), nil, SGKeyVitrineDJLearns)],
                       SGL(@"settings.dj.retrine.learning_detail", @"The DJ learns from songs you finish, skip, like, hide or add to playlists, including their artists, genres, moods, tempos, years, languages and popularity. It also keeps a list of all songs you play, with when and how each one ended. This stays on your iPhone unless you choose a backup folder. Turning learning off keeps existing preferences.")),
    ]];
    if (taste) [sections addObject:SGNotedSection(SGL(@"settings.dj.retrine.what_you_told_the_dj", @"What you told the DJ"), told,
        SGL(@"settings.dj.retrine.your_choices_go_before_what_the_dj_learns_an_artist_you_leave_out_plays_only_when_you_ask_for_that_artist", @"Your choices go before what the DJ learns. An artist you leave out plays only when you ask for that artist."))];
    if (likes.count) [sections addObject:SGSection(SGL(@"settings.dj.retrine.you_seem_to_like", @"You seem to like"), likes)];
    if (skips.count) [sections addObject:SGSection(SGL(@"settings.dj.retrine.you_seem_to_like_less", @"You seem to like less"), skips)];
    if (likes.count || skips.count) {
        sections.lastObject.footer = SGL(@"settings.dj.retrine.tap_one_to_change_it", @"Tap one to change it.");
    } else {
        SGModRow *nothing = SGStatRow(taste ? SGL(@"settings.stats.empty", @"Nothing yet") : SGL(@"settings.dj.retrine.shown_while_retrine_dj_is_on", @"Shown while Retrine DJ is on"), nil);
        nothing.color = SGGrey();
        [sections addObject:SGSection(SGL(@"settings.dj.retrine.you_seem_to_like", @"You seem to like"), @[nothing])];
    }
    NSMutableArray<SGModRow *> *hidden = [NSMutableArray array];
    for (SGDJNote *note in taste.hiddenNotes) {
        // A line of an older version has no title.
        [hidden addObject:menuRow(note.title ?: note.artistName ?: SGL(@"settings.dj.retrine.unknown_song", @"Unknown song"), note.title ? note.artistName : nil, nil, [self menuForSong:note])];
    }
    if (hidden.count) [sections addObject:SGNotedSection(SGL(@"settings.dj.retrine.songs_the_dj_no_longer_picks", @"Songs the DJ no longer picks"), hidden,
        SGL(@"settings.dj.retrine.you_hid_these_songs_or_tapped_the_x_on_them_the_dj_still_plays_one_when_you_ask_for_the_song_or_its_album_tap_one_to_change_it", @"You hid these songs or tapped the X on them. The DJ still plays one when you ask for the song or its album. Tap one to change it."))];
    if (taste) {
        SGModRow *forget = SGWithSymbol(SGActionRow(SGL(@"settings.dj.retrine.forget_everything", @"Forget everything"), nil, ^{ [page askAll]; }), @"trash");
        forget.color = SGRed();
        [sections addObject:SGSection(nil, @[SGDJBackupRow(self, ^{ [page fill]; }), forget])];
    }
    [self updateIntro:nil sections:sections];
}

- (void)show:(UIAlertController *)alert {
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    NSIndexPath *row = self.tableView.indexPathForSelectedRow;
    alert.popoverPresentationController.sourceView = self.tableView;
    alert.popoverPresentationController.sourceRect = row ? [self.tableView rectForRowAtIndexPath:row] : self.tableView.bounds;
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

// What was picked, for VoiceOver: the row it was picked from can be gone.
- (void)done:(NSString *)name word:(NSString *)word {
    [self fill];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [NSString stringWithFormat:@"%@, %@", name, word]);
}

// For what the DJ thinks, and for what it was told. The account is the one whose taste the row showed.
- (UIMenu *)menuFor:(NSString *)subject name:(NSString *)name {
    NSString *shown = nameOf(subject, name);
    SGDJWord now = [SGDJTold()[subject][@"word"] integerValue];
    __weak SGDJLearned *page = self;
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    UIAction *(^add)(NSString *, void (^)(void)) = ^UIAction *(NSString *title, void (^does)(void)) {
        void (^chosen)(void) = forThisAccount(^{
            does();
            [page done:shown word:title];
        });
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *picked) { chosen(); }];
        [actions addObject:action];
        return action;
    };
    for (NSNumber *one in @[@(SGDJWordMore), @(SGDJWordLess), @(SGDJWordWrong), @(SGDJWordNone)]) {
        SGDJWord word = one.integerValue;
        UIAction *action = add(titleOf(subject, word), ^{ if (word != now) SGDJTell(subject, name, word); });
        action.state = word == now ? UIMenuElementStateOn : UIMenuElementStateOff;
    }
    if (!now) add(SGL(@"settings.dj.retrine.forget_this", @"Forget this"), ^{ SGDJForget(subject); }).attributes = UIMenuElementAttributesDestructive;
    return [UIMenu menuWithTitle:shown children:actions];
}

- (UIMenu *)menuForSong:(SGDJNote *)note {
    NSString *name = note.title ?: note.artistName ?: SGL(@"settings.dj.retrine.unknown_song", @"Unknown song"), *again = SGL(@"settings.dj.retrine.let_the_dj_pick_it_again", @"Let the DJ pick it again");
    __weak SGDJLearned *page = self;
    void (^back)(void) = forThisAccount(^{ SGDJTakeBack(note.song, ^{ [page done:name word:again]; }); });
    UIAction *action = [UIAction actionWithTitle:again image:nil identifier:nil handler:^(UIAction *picked) { back(); }];
    return [UIMenu menuWithTitle:name children:@[action]];
}

- (void)askAll {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.dj.retrine.forget_everything_confirm", @"Forget Everything?")
                                                                  message:SGL(@"settings.dj.retrine.this_deletes_what_the_dj_learned_and_what_you_told_it_this_cannot_be_undone", @"This deletes what the DJ learned and what you told it. This cannot be undone.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    void (^forget)(void) = forThisAccount(^{
        SGDJForgetAll();
        [self fill];
    });
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.dj.retrine.forget_everything.action", @"Forget Everything") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { forget(); }]];
    [self show:alert];
}

- (void)askArtist {
    SGAccountScope *account = SGAccountScope.current;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.dj.retrine.add_an_artist.alert_title", @"Add an Artist") message:nil preferredStyle:UIAlertControllerStyleAlert];
    __weak UIAlertController *shown = alert;
    for (NSNumber *one in @[@(SGDJWordMore), @(SGDJWordLess)]) {
        SGDJWord word = one.integerValue;
        UIAlertAction *action = [UIAlertAction actionWithTitle:titleOf(@"spotify:artist:", word) style:UIAlertActionStyleDefault handler:^(UIAlertAction *chosen) {
            if (account != SGAccountScope.current) return;
            [self find:[shown.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] word:word];
        }];
        action.enabled = NO;
        [alert addAction:action];
    }
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"settings.edit_info.field.artist", @"Artist");
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
        [field addAction:[UIAction actionWithHandler:^(UIAction *edited) {
            BOOL some = [shown.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
            for (UIAlertAction *action in shown.actions) if (action.style != UIAlertActionStyleCancel) action.enabled = some;
        }] forControlEvents:UIControlEventEditingChanged];
    }];
    [self show:alert];
}

// The artist shows with Spotify's name, so a wrong one is seen and can be changed.
- (void)find:(NSString *)words word:(SGDJWord)word {
    SGSpotifySearch(@"artist", words, SGDJArtistFeedback(word, ^(BOOL answered, SGDJFound *artist) {
        if (!answered) SGPresentInformation(self, SGL(@"settings.dj.retrine.no_answer", @"Spotify Did Not Answer"), SGL(@"settings.dj.retrine.check_connection", @"Check your connection, then try again."));
        else if (!artist) SGPresentInformation(self, [SGL(@"settings.dj.retrine.no_artist", @"No Artist Called “%@”") stringByReplacingOccurrencesOfString:@"%@" withString:words], nil);
        else [self done:artist.name word:titleOf(artist.uri, word)];
    }));
}
@end

UIViewController *SGDJLearnedPage(void) { return [SGDJLearned new]; }
