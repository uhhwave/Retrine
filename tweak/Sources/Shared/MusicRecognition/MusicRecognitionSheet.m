#import "MusicRecognitionSheet.h"
#import "MusicResults.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGSongCovers.h"
#import "Shared/LyricsSources/LyricsSources.h"

static UILabel *label(NSString *text, UIFontTextStyle style) {
    UILabel *value = [UILabel new];
    value.text = text;
    value.font = [UIFont preferredFontForTextStyle:style];
    value.adjustsFontForContentSizeCategory = YES;
    value.numberOfLines = 0;
    value.textAlignment = NSTextAlignmentCenter;
    return value;
}

static UIStackView *stack(NSArray *views, CGFloat spacing) {
    UIStackView *layout = [[UIStackView alloc] initWithArrangedSubviews:views];
    layout.axis = UILayoutConstraintAxisVertical;
    layout.spacing = spacing;
    return layout;
}

static UIView *rings(void) {
    UIView *host = [UIView new];
    [host.heightAnchor constraintEqualToConstant:136].active = YES;
    for (NSInteger index = 0; index < 3; index++) {
        UIView *circle = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
        CGFloat size = 128 - index * 32;
        circle.translatesAutoresizingMaskIntoConstraints = NO;
        circle.layer.cornerRadius = size / 2;
        circle.clipsToBounds = YES;
        circle.backgroundColor = [UIColor.systemMintColor colorWithAlphaComponent:0.08 + index * 0.08];
        [host addSubview:circle];
        [NSLayoutConstraint activateConstraints:@[
            [circle.heightAnchor constraintEqualToConstant:size], [circle.widthAnchor constraintEqualToConstant:size],
            [circle.centerXAnchor constraintEqualToAnchor:host.centerXAnchor], [circle.centerYAnchor constraintEqualToAnchor:host.centerYAnchor]
        ]];
    }
    UIImageView *wave = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"waveform" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightSemibold]]];
    wave.tintColor = UIColor.whiteColor;
    wave.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:wave];
    [wave.centerXAnchor constraintEqualToAnchor:host.centerXAnchor].active = YES;
    [wave.centerYAnchor constraintEqualToAnchor:host.centerYAnchor].active = YES;
    return host;
}

@interface SGMusicRecognitionSheet () <UITableViewDataSource>
@end
@implementation SGMusicRecognitionSheet {
    SGRecognitionSession *_session;
    UIScrollView *_scroll;
    UIStackView *_content, *_lyrics;
    UIView *_rings;
    SGMusicMatch *_song;
    BOOL _resolved, _wantsLyrics;
    SGMusicClock *_clock;
    NSTimer *_timer;
    BOOL _visible, _appActive;
    UITableView *_lines;
    SGLyricsResult *_result;
    NSInteger _active;
}

