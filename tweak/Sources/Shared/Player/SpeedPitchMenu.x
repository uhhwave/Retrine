// The player's more menu gets Speed and pitch, under either look: one row in Spotify's own context menu
// sheet that opens, right there in the sheet, onto two sliders, the playback speed and the pitch
// (SpeedPitch.x applies them).
//
// The sheet is Spotify's ContextMenu_InternalImpl.ContextMenuViewController, a table of its rows
// (ContextMenuTableView, sized to its content). Its rows come from Swift item factories with no way in,
// so the block is the table's header view, or its footer when Spotify already uses the header, and is
// laid out by hand at the table's width. Opening and closing it resizes the header inside a table update,
// so the rows under it move with it, and the table's intrinsic size is invalidated for the sheet to
// follow.
//
// Only the menu the player's more button opens gets it: the button (id=Context menu,
// in HeaderElementsUnit or Reinvented Free's navigation bar unit) is watched
// from here under either look, and the first menu that comes up within a few seconds of its tap is the
// player's. The presenter is not a test: every sheet the player puts up comes from its
// NowPlayingOverlayContainer, the ⋯ card's own pages too (its Sleep timer is a context menu sheet of its own,
// which took the block as well, "tapped 0" in the log). The first time, the menu's structure is logged,
// since no recorded tree shows it yet.
//
// The block is drawn from its own measures and type (below), not from the redesign's Kit, so it sits on
// Spotify's sheet under either look.
//
// The block keeps whether it was open for the rest of the session. Song retention is opt-in.
//
// Under both, while Karaoke can run on what plays (SGSingMenuOffered), a row right under the block switches it, and the
// vocals' level is under the row while it is on (KaraokePanel.m).
//
// Under the redesign, with the player's background Fluid or Animated, a row under the block switches
// Animated artwork (SpeedPitch.h), which the redesign's PlayerMotion.x defines.
// as items of its own (Redesigned/Player/PlayerMenu.m), so the block stays out of a sheet shown that way
// and comes in only if the sheet itself is shown after all (SGPlayerMenuReplaced).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AudioEffects/AudioEffects.h"
#import "Shared/Haptics/Haptics.h"
#import "SpeedPitch.h"
#import "KaraokePanel.h"
#import "PanelParts.h"
#import "SpeedPitchSongs.h"
#import "Core/SGLocalize.h"
#import "Shared/LyricsPiP/LyricsPiP.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/Sing/Sing.h"
#import "Shared/SponsorBlock/SGSponsorBlockEditor.h"
// A menu this soon after the more button's tap is the player's.
static const NSTimeInterval kMenuAfterTap = 3;
static const CGFloat kRowHeight = 56, kSwitchRowHeight = 44;
static const NSTimeInterval kOpenDuration = 0.45;   // a spring that settles without overshooting
static void animateOpen(void (^animations)(void), void (^completion)(BOOL finished)) {
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [UIView performWithoutAnimation:animations];
        if (completion) completion(YES);
        return;
    }
    [UIView animateWithDuration:kOpenDuration delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:animations completion:completion];
}
static const float kMinSpeed = 0.5f, kMaxSpeed = 2, kSpeedStep = 0.05f;
static const float kMaxPitch = 12, kReverbStep = 5;
// Speed is applied at most this often while the slider moves.
static const NSTimeInterval kSpeedInterval = 0.05;

static NSTimeInterval sg_moreTappedAt;
static BOOL sg_open;
static char kBlockKey, kDecidedKey, kWatchedKey, kShownAtKey, kRowsInKey;

#pragma mark - the block

// When Spotify owns both slots, keep its footer intact above our block. Do not add controls to
// Spotify's own view or stretch it when the speed panel opens. Its next layout may change its height.
@interface SGSpeedPitchContainer : UIView
@property (nonatomic, strong) UIView *nativeView, *block;
@property (nonatomic, weak) UITableView *table;
@property (nonatomic) BOOL inFooter;
- (void)layoutContent;
@end

@implementation SGSpeedPitchContainer
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.autoresizesSubviews = NO;
    return self;
}
- (void)layoutContent {
    CGFloat width = self.bounds.size.width;
    CGRect nativeFrame = self.nativeView.frame;
    nativeFrame.origin = CGPointZero;
    nativeFrame.size.width = width;
    self.nativeView.frame = nativeFrame;
    [self.nativeView layoutIfNeeded];
    CGFloat nativeHeight = self.nativeView.bounds.size.height;
    CGRect blockFrame = self.block.frame;
    blockFrame.origin = CGPointMake(0, nativeHeight);
    blockFrame.size.width = width;
    self.block.frame = blockFrame;
    CGFloat height = nativeHeight + blockFrame.size.height;
    if (self.bounds.size.height == height) return;
    CGRect frame = self.frame;
    frame.size.height = height;
    self.frame = frame;
    // UITableView reads a header/footer's height when it is assigned, including native-only resizes.
    if (self.inFooter && self.table.tableFooterView == self) self.table.tableFooterView = self;
    else if (!self.inFooter && self.table.tableHeaderView == self) self.table.tableHeaderView = self;
    [self.table invalidateIntrinsicContentSize];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self layoutContent];
}
@end

