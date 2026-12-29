#import "ListeningParty.h"
#import "PartyClient.h"
#import "PartyProtocol.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"

typedef NS_ENUM(NSInteger, PartySheet) { CreateRoom, JoinRoom, LiveStatus };

static NSString *sheetTitle(PartySheet kind) {
    switch (kind) {
        case CreateRoom: return SGL(@"party.create", @"Create Room");
        case JoinRoom: return SGL(@"party.join", @"Join by Code");
        case LiveStatus: return SGL(@"party.live", @"Live Sync Status");
    }
}
static NSString *nicknameTitle(void) { return SGL(@"party.nickname", @"Nickname"); }
static NSString *nickname(void) { return [NSUserDefaults.standardUserDefaults stringForKey:SGKeyPartyNickname]; }
static NSString *codeTitle(void) { return SGL(@"party.code", @"Room code"); }
static NSString *hostTitle(void) { return SGL(@"party.host", @"Host"); }
static NSString *connection(SGPartyClient *client) {
    if (client.connected) return SGL(@"party.connected", @"Connected");
    if (client.roomCode) return SGL(@"party.reconnecting", @"Reconnecting…");
    if (client.active) return SGL(@"party.connecting", @"Connecting…");
    return SGL(@"party.off", @"Not in a room");
}
static NSString *errorText(NSString *error) {
    if ([error isEqual:@"nickname"]) return SGL(@"party.name_error", @"Enter a short nickname (up to 24 characters and 64 bytes).");
    if ([error isEqual:@"code"]) return SGL(@"party.code_error", @"Enter the eight letters or digits of your room code.");
    if ([error isEqual:@"room_full"]) return SGL(@"party.full", @"This room is full.");
    if ([error isEqual:@"room_not_found"]) return SGL(@"party.not_found", @"Room not found. Check the code and try again.");
    if ([error isEqual:@"rate_limited"]) return SGL(@"party.limit_error", @"Too many requests. Try again later.");
    if ([error isEqual:@"host_left"]) return SGL(@"party.ended", @"The host ended the party.");
    if ([error isEqual:@"idle_timeout"]) return SGL(@"party.expired", @"The room closed due to inactivity.");
    if ([error isEqual:@"room_closed"] || [error isEqual:@"unauthorized"]) return SGL(@"party.closed", @"Your session has ended.");
    if ([error isEqual:@"connection"]) return SGL(@"party.offline", @"Couldn’t connect. Check your network and try again.");
    if ([error isEqual:@"endpoint"]) return SGL(@"party.endpoint_error", @"Invalid relay address.");
    return SGL(@"party.failed", @"The relay couldn’t process this request.");
}
static NSString *badgeTitle(SGPartyStatusBadge badge) {
    switch (badge) {
        case SGPartyStatusBadgeLocalExcluded: return SGL(@"party.local", @"Local file excluded");
        case SGPartyStatusBadgeAd: return SGL(@"party.ad", @"Ad playing");
        case SGPartyStatusBadgeUnavailable: return SGL(@"party.unavailable", @"Track unavailable");
        case SGPartyStatusBadgeNone: return nil;
    }
}

static UIStackView *stack(CGFloat spacing) {
    UIStackView *view = [UIStackView new];
    view.axis = UILayoutConstraintAxisVertical;
    view.spacing = spacing;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    return view;
}

static void fill(UIView *child, UIView *parent, CGFloat inset) {
    [parent addSubview:child];
    NSLayoutConstraint *bottom = [child.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-inset];
    bottom.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:inset],
        [child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:inset],
        [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-inset],
        bottom
    ]];
}

static UIVisualEffectView *glass(NSArray<UIView *> *content, BOOL pill) {
    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    SGShapeGlass(card, 24, pill);
    UIStackView *body = stack(12);
    for (UIView *view in content) [body addArrangedSubview:view];
    fill(body, card.contentView, pill ? 10 : 16);
    return card;
}

