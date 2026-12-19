#import "Podcast.h"
#import "Episode.h"
#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/SpeedPitch.h"

@interface SGREpisodeSheet : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, SGPlayerStateObserver>
@property (nonatomic) SGREpisode *episode;
@end

typedef NS_ENUM(NSUInteger, SGREpisodeSheetPhase) {
    SGREpisodeSheetPreparing,
    SGREpisodeSheetVisible,
    SGREpisodeSheetDisappeared,
};

@implementation SGREpisodeSheet {
    NSURLSessionDataTask *_request;
    SGREpisodeTimeline *_timeline;
    NSArray<SGREpisodeCue *> *_results;
    SGREpisodeCue *_active;
    UITableView *_list;
    UISegmentedControl *_sections;
    UISearchBar *_search;
    UIStackView *_transport;
    UIButton *_speed;
    UILabel *_empty;
    UIActivityIndicatorView *_spinner;
    NSTimer *_clock;
    SGREpisodeSheetPhase _phase;
    BOOL _appPaused;
    __weak UIScene *_pausedScene;
}

- (UIButton *)skipButton:(BOOL)forward {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    NSString *symbol = forward ? @"goforward.15" : @"gobackward.15";
    button.accessibilityIdentifier = symbol;
    button.accessibilityLabel = forward ? SGL(@"podcast.forward", @"Forward 15 seconds") : SGL(@"podcast.back", @"Back 15 seconds");
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleTitle2]]
            forState:UIControlStateNormal];
    SGREpisode *episode = _episode;
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [episode skipForward:forward];
    }] forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)updateSpeed:(double)rate {
    if (!isfinite(rate) || rate <= 0) {
        if (_speed.currentTitle.length) return;
        rate = 1;
    }
    // Match presets at the same precision as the two-decimal display.
    rate = round(rate * 100) / 100;
    NSString *title = [NSString stringWithFormat:@"%g×", rate];
    if ([title isEqual:_speed.currentTitle]) return;
    [_speed setTitle:title forState:UIControlStateNormal];
    SGREpisode *episode = _episode;
    NSMutableArray *items = [NSMutableArray array];
    for (NSNumber *speed in episode.speeds) {
        UIAction *action = [UIAction actionWithTitle:[speed.stringValue stringByAppendingString:@"×"]
                    image:nil identifier:nil handler:^(UIAction *selected) { [episode selectSpeed:speed]; }];
        action.state = speed.doubleValue == rate ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:action];
    }
    _speed.enabled = items.count > 0;
    _speed.menu = [UIMenu menuWithTitle:SGL(@"podcast.speed", @"Playback speed") children:items];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.player.transcript", @"Transcript");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    UIBarButtonItem *native = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.forward.app"]
        style:UIBarButtonItemStylePlain target:self action:@selector(openNative)];
    native.accessibilityLabel = SGL(@"podcast.native", @"Open Spotify transcript");
    self.navigationItem.leftBarButtonItem = native;
    _sections = [[UISegmentedControl alloc] initWithItems:@[self.title, SGL(@"menu.chapters", @"Chapters")]];
    _sections.selectedSegmentIndex = 0;
    [_sections addTarget:self action:@selector(filter) forControlEvents:UIControlEventValueChanged];
    _search = [UISearchBar new];
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.placeholder = SGL(@"settings.search.placeholder", @"Search");
    _search.delegate = self;
    _list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _list.backgroundColor = UIColor.clearColor;
    _list.separatorStyle = UITableViewCellSeparatorStyleNone;
    _list.dataSource = self;
    _list.delegate = self;
    _list.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [_list registerClass:UITableViewCell.class forCellReuseIdentifier:@"cue"];
    _empty = [UILabel new];
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.numberOfLines = 0;
    _empty.textColor = UIColor.secondaryLabelColor;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [_spinner startAnimating];
    _list.backgroundView = _spinner;
    _speed = [UIButton buttonWithType:UIButtonTypeSystem];
    _speed.showsMenuAsPrimaryAction = YES;
    _speed.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightSemibold];
    _speed.titleLabel.adjustsFontSizeToFitWidth = YES;
    _speed.accessibilityHint = SGL(@"podcast.speed", @"Playback speed");
    _transport = [[UIStackView alloc] initWithArrangedSubviews:@[[self skipButton:NO], _speed, [self skipButton:YES]]];
    _transport.distribution = UIStackViewDistributionFillEqually;
    _transport.tintColor = UIColor.whiteColor;
    UILayoutGuide *area = self.view.safeAreaLayoutGuide;
    for (UIView *child in @[_search, _list, _transport]) {
        [self.view addSubview:child];
        child.translatesAutoresizingMaskIntoConstraints = NO;
    }
    [NSLayoutConstraint activateConstraints:@[
        [_search.topAnchor constraintEqualToAnchor:area.topAnchor],
        [_search.leadingAnchor constraintEqualToAnchor:area.leadingAnchor constant:8],
        [_search.trailingAnchor constraintEqualToAnchor:area.trailingAnchor constant:-8],
        [_list.topAnchor constraintEqualToAnchor:_search.bottomAnchor],
        [_list.leadingAnchor constraintEqualToAnchor:area.leadingAnchor],
        [_list.trailingAnchor constraintEqualToAnchor:area.trailingAnchor],
        [_list.bottomAnchor constraintEqualToAnchor:_transport.topAnchor constant:-8],
        [_transport.heightAnchor constraintEqualToConstant:52],
        [_transport.widthAnchor constraintEqualToConstant:240],
        [_transport.centerXAnchor constraintEqualToAnchor:area.centerXAnchor],
        [_transport.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
    ]];
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                             UIApplicationDidBecomeActiveNotification, UISceneWillDeactivateNotification,
                             UISceneDidEnterBackgroundNotification, UISceneDidActivateNotification])
        [center addObserver:self selector:@selector(activityChanged:) name:name object:nil];
    __weak SGREpisodeSheet *weak = self;
    _request = [_episode loadTimeline:^(SGREpisodeTimeline *timeline) {
        SGREpisodeSheet *sheet = weak;
        if (!sheet) return;
        sheet->_timeline = timeline;
        if (timeline.chapters.count) {
            sheet.navigationItem.titleView = sheet->_sections;
            if (!timeline.transcript.count) sheet->_sections.selectedSegmentIndex = 1;
        }
        [sheet->_spinner stopAnimating];
        [sheet filter];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGRSurfaceIn(self.view, 0);
    static char pill;
    SGRGlassGroupPillInside(_transport, _transport.arrangedSubviews, &pill, _transport.bounds.size);
}

- (void)close {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)openNative {
    SGREpisode *episode = _episode;
    [self.navigationController dismissViewControllerAnimated:YES completion:^{
        if (episode.live) SGOpenSpotifyURI([NSURL URLWithString:[episode.uri stringByReplacingOccurrencesOfString:@"spotify:episode:" withString:@"spotify:readalong:"]]);
    }];
}

- (NSArray<SGREpisodeCue *> *)cues {
    return _sections.selectedSegmentIndex == 1 ? _timeline.chapters : _timeline.transcript;
}

- (void)filter {
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSArray *cues = self.cues;
    _results = query.length ? [cues filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGREpisodeCue *cue, NSDictionary *bindings) {
        return [cue.text localizedStandardContainsString:query];
    }]] : cues;
    _empty.text = cues.count ? SGL(@"podcast.no_matches", @"No matches.") :
        SGL(@"podcast.unavailable", @"No transcript is available for this episode.");
    _list.backgroundView = _results.count ? nil : _empty;
    _active = nil;
    [_list reloadData];
    [_list setContentOffset:CGPointZero animated:NO];
    [self sync];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _results.count; }