@interface SGSpeedPitchView : UIView
@property (nonatomic, weak) UITableView *table;
@property (nonatomic) BOOL inFooter;
@property (nonatomic, weak) SGSpeedPitchContainer *container;
- (void)addVideoMenu:(UIViewController *)sheet;
- (void)placeInTable;
// The sliders alone, always open, for the redesign's panel under the ⋯ (SGPlayerShowSpeedPitchPanel).
@property (nonatomic) BOOL panelOnly;
@end

@implementation SGSpeedPitchView {
    UIControl *_row;
    UIButton *_pipRow, *_videoRow, *_sponsorBlock;
    UIImageView *_icon, *_chevron;
    UILabel *_title, *_summary;
    UIView *_panel;
    SGPanelSlider *_speedLine, *_pitchLine, *_reverbLine;
    UISlider *_speed, *_pitch, *_reverb;
    UILabel *_followsName;
    UISwitch *_follows;
    UILabel *_keepName;
    UISwitch *_keep;
    SGKaraokePanel *_karaoke;
    UIView *_animatedRow;
    UIImageView *_animatedIcon;
    UILabel *_animatedName;
    UISwitch *_animated;
    float _shownSpeed, _shownPitch, _shownReverb;
    NSTimeInterval _speedSentAt;
    BOOL _speedPending, _speedEdited;
    NSUInteger _songGeneration;
}

static char kSliderSongGeneration;

