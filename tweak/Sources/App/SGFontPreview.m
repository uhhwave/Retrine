#import "SGFontPreview.h"
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Fonts/FontLibrary.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGLastTrack.h"
#import "Native/NowPlayingBar/NowPlayingBar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"

@interface SGFontPreview () <SGPlayerStateObserver>
@end

@implementation SGFontPreview {
    BOOL _redesigned;
    BOOL _requestedFonts;
    UILabel *_heading;
    UIView *_bar, *_track, *_fill;
    UIImageView *_play, *_next, *_previous, *_like, *_device;
    UILabel *_titles[3], *_artists[3];
    UIImageView *_covers[3], *_more[2];
    SGShownTrack *_shown;
    CGFloat _progress;
}
@synthesize refreshFonts = _refreshFonts;

static const CGFloat kTop = 12, kHeading = 30, kEnd = 8, kSide = 12, kCover = 48;

static UILabel *line(UIView *parent, UIColor *ink) {
    UILabel *label = [UILabel new];
    label.textColor = ink;
    [parent addSubview:label];
    return label;
}

static UIImageView *picture(UIView *parent, NSString *symbol) {
    UIImageView *image = [UIImageView new];
    if (symbol) image.image = [UIImage systemImageNamed:symbol];
    image.tintColor = UIColor.whiteColor;
    image.contentMode = symbol ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    image.clipsToBounds = YES;
    [parent addSubview:image];
    return image;
}

- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _redesigned = SGRedesignedUIStored();
    self.backgroundColor = _redesigned ? UIColor.blackColor : SGColorRGB(0x121212);
    self.layer.cornerRadius = 18;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _heading = line(self, UIColor.whiteColor);
    _heading.text = SGL(@"settings.font.recent", @"Recently played");
    UIView *content;
    if (_redesigned) {
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
        glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _bar = glass;
        content = glass.contentView;
    } else {
        _bar = content = [UIView new];
        _bar.backgroundColor = SGColorRGB(0x283744);
    }
    _bar.clipsToBounds = YES;
    [self addSubview:_bar];
    for (NSUInteger i = 0; i < 3; i++) {
        UIView *parent = i == 2 ? content : self;
        _titles[i] = line(parent, UIColor.whiteColor);
        _artists[i] = line(parent, [UIColor colorWithWhite:1 alpha:0.7]);
        _covers[i] = picture(parent, nil);
        if (i < 2) _more[i] = picture(self, @"ellipsis");
    }
    _titles[0].textColor = SGAccentMark();
    _device = picture(content, @"hifispeaker");
    _play = picture(content, @"play.fill");
    _next = picture(content, @"forward.fill");
    _previous = picture(content, @"backward.fill");
    _like = picture(content, @"heart");
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.25];
    _fill = [UIView new];
    _fill.backgroundColor = UIColor.whiteColor;
    [_track addSubview:_fill];
    [content addSubview:_track];
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fontsChanged:) name:SGFontLibraryChangedNotification object:nil];
    return self;
}

- (void)fontsChanged:(NSNotification *)note {
    if (self.window && _refreshFonts) _refreshFonts();
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) return;
    if (!_requestedFonts) {
        _requestedFonts = YES;
        SGFontLibraryRegisterInstalled();
        SGRegisterCustomFontAsync();
    }
    __weak SGFontPreview *weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weak fontsChanged:nil]; });
    [self playerStateDidChange:SGPlayerState()];
}

- (void)showCover:(UIImage *)cover forTrack:(SGShownTrack *)track {
    if (track == _shown && cover) _covers[0].image = _covers[2].image = cover;
}

- (void)showEarlier:(SGPlay *)song forTrack:(SGShownTrack *)track {
    if (track != _shown || !song) return;
    _titles[1].text = song.title;
    _artists[1].text = song.artist;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!self.window) return;
    SGShownTrack *now = SGShownTrackNow();
    _progress = now.current && state.duration > 0 ? state.position / state.duration : 0;
    _play.image = [UIImage systemImageNamed:now.current && !state.isPaused ? @"pause.fill" : @"play.fill"];
    [self setNeedsLayout];
    if (_shown && [_shown.uri isEqual:now.uri] && [_shown.artworkURL isEqual:now.artworkURL]) return;
    _shown = now;
    _titles[0].text = _titles[2].text = now.title ?: SGL(@"settings.font.sample.title", @"Midnight Drive");
    _artists[0].text = _artists[2].text = now.artist ?: SGL(@"settings.font.sample.artist", @"Nova Harbor");
    _titles[1].text = SGL(@"settings.font.previous.title", @"Paper Planes at Dawn");
    _artists[1].text = SGL(@"settings.font.previous.artist", @"The Quiet Rooms");
    _covers[1].image = SGPlaceholderArtwork(UIColor.systemOrangeColor);
    _covers[0].image = _covers[2].image = SGPlaceholderArtwork(SGGreen());
    __weak SGFontPreview *weak = self;
    if (now) SGShownTrackArtwork(now, ^(UIImage *cover) { [weak showCover:cover forTrack:now]; });
    NSArray<SGPlay *> *snapshot = SGListeningLog().plays;
    if (!snapshot.count) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        SGPlay *latest = nil;
        for (SGPlay *play in snapshot) {
            if (play.title.length && play.end > latest.end && ![play.uri isEqual:now.uri] && ![play.title isEqual:now.title]) latest = play;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [weak showEarlier:latest forTrack:now]; });
    });
}