- (UIButton *)button:(NSString *)text action:(SEL)action primary:(BOOL)primary {
    UIButtonConfiguration *config = primary ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.grayButtonConfiguration;
    config.title = text;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseForegroundColor = primary ? UIColor.blackColor : UIColor.whiteColor;
    if (primary) config.baseBackgroundColor = UIColor.systemMintColor;
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.accessibilityLabel = text;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:46].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.04 alpha:0.64];
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    glass.frame = self.view.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:glass];
    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scroll];
    _content = stack(@[], 12);
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_content];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *layout = _scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [_scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [_scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_content.leadingAnchor constraintEqualToAnchor:layout.leadingAnchor constant:20],
        [_content.trailingAnchor constraintEqualToAnchor:layout.trailingAnchor constant:-20],
        [_content.topAnchor constraintEqualToAnchor:layout.topAnchor constant:22],
        [_content.bottomAnchor constraintEqualToAnchor:layout.bottomAnchor constant:-16],
        [_content.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-40]
    ]];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(activityChanged:) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(activityChanged:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(activityChanged:) name:UIApplicationDidBecomeActiveNotification object:nil];
    _appActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    _session = [SGRecognitionSession new];
    __weak SGMusicRecognitionSheet *weak = self;
    _session.changed = ^(SGMusicState state, SGMusicMatch *song) { [weak show:state song:song]; };
    _session.meter = ^(CGFloat amplitude) { [weak pulse:amplitude]; };
    [self show:SGMusicReady song:nil];
}
- (void)pulse:(CGFloat)level {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    NSInteger index = 0;
    for (UIView *ring in _rings.subviews) {
        if (![ring isKindOfClass:UIVisualEffectView.class]) continue;
        CGFloat scale = 1 - (1 - sqrt(level)) * (0.24 - index++ * 0.06);
        [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
            animations:^{ ring.transform = CGAffineTransformMakeScale(scale, scale); } completion:nil];
    }
}
- (void)identify {
    if ((!self.viewIfLoaded.window && !self.presentingViewController) || self.isBeingDismissed ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    [self loadViewIfNeeded];
    SGMusicEngine engine = SGInt(SGKeyMusicEngine, SGMusicAutomatic);
    [_session start:SGMusicCapture() engine:engine authorizedAudD:engine != SGMusicShazam && SGMusicToken().length > 0];
}
- (void)stopTimer {
    [_timer invalidate];
    _timer = nil;
}
- (BOOL)hasTimedLyrics {
    return _result.synced && _result.texts.count == _result.starts.count;
}
- (void)updateTimer {
    if (!_visible || !_appActive || _clock.paused || ![self hasTimedLyrics]) {
        [self stopTimer];
        return;
    }
    if (_timer) return;
    __weak SGMusicRecognitionSheet *weak = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        [weak tick];
    }];
    [self tick];
}
- (void)activityChanged:(NSNotification *)note {
    _appActive = [note.name isEqual:UIApplicationDidBecomeActiveNotification];
    [self updateTimer];
}
- (void)stop {
    _visible = NO;
    [self stopTimer];
    [_session cancel];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stop];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _visible = YES;
    if (_session.state == SGMusicReady) [self show:SGMusicReady song:nil];
    else [self updateTimer];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_timer invalidate];
    [_session cancel];
}
- (void)close { [self stop]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }
- (void)navigate:(NSURL *)url {
    [self stop];
    [self dismissViewControllerAnimated:YES completion:^{ SGOpenSpotifyURI(url); }];
}
- (void)search { [self navigate:SGMusicSearchURI(_song)]; }
- (void)openSong {
    if (_song.trackURI) [self navigate:[NSURL URLWithString:_song.trackURI]];
    else [self search];
}
- (void)settings {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
}
- (void)show:(SGMusicState)state song:(SGMusicMatch *)song {
    [self stopTimer];
    _song = song;
    _clock = nil;
    _lyrics = nil;
    _result = nil;
    _lines = nil;
    _resolved = NO;
    _wantsLyrics = NO;
    _scroll.contentOffset = CGPointZero;
    for (UIView *view in _content.arrangedSubviews) [view removeFromSuperview];
    _rings = nil;
    NSString *title = SGL(@"settings.tabbar.preset.music_recognition", @"Music Recognition");
    BOOL busy = state == SGMusicListening || state == SGMusicMatching || state == SGMusicPreparing;
    switch (state) {
        case SGMusicListening: title = SGL(@"settings.headgestures.try.listening", @"Listening…"); break;
        case SGMusicMatching: title = SGL(@"recognition.matching", @"Identifying the song…"); break;
        case SGMusicDenied: title = SGL(@"recognition.denied", @"Allow microphone access in Settings to identify songs."); break;
        case SGMusicOffline: title = SGL(@"recognition.offline", @"You’re offline. Connect to the internet and try again."); break;
        case SGMusicUnavailable: title = SGL(@"recognition.unavailable", @"Service unavailable. Add or check your AudD key in Music Recognition settings, or search in Spotify."); break;
        case SGMusicMiss: title = SGL(@"recognition.miss", @"No match. Move closer to the music and try again."); break;
        case SGMusicError: title = SGL(@"recognition.error", @"Couldn’t identify the song. Please try again."); break;
        default: break;
    }
    if (busy || state == SGMusicReady) {
        _rings = rings();
        [_content addArrangedSubview:_rings];
    }
    if (song) {
        [self showSong:song];
    } else {
        [_content addArrangedSubview:label(title, UIFontTextStyleTitle2)];
        if (state == SGMusicDenied) [_content addArrangedSubview:[self button:SGL(@"settings.translation.download.open", @"Open Settings")
            action:@selector(settings) primary:YES]];
        if (!busy) [_content addArrangedSubview:[self button:state == SGMusicReady ? SGL(@"recognition.now", @"Identify Song Now") :
            SGL(@"settings.lyrics.retry", @"Retry") action:@selector(identify) primary:state != SGMusicDenied]];
    }
    if (!busy) [_content addArrangedSubview:[self button:SGL(@"recognition.search", @"Search in Spotify") action:@selector(search) primary:NO]];
    if (song) [_content addArrangedSubview:[self button:SGL(@"recognition.again", @"Listen Again") action:@selector(identify) primary:NO]];
    [_content addArrangedSubview:[self button:busy ? SGL(@"common.cancel", @"Cancel") : SGL(@"common.close", @"Close") action:@selector(close) primary:NO]];
    if (self.view.window) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, song.title ?: title);
}