- (SGPanelSlider *)add:(SGPanelSlider *)line reset:(SEL)reset {
    [line.slider addTarget:self action:@selector(sliderStarted:) forControlEvents:UIControlEventTouchDown];
    [line.slider addTarget:self action:@selector(sliderMoved:) forControlEvents:UIControlEventValueChanged];
    [line.slider addTarget:self action:@selector(sliderReleased:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [line.value addTarget:self action:reset forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:line];
    return line;
}

- (CGFloat)panelHeight {
    return _speedLine.height + _pitchLine.height + _reverbLine.height + 2 * kSwitchRowHeight + SGPanelBottom;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.backgroundColor = UIColor.clearColor;
    // Nothing here draws in the tint: every color is set on the view that draws it, and the glyphs have
    // theirs painted in rather than tinted. The row came up in the system blue for a moment as the sheet
    // appeared on the phone (issue #68), which is the tint a view inherits when nothing up the sheet sets
    // one. The block's own tint is white as well, for whatever UIKit draws in it (the sliders' parts).
    self.tintColor = SGPanelPrimary();
    _row = [UIControl new];
    [_row addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [_row addTarget:self action:@selector(rowHighlight) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [_row addTarget:self action:@selector(rowUnhighlight) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    _row.isAccessibilityElement = YES;
    _row.accessibilityTraits = UIAccessibilityTraitButton;
    [self addSubview:_row];

    UIContentSizeCategory largest = UIContentSizeCategoryExtraLarge;
    _icon = [[UIImageView alloc] initWithImage:SGPanelSymbol(@"slider.horizontal.3", 20, UIImageSymbolWeightRegular, SGPanelSecondary())];
    _icon.contentMode = UIViewContentModeCenter;
    _title = SGPanelLabel(SGPanelFont(UIFontTextStyleBody, UIFontWeightRegular, largest), SGPanelPrimary());
    _title.text = SGL(@"player.speed_pitch.title", @"Speed and pitch");
    _summary = SGPanelLabel(SGPanelDigits(SGPanelFont(UIFontTextStyleSubheadline, UIFontWeightRegular, largest)), SGPanelSecondary());
    _chevron = [[UIImageView alloc] initWithImage:SGPanelSymbol(@"chevron.down", 13, UIImageSymbolWeightSemibold, SGPanelSecondary())];
    _chevron.contentMode = UIViewContentModeCenter;
    for (UIView *view in @[_icon, _title, _summary, _chevron]) {
        view.userInteractionEnabled = NO;
        [_row addSubview:view];
    }

    _panel = [UIView new];
    [self addSubview:_panel];
    _speedLine = [self add:[[SGPanelSlider alloc] initWithName:SGL(@"player.speed_pitch.speed", @"Speed") min:kMinSpeed max:kMaxSpeed normal:1 step:kSpeedStep
                                                      minImage:@"tortoise.fill" maxImage:@"hare.fill" largest:largest] reset:@selector(resetSpeed)];
    _pitchLine = [self add:[[SGPanelSlider alloc] initWithName:SGL(@"player.speed_pitch.pitch", @"Pitch") min:-kMaxPitch max:kMaxPitch normal:0 step:1
                                                      minImage:@"arrow.down" maxImage:@"arrow.up" largest:largest] reset:@selector(resetPitch)];
    _reverbLine = [self add:[[SGPanelSlider alloc] initWithName:SGL(@"player.speed_pitch.reverb", @"Reverb") min:0 max:100 normal:0 step:kReverbStep
                                                       minImage:@"speaker" maxImage:@"building.columns" largest:largest] reset:@selector(resetReverb)];
    _speed = _speedLine.slider;
    _pitch = _pitchLine.slider;
    _reverb = _reverbLine.slider;
    UIFont *nameFont = SGPanelFont(UIFontTextStyleSubheadline, UIFontWeightRegular, largest);
    _followsName = SGPanelLabel(nameFont, SGPanelPrimary());
    _followsName.text = SGL(@"player.speed_pitch.pitch_follows_speed", @"Pitch follows speed");
    _follows = [UISwitch new];
    _follows.accessibilityLabel = _followsName.text;
    [_follows addTarget:self action:@selector(followsChanged) forControlEvents:UIControlEventValueChanged];
    _keepName = SGPanelLabel(nameFont, SGPanelPrimary());
    _keepName.text = SGL(@"player.speed_pitch.keep_song", @"Keep speed & pitch for song");
    _keep = [UISwitch new];
    _keep.accessibilityLabel = _keepName.text;
    [_keep addTarget:self action:@selector(keepChanged) forControlEvents:UIControlEventValueChanged];
    for (UIView *view in @[_followsName, _follows, _keepName, _keep]) [_panel addSubview:view];

    if (SGSingMenuOffered()) {
        _karaoke = [[SGKaraokePanel alloc] initInSheet:YES];
        __weak SGSpeedPitchView *weakSelf = self;
        _karaoke.resized = ^{
            SGSpeedPitchView *view = weakSelf;
            if (!view) return;
            [view fitSheetTo:view->_karaoke focus:nil];
        };
        [self addSubview:_karaoke];
    }

    if (SGPlayerMenuOffersAnimatedArtwork()) {
        _animatedRow = [UIView new];
        _animatedIcon = [[UIImageView alloc] initWithImage:SGPanelSymbol(@"play.rectangle.on.rectangle", 18, UIImageSymbolWeightRegular, SGPanelSecondary())];
        _animatedIcon.contentMode = UIViewContentModeCenter;
        _animatedName = SGPanelLabel(SGPanelFont(UIFontTextStyleBody, UIFontWeightRegular, largest), SGPanelPrimary());
        _animatedName.text = SGL(@"player.speed_pitch.animated_artwork", @"Animated artwork");
        _animated = [UISwitch new];
        _animated.accessibilityLabel = _animatedName.text;
        [_animated addTarget:self action:@selector(animatedChanged) forControlEvents:UIControlEventValueChanged];
        for (UIView *view in @[_animatedIcon, _animatedName, _animated]) [_animatedRow addSubview:view];
        [self addSubview:_animatedRow];
    }

    UIButtonConfiguration *pipConfiguration = [UIButtonConfiguration plainButtonConfiguration];
    pipConfiguration.contentInsets = NSDirectionalEdgeInsetsMake(0, SGPanelSide, 0, SGPanelSide);
    pipConfiguration.imagePadding = SGPanelSide;
    _pipRow = [UIButton buttonWithConfiguration:pipConfiguration primaryAction:nil];
    _pipRow.titleLabel.font = SGPanelFont(UIFontTextStyleBody, UIFontWeightRegular, largest);
    _pipRow.titleLabel.numberOfLines = 2;
    _pipRow.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [_pipRow setTitleColor:SGPanelPrimary() forState:UIControlStateNormal];
    [_pipRow setImage:SGPanelSymbol(@"pip", 20, UIImageSymbolWeightRegular, SGPanelSecondary()) forState:UIControlStateNormal];
    [_pipRow addTarget:self action:@selector(togglePiP) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_pipRow];
    if (SGSponsorBlockContributeAvailable()) {
        pipConfiguration.title = SGL(@"settings.sponsorblock.title", @"SponsorBlock");
        pipConfiguration.image = SGPanelSymbol(@"shield.lefthalf.filled", 18, UIImageSymbolWeightRegular, SGPanelSecondary());
        pipConfiguration.baseForegroundColor = SGPanelPrimary();
        _sponsorBlock = [UIButton buttonWithConfiguration:pipConfiguration primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
            SGSponsorBlockShowContribute();
        }]];
        _sponsorBlock.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [self addSubview:_sponsorBlock];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshPiP)
        name:SGLyricsPiPDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(songChanged)
        name:SGSpeedPitchSongDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:SGSpeedPitchDidRestore object:nil];
    [self refresh];
    return self;
}

- (CGFloat)heightOpen:(BOOL)open {
    return 2 * kRowHeight + (open ? [self panelHeight] : 0) + _karaoke.height
         + (_animatedRow ? kRowHeight : 0) + (_videoRow ? kRowHeight : 0) + (_sponsorBlock ? kRowHeight : 0);
}

- (void)addVideoMenu:(UIViewController *)sheet {
    UIMenu *menu = [SGCustomVideos() menuFrom:self sheet:sheet];
    if (!menu) return;
    _videoRow = [UIButton buttonWithConfiguration:_pipRow.configuration primaryAction:nil];
    _videoRow.titleLabel.font = _pipRow.titleLabel.font;
    _videoRow.titleLabel.numberOfLines = 2;
    _videoRow.contentHorizontalAlignment = _pipRow.contentHorizontalAlignment;
    [_videoRow setTitleColor:SGPanelPrimary() forState:UIControlStateNormal];
    [_videoRow setTitle:menu.title forState:UIControlStateNormal];
    [_videoRow setImage:SGPanelSymbol(@"film", 20, UIImageSymbolWeightRegular, SGPanelSecondary()) forState:UIControlStateNormal];
    __weak UIView *anchor = self;
    __weak UIViewController *host = sheet;
    _videoRow.menu = [menu menuByReplacingChildren:@[
        [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            completion([SGCustomVideos() menuFrom:anchor sheet:host].children ?: @[]);
        }]
    ]];
    _videoRow.showsMenuAsPrimaryAction = YES;
    [self addSubview:_videoRow];
}

// Set after init, which drew the values for the sheet's closed block: drawn again open.
- (void)setPanelOnly:(BOOL)panelOnly {
    _panelOnly = panelOnly;
    [_karaoke removeFromSuperview];
    _karaoke = nil;
    _pipRow.hidden = panelOnly;
    _pipRow.accessibilityElementsHidden = panelOnly;
    [self showValues];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, side = SGPanelSide;
    _row.frame = CGRectMake(0, 0, width, kRowHeight);
    _icon.frame = CGRectMake(side, (kRowHeight - 24) / 2, 24, 24);
    _chevron.frame = CGRectMake(width - side - 20, (kRowHeight - 20) / 2, 20, 20);
    CGFloat titleX = side + 24 + side;
    CGFloat titleWidth = MIN([_title sizeThatFits:CGSizeMake(CGFLOAT_MAX, kRowHeight)].width, CGRectGetMinX(_chevron.frame) - titleX - SGPanelGrid);
    _title.frame = CGRectMake(titleX, 0, titleWidth, kRowHeight);
    CGFloat summaryX = CGRectGetMaxX(_title.frame) + SGPanelGrid;
    _summary.frame = CGRectMake(summaryX, 0, MAX(0, CGRectGetMinX(_chevron.frame) - SGPanelGrid - summaryX), kRowHeight);

    _row.hidden = self.panelOnly;
    _animatedRow.hidden = self.panelOnly;
    _sponsorBlock.hidden = self.panelOnly;
    _panel.frame = CGRectMake(0, self.panelOnly ? SGPanelTop() : kRowHeight, width, [self panelHeight]);
    CGFloat y = 0;
    for (SGPanelSlider *line in @[_speedLine, _pitchLine, _reverbLine]) {
        line.semanticContentAttribute = self.semanticContentAttribute;
        line.frame = CGRectMake(0, y, width, line.height);
        [line setNeedsLayout];
        [line layoutIfNeeded];
        y += line.height;
    }
    CGSize toggle = [_follows sizeThatFits:CGSizeZero];
    _follows.frame = CGRectMake(width - side - toggle.width, y + (kSwitchRowHeight - toggle.height) / 2, toggle.width, toggle.height);
    _followsName.frame = CGRectMake(side, y, CGRectGetMinX(_follows.frame) - side - SGPanelGrid, kSwitchRowHeight);
    y += kSwitchRowHeight;
    toggle = [_keep sizeThatFits:CGSizeZero];
    _keep.frame = CGRectMake(width - side - toggle.width, y + (kSwitchRowHeight - toggle.height) / 2, toggle.width, toggle.height);
    _keepName.frame = CGRectMake(side, y, CGRectGetMinX(_keep.frame) - side - SGPanelGrid, kSwitchRowHeight);

    // Under the panel while it is open, under the row while it is closed.
    CGFloat below = sg_open ? CGRectGetMaxY(_panel.frame) : kRowHeight;
    _karaoke.frame = CGRectMake(0, below, width, _karaoke.height);
    below += _karaoke.height;
    if (_animatedRow) {
        _animatedRow.frame = CGRectMake(0, below, width, kRowHeight);
        _animatedIcon.frame = _icon.frame;
        toggle = [_animated sizeThatFits:CGSizeZero];
        _animated.frame = CGRectMake(width - side - toggle.width, (kRowHeight - toggle.height) / 2, toggle.width, toggle.height);
        _animatedName.frame = CGRectMake(titleX, 0, MAX(0, CGRectGetMinX(_animated.frame) - SGPanelGrid - titleX), kRowHeight);
        below += kRowHeight;
    }
    _pipRow.frame = CGRectMake(0, below, width, kRowHeight);
    _videoRow.frame = CGRectMake(0, CGRectGetMaxY(_pipRow.frame), width, kRowHeight);
    _sponsorBlock.frame = CGRectMake(0, CGRectGetMaxY((_videoRow ?: _pipRow).frame), width, kRowHeight);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _summary.textAlignment = rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
    if (rtl) {
        for (UIView *row in (_animatedRow ? @[_row, _panel, _animatedRow] : @[_row, _panel])) SGPanelMirror(row, width);
    }
}

#pragma mark state

float SGPlayerReverb(void) {
    return SGDSPSwitch(SGKeyDSP) && SGDSPSwitch(SGKeyDSPReverb) ? roundf(SGDSPNumber(SGKeyDSPReverbAmount)) : 0;
}

void SGPlayerSetReverb(float amount) {
    if (amount > 0) {
        SGDSPSetNumber(SGKeyDSPReverbAmount, amount);
        if (!SGDSPSwitch(SGKeyDSPReverb)) SGDSPSetSwitch(SGKeyDSPReverb, YES);
        if (!SGDSPSwitch(SGKeyDSP)) SGDSPSetSwitch(SGKeyDSP, YES);
    } else if (SGDSPSwitch(SGKeyDSPReverb)) {
        SGDSPSetSwitch(SGKeyDSPReverb, NO);
    }
}

static float snappedSpeed(float value) {
    float speed = roundf(value / kSpeedStep) * kSpeedStep;
    return fabsf(speed - 1) < kSpeedStep * 0.6f ? 1 : speed;
}

static NSString *speedText(float speed) {
    return [NSString stringWithFormat:SGL(@"player.speed_pitch.speed_value", @"%.2f×"), speed];
}

static NSString *pitchText(float pitch) {
    if (pitch == 0) return @"0";
    return [NSString stringWithFormat:SGL(@"player.speed_pitch.pitch_value", @"%@%.0f st"),
            pitch > 0 ? @"+" : @"−", fabsf(pitch)];
}

// What the player and the pitch say now, onto the controls (not while a finger is on one).
- (void)refresh {
    [self refreshPiP];
    BOOL speedAllowed = SGPlayerSpeedAllowed(), pitchAvailable = SGPlayerPitchAvailable();
    if (!_speed.tracking) _shownSpeed = snappedSpeed(SGPlayerSpeed());
    if (!_pitch.tracking) _shownPitch = SGPlayerPitch();
    if (!_reverb.tracking) _shownReverb = SGPlayerReverb();
    _reverb.value = _shownReverb;
    _speed.value = _shownSpeed;
    _pitch.value = _shownPitch;
    _speed.enabled = speedAllowed;
    _pitch.enabled = pitchAvailable;
    _speed.alpha = speedAllowed ? 1 : 0.4;
    // Following needs the speed's unit, which the in place fallback does not have.
    _follows.on = SGPlayerPitchFollowsSpeed();
    _follows.enabled = speedAllowed;
    _follows.alpha = _followsName.alpha = speedAllowed ? 1 : 0.4;
    _animated.on = SGPlayerMenuAnimatedArtwork();
    _keep.on = SGPlayerSongKept();
    _keep.enabled = SGPlayerSongCanKeep();
    _keep.alpha = _keepName.alpha = _keep.enabled ? 1 : 0.4;
    [self showValues];
}

- (void)showValues {
    BOOL speedAllowed = SGPlayerSpeedAllowed(), pitchAvailable = SGPlayerPitchAvailable();
    // While pitch follows a speed that is not normal, the speed sets the pitch and the semitones are not
    // played (SGTimePitch.h), so the slider stands aside and nothing claims them.
    BOOL following = speedAllowed && _follows.on && _shownSpeed != 1;
    float pitch = following ? 0 : _shownPitch;
    NSString *unavailable = SGL(@"player.speed_pitch.unavailable", @"Unavailable");
    NSString *followsSpeed = SGL(@"player.speed_pitch.follows_speed", @"Follows speed");
    NSString *off = SGL(@"player.speed_pitch.off", @"Off");
    [_speedLine showValue:speedAllowed ? speedText(_shownSpeed) : SGL(@"player.speed_pitch.unavailable_here", @"Unavailable here")];
    [_pitchLine showValue:!pitchAvailable ? unavailable : following ? followsSpeed : pitchText(pitch)];
    BOOL pitchFree = pitchAvailable && !following;
    _pitch.enabled = pitchFree;
    _pitch.alpha = pitchFree ? 1 : 0.4;
    _speedLine.value.enabled = speedAllowed && _shownSpeed != 1;
    _pitchLine.value.enabled = pitchFree && pitch != 0;
    [_reverbLine showValue:_shownReverb > 0 ? [NSString stringWithFormat:SGL(@"player.speed_pitch.reverb_value", @"%.0f%%"), _shownReverb] : off];
    _reverbLine.value.enabled = _shownReverb > 0;
    _reverb.accessibilityValue = _shownReverb > 0 ? [NSString stringWithFormat:SGL(@"player.speed_pitch.percent", @"%.0f percent"), _shownReverb] : off;
    _speed.accessibilityValue = speedAllowed ? speedText(_shownSpeed) : unavailable;
    _pitch.accessibilityValue = following ? followsSpeed : pitch == 0 ? SGL(@"player.speed_pitch.original_pitch", @"Original pitch")
        : [NSString stringWithFormat:pitch > 0 ? SGL(@"player.speed_pitch.semitones_up", @"%.0f semitones up")
                                               : SGL(@"player.speed_pitch.semitones_down", @"%.0f semitones down"), fabsf(pitch)];

    NSMutableArray<NSString *> *changed = [NSMutableArray array];
    if (_shownSpeed != 1) [changed addObject:speedText(_shownSpeed)];
    if (pitch != 0) [changed addObject:pitchText(pitch)];
    if (_shownReverb > 0) [changed addObject:_reverbLine.name.text];
    _summary.text = sg_open ? nil : [changed componentsJoinedByString:@"  "];
    _row.accessibilityLabel = changed.count ? [NSString stringWithFormat:SGL(@"player.speed_pitch.summary", @"Speed and pitch, %@"),
        [changed componentsJoinedByString:@", "]] : _title.text;
    _row.accessibilityValue = sg_open ? SGL(@"player.speed_pitch.expanded", @"Expanded") : SGL(@"player.speed_pitch.collapsed", @"Collapsed");
    _chevron.transform = sg_open ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
    _panel.alpha = sg_open || self.panelOnly ? 1 : 0;
    _panel.accessibilityElementsHidden = !sg_open && !self.panelOnly;
}

#pragma mark actions

- (void)refreshPiP {
    [_pipRow setTitle:SGLyricsPiPMenuTitle() forState:UIControlStateNormal];
    _pipRow.accessibilityLabel = SGLyricsPiPMenuTitle();
}

- (void)togglePiP { SGLyricsPiPToggle(self); }

- (void)songChanged {
    ++_songGeneration;
    _speedPending = NO;
    // A finger may still be down. Show the new song's values, but reject the old gesture's callbacks.
    _shownSpeed = snappedSpeed(SGPlayerSpeed());
    _shownPitch = SGPlayerPitch();
    _shownReverb = SGPlayerReverb();
    [self refresh];
}

- (void)keepChanged {
    if (_speedPending) [self sendSpeed];
    SGPlayerSongSetKept(_keep.on);
    SGPlayFeedback(SGFeedbackDetent);
    [self refresh];
}

- (void)rowHighlight {
    _row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
}

- (void)rowUnhighlight {
    [UIView animateWithDuration:0.2 animations:^{ _row.backgroundColor = UIColor.clearColor; }];
}

- (void)placeInTable {
    UITableView *table = self.table;
    UIView *placed = self.inFooter ? table.tableFooterView : table.tableHeaderView;
    CGSize before = placed.bounds.size;
    SGSpeedPitchContainer *container = self.container;
    if (placed != self && (!container || placed != container)) {
        container.block = nil; // an obsolete wrapper must not lay out the block in its new owner
        container = nil;
        if (placed && placed.bounds.size.height > 0) {
            container = [[SGSpeedPitchContainer alloc] initWithFrame:placed.frame];
            container.nativeView = placed;
            container.block = self;
            container.table = table;
            container.inFooter = self.inFooter;
            [container addSubview:self];
        }
        self.container = container;
    }
    CGFloat width = table.bounds.size.width;
    self.frame = CGRectMake(0, container ? self.frame.origin.y : 0, width, [self heightOpen:sg_open]);
    UIView *host = container ?: self;
    if (container) {
        CGRect frame = container.frame;
        frame.size.width = width;
        container.frame = frame;
        [container layoutContent];
    }
    if (placed != host || !CGSizeEqualToSize(before, host.bounds.size)) {
        if (self.inFooter) table.tableFooterView = host;
        else table.tableHeaderView = host;
        [table invalidateIntrinsicContentSize];
    }
    // Assign the wrapper first: UITableView may remove its former native slot from its superview.
    if (container && container.nativeView.superview != container)
        [container insertSubview:container.nativeView atIndex:0];
}

- (void)toggle {
    sg_open = !sg_open;
    if (sg_open) [self refresh];
    [self fitSheetTo:sg_open ? self : nil focus:sg_open ? _speed : nil];
    SGLog(@"speed and pitch: speed and pitch %@, table %.0f tall showing %.0f", sg_open ? @"opened" : @"closed", self.table.contentSize.height, self.table.bounds.size.height);
}

// The block at the height its rows take now, the sheet's rows moving with it, then `part` of it scrolled to and VoiceOver
// moved to `focus`, where given.
- (void)fitSheetTo:(UIView *)part focus:(UIView *)focus {
    UITableView *table = self.table;
    animateOpen(^{
        [table beginUpdates];
        [self placeInTable];
        [self showValues];
        [self layoutIfNeeded];
        [table endUpdates];
    }, ^(BOOL finished) {
        if (part) [table scrollRectToVisible:[table convertRect:part.bounds fromView:part] animated:YES];
    });
    [table invalidateIntrinsicContentSize];
    UIView *sheet = table.superview;
    for (int i = 0; sheet && i < 4; i++, sheet = sheet.superview) [sheet setNeedsLayout];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, focus);
}

