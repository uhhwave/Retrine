// The action row's controls: the Play capsule and the button that stands in for one of Spotify's.
//
// Both are drawn from what Spotify's own button shows, and neither keeps state of its own. The glyph is
// looked for past what is hidden behind it -- a play button's glow ring is a hidden view holding an image
// of its own, and taken for the glyph it put a soft green ring in the capsule (device, 2026-09-17) -- and
// it is watched afterward, because Spotify swaps play for pause without laying the header out again.
#import "Core/SGCore.h"
#import "SGRActionRow.h"
#import "SGRSideways.h"
#import "SGRField.h"
#import "SGRGlass.h"
#import "SGRRestyle.h"
#import "SGRTokens.h"
#import "SGRAccent.h"
#import "SGRDownload.h"
#import "SGRHeaderInfo.h"
#import "SGRHeaderLayout.h"
#import "SGRBarTitle.h"
#import "SGRPalette.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Player/Player.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"
// The capsule: the glyph is Spotify's own 48pt canvas with the triangle small in the middle of it, so the
// lead is short and the gap to the word comes out of the canvas itself.
static const CGFloat kGlyphSide = 44, kCapsuleLead = 4, kCapsuleTrail = 20;
static const CGFloat kRoundSymbolShare = 0.42, kPlaySymbolPoints = 18;
// The mirrored glyph, the size Spotify draws one inside a 48pt round button.
static const CGFloat kMirrorGlyph = 24;

static char kCapsuleGlassKey, kMirrorGlassKey;

// The glyph Spotify's button draws: an image view of the button's own size that nothing hidden is in the
// way of. `side` is the size to match, 0 for any image view that is showing.
static UIImageView *glyphIn(UIView *button, CGFloat side, UIImageView *excluding) {
    return (UIImageView *)SGFirstView(button, ^BOOL(UIView *v) {
        if (v == excluding || ![v isKindOfClass:UIImageView.class] || !((UIImageView *)v).image) return NO;
        if (side > 0 && (fabs(v.bounds.size.width - side) > 2 || fabs(v.bounds.size.height - side) > 2)) return NO;
        for (UIView *up = v; up && up != button; up = up.superview) {
            if (up.hidden || up.alpha <= 0.01) return NO;
        }
        return YES;
    });
}

static NSString *wordIn(UIView *button) {
    __block NSString *word = nil;
    SGFirstView(button, ^BOOL(UIView *v) {
        if (v.accessibilityLabel.length) word = v.accessibilityLabel;
        return word != nil;
    });
    return word;
}

static id stringsAsset(NSBundle *bundle, NSString *asset) {
    NSData *data = bundle ? [[NSDataAsset alloc] initWithName:asset bundle:bundle].data : nil;
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

NSDictionary<NSString *, NSSet<NSString *> *> *SGRSpotifyControlWords(void) {
    static NSDictionary *words;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [NSBundle.mainBundle URLForResource:@"SPTStrings" withExtension:@"bundle"];
        NSBundle *bundle = url ? [NSBundle bundleWithURL:url] : nil;
        NSArray *keys = stringsAsset(bundle, @"_i18n.KEYS");
        NSDictionary *files = stringsAsset(bundle, @"_i18n.INDEX");
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        for (NSString *language in [NSBundle.mainBundle.preferredLocalizations arrayByAddingObject:@"en"]) {
            NSString *file = [files isKindOfClass:NSDictionary.class] ? files[language] : nil;
            NSArray *values = stringsAsset(bundle, [@"_i18n." stringByAppendingString:file ?: language]);
            if (![keys isKindOfClass:NSArray.class] || ![values isKindOfClass:NSArray.class]) continue;
            for (NSString *key in @[@"ShuffleButtonOff", @"ShuffleButtonOn", @"ShuffleButtonOnSmartShuffle",
                                    @"AccessibilityPlay", @"AccessibilityPause", @"AccessibilityShufflePlay"]) {
                NSUInteger i = [keys indexOfObject:[@"encore:sEncore" stringByAppendingString:key]];
                if (i >= values.count || ![values[i] isKindOfClass:NSString.class] || ![values[i] length]) continue;
                if (!found[key]) found[key] = [NSMutableSet set];
                [found[key] addObject:values[i]];
            }
        }
        words = found;
    });
    return words;
}

BOOL SGRPlayButtonPlaying(UIView *button, BOOL *playing) {
    static Class playButton;
    static ptrdiff_t offset = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        playButton = NSClassFromString(@"_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView");
        Ivar ivar = playButton ? class_getInstanceVariable(playButton, "isPlaying") : NULL;
        if (ivar) offset = ivar_getOffset(ivar);
        SGLog(@"redesign kit: PlayButtonView isPlaying %@", ivar ? [NSString stringWithFormat:@"at %td", offset] : @"missing");
    });
    if (offset < 0 || ![button isKindOfClass:playButton]) {
        NSString *label = button.accessibilityLabel;
        if (!label) return NO;
        NSDictionary *words = SGRSpotifyControlWords();
        BOOL showsPause = [words[@"AccessibilityPause"] containsObject:label];
        if (!showsPause && ![words[@"AccessibilityPlay"] containsObject:label] &&
            ![words[@"AccessibilityShufflePlay"] containsObject:label]) return NO;
        if (playing) *playing = showsPause;
        return YES;
    }
    if (playing) *playing = *((const uint8_t *)(__bridge const void *)button + offset) != 0;
    return YES;
}

// The capsule's word, made again only when the text size changes: the header feeds the capsule on every step of its collapse.
static UIFont *capsuleFont(void) {
    static UIFont *font;
    static UIContentSizeCategory madeFor;
    UIContentSizeCategory category = UIApplication.sharedApplication.preferredContentSizeCategory;
    if (!font || ![category isEqualToString:madeFor]) {
        font = SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, UIContentSizeCategoryExtraExtraExtraLarge);
        madeFor = category;
    }
    return font;
}

// A mirror looks as enabled as the button it stands in for, and says so to accessibility: dimmed, with the
// not-enabled trait. It is never disabled as a control, because Spotify enables and disables a button with no
// pass here and a mirror that cannot be tapped could never hear that the source is back. Every tap reads the
// source (feedFrom:) before it fires, which is what clears the dim.
static const CGFloat kDisabledAlpha = 0.4;
// What a mirror draws is this opaque: dimmed while it says it is not enabled.
static CGFloat enabledAlpha(UIControl *mirror) {
    return mirror.accessibilityTraits & UIAccessibilityTraitNotEnabled ? kDisabledAlpha : 1;
}
static void refreshAfterTap(dispatch_block_t refresh) {
    for (NSNumber *delay in @[@0.3, @1.0])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), refresh);
}
// `drawn` nil: the caller dims what it draws itself, from enabledAlpha.
static void takeEnabled(UIControl *mirror, UIView *source, NSArray<UIView *> *drawn) {
    BOOL enabled = SGRSourceEnabled(source);
    if (!(mirror.accessibilityTraits & UIAccessibilityTraitNotEnabled) == enabled) return;
    mirror.accessibilityTraits = enabled ? UIAccessibilityTraitButton : UIAccessibilityTraitButton | UIAccessibilityTraitNotEnabled;
    for (UIView *view in drawn) view.alpha = enabledAlpha(mirror);
}

#pragma mark - the Play capsule

static NSInteger playRGB(UIColor *color) {
    CGFloat r, g, b;
    if (![color getRed:&r green:&g blue:&b alpha:NULL]) return 0;
    return (lround(MIN(1, MAX(0, r))*255)<<16) | (lround(MIN(1, MAX(0, g))*255)<<8) | lround(MIN(1, MAX(0, b))*255);
}

static UIColor *playColor(NSInteger rgb) {
    return SGRNonTokenRGB((rgb >> 16) / 255., ((rgb >> 8) & 255) / 255., (rgb & 255) / 255.);
}

