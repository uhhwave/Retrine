// Full screen player: glass where Liquid Glass belongs and nowhere else, and the album color
// behind it traded for the cover art.
//
// Glass is the navigation layer floating over content, so only the header's two round buttons get
// a pane, the way the Music app keeps its chrome. The playlist name between them is a label, and
// shuffle, repeat, previous, next and the footer (connect, share, queue) are bare glyphs over the
// artwork next to Spotify's white play disc: a pane each turned both rows into a strip of glass
// discs sampling one another, which is the one thing the material cannot do. The cards below the
// player are surfaces rather than controls; the lyrics one is in LyricsCard.x.
//
// Tree (trees/now-playing.txt): NowPlaying_ModesImpl units, each a child controller whose view
// holds one UIStackView row; the header row is chevron 48x48, playlist name 110x48, more 48x48.
//
// The background is one plane the size of the screen painted the album color, Spotify's gradients
// on top of it, and it is NPVBackgroundViewController's own view. Glass over a flat fill samples
// that same flat fill back, which is why the header panes cannot be made out on it; white text and
// Spotify's green both sit badly on saturated color as well. SGKeyPlayerBackdrop strips the plane
// and puts the cover behind the player instead, shrunk until none of the picture is left in it,
// blurred, under a scrim ending near black so the cards scrolled up from below meet it. The switch
// covers what that field changes around it too: the artwork takes corners and a shadow so it sits
// on the field rather than being pasted onto it, the lyric under it drops behind the title in
// contrast, and the timestamps take monospaced digits so they stop twitching every second.
#import "Core/SGCore.h"
#import "Native/Appearance/Repaint.h"
#import "Native/Appearance/NativePreferences.h"
#import "Native/Appearance/PlayerSurfaces.h"
#import "NowPlaying.h"
#import "Native/Appearance/Appearance.h"
#import "Shared/Player/AudioQuality.h"
#import "Shared/AutoMix/SGTransitionGlow.h"
#import "VideoCover.inc"

static const CGFloat kButtonMin = 36, kButtonMax = 48;
static const CGFloat kArtRadius = 12;

static BOOL backdropOn, headerGlass;
static NSHashTable<UIView *> *headers, *planes, *tilts, *lyrics, *durations;
static NSHashTable<UIScrollView *> *lists;
typedef void (^SGRestorePlayerView)(UIView *);
static NSMapTable<UIView *, SGRestorePlayerView> *restorations;

#pragma mark - glass behind the header buttons