- (void)sendSpeed {
    _speedPending = NO;
    _speedSentAt = CACurrentMediaTime();
    SGPlayerEditSpeed(_shownSpeed);
}

- (void)sliderStarted:(UISlider *)slider {
    if (slider == _speed) _speedEdited = NO;
    objc_setAssociatedObject(slider, &kSliderSongGeneration, @(_songGeneration), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)sliderMoved:(UISlider *)slider {
    NSNumber *generation = objc_getAssociatedObject(slider, &kSliderSongGeneration);
    if (generation && generation.unsignedIntegerValue != _songGeneration) return;
    if (slider == _speed) {
        float speed = snappedSpeed(slider.value);
        if (speed == _shownSpeed) return;
        _speedEdited = YES;
        if (speed == 1 || _shownSpeed == 1) SGPlayFeedback(SGFeedbackDetent);
        _shownSpeed = speed;
        NSTimeInterval wait = kSpeedInterval - (CACurrentMediaTime() - _speedSentAt);
        if (wait <= 0) [self sendSpeed];
        else if (!_speedPending) {
            _speedPending = YES;
            NSUInteger generation = _songGeneration;
            __weak SGSpeedPitchView *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                SGSpeedPitchView *view = weakSelf;
                if (view && view->_speedPending && view->_songGeneration == generation) [view sendSpeed];
            });
        }
    } else if (slider == _reverb) {
        float amount = roundf(slider.value / kReverbStep) * kReverbStep;
        if (amount == _shownReverb) return;
        if (amount == 0 || _shownReverb == 0) SGPlayFeedback(SGFeedbackDetent);
        _shownReverb = amount;
        SGPlayerSetReverb(amount);
    } else {
        float pitch = roundf(slider.value);
        if (pitch == _shownPitch) return;
        if (pitch == 0 || _shownPitch == 0) SGPlayFeedback(SGFeedbackDetent);
        _shownPitch = pitch;
        SGPlayerEditPitch(pitch);
    }
    [self showValues];
}