- (void)style:(UITableViewCell *)cell cue:(SGREpisodeCue *)cue {
    BOOL playing = cue == _active;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = cue.text;
    content.textProperties.numberOfLines = 0;
    content.textProperties.color = playing ? UIColor.labelColor : UIColor.secondaryLabelColor;
    content.secondaryText = SGREpisodeTime(cue.seconds);
    cell.contentConfiguration = content;
    cell.backgroundColor = playing ? UIColor.tertiarySystemFillColor : UIColor.clearColor;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (playing ? UIAccessibilityTraitSelected : 0);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"cue" forIndexPath:path];
    [self style:cell cue:_results[path.row]];
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    [_episode seek:_results[path.row]];
}

- (void)stopClock {
    [_clock invalidate];
    _clock = nil;
}

- (BOOL)sync {
    UIWindow *window = self.viewIfLoaded.window;
    UIScene *scene = window.windowScene;
    if (_phase == SGREpisodeSheetDisappeared || (!window && _phase != SGREpisodeSheetPreparing) ||
        window.hidden || self.view.hidden || self.isBeingDismissed ||
        self.navigationController.isBeingDismissed || _appPaused ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        (scene && (_pausedScene == scene || scene.activationState != UISceneActivationStateForegroundActive))) {
        [self stopClock];
        return NO;
    }
    SPTPlayerState *state = _episode.live;
    if (!state) {
        [self stopClock];
        self.view.hidden = YES;
        [self.navigationController dismissViewControllerAnimated:NO completion:nil];
        return NO;
    }
    [self updateSpeed:SGPlayerNativePlaybackSpeed(state)];
    SGREpisodeCue *cue = [SGREpisodeTimeline activeIn:self.cues position:state.position];
    if (_active == cue) return YES;
    _active = cue;
    for (NSIndexPath *path in _list.indexPathsForVisibleRows)
        [self style:[_list cellForRowAtIndexPath:path] cue:_results[path.row]];
    if (cue && _results == self.cues && !_list.dragging && !_list.decelerating && _list.window) {
        NSUInteger row = [_results indexOfObjectIdenticalTo:cue];
        [_list scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    }
    return YES;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (self.viewIfLoaded.window) [self sync];
}

- (void)startClock {
    [self stopClock];
    if (![self sync]) return;
    // Position advances between player reports. Keep the highlight within a quarter second of playback.
    __weak SGREpisodeSheet *weak = self;
    _clock = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { [weak sync]; }];
}