static UILabel *label(NSString *text, UIFontTextStyle style) {
    UILabel *view = [UILabel new];
    view.text = text;
    view.numberOfLines = 0;
    view.textAlignment = NSTextAlignmentCenter;
    view.adjustsFontForContentSizeCategory = YES;
    view.font = [UIFont preferredFontForTextStyle:style];
    view.textColor = [style isEqual:UIFontTextStyleSubheadline] ? UIColor.secondaryLabelColor : UIColor.labelColor;
    [view setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    return view;
}

static UITextField *field(NSString *title) {
    UITextField *view = [UITextField new];
    view.borderStyle = UITextBorderStyleRoundedRect;
    view.accessibilityLabel = title;
    view.placeholder = title;
    view.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    view.adjustsFontForContentSizeCategory = YES;
    view.autocorrectionType = UITextAutocorrectionTypeNo;
    view.clearButtonMode = UITextFieldViewModeWhileEditing;
    [view.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    return view;
}

@interface SGPartySheet : UIViewController
@property (nonatomic) PartySheet kind;
@end

@implementation SGPartySheet {
    SGPartyClient *_client;
    UIStackView *_body;
    UITextField *_name, *_code;
    UISegmentedControl *_limit;
    UIButton *_submit, *_copy;
    UILabel *_feedback, *_connection, *_latency, *_track, *_badge, *_members, *_count;
    UIView *_warning, *_speed;
}

- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = UIButtonConfiguration.tintedButtonConfiguration;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.title = title;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    button.configuration = config;
    button.accessibilityLabel = title;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _client = SGPartyClient.shared;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.tintColor = UIColor.systemMintColor;
    UIScrollView *scroll = [UIScrollView new];
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    _body = stack(16);
    [scroll addSubview:_body];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [_body.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [_body.topAnchor constraintEqualToAnchor:content.topAnchor constant:28],
        [_body.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [_body.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20],
        [_body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update:) name:SGPartyDidChange object:_client];
    [self build];
    [self update:nil];
}

- (void)build {
    for (UIView *view in _body.arrangedSubviews) [view removeFromSuperview];
    UILabel *title = label(sheetTitle(_kind), UIFontTextStyleTitle1);
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [_body addArrangedSubview:title];
    _feedback = label(nil, UIFontTextStyleBody);
    _feedback.textColor = UIColor.systemOrangeColor;
    if (_kind == LiveStatus && _client.roomCode) [self buildStatus];
    else if (_kind != LiveStatus) [self buildForm];
    [_body addArrangedSubview:_feedback];
    [_body addArrangedSubview:[self button:SGL(@"party.close", @"Close") action:@selector(close)]];
}

- (void)buildForm {
    NSMutableArray *fields = [NSMutableArray array];
    if (_kind == JoinRoom) {
        _code = field(codeTitle());
        _code.keyboardType = UIKeyboardTypeASCIICapable;
        _code.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        [_code addTarget:self action:@selector(format) forControlEvents:UIControlEventEditingChanged];
        [fields addObject:_code];
    }
    _name = field(nicknameTitle());
    _name.text = nickname();
    [fields addObject:_name];
    if (_kind == CreateRoom) {
        NSString *limit = SGL(@"party.capacity", @"Member limit");
        [fields addObject:label(limit, UIFontTextStyleHeadline)];
        _limit = [[UISegmentedControl alloc] initWithItems:@[@"16", @"24", @"32"]];
        _limit.accessibilityLabel = limit;
        _limit.selectedSegmentIndex = 2;
        [fields addObject:_limit];
    }
    _submit = [self button:_kind == CreateRoom ? sheetTitle(CreateRoom) : SGL(@"party.join_action", @"Join Room")
                     action:@selector(submit)];
    [fields addObject:_submit];
    [_body addArrangedSubview:glass(fields, NO)];
    [_body addArrangedSubview:label(SGL(@"party.privacy", @"Your nickname is visible to everyone in the room. The host shares track details and playback timing, not audio or local files."), UIFontTextStyleSubheadline)];
}

- (void)buildStatus {
    UILabel *role = label(_client.host ? hostTitle() : SGL(@"party.guest", @"Guest"), UIFontTextStyleHeadline);
    role.textColor = UIColor.systemMintColor;
    [_body addArrangedSubview:glass(@[role], YES)];
    _copy = [self button:SGL(@"party.copy", @"Copy Code") action:@selector(copyCode)];
    [_body addArrangedSubview:glass(@[label(codeTitle(), UIFontTextStyleSubheadline),
                                     label(_client.roomCode, UIFontTextStyleTitle1), _copy], NO)];
    _connection = label(nil, UIFontTextStyleHeadline);
    _latency = label(nil, UIFontTextStyleSubheadline);
    _track = label(nil, UIFontTextStyleTitle3);
    [_body addArrangedSubview:glass(@[_connection, _latency, _track], NO)];
    _badge = label(nil, UIFontTextStyleHeadline);
    _badge.textColor = UIColor.systemOrangeColor;
    _warning = glass(@[_badge], YES);
    [_body addArrangedSubview:_warning];
    _speed = glass(@[label(SGL(@"party.speed", @"Set playback speed to 1.0× for better sync."), UIFontTextStyleBody),
                     [self button:SGL(@"party.reset_speed", @"Set to 1.0×") action:@selector(resetSpeed)]], NO);
    [_body addArrangedSubview:_speed];
    _count = label(nil, UIFontTextStyleHeadline);
    _members = label(nil, UIFontTextStyleBody);
    [_body addArrangedSubview:glass(@[_count, _members], NO)];
    UIButton *leave = [self button:_client.host ? SGL(@"party.end", @"End Party") : SGL(@"party.leave", @"Leave Party")
                            action:@selector(leave)];
    leave.tintColor = UIColor.systemRedColor;
    [_body addArrangedSubview:leave];
}

- (void)update:(NSNotification *)note {
    if (_kind != LiveStatus && _client.roomCode) {
        _kind = LiveStatus;
        [self build];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
    }
    if (_kind != LiveStatus || !_client.roomCode) {
        if (_kind == LiveStatus && _connection) {
            _connection = nil;
            [self build];
        }
        _submit.enabled = !_client.active;
        _feedback.text = _client.active ? connection(_client) : (_client.errorCode && (note || _kind == LiveStatus) ? errorText(_client.errorCode) : nil);
        _feedback.hidden = !_feedback.text.length;
        return;
    }
    _feedback.hidden = YES;
    _connection.text = connection(_client);
    NSNumber *rtt = _client.rttMs, *drift = _client.driftMs;
    NSString *latency = rtt ? [NSString stringWithFormat:SGL(@"party.latency", @"Median RTT: %.0f ms"), rtt.doubleValue] :
                              SGL(@"party.measuring", @"Measuring latency…");
    _latency.text = drift ? [latency stringByAppendingFormat:@"\n%@", [NSString stringWithFormat:SGL(@"party.drift", @"Drift: %.0f ms"), drift.doubleValue]] : latency;
    NSString *title = _client.playback[@"trackTitle"], *artist = _client.playback[@"artistName"];
    _track.text = title.length ? (artist.length ? [title stringByAppendingFormat:@"\n%@", artist] : title) :
                  SGL(@"party.waiting", @"Waiting for a track");
    _badge.text = badgeTitle(_client.badge);
    _warning.hidden = !_badge.text.length;
    _speed.hidden = !_client.needsNormalSpeedGuidance;
    _count.text = [NSString stringWithFormat:SGL(@"party.members", @"Members: %lu of %lu"),
                   (unsigned long)_client.members.count, (unsigned long)_client.maxMembers];
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *member in _client.members) {
        NSString *name = member[@"nickname"];
        [names addObject:[member[@"role"] isEqual:@"host"] ?
            [NSString stringWithFormat:SGL(@"party.member_host", @"%@ · Host"), name] : name];
    }
    _members.text = [names componentsJoinedByString:@"\n"];
}

- (void)format { _code.text = SGPartyFormatCode(_code.text); }
- (void)submit {
    [self.view endEditing:YES];
    [_client startWithNickname:_name.text code:_kind == JoinRoom ? _code.text ?: @"" : nil
                         limit:[[_limit titleForSegmentAtIndex:_limit.selectedSegmentIndex] integerValue]];
}
- (void)copyCode {
    UIPasteboard.generalPasteboard.string = _client.roomCode;
    UIButtonConfiguration *config = _copy.configuration;
    config.title = SGL(@"party.copied", @"Copied");
    _copy.configuration = config;
    _copy.accessibilityLabel = config.title;
}
- (void)resetSpeed { [_client resetSpeed]; }
- (void)leave { [_client leave]; [self close]; }
- (void)close {
    if (!_client.roomCode && _client.active) [_client leave];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && !_client.roomCode && _client.active) [_client leave];
}
@end