- (void)sliderReleased:(UISlider *)slider {
    NSNumber *generation = objc_getAssociatedObject(slider, &kSliderSongGeneration);
    objc_setAssociatedObject(slider, &kSliderSongGeneration, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (generation && generation.unsignedIntegerValue != _songGeneration) return;
    if (slider == _speed) {
        if (_speedEdited && (_speedPending || snappedSpeed(SGPlayerSpeed()) != _shownSpeed)) [self sendSpeed];
        _speedEdited = NO;
        _speed.value = _shownSpeed = snappedSpeed(SGPlayerSpeed());
    } else if (slider == _reverb) {
        slider.value = _shownReverb;
    } else {
        slider.value = _shownPitch = SGPlayerPitch();
    }
    [self showValues];
}

- (void)resetReverb {
    _shownReverb = 0;
    SGPlayerSetReverb(0);
    [_reverb setValue:0 animated:YES];
    [self showValues];
}

- (void)animatedChanged {
    SGPlayerMenuSetAnimatedArtwork(_animated.on);
    SGPlayFeedback(SGFeedbackDetent);
}

- (void)followsChanged {
    SGSetPlayerPitchFollowsSpeed(_follows.on);
    SGPlayFeedback(SGFeedbackDetent);
    [self refresh];
}

- (void)resetSpeed {
    _shownSpeed = 1;
    [self sendSpeed];
    [_speed setValue:1 animated:YES];
    [self showValues];
}

- (void)resetPitch {
    _shownPitch = 0;
    SGPlayerEditPitch(0);
    [_pitch setValue:0 animated:YES];
    [self showValues];
}

@end

#pragma mark - the panel

// A popover, so it takes the system's glass and closes on a tap outside it. On iPhone a popover becomes a
// sheet unless its delegate says otherwise.
@interface SGSpeedPitchPanel : UIViewController
@end

@implementation SGSpeedPitchPanel
- (void)loadView {
    SGSpeedPitchView *block = [SGSpeedPitchView new];
    block.panelOnly = YES;
    self.view = block;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGPlayerStylePanel(self.view);
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    SGPlayerStylePanel(self.view);
}
@end

UIViewController *SGPlayerSpeedPitchPanelController(void) {
    SGSpeedPitchPanel *panel = [SGSpeedPitchPanel new];
    panel.preferredContentSize = CGSizeMake(SGPanelWidth, SGPanelTop() + [(SGSpeedPitchView *)panel.view panelHeight]);
    return panel;
}

void SGPlayerShowSpeedPitchPanel(UIView *from) {
    SGPresentPopover(SGPlayerSpeedPitchPanelController(), from);
}

#pragma mark - the player's more button

@interface SGMoreTapWatcher : NSObject <UIGestureRecognizerDelegate>
@end

@implementation SGMoreTapWatcher
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    // Observe the hit before Spotify handles it, without joining the button's gesture or
    // depending on Encore sending UIControlEventTouchDown.
    for (UIView *view = touch.view; view && view != recognizer.view; view = view.superview) {
        if ([view.accessibilityIdentifier isEqualToString:@"Context menu"]) {
            SGPlayerMenuMarkPlayers();
            break;
        }
    }
    return NO;
}
@end