@implementation SGRPlayCapsule {
    UIImageView *_glyph;
    UILabel *_title;
    __weak UIImageView *_watchedGlyph;
    UIImage *_takenGlyph;
    BOOL _usesSymbol, _showsPause;
    CGFloat _symbolPoints;
    UIColor *_modeInk, *_whiteFillInk;
    NSArray *_modeColors;
    NSInteger _whiteFillKey;
    CALayer *_cutMask;
    CGSize _cutSize;
    CGFloat _cutScale;
    UIImage *_cutGlyph;
    CGRect _cutGlyphFrame;
    UIViewContentMode _cutGlyphMode;
    NSString *_cutWord;
    UIFont *_cutFont;
    CGRect _cutWordFrame;
    // Every word shown for the source, and the width they and Spotify's Play and Pause ask for in `_fitFont` (0 until
    // measured): sgr_width.
    NSMutableSet<NSString *> *_words;
    UIFont *_fitFont;
    CGFloat _fitWidth;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _glyph = [UIImageView new];
    _glyph.contentMode = UIViewContentModeScaleAspectFit;
    _glyph.userInteractionEnabled = NO;
    [self addSubview:_glyph];

    _title = [UILabel new];
    _title.userInteractionEnabled = NO;
    _title.adjustsFontSizeToFitWidth = YES;
    _title.minimumScaleFactor = 0.75;
    [self addSubview:_title];

    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(sgr_down) forControlEvents:UIControlEventTouchDown];
    [self addTarget:self action:@selector(sgr_up) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self addTarget:self action:@selector(sgr_tap) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

// The width the word showing asks for.
- (CGFloat)sgr_wordWidth {
    [_title sizeToFit];
    return kCapsuleLead + kGlyphSide + ceil(_title.bounds.size.width) + kCapsuleTrail;
}

// Measured once per set of words and font: the header asks on every step of its collapse.
- (CGFloat)sgr_width {
    UIFont *font = _title.font ?: capsuleFont();
    if (_fitWidth > 0 && [font isEqual:_fitFont]) return _fitWidth;
    NSDictionary<NSString *, NSSet<NSString *> *> *spotify = self.wordOnly ? nil : SGRSpotifyControlWords();
    NSMutableSet<NSString *> *words = [NSMutableSet setWithSet:_words ?: [NSSet set]];
    for (NSString *key in @[@"AccessibilityPlay", @"AccessibilityPause"]) {
        if (spotify[key]) [words unionSet:spotify[key]];
    }
    CGFloat widest = 0;
    for (NSString *word in words) widest = MAX(widest, ceil([word sizeWithAttributes:@{NSFontAttributeName: font}].width));
    _fitFont = font;
    _fitWidth = (self.wordOnly ? kCapsuleTrail : kCapsuleLead + kGlyphSide) + widest + kCapsuleTrail;
    return _fitWidth;
}

// The wide word reaches into highlights and bevels outside the player's central glyph.
// Keep the mode's ink, bringing only stops that would wash out the word into range.
- (void)sgr_adjustPlate {
    // Leave room for sRGB interpolation between stops, especially Tokyo Stereo's orange and steel.
    CGFloat y = SGLuminanceRGB(playRGB(_modeInk)), ratio = SGRIncreaseContrast() ? 7.3 : 4.8;
    BOOL lighter = y + .05 < sqrt(1.05 * .05);
    CGFloat limit = (y + .05) * (lighter ? ratio : 1 / ratio) - .05;
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:_modeColors.count];
    for (id stop in _modeColors) {
        NSInteger rgb = playRGB([UIColor colorWithCGColor:(__bridge CGColorRef)stop]);
        [colors addObject:(id)playColor(SGConstrainRGB(rgb, lighter, limit)).CGColor];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _modePlate.colors = colors;
    [CATransaction commit];
}

- (void)installModePlate:(CAGradientLayer *)plate ink:(UIColor *)ink {
    _modePlate = plate;
    _modeInk = ink;
    _modeColors = plate.colors;
    [self sgr_adjustPlate];
    [self setNeedsLayout];
}

- (BOOL)sgr_usesPlate {
    return _modePlate && self.fillColor && !self.cutOut && !self.wordOnly && !self.systemGlyph;
}

- (void)refreshInk {
    UIColor *content = self.contentColor ?: SGRThemeForPage(@"detail").accent ?: SGRAccent();
    if ([self sgr_usesPlate]) content = _modeInk;
    else if (!self.cutOut && [self.fillColor isEqual:UIColor.whiteColor]) {
        // A live accent can change RGB without changing object identity. Cache the
        // resolved value, since the same button is fed on every scroll step.
        NSInteger rgb = playRGB(content);
        BOOL increased = SGRIncreaseContrast();
        NSInteger key = rgb | (increased << 24);
        if (!_whiteFillInk || _whiteFillKey != key) {
            _whiteFillKey = key;
            NSInteger safe = SGConstrainRGB(rgb, NO, 1.05 / (increased ? 7 : 4.5) - .05);
            _whiteFillInk = safe == rgb && self.contentColor ? content : playColor(safe);
        }
        content = _whiteFillInk;
    }
    if (![_title.textColor isEqual:content]) _title.textColor = content;
    if (![_glyph.tintColor isEqual:content]) _glyph.tintColor = content;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    BOOL usePlate = [self sgr_usesPlate];
    if (usePlate) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (!_modePlate.superlayer) [self.layer insertSublayer:_modePlate atIndex:0];
        _modePlate.frame = bounds;
        [CATransaction commit];
    } else if (_modePlate.superlayer) [_modePlate removeFromSuperlayer];
    [self refreshInk];
    if (self.fillColor) {
        UIColor *fill = usePlate ? UIColor.clearColor : self.fillColor;
        if (![self.backgroundColor isEqual:fill]) self.backgroundColor = fill;
        self.layer.cornerRadius = usePlate ? _modePlate.cornerRadius : bounds.size.height / 2;
        self.layer.cornerCurve = kCACornerCurveContinuous;
    } else {
        SGRGlassCapsuleInside(self, &kCapsuleGlassKey, bounds.size, YES);
    }
    CGFloat glyph = kGlyphSide;
    if (_usesSymbol) {
        // Draw at native size so the mask and UIImageView use the same symbol rasterization.
        CGFloat points = self.round ? round(bounds.size.height * kRoundSymbolShare) : kPlaySymbolPoints;
        if (_symbolPoints != points) {
            _symbolPoints = points;
            UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:points weight:UIImageSymbolWeightBold];
            _glyph.image = [UIImage systemImageNamed:_showsPause ? @"pause.fill" : @"play.fill" withConfiguration:config];
        }
    }
    CGFloat lead = self.round ? round((bounds.size.width - glyph) / 2)
                              : kCapsuleLead + MAX(0, round((bounds.size.width - [self sgr_wordWidth]) / 2));
    _glyph.frame = CGRectMake(lead, round((bounds.size.height - glyph) / 2), glyph, glyph);
    // Spotify's glyph comes on a 48pt canvas and is scaled down into the frame; one drawn tight is shown at
    // its own size instead of blown up to fill it.
    CGSize image = _glyph.image.size;
    UIViewContentMode mode = image.width <= glyph && image.height <= glyph ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
    if (_glyph.contentMode != mode) _glyph.contentMode = mode;
    if (_title.hidden != self.round) _title.hidden = self.round;
    if (!self.round) {
        [_title sizeToFit];
        CGSize text = _title.bounds.size;
        _title.frame = CGRectMake(CGRectGetMaxX(_glyph.frame), round((bounds.size.height - text.height) / 2),
                                  MAX(0, bounds.size.width - kCapsuleTrail - CGRectGetMaxX(_glyph.frame)), text.height);
        if (self.wordOnly) _title.frame = CGRectMake(0, _title.frame.origin.y, bounds.size.width, text.height);
        else if (_glyph.image && _title.frame.size.width < floor(text.width * _title.minimumScaleFactor)) {
            _title.hidden = YES;
            _glyph.center = CGPointMake(CGRectGetMidX(bounds), _glyph.center.y);
        } else if (SGRRightToLeft(self)) {
            for (UIView *part in @[_glyph, _title]) {
                CGRect frame = part.frame;
                frame.origin.x = bounds.size.width - CGRectGetMaxX(frame);
                part.frame = frame;
            }
        }
    }
    [self sgr_cut];
}

- (void)setWordOnly:(BOOL)wordOnly {
    if (_wordOnly == wordOnly) return;
    _wordOnly = _glyph.hidden = wordOnly;
    _source = nil;
    _glyph.image = _takenGlyph = nil;
    _title.text = self.accessibilityLabel = nil;
    _title.textAlignment = wordOnly ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    _fitWidth = 0;
    [self setNeedsLayout];
}

- (void)setSystemGlyph:(BOOL)systemGlyph {
    if (_systemGlyph == systemGlyph) return;
    _systemGlyph = systemGlyph;
    [self setNeedsLayout];
}

- (void)setFillColor:(UIColor *)fillColor {
    if (fillColor == _fillColor || [fillColor isEqual:_fillColor]) return;
    _fillColor = [fillColor copy];
    [self setNeedsLayout];
}

- (void)setCutOut:(BOOL)cutOut {
    if (_cutOut == cutOut) return;
    _cutOut = cutOut;
    [self setNeedsLayout];
}

// Into a window of another scale (the first one, from none): the mask is drawn again at it.
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (_cutMask && previous.displayScale != self.traitCollection.displayScale) [self setNeedsLayout];
    if (previous.accessibilityContrast != self.traitCollection.accessibilityContrast) {
        if (_modePlate) [self sgr_adjustPlate];
        [self refreshInk];
    }
}
// The mask that cuts the glyph and the word out of the fill, drawn again only when something it is drawn from changed
// (the fill's color is not one: the mask is alpha alone); with cutOut off or no fill, the mask goes and they are painted.
- (void)sgr_cut {
    if (!self.cutOut || !self.fillColor) {
        if (!_cutMask) return;
        if (self.layer.mask == _cutMask) self.layer.mask = nil;
        _cutMask = nil;
        [self sgr_paintDrawn];
        return;
    }
    CGSize size = self.bounds.size;
    CGFloat scale = self.traitCollection.displayScale;
    NSString *word = _title.hidden ? nil : _title.text;
    BOOL wordSame = word ? [word isEqualToString:_cutWord] && [_title.font isEqual:_cutFont] && CGRectEqualToRect(_title.frame, _cutWordFrame)
                         : !_cutWord;
    if (_cutMask && wordSame && CGSizeEqualToSize(size, _cutSize) && scale == _cutScale && _glyph.image == _cutGlyph
        && CGRectEqualToRect(_glyph.frame, _cutGlyphFrame) && _glyph.contentMode == _cutGlyphMode) return;
    _cutSize = size;
    _cutScale = scale;
    _cutGlyph = _glyph.image;
    _cutGlyphFrame = _glyph.frame;
    _cutGlyphMode = _glyph.contentMode;
    _cutWord = word;
    _cutFont = _title.font;
    _cutWordFrame = _title.frame;
    UIImage *mask = SGRCutOutMask(self, self.bounds, _glyph, _title);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!_cutMask) _cutMask = [CALayer layer];
    _cutMask.frame = self.bounds;
    _cutMask.contents = (__bridge id)mask.CGImage;
    _cutMask.contentsScale = mask.scale;
    if (self.layer.mask != _cutMask) self.layer.mask = _cutMask;
    [CATransaction commit];
    [self sgr_paintDrawn];
}