- (void)showFont:(UIFont *(^)(CGFloat, BOOL))make {
    _heading.font = make(_redesigned ? 22 : 20, YES);
    _titles[0].font = _titles[1].font = make(_redesigned ? 17 : 16, NO);
    _titles[2].font = make(_redesigned ? 15 : 13, _redesigned);
    _artists[0].font = _artists[1].font = _artists[2].font = make(13, NO);
}

- (CGFloat)rowHeight { return _redesigned ? 56 : 64; }
- (CGFloat)barHeight { return _redesigned && SGFlag(SGRKeyBarCompact, SGRBarCompactByDefault(self.window)) ? 48 : 56; }

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width, kTop + kHeading + 2 * self.rowHeight + 2 * kEnd + self.barHeight);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, row = self.rowHeight, height = self.barHeight;
    CGFloat y = kTop + kHeading, left = 2 * kSide + kCover;
    _heading.frame = CGRectMake(kSide, kTop, width - 2 * kSide, kHeading);
    for (NSUInteger i = 0; i < 2; i++) {
        _covers[i].frame = CGRectMake(kSide, y + (row - kCover) / 2, kCover, kCover);
        _covers[i].layer.cornerRadius = _redesigned ? 6 : 4;
        _titles[i].frame = CGRectMake(left, y + row / 2 - 20, width - left - 44, 21);
        _artists[i].frame = CGRectMake(left, y + row / 2 + 2, width - left - 44, 18);
        _more[i].frame = CGRectMake(width - kSide - 18, y + row / 2 - 9, 18, 18);
        y += row;
    }
    _bar.frame = CGRectMake(8, y + kEnd, width - 16, height);
    _bar.layer.cornerRadius = _redesigned ? height / 2 : 8;
    BOOL circle = _redesigned && SGInt(SGRKeyBarArtworkShape, SGRBarDefaultArtworkShape(self.window)) == SGRBarArtworkShapeCircle;
    CGFloat cover = height - 16;
    _covers[2].frame = CGRectMake(8, 8, cover, cover);
    _covers[2].layer.cornerRadius = circle ? cover / 2 : _redesigned ? 6 : 4;
    CGFloat end = _bar.bounds.size.width - 16;
    SGRBarControls controls = SGRBarFullControls();
    _next.hidden = !_redesigned || !SGRBarFullHasNext(controls);
    _previous.hidden = !_redesigned || controls != SGRBarPreviousPlayNext;
    _like.hidden = !_redesigned || controls != SGRBarPlayLike;
    _device.hidden = _redesigned ? SGEnabled(SGRHideBarConnect) : SGHidden(SGHideBarConnect);
    for (UIImageView *button in @[_next, _play, _previous, _like, _device]) {
        if (button.hidden) continue;
        button.frame = CGRectMake(end - 20, height / 2 - 10, 20, 20);
        end -= 36;
    }
    left = cover + 16;
    _artists[2].hidden = _redesigned && SGInt(SGRKeyBarArtists, SGRBarArtistsAll) == SGRBarArtistsNone;
    _titles[2].frame = CGRectMake(left, height / 2 - (_artists[2].hidden ? 9 : 18), end - left, 18);
    _artists[2].frame = CGRectMake(left, height / 2, end - left, 18);
    _track.hidden = SGHidden(_redesigned ? SGRHideBarProgress : SGHideBarProgress);
    CGFloat inset = _redesigned ? 24 : 8;
    _track.frame = CGRectMake(inset, height - (_redesigned ? 4 : 2), _bar.bounds.size.width - 2 * inset, 2);
    _fill.frame = CGRectMake(0, 0, _track.bounds.size.width * _progress, 2);
    if (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) {
        for (UIView *parent in @[self, _play.superview, _track]) for (UIView *child in parent.subviews) {
            child.center = CGPointMake(parent.bounds.size.width - child.center.x, child.center.y);
        }
    }
}
@end