#pragma mark - the menu

static void logStructure(UIView *view, int depth, NSMutableString *out) {
    if (depth > 6 || out.length > 3000) return;
    [out appendFormat:@"\n%*s%@ %@", depth * 2, "", NSStringFromClass(view.class), NSStringFromCGRect(view.frame)];
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:UITableViewCell.class]) {
            [out appendFormat:@"\n%*scell %@", (depth + 1) * 2, "", NSStringFromCGRect(child.frame)];
            continue;
        }
        logStructure(child, depth + 1, out);
    }
}

BOOL SGPlayerMenuIsPlayers(UIViewController *menu) {
    NSNumber *decided = objc_getAssociatedObject(menu, &kDecidedKey);
    if (decided) return decided.boolValue;
    // The tap is used up by the menu it opened, so a sheet that menu opens in turn is not taken for it.
    BOOL ours = sg_moreTappedAt && CACurrentMediaTime() - sg_moreTappedAt < kMenuAfterTap;
    if (ours) sg_moreTappedAt = 0;
    objc_setAssociatedObject(menu, &kDecidedKey, @(ours), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIViewController *presenter = menu.navigationController.presentingViewController ?: menu.presentingViewController;
    SGLog(@"speed and pitch: a context menu, %@ (tapped %d, presented by %@)", ours ? @"the player's" : @"not the player's", ours,
          presenter ? NSStringFromClass(presenter.class) : @"nothing");
    return ours;
}

void SGPlayerMenuMarkPlayers(void) {
    sg_moreTappedAt = CACurrentMediaTime();
}

#pragma mark - Spotify's rows

// The sheet keeps its spinner up until Spotify's rows are in, and they are in when every item factory
// has answered or run out of time: ContextMenuItemFactory holds a timer, and the timeout is the remote
// config's ios-feature-contextmenu-platform.timeout (SPTContextMenu_InternalImplProperties reads it
// between 1 and 60 s, 10 when the server says nothing). The block takes no part in that: it goes into
// the table's header once and stays, and a sheet that gets its rows seconds later shows them under it
// (harness/menu `loading`). So a menu that waits is timed from here, to tell a wait on Spotify's
// factories from a main thread kept busy: each check says how late it ran.
static NSInteger rowCount(UITableView *table) {
    NSInteger rows = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) rows += [table numberOfRowsInSection:section];
    return rows;
}