// The glyph and the word painted, as enabled as the source; cut out, they paint nothing and the cut fill takes the dim.
- (void)sgr_paintDrawn {
    CGFloat alpha = enabledAlpha(self), painted = _cutMask ? 0 : alpha;
    if (_glyph.alpha != painted) _glyph.alpha = painted;
    if (_title.alpha != painted) _title.alpha = painted;
    if (!_cutMask || _cutMask.opacity == alpha) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _cutMask.opacity = alpha;
    [CATransaction commit];
}

- (void)feedFrom:(UIView *)source {
    if (!source) return;
    if (source != _source) {
        _words = [NSMutableSet set];
        _fitWidth = 0;
    }
    _source = source;
    takeEnabled(self, source, nil);
    [self sgr_paintDrawn];

    NSString *word = wordIn(source);
    // The disc is as tall as the button, not always as wide: Liked Songs' is 80x48 with the 48pt disc at
    // x=16 (trees/continuous/1.txt, 2026-09-18), and matched by width the capsule drew no glyph at all.
    CGSize size = source.bounds.size;
    UIImageView *glyph = glyphIn(source, MIN(size.width, size.height), nil);

    UIFont *font = capsuleFont();
    if (![_title.font isEqual:font]) {
        _title.font = font;
        // The word cut out at its new size.
        if (self.cutOut) [self setNeedsLayout];
    }
    [self refreshInk];
    if (word && ![_title.text isEqualToString:word]) {
        _title.text = word;
        self.accessibilityLabel = word;
        [self setNeedsLayout];
    }
    // The header sizes the capsule to every word it can show ("Play", "Pause", "Shuffle Play" with shuffle on): one it
    // has not seen yet may widen it.
    if (word && ![_words containsObject:word]) {
        [_words addObject:word];
        _fitWidth = 0;
        [self.superview setNeedsLayout];
    }

    BOOL playing;
    if (self.systemGlyph && SGRPlayButtonPlaying(source, &playing)) {
        if (!_usesSymbol || playing != _showsPause) {
            _usesSymbol = YES;
            _showsPause = playing;
            _takenGlyph = nil;
            _symbolPoints = 0;
            [self setNeedsLayout];
        }
    } else if (glyph.image && _takenGlyph != glyph.image) {
        _usesSymbol = NO;
        _takenGlyph = glyph.image;
        _glyph.image = [glyph.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        // Play turned pause: the cut follows, its content mode with it.
        if (self.cutOut || self.systemGlyph) [self setNeedsLayout];
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            SGLog(@"redesign kit: play glyph %@ from %@, word \"%@\"", NSStringFromCGSize(glyph.image.size),
                  NSStringFromClass(glyph.class), word);
        });
    }
    // Play becomes pause without the header laying out again. Watched per glyph view rather than once for
    // good, so a glyph Spotify hands to another button reports to the button it is in now.
    if (glyph && glyph != _watchedGlyph) {
        _watchedGlyph = glyph;
        __weak SGRPlayCapsule *weakSelf = self;
        __weak UIView *weakSource = source;
        SGRObserveImage(glyph, ^(UIImageView *view) {
            if (weakSource && weakSelf.source == weakSource) [weakSelf feedFrom:weakSource];
        });
    }
}

- (void)sgr_down {
    if ([objc_getAssociatedObject(self, &kCapsuleGlassKey) isKindOfClass:SGLegacyGlassView.class]) return;
    SGRAnimate(SGRMotionPress, ^{ self.transform = CGAffineTransformMakeScale(0.94, 0.94); }, nil);
}

- (void)sgr_up {
    SGRAnimate(SGRMotionPress, ^{ self.transform = CGAffineTransformIdentity; }, nil);
}

- (void)sgr_tap {
    [self feedFrom:self.source];
    SGRActivate(self.source);
    if (self.wordOnly) {
        [self feedFrom:self.source];
        __weak SGRPlayCapsule *weak = self;
        refreshAfterTap(^{ if (weak.wordOnly) [weak feedFrom:weak.source]; });
    }
}

@end

#pragma mark - a button standing in for Spotify's

// Whether a button that marks "on" with a small dot under its glyph (Encore's shuffle, a 4pt round view it
// hides while off) is on. `found` says whether the button has such a dot at all.
static BOOL indicatorOn(UIView *button, BOOL *found) {
    __block UIView *dot = nil;
    SGFirstView(button, ^BOOL(UIView *v) {
        if (v == button || [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UILabel.class]) return NO;
        CGSize size = v.bounds.size;
        if (size.width < 2 || size.width > 8 || size.height < 2 || size.height > 8) return NO;
        CGColorRef paint = v.layer.backgroundColor;
        if (paint && CGColorGetAlpha(paint) > 0.5) dot = v;
        return dot != nil;
    });
    if (found) *found = dot != nil;
    for (UIView *up = dot; up && up != button; up = up.superview) {
        if (up.hidden || up.alpha <= 0.01) return NO;
    }
    return dot != nil;
}

@interface SGRMirrorButton ()
// For the pinned pair (SGRPinnedDownload): one glass capsule under download and ⋯. Positive, the button's
// glass runs that much further toward the trailing side, under the button beside it (download carries the
// capsule, being under ⋯ so that ⋯'s glyph is above the glass, not taken into it); negative, the button draws no
// glass of its own (⋯, its half drawn by download's). 0, the default, is the button's own circle. While it is
// not 0 a press scales only the glyph, so the capsule both share stays still.
@property (nonatomic) CGFloat sgr_glassReach;
// The reach runs to the left instead: on a page laid out right to left, where ⋯ is pinned in the left corner and
// download on its right (SGRPinnedDownload). Set by whoever places the pair, from the page's own direction.
@property (nonatomic) BOOL sgr_glassReachesLeft;
// The page whose pinned ⋯ this is (SGRPinnedMore), nil on every other button: its tap claims that page for the sheet
// coming up, wherever the button is drawn (SGRHeaderInfo takes it beside the cover). Weak, as the page holds the button.
@property (nonatomic, weak) UIView *sgr_pinnedPage;
@end

@interface SGRPinnedTitle : NSObject
@property (nonatomic, weak) UIView *page, *layoutHost;
@end
@implementation SGRPinnedTitle @end

static char kPinnedTitleKey, kFittedFrameKey;