- (void)showSong:(SGMusicMatch *)song {
    NSUInteger generation = _session.generation;
    _clock = [[SGMusicClock alloc] initWithMatch:song];
    UIImageView *cover = [[UIImageView alloc] initWithImage:SGNoSongCover()];
    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = 12;
    [cover.widthAnchor constraintEqualToConstant:64].active = YES;
    [cover.heightAnchor constraintEqualToAnchor:cover.widthAnchor].active = YES;
    NSString *credit = song.album.length ? [NSString stringWithFormat:@"%@ · %@", song.artist, song.album] : song.artist;
    UIStackView *metadata = stack(@[label(song.title, UIFontTextStyleTitle2), label(credit, UIFontTextStyleSubheadline)], 4);
    UIStackView *card = stack(@[cover, metadata], 14);
    card.axis = UILayoutConstraintAxisHorizontal;
    card.alignment = UIStackViewAlignmentCenter;
    [_content addArrangedSubview:card];
    _lyrics = stack(@[], 8);
    [_content addArrangedSubview:_lyrics];
    [_content addArrangedSubview:[self button:SGL(@"recognition.open", @"Open in Spotify") action:@selector(openSong) primary:YES]];
    if (SGEnabled(SGKeyMusicLyrics)) [self loadLyrics];
    else [_lyrics addArrangedSubview:[self button:SGL(@"settings.main.lyrics.title", @"Lyrics") action:@selector(loadLyrics) primary:NO]];
    SGMusicRemember(NSUserDefaults.standardUserDefaults, song);
    __weak SGMusicRecognitionSheet *weak = self;
    if ([song.artworkURL.scheme isEqual:@"https"]) SGSongCover(song.artworkURL, ^(UIImage *image) {
        SGMusicRecognitionSheet *sheet = weak;
        if (sheet && sheet->_session.generation == generation) cover.image = image;
    });
    SGMusicResolve(song, ^(NSString *uri) {
        SGMusicRecognitionSheet *sheet = weak;
        if (!sheet || sheet->_session.generation != generation) return;
        if (uri && !song.trackURI) {
            song.trackURI = uri;
            SGMusicRemember(NSUserDefaults.standardUserDefaults, song);
        }
        sheet->_resolved = YES;
        if (sheet->_wantsLyrics) [sheet loadLyrics];
    });
}