static BOOL spinning(UIView *view, int depth) {
    if ([view isKindOfClass:UIActivityIndicatorView.class]) return ((UIActivityIndicatorView *)view).isAnimating && !view.isHidden && view.alpha > 0.01;
    if (depth > 6) return NO;
    for (UIView *child in view.subviews) {
        if (spinning(child, depth + 1)) return YES;
    }
    return NO;
}

// Once, when the rows are first seen, and said only when they were late.
static void noteRows(UIViewController *menu, UITableView *table) {
    NSNumber *shownAt = objc_getAssociatedObject(menu, &kShownAtKey);
    if (!shownAt || objc_getAssociatedObject(menu, &kRowsInKey) || !table || rowCount(table) == 0) return;
    objc_setAssociatedObject(menu, &kRowsInKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSTimeInterval after = CACurrentMediaTime() - shownAt.doubleValue;
    if (after > 0.5) SGLog(@"speed and pitch: Spotify's rows came in %.1f s after the menu appeared", after);
}

static void watchRows(UIViewController *menu) {
    if (objc_getAssociatedObject(menu, &kShownAtKey)) return;
    objc_setAssociatedObject(menu, &kShownAtKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITableView *table = SGTableIn(menu.view, 5);
    if (table && rowCount(table)) {
        objc_setAssociatedObject(menu, &kRowsInKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    __weak UIViewController *weakMenu = menu;
    for (NSNumber *wait in @[@2, @6, @15, @40]) {
        CFTimeInterval due = CACurrentMediaTime() + wait.doubleValue;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *shown = weakMenu;
            if (!shown.viewIfLoaded.window || objc_getAssociatedObject(shown, &kRowsInKey)) return;
            UITableView *rows = SGTableIn(shown.view, 5);
            noteRows(shown, rows);
            if (objc_getAssociatedObject(shown, &kRowsInKey)) return;
            SGLog(@"speed and pitch: no rows of Spotify's %@ s after the menu appeared (this check ran %.2f s late), spinner %@, table %.0fx%.0f holding %.0f",
                  wait, CACurrentMediaTime() - due, spinning(shown.view, 0) ? @"spinning" : @"not spinning",
                  rows.bounds.size.width, rows.bounds.size.height, rows.contentSize.height);
        });
    }
}

static void install(UIViewController *menu) {
    UIView *root = menu.viewIfLoaded;
    if (!root || !SGPlayerMenuIsPlayers(menu)) return;
    // Shown as the system menu, whose own items are speed, pitch and reverb.
    if (SGPlayerMenuReplaced(menu)) return;
    UITableView *table = SGTableIn(root, 5);
    SGSpeedPitchView *block = objc_getAssociatedObject(menu, &kBlockKey);
    if (!table) {
        static int logged;
        if (logged++ < 3) SGLog(@"speed and pitch: no table in %@, speed and pitch left out", NSStringFromClass(menu.class));
        return;
    }
    CGFloat width = table.bounds.size.width;
    if (width <= 0) return;
    if (!block) {
        static BOOL described;
        if (!described) {
            described = YES;
            NSMutableString *structure = [NSMutableString string];
            logStructure(root, 0, structure);
            SGLog(@"speed and pitch: table %@ header %@ footer %@, structure:%@", NSStringFromClass(table.class),
                  table.tableHeaderView ? NSStringFromClass(table.tableHeaderView.class) : @"none",
                  table.tableFooterView ? NSStringFromClass(table.tableFooterView.class) : @"none", structure);
        }
        BOOL headerFree = !table.tableHeaderView || table.tableHeaderView.bounds.size.height < 1;
        block = [[SGSpeedPitchView alloc] initWithFrame:CGRectZero];
        [block addVideoMenu:menu];
        block.table = table;
        block.inFooter = !headerFree;
        objc_setAssociatedObject(menu, &kBlockKey, block, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [block placeInTable];
        return;
    }
    noteRows(menu, table);
    // A replaced native slot is composed too; repeat layouts keep exactly one block/container.
    block.table = table;
    [block placeInTable];
}

static void watchPlayerHeader(UIViewController *unit) {
    UIView *row = unit.viewIfLoaded;
    if (!row || objc_getAssociatedObject(row, &kWatchedKey)) return;
    SGMoreTapWatcher *watcher = [SGMoreTapWatcher new];
    objc_setAssociatedObject(row, &kWatchedKey, watcher, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITapGestureRecognizer *tap = [UITapGestureRecognizer new];
    tap.delegate = watcher;
    [row addGestureRecognizer:tap];
}

%hook _TtC20NowPlaying_ModesImpl18HeaderElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    watchPlayerHeader((UIViewController *)self);
}
%end

%hook _TtC32ReinventFree_ReinventFreeNpvImpl43ReinventFreeNavigationBarUnitViewController
- (void)viewDidLayoutSubviews {
    %orig;
    watchPlayerHeader((UIViewController *)self);
}
%end

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewDidLayoutSubviews {
    %orig;
    install((UIViewController *)self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    SGSpeedPitchView *block = objc_getAssociatedObject(self, &kBlockKey);
    [block refresh];
    if (block) watchRows((UIViewController *)self);
}
%end

%ctor {
    %init;
    dispatch_async(dispatch_get_main_queue(), ^{ SGSpeedPitchSongsStart(); });
    SGRequireClasses(@[@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController",
                       @"_TtC20NowPlaying_ModesImpl18HeaderElementsUnit",
                       @"_TtC32ReinventFree_ReinventFreeNpvImpl43ReinventFreeNavigationBarUnitViewController"]);
}