static SGRPinnedTitle *pinnedTitleOn(id owner) {
    SGRPinnedTitle *state = objc_getAssociatedObject(owner, &kPinnedTitleKey);
    if (!state) {
        state = [SGRPinnedTitle new];
        objc_setAssociatedObject(owner, &kPinnedTitleKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void invalidatePinnedTitle(UIView *page) {
    SGRPinnedTitle *state = objc_getAssociatedObject(page, &kPinnedTitleKey);
    [state.layoutHost setNeedsLayout];
}

// The bar can outlive its page. Keep the handoff on the page and restore a reused label.
@interface SGRDetailTitle : NSObject
@property (nonatomic, weak) UIView *local, *navigation;
@property (nonatomic, weak) SGRHeaderInfo *info;
@property (nonatomic, weak) UILabel *compact;
@property (nonatomic) CGFloat progress;
@end

static char kDetailKey, kOriginalAlphaKey, kControlOwnerKey, kOriginalAccessibilityKey;
static NSHashTable<SGRDetailTitle *> *sg_detailTitles;

static void revealTitle(UIView *title, CGFloat alpha) {
    if (!title) return;
    if (!objc_getAssociatedObject(title, &kOriginalAlphaKey)) {
        objc_setAssociatedObject(title, &kOriginalAlphaKey, @(title.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(title, &kOriginalAccessibilityKey, @(title.accessibilityElementsHidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    title.accessibilityElementsHidden = alpha == 0;
    if (title.alpha != alpha) [UIView performWithoutAnimation:^{ title.alpha = alpha; }];
}

static void releaseTitle(UIView *title) {
    NSNumber *original = objc_getAssociatedObject(title, &kOriginalAlphaKey);
    if (!original) return;
    title.alpha = original.doubleValue;
    title.accessibilityElementsHidden = [objc_getAssociatedObject(title, &kOriginalAccessibilityKey) boolValue];
    objc_setAssociatedObject(title, &kOriginalAccessibilityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(title, &kOriginalAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@implementation SGRDetailTitle
- (void)update {
    CGFloat alpha = !_compact && SGEnabled(SGRKeyPageTitleWhenScrolled) ? _progress : 0;
    revealTitle(_navigation, alpha);
    revealTitle(_local, alpha);
}
@end

void SGRRefreshPinnedTitles(void) {
    for (SGRDetailTitle *state in sg_detailTitles) {
        if (state.info) [state.info clipUnderTopBar];
        else [state update];
    }
}

static SGRDetailTitle *detailTitle(UIView *page) {
    SGRDetailTitle *state = objc_getAssociatedObject(page, &kDetailKey);
    if (!state && page) {
        state = [SGRDetailTitle new];
        objc_setAssociatedObject(page, &kDetailKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sg_detailTitles) sg_detailTitles = [NSHashTable weakObjectsHashTable];
        [sg_detailTitles addObject:state];
        invalidatePinnedTitle(page);
    }
    return state;
}

void SGRSetPinnedTitleProgress(UIView *page, CGFloat progress) {
    SGRDetailTitle *state = detailTitle(page);
    if (state.compact) SGRBarShade(page).opacity = progress;
    state.progress = progress;
    [state update];
}

static NSHashTable *sg_mirrorBackgroundedScenes;

static id mirrorWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

static BOOL mirrorSceneBackgrounded(UIView *view) {
    id scene = mirrorWindowScene(view.window);
    if (!scene) return NO;
    if ([sg_mirrorBackgroundedScenes containsObject:scene]) return YES;
    return [scene respondsToSelector:@selector(activationState)] &&
        [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground;
}

@implementation SGRMirrorButton {
    UIView *_flatCircle;
    UIImageView *_glyph;
    UIImageView *_sparkle;
    __weak UIImageView *_watchedGlyph;
    // Spotify's own image, as it was taken: what the copy is compared against, since a copy re-rendered as
    // a template is no longer the same object.
    UIImage *_takenGlyph;
    // Standing in for Spotify's download button: its state drawn, and read again while on screen.
    SGRDownloadGlyph *_download;
    NSTimer *_downloadTimer;
    NSTimeInterval _downloadInterval;
    BOOL _downloadInactive;
    BOOL _downloadWatching;
    BOOL _downloadPaused;
    BOOL _downloadSnapNext;
    NSHashTable *_downloadScrolls;
    // A two-state glyph drawn for Spotify (add-to, readState): 1 on, 0 off, -1 none drawn.
    NSInteger _stateShown;
    // The page's own action (-showSymbol:label:action:), nil while the button stands in for Spotify's.
    dispatch_block_t _ownAction;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _glyph = [UIImageView new];
    _glyph.contentMode = UIViewContentModeScaleAspectFit;
    _glyph.userInteractionEnabled = NO;
    [self addSubview:_glyph];
    _stateShown = -1;

    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(sgr_down) forControlEvents:UIControlEventTouchDown];
    [self addTarget:self action:@selector(sgr_up) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self addTarget:self action:@selector(sgr_tap) forControlEvents:UIControlEventTouchUpInside];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification])
        [center addObserver:self selector:@selector(sgr_downloadResigned) name:name object:nil];
    [center addObserver:self selector:@selector(sgr_downloadBecameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    for (NSNotificationName name in @[UISceneDidEnterBackgroundNotification, UISceneWillEnterForegroundNotification, UISceneDidActivateNotification])
        [center addObserver:self selector:@selector(sgr_downloadSceneChanged:) name:name object:nil];
    return self;
}

- (void)sgr_materialChanged:(NSNotification *)note {
    [self setFlat:self.followsHeaderMaterial && SGFlag(SGRKeyFlatHeaderButtons, NO)];
}

- (void)setFollowsHeaderMaterial:(BOOL)follow {
    if (_followsHeaderMaterial == follow) return;
    _followsHeaderMaterial = follow;
    if (follow) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_materialChanged:)
        name:SGRHeaderButtonsDidChangeNotification object:nil];
    else [NSNotificationCenter.defaultCenter removeObserver:self name:SGRHeaderButtonsDidChangeNotification object:nil];
    [self sgr_materialChanged:nil];
}

- (void)setFlat:(BOOL)flat {
    if (flat == (_flatCircle != nil)) return;
    if (flat) {
        UIView *glass = objc_getAssociatedObject(self, &kMirrorGlassKey);
        SGGlassDetachTouch(glass);
        [glass removeFromSuperview];
        objc_setAssociatedObject(self, &kMirrorGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        _flatCircle = [UIView new];
        _flatCircle.userInteractionEnabled = NO;
        [self insertSubview:_flatCircle atIndex:0];
    } else {
        [_flatCircle removeFromSuperview];
        _flatCircle = nil;
    }
    [self setNeedsLayout];
}

- (void)setMuted:(BOOL)muted {
    if (_muted == muted) return;
    _muted = muted;
    [self setNeedsLayout];
}

- (void)refreshSymbolTint {
    UIColor *ink = self.readState && _stateShown == 1 ? (self.onGlyphColor ?: SGRAccent())
                                                     : (self.muted ? SGRSecondary() : SGRPrimary());
    if (![_glyph.tintColor isEqual:ink]) _glyph.tintColor = ink;
}

- (void)showSymbol:(NSString *)symbol label:(NSString *)label action:(dispatch_block_t)action {
    if (!action) {
        _ownAction = nil;
        return;
    }
    if (!_ownAction) [self feedFrom:nil];
    _ownAction = [action copy];
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightMedium];
    UIImage *image = [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithAlignmentRectInsets:UIEdgeInsetsZero];
    if (![_glyph.image isEqual:image]) _glyph.image = image;
    [self refreshSymbolTint];
    _glyph.hidden = NO;
    self.accessibilityLabel = label;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    // Until its state is known the button draws nothing: a guess would flash the wrong glyph first.
    if (_downloadPaused) [self sgr_updateDownloadTimer];
    CGFloat reach = self.sgr_glassReach;
    BOOL pending = self.readState && _stateShown < 0;
    CGFloat side = MIN(bounds.size.width, bounds.size.height);
    CGFloat shift = self.sgr_glassReachesLeft ? -reach / 2 : reach / 2;
    CGPoint middle = CGPointMake(CGRectGetMidX(bounds) + shift, CGRectGetMidY(bounds));
    if (_flatCircle) {
        _flatCircle.hidden = pending || reach < 0;
        if (pending) return;
        UIColor *fill = SGRFlatControlFill();
        if (![_flatCircle.backgroundColor isEqual:fill]) _flatCircle.backgroundColor = fill;
        _flatCircle.bounds = CGRectMake(0, 0, side + MAX(0, reach), side);
        _flatCircle.layer.cornerRadius = side / 2;
        _flatCircle.center = middle;
    } else if (pending || reach < 0) {
        UIView *glass = objc_getAssociatedObject(self, &kMirrorGlassKey);
        SGGlassDetachTouch(glass);
        glass.hidden = YES;
        if (pending) return;
    } else {
        UIView *glass = self.muted ? SGRGlassMutedInside(self, &kMirrorGlassKey, CGSizeMake(side, side))
                                    : SGRGlassCapsuleInside(self, &kMirrorGlassKey, CGSizeMake(side + reach, side), NO);
        if (!CGPointEqualToPoint(glass.center, middle)) glass.center = middle;
    }
    // By bounds and center, not frame: a press scales the glyph itself while the button is paired.
    CGRect glyph = CGRectMake(0, 0, kMirrorGlyph, kMirrorGlyph);
    CGPoint center = CGPointMake(round((bounds.size.width - kMirrorGlyph) / 2) + kMirrorGlyph / 2,
                                 round((bounds.size.height - kMirrorGlyph) / 2) + kMirrorGlyph / 2);
    for (UIView *view in @[_glyph, _download ?: _glyph]) {
        view.bounds = glyph;
        view.center = center;
    }
}

- (void)setSgr_glassReach:(CGFloat)reach {
    if (_sgr_glassReach == reach) return;
    _sgr_glassReach = reach;
    self.transform = CGAffineTransformIdentity;
    _glyph.transform = CGAffineTransformIdentity;
    _download.transform = CGAffineTransformIdentity;
    [self setNeedsLayout];
}

- (void)setSgr_glassReachesLeft:(BOOL)left {
    if (_sgr_glassReachesLeft == left) return;
    _sgr_glassReachesLeft = left;
    [self setNeedsLayout];
}

- (void)willMoveToSuperview:(UIView *)parent {
    [super willMoveToSuperview:parent];
    if (self.superview != parent) {
        invalidatePinnedTitle(self.superview);
        invalidatePinnedTitle(parent);
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    // Read again on the way in -- the state may have moved on while the page was away -- and not at all
    // while out of the window.
    if (!_downloadPaused && [self sgr_downloadVisible] && self.source && (_download || _stateShown >= 0 || self.readState)) {
        _downloadSnapNext = YES;
        [self feedFrom:self.source];
        _downloadSnapNext = NO;
    }
    [self sgr_updateDownloadTimer];
}

- (void)dealloc {
    for (UIView *scroll in _downloadScrolls)
        [scroll removeObserver:self forKeyPath:@"contentOffset" context:&_downloadScrolls];
    [_downloadTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (BOOL)sgr_reconcileDownloadOnReveal {
    UIApplication *app = UIApplication.sharedApplication;
    if (!app || app.applicationState == UIApplicationStateActive) _downloadInactive = NO;
    id scene = mirrorWindowScene(self.window);
    if (scene) [sg_mirrorBackgroundedScenes removeObject:scene];
    if (!self.source || ![self sgr_downloadVisible]) return NO;
    _downloadPaused = NO;
    _downloadSnapNext = YES;
    [self feedFrom:self.source];
    _downloadSnapNext = NO;
    return YES;
}

// Shows Spotify's download state; YES when `source` is a download button.
- (BOOL)sgr_feedDownloadFrom:(UIView *)source {
    SGRDownloadState state;
    CGFloat progress;
    if (!SGRReadDownload(source, &state, &progress)) {
        if (_download && !_download.hidden) {
            _download.hidden = YES;
            _glyph.hidden = NO;
            [self sgr_followDownload:0];
        }
        return NO;
    }
    if (!_download) {
        _download = [[SGRDownloadGlyph alloc] initWithFrame:CGRectZero];
        _download.bounds = _glyph.bounds;
        _download.center = _glyph.center;
        _download.alpha = _glyph.alpha;
        __weak SGRMirrorButton *weakSelf = self;
        _download.beforeReveal = ^BOOL { return [weakSelf sgr_reconcileDownloadOnReveal]; };
        [self addSubview:_download];
    }
    _download.hidden = NO;
    _glyph.hidden = YES;
    [_download showState:state progress:progress animated:!_downloadSnapNext];

    NSString *word = source.accessibilityLabel ?: wordIn(source);
    if (word && ![self.accessibilityLabel isEqualToString:word]) self.accessibilityLabel = word;
    NSString *value = state == SGRDownloadDownloading && progress >= 0
        ? [NSNumberFormatter localizedStringFromNumber:@(progress) numberStyle:NSNumberFormatterPercentStyle] : nil;
    if (![self.accessibilityValue ?: @"" isEqualToString:value ?: @""]) self.accessibilityValue = value;

    // Spotify lays nothing out that the page hears as a download moves on, so the state is read again:
    // twice a second while one runs, for the ring, and now and then otherwise, for one started or removed
    // from elsewhere (the ⋯ sheet). Only while the button is on screen.
    BOOL running = state == SGRDownloadWaiting || state == SGRDownloadDownloading;
    [self sgr_followDownload:running ? 0.5 : 2];
    return YES;
}

// The source may replace its artwork without changing state.
- (void)sgr_showOn:(BOOL)on image:(UIImage *)image tint:(UIColor *)tint source:(UIView *)source plain:(BOOL)plain {
    if (_stateShown == on && ![_glyph.image isEqual:image]) _glyph.image = image;
    if (_stateShown != on) {
        BOOL animated = !_downloadSnapNext && _stateShown >= 0 && self.window && !SGRReduceMotion();
        BOOL first = _stateShown < 0;
        _stateShown = on;
        _takenGlyph = nil;
        _glyph.hidden = NO;
        if (!animated || plain) {
            _glyph.image = image;
            if (animated && on) SGRBounceCheck(_glyph);
        } else {
            BOOL replaced = NO;
            if (@available(iOS 17.0, *)) {
                if (image.isSymbolImage && _glyph.image.isSymbolImage) {
                    [_glyph setSymbolImage:image withContentTransition:[NSSymbolReplaceContentTransition replaceDownUpTransition]];
                    replaced = YES;
                }
            }
            if (!replaced) [UIView transitionWithView:_glyph duration:SGRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                                            animations:^{ self->_glyph.image = image; } completion:nil];
        }
        if (first) [self setNeedsLayout];
    }
    if (self.readState) [self refreshSymbolTint];
    else {
        UIColor *color = tint ?: (on ? SGRAccent() : SGRPrimary());
        if (![_glyph.tintColor isEqual:color]) _glyph.tintColor = color;
        NSString *word = source.accessibilityLabel ?: wordIn(source);
        if (word && ![self.accessibilityLabel isEqualToString:word]) self.accessibilityLabel = word;
    }
    // Nothing is laid out when it changes from elsewhere (the ⋯ sheet), so it is read again as download is.
    [self sgr_followDownload:2];
}

// Spotify can update Follow's localized title after the collection callback, without another layout.
- (NSString *)accessibilityLabel {
    if (!self.readState) return [super accessibilityLabel];
    UIView *source = self.source;
    return source.accessibilityLabel ?: wordIn(source);
}

// Shows whether Spotify's add-to button has its album or playlist saved; YES when `source` is one.
- (BOOL)sgr_feedAddToFrom:(UIView *)source {
    BOOL added;
    if (!SGRReadAddTo(source, &added)) {
        _stateShown = -1;
        return NO;
    }
    BOOL plain = SGRPlainCheckOn();
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithWeight:plain ? UIImageSymbolWeightBold : UIImageSymbolWeightSemibold];
    [self sgr_showOn:added image:[UIImage systemImageNamed:added ? @"checkmark" : @"plus" withConfiguration:config]
                tint:nil source:source plain:plain];
    return YES;
}

// Reads the state again every `interval` seconds; 0 stops.
- (void)sgr_followDownload:(NSTimeInterval)interval {
    _downloadInterval = interval;
    BOOL watch = interval > 0;
    if (watch != _downloadWatching) {
        _downloadWatching = watch;
        if (watch)
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_updateDownloadTimer)
                name:SGRPlayerVisibilityDidChangeNotification object:nil];
        else
            [NSNotificationCenter.defaultCenter removeObserver:self name:SGRPlayerVisibilityDidChangeNotification object:nil];
        __weak SGRMirrorButton *weakSelf = self;
        SGRObserveVisibility(self, watch ? ^{ [weakSelf sgr_updateDownloadTimer]; } : nil);
    }
    [self sgr_updateDownloadTimer];
}

- (BOOL)sgr_downloadVisible {
    UIApplication *app = UIApplication.sharedApplication;
    if (!self.window || _downloadInactive || mirrorSceneBackgrounded(self) ||
        (app && app.applicationState != UIApplicationStateActive)) return NO;
    for (UIView *view = self; view; view = view.superview)
        if (view.hidden || view.alpha <= 0.01) return NO;
    return SGRViewInViewport(self, SGRSettledPlayerRect(self.window));
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &_downloadScrolls) [self sgr_updateDownloadTimer];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}

- (void)sgr_downloadResigned {
    // WillResignActive can arrive before applicationState changes.
    _downloadInactive = YES;
    [self sgr_updateDownloadTimer];
}

- (void)sgr_downloadBecameActive {
    _downloadInactive = NO;
    [self sgr_updateDownloadTimer];
}

- (void)sgr_downloadSceneChanged:(NSNotification *)note {
    id scene = note.object;
    if (!scene) return;
    if (!sg_mirrorBackgroundedScenes) sg_mirrorBackgroundedScenes = [NSHashTable weakObjectsHashTable];
    BOOL backgrounded = [note.name isEqualToString:UISceneDidEnterBackgroundNotification];
    if (backgrounded) [sg_mirrorBackgroundedScenes addObject:scene];
    else [sg_mirrorBackgroundedScenes removeObject:scene];
    if (mirrorWindowScene(self.window) == scene) [self sgr_updateDownloadTimer];
}

- (void)sgr_updateDownloadTimer {
    NSTimeInterval interval = _downloadInterval;
    BOOL run = interval > 0 && self.source && [self sgr_downloadVisible];
    // Watch for a scroll back into view only when clipped out, never during ordinary visible polling.
    if (!run && interval > 0 && self.window && CGRectIsEmpty(SGRVisibleRectInWindow(self))) {
        if (!_downloadScrolls) _downloadScrolls = [NSHashTable weakObjectsHashTable];
        SGRBindViewportScrolls(self, _downloadScrolls, self, &_downloadScrolls);
    } else if (_downloadScrolls) {
        for (UIView *scroll in _downloadScrolls)
            [scroll removeObserver:self forKeyPath:@"contentOffset" context:&_downloadScrolls];
        _downloadScrolls = nil;
    }
    if (!run) {
        _downloadPaused = interval > 0;
        [_downloadTimer invalidate];
        _downloadTimer = nil;
        return;
    }
    if (_downloadPaused) {
        _downloadPaused = NO;
        _downloadSnapNext = YES;
        [self feedFrom:self.source];
        _downloadSnapNext = NO;
        // The refreshed state may select a different polling interval.
        interval = _downloadInterval;
        if (!interval) return;
    }
    if (_downloadTimer.valid && fabs(_downloadTimer.timeInterval - interval) < 0.01) return;
    [_downloadTimer invalidate];
    __weak SGRMirrorButton *weakSelf = self;
    _downloadTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer *timer) {
        SGRMirrorButton *button = weakSelf;
        if (!button) {
            [timer invalidate];
            return;
        }
        if (![button sgr_downloadVisible] || !button.source) {
            [button sgr_updateDownloadTimer];
            return;
        }
        [button feedFrom:button.source];
    }];
    _downloadTimer.tolerance = interval * 0.2;
}

- (void)feedFrom:(UIView *)source {
    if (_source != source || !source) {
        _sparkle.hidden = YES;
        _watchedGlyph = nil;
        _stateShown = -1;
        self.accessibilityValue = nil;
        self.accessibilityTraits &= ~UIAccessibilityTraitSelected;
    }
    _source = source;
    if (!source) {
        _glyph.image = _takenGlyph = nil;
        self.accessibilityLabel = nil;
        [self sgr_followDownload:0];
        return;
    }
    takeEnabled(self, source, @[_glyph, _download ?: _glyph]);

    if ([source.accessibilityIdentifier isEqual:@"Components.UI.NotificationButton"] && [source isKindOfClass:UIControl.class]) {
        BOOL selected = ((UIControl *)source).selected;
        UIButton *button = [source isKindOfClass:UIButton.class] ? (UIButton *)source : nil;
        UIImage *image = button.currentImage;
        // UIButton's managed image view can still display the previous state's art until its layout pass.
        UIImageView *glyph = image ? nil : glyphIn(source, 0, button.imageView);
        image = image ?: (glyph.highlighted ? glyph.highlightedImage : nil) ?: glyph.image;
        [self sgr_showOn:selected image:image ?: [UIImage systemImageNamed:selected ? @"bell.fill" : @"bell"]
                    tint:image ? (glyph ?: source).tintColor : nil source:source plain:NO];
        self.accessibilityValue = source.accessibilityValue;
        if (selected) self.accessibilityTraits |= UIAccessibilityTraitSelected;
        else self.accessibilityTraits &= ~UIAccessibilityTraitSelected;
        return;
    }
    if (self.readState) {
        BOOL on = NO;
        if (self.readState(&on)) [self sgr_showOn:on image:[UIImage systemImageNamed:on ? self.stateOnSymbol : self.stateOffSymbol]
                                             tint:nil source:source plain:NO];
        else [self sgr_followDownload:2];
        BOOL known = _stateShown >= 0;
        if (_stateShown == 1) self.accessibilityTraits |= UIAccessibilityTraitSelected;
        else self.accessibilityTraits &= ~UIAccessibilityTraitSelected;
        if (_glyph.hidden == known) _glyph.hidden = !known;
        if (self.userInteractionEnabled != known) {
            self.userInteractionEnabled = known;
            self.isAccessibilityElement = known;
        }
        return;
    }

    if ([self sgr_feedDownloadFrom:source]) return;
    if ([self sgr_feedAddToFrom:source]) return;

    UIImageView *glyph = glyphIn(source, 0, nil);
    NSString *word = source.accessibilityLabel ?: wordIn(source);
    if (word && ![self.accessibilityLabel isEqualToString:word]) self.accessibilityLabel = word;
    // A button that says "on" with its dot is drawn in our colors, on and off. One expected to have a dot
    // and found without keeps Spotify's colors, which are then all that tells on from off.
    BOOL hasDot = NO;
    BOOL on = self.onGlyphColor && indicatorOn(source, &hasDot);
    BOOL shuffle = self.onGlyphColor && [source.accessibilityIdentifier isEqual:@"Components.UI.ShuffleButton"];
    BOOL useLiveShuffle = NO;
    if (shuffle) {
        NSString *value = source.accessibilityValue;
        NSDictionary *words = SGRSpotifyControlWords();
        BOOL smart = value && [words[@"ShuffleButtonOnSmartShuffle"] containsObject:value];
        // Encore's dot distinguishes off from on, but is identical in both on states.
        if (smart || (value && [words[@"ShuffleButtonOn"] containsObject:value])) {
            hasDot = on = YES;
        } else if (value && [words[@"ShuffleButtonOff"] containsObject:value]) {
            hasDot = YES;
            on = NO;
        }
        if (smart && !_sparkle) {
            _sparkle = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkle"]];
            _sparkle.contentMode = UIViewContentModeScaleAspectFit;
            _sparkle.frame = CGRectMake(-3, -5, 11, 11);
            [_glyph addSubview:_sparkle];
        }
        _sparkle.hidden = !smart;
        self.accessibilityValue = value;
        // The picker and player can change the artwork without changing the dot. Keep the native mark
        // when the current localization doesn't identify Smart Shuffle.
        useLiveShuffle = on && !smart && glyph.image;
    }
    UIColor *ownColor = !self.onGlyphColor ? self.glyphColor
                      : hasDot ? (on ? self.onGlyphColor : self.glyphColor ?: SGRPrimary()) : nil;
    if (!useLiveShuffle && (hasDot || !glyph) && self.fallbackGlyph) {
        _takenGlyph = nil;
        if (_glyph.image != self.fallbackGlyph) _glyph.image = self.fallbackGlyph;
    } else if (glyph.image && (_takenGlyph != glyph.image || (ownColor != nil) != (_glyph.image.renderingMode == UIImageRenderingModeAlwaysTemplate))) {
        _takenGlyph = glyph.image;
        _glyph.image = ownColor ? [glyph.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : glyph.image;
    }
    UIColor *tint = ownColor ?: (glyph ? glyph.tintColor : SGRPrimary());
    if (tint && ![_glyph.tintColor isEqual:tint]) {
        // Turning on or off is a moment of its own: the color fades across rather than jumping.
        BOOL fade = self.window && _glyph.tintColor && hasDot;
        if (fade) {
            [UIView transitionWithView:_glyph duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ self->_glyph.tintColor = tint; } completion:nil];
        } else {
            _glyph.tintColor = tint;
        }
    }

    // As the capsule does: watched per glyph view, so a reused one reports where it is now.
    if (glyph && glyph != _watchedGlyph) {
        _watchedGlyph = glyph;
        __weak SGRMirrorButton *weakSelf = self;
        __weak UIView *weakSource = source;
        SGRObserveImage(glyph, ^(UIImageView *view) {
            if (!weakSource || weakSelf.source != weakSource) return;
            [weakSelf feedFrom:weakSource];
            // Encore can write the dot and accessibility value after setImage: in the same update.
            if (shuffle) dispatch_async(dispatch_get_main_queue(), ^{
                if (weakSource && weakSelf.source == weakSource) [weakSelf feedFrom:weakSource];
            });
        });
    }
}

- (void)sgr_pressed:(BOOL)pressed {
    CGAffineTransform scale = pressed ? CGAffineTransformMakeScale(0.92, 0.92) : CGAffineTransformIdentity;
    BOOL paired = self.sgr_glassReach != 0;
    SGRAnimate(SGRMotionPress, ^{
        if (!paired) {
            self.transform = scale;
            return;
        }
        self->_glyph.transform = scale;
        self->_download.transform = scale;
    }, nil);
}

- (void)sgr_down {
    if (self.sgr_glassReach >= 0 && [objc_getAssociatedObject(self, &kMirrorGlassKey) isKindOfClass:SGLegacyGlassView.class]) return;
    [self sgr_pressed:YES];
}

- (void)sgr_up {
    [self sgr_pressed:NO];
}

- (BOOL)accessibilityActivate {
    if (!_ownAction) return [super accessibilityActivate];
    if (!self.enabled || self.hidden) return NO;
    _ownAction();
    return YES;
}

- (void)sgr_tap {
    if (_ownAction) {
        _ownAction();
        return;
    }
    [self feedFrom:self.source];
    if (!SGRSourceEnabled(self.source)) return;
    if ([self.source.accessibilityIdentifier hasPrefix:SGAlbumQueueButtonPrefix]) SGAlbumQueueMarkSource(self.source);
    if (self.sgr_pinnedPage) SGRPinnedMoreNoteTap(self);
    SGRActivate(self.source);
    if ([self.source.accessibilityIdentifier isEqual:@"Components.UI.ShuffleButton"]) [self feedFrom:self.source];
    // The word is watched where Spotify writes it, but a button that rebuilds its content on the state it
    // just took writes the new word into a label the watch has never seen. So a tap, and only a tap, asks
    // the button again a moment later, which also moves the watch onto whatever label it ended up with. The
    // same goes for shuffle's dot and a download's state, which change with no image or word to watch.
    __weak SGRMirrorButton *weakSelf = self;
    refreshAfterTap(^{
        SGRMirrorButton *button = weakSelf;
        if (button.source) [button feedFrom:button.source];
    });
}

@end

#pragma mark - the page's pinned ⋯

// A mirror of the back button, which UIKit draws as a 44pt glass circle at the top of the safe area, 16pt
// in from the leading edge (trees/continuous/1.txt:2554: the navigation bar's own glass at {16, 0} 44x44,
// the bar itself at the safe area's top). ⋯ takes the same size and the same insets on the other side, so
// the two read as one row on every page (issue #57).
static const CGFloat kCornerSide = 16;

// The page whose pinned ⋯ was last tapped, and when: what tells the sheet that opens a moment later which
// page's menu it is. The same trick Shared/Player/SpeedPitchMenu.x plays on the player's more button, but
// from this side of it, since this button is the redesign's own and knows its own page.
//
// Claimed by the tap itself (-sgr_tap), just before it fires Spotify's ⋯, so a sheet Spotify puts up from that
// call finds the claim; a press let go off the button, which fires nothing, claims nothing either.
static __weak UIView *sg_morePage;
static __weak SGRMirrorButton *sg_moreButton;
static NSTimeInterval sg_moreTappedAt;

void SGRPinnedMoreNoteTap(UIView *view) {
    SGRMirrorButton *button = [view isKindOfClass:SGRMirrorButton.class] ? (SGRMirrorButton *)view : nil;
    sg_morePage = button.sgr_pinnedPage;
    sg_moreButton = button;
    sg_moreTappedAt = CACurrentMediaTime();
}

UIView *SGRPinnedMoreRecentPage(void) {
    if (!sg_morePage || CACurrentMediaTime() - sg_moreTappedAt > SGRPinnedMoreWindow) return nil;
    return sg_morePage;
}

SGRMirrorButton *SGRPinnedMoreRecentButton(void) {
    if (!sg_moreButton || CACurrentMediaTime() - sg_moreTappedAt > SGRPinnedMoreWindow) return nil;
    return sg_moreButton;
}

void SGRPinnedMoreTaken(void) {
    sg_moreButton = nil;
}

// Over the page's list and its header both, and put back on top whenever Spotify adds to the page.
static void keepOnTop(UIView *page, UIView *button) {
    if (button.superview != page) [page addSubview:button];
    else if (page.subviews.lastObject != button) [page bringSubviewToFront:button];
}

// Level with the back button, at the top of the navigation bar shown over the page, kCornerSide in from the trailing
// edge of the page. Not the window's safe area: on an iPhone the bar starts there (62), but on an iPad Spotify sets
// its pages in a card inset from the window (40) with the bar 10 down inside it, and ⋯ sat 18pt above the back
// button (issue #41). Without a bar shown, the window's safe area. Never the page's own safe area: a page under a
// navigation bar counts the bar into its inset, so the playlist's read 116 where the window's reads 62 and the
// button sat a bar's height below the back button. Horizontal insets are page-relative (SGRHeaderBounds).
// `along` moves the button that much further in from the trailing edge, for a second button beside ⋯.
//
// Right to left (Arabic, Hebrew) the page mirrors, the back button to the right with it, so ⋯ takes the left corner,
// kCornerSide in from the page's left edge, and download sits on its right. Read from the page's own direction,
// which follows the app's language and any semantic content attribute put on the page or above it.
// The navigation bar shown over `page` in its window, or nil.
static UINavigationBar *shownBarOver(UIView *page) {
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UINavigationController *navigation = ((UIViewController *)r).navigationController;
        UINavigationBar *bar = navigation.navigationBar;
        if (navigation.navigationBarHidden || !page.window || bar.window != page.window) return nil;
        UIViewController *owner = navigation.topViewController;
        if (!SGBelowiOS26() && [page isDescendantOfView:owner.viewIfLoaded]) {
            // The bar is shared across pushes. Bind to its current controller, not to the last page laid out.
            SGRPinnedTitle *state = pinnedTitleOn(owner);
            if (state.page != page) {
                state.page = page;
                objc_setAssociatedObject(page, &kPinnedTitleKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [state.layoutHost setNeedsLayout];
            }
        }
        return bar;
    }
    return nil;
}

static CGFloat pinnedTop(UIView *page, UINavigationBar *bar) {
    if (SGRSideways(page)) return SGRSidewaysCornerTop;
    UIWindow *window = page.window;
    if (!window) return page.safeAreaInsets.top;
    UIEdgeInsets sides = SGRSideInsets(page);
    BOOL sideBar = fabs(sides.left - sides.right) >= 1;
    CGFloat top = bar ? [page convertPoint:CGPointZero fromView:bar].y :
        MAX(0, [page convertPoint:CGPointMake(0, window.safeAreaInsets.top) fromView:nil].y);
    if (sideBar) return MAX(top, kCornerSide);
    if (bar && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone && SGRWideBothWays(window.bounds.size))
        top += (SGRActionHeight - SGRGlassCircleSize) / 2;
    return top;
}

static void fitPinnedTitle(UIView *page, UIView *title, UILabel *text) {
    UIView *bar = title.superview;
    SGRDetailTitle *detail = objc_getAssociatedObject(page, &kDetailKey);
    BOOL owned = title == detail.compact;
    UINavigationBar *navigationBar = owned ? shownBarOver(page) : nil;
    // A button arriving or leaving can be the only change. Don't measure from our own shortened frame.
    NSArray<NSValue *> *saved = objc_getAssociatedObject(title, &kFittedFrameKey);
    CGRect original = saved && CGRectEqualToRect(title.frame, saved.lastObject.CGRectValue)
        ? saved.firstObject.CGRectValue : title.frame;
    if (owned) original = CGRectMake(CGRectGetMinX(page.bounds), pinnedTop(page, navigationBar),
                                     page.bounds.size.width, SGRGlassCircleSize);
    CGRect frame = original;
    BOOL rtl = SGRRightToLeft(page);
    __block CGFloat start = CGRectGetMinX(frame), end = CGRectGetMaxX(frame);
    if (page) {
        CGRect safe = SGRHeaderBounds(page);
        if (!CGRectEqualToRect(safe, page.bounds)) {
            CGRect span = [page convertRect:safe toView:bar];
            start = MAX(start, CGRectGetMinX(span));
            end = MIN(end, CGRectGetMaxX(span));
        }
    }
    if (owned) {
        CGFloat back = kCornerSide + SGRGlassCircleSize + SGRGrid;
        if (rtl) end -= back;
        else start += back;
        Class buttonClass = NSClassFromString(@"_UIButtonBarButton");
        if (navigationBar) SGForEachView(navigationBar, ^(UIView *button) {
            if (![button isKindOfClass:buttonClass] || CGRectIsEmpty(SGRVisibleRectInWindow(button))) return;
            CGRect buttonFrame = SGFrameIn(button, page);
            if (CGRectGetMidX(buttonFrame) < CGRectGetMidX(frame)) start = MAX(start, CGRectGetMaxX(buttonFrame) + SGRGrid);
            else end = MIN(end, CGRectGetMinX(buttonFrame) - SGRGrid);
        });
    }
    for (UIView *button in page.subviews) {
        if (button.hidden || ![button isKindOfClass:SGRMirrorButton.class]) continue;
        CGRect corner = SGFrameIn(button, bar);
        if (rtl) start = MAX(start, CGRectGetMaxX(corner) + SGRGrid);
        else end = MIN(end, CGRectGetMinX(corner) - SGRGrid);
    }
    if (owned && end <= start) frame.size.width = 0;
    else if (end > start && (start > CGRectGetMinX(frame) || end < CGRectGetMaxX(frame))) {
        CGFloat width = end - start;
        // Keep a short title centered on the bar, not on the gap between unequal buttons.
        CGFloat centered = 2 * MIN(CGRectGetMidX(frame) - start, end - CGRectGetMidX(frame));
        if (text.textAlignment == NSTextAlignmentCenter && centered >= [text sizeThatFits:CGSizeMake(CGFLOAT_MAX, frame.size.height)].width) {
            start = CGRectGetMidX(frame) - centered / 2;
            width = centered;
        }
        frame.origin.x = start;
        frame.size.width = width;
        if (text.lineBreakMode != NSLineBreakByTruncatingTail) text.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    if (!CGRectEqualToRect(title.frame, frame)) {
        BOOL fills = title != text && text.frame.origin.x == title.bounds.origin.x && text.frame.size.width == title.bounds.size.width;
        title.frame = frame;
        if (fills) {
            CGRect line = text.frame;
            line.origin.x = title.bounds.origin.x;
            line.size.width = title.bounds.size.width;
            if (!CGRectEqualToRect(line, text.frame)) text.frame = line;
        }
    }
    if (owned) return;
    if (CGRectEqualToRect(original, title.frame)) {
        if (saved) objc_setAssociatedObject(title, &kFittedFrameKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (!saved || !CGRectEqualToRect(saved.firstObject.CGRectValue, original) ||
               !CGRectEqualToRect(saved.lastObject.CGRectValue, title.frame)) {
        objc_setAssociatedObject(title, &kFittedFrameKey, @[[NSValue valueWithCGRect:original], [NSValue valueWithCGRect:title.frame]],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void SGRLayoutPinnedTitle(UIView *page, UIView *title, UILabel *text) {
    pinnedTitleOn(page).layoutHost = title.superview;
    fitPinnedTitle(page, title, text);
    SGRDetailTitle *state = objc_getAssociatedObject(page, &kDetailKey);
    state.local = title;
    [state update];
}

void SGRDetachCompactTitle(UIView *page, SGRHeaderInfo *info) {
    SGRDetailTitle *state = objc_getAssociatedObject(page, &kDetailKey);
    if (state.info != info) return;
    [SGRBarShade(page) removeFromSuperlayer];
    [state.compact removeFromSuperview];
    state.compact = nil;
    state.info = nil;
    info.compactTitle = nil;
    invalidatePinnedTitle(page);
}

void SGRLayoutCompactTitle(UIView *page, SGRHeaderInfo *info, NSString *name, UIView *bar) {
    SGRDetailTitle *state = detailTitle(page);
    BOOL owns = !SGBelowiOS26() && name.length && [info isDescendantOfView:page];
    if (state.compact && (!owns || state.info != info)) SGRDetachCompactTitle(page, state.info);
    if (owns) {
        UILabel *label = state.compact;
        if (!label) {
            label = [UILabel new];
            label.textAlignment = NSTextAlignmentCenter;
            label.lineBreakMode = NSLineBreakByTruncatingTail;
            label.textColor = SGRPrimary();
            label.userInteractionEnabled = NO;
            label.accessibilityTraits = UIAccessibilityTraitHeader;
            label.isAccessibilityElement = NO;
            label.accessibilityElementsHidden = YES;
            label.alpha = 0;
            label.layer.zPosition = 1;
            // Leave the page backgrounds at the back and the pinned buttons together at the front.
            UIView *header = info;
            while (header.superview != page) header = header.superview;
            [page insertSubview:label aboveSubview:header];
            state.compact = label;
            state.info = info;
            info.compactTitle = label;
            invalidatePinnedTitle(page);
        }
        if (![label.text isEqual:name]) label.text = name;
        UIFont *font = SGCategoryCappedFont(UIFontTextStyleHeadline, UIFontWeightSemibold, UIContentSizeCategoryExtraLarge);
        if (![label.font isEqual:font]) label.font = font;
        fitPinnedTitle(page, label, label);
        SGRLayoutBarShade(label, bar != nil || info.showActions);
    }
    if (!bar) return;
    UILabel *text = (id)state.local;
    if (![text isDescendantOfView:bar] || ![text.text isEqual:name]) {
        releaseTitle(text);
        text = name.length ? (id)SGFirstView(bar, ^BOOL(UIView *v) {
            return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:name];
        }) : nil;
        state.local = text;
    }
    if (text && !owns) fitPinnedTitle(page, text, text);
    [state update];
}

static UIView *pinnedPage(UIViewController *owner) {
    SGRPinnedTitle *state = objc_getAssociatedObject(owner, &kPinnedTitleKey);
    return [state.page isDescendantOfView:owner.viewIfLoaded] ? state.page : nil;
}

static UILabel *compactTitleOn(UIView *page) {
    SGRDetailTitle *detail = objc_getAssociatedObject(page, &kDetailKey);
    return [detail.info isDescendantOfView:page] ? detail.compact : nil;
}

BOOL SGRLayoutNavigationTitle(UINavigationController *navigation, UIView *control) {
    if (![control isDescendantOfView:navigation.navigationBar]) return NO;
    // The forwarding wrapper lays its label out after the title control's pass.
    UILabel *text = (id)SGFirstView(control, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class]; });
    id<UIViewControllerTransitionCoordinator> transition = navigation.transitionCoordinator;
    if (transition) {
        // UIKit may build fresh controls for either endpoint. Don't bind the shared bar until it settles.
        UIViewController *from = [transition viewControllerForKey:UITransitionContextFromViewControllerKey];
        UIViewController *to = [transition viewControllerForKey:UITransitionContextToViewControllerKey];
        return [text.text isEqual:compactTitleOn(pinnedPage(from)).text] ||
               [text.text isEqual:compactTitleOn(pinnedPage(to)).text];
    }
    UIViewController *owner = navigation.topViewController;
    if (!owner) return NO;
    pinnedTitleOn(owner).layoutHost = control;
    UIView *page = pinnedPage(owner);
    SGRDetailTitle *detail = objc_getAssociatedObject(page, &kDetailKey);
    UILabel *compact = compactTitleOn(page);
    if (!text || compact) detail = nil;
    SGRDetailTitle *previous = objc_getAssociatedObject(control, &kControlOwnerKey);
    if (previous != detail) {
        if (previous.navigation == control) previous.navigation = nil;
        releaseTitle(control);
        objc_setAssociatedObject(control, &kControlOwnerKey, detail, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (compact) {
        fitPinnedTitle(page, compact, compact);
        return YES;
    }
    if (!text) return NO;
    detail.navigation = control;
    [detail update];
    if (!page && !objc_getAssociatedObject(text, &kFittedFrameKey)) return NO;
    UIView *wrapper = text.superview;
    if (wrapper != control) {
        __weak UILabel *weakText = text;
        __weak UINavigationController *weakNavigation = navigation;
        BOOL watched = SGRObserveLayout(wrapper, ^(UIView *view) {
            UINavigationController *nav = weakNavigation;
            UILabel *line = weakText;
            if (line.superview != view || nav.transitionCoordinator) return;
            UIViewController *top = nav.topViewController;
            SGRPinnedTitle *current = objc_getAssociatedObject(top, &kPinnedTitleKey);
            if (current.layoutHost != view.superview) return;
            fitPinnedTitle(pinnedPage(top), line, line);
        });
        if (watched) {
            [wrapper setNeedsLayout];
            return NO;
        }
    }
    fitPinnedTitle(page, text, text);
    return NO;
}

static void placePinned(UIView *page, SGRMirrorButton *button, CGFloat along, BOOL visible) {
    BOOL changed = button.hidden == visible;
    if (changed) button.hidden = !visible;
    if (button.superview != page) return;
    CGFloat side = SGRGlassCircleSize;
    BOOL sideways = SGRSideways(page);
    CGFloat edge = sideways ? SGRSidewaysCornerSide(page) : kCornerSide;
    CGFloat x = SGRHeaderX(sideways ? page.bounds : SGRHeaderBounds(page), !SGRRightToLeft(page), edge + along, side);
    UINavigationBar *bar = shownBarOver(page);
    CGFloat y = pinnedTop(page, bar);
    CGRect frame = CGRectMake(x, y, side, side);
    BOOL moved = !CGRectIsEmpty(frame) && !CGRectEqualToRect(button.frame, frame);
    if (moved) button.frame = frame;
    if (moved || changed) invalidatePinnedTitle(page);
}

SGRMirrorButton *SGRPinnedMore(UIView *page, const void *key, UIView *source) {
    if (!page) return nil;
    SGRMirrorButton *button = objc_getAssociatedObject(page, key);
    if (!button) {
        button = [[SGRMirrorButton alloc] initWithFrame:CGRectZero];
        button.fallbackGlyph = [UIImage systemImageNamed:@"ellipsis"];
        // ⋯ sits in an Encore Tertiary button in Spotify's own row, which draws it gray; in the corner of
        // the page it is the one control there and reads white, like the back button opposite it.
        button.glyphColor = SGRPrimary();
        button.sgr_pinnedPage = page;
        objc_setAssociatedObject(page, key, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![button.superview isKindOfClass:SGRHeaderInfo.class]) keepOnTop(page, button);
    if (source) [button feedFrom:source];
    placePinned(page, button, 0, source != nil);
    return button;
}

// Right under ⋯, which is the page's top subview once it has brought itself to the front, with nothing between
// the two: the capsule download carries is ⋯'s glass as well, ⋯ drawing none of its own, so anything laid between
// them would cover that half of the capsule and leave ⋯ its glyph alone. The field's veil was, for the hold of a
// page opening (up to SGRFieldHoldLimit); SGRField.m lays it under every pinned button at the top of
// the page, so the pair is drawn whole over the veil from the first frame. Moved only when out of place, as ⋯ is: a
// move lays the page out again, and two buttons each taking the top would trade places on every pass.
static void keepUnderMore(UIView *page, UIView *button) {
    NSArray<UIView *> *subviews = page.subviews;
    UIView *top = subviews.lastObject;
    if (top == button || ![top isKindOfClass:SGRMirrorButton.class]) {
        keepOnTop(page, button);
        return;
    }
    if (subviews.count < 2 || subviews[subviews.count - 2] != button) [page insertSubview:button belowSubview:top];
}

static void placeBesideMore(UIView *page, SGRMirrorButton *button, BOOL visible) {
    BOOL inlineHeader = [button.superview isKindOfClass:SGRHeaderInfo.class];
    if (!inlineHeader) keepUnderMore(page, button);
    SGRArtworkField *field = (id)page.subviews.firstObject;
    if ([field respondsToSelector:@selector(sgr_layoutPageVeil:)]) [field sgr_layoutPageVeil:page];
    placePinned(page, button, SGRGlassCircleSize, visible);
    SGRMirrorButton *more = nil;
    for (UIView *view in (inlineHeader ? button.superview : page).subviews.reverseObjectEnumerator) {
        if ([view isKindOfClass:SGRMirrorButton.class] && ((SGRMirrorButton *)view).sgr_pinnedPage) {
            more = (SGRMirrorButton *)view;
            break;
        }
    }
    BOOL paired = more && !more.hidden && !button.hidden;
    button.sgr_glassReach = paired ? SGRGlassCircleSize : 0;
    button.sgr_glassReachesLeft = SGRRightToLeft(page);
    more.sgr_glassReach = paired ? -1 : 0;
}

SGRMirrorButton *SGRPinnedDownload(UIView *page, const void *key, UIView *source) {
    if (!page) return nil;
    SGRMirrorButton *button = objc_getAssociatedObject(page, key);
    if (!button) {
        button = [[SGRMirrorButton alloc] initWithFrame:CGRectZero];
        button.fallbackGlyph = [UIImage systemImageNamed:@"arrow.down"];
        button.accessibilityIdentifier = @"Retrine.Album.Download";
        objc_setAssociatedObject(page, key, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (source) [button feedFrom:source];
    placeBesideMore(page, button, source != nil);
    return button;
}

void SGRPinnedShare(UIView *page, NSString *label, void (^action)(UIView *anchor)) {
    static char key;
    SGRMirrorButton *share = objc_getAssociatedObject(page, &key);
    if (!share) {
        if (!action) return;
        share = [[SGRMirrorButton alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(page, &key, share, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak UIView *anchor = share;
    [share showSymbol:@"square.and.arrow.up" label:label action:!action ? nil : ^{ action(anchor); }];
    placeBesideMore(page, share, action != nil);
}