- (void)loadLyrics {
    if (!_wantsLyrics) [self.sheetPresentationController animateChanges:^{ self.sheetPresentationController.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge; }];
    _wantsLyrics = YES;
    for (UIView *view in _lyrics.arrangedSubviews) [view removeFromSuperview];
    UILabel *status = label(SGL(@"settings.locallyrics.viewer.loading", @"Loading lyrics…"), UIFontTextStyleSubheadline);
    [_lyrics addArrangedSubview:status];
    if (!_resolved) return;
    NSUInteger generation = _session.generation;
    __weak SGMusicRecognitionSheet *weak = self;
    SGMusicLyrics(_song, ^(SGLyricsResult *result, BOOL offline) {
        SGMusicRecognitionSheet *sheet = weak;
        if (!sheet || sheet->_session.generation != generation) return;
        if (!result.texts.count) {
            status.text = offline ? SGL(@"recognition.offline", @"You’re offline. Connect to the internet and try again.") :
                SGL(@"settings.lyrics.pip.no_lyrics", @"No lyrics available");
            if (offline) [sheet->_lyrics addArrangedSubview:[sheet button:SGL(@"settings.lyrics.retry", @"Retry") action:@selector(loadLyrics) primary:NO]];
            return;
        }
        [status removeFromSuperview];
        [sheet displayLyrics:result];
    });
}
- (void)displayLyrics:(SGLyricsResult *)result {
    _result = result;
    _active = -1;
    _lines = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _lines.backgroundColor = [UIColor colorWithWhite:0 alpha:0.18];
    _lines.layer.cornerRadius = 18;
    _lines.dataSource = self;
    _lines.separatorStyle = UITableViewCellSeparatorStyleNone;
    _lines.allowsSelection = NO;
    _lines.rowHeight = UITableViewAutomaticDimension;
    [_lines.heightAnchor constraintEqualToConstant:246].active = YES;
    [_lyrics addArrangedSubview:_lines];
    if (result.provider.length) [_lyrics addArrangedSubview:label(result.provider, UIFontTextStyleCaption1)];
    if (![self hasTimedLyrics]) return;
    UIButton *pause = [self button:SGL(@"settings.player.landscape.pause", @"Pause") action:@selector(toggle:) primary:NO];
    UIStackView *controls = stack(@[[self button:@"−0.5 s" action:@selector(earlier) primary:NO], pause,
                                    [self button:@"+0.5 s" action:@selector(later) primary:NO]], 6);
    controls.axis = UILayoutConstraintAxisHorizontal;
    controls.distribution = UIStackViewDistributionFillEqually;
    [_lyrics addArrangedSubview:controls];
    [self updateTimer];
}
- (void)toggle:(UIButton *)button {
    [_clock toggleAt:CACurrentMediaTime()];
    [self updateTimer];
    UIButtonConfiguration *config = button.configuration;
    config.title = _clock.paused ? SGL(@"settings.dj.model.resume", @"Resume") : SGL(@"settings.player.landscape.pause", @"Pause");
    button.configuration = config;
    button.accessibilityLabel = config.title;
}
- (void)earlier { _clock.delta -= 0.5; [self tick]; }
- (void)later { _clock.delta += 0.5; [self tick]; }
- (void)tick {
    NSInteger index = [_clock lineAt:CACurrentMediaTime() startsMS:_result.starts];
    if (index == _active) return;
    _active = index;
    BOOL animate = !UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:animate ? 0.22 : 0 animations:^{
        for (UITableViewCell *cell in self->_lines.visibleCells)
            cell.contentView.alpha = [self->_lines indexPathForCell:cell].row == index ? 1 : 0.55;
    }];
    if (index >= 0 && !_lines.dragging && !_lines.decelerating && !UIAccessibilityIsVoiceOverRunning())
        [_lines scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:animate];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _result.texts.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"line"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"line"];
    cell.backgroundColor = UIColor.clearColor;
    UIListContentConfiguration *config = cell.defaultContentConfiguration;
    config.text = _result.texts[path.row];
    config.textProperties.numberOfLines = 0;
    config.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    config.textProperties.adjustsFontForContentSizeCategory = YES;
    cell.contentConfiguration = config;
    cell.contentView.alpha = !_result.synced || path.row == _active ? 1 : 0.55;
    return cell;
}
@end

void SGPresentMusicRecognition(BOOL identifyNow) {
    UIViewController *top = SGTopController();
    if (!top || [top isKindOfClass:SGMusicRecognitionSheet.class] || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    SGMusicRecognitionSheet *sheet = [SGMusicRecognitionSheet new];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(sheet);
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    [top presentViewController:sheet animated:YES completion:nil];
    if (identifyNow) [sheet identify];
}