- (void)activityChanged:(NSNotification *)notification {
    NSString *name = notification.name;
    BOOL active = [name isEqual:UIApplicationDidBecomeActiveNotification] || [name isEqual:UISceneDidActivateNotification];
    if ([notification.object isKindOfClass:UIScene.class]) {
        if (active && notification.object == _pausedScene) _pausedScene = nil;
        if (notification.object != self.viewIfLoaded.window.windowScene) return;
        if (!active) _pausedScene = notification.object;
    } else {
        _appPaused = !active;
    }
    if (active && _phase == SGREpisodeSheetVisible) [self startClock];
    else [self stopClock];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _phase = SGREpisodeSheetVisible;
    _active = nil;
    [self startClock];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _phase = SGREpisodeSheetDisappeared;
    [self stopClock];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self stopClock];
    [_request cancel];
}
@end

BOOL SGRPresentPodcastSheet(UIView *source) {
    UIWindow *window = source.window;
    if (!window || SGRPlayerLandscapeCovers(window) || CGRectGetWidth(window.bounds) > CGRectGetHeight(window.bounds)) return NO;
    SGREpisode *episode = SGREpisode.current;
    if (!episode) return NO;
    UIViewController *owner = SGTopControllerInWindow(window, nil, nil);
    if (!owner || owner.presentedViewController || [owner isKindOfClass:SGREpisodeSheet.class]) return NO;
    SGREpisodeSheet *sheet = [SGREpisodeSheet new];
    sheet.episode = episode;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:sheet];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    navigation.sheetPresentationController.prefersGrabberVisible = YES;
    SGPresentDark(navigation);
    [owner presentViewController:navigation animated:YES completion:nil];
    return YES;
}