// A glass circle per round button in the unit's row: children about as wide as they are tall.
// The playlist name is 110 wide against 48 tall, so it keeps no pane, and neither do the children
// PlayerDeclutter.x made invisible.
static void glassBehindRoundButtons(UIView *host) {
    static char rowKey;
    UIStackView *row = (UIStackView *)SGFindRemembered(host, &rowKey, ^BOOL(UIView *v) { return SGIsRow(v); });
    if (!row) return;
    [row layoutIfNeeded];
    NSUInteger index = 0;
    for (UIView *child in row.arrangedSubviews) {
        CGRect f = SGFrameIn(child, host);
        if (child.hidden || child.alpha == 0 || f.size.width < 20 || f.size.height < 20) continue;
        if (f.size.width > f.size.height * 1.4) continue;
        CGFloat side = MAX(kButtonMin, MIN(MAX(f.size.width, f.size.height), kButtonMax));
        UIView *glass = SGGlassAt(host, index++);
        // Dark whatever the system is set to: the player is presented outside the navigation stacks
        // Spotify makes dark itself, so its panes took the system's light glass on a phone in light mode.
        if (glass.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        CGRect frame = CGRectMake(CGRectGetMidX(f) - side / 2, CGRectGetMidY(f) - side / 2, side, side);
        static char shapeKey;
        BOOL reshape = glass.bounds.size.height != side || !objc_getAssociatedObject(glass, &shapeKey);
        if (!CGRectEqualToRect(glass.frame, frame)) glass.frame = frame;
        if (reshape) {
            SGShapeGlass(glass, side / 2, YES);
            objc_setAssociatedObject(glass, &shapeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    SGHideGlassFrom(host, index);
}

%hook _TtC20NowPlaying_ModesImpl18HeaderElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host) return;
    [headers addObject:host];
    if (headerGlass) glassBehindRoundButtons(host);
}
%end

#pragma mark - the cover behind the player

static char kBackdropKey;

static UIImage *sg_cover;       // the cover the backdrop stands on, compared by pointer
static UIImage *sg_coverSmall;

static void showCover(UIImage *cover) {
    if (cover == sg_cover) return;
    sg_cover = cover;
    sg_coverSmall = cover ? SGBackdropSample(cover) : nil;
    for (UIView *plane in planes.allObjects) {
        UIImageView *view = SGBackdropImageView(objc_getAssociatedObject(plane, &kBackdropKey));
        if (!view) continue;
        [UIView transitionWithView:view duration:0.3 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            view.image = sg_coverSmall;
        } completion:nil];
    }
}

static UIView *backdropIn(UIView *plane) {
    UIView *backdrop = objc_getAssociatedObject(plane, &kBackdropKey);
    if (backdrop) return backdrop;

    backdrop = SGBackdropMake(plane.bounds, SGFlag(SGKeyAmoled, NO) ? 1 : 0.94);
    UIImageView *cover = SGBackdropImageView(backdrop);
    cover.image = sg_coverSmall;
    objc_setAssociatedObject(plane, &sg_npvPaintKey, [SGCardPaint new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(plane, &kBackdropKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return backdrop;
}

static void placeBackdrop(UIView *plane) {
    if (plane.bounds.size.height < 200) return;
    sg_npvBackdropRoot = plane;
    UIView *backdrop = backdropIn(plane);
    SGStripPlayerSurface(plane, objc_getAssociatedObject(plane, &sg_npvPaintKey), backdrop);
    if (backdrop.superview != plane) [plane insertSubview:backdrop atIndex:0];
}

static void removeBackdrop(UIView *plane) {
    [objc_getAssociatedObject(plane, &kBackdropKey) removeFromSuperview];
    [(SGCardPaint *)objc_getAssociatedObject(plane, &sg_npvPaintKey) restore];
    objc_setAssociatedObject(plane, &sg_npvPaintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(plane, &kBackdropKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *plane = ((UIViewController *)self).viewIfLoaded;
    if (!plane) return;
    [planes addObject:plane];
    if (backdropOn) placeBackdrop(plane);
}
%end

static void refreshArtwork(UIScrollView *list) {
    placeNativeVideo(list, backdropOn ? kArtRadius : 0);
    if (!backdropOn) return;
    BOOL missing = NO;
    UIImage *cover = SGNativeArtwork(SGNativeFrontCell(list), &missing);
    if (cover || missing) showCover(cover);
}

%hook _TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView
- (void)layoutSubviews {
    %orig;
    [lists addObject:(UIScrollView *)self];
    refreshArtwork((UIScrollView *)self);
}
%end

#pragma mark - what the cover behind it changes around the player

BOOL SGInPlayerCover(UIView *view) {
    Class party = SGClassOnce(NSClassFromString(@"_TtC39ListeningParties_NowPlayingViewModeImpl34NowPlayingLiveRoomCoverArtCellImpl"));
    for (UIView *v = view.superview; v; v = v.superview) {
        if (SGNativeIsCoverCell(v) || [v isKindOfClass:party]) return YES;
    }
    return NO;
}

static void styleTilt(UIView *tilt) {
    CGSize size = tilt.bounds.size;
    // The player's cover only; the bar downstairs carries a 40pt one of its own.
    if (size.width < SGNativeCoverMinWidth || !SGInPlayerCover(tilt)) return;
    SGForEachView(tilt, ^(UIView *view) {
        if (view == tilt || [view isKindOfClass:SGNativeVideoCover.class] || !CGSizeEqualToSize(view.bounds.size, size)) return;
        if (![restorations objectForKey:view]) {
            CGFloat radius = view.layer.cornerRadius;
            CALayerCornerCurve curve = view.layer.cornerCurve;
            BOOL clipped = view.clipsToBounds;
            [restorations setObject:^(UIView *v) {
                v.layer.cornerRadius = radius;
                v.layer.cornerCurve = curve;
                v.clipsToBounds = clipped;
            } forKey:view];
        }
        if (view.layer.cornerRadius != kArtRadius) view.layer.cornerRadius = kArtRadius;
        if (![view.layer.cornerCurve isEqual:kCACornerCurveContinuous]) view.layer.cornerCurve = kCACornerCurveContinuous;
        if (!view.clipsToBounds) view.clipsToBounds = YES;
    });
    static char kShadowPathKey;
    if (![restorations objectForKey:tilt]) {
        id color = (__bridge id)tilt.layer.shadowColor, path = (__bridge id)tilt.layer.shadowPath;
        float opacity = tilt.layer.shadowOpacity;
        CGFloat radius = tilt.layer.shadowRadius;
        CGSize offset = tilt.layer.shadowOffset;
        [restorations setObject:^(UIView *v) {
            v.layer.shadowColor = (__bridge CGColorRef)color;
            v.layer.shadowPath = (__bridge CGPathRef)path;
            v.layer.shadowOpacity = opacity;
            v.layer.shadowRadius = radius;
            v.layer.shadowOffset = offset;
            objc_setAssociatedObject(v, &kShadowPathKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } forKey:tilt];
    }
    if (!CGColorEqualToColor(tilt.layer.shadowColor, UIColor.blackColor.CGColor)) tilt.layer.shadowColor = UIColor.blackColor.CGColor;
    if (tilt.layer.shadowOpacity != 0.45f) tilt.layer.shadowOpacity = 0.45f;
    if (tilt.layer.shadowRadius != 32) tilt.layer.shadowRadius = 32;
    if (!CGSizeEqualToSize(tilt.layer.shadowOffset, CGSizeMake(0, 12))) tilt.layer.shadowOffset = CGSizeMake(0, 12);
    // A path made once per size, kept while the layer still holds that very path: one Spotify sets is replaced.
    CGPathRef path = tilt.layer.shadowPath;
    if (!path || path != (__bridge CGPathRef)objc_getAssociatedObject(tilt, &kShadowPathKey)
        || !CGRectEqualToRect(CGPathGetBoundingBox(path), tilt.bounds)) {
        tilt.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:tilt.bounds cornerRadius:kArtRadius].CGPath;
        objc_setAssociatedObject(tilt, &kShadowPathKey, (__bridge id)tilt.layer.shadowPath, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%hook _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView
- (void)layoutSubviews {
    %orig;
    [tilts addObject:(UIView *)self];
    if (backdropOn) styleTilt((UIView *)self);
}
%end

static void dimLyrics(UIView *view) {
    if (view.alpha == 0.72) return;
    if (![restorations objectForKey:view]) {
        CGFloat alpha = view.alpha;
        [restorations setObject:^(UIView *v) { v.alpha = alpha; } forKey:view];
    }
    view.alpha = 0.72;
}

%hook _TtC22Lyrics_NPVContainerKit19LyricsContainerView
- (void)layoutSubviews {
    %orig;
    // White at full strength, and alone in the space under the artwork, the line reads louder than
    // the title it sits above. PlayerDeclutter.x hides the same view outright.
    [lyrics addObject:(UIView *)self];
    if (backdropOn) dimLyrics((UIView *)self);
}
%end

static UIFont *timeFont(void) {
    static UIFont *font;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    });
    return font;
}

static void placeDuration(UIView *host) {
    if (!host) return;
    SGAudioQualityPlaceBadge(host);
    static char sliderKey;
    UISlider *slider = (UISlider *)SGFindRemembered(host, &sliderKey, ^BOOL(UIView *view) {
        return [view isKindOfClass:UISlider.class] && [view.accessibilityIdentifier isEqual:@"SPTNowPlayingSliderV2"];
    });
    if (slider) SGTransitionGlowPlace(slider, nil, slider.minimumTrackTintColor ?: UIColor.whiteColor);
}

static void styleDuration(UIView *host) {
    SGForEachView(host, ^(UIView *view) {
        UILabel *label = (UILabel *)view;
        if (![view isKindOfClass:UILabel.class] || label.font.pointSize > 11 || label.font == timeFont()) return;
        UIFont *font = label.font;
        [restorations setObject:^(UIView *v) {
            if (((UILabel *)v).font == timeFont()) ((UILabel *)v).font = font;
        } forKey:label];
        label.font = timeFont();
    });
}

%hook _TtC20NowPlaying_ModesImpl19DurationElementUnit
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host) return;
    placeDuration(host);
    [durations addObject:host];
    if (backdropOn) styleDuration(host);
}
%end

// A Free account's player is the Reinvented Free mode's, whose duration unit is a class of its own with the same times.
%hook _TtC32ReinventFree_ReinventFreeNpvImpl20DurationElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    placeDuration(((UIViewController *)self).viewIfLoaded);
}
%end

static void refreshAppearance(void) {
    BOOL glass = SGFlag(SGKeyPlayer, NO);
    if (headerGlass != glass) {
        headerGlass = glass;
        for (UIView *host in headers.allObjects) {
            if (glass) glassBehindRoundButtons(host);
            else SGHideGlassFrom(host, 0);
        }
    }
    BOOL artwork = SGFlag(SGKeyPlayerBackdrop, NO);
    if (backdropOn == artwork) return;
    backdropOn = artwork;
    if (artwork) {
        restorations = [NSMapTable weakToStrongObjectsMapTable];
        for (UIView *plane in planes.allObjects) placeBackdrop(plane);
        for (UIView *tilt in tilts.allObjects) styleTilt(tilt);
        for (UIView *view in lyrics.allObjects) dimLyrics(view);
        for (UIView *host in durations.allObjects) styleDuration(host);
    } else {
        sg_npvBackdropRoot = nil;
        sg_cover = sg_coverSmall = nil;
        for (UIView *plane in planes.allObjects) removeBackdrop(plane);
        for (UIView *view in restorations.keyEnumerator.allObjects) [restorations objectForKey:view](view);
        restorations = nil;
    }
    for (UIScrollView *list in lists.allObjects) refreshArtwork(list);
}

%ctor {
    if (!SGNativeUI()) return;
    headers = [NSHashTable weakObjectsHashTable];
    planes = [NSHashTable weakObjectsHashTable];
    tilts = [NSHashTable weakObjectsHashTable];
    lyrics = [NSHashTable weakObjectsHashTable];
    durations = [NSHashTable weakObjectsHashTable];
    lists = [NSHashTable weakObjectsHashTable];
    SGObserveNativePreferences(^{ refreshAppearance(); });
    %init;
    SGRequireClasses(@[
        @"_TtC20NowPlaying_ModesImpl18HeaderElementsUnit",
        @"_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController",
        @"_TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView",
        @"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView",
        @"_TtC22Lyrics_NPVContainerKit19LyricsContainerView",
        @"_TtC20NowPlaying_ModesImpl19DurationElementUnit",
        @"_TtC32ReinventFree_ReinventFreeNpvImpl20DurationElementsUnit",
    ]);
}