static SGModRow *sheetRow(PartySheet kind) {
    SGModRow *row = SGActionRow(sheetTitle(kind), nil, ^{
        SGPartySheet *sheet = [SGPartySheet new];
        sheet.kind = SGPartyClient.shared.active ? LiveStatus : kind;
        sheet.modalPresentationStyle = UIModalPresentationPageSheet;
        sheet.sheetPresentationController.prefersGrabberVisible = YES;
        SGPresentDark(sheet);
        [SGTopController() presentViewController:sheet animated:YES completion:nil];
    });
    row.visible = ^BOOL { return SGPartyClient.shared.active == (kind == LiveStatus); };
    return row;
}

static void editNickname(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nicknameTitle()
        message:SGL(@"party.name_hint", @"Used the next time you create or join a room.") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = nickname();
        field.accessibilityLabel = nicknameTitle();
    }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"party.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weak = alert;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"party.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!name.length) [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPartyNickname];
        else if (SGPartyValidNickname(name)) [NSUserDefaults.standardUserDefaults setObject:name forKey:SGKeyPartyNickname];
        else SGPresentInformation(SGTopController(), nicknameTitle(), errorText(@"nickname"));
    }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

@interface SGPartyPage : SGModPage
@end
@implementation SGPartyPage {
    BOOL _active;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _active = SGPartyClient.shared.active;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:SGPartyDidChange object:SGPartyClient.shared];
}
- (void)changed:(NSNotification *)note {
    if (_active == SGPartyClient.shared.active) return;
    _active = SGPartyClient.shared.active;
    [self refreshVisibility];
}
@end

SGModPage *SGListeningPartyPage(void) {
    SGModRow *status = SGStatRow(SGL(@"party.status", @"Status"), ^{ return connection(SGPartyClient.shared); });
    SGModRow *name = SGStatActionRow(nicknameTitle(), nil, ^{ return nickname() ?: SGL(@"party.not_set", @"Not set"); }, ^{ editNickname(); });
    return [[SGPartyPage alloc] initWithTitle:SGL(@"party.title", @"Listening Party")
        intro:SGL(@"party.intro", @"Listen together using your own Spotify playback. Guests follow the host’s track, position and play controls.")
        sections:@[SGSection(nil, @[status, name]), SGSection(nil, @[sheetRow(CreateRoom), sheetRow(JoinRoom), sheetRow(LiveStatus)])]
        footer:nil];
}
