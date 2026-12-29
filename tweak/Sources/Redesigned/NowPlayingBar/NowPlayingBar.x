// The redesign's now playing bar: the album-colored card becomes a glass card with round (or rounded square)
// artwork and the progress line under the text, and a Next button after play on request; on an iPad of regular width
// a capsule with shuffle, repeat, lyrics and queue too ("the iPad capsule"). Spotify's own labels, buttons and
// gestures stay in place.
//
// The full screen player morphs the bar's own card and artwork into the cover art. The bar was
// written to hand itself back to Spotify for that animation, from NowPlaying_ViewPageImpl's
// Show/CloseFullscreenAnimatedTransitioning, but Spotify 9.1.78 never runs the player through those,
// so the handback never happened and is gone; if the morph ever reads as a cut, the place to start is
// Shared/Player/PlayerEvents.h, which does fire. What does move with the player is a stand-in of the
// bar, which BarTransition.x keeps glass behind.
//
// Tree (trees/home.txt): NowPlayingBarContainerViewController.view 402x56 > NowPlayingBarViewController.view
//   at {8,0} 386x56 > UIView 386x56 (the painted card) > artwork 40x40 r=4, title stack,
//   progress line 370x2 at the bottom. The glass pane goes on the container's view.
// On an iPad of regular width (9.1.90) the bar stands beside the tab bar at the window's trailing foot:
//   CompactNowPlayingViewController's TouchPassthroughView 368x92 > the container's view 368x76 > the bar's view at
//   {8,0} 352x76, a 60x60 cover, the row {68,16} 276x44 of the information and the buttons (device, add, play).
//
// In a Jam Spotify puts a "Jam by ..." strip on the bar, a SwiftUI _UIHostingView of
// Jam_AttachmentsImpl.JamHatElement as wide as the card and 44pt high, and grows the bar by its height
// (386x100, the track card at y = 44). It paints the strip, or a view around the strip and the track, as
// well, so the card is the painted view that holds the track and has no strip in it. The strip stays out
// of the card's glass and gets a pane of its own above it, since its own paint goes clear with the rest.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRRepaint.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRPress.h"
#import "Settings/SGMarquee.h"
#import "NowPlayingBar.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Theme/AppLook.h"
#import "BarSwipe.h"
#import "Shared/Player/TrackArtists.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Navbar/BarGeometry.h"
#import "Redesigned/Navbar/BarVisualState.h"
#import "Redesigned/Navbar/BarTint.h"
#import "Core/SGAccentWash.h"
#import "Redesigned/Kit/SGRPlayingColour.h"
#import "Redesigned/Navbar/TabBarLegacy.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerTheme.h"
#import "Redesigned/Player/PlayerQueue.h"
#import "Settings/SGModPage.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGBarProgress.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

static const CGFloat kCardRadius = 24;
static const CGFloat kCompactArtworkPt = 34;
// The strip's pane is this much smaller than the strip at each end, so a gap parts it from the card's glass.
static const CGFloat kStripInset = 4;
// Pressed, the card sinks to this and a veil this dark goes over it, as the Music app's mini player does.
static const CGFloat kCardPressScale = 0.97, kCardPressDim = 0.22;
// Rounded square's corners on the phone cover.
static const CGFloat kArtworkSquareRadius = 8;
// The cover's largest side: the phone's card's is 40 pt, the iPad's 60 pt.
static const CGFloat kCardArtworkMax = 48, kCapsuleArtworkMax = 64;
// kRoundedKey marks the cover's views this file rounded, so a change of shape rounds them again.
static char kGlassKey, kStripGlassKey, kDimKey, kRoundedKey;
static __weak UIView *sg_card;
static __weak UIView *sg_cardGlass;
static CGFloat sg_glassRadius;

static void refreshMiniTint(void) {
    UIView *pane = sg_cardGlass;
    if (!pane) return;
    UIUserInterfaceStyle style = SGRBarStyle();
    if (pane.overrideUserInterfaceStyle != style) pane.overrideUserInterfaceStyle = style;
    if (SGBelowiOS26() && [pane isKindOfClass:UIVisualEffectView.class] && ![pane conformsToProtocol:@protocol(SGAdaptiveGlass)]) {
        UIView *content = ((UIVisualEffectView *)pane).contentView;
        // Round the shade itself; clipping the native effect would cut off its shadow.
        content.layer.cornerCurve = kCACornerCurveContinuous;
        content.layer.cornerRadius = sg_glassRadius;
        content.backgroundColor = SGRThemeEnabled() ? nil : [UIColor colorWithWhite:0 alpha:0.45];
    }
    NSInteger mode = SGInt(SGRKeyMiniTintMode, SGRMiniTintDefault);
    UIColor *color = mode == SGRMiniTintCustom ? SGColorRGB(SGRMiniTintRGB()) :
                     mode == SGRMiniTintArtwork ? SGRPalette.playingColour : SGAccentWash(0.10);
    UIColor *film = mode == SGRMiniTintDefault && color && !SGRThemeEnabled() ? color : SGRBarFilmColor(color);
    SGRPlaceBarFilm(pane, film, sg_glassRadius, NO);
}
static __weak UIView *sg_cardArtwork;
static __weak UIView *sg_hiddenCover;
static SGRBarSwipe *sg_swipe;
// The view a music video plays in, masked to the cover's shape in its middle with these corners (maskVideoCover).
static __weak UIView *sg_videoCover;
static CGFloat sg_videoRadius;
static __weak UIView *sg_progress;
__weak UIView *sgr_hiddenBarProgress;
static __weak UIViewController *sg_container;
// The container's view while it stands in the minimized tab bar's row, below the page that holds it.
static __weak UIView *sg_inline;
// The card is the iPad capsule (SGRPlayerIPadRegular; "the iPad capsule" below).
static BOOL sg_capsule;
static BOOL sg_compact, sg_wide;

BOOL SGRBarIsInline(void) {
    return sg_inline != nil;
}

UIView *SGRNowPlayingArtworkView(void) {
    if (sg_inline || sg_swipe.preview || sg_cardArtwork == sg_videoCover || ![sg_cardArtwork isDescendantOfView:sg_card]) return nil;
    return sg_cardArtwork;
}

#pragma mark - the press

// The card sinks by a sublayerTransform of the container's view about the card's middle: its transform is
// the row's move (placeInline) and its children's frames are Spotify's, and this touches neither. The veil
// sits over the card in the same view, so it sinks with it; the glass itself never fades (SGRGlass.h).
static BOOL sg_cardPressed;

#import "Redesigned/Radio/RadioNowPlaying.h"
#import "Redesigned/Radio/RadioPlayer.h"

static __weak UIView *sg_radioMini;
static __weak UIView *sg_radioHiddenContent;

UIView *SGRNowPlayingRadioMini(void) {
    return sg_radioMini;
}

static void radioBarChanged(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGRRadioBarDidChange object:nil];
}

static void placeRadioMini(UIView *host, UIView *bar, UIView *mini, CGRect frame, CGFloat radius) {
    if (mini && mini != sg_radioMini) SGRObserveVisibility(mini, ^{ radioBarChanged(); });
    if (sg_radioMini.superview != host || sg_radioMini != mini) [sg_radioMini removeFromSuperview];
    if (sg_radioHiddenContent != bar || !mini) {
        sg_radioHiddenContent.accessibilityElementsHidden = NO;
        sg_radioHiddenContent = nil;
    }
    sg_radioMini = mini;
    if (!mini) return;
    if (bar != host && !bar.accessibilityElementsHidden) {
        bar.accessibilityElementsHidden = YES;
        sg_radioHiddenContent = bar;
    }
    if (mini.superview != host) [host addSubview:mini];
    else if (host.subviews.lastObject != mini) [host bringSubviewToFront:mini];
    BOOL moved = !CGRectEqualToRect(mini.frame, frame);
    mini.frame = frame;
    mini.layer.cornerRadius = radius;
    if (moved) radioBarChanged();
}

static void pressCard(BOOL pressed, BOOL animated) {
    UIView *host = sg_container.viewIfLoaded;
    UIView *glass = sg_cardGlass;
    if (!host) return;
    sg_cardPressed = pressed;
    CATransform3D sink = CATransform3DIdentity;
    if (pressed && glass.superview == host && !SGRReduceMotion()) {
        CGRect bounds = host.bounds, card = glass.frame;
        CGFloat dx = CGRectGetMidX(card) - CGRectGetMidX(bounds), dy = CGRectGetMidY(card) - CGRectGetMidY(bounds);
        // Applied right to left: to the card's middle, scaled, back.
        sink = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), kCardPressScale, kCardPressScale, 1), -dx, -dy, 0);
    }
    SGRPressAnimateLayer(host.layer, @"sublayerTransform", [NSValue valueWithCATransform3D:sink], animated);
    UIView *dim = objc_getAssociatedObject(host, &kDimKey);
    if (!dim) return;
    if (!animated) {
        [dim.layer removeAllAnimations];
        dim.alpha = 0;
        return;
    }
    SGRAnimate(pressed ? SGRMotionRespond : SGRMotionFade, ^{ dim.alpha = pressed ? 1 : 0; }, nil);
}

// The card at rest at once, pressed or springing back: the player grows from the card at rest.
static void settlePress(void) {
    UIView *host = sg_container.viewIfLoaded;
    if (!host || (!sg_cardPressed && ![host.layer animationForKey:@"sublayerTransform"])) return;
    pressCard(NO, NO);
}

static void settleCard(void) {
    [sg_swipe reset];
    settlePress();
}

// Touches on the card press it; the card's own buttons (play, devices, add) and the Jam strip do not. Spotify's
// tap still opens the player and its swipes still turn the page: the watcher takes nothing from them.
static void watchCard(UIView *host, CGRect card, CGFloat radius) {
    UIView *dim = objc_getAssociatedObject(host, &kDimKey);
    if (!dim) {
        dim = [UIView new];
        dim.userInteractionEnabled = NO;
        dim.isAccessibilityElement = NO;
        dim.accessibilityElementsHidden = YES;
        dim.alpha = 0;
        dim.backgroundColor = [UIColor colorWithWhite:0 alpha:kCardPressDim];
        dim.layer.zPosition = 1;
        dim.layer.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(host, &kDimKey, dim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakHost = host;
        SGRPressWatch(host, SGRPressKindScrolling, ^BOOL(UITouch *touch) {
            UIView *view = weakHost;
            UIView *glass = sg_cardGlass;
            if (!view || glass.superview != view || !glass.window) return NO;
            return CGRectContainsPoint(glass.frame, [touch locationInView:view]) && !SGRPressOnSmallControl(touch, view);
        }, ^(BOOL pressed, BOOL tapped) {
            pressCard(pressed, YES);
        });
        SGLog(@"now playing card: pressed under the finger");
    }
    if (dim.superview != host) [host addSubview:dim];
    [UIView performWithoutAnimation:^{
        dim.frame = card;
        dim.layer.cornerRadius = radius;
    }];
}

static CGFloat cardRadius(CGFloat height) {
    if (SGAeroMode()) return MIN(16, height/2);
    if (SGCurrentVisualMode()) return SGRModeSurfaceRadius(SGRModeBar, height);
    if (SGRLookNow().square) return 2;
    return height / 2;
}

CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) {
    // Playlist layout measures the card while a native skip is still awaiting its player report.
    settlePress();
    UIView *glass = sg_cardGlass;
    if (!glass.superview || !glass.window || !host) return CGRectNull;
    if (radius) *radius = cardRadius(glass.bounds.size.height);
    return [host convertRect:glass.bounds fromView:glass];
}

CGRect SGRLegacyNowPlayingTouchRect(UIView *host) {
    return sg_cardGlass.window && sg_cardGlass.window == host.window ? [host convertRect:sg_cardGlass.bounds fromView:sg_cardGlass] : CGRectNull;
}

#if SG_CLOVER
UIView *SGRNowPlayingShaderGlass(void) {
    return sg_cardGlass.window ? sg_cardGlass : nil;
}
#endif

UIView *SGRNowPlayingCardSource(UIView **glass) {
    *glass = sg_cardGlass;
    return sg_card ?: sgr_nowPlayingRoot;
}

UIView *SGRInlineGlassSource(CGFloat *shift) {
    if (!SGBelowiOS26() || !sg_inline.window || !sg_cardGlass.window) return nil;
    if (shift) *shift = sg_inline.transform.ty;
    return sg_cardGlass;
}

void SGRRestoreInlineGlass(void) {
    if (!sg_inline.window) return;
    sg_cardGlass.hidden = NO;
    sg_cardGlass.alpha = 1;
    [sg_container.viewIfLoaded setNeedsLayout];
}

// The square in the middle of `video`'s bounds, the cover's side.
static CGRect videoSquare(UIView *video) {
    CGSize size = video.bounds.size;
    CGFloat side = MIN(size.width, size.height);
    return CGRectMake((size.width - side) / 2, (size.height - side) / 2, side, side);
}

CGRect SGRNowPlayingArtworkFrameIn(UIView *host, CGFloat *radius) {
    settleCard();
    UIView *artwork = sg_cardArtwork;
    if (!artwork.window || !host) return CGRectNull;
    // A video's view shows only the square its mask leaves (maskVideoCover).
    BOOL video = artwork == sg_videoCover;
    if (radius) *radius = video ? sg_videoRadius * fabs(artwork.transform.a) : SGRBarDisplayedRadius(artwork);
    return [host convertRect:video ? videoSquare(artwork) : artwork.bounds fromView:artwork];
}

static BOOL inStrip(UIView *view, UIView *root) {
    for (UIView *v = view; v && v != root; v = v.superview) if (SGBarJamStrip(v)) return YES;
    return NO;
}

static UIView *stripIn(UIView *root) {
    return SGFirstView(root, ^BOOL(UIView *v) {
        if (!SGBarJamStrip(v) || !v.window || v.bounds.size.height < 1) return NO;
        for (UIView *up = v; up && up != root; up = up.superview)
            if (up.hidden || up.alpha < 0.01) return NO;
        return YES;
    });
}

static BOOL eachOutsideStrip(UIView *view, UIView *root, BOOL (^visit)(UIView *)) {
    if (view != root && (view == sg_swipe.preview || view == sg_swipe.metadataPreview || SGBarJamStrip(view))) return NO;
    if (visit(view)) return YES;
    for (UIView *child in view.subviews) if (eachOutsideStrip(child, root, visit)) return YES;
    return NO;
}

// What holds the track on the bar: the title and artist block, else the artwork (a 36 to 48pt square that
// is not a button), never anything in the strip. Nil when neither is there.
static UIView *trackMarker(UIView *bar) {
    __block UIView *info = nil, *artwork = nil;
    eachOutsideStrip(bar, bar, ^BOOL(UIView *v) {
        if (SGClassNamed(v.class, @"InformationContainer")) info = v;
        CGSize size = v.bounds.size;
        BOOL square = size.width >= 36 && size.width <= 48 && fabs(size.width - size.height) < 1;
        if (!artwork && square && ![v isKindOfClass:UIControl.class]) artwork = v;
        return info != nil;
    });
    return info ?: artwork;
}

// A card holds the track and has no strip in it; one with the strip in it only when there is no other.
// Among equals the largest, which outside a Jam is the card it always was.
static BOOL isGoodCard(UIView *card, UIView *bar, UIView *marker) {
    return SGIsInside(card, bar) && !inStrip(card, bar) && (!marker || [marker isDescendantOfView:card]);
}

static UIView *chooseCard(UIView *bar, UIView *marker, UIView *strip) {
    UIView *best = nil;
    BOOL bestHasStrip = NO;
    CGFloat bestArea = 0;
    for (UIView *v in sgr_nowPlayingPainted) {
        // Card sized: the paint itself has gone clear by now.
        if (!SGLooksLikeCard(v, UIColor.whiteColor.CGColor) || !isGoodCard(v, bar, marker)) continue;
        BOOL hasStrip = [strip isDescendantOfView:v];
        CGFloat area = v.bounds.size.width * v.bounds.size.height;
        BOOL better = !best || (hasStrip != bestHasStrip ? !hasStrip : area > bestArea);
        if (!better) continue;
        best = v;
        bestHasStrip = hasStrip;
        bestArea = area;
    }
    return best;
}

// Fallback when nothing is painted: the box around artwork, text and the small buttons.
static CGRect contentBounds(UIView *bar, UIView *target) {
    __block CGRect box = CGRectNull;
    eachOutsideStrip(bar, bar, ^BOOL(UIView *v) {
        if (v.hidden || v.alpha == 0) return NO;
        CGFloat width = v.bounds.size.width;
        BOOL content = ([v isKindOfClass:UIImageView.class] && width >= 20 && width <= 120)
            || [v isKindOfClass:UILabel.class]
            || ([v isKindOfClass:UIControl.class] && width <= 100);
        if (content) box = CGRectUnion(box, SGFrameIn(v, target));
        return NO;
    });
    return CGRectIsNull(box) ? box : CGRectInset(box, -10, -8);
}

static void roundView(UIView *view, CGFloat radius) {
    view.layer.cornerRadius = radius;
    view.layer.cornerCurve = kCACornerCurveContinuous;
}

// The cover's corners for the Player page's Artwork shape (SGRKeyBarArtworkShape), on a card `cardHeight` high.
static CGFloat artworkRadius(CGFloat width, CGFloat cardHeight) {
    SGVisualMode mode = SGCurrentVisualMode();
    if (mode != SGModeNormal) return SGRModeMiniCoverRadiusFor(mode, width, cardHeight);
    if (SGRLookNow().square) return 2;
    if (SGInt(SGRKeyBarArtworkShape, SGRBarDefaultArtworkShape(sg_container.viewIfLoaded.window)) != SGRBarArtworkShapeRoundedSquare) return width / 2;
    if (sg_compact) return kArtworkSquareRadius * width / kCompactArtworkPt;
    return sg_capsule ? MAX(kArtworkSquareRadius, SGRMiniCoverFitRadius(cardHeight / 2, (cardHeight - width) / 2)) : kArtworkSquareRadius;
}

// A music video can play in the cover's place in a view that is not square (Eevee issue #193), which the square cover
// below never takes. With no shown square cover in the card, the view the video plays in -- not square, at least
// kVideoMin each way and no more than twice the card's height either way, starting in the leading third of the card,
// with no text or control in it and in nothing that is one or is the track's title block -- is masked to the square in
// its middle with the cover's corners, so it shows as the cover's shape.
static const CGFloat kVideoMin = 24;
static char kVideoMaskKey;

static BOOL isTextOrControl(UIView *view) {
    return [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIControl.class];
}

// Whether `view` holds text or a control, or sits under one, or under the title block (trackMarker), below `card`.
static BOOL touchesTextOrControl(UIView *view, UIView *card) {
    for (UIView *u = view.superview; u && u != card; u = u.superview) {
        if (isTextOrControl(u) || SGClassNamed(u.class, @"InformationContainer")) return YES;
    }
    return SGFirstView(view, ^BOOL(UIView *v) { return isTextOrControl(v); }) != nil;
}

static UIView *videoCoverIn(UIView *card) {
    CGSize cardSize = card.bounds.size;
    BOOL rtl = card.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    __block UIView *found = nil;
    __block CGFloat nearest = CGFLOAT_MAX;
    SGForEachView(card, ^(UIView *v) {
        if (v == card || inStrip(v, card)) return;
        CGSize size = v.bounds.size;
        if (size.width < kVideoMin || size.height < kVideoMin || size.width > 2 * cardSize.height || size.height > 2 * cardSize.height) return;
        // A square one is a cover, rounded or not, never a video to mask.
        if (fabs(size.width - size.height) < 1) return;
        CGRect frame = [v convertRect:v.bounds toView:card];
        CGFloat lead = rtl ? cardSize.width - CGRectGetMaxX(frame) : CGRectGetMinX(frame);
        if (lead >= cardSize.width / 3 || lead >= nearest || !SGShownUnder(v, card) || touchesTextOrControl(v, card)) return;
        nearest = lead;
        found = v;
    });
    return found;
}

static void maskVideoCover(UIView *video, CGFloat cardHeight) {
    CGRect square = videoSquare(video);
    sg_videoRadius = artworkRadius(square.size.width, cardHeight);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:square cornerRadius:sg_videoRadius];
    CAShapeLayer *mask = objc_getAssociatedObject(video, &kVideoMaskKey);
    if (!mask) {
        mask = [CAShapeLayer layer];
        objc_setAssociatedObject(video, &kVideoMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (video.layer.mask == mask && CGRectEqualToRect(mask.frame, video.bounds) && CGPathEqualToPath(mask.path, path.CGPath)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = video.bounds;
    mask.path = path.CGPath;
    video.layer.mask = mask;
    [CATransaction commit];
}

static void unmaskVideoCover(UIView *video) {
    CAShapeLayer *mask = objc_getAssociatedObject(video, &kVideoMaskKey);
    if (mask && video.layer.mask == mask) video.layer.mask = nil;
}

// Return the outermost view reshaped, or nil if the cover already had its shape.
static UIView *shapeArtwork(UIView *view, UIView *card, CGFloat visibleHeight) {
    CGSize size = view.bounds.size;
    CGFloat radius = artworkRadius(size.width, visibleHeight);
    CALayerCornerCurve curve = radius >= size.width / 2 ? kCACornerCurveCircular : kCACornerCurveContinuous;
    BOOL ours = objc_getAssociatedObject(view, &kRoundedKey) != nil;
    if (ours && view.layer.cornerRadius == radius && view.clipsToBounds && view.layer.cornerCurve == curve) {
        // A reused cover's model radius can already be correct while its presentation is still square.
        [view.layer removeAnimationForKey:@"cornerRadius"];
        return nil;
    }
    // Leave Spotify's own round cover as it is.
    if (!ours && radius < size.width / 2 && view.layer.cornerRadius >= size.width / 2) return nil;
    UIView *outer = view;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *u = view; u && u != card && CGSizeEqualToSize(u.bounds.size, size); u = u.superview) {
        [u.layer removeAnimationForKey:@"cornerRadius"];
        if (u.layer.cornerRadius != radius) u.layer.cornerRadius = radius;
        if (u.layer.cornerCurve != curve) u.layer.cornerCurve = curve;
        if (!u.clipsToBounds) u.clipsToBounds = YES;
        if (!objc_getAssociatedObject(u, &kRoundedKey)) objc_setAssociatedObject(u, &kRoundedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        outer = u;
    }
    [CATransaction commit];
    return outer;
}

void SGRBarRestoreArtworkShape(UIView *artwork) {
    if (artwork != sg_videoCover && objc_getAssociatedObject(artwork, &kRoundedKey))
        shapeArtwork(artwork, sg_card, sg_cardGlass.bounds.size.height);
}

static void restyleCardContent(UIView *card, CGFloat visibleHeight) {
    BOOL hideCover = SGHidden(SGRHideBarCover);
    if (!hideCover && sg_hiddenCover) {
        sg_hiddenCover.hidden = NO;
        sg_hiddenCover = nil;
    }
    // The video is looked for again on every pass, and only while there is no square cover.
    __block UIView *shownArtwork = nil;
    __block BOOL squareCover = NO;
    eachOutsideStrip(card, card, ^BOOL(UIView *v) {
        CGSize size = v.bounds.size;
        // 40 pt on the phone's card, 60 pt on the iPad's capsule (the iPad's bar, 9.1.90).
        BOOL holder = [v.accessibilityIdentifier isEqual:@"Encore.ImageView"];
        BOOL square = size.width >= 36 && size.width <= (sg_capsule || holder ? kCapsuleArtworkMax : kCardArtworkMax) && fabs(size.width - size.height) < 1;
        if (!square || isTextOrControl(v)) return NO;
        // The bridge can put a still in the empty Encore holder before the native bitmap arrives.
        if (v.layer.cornerRadius <= 0) {
            if (!holder && ![v isKindOfClass:UIImageView.class] &&
                !objc_getAssociatedObject(v, &kRoundedKey)) return NO;
            CGRect box = [v convertRect:v.bounds toView:card];
            BOOL rtl = card.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            CGFloat leading = rtl ? CGRectGetMaxX(card.bounds) - CGRectGetMaxX(box) : CGRectGetMinX(box) - CGRectGetMinX(card.bounds);
            if (leading >= card.bounds.size.width / 3 || touchesTextOrControl(v, card)) return NO;
        }
        // A hidden cover is still shaped for when it shows again, but only a shown one is the cover the bar shows.
        BOOL shown = SGShownUnder(v, card);
        if (shown) squareCover = YES;
        UIView *outer = shapeArtwork(v, card, visibleHeight);
        if (shown && (!shownArtwork || ![v isDescendantOfView:shownArtwork])) shownArtwork = outer ?: shownArtwork ?: v;
        return NO;
    });
    if (SGCurrentVisualMode() == SGModeBubbles && shownArtwork && objc_getAssociatedObject(shownArtwork, &kRoundedKey) && !shownArtwork.layer.borderWidth) {
        shownArtwork.layer.borderColor = [UIColor colorWithRed:.72 green:.94 blue:1 alpha:.58].CGColor;
        shownArtwork.layer.borderWidth = 1 / MAX(1, shownArtwork.traitCollection.displayScale);
    }
    UIView *video = squareCover ? nil : videoCoverIn(card);
    UIView *visible = shownArtwork ?: video;
    if (hideCover) {
        UIView *coverTarget = visible ?: ([sg_hiddenCover isDescendantOfView:card] ? sg_hiddenCover : nil);
        if (coverTarget) {
            UIView *item = coverTarget;
            while (item.superview && item.superview != card && ![item.superview isKindOfClass:UIStackView.class]) item = item.superview;
            UIView *toHide = [item.superview isKindOfClass:UIStackView.class] ? item : coverTarget;
            if (sg_hiddenCover && sg_hiddenCover != toHide) sg_hiddenCover.hidden = NO;
            toHide.hidden = YES;
            sg_hiddenCover = toHide;
        }
        if (sg_cardArtwork) SGRBarMotionStop();
        sg_cardArtwork = nil;
        if (sg_videoCover) {
            unmaskVideoCover(sg_videoCover);
            sg_videoCover = nil;
        }
        return;
    }
    static __weak UIView *scaled;
    if (scaled && (scaled != visible || !sg_compact)) {
        scaled.transform = CGAffineTransformIdentity;
        scaled = nil;
    }
    if (visible && sg_compact) {
        scaled = visible;
        CGFloat scale = kCompactArtworkPt / MIN(visible.bounds.size.width, visible.bounds.size.height);
        CGAffineTransform shrink = CGAffineTransformMakeScale(scale, scale);
        if (!CGAffineTransformEqualToTransform(visible.transform, shrink)) visible.transform = shrink;
    }
    SGRAnimatedCovers *arbiter = SGRExtraCovers();
    if (SGCurrentVisualMode() == SGModeTokyoStereo) {
        if (sg_cardArtwork != shownArtwork) SGRModeRemoveReflection(sg_cardArtwork);
        if (shownArtwork && objc_getAssociatedObject(shownArtwork, &kRoundedKey) &&
            ![arbiter hasOtherVideo:shownArtwork.layer]) SGRModeFinishCover(shownArtwork);
        else SGRModeRemoveReflection(shownArtwork);
    }
    __weak UIView *weakCard = card;
    if (shownArtwork || sg_cardArtwork == sg_videoCover || ![sg_cardArtwork isDescendantOfView:card]) sg_cardArtwork = shownArtwork;
    [arbiter barCard:card shape:shownArtwork admission:^BOOL {
        return weakCard && !videoCoverIn(weakCard) && ![arbiter hasOtherVideo:weakCard.layer];
    }];
    if (sg_videoCover && sg_videoCover != video) unmaskVideoCover(sg_videoCover);
    sg_videoCover = video;
    if (video) {
        maskVideoCover(video, visibleHeight);
        sg_cardArtwork = video;
    }
}

static CGRect progressFrame(CGRect frame) {
    const CGFloat stroke = 1, clearance = 2;
    // The full-height inline pane can overhang Spotify's clipped track card.
    if (sg_inline && sg_card && frame.size.height > sg_card.bounds.size.height)
        frame = CGRectInset(frame, 0, (frame.size.height - sg_card.bounds.size.height) / 2);
    CGFloat radius = cardRadius(frame.size.height);
    // Round the lower chord inward and leave a point between each cap and the glass rim.
    CGFloat depth = MIN(radius, clearance);
    CGFloat inset = ceil(radius - sqrt(depth * (2 * radius - depth))) + 1;
    return CGRectMake(CGRectGetMinX(frame) + inset, CGRectGetMaxY(frame) - clearance - stroke,
                      CGRectGetWidth(frame) - 2 * inset, stroke);
}

static UIView *unnamedProgress(UIView *card) {
    __block UIView *progress = sg_progress;
    if (![progress isDescendantOfView:card] || progress.frame.size.height > SGBarLineMaxHeight || inStrip(progress, card)) {
        progress = nil;
        eachOutsideStrip(card, card, ^BOOL(UIView *v) {
            if (SGBarProgressLine(v)) progress = v;
            return progress != nil;
        });
        sg_progress = progress;
    }
    return progress;
}

static void placeUnnamedProgress(UIView *progress, UIView *host, CGRect frame) {
    CGRect target = [progress.superview convertRect:progressFrame(frame) fromView:host];
    progress.layer.cornerRadius = target.size.height / 2;
    progress.clipsToBounds = YES;
    if (!CGRectEqualToRect(progress.frame, target)) {
        progress.frame = target;
        [progress setNeedsLayout];
        [progress layoutIfNeeded];
    }
}

// The strip's own pane, a strip high less the gaps, on the card's side the strip is on. It is measured from
// the card's settled frame and the strip's height, not from the strip's frame: Spotify animates the strip
// in, and a pane taken from it mid-way sat about 12pt off and cut its ⋯ button. The glass comes in and goes
// by its effect, never by alpha (SGRGlass.h).
static BOOL paneShown(UIView *pane) {
    return [pane isKindOfClass:UIVisualEffectView.class] && ![pane conformsToProtocol:@protocol(SGAdaptiveGlass)] ? ((UIVisualEffectView *)pane).effect != nil : pane.alpha > 0;
}
static void placeStripGlass(UIView *host, UIView *strip, CGRect card, BOOL above) {
    UIView *pane = objc_getAssociatedObject(host, &kStripGlassKey);
    if (!strip) {
        if (paneShown(pane)) {
            SGRAnimate(SGRMotionExit, ^{ SGRShowGlass(pane, NO); }, nil);
            if (SGRUIKitTabBarOn()) SGPlayerBarMoved();
        }
        return;
    }
    BOOL made = pane != nil;
    pane = SGGlassFor(host, &kStripGlassKey);
    if (!made) {
        SGRShowGlass(pane, NO);
        pane.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    CGFloat height = strip.bounds.size.height;
    CGRect frame = CGRectMake(card.origin.x, above ? CGRectGetMinY(card) - height : CGRectGetMaxY(card), card.size.width, height);
    frame = CGRectInset(frame, 0, kStripInset);
    BOOL shown = paneShown(pane);
    BOOL changed = !shown || !CGRectEqualToRect(pane.frame, frame);
    pane.frame = frame;
    SGShapeGlass(pane, MIN(kCardRadius, pane.bounds.size.height / 2), NO);
    if (!shown) SGRAnimate(SGRMotionRespond, ^{ SGRShowGlass(pane, YES); }, nil);
    if (changed && SGRUIKitTabBarOn()) SGPlayerBarMoved();
}

// The bar's left and right edges in its superview, set through the constants of the constraints that hold
// them there (their constants as Spotify set them kept to go back to), or through its frame when it is laid
// out by frame. A frame alone does not move a view laid out by constraints, nor what is constrained inside
// it (harness/tabbar). NO, with nothing changed, when its edges are held some other way, or right to left
// unless `mirrored` (the iPad capsule's), whose leading and trailing constants count from the right.
static NSMapTable<NSLayoutConstraint *, NSNumber *> *sg_constants;
static CGRect sg_fullFrame, sg_narrowFrame;

static void restoreEdges(UIView *bar) {
    for (NSLayoutConstraint *constraint in sg_constants) constraint.constant = [[sg_constants objectForKey:constraint] doubleValue];
    [sg_constants removeAllObjects];
    if (bar.translatesAutoresizingMaskIntoConstraints && CGRectEqualToRect(bar.frame, sg_narrowFrame)) bar.frame = sg_fullFrame;
    sg_narrowFrame = CGRectNull;
}

// Each constraint of the superview's that holds one of the bar's sides to the same side of the superview: whether it is
// the left side, whether the bar is its first item, the sign its constant has (-1 for leading and trailing right to left)
// and that side's x in the superview. A constant is `sign` times the first item's side less the second's.
static void eachEdgeConstraint(UIView *bar, void (^each)(NSLayoutConstraint *constraint, BOOL isLeft, BOOL barFirst, CGFloat sign, CGFloat edge)) {
    UIView *superview = bar.superview;
    BOOL rtl = superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (NSLayoutConstraint *constraint in superview.constraints) {
        NSLayoutAttribute attribute = constraint.firstAttribute;
        BOOL barFirst = constraint.firstItem == bar && constraint.secondItem == superview;
        if (!constraint.active || constraint.relation != NSLayoutRelationEqual || constraint.multiplier != 1 || attribute != constraint.secondAttribute
            || (!barFirst && !(constraint.secondItem == bar && constraint.firstItem == superview))) continue;
        BOOL directional = attribute == NSLayoutAttributeLeading || attribute == NSLayoutAttributeTrailing;
        if (!directional && attribute != NSLayoutAttributeLeft && attribute != NSLayoutAttributeRight) continue;
        BOOL isLeft = attribute == NSLayoutAttributeLeft || (attribute == NSLayoutAttributeLeading && !rtl)
            || (attribute == NSLayoutAttributeTrailing && rtl);
        each(constraint, isLeft, barFirst, directional && rtl ? -1 : 1, isLeft ? 0 : superview.bounds.size.width);
    }
}

static BOOL setEdges(UIView *bar, CGFloat left, CGFloat right, BOOL mirrored) {
    UIView *superview = bar.superview;
    if (bar.translatesAutoresizingMaskIntoConstraints) {
        CGRect frame = CGRectMake(left, bar.frame.origin.y, right - left, bar.frame.size.height);
        if (!CGRectEqualToRect(bar.frame, sg_narrowFrame)) sg_fullFrame = bar.frame;
        sg_narrowFrame = frame;
        if (!CGRectEqualToRect(bar.frame, frame)) bar.frame = frame;
        return YES;
    }
    if (!mirrored && !SGRUIKitTabBarOn() && superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) return NO;
    if (!sg_constants) sg_constants = [NSMapTable weakToStrongObjectsMapTable];
    __block NSUInteger held = 0;
    eachEdgeConstraint(bar, ^(NSLayoutConstraint *constraint, BOOL isLeft, BOOL barFirst, CGFloat sign, CGFloat edge) {
        if (![sg_constants objectForKey:constraint]) [sg_constants setObject:@(constraint.constant) forKey:constraint];
        CGFloat value = isLeft ? left : right;
        CGFloat constant = sign * (barFirst ? value - edge : edge - value);
        if (constraint.constant != constant) constraint.constant = constant;
        held |= isLeft ? 1 : 2;
    });
    if (held == 3) return YES;
    restoreEdges(bar);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"now playing bar: its edges are not held by its superview's constraints, so it keeps Spotify's"); });
    return NO;
}

// The bar's sides where Spotify puts them, whatever this file has set: its frame or the constants Spotify gave the
// constraints that hold them. NO when its sides are held some other way.
static BOOL spotifyEdges(UIView *bar, CGFloat *left, CGFloat *right) {
    if (bar.translatesAutoresizingMaskIntoConstraints) {
        CGRect frame = CGRectEqualToRect(bar.frame, sg_narrowFrame) ? sg_fullFrame : bar.frame;
        *left = CGRectGetMinX(frame);
        *right = CGRectGetMaxX(frame);
        return YES;
    }
    __block NSUInteger held = 0;
    eachEdgeConstraint(bar, ^(NSLayoutConstraint *constraint, BOOL isLeft, BOOL barFirst, CGFloat sign, CGFloat edge) {
        NSNumber *kept = [sg_constants objectForKey:constraint];
        CGFloat constant = kept ? kept.doubleValue : constraint.constant;
        CGFloat x = barFirst ? edge + sign * constant : edge - sign * constant;
        if (isLeft) *left = x;
        else *right = x;
        held |= isLeft ? 1 : 2;
    });
    return held == 3;
}

// The bar's edges set to `r`'s sides, `r` in the coordinates of the container's view's superview and the view standing
// at `origin` in them. NO, with nothing changed, for a null `r`.
static BOOL edgesTo(UIView *bar, CGRect r, CGPoint origin) {
    return !CGRectIsNull(r) && setEdges(bar, CGRectGetMinX(r) - origin.x, CGRectGetMaxX(r) - origin.x, NO);
}

#pragma mark - the Next button

// Spotify's row is a stack of the track's information and a stack of the buttons, play's item last; Next is
// an item of the row's own after the buttons, as large as play's item, so the row makes room for it and the title gives
// the room up. Not one of the buttons' stack: Spotify moves its items there by index, and Next among them put the add
// button after play (9.1.90). It asks the player for the next track as the Live Activity's Next does.
static NSString *const kPlayId = @"SPTNowPlayingPlayButton";
static NSString *const kNextId = @"retrine.nowplayingbar.next";
static char kNextKey;

// The smallest touch target a control may have, in points (Apple's Human Interface Guidelines). Play's item, which the
// button is laid out as, is 44x40 pt in 9.1.90's bar.
static const CGFloat kMinTouchTarget = 44;

static BOOL barButtonContains(UIView *button, CGPoint point) {
    CGRect bounds = button.bounds;
    CGFloat target = kMinTouchTarget / button.transform.a;
    CGFloat dx = MIN(0, (bounds.size.width - target) / 2), dy = MIN(0, (bounds.size.height - target) / 2);
    return CGRectContainsPoint(CGRectInset(bounds, dx, dy), point);
}

@interface SGRBarButton : UIButton
@end
@implementation SGRBarButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return barButtonContains(self, point);
}
@end

@interface SGRBarNextButton : SGRBarButton
// Play's item's size, which the stack lays the button out at.
@property (nonatomic) CGSize itemSize;
@property (nonatomic) BOOL previous;
@end

// The Next/Previous buttons last placed, for the hit test of the bar's page (the passthrough view's hook).
static __weak UIView *sg_nextButton, *sg_previousButton, *sg_playButton;

@implementation SGRBarNextButton
- (CGSize)intrinsicContentSize {
    return self.itemSize;
}

- (void)setItemSize:(CGSize)size {
    if (CGSizeEqualToSize(size, _itemSize)) return;
    _itemSize = size;
    [self invalidateIntrinsicContentSize];
}

- (void)skip {
    id<SPTPlayer> player = (id<SPTPlayer>)SGPlayer();
    if (self.previous) [player skipToPreviousTrackWithOptions:nil];
    else [player skipToNextTrackWithOptions:nil];
}
@end

// forward.fill's point size, matched by eye to the pause glyph Spotify draws in the bar (9.1.90): at 17 it read heavier.
static const CGFloat kNextGlyphSize = 15;
static NSString *const kPreviousId = @"retrine.nowplayingbar.previous";

static UIColor *skipButtonInk(void) {
    return SGAeroMode() ? SGColorRGB(SGCurrentVisualMode() == SGModeAeroDay ? 0x0068B7 : 0x55CCFF) : SGRBarTextInk(NO);
}

static CGFloat barButtonScale(void) {
    NSInteger size = SGInt(SGRKeyBarButtonSize, SGRBarButtonSizeStandard);
    if (size == SGRBarButtonSizeCompact) return 0.85;
    if (size == SGRBarButtonSizeLarge) return 1.15;
    return 1.0;
}

static void applyBarButtonScale(UIView *button) {
    if (!button) return;
    CGFloat s = barButtonScale();
    CGAffineTransform target = s == 1.0 ? CGAffineTransformIdentity : CGAffineTransformMakeScale(s, s);
    if (!CGAffineTransformEqualToTransform(button.transform, target)) button.transform = target;
}

// Skip button when `point`, in `host`'s coordinates, is within its touch target and it is showing in `host`; nil otherwise.
// Spotify's row is 40 pt high, so a hit test that reaches it only through the row never sees the target's top and
// bottom 2 pt.
static UIView *skipButtonHit(UIView *next, UIView *host, CGPoint point, UIEvent *event) {
    if (sg_radioMini.window) return nil;
    if (!next.window || ![next isDescendantOfView:host]) return nil;
    // As UIKit's own hit test would: nothing hidden, faded out or closed to touches between Next and the host.
    for (UIView *v = next; v; v = v == host ? nil : v.superview) {
        if (v.hidden || v.alpha < 0.01 || !v.userInteractionEnabled) return nil;
    }
    CGPoint local = [host convertPoint:point toView:next];
    return (next == sg_playButton ? barButtonContains(next, local) : [next pointInside:local withEvent:event]) ? next : nil;
}

static SGRBarNextButton *makeSkipButton(BOOL previous) {
    SGRBarNextButton *button = [SGRBarNextButton buttonWithType:UIButtonTypeSystem];
    button.previous = previous;
    button.itemSize = CGSizeMake(kMinTouchTarget, kMinTouchTarget);
    UIImageSymbolConfiguration *glyph = [UIImageSymbolConfiguration configurationWithPointSize:kNextGlyphSize weight:UIImageSymbolWeightRegular];
    [button setImage:[UIImage systemImageNamed:previous ? @"backward.fill" : @"forward.fill" withConfiguration:glyph] forState:UIControlStateNormal];
    button.accessibilityIdentifier = previous ? kPreviousId : kNextId;
    button.accessibilityLabel = previous ? SGL(@"settings.gestures.action.previous", @"Previous track")
                                         : SGL(@"settings.gestures.action.next", @"Next track");
    [button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button addTarget:button action:@selector(skip) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

typedef struct {
    UIStackView *row, *buttons;
    UIView *item, *play;
} SGRBarButtons;

static SGRBarButtons buttonRow(UIView *bar) {
    static char playKey;
    UIView *play = SGFindRemembered(bar, &playKey, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqualToString:kPlayId] && !inStrip(v, bar);
    });
    UIView *item = play;
    while (item.superview && item.superview != bar && ![item.superview isKindOfClass:UIStackView.class]) item = item.superview;
    UIStackView *stack = (UIStackView *)item.superview;
    UIStackView *row = (UIStackView *)stack.superview;
    BOOL found = [stack isKindOfClass:UIStackView.class] && [stack.arrangedSubviews containsObject:item]
        && [row isKindOfClass:UIStackView.class] && [row.arrangedSubviews containsObject:stack];
    if (found) return (SGRBarButtons){row, stack, item, play};
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"now playing bar: play's button stack is not in a row stack (%@)", play.class); });
    return (SGRBarButtons){0};
}

static void placeNextButton(UIView *bar, SGRBarButtons layout, BOOL show) {
    SGRBarNextButton *next = objc_getAssociatedObject(bar, &kNextKey);
    UIStackView *buttons = layout.buttons, *row = layout.row;
    UIView *item = layout.item;
    if (!show || !row) {
        // A Next placed before Spotify changed its bar goes with it, so no button is left where it no longer belongs.
        [next removeFromSuperview];
        return;
    }
    if (!next) {
        next = makeSkipButton(NO);
        objc_setAssociatedObject(bar, &kNextKey, next, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    sg_nextButton = next;
    applyBarButtonScale(next);
    UIColor *ink = skipButtonInk();
    if (![next.tintColor isEqual:ink]) next.tintColor = ink;
    if (item.bounds.size.width >= 1) next.itemSize = item.bounds.size;
    NSArray<UIView *> *arranged = row.arrangedSubviews;
    BOOL rtl = sg_wide && row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSUInteger at = [arranged indexOfObject:buttons];
    if (!rtl) at++;
    else if (at && arranged[at - 1] == next) return;
    if (at < arranged.count && arranged[at] == next) return;
    [UIView performWithoutAnimation:^{
        next.hidden = NO;
        next.alpha = 1;
        [next removeFromSuperview];
        [row insertArrangedSubview:next atIndex:[row.arrangedSubviews indexOfObject:buttons] + (rtl ? 0 : 1)];
        [row setCustomSpacing:0 afterView:buttons];
    }];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"now playing bar: Next after the buttons in %@", row.class); });
}

static void placePreviousButton(UIView *bar, SGRBarButtons layout, BOOL show);
typedef NS_ENUM(NSInteger, SGRBarTuck) { SGRBarTuckNone, SGRBarTuckRow, SGRBarTuckCapsule };
static BOOL sg_keepConnect;

BOOL SGRBarRowKeepsConnect(void) {
    return sg_keepConnect;
}

// Spotify updates the arranged item's visibility independently of the bar controller (including on paused restores).
@interface SGRBarTuckedItem : NSObject
@property(nonatomic) BOOL nativeHidden, applying;
@property(nonatomic, strong) UIView *item;
- (void)stop;
@end

@implementation SGRBarTuckedItem
- (void)stop {
    [_item removeObserver:self forKeyPath:@"hidden"];
    _item = nil;
}

- (void)dealloc { [self stop]; }

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(UIView *)item change:(NSDictionary *)change context:(void *)context {
    if (_applying) return;
    _nativeHidden = item.hidden;
    if (_nativeHidden) return;
    _applying = YES;
    [UIView performWithoutAnimation:^{ item.hidden = YES; }];
    _applying = NO;
}
@end

static void tuckNativeItems(UIView *bar, UIView *root, BOOL like, BOOL tuckConnect) {
    static char tuckKey;
    // The bar owns each observation, which keeps its item alive until after unregistering.
    NSMapTable<UIView *, SGRBarTuckedItem *> *items = objc_getAssociatedObject(bar, &tuckKey);
    if (!items) {
        items = [NSMapTable strongToStrongObjectsMapTable];
        objc_setAssociatedObject(bar, &tuckKey, items, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *item in items.keyEnumerator.allObjects) {
        if ([item isDescendantOfView:root]) continue;
        [[items objectForKey:item] stop];
        [items removeObjectForKey:item];
    }
    SGForEachView(root, ^(UIView *v) {
        NSString *name = v.accessibilityIdentifier;
        BOOL connect = [name isEqualToString:@"Components.ConnectButtonOutputSwitcher"];
        if (!connect && ![name hasPrefix:@"Components.UI.AddToButton"]) return;
        UIView *item = v;
        while (item.superview && item.superview != bar && ![item.superview isKindOfClass:UIStackView.class]) item = item.superview;
        if (![item.superview isKindOfClass:UIStackView.class]) return;
        SGRBarTuckedItem *tucked = [items objectForKey:item];
        if (connect ? tuckConnect : !like) {
            if (tucked) return;
            tucked = [SGRBarTuckedItem new];
            tucked.nativeHidden = item.hidden;
            if (!item.hidden) [UIView performWithoutAnimation:^{ item.hidden = YES; }];
            tucked.item = item;
            [item addObserver:tucked forKeyPath:@"hidden" options:0 context:NULL];
            [items setObject:tucked forKey:item];
        } else if (tucked) {
            [tucked stop];
            [items removeObjectForKey:item];
            if (!tucked.nativeHidden) [UIView performWithoutAnimation:^{ item.hidden = NO; }];
        }
    });
}

static void tuckExtras(UIView *bar, SGRBarButtons layout, SGRBarTuck tuck, CGFloat slotWidth) {
    BOOL minimized = tuck == SGRBarTuckRow;
    SGRBarControls controls = minimized ? SGInt(SGRKeyBarInlineControls, SGRBarPlayOnly) : SGRBarFullControls();
    BOOL previous = controls == SGRBarPreviousPlayNext && tuck != SGRBarTuckCapsule;
    BOOL next = minimized ? controls >= SGRBarPlayNext : SGRBarFullHasNext(controls);
    BOOL like = controls == SGRBarPlayLike && tuck != SGRBarTuckCapsule;
    sg_keepConnect = NO;
    if (minimized) {
        // Preserve the cover, readable title, and Play first. Give scarce space to transport before the optional device.
        static const CGFloat kInlineMinInfoWidth = 80;
        CGFloat itemWidth = MAX(kMinTouchTarget, layout.item.bounds.size.width);
        CGFloat padding = layout.row.bounds.size.width > 0 ? MAX(0, bar.bounds.size.width - layout.row.bounds.size.width) : 0;
        CGFloat chrome = padding + kInlineMinInfoWidth + itemWidth + layout.row.spacing;
        CGFloat room = (slotWidth > 0 && isfinite(slotWidth)) ? slotWidth - chrome : CGFLOAT_MAX;
        if (room < itemWidth) next = like = NO;
        if (next || like) room -= itemWidth;
        if (room < itemWidth) previous = NO;
        if (previous) room -= itemWidth;
        sg_keepConnect = room >= itemWidth && SGHidden(SGRKeyBarInlineConnect);
    }
    placeNextButton(bar, layout, sg_wide || next);
    placePreviousButton(bar, layout, sg_wide || previous);
    tuckNativeItems(bar, layout.row ?: bar, like, tuck != SGRBarTuckNone && !sg_keepConnect);
    SGRBarPlaceConnect(bar);
}

#pragma mark - the iPad capsule

// On an iPad of regular width (SGRPlayerIPadRegular) the card is a capsule, as the Music app's mini player on iPad is,
// and besides the cover, the title and play (and Next, when it is switched on) it holds shuffle, repeat, lyrics and
// queue: buttons of the mod's in Spotify's row after its own, the way Next is, while the device and add buttons stand
// aside (tuckExtras). Shuffle and repeat send the player's own commands, the ones the Live Activity's controls send
// (setShufflingContext:, SGPlayerAdvanceRepeat), and show what the player reports, lit in the accent while on; lyrics
// opens the player, through spotify:now-playing on Spotify's link dispatcher, on its lyrics (SGRPlayerShowLyricsOnOpen);
// queue opens Playing Next over the app (PlayerQueue.m). For their room the capsule grows from Spotify's card toward
// the glass tab bar beside it, keeping its other side where Spotify put it, and stops short of the tab bar's glass.
static NSString *const kShuffleId = @"retrine.nowplayingbar.shuffle", *const kRepeatId = @"retrine.nowplayingbar.repeat";
static NSString *const kLyricsId = @"retrine.nowplayingbar.lyrics", *const kQueueId = @"retrine.nowplayingbar.queue";
static NSString *const kRepeatSymbol = @"repeat", *const kRepeatOneSymbol = @"repeat.1";
// The four glyphs' point size, drawn as heavy as play's and Next's glyphs read beside them.
static const CGFloat kCapsuleGlyphSize = 17;
// The room the capsule grows to give the title, and how far it keeps from the tab bar's glass.
static const CGFloat kCapsuleTextWidth = 200, kCapsuleTabGap = 16;
static char kCapsuleKey, kTabsKey;
static char kPreviousKey;

// A system button, as Next is: Spotify's tap on the card, which opens the player, lets a button's own tap through, where
// it takes one from a control of another kind. Laid out a touch target square in the row, the large content viewer
// showing its title at accessibility text sizes.
@interface SGRBarCapsuleButton : SGRBarButton
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, copy) void (^onTap)(UIView *button);
@end

@implementation SGRBarCapsuleButton
- (CGSize)intrinsicContentSize {
    return CGSizeMake(kMinTouchTarget, kMinTouchTarget);
}

- (void)setSymbol:(NSString *)symbol {
    if ([symbol isEqualToString:_symbol]) return;
    _symbol = [symbol copy];
    UIImageSymbolConfiguration *glyph = [UIImageSymbolConfiguration configurationWithPointSize:kCapsuleGlyphSize weight:UIImageSymbolWeightRegular];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:glyph];
    [self setImage:image forState:UIControlStateNormal];
    self.largeContentImage = image;
}

- (void)tapped {
    if (self.onTap) self.onTap(self);
}
@end

static __weak SGRBarCapsuleButton *sg_shuffle, *sg_repeat;

static SGRBarCapsuleButton *capsuleButton(NSString *symbol, NSString *title, NSString *identifier, void (^tap)(UIView *button)) {
    SGRBarCapsuleButton *button = [SGRBarCapsuleButton buttonWithType:UIButtonTypeSystem];
    button.symbol = symbol;
    button.tintColor = SGRBarTextInk(NO);
    button.accessibilityIdentifier = identifier;
    button.accessibilityLabel = title;
    button.showsLargeContentViewer = YES;
    button.largeContentTitle = title;
    [button addInteraction:[UILargeContentViewerInteraction new]];
    [button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    button.onTap = tap;
    [button addTarget:button action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static NSArray<SGRBarCapsuleButton *> *makeCapsuleButtons(void) {
    SGRBarCapsuleButton *shuffle = capsuleButton(@"shuffle", SGL(@"settings.player.ipad.shuffle", @"Shuffle"), kShuffleId, ^(UIView *button) {
        SPTPlayerState *state = SGPlayerState();
        [(id<SPTPlayer>)SGPlayer() setShufflingContext:!state.options.shufflingContext];
    });
    SGRBarCapsuleButton *repeat = capsuleButton(kRepeatSymbol, SGL(@"settings.player.ipad.repeat", @"Repeat"), kRepeatId, ^(UIView *button) {
        SGPlayerAdvanceRepeat((id<SPTPlayer>)SGPlayer(), SGPlayerState().options);
    });
    SGRBarCapsuleButton *lyrics = capsuleButton(@"quote.bubble", SGL(@"settings.main.lyrics.title", @"Lyrics"), kLyricsId, ^(UIView *button) {
        SGRPlayerShowLyricsOnOpen();
        if (!SGOpenSpotifyURI([NSURL URLWithString:@"spotify:now-playing"])) SGLog(@"now playing bar: the player could not be opened for its lyrics");
    });
    SGRBarCapsuleButton *queue = capsuleButton(@"list.bullet", SGL(@"settings.player.ipad.queue", @"Queue"), kQueueId, ^(UIView *button) {
        SGRPlayerShowQueue(button, YES);
    });
    sg_shuffle = shuffle;
    sg_repeat = repeat;
    return @[shuffle, repeat, lyrics, queue];
}

@class SGRBarText;
static BOOL sg_barInactive;
static BOOL sg_barEnteringForeground;
static BOOL sg_barNeedsStyle;
static NSHashTable *sg_barBackgroundedScenes;
static NSHashTable *sg_barEnteringScenes;
static NSHashTable<UIView *> *sg_dirtyPages;
static NSHashTable<SGRBarText *> *sg_barTexts;
static void styleNowPlayingBar(UIViewController *container);
static void placeText(UIView *page);
static void placeTexts(UIView *bar);
static void updateBarTextsForTrack(BOOL newTrack);

static id barWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

static BOOL barSceneBackgrounded(UIView *view) {
    id scene = barWindowScene(view.window);
    if (!scene) return NO;
    if ([sg_barBackgroundedScenes containsObject:scene]) return YES;
    return [scene respondsToSelector:@selector(activationState)] &&
        [(UIWindowScene *)scene activationState] != UISceneActivationStateForegroundActive;
}

static BOOL barIsActiveForView(UIView *view) {
    if (sg_barInactive || !SGRArtworkAppIsActive()) return NO;
    UIView *owner = view ?: (sgr_nowPlayingRoot ?: sg_container.viewIfLoaded);
    return !barSceneBackgrounded(owner);
}

// The line Spotify draws in the duration slot's view, in `bounds` (that view's, maybe its presentation's). The view can
// be DurationViewController's element view, taller than its slider's track and wider by the track's insets: placing
// the view itself left the line about 10 pt up the card and short of its round ends (issue #286).
static CGRect drawnLine(UIView *track, UISlider *slider, CGRect bounds) {
    if (!slider) return bounds;
    CGRect line = [track convertRect:[slider trackRectForBounds:slider.bounds] fromView:slider], model = track.bounds;
    return CGRectMake(CGRectGetMinX(bounds) + CGRectGetMinX(line) - CGRectGetMinX(model),
                      CGRectGetMinY(bounds) + CGRectGetMinY(line) - CGRectGetMinY(model),
                      CGRectGetWidth(bounds) - CGRectGetWidth(model) + CGRectGetWidth(line), CGRectGetHeight(line));
}

static BOOL geometryAnimating(CALayer *layer) {
    for (NSString *key in layer.animationKeys) {
        if ([key isEqual:@"position"] || [key isEqual:@"bounds"] || [key hasPrefix:@"bounds."] ||
            [key isEqual:@"transform"]) return YES;
    }
    return NO;
}

@interface SGRDurationFollower : NSObject
@property(nonatomic, weak) UIView *duration, *glass, *track;
@property(nonatomic, weak) UISlider *slider;
@property(nonatomic) BOOL hasSlider;
@property(nonatomic, strong) CADisplayLink *link;
@property(nonatomic) CGRect lastPane, lastBounds, lastLine;
@property(nonatomic) CGPoint lastCenter;
@end

@implementation SGRDurationFollower
- (void)stop {
    [self.link invalidate];
    self.link = nil;
}
- (void)suspend {
    if (!self.link) return;
    [self stop];
    sg_barNeedsStyle = YES;
    self.lastPane = CGRectNull;
}
- (BOOL)place:(BOOL)presentation {
    UIView *slot = self.duration, *pane = self.glass, *track = self.track;
    if (slot.hidden || !slot.window || pane.window != slot.window || track.superview != slot || !barIsActiveForView(slot)) return NO;
    CALayer *d = slot.layer, *g = pane.layer, *t = track.layer;
    if (presentation && d.presentationLayer && g.presentationLayer && t.presentationLayer) {
        d = d.presentationLayer;
        g = g.presentationLayer;
        t = t.presentationLayer;
    }
    CGRect frame = [d convertRect:g.bounds fromLayer:g];
    CGRect bounds = t.bounds, line = drawnLine(track, self.slider, bounds);
    CGFloat width = CGRectGetWidth(line), stroke = CGRectGetHeight(line);
    if (!isfinite(CGRectGetMidX(frame)) || !isfinite(CGRectGetMaxY(frame)) || width <= 0 || stroke <= 0 ||
        CGRectGetHeight(frame) < 20 || CGRectGetWidth(frame) < 40) return NO;
    CGRect target = progressFrame(frame);
    CGFloat scale = target.size.width / width, vertical = target.size.height / stroke;
    if (CGRectEqualToRect(line, bounds)) {
        track.layer.cornerRadius = stroke / 2;
        track.clipsToBounds = YES;
    }
    CGFloat dx = CGRectGetMidX(line) - CGRectGetMidX(bounds), dy = CGRectGetMidY(line) - CGRectGetMidY(bounds);
    CGAffineTransform transform = CGAffineTransformMake(scale, 0, 0, vertical,
        CGRectGetMidX(target) - t.position.x - scale * dx, CGRectGetMidY(target) - t.position.y - vertical * dy);
    if (!CGAffineTransformEqualToTransform(track.transform, transform))
        [UIView performWithoutAnimation:^{ track.transform = transform; }];
    return YES;
}
- (BOOL)geometryAnimating {
    CALayer *pane = self.glass.layer;
    if (geometryAnimating(pane)) return YES;
    for (CALayer *layer = self.track.layer; layer && layer != pane.superlayer; layer = layer.superlayer)
        if (geometryAnimating(layer)) return YES;
    return NO;
}
- (void)tick:(CADisplayLink *)link {
    UIView *slot = self.duration, *track = self.track;
    if (slot.subviews.firstObject != track || (self.hasSlider && ![self.slider isDescendantOfView:track])) {
        [self follow:slot glass:self.glass];
        return;
    }
    BOOL moving = [self geometryAnimating];
    if (![self place:moving] || !moving) [self stop];
}
- (BOOL)matchesPane:(CGRect)frame track:(UIView *)track line:(CGRect)line {
    return !CGRectIsNull(self.lastPane) && self.track == track && CGRectEqualToRect(frame, self.lastPane) &&
        CGRectEqualToRect(track.bounds, self.lastBounds) && CGPointEqualToPoint(track.center, self.lastCenter) &&
        CGRectEqualToRect(line, self.lastLine);
}
- (void)follow:(UIView *)duration glass:(UIView *)glass {
    UIView *track = duration.subviews.firstObject;
    if (duration.window && !barIsActiveForView(duration)) {
        sg_barNeedsStyle = YES;
        [self stop];
        self.lastPane = CGRectNull;
        return;
    }
    if (duration.hidden || !track || !duration.window || duration.window != glass.window) {
        [self stop];
        self.duration = nil;
        self.track = nil;
        self.slider = nil;
        self.hasSlider = NO;
        self.lastPane = CGRectNull;
        return;
    }
    CGRect frame = [duration convertRect:glass.bounds fromView:glass];
    BOOL first = self.duration != duration || self.glass != glass || self.track != track || CGRectIsNull(self.lastPane);
    static char sliderKey;
    self.slider = (UISlider *)SGFindRemembered(track, &sliderKey, ^BOOL(UIView *view) {
        return [view isKindOfClass:UISlider.class];
    });
    self.hasSlider = self.slider != nil;
    CGRect line = drawnLine(track, self.slider, track.bounds);
    BOOL changed = ![self matchesPane:frame track:track line:line];
    self.duration = duration; self.glass = glass; self.track = track;
    self.lastPane = frame; self.lastBounds = track.bounds; self.lastCenter = track.center; self.lastLine = line;
    BOOL animating = UIView.areAnimationsEnabled && UIView.inheritedAnimationDuration > 0;
    if (first || SGRReduceMotion() || (changed && !animating && ![self geometryAnimating])) [self stop];
    else if (changed && !self.link) {
        self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        float fps = MIN(120, duration.window.screen.maximumFramesPerSecond);
        self.link.preferredFrameRateRange = CAFrameRateRangeMake(MIN(80, fps), fps, fps);
        [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    if (![self place:self.link != nil]) {
        self.lastPane = CGRectNull;
        [self stop];
    }
}
@end

static SGRDurationFollower *sg_durationFollower;

static void followDuration(UIView *duration, UIView *glass) {
    if (!sg_durationFollower) sg_durationFollower = [SGRDurationFollower new];
    [sg_durationFollower follow:duration glass:glass];
}

void SGRNowPlayingBarSliderLaidOut(UISlider *slider) {
    UIWindow *window = slider.window;
    if (!window || SGHidden(SGRHideBarProgress) || !barIsActiveForView(slider)) return;
    SGRDurationFollower *follower = sg_durationFollower;
    if (slider == follower.slider) {
        UIView *duration = follower.duration, *glass = follower.glass;
        if (duration.window != window || glass.window != window || duration.hidden || glass.hidden ||
            ![slider isDescendantOfView:duration]) return;
        UIView *track = duration.subviews.firstObject;
        CGRect frame = [duration convertRect:glass.bounds fromView:glass];
        if ([follower matchesPane:frame track:track line:drawnLine(track, slider, track.bounds)]) return;
        [follower follow:duration glass:glass];
        return;
    }
    UIView *glass = sg_cardGlass, *container = sg_container.viewIfLoaded;
    if (glass.window != window || !container || ![slider isDescendantOfView:container]) return;
    for (UIView *slot = slider.superview; slot && slot != container; slot = slot.superview) {
        if (![slot.accessibilityIdentifier isEqualToString:@"now-playing-bar-duration"]) continue;
        if (!slot.hidden && !SGBarInSheet(slot) && !SGRRadioMiniPlayer(sg_radioMini)) followDuration(slot, glass);
        return;
    }
}

// Shuffle and repeat as the player reports them: lit in the accent while on, repeat's glyph with its 1 while it
// repeats the track, and VoiceOver told which. Dimmed with nothing to play.
static void showPlayerOptions(void) {
    SGRBarCapsuleButton *shuffle = sg_shuffle, *repeat = sg_repeat;
    if (!shuffle.window && !repeat.window) return;
    if (!barIsActiveForView(shuffle.window ? shuffle : repeat)) return;
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerOptions *options = state.options;
    BOOL shuffling = options.shufflingContext, track = options.repeatingTrack, context = options.repeatingContext;
    // Shuffle and repeat sit directly on the dark housing, outside the selection key.
    SGVisualMode mode = SGCurrentVisualMode();
    UIColor *lit = SGRThemeEnabled() ? SGRBarSelectedInk() : SGRAccentColor() ?: SGColorRGB(SGRAccentRGB());
    if (mode && !SGModeCinema(mode) && SGRThemeEnabled())
        lit = mode == SGModeLunaXP ? SGColorRGB(0xC1FF88) : SGRThemeForPage(nil).accent;
    BOOL playable = state.track != nil;
    NSString *on = SGL(@"common.on", @"On"), *off = SGL(@"common.off", @"Off");
    UIColor *shuffleTint = shuffling ? lit : SGRBarTextInk(NO), *repeatTint = track || context ? lit : SGRBarTextInk(NO);
    if (![shuffle.tintColor isEqual:shuffleTint]) shuffle.tintColor = shuffleTint;
    if (![repeat.tintColor isEqual:repeatTint]) repeat.tintColor = repeatTint;
    repeat.symbol = track ? kRepeatOneSymbol : kRepeatSymbol;
    shuffle.accessibilityValue = shuffling ? on : off;
    repeat.accessibilityValue = track ? SGL(@"settings.player.ipad.repeat.one", @"One")
        : context ? SGL(@"settings.player.ipad.repeat.all", @"All") : off;
    if (shuffle.enabled != playable) shuffle.enabled = playable;
    if (repeat.enabled != playable) repeat.enabled = playable;
}

@interface SGRBarOptionsWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGRBarOptionsWatcher {
    NSString *_uri;
}
- (void)appDidBecomeActive {
    showPlayerOptions();
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    showPlayerOptions();
    UIWindow *window = sg_cardArtwork.window;
    BOOL visible = window && barIsActiveForView(sg_cardArtwork) && !SGRPlayerLandscapeCovers(window) &&
        !CGRectContainsRect(SGRSettledPlayerRect(window), [sg_cardArtwork convertRect:sg_cardArtwork.bounds toView:window]);
    if (visible) SGRBarRestoreArtworkShape(sg_cardArtwork);
    [sg_swipe trackChanged:state.track visible:visible];
    NSString *uri = SGURIString(state.track.URI);
    BOOL newTrack = uri && ![uri isEqualToString:_uri];
    if (uri) _uri = uri;
    if (newTrack) [sgr_nowPlayingRoot setNeedsLayout];
    updateBarTextsForTrack(newTrack);
}
// Repeat is not among what a change is reported for: every report is looked at.
- (void)playerStateDidReport:(SPTPlayerState *)state {
    showPlayerOptions();
    [sg_swipe refreshArtwork];
}
@end

static void placePreviousButton(UIView *bar, SGRBarButtons layout, BOOL show) {
    UIStackView *row = layout.row;
    SGRBarNextButton *previous = objc_getAssociatedObject(bar, &kPreviousKey);
    if (!show || !row) {
        [previous removeFromSuperview];
        return;
    }
    if (!previous) {
        previous = makeSkipButton(YES);
        objc_setAssociatedObject(bar, &kPreviousKey, previous, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    sg_previousButton = previous;
    applyBarButtonScale(previous);
    UIColor *ink = skipButtonInk();
    if (![previous.tintColor isEqual:ink]) previous.tintColor = ink;
    if (layout.item.bounds.size.width >= 1) previous.itemSize = layout.item.bounds.size;
    BOOL rtl = sg_wide && row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSArray *items = row.arrangedSubviews;
    NSUInteger play = [items indexOfObject:layout.buttons];
    if (rtl ? play + 1 == items.count || items[play + 1] != previous : !play || items[play - 1] != previous) {
        [UIView performWithoutAnimation:^{
            previous.hidden = NO;
            previous.alpha = 1;
            [previous removeFromSuperview];
            [row insertArrangedSubview:previous atIndex:[row.arrangedSubviews indexOfObject:layout.buttons] + (rtl ? 1 : 0)];
            if (!sg_wide) [row setCustomSpacing:0 afterView:previous];
        }];
    }
}

static void placeCapsuleButtons(UIView *bar, SGRBarButtons layout, BOOL capsule) {
    NSArray<SGRBarCapsuleButton *> *buttons = objc_getAssociatedObject(bar, &kCapsuleKey);
    UIStackView *row = (capsule || sg_wide) ? layout.row : nil;
    if (!row) {
        for (UIView *button in buttons) [button removeFromSuperview];
        return;
    }
    if (!buttons) {
        buttons = makeCapsuleButtons();
        objc_setAssociatedObject(bar, &kCapsuleKey, buttons, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *next = sg_nextButton, *previous = sg_previousButton;
    BOOL rtl = sg_wide && row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (!capsule) {
        for (UIView *button in buttons) if (button != buttons.lastObject) [button removeFromSuperview];
        buttons = @[buttons.lastObject];
    }
    UIView *before = rtl ? previous : next.superview == row ? next : layout.buttons;
    NSUInteger at = [row.arrangedSubviews indexOfObject:before] + 1;
    BOOL placed = NO;
    for (SGRBarCapsuleButton *button in buttons) {
        applyBarButtonScale(button);
        if (button != sg_shuffle && button != sg_repeat && ![button.tintColor isEqual:SGRBarTextInk(NO)])
            button.tintColor = SGRBarTextInk(NO);
        if (at >= row.arrangedSubviews.count || row.arrangedSubviews[at] != button) {
            [UIView performWithoutAnimation:^{ [row insertArrangedSubview:button atIndex:at]; }];
            placed = YES;
        }
        at++;
    }
    showPlayerOptions();
    if (!placed) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"now playing bar: the capsule's shuffle, repeat, lyrics and queue in %@", row.class); });
}

// UIKit moves the tab bar's platter as its bar settles (at launch it is laid out across a wider bar first), with no
// pass of the now playing bar to follow, and the tab bar tells the card only of a compact width's row (TabBar.x). The
// platter's frame setters are watched instead, and a move lays the capsule out again, once a turn of the run loop.
@interface SGRTabGlassWatcher : NSObject
@end

@implementation SGRTabGlassWatcher {
    BOOL _pending;
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    // KVO reports setters, not movement. UIKit assigns the same platter geometry during layout;
    // turning those assignments into another synchronous layout feeds the next notification.
    if ([change[NSKeyValueChangeOldKey] isEqual:change[NSKeyValueChangeNewKey]]) return;
    if (!barIsActiveForView(nil)) {
        sg_barNeedsStyle = YES;
        return;
    }
    if (_pending) return;
    _pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_pending = NO;
        if (!barIsActiveForView(nil)) {
            sg_barNeedsStyle = YES;
            return;
        }
        if (sg_capsule || sg_wide) SGRNowPlayingBarFollowTabBar();
    });
}
@end

static void watchTabGlass(UIView *platter) {
    static SGRTabGlassWatcher *watcher;
    static __weak UIView *watched;
    UIView *previous = watched;
    if (previous == platter) return;
    if (!watcher) watcher = [SGRTabGlassWatcher new];
    for (NSString *key in @[@"frame", @"center", @"bounds"]) {
        [previous removeObserver:watcher forKeyPath:key];
        [platter addObserver:watcher forKeyPath:key options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context:NULL];
    }
    watched = platter;
}

// The glass tab bar's platter on the bar's row nearest the bar, in the bar's superview's coordinates: UIKit's floating tab
// bar draws its glass in a view of its own, narrower than the bar (Redesigned/Navbar/TabBar.x reads it the same way),
// inside Spotify's tab bar view, and a split tab stands on a platter of its own between the main one and the bar. The
// nearest is the one whose side toward the bar is furthest that way: the rightmost right side, right to left the
// leftmost left side. Only a platter that is seen counts: TabBar.x hides the split bar that has lost its last tab and
// leaves it, platter and all, where it stood. CGRectNull when there is none beside the bar.
static BOOL platterSeen(UIView *platter) {
    for (UIView *v = platter; v; v = v.superview) {
        if (v.hidden || v.alpha < 0.01) return NO;
    }
    return YES;
}

static CGRect tabGlassBeside(UIView *bar) {
    UIView *tabs = bar.window ? SGRFindByIdentifier(bar.window, @"elements-tabs-view-identifier", &kTabsKey) : nil;
    BOOL rtl = bar.superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    __block UIView *platter = nil;
    __block CGRect glass = CGRectNull;
    if (tabs) SGForEachView(tabs, ^(UIView *v) {
        if (![NSStringFromClass(v.class) hasSuffix:@"PlatterView"] || !platterSeen(v)) return;
        CGRect frame = [v convertRect:v.bounds toView:bar.superview];
        if (CGRectGetMaxY(frame) <= CGRectGetMinY(bar.frame) || CGRectGetMinY(frame) >= CGRectGetMaxY(bar.frame)) return;
        BOOL nearer = rtl ? CGRectGetMinX(frame) < CGRectGetMinX(glass) : CGRectGetMaxX(frame) > CGRectGetMaxX(glass);
        if (platter && !nearer) return;
        platter = v;
        glass = frame;
    });
    if (!platter) return CGRectNull;
    watchTabGlass(platter);
    return glass;
}

static CGFloat wideCardWidth(CGFloat current, CGFloat room, CGSize window) {
    const CGFloat minimumPt = 480, preferredPt = 530;
    CGFloat width = MAX(current, MIN(preferredPt, room));
    return window.width > window.height && window.height >= SGRBarWideSidePt && width >= minimumPt ? width : 0;
}

static BOOL placeWideCard(UIView *bar) {
    UIWindow *window = bar.window;
    CGSize size = window.bounds.size;
    CGFloat left, right;
    if ((!SGRPlayerIPadRegular(bar) && UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) ||
        size.width <= size.height || size.height < SGRBarWideSidePt || !spotifyEdges(bar, &left, &right)) return NO;
    BOOL rtl = bar.superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect tabs = tabGlassBeside(bar);
    if (CGRectIsNull(tabs)) {
        if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return NO;
        UIEdgeInsets safe = window.safeAreaInsets;
        CGFloat width = wideCardWidth(right - left, size.width - 2 * MAX(safe.left, safe.right), size);
        if (!width) return NO;
        CGFloat center = [bar.superview convertPoint:CGPointMake(size.width / 2, 0) fromView:window].x;
        const CGFloat foldOffsetPt = 24;
        center += rtl ? -foldOffsetPt : foldOffsetPt;
        return setEdges(bar, center - width / 2, center + width / 2, YES);
    }
    CGFloat room = (rtl ? CGRectGetMinX(tabs) - left : right - CGRectGetMaxX(tabs)) - kCapsuleTabGap;
    CGFloat width = wideCardWidth(right - left, room, size);
    if (!width) return NO;
    return rtl ? setEdges(bar, left, left + width, YES) : setEdges(bar, right - width, right, YES);
}

// What the row's views after the title take, at their own widths, with the row's spacing before each.
static CGFloat rowButtonsWidth(UIStackView *row) {
    CGFloat width = 0;
    for (UIView *view in row.arrangedSubviews) {
        if (view == row.arrangedSubviews.firstObject || view.hidden) continue;
        CGFloat own = view.intrinsicContentSize.width;
        if (own == UIViewNoIntrinsicMetric) own = [view systemLayoutSizeFittingSize:UILayoutFittingCompressedSize].width;
        width += own + row.spacing;
    }
    return width;
}

// The capsule's sides: Spotify's, the side toward the tab bar moved out until the title has kCapsuleTextWidth, but never
// nearer the tab bar's glass than kCapsuleTabGap. Spotify's own when it has room, nothing beside it to grow toward, or its
// sides cannot be read.
static BOOL widenCapsule(UIView *bar, UIStackView *row) {
    CGFloat left = 0, right = 0;
    if (!row) return NO;
    if (!spotifyEdges(bar, &left, &right)) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"now playing bar: the capsule's sides are not held by its superview's constraints, so it keeps Spotify's"); });
        return NO;
    }
    // Fit both trees from their constraints: the bar's frame can already have our new width while
    // the row still has the old one. Subtracting those frames feeds our own widening into the next pass.
    CGSize fittedBar = [bar systemLayoutSizeFittingSize:CGSizeMake(0, bar.bounds.size.height)
                        withHorizontalFittingPriority:UILayoutPriorityFittingSizeLevel
                              verticalFittingPriority:UILayoutPriorityRequired];
    CGSize fittedRow = [row systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    CGFloat wanted = fittedBar.width - fittedRow.width + rowButtonsWidth(row) + kCapsuleTextWidth;
    if (wanted <= right - left) return NO;
    CGRect glass = tabGlassBeside(bar);
    if (CGRectIsNull(glass)) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"now playing bar: no tab bar glass beside the capsule, so it keeps Spotify's width"); });
        return NO;
    }
    BOOL rtl = bar.superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat grown = rtl ? MIN(left + wanted, CGRectGetMinX(glass) - kCapsuleTabGap) : MAX(right - wanted, CGRectGetMaxX(glass) + kCapsuleTabGap);
    BOOL set = rtl ? grown > right && setEdges(bar, left, grown, YES) : grown < left && setEdges(bar, grown, right, YES);
    static dispatch_once_t once;
    if (set) dispatch_once(&once, ^{
        SGLog(@"now playing bar: the capsule grows from %.0f-%.0f to %.0f for a %.0f pt card", left, right, grown, wanted);
    });
    return set;
}

// Grown past its page's bounds, the capsule takes the touches there through the page's hit test: the glass's frame in
// `page`, or CGRectNull when the card is not a capsule.
static CGRect capsuleIn(UIView *page) {
    UIView *glass = sg_cardGlass;
    if ((!sg_capsule && !sg_wide) || !glass.window || ![glass isDescendantOfView:page]) return CGRectNull;
    for (UIView *v = glass.superview; v && v != page; v = v.superview)
        if (v.hidden || v.alpha < 0.01 || !v.userInteractionEnabled) return CGRectNull;
    return [page convertRect:glass.bounds fromView:glass];
}

static UIView *capsuleHit(UIView *page, CGPoint point, UIEvent *event) {
    if (!CGRectContainsPoint(capsuleIn(page), point)) return nil;
    UIView *bar = sg_radioMini ?: sg_container.childViewControllers.firstObject.viewIfLoaded;
    return [bar hitTest:[page convertPoint:point toView:bar] withEvent:event];
}

// The Music app's two lines, the title over the artists, in place of Spotify's "title • artists" and the
// device line under it; the title alone in the minimized row, the artists too when the Player page asks for
// them and both lines fit. Each swipe page holds its own track's labels,
// so the text is read from them and drawn over them page by page. The page reads its own VoiceOver label.
static NSString *const kPageId = @"now-playing-bar-page";
static NSString *const kUnitId = @"Components.UI.PageInformationUnitNowPlayingBar";
static NSString *const kUnitIdPrefix = @"Components.UI.PageInformationUnitNowPlayingBar.";
static NSString *const kDeviceLineId = @"now-plaging-bar-connect-content";   // Spotify's spelling
static NSString *const kBullet = @" • ";
static char kTextKey;
// In the row the two lines are this far apart, and need this much of the bar's height beyond their own.
static const CGFloat kRowLinesGap = 1, kRowLinesMargin = 6;

@interface SGRBarText : UIView
@property (nonatomic, weak) UIView *page;
@property (nonatomic, copy) NSString *nativeLine, *nativeArtist;
@property (nonatomic, readonly) SGMarqueeLabel *title, *artists;
@property (nonatomic, readonly) UILabel *wrappedTitle;
@property (nonatomic) CGRect pageFrame;
@property (nonatomic, copy) NSString *titleFamily, *artistsFamily;
@property (nonatomic) BOOL inRow;
// The Player page's Artist under the title when minimized (SGRKeyBarInlineArtist), as placeText read it.
@property (nonatomic) BOOL artistInRow;
@property (nonatomic) SGRBarTitleLines titleLines;
@property (nonatomic) SGRBarArtistPosition artistPosition;
- (void)updateScrolling;
@end

// UIKit displays the returning scene before activation. Only the text is needed
// for that frame; keep scrolling, progress tracking and styling suspended.
static void prepareBarTextForScene(id scene) {
    UIView *bar = sgr_nowPlayingRoot;
    if (bar && (!scene || barWindowScene(bar.window) == scene)) placeTexts(bar);
    for (UIView *page in sg_dirtyPages.allObjects) {
        if (!page.superview || (bar && [page isDescendantOfView:bar])) continue;
        if (!scene || barWindowScene(page.window) == scene) placeText(page);
    }
}

// TooltipAttachmentViewControllerImpl constrains its bottom to the anchor's top but copies the
// ancestor transforms only at attachment. The bar can leave the inline row after that snapshot.
static __weak UIView *sg_listeningBanner;
static __weak UIView *sg_bannerHost;
static CGFloat sg_originalBannerY, sg_placedBannerY;
static __weak NSLayoutConstraint *sg_centeredArrow;

static void releaseBannerHost(void) {
    UIView *host = sg_bannerHost;
    CGAffineTransform move = host.transform;
    if (host && move.ty == sg_placedBannerY) {
        move.ty = sg_originalBannerY;
        host.transform = move;
    }
    sg_bannerHost = nil;
    sg_centeredArrow.constant = 0;
    sg_centeredArrow = nil;
}

static UIView *bannerAnchor(UIView *host) {
    for (UIView *owner = host.superview; owner; owner = owner.superview) {
        for (NSLayoutConstraint *constraint in owner.constraints) {
            if (constraint.firstItem != host || constraint.firstAttribute != NSLayoutAttributeBottom ||
                constraint.secondAttribute != NSLayoutAttributeTop || ![constraint.secondItem isKindOfClass:UIView.class]) continue;
            UIView *anchor = constraint.secondItem;
            if ([anchor isDescendantOfView:sgr_nowPlayingRoot]) return anchor;
        }
    }
    return nil;
}

static void placeListeningBanner(void) {
    UIView *tooltip = sg_listeningBanner;
    UIView *host = tooltip.superview, *glass = sg_cardGlass;
    if (sg_bannerHost && sg_bannerHost != host) releaseBannerHost();
    if (!host.window || host.window != glass.window || !sgr_nowPlayingRoot || CGRectIsEmpty(glass.bounds)) return;
    UIView *anchor = bannerAnchor(host);
    if (!anchor) return;
    // PassthroughView still bounds-checks its children. Move its hit region with the content.
    CGRect card = [host.superview convertRect:glass.bounds fromView:glass];
    CGAffineTransform move = host.transform;
    if (!sg_bannerHost || move.ty != sg_placedBannerY) sg_originalBannerY = move.ty;
    sg_bannerHost = host;
    move.ty = CGRectGetMinY(card) - host.center.y - CGRectGetHeight(host.bounds) / 2;
    sg_placedBannerY = move.ty;
    if (!CGAffineTransformEqualToTransform(host.transform, move)) host.transform = move;

    // A hidden stack item has no useful center. Point at the card instead.
    BOOL hidden = NO;
    for (UIView *v = anchor; v != sgr_nowPlayingRoot; v = v.superview) {
        if (v.hidden) { hidden = YES; break; }
    }
    for (UIView *owner = host.superview; owner; owner = owner.superview) {
        for (NSLayoutConstraint *arrow in owner.constraints) {
            if (arrow.secondItem != anchor || arrow.firstAttribute != NSLayoutAttributeCenterX ||
                arrow.secondAttribute != NSLayoutAttributeCenterX || ![arrow.firstItem isKindOfClass:UIView.class] ||
                [arrow.firstItem superview] != tooltip) continue;
            CGFloat offset = hidden ? CGRectGetMidX(card) - CGRectGetMidX([host.superview convertRect:anchor.bounds fromView:anchor]) : 0;
            if (arrow.constant != offset) arrow.constant = offset;
            sg_centeredArrow = hidden ? arrow : nil;
            return;
        }
    }
}

void SGRBarTrackListeningBanner(UIView *tooltip, BOOL listening) {
    if (!listening && tooltip != sg_listeningBanner) return;
    if (sg_listeningBanner != tooltip || !listening) releaseBannerHost();
    sg_listeningBanner = listening ? tooltip : nil;
    if (listening) placeListeningBanner();
}

CGRect SGRNowPlayingBarFrameIn(UIView *host) {
    UIWindow *window = sg_cardGlass.window;
    if (!window || (host != window && host.window != window)) return CGRectNull;
    CGRect frame = SGRNowPlayingCardFrameIn(host, NULL);
    if (CGRectIsEmpty(frame)) return CGRectNull;
    UIView *pane = objc_getAssociatedObject(sg_cardGlass.superview, &kStripGlassKey);
    if (paneShown(pane) && !pane.hidden) frame = CGRectUnion(frame, SGFrameIn(pane, host));
    return frame;
}

static void reconcileNowPlayingBarForScene(id scene) {
    showPlayerOptions();
    if (sg_barNeedsStyle) {
        UIViewController *container = sg_container;
        UIView *host = container.isViewLoaded ? container.view : nil;
        if (!scene || !host.window || barWindowScene(host.window) == scene) {
            if (barIsActiveForView(host)) {
                sg_barNeedsStyle = NO;
                if (host) styleNowPlayingBar(container);
            }
        }
    }
    placeListeningBanner();
    for (UIView *page in [sg_dirtyPages allObjects]) {
        if (scene && page.window && barWindowScene(page.window) != scene) continue;
        if (!barIsActiveForView(page)) continue;
        [sg_dirtyPages removeObject:page];
        if (page.superview) placeText(page);
    }
}

static void ensureBarActivityObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_barBackgroundedScenes = [NSHashTable weakObjectsHashTable];
        sg_barEnteringScenes = [NSHashTable weakObjectsHashTable];
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                                  UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                BOOL active = [note.name isEqual:UIApplicationDidBecomeActiveNotification];
                sg_barInactive = !active;
                sg_barEnteringForeground = [note.name isEqual:UIApplicationWillEnterForegroundNotification];
                if (sg_barEnteringForeground) {
                    prepareBarTextForScene(nil);
                    return;
                }
                if (active) reconcileNowPlayingBarForScene(nil);
                else {
                    [sg_durationFollower suspend];
                    [sg_swipe reset];
                }
                for (SGRBarText *text in [sg_barTexts allObjects]) [text updateScrolling];
            }];
        }
        for (NSString *name in @[UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                                  UISceneWillEnterForegroundNotification, UISceneDidActivateNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                id scene = note.object;
                if (!scene) return;
                if ([note.name isEqual:UISceneWillEnterForegroundNotification]) {
                    [sg_barEnteringScenes addObject:scene];
                    prepareBarTextForScene(scene);
                    return;
                }
                [sg_barEnteringScenes removeObject:scene];
                BOOL backgrounded = ![note.name isEqualToString:UISceneDidActivateNotification];
                if (backgrounded) [sg_barBackgroundedScenes addObject:scene];
                else [sg_barBackgroundedScenes removeObject:scene];
                if (!backgrounded) reconcileNowPlayingBarForScene(scene);
                else {
                    if (barWindowScene(sg_durationFollower.duration.window) == scene) [sg_durationFollower suspend];
                    if (barWindowScene(sg_cardArtwork.window) == scene) [sg_swipe reset];
                }
                for (SGRBarText *text in [sg_barTexts allObjects]) {
                    if (barWindowScene(text.window) == scene) [text updateScrolling];
                }
            }];
        }
    });
}

// Spotify restores alpha on activation. A transparent mask keeps the arranged views
// measurable and leaves the unit's own swipe animation on both lines.
@interface SGRBarSuppression : NSObject
- (instancetype)initWithLayer:(CALayer *)layer deviceOwner:(CALayer *)owner;
- (void)stop;
@end

static char kDeviceLayers, kNativeMask;
@implementation SGRBarSuppression {
    __weak CALayer *_line, *_owner;
    CALayer *_blank, *_native;
    NSHashTable<CALayer *> *_parents;
}

- (instancetype)initWithLayer:(CALayer *)line deviceOwner:(CALayer *)owner {
    if (!(self = [super init])) return nil;
    _line = line;
    _blank = [CALayer layer];
    [line addObserver:self forKeyPath:@"mask" options:NSKeyValueObservingOptionInitial context:&kNativeMask];
    if (!owner) return self;
    // The device line can leave the page together with its wrapper.
    _owner = owner;
    _parents = [NSHashTable weakObjectsHashTable];
    for (CALayer *parent = line.superlayer; parent; parent = parent.superlayer) {
        [_parents addObject:parent];
        [parent addObserver:self forKeyPath:@"sublayers" options:0 context:&kDeviceLayers];
        if (parent == owner) break;
    }
    return self;
}

static void setBarMask(CALayer *line, CALayer *mask) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.mask = mask;
    [CATransaction commit];
}

- (void)stop {
    CALayer *line = _line;
    _line = nil;
    [line removeObserver:self forKeyPath:@"mask" context:&kNativeMask];
    for (CALayer *parent in _parents)
        [parent removeObserver:self forKeyPath:@"sublayers" context:&kDeviceLayers];
    _parents = nil;
    if (line.mask == _blank) setBarMask(line, _native);
}

- (void)dealloc { [self stop]; }

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kNativeMask) {
        CALayer *line = object;
        if (line.mask == _blank) return;
        _native = line.mask;
        setBarMask(line, _blank);
        return;
    }
    if (context != &kDeviceLayers) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    CALayer *line = _line;
    for (CALayer *parent = line.superlayer; parent; parent = parent.superlayer)
        if (parent == _owner) return;
    [self stop];
    objc_setAssociatedObject(line, &kNativeMask, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

static BOOL isBarInfoUnit(UIView *view);
static char kUnitLayers;

static void updateBarTextsForTrack(BOOL newTrack) {
    for (SGRBarText *text in [sg_barTexts allObjects]) {
        [text updateScrolling];
        if (newTrack) [text.title scrollAgain];
    }
}

static UIColor *artistsInk(void) {
    UIColor *look = SGRLookNow().barDim;
    if (look) return look;
    if (SGRThemeEnabled()) return SGRBarTextInk(YES);
    BOOL clear = SGInt(SGRKeyGlassMaterial, SGRGlassMaterialRegular) == SGRGlassMaterialClear;
    return [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() || clear ? 0.90 : 0.82];
}

@implementation SGRBarText {
    __weak CALayer *_unit;
    NSMapTable<CALayer *, SGRBarSuppression *> *_nativeLayers;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    ensureBarActivityObserver();
    if (!sg_barTexts) sg_barTexts = [NSHashTable weakObjectsHashTable];
    [sg_barTexts addObject:self];
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _title = [SGMarqueeLabel playerLabel];
    _title.textColor = SGRLookNow().barInk ?: SGRBarTextInk(NO);
    _wrappedTitle = [UILabel new];
    _wrappedTitle.textColor = _title.textColor;
    _wrappedTitle.numberOfLines = 2;
    _wrappedTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    _wrappedTitle.alpha = 0;
    _artists = [SGMarqueeLabel playerLabel];
    _artists.textColor = artistsInk();
    _title.partner = _artists;
    _artists.partner = _title;
    [self addSubview:_title];
    [self addSubview:_wrappedTitle];
    [self addSubview:_artists];
    __weak SGRBarText *weakSelf = self;
    SGRObserveVisibility(self, ^{ [weakSelf updateScrolling]; });
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateScrolling)
                                               name:SGRPlayerVisibilityDidChangeNotification object:nil];
    return self;
}

- (void)syncNativeLayers {
    for (CALayer *layer in _nativeLayers.keyEnumerator.allObjects) {
        if (_unit && layer.superlayer == _unit) continue;
        [[_nativeLayers objectForKey:layer] stop];
        [_nativeLayers removeObjectForKey:layer];
    }
    for (CALayer *layer in _unit.sublayers) {
        if (layer == self.layer || ![layer.delegate isKindOfClass:UIView.class] || [_nativeLayers objectForKey:layer]) continue;
        [_nativeLayers setObject:[[SGRBarSuppression alloc] initWithLayer:layer deviceOwner:nil] forKey:layer];
    }
}

- (void)dealloc {
    [_unit removeObserver:self forKeyPath:@"sublayers" context:&kUnitLayers];
    for (SGRBarSuppression *suppression in _nativeLayers.objectEnumerator) [suppression stop];
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    [_unit removeObserver:self forKeyPath:@"sublayers" context:&kUnitLayers];
    _unit = isBarInfoUnit(self.superview) ? self.superview.layer : nil;
    if (_unit && !_nativeLayers) _nativeLayers = [NSMapTable weakToStrongObjectsMapTable];
    if (_nativeLayers) [self syncNativeLayers];
    [_unit addObserver:self forKeyPath:@"sublayers" options:0 context:&kUnitLayers];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kUnitLayers) [self syncNativeLayers];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}

- (void)updateScrolling {
    UIWindow *window = self.window;
    // A pager changes its offset without laying the neighbouring title out again.
    // Coverage belongs to the bar, not to a page's momentary clipped rect.
    BOOL paused = !window || !barIsActiveForView(self) || SGRPlayerLandscapeCovers(window);
    for (UIView *v = self; !paused && v; v = v.superview) {
        paused = v.hidden || v.alpha <= 0;
        if (!paused && v == sgr_nowPlayingRoot)
            paused = CGRectContainsRect(SGRSettledPlayerRect(window), [v convertRect:v.bounds toView:window]);
    }
    SPTPlayerState *state = SGPlayerState();
    _title.paused = _artists.paused = !state || state.isPaused;
    _title.scrollingPaused = paused || _title.alpha == 0;
    _artists.scrollingPaused = paused || _artists.alpha == 0;
}

// Capped at Large, so a bar made at one text size and shown at another needs them made again.
static UIFont *barFont(UIFontTextStyle style, UIFontWeight weight, NSString *family) {
    UIFont *font = SGCategoryCappedFont(style, weight, UIContentSizeCategoryLarge);
    if (!family.length && SGCurrentVisualMode() == SGModeTokyoStereo && SGInt(SGKeyAppFont, -1) != -1) return font;
    if (!family.length) return SGModeCinema(SGCurrentVisualMode()) ? font : SGRModeLabelFont(font, weight);
    UIFontDescriptor *descriptor = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
        UIFontDescriptorFamilyAttribute: family,
        UIFontDescriptorTraitsAttribute: @{UIFontWeightTrait: @(weight)},
    }];
    return [UIFont fontWithDescriptor:descriptor size:font.pointSize];
}

- (void)applyFonts {
    _title.font = SGRLookFont(barFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, _titleFamily));
    _wrappedTitle.font = _title.font;
    _artists.font = SGRLookFont(barFont(UIFontTextStyleFootnote, UIFontWeightRegular, _artistsFamily));
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) return;
    [self applyFonts];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    CGFloat titleHeight = ceil(_title.font.lineHeight), artistsHeight = ceil(_artists.font.lineHeight);
    BOOL has = _artists.text.length > 0;
    BOOL beside = _artistPosition == SGRBarArtistBeside;
    // In the row the artists come under the title only when both lines fit the bar's height with room to spare.
    BOOL showArtists = _inRow
        ? has && _artistInRow && (beside || titleHeight + artistsHeight + kRowLinesMargin <= size.height)
        : has;
    BOOL wrapTwo = !_inRow && _titleLines == SGRBarTitleLinesTwo && !(beside && showArtists);
    CGRect line = CGRectIsEmpty(_pageFrame) ? self.bounds : _pageFrame;
    CGFloat artistsAlpha = showArtists ? 1 : 0;
    if (_artists.alpha != artistsAlpha) {
        _artists.alpha = artistsAlpha;
        if (showArtists) [_title scrollAgain];
    }
    if (beside && showArtists) {
        _title.alpha = 1;
        _wrappedTitle.alpha = 0;
        static const CGFloat kBesideGap = 6;
        CGFloat natural = _title.text.length ? ceil([_title.text sizeWithAttributes:@{NSFontAttributeName: _title.font}].width) : 0;
        CGFloat maxTitle = MAX(0, line.size.width * 0.62 - kBesideGap);
        CGFloat titleWidth = MIN(natural, maxTitle);
        CGFloat artistWidth = MAX(0, line.size.width - titleWidth - kBesideGap);
        BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat titleX = rtl ? CGRectGetMaxX(line) - titleWidth : line.origin.x;
        CGFloat artistX = rtl ? line.origin.x : line.origin.x + titleWidth + kBesideGap;
        CGFloat titleTop = round((size.height - titleHeight) / 2);
        CGFloat artistTop = round((size.height - artistsHeight) / 2);
        _title.frame = CGRectMake(titleX, titleTop, titleWidth, titleHeight);
        _artists.frame = CGRectMake(artistX, artistTop, artistWidth, artistsHeight);
        [self updateScrolling];
        return;
    }
    // The full card's lines share 2pt of their leading, set as close as the Music app sets its card's; the row's
    // are parted by a point.
    CGFloat overlap = _inRow ? -kRowLinesGap : 2;
    if (wrapTwo) {
        _wrappedTitle.text = _title.text;
        CGSize measured = [_wrappedTitle sizeThatFits:CGSizeMake(line.size.width, titleHeight * 2)];
        CGFloat maxWrap = showArtists ? MAX(titleHeight, size.height - artistsHeight + overlap) : MIN(size.height, titleHeight * 2);
        CGFloat wrappedHeight = MIN(ceil(measured.height), maxWrap);
        CGFloat top = round((size.height - wrappedHeight - (showArtists ? artistsHeight - overlap : 0)) / 2);
        _wrappedTitle.frame = CGRectMake(line.origin.x, top, line.size.width, wrappedHeight);
        _title.frame = CGRectMake(line.origin.x, top, line.size.width, titleHeight);
        _artists.frame = CGRectMake(line.origin.x, top + wrappedHeight - overlap, line.size.width, artistsHeight);
        _wrappedTitle.alpha = 1;
        _title.alpha = 0;
        [self updateScrolling];
        return;
    }
    _wrappedTitle.alpha = 0;
    _title.alpha = 1;
    CGFloat top = round((size.height - titleHeight - (showArtists ? artistsHeight - overlap : 0)) / 2);
    _title.frame = CGRectMake(line.origin.x, top, line.size.width, titleHeight);
    _artists.frame = CGRectMake(line.origin.x, top + titleHeight - overlap, line.size.width, artistsHeight);
    [self updateScrolling];
}
@end

static UILabel *marqueeLabel(UIView *marquee) {
    for (UIView *sub in marquee.subviews) if ([sub isKindOfClass:UILabel.class]) return (UILabel *)sub;
    return nil;
}

static NSString *marqueeFamily(UILabel *label) {
    NSAttributedString *text = label.attributedText;
    UIFont *font = text.length ? [text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    return (font ?: label.font).familyName;
}

// The unit's direct children can be faded during a playback transition.
static BOOL inSight(UIView *view, UIView *unit) {
    for (UIView *v = view; v && v != unit; v = v.superview) {
        if (v.hidden || (v.alpha < 0.01 && v.superview != unit)) return NO;
    }
    return YES;
}

// The title the player knows that the page's first line is: the line is the title alone, or the title, the
// bullet and the artists, whose first the track names. A title can hold the bullet itself, which the line alone
// cannot tell from the one that parts it. Every track the player knows is a candidate, since a page of the
// pager may show a neighbor: a title equal to the line wins, else the longest title the line starts with that
// the track's artist follows, so a short title ("Rock" by "Roll") never takes the line of a longer one
// ("Rock • Roll" by "The Band"). Nil when none matches.
static NSString *scanKnownTitle(SPTPlayerState *state, NSString *line, NSString *visibleArtist, SPTPlayerTrack **match) {
    NSMutableArray *tracks = [NSMutableArray array];
    if (state.track) [tracks addObject:state.track];
    if ([state.future isKindOfClass:NSArray.class]) [tracks addObjectsFromArray:state.future];
    if ([state.reverse isKindOfClass:NSArray.class]) [tracks addObjectsFromArray:state.reverse];
    NSString *best = nil;
    NSUInteger bestArtistLength = 0;
    for (id item in tracks) {
        if (![item isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
        SPTPlayerTrack *track = item;
        NSString *title = track.trackTitle, *artist = track.artistName;
        if (![title isKindOfClass:NSString.class] || !title.length) continue;
        if (title.length < best.length) continue;
        BOOL exact = [line isEqualToString:title];
        NSString *pageArtist = visibleArtist;
        if (!exact) {
            NSString *head = [title stringByAppendingString:kBullet];
            if (![line hasPrefix:head] || line.length == head.length) continue;
            pageArtist = [line substringFromIndex:head.length];
        }
        BOOL hasArtist = [artist isKindOfClass:NSString.class] && artist.length;
        NSUInteger artistLength = hasArtist && [pageArtist hasPrefix:artist] ? artist.length : 0;
        if (!exact && hasArtist && !artistLength) continue;
        if (exact && (!pageArtist.length || [pageArtist isEqualToString:artist])) {
            *match = track;
            return title;
        }
        // For equal titles the longest matching artist prefix wins; otherwise keep the first.
        if (title.length > best.length || artistLength > bestArtistLength) {
            best = title;
            bestArtistLength = artistLength;
            *match = track;
        }
    }
    return best;
}

// The scan's answers kept for the state object they were made for, keyed by the lines used to match, since the pager's pages each
// hold their own: the cells lay out far more often than either changes, and the player reports a new state
// object whenever it does. The state is held so that its address cannot be reused by another while the answers
// are kept.
static SPTPlayerState *sg_knownState;
static NSMutableDictionary *sg_knownTitles;

static BOOL sg_showTitles;
static BOOL showTitlesEnabled(void) {
    return SGFlag(SGKeyLyricsSimplifyTitles, NO) || SGFlag(SGKeyLyricsTranslateTitles, NO);
}
static NSString *knownTitleOf(NSString *line, NSString *visibleArtist, SPTPlayerTrack **match) {
    SPTPlayerState *state = SGPlayerState();
    if (!sg_knownTitles || state != sg_knownState) {
        sg_knownTitles = [NSMutableDictionary dictionary];
        sg_knownState = state;
    }
    id key = match ? (id)@[line, visibleArtist ?: @""] : line;
    id known = sg_knownTitles[key];
    if (!known) {
        SPTPlayerTrack *track = nil;
        NSString *title = scanKnownTitle(state, line, visibleArtist, &track);
        known = (match ? (id)track : title) ?: NSNull.null;
        sg_knownTitles[key] = known;
    }
    if (known == NSNull.null) return nil;
    if (!match) return known;
    *match = known;
    return (*match).trackTitle;
}

static BOOL isBarInfoUnit(UIView *view) {
    NSString *name = view.accessibilityIdentifier;
    return [name isEqualToString:kUnitId] || [name hasPrefix:kUnitIdPrefix];
}

// Inline mode puts badge NSTextAttachments (queue, recommendation, video) as U+FFFC + space into label.text;
// strip those placeholders so plain-text rendering never leaves a blank glyph before the artist line.
static NSString *stripInlineAttachments(NSString *text) {
    if (!text.length) return text;
    static NSString *const kAttachment = @"\uFFFC";
    if ([text rangeOfString:kAttachment].location == NSNotFound) return text;
    NSUInteger length = text.length;
    NSMutableString *clean = [NSMutableString stringWithCapacity:length];
    NSUInteger i = 0;
    while (i < length) {
        if ([text characterAtIndex:i] == 0xFFFC) {
            i++;
            while (i < length) {
                unichar next = [text characterAtIndex:i];
                if (next == ' ' || next == 0x00A0) i++;
                else break;
            }
            continue;
        }
        NSUInteger start = i;
        while (i < length && [text characterAtIndex:i] != 0xFFFC) i++;
        [clean appendString:[text substringWithRange:NSMakeRange(start, i - start)]];
    }
    return clean;
}

static NSString *barTrackTitle(SPTPlayerTrack *track, NSString *title, SGRBarArtists mode, NSString *__strong *artists) {
    id value = track.URI;
    NSString *uri = [value isKindOfClass:NSURL.class] ? ((NSURL *)value).absoluteString : [value description];
    NSString *trackID = [uri hasPrefix:@"spotify:track:"] ? [uri substringFromIndex:@"spotify:track:".length] : nil;
    if (!trackID && ![uri hasPrefix:@"spotify:local:"]) return title;
    NSString *artist = track.artistName, *translated = nil;
    if (mode == SGRBarArtistsMain) {
        NSDictionary *metadata = track.metadata;
        NSString *lead = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"artist_name"] : nil;
        if ([lead isKindOfClass:NSString.class] && lead.length) artist = lead;
    }
    if (sg_showTitles) title = SGRShownTitle(trackID, title, artist, &translated);
    if (mode == SGRBarArtistsMain && artist.length &&
        ([*artists isEqualToString:artist] || [*artists hasPrefix:[artist stringByAppendingString:@", "]]))
        *artists = translated.length ? translated : artist;
    else if (translated.length && ![translated isEqualToString:artist] && [*artists isEqualToString:artist])
        *artists = translated;
    return title;
}

static void placeBarChildren(UIView *root, UIView *owner) {
    for (UIView *child in root.subviews) {
        NSString *name = child.accessibilityIdentifier;
        if ([name isEqualToString:kPageId]) placeText(child);
        else if ([name isEqualToString:kDeviceLineId]) {
            if (isBarInfoUnit(root) || objc_getAssociatedObject(child.layer, &kNativeMask)) continue;
            SGRBarSuppression *suppression = [[SGRBarSuppression alloc] initWithLayer:child.layer deviceOwner:owner.layer];
            objc_setAssociatedObject(child.layer, &kNativeMask, suppression, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else placeBarChildren(child, owner);
    }
}

static void placeTexts(UIView *bar) {
    if ([bar.accessibilityIdentifier isEqualToString:kPageId]) placeText(bar);
    else placeBarChildren(bar, bar);
}

static void layoutBarText(SGRBarText *text, CGRect frame) {
    if (!CGRectEqualToRect(text.frame, frame)) text.frame = frame;
    [text layoutIfNeeded];
}

@interface SGStoredField : NSObject
+ (NSString *)stringField:(NSString *)name on:(id)value;
@end

static BOOL matchesCredits(NSString *artists, NSString *primary) {
    return primary.length && ([artists isEqual:primary] ||
        [artists hasPrefix:[primary stringByAppendingString:@", "]] ||
        [artists hasPrefix:[primary stringByAppendingString:@" & "]]);
}

static NSString *pageOwner(UIView *page, NSString *line, NSString *shown, BOOL *requiresOwner) {
    if (![page isKindOfClass:UICollectionViewCell.class]) return nil;
    UIView *parent = page.superview;
    while (parent && ![parent isKindOfClass:UICollectionView.class]) parent = parent.superview;
    UICollectionView *pager = (id)parent;
    id source = pager.dataSource;
    if (![source respondsToSelector:@selector(itemIdentifierForIndexPath:)]) return nil;
    *requiresOwner = YES;
    if (!line.length) return nil;
    NSIndexPath *path = [pager indexPathForCell:(id)page];
    id item = path ? [source itemIdentifierForIndexPath:path] : nil;
    if (!item) return nil;
    NSString *title = [SGStoredField stringField:@"title" on:item];
    if (!title.length || (![line isEqual:title] && ![line hasPrefix:[title stringByAppendingString:kBullet]])) return nil;
    // Compare both native lines before translation, lead-only formatting or hiding artists.
    NSString *artists = line.length > title.length ? [line substringFromIndex:title.length + kBullet.length] : shown;
    NSString *subtitle = [SGStoredField stringField:@"subtitle" on:item];
    if (!subtitle || (subtitle.length ? !matchesCredits(artists, subtitle) : artists.length != 0)) return nil;
    NSString *identifier = [SGStoredField stringField:@"id" on:item];
    for (NSString *prefix in @[@"current:", @"next:", @"previous:"])
        if ([identifier hasPrefix:prefix] && identifier.length > prefix.length)
            return [identifier substringFromIndex:prefix.length];
    return nil;
}

static void placeText(UIView *page) {
    ensureBarActivityObserver();
    BOOL active = barIsActiveForView(page);
    BOOL foreground = active || sg_barEnteringForeground || [sg_barEnteringScenes containsObject:barWindowScene(page.window)];
    // The cell lays itself out before its content view places Spotify's text.
    if (foreground) [page layoutIfNeeded];
    placeBarChildren(page, page);
    if (!active) {
        if (!sg_dirtyPages) sg_dirtyPages = [NSHashTable weakObjectsHashTable];
        [sg_dirtyPages addObject:page];
    } else [sg_dirtyPages removeObject:page];
    SGRBarText *text = objc_getAssociatedObject(page, &kTextKey);
    UIView *unit = SGFirstView(page, ^BOOL(UIView *v) {
        return isBarInfoUnit(v);
    });
    if (!unit) {
        text.nativeLine = nil;
        return;
    }
    // The overlay slides with the unit but centers on the page. A device-line
    // change can move the unit even while metadata updates are suspended.
    CGRect frame = CGRectMake(0, -SGFrameIn(unit, page).origin.y, unit.bounds.size.width, page.bounds.size.height);
    if (!foreground && text.superview == unit && text.title.text.length) {
        text.nativeLine = nil;
        [UIView performWithoutAnimation:^{ layoutBarText(text, frame); }];
        return;
    }
    // A replaced unit still needs the overlay and masks, even offscreen.
    // Spotify lays a page out two ways. With a device line under it, the unit's first marquee is "title • artists"
    // and a later one, hidden, holds the artists alone. Without one, the first is the title and the next one in
    // sight is the artists. A promotional line, held at no alpha, is never the artists.
    __block NSString *line = nil, *artists = nil, *shown = nil;
    __block UILabel *titleLabel = nil, *artistsLabel = nil;
    void (^readMarquee)(UIView *) = ^(UIView *v) {
        if (![v.accessibilityIdentifier isEqualToString:@"Encore.MarqueeLabel"]) return;
        UILabel *label = marqueeLabel(v);
        NSString *text = stripInlineAttachments(label.text);
        if (!line) {
            titleLabel = label;
            line = text;
            return;
        }
        if (!text.length) return;
        if (!artists && [line hasSuffix:[kBullet stringByAppendingString:text]]) artists = text;
        if (!shown && inSight(v, unit)) {
            shown = text;
            artistsLabel = label;
        }
    };
    // A change in stacking order does not change the order of the two lines.
    if ([unit isKindOfClass:UIStackView.class]) {
        for (UIView *row in ((UIStackView *)unit).arrangedSubviews) SGForEachView(row, readMarquee);
    } else SGForEachView(unit, readMarquee);
    NSString *title = line ?: @"";
    SPTPlayerTrack *track = nil;
    SGRBarArtists mode = SGInt(SGRKeyBarArtists, SGRBarArtistsAll);
    BOOL needsTrack = sg_showTitles || mode == SGRBarArtistsMain;
    NSString *known = foreground && line.length ? knownTitleOf(line, needsTrack ? shown : nil, needsTrack ? &track : NULL) : nil;
    if (!line.length) {
        artists = nil;
    } else if (known) {
        title = known;
        artists = line.length > known.length ? [line substringFromIndex:known.length + kBullet.length] : shown;
        if (track) title = barTrackTitle(track, known, mode, &artists);
    } else if (artists) {
        title = [line substringToIndex:line.length - artists.length - kBullet.length];
    } else if (shown) {
        artists = shown;
    } else {
        NSRange bullet = [line rangeOfString:kBullet];
        if (bullet.location != NSNotFound) {
            title = [line substringToIndex:bullet.location];
            artists = [line substringFromIndex:NSMaxRange(bullet)];
        }
    }

    if (mode == SGRBarArtistsNone) artists = nil;
    BOOL made = !text;
    if (made) {
        text = [SGRBarText new];
        objc_setAssociatedObject(page, &kTextKey, text, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSString *titleFamily = nil, *artistsFamily = nil;
    if (SGAppFontDrawn() == SGAppFontSpotify) {
        titleFamily = marqueeFamily(titleLabel);
        artistsFamily = artistsLabel ? marqueeFamily(artistsLabel) : titleFamily;
    }
    if (made || (titleFamily != text.titleFamily && ![titleFamily isEqualToString:text.titleFamily])
        || (artistsFamily != text.artistsFamily && ![artistsFamily isEqualToString:text.artistsFamily])) {
        text.titleFamily = titleFamily;
        text.artistsFamily = artistsFamily;
        [text applyFonts];
    }
    BOOL inRow = sg_inline != nil;
    BOOL moving = text.superview == unit && text.inRow != inRow;
    text.page = page;
    text.nativeLine = line;
    text.nativeArtist = shown;
    [UIView performWithoutAnimation:^{
        if (text.superview != unit) [unit addSubview:text];
        else if (unit.subviews.lastObject != text) [unit bringSubviewToFront:text];
        BOOL inlineArtist = SGHidden(SGRKeyBarInlineArtist);
        SGRBarTitleLines titleLines = SGInt(SGRKeyBarTitleLines, SGRBarTitleLinesOne);
        SGRBarArtistPosition artistPosition = SGInt(SGRKeyBarArtistPosition, SGRBarArtistUnder);
        if (![text.title.text isEqual:title] || ![text.artists.text isEqual:artists ?: @""] ||
            text.inRow != inRow || text.artistInRow != inlineArtist ||
            text.titleLines != titleLines || text.artistPosition != artistPosition) {
            text.title.text = title;
            text.wrappedTitle.text = title;
            text.artists.text = artists ?: @"";
            text.inRow = inRow;
            text.artistInRow = inlineArtist;
            text.titleLines = titleLines;
            text.artistPosition = artistPosition;
            [text setNeedsLayout];
            [sg_swipe refreshCredits];
        }
        if (!moving) layoutBarText(text, frame);
    }];
    // Only a change of row inherits the card's spring, not a marquee or metadata refresh.
    if (moving) layoutBarText(text, frame);
}

static SGRBarText *textAtPage(UIScrollView *pager, CGFloat pageX) {
    return (id)SGFirstView(pager, ^BOOL(UIView *view) {
        return [view isKindOfClass:SGRBarText.class] && CGRectContainsPoint([view convertRect:view.bounds toView:pager],
            CGPointMake(pageX + pager.bounds.size.width / 2, CGRectGetMidY(pager.bounds)));
    });
}

static UIView *barTextCopy(SGRBarText *source, NSString *title, NSString *artists) {
    SGRBarText *text = [SGRBarText new];
    text.titleFamily = source.titleFamily;
    text.artistsFamily = source.artistsFamily;
    [text applyFonts];
    text.title.text = title;
    text.wrappedTitle.text = title;
    text.artists.text = artists ?: @"";
    text.inRow = sg_inline != nil;
    text.artistInRow = SGHidden(SGRKeyBarInlineArtist);
    text.titleLines = SGInt(SGRKeyBarTitleLines, SGRBarTitleLinesOne);
    text.artistPosition = SGInt(SGRKeyBarArtistPosition, SGRBarArtistUnder);
    return text;
}

CGRect SGRBarTextFrame(UIScrollView *pager, CGFloat pageX) {
    SGRBarText *source = textAtPage(pager, pageX);
    if (!source) return (CGRect){CGPointZero, pager.bounds.size};
    return CGRectOffset([source convertRect:source.bounds toView:pager], -pageX, 0);
}

UIView *SGRBarLeavingText(UIScrollView *pager, SGRBarLabels labels) {
    CGFloat x = pager.contentOffset.x;
    SGRBarText *text = (id)barTextCopy(textAtPage(pager, x), labels.title, labels.artists);
    text.pageFrame = SGRBarTextFrame(pager, x);
    return text;
}

SGRBarLabels SGRBarTrackLabels(SPTPlayerTrack *track) {
    NSString *title = track.trackTitle;
    if (!title.length) return (SGRBarLabels){0};
    SGRBarArtists mode = SGInt(SGRKeyBarArtists, SGRBarArtistsAll);
    NSString *artist = track.artistName, *artists = mode == SGRBarArtistsAll ? SGTrackArtists(track, track.metadata) : artist;
    title = barTrackTitle(track, title, mode, &artists);
    if (mode == SGRBarArtistsNone) artists = @"";
    return (SGRBarLabels){title, artists ?: @""};
}

static BOOL showsTrack(SGRBarText *source, SPTPlayerTrack *track, BOOL allowMissingCredits) {
    if (!source.title.text.length) return NO;
    // A diffable snapshot can finish binding the cell after its last marquee layout.
    BOOL requiresOwner = NO;
    NSString *owner = pageOwner(source.page, source.nativeLine, source.nativeArtist, &requiresOwner);
    if (requiresOwner) return [owner isEqual:SGURIString(track.URI)];
    SGRBarLabels expected = SGRBarTrackLabels(track);
    if (![source.title.text isEqual:expected.title]) return NO;
    NSString *artists = source.artists.text;
    if ([artists isEqual:expected.artists] || (allowMissingCredits && !artists.length)) return YES;
    return SGInt(SGRKeyBarArtists, SGRBarArtistsAll) == SGRBarArtistsAll && matchesCredits(artists, track.artistName);
}

SGRBarLabels SGRBarRenderedLabels(UIScrollView *pager, SPTPlayerTrack *track) {
    SGRBarText *source = textAtPage(pager, pager.contentOffset.x);
    if (!showsTrack(source, track, YES)) return (SGRBarLabels){0};
    return (SGRBarLabels){source.title.text, source.artists.text ?: @""};
}

UIView *SGRBarPreviewText(SPTPlayerTrack *track, UIScrollView *pager, CGFloat pageX) {
    SGRBarText *source = textAtPage(pager, pageX);
    if (showsTrack(source, track, NO)) return barTextCopy(source, source.title.text, source.artists.text);
    SGRBarLabels labels = SGRBarTrackLabels(track);
    return labels.title.length ? barTextCopy(source, labels.title, labels.artists) : nil;
}

BOOL SGRBarSyncPreview(UIView *preview, UIScrollView *pager, CGFloat pageX, SPTPlayerTrack *track) {
    SGRBarText *source = textAtPage(pager, pageX), *copy = (id)preview;
    if (!showsTrack(source, track, NO)) return NO;
    if (![source.title.text isEqual:copy.title.text] || ![source.artists.text isEqual:copy.artists.text]) {
        copy.title.text = source.title.text;
        copy.artists.text = source.artists.text;
        [copy setNeedsLayout];
    }
    return YES;
}

// In the minimized tab bar's row (TabBar.x): the bar narrowed to the slot by its edges, so Spotify's content
// lays itself out to the width, and moved down by a transform on the container's view, which Spotify's
// layout leaves alone. Outside a Jam only: its strip has no room in the row. Above the bar the card takes the
// expanded glass row's edges (SGRTabBarGlassRow) the same way, as the Music app's mini player stands as wide as its
// tab bar, and Spotify's own edges where there is no row (a regular width) or its edges cannot be set (right to left).
CGFloat SGRNowPlayingInlineHeight(UIWindow *window) {
    UIView *view = sg_container.viewIfLoaded;
    UIView *bar = sg_container.childViewControllers.firstObject.viewIfLoaded;
    NSString *reason = nil;
    CGFloat left, right;
    if (!window || view.window != window) reason = @"container off window";
    else if (!bar || bar.superview != view) reason = @"card not attached";
    else if (sg_capsule) reason = @"regular width capsule";
    else if (!barIsActiveForView(view)) reason = @"inactive app or scene";
    else if (stripIn(bar)) reason = @"visible attachment";
    else if (!bar.translatesAutoresizingMaskIntoConstraints &&
             (view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft || !spotifyEdges(bar, &left, &right)))
        reason = @"card edges unavailable";
    else if (bar.bounds.size.height <= 0) reason = @"card not sized";
    if (!reason) return bar.bounds.size.height;
    static NSMutableSet<NSString *> *logged;
    SGLogOnce(&logged, reason, @"now playing bar: no inline slot (%@)");
    return 0;
}

static CGFloat compactHeight(UIWindow *window, CGFloat available, BOOL *enabled) {
    BOOL on = SGRUIKitTabBarOn() || SGFlag(SGRKeyBarCompact, SGRBarCompactByDefault(window));
    if (enabled) *enabled = on;
    return on && available >= 2*kCardRadius ? 2*kCardRadius : 0;
}

CGFloat SGRNowPlayingCompactHeight(UIWindow *window, CGFloat available) {
    return compactHeight(window, sg_card.window == window ? sg_card.bounds.size.height : available, NULL);
}

@interface SGRBarBinding : NSObject
@property(nonatomic, weak) UIView *card, *strip, *duration, *syncingBar;
@property(nonatomic) CGRect stripFrame;
@property(nonatomic, readonly) UIScrollView *pager;
@end

@implementation SGRBarBinding
- (void)bind:(UIView *)bar {
    SGForEachView(bar, ^(UIView *v) {
        if (!SGKeepsColor(v) && SGIsVisibleColor(v.layer.backgroundColor) && !SGIsGlassPane(v)) [sgr_nowPlayingPainted addObject:v];
    });
    UIView *marker = trackMarker(bar);
    self.strip = stripIn(bar);
    if (!_card || !isGoodCard(_card, bar, marker) || [_strip isDescendantOfView:_card])
        self.card = chooseCard(bar, marker, _strip);
    self.duration = SGBarDuration(bar);
}
- (UIScrollView *)pager {
    static char pagerKey;
    Class pagerClass = SGClassOnce(NSClassFromString(@"_TtC18NowPlaying_BarImpl25InformationCollectionView"));
    return (id)SGFindRemembered(_card, &pagerKey, ^BOOL(UIView *v) { return [v isKindOfClass:pagerClass]; });
}
@end

static SGRBarBinding *bindingFor(UIViewController *container) {
    static char key;
    SGRBarBinding *binding = objc_getAssociatedObject(container, &key);
    if (!binding) {
        binding = [SGRBarBinding new];
        objc_setAssociatedObject(container, &key, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return binding;
}

static void placeInline(UIViewController *container, SGRBarButtons layout) {
    UIView *view = container.view;
    UIView *bar = container.childViewControllers.firstObject.viewIfLoaded;
    CGRect slot = SGRTabBarInlineSlot(view.superview, bar.bounds.size.height);
    // Where the view stands untransformed, in the slot's coordinates.
    CGPoint origin = CGPointMake(view.center.x - view.bounds.size.width / 2, view.center.y - view.bounds.size.height / 2);
    BOOL inlineRow = edgesTo(bar, slot, origin);
    sg_wide = !inlineRow && layout.row && bar.superview == view && placeWideCard(bar);
    if (bar) {
        tuckExtras(bar, layout, inlineRow ? SGRBarTuckRow : sg_capsule || sg_wide ? SGRBarTuckCapsule : SGRBarTuckNone, slot.size.width);
        placeCapsuleButtons(bar, layout, sg_capsule);
    }
    if (!inlineRow) {
        sg_inline = nil;
        CGRect place = SGRUIKitTabBarOn() && !SGRUIKitTabBarMinimized() ? SGRUIKitAccessoryFrame(view.superview) : CGRectNull;
        CGAffineTransform rest = !CGRectIsNull(place) && bar
            ? CGAffineTransformMakeTranslation(0, CGRectGetMidY(place) - origin.y - CGRectGetMidY(bar.frame))
            : CGAffineTransformIdentity;
        if (!CGAffineTransformEqualToTransform(view.transform, rest)) view.transform = rest;
        CGRect row = bar && bar.superview == view ? SGRTabBarGlassRow(view.superview) : CGRectNull;
        if (!sg_wide && !edgesTo(bar, row, origin) && !(sg_capsule && bar.superview == view && widenCapsule(bar, layout.row))) restoreEdges(bar);
        return;
    }
    CGAffineTransform move = CGAffineTransformMakeTranslation(0, CGRectGetMidY(slot) - origin.y - CGRectGetMidY(bar.frame));
    if (!CGAffineTransformEqualToTransform(view.transform, move)) view.transform = move;
    sg_inline = view;
    SGRBarMotionStop();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableString *clips = [NSMutableString string];
        for (UIView *v = view.superview; v; v = v.superview) if (v.clipsToBounds) [clips appendFormat:@" %@", v.class];
        SGLog(@"now playing bar in the tab bar's row at %@, clipped by:%@", NSStringFromCGRect(slot), clips.length ? clips : @" nothing");
    });
}

static void positionBar(UIViewController *container, UIView *bar) {
    BOOL capsule = SGRPlayerIPadRegular(container.view);
    if (capsule != sg_capsule) {
        sg_capsule = capsule;
        SGLog(@"now playing bar: %@", capsule ? @"the iPad capsule" : @"the card");
    }
    SGRBarButtons layout = buttonRow(bar);
    applyBarButtonScale(layout.play);
    sg_playButton = [layout.play isKindOfClass:UIControl.class] && layout.play.transform.a < 1 ? layout.play : nil;
    if (SGCurrentVisualMode()) {
        layout.buttons.tintColor = SGRBarTextInk(NO);
        layout.play.tintColor = SGRModeMiniInk(SGCurrentVisualMode());
        SGRModeControl(layout.play, SGRModeMiniPlay, 36);
    } else if (SGRThemeStyle && SGRBarStyle() == UIUserInterfaceStyleLight)
        SGRThemePlayerButton(layout.play, SGRBarTextInk(NO));
    else if (capsule) layout.play.tintColor = SGRBarTextInk(NO);
    placeInline(container, layout);
}

void SGRNowPlayingBarFollowTabBar(void) {
    if (!barIsActiveForView(sg_container.viewIfLoaded)) {
        sg_barNeedsStyle = YES;
        return;
    }
    UIViewController *container = sg_container;
    if (!container.isViewLoaded) return;
    UIView *bar = container.childViewControllers.firstObject.viewIfLoaded;
    SGRBarBinding *binding = bindingFor(container);
    if (binding.syncingBar) return;
    if (bar && !SGBarInSheet(container.view)) {
        binding.syncingBar = bar;
        positionBar(container, bar);
    }
    [container.view setNeedsLayout];
    [container.view layoutIfNeeded];
    if (binding.syncingBar && bar == container.childViewControllers.firstObject.viewIfLoaded) placeTexts(bar);
    binding.syncingBar = nil;
    SGPlayerBarMoved();
}

// The same bar class also stands at the top of Spotify's sheets (the DJ request one: Up next, device, play).
// It is not the tab bar's card there: the sheet has its own blue ground and corners, and a dark 24pt pane of
// the bar's full width on it reads as a frame round the track. It is left as Spotify draws it, its device button
// too (BarConnect.x), and it must not become the bar this file tracks (sg_container, sg_cardGlass,
// sgr_nowPlayingRoot): the player takes its card frame from those.
static void restoreSheetProgress(UIView *bar) {
    if ([sgr_hiddenBarProgress isDescendantOfView:bar] && SGHideBarLine(&sgr_hiddenBarProgress, nil))
        SGRProgressVisibilityChanged();
}

static void styleNowPlayingBar(UIViewController *container) {
    if (container.isViewLoaded && SGBarInSheet(container.view)) {
        restoreSheetProgress(container.view);
        UIView *pane = objc_getAssociatedObject(container.view, &kGlassKey);
        if (pane) [pane removeFromSuperview];
        return;
    }
    UIViewController *barVC = container.childViewControllers.firstObject;
    UIView *bar = barVC.viewIfLoaded ?: container.view;
    sg_container = container;
    if (!sgr_nowPlayingPainted) sgr_nowPlayingPainted = [NSHashTable weakObjectsHashTable];
    sgr_nowPlayingRoot = bar;
    if (!barIsActiveForView(container.viewIfLoaded)) {
        sg_barNeedsStyle = YES;
        if (sg_inline != container.view) {
            BOOL capsule = SGRPlayerIPadRegular(container.view);
            tuckNativeItems(bar, bar, !capsule && SGRBarFullControls() == SGRBarPlayLike, capsule);
        }
        if (bar) placeTexts(bar);
        return;
    }
    SGRBarBinding *binding = bindingFor(container);
    [binding bind:bar];
    UIView *strip = binding.strip, *card = binding.card, *duration = binding.duration;
    sg_card = card;
    UIView *mini = SGRRadioMiniPlayer(sg_radioMini);
    if (!mini && sg_radioMini) placeRadioMini(nil, nil, nil, CGRectZero, 0);
    BOOL hideProgress = mini || SGHidden(SGRHideBarProgress);
    if (!hideProgress) {
        // The bar's first layout can precede the duration slot's own sizing of its track and slider.
        [duration layoutIfNeeded];
        if (!duration.subviews.count) duration = nil;
    }
    UIView *line = duration ?: (card ? unnamedProgress(card) : nil);
    if (duration) sg_progress = nil;
    if (SGHideBarLine(&sgr_hiddenBarProgress, hideProgress ? line : nil))
        SGRProgressVisibilityChanged();
    if (duration.hidden || !duration.subviews.count) {
        [sg_durationFollower follow:nil glass:nil];
        duration = nil;
    }

    container.view.layer.backgroundColor = NULL;
    SGStripBackgrounds(bar);

    // Spotify lays the strip out after the bar and moves it in, so the bar is styled again a moment after
    // the strip has moved, until it stays put.
    CGRect stripFrame = strip ? SGFrameIn(strip, container.view) : CGRectZero;
    if (!CGRectEqualToRect(stripFrame, binding.stripFrame)) {
        binding.stripFrame = stripFrame;
        UIView *host = container.view;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (barIsActiveForView(host)) [host setNeedsLayout];
            else sg_barNeedsStyle = YES;
        });
    }
    if (binding.syncingBar != bar) positionBar(container, bar);

    // A Jam's autoresizing host can have its new width before its constrained card has it.
    if (card.superview != bar && [card isDescendantOfView:bar]) [card.superview layoutIfNeeded];
    if (binding.syncingBar != bar) placeTexts(bar);
    CGRect frame = card ? SGFrameIn(card, container.view) : contentBounds(bar, container.view);
    if (CGRectIsNull(frame)) return;
    // The strip comes out of the card's glass from its side: all of it when the card is a view around both,
    // else as much as overlaps.
    BOOL stripAbove = NO;
    if (strip) {
        stripAbove = CGRectGetMidY(stripFrame) < CGRectGetMidY(frame);
        CGFloat cut = card && [strip isDescendantOfView:card] ? strip.bounds.size.height : CGRectIntersection(frame, stripFrame).size.height;
        frame.size.height -= cut;
        if (stripAbove) frame.origin.y += cut;
    }
    frame.size.height = MIN(frame.size.height, 80);
    if (frame.size.height < 30 || frame.size.width < SGRBarMinimumWidthPt) return;

    CGFloat compact = compactHeight(bar.window, frame.size.height, &sg_compact);
    if (sg_inline || compact) {
        CGFloat height = compact ?: SGRBarApartItemWidthPt;
        CGFloat center = sg_inline ? CGRectGetMidY(bar.frame) : CGRectGetMidY(frame);
        frame.origin.y = center - height / 2;
        frame.size.height = height;
    }
    CGFloat radius = cardRadius(frame.size.height);
    BOOL roundCard = radius == frame.size.height / 2;
    if (card) {
        roundView(card, MIN(radius, card.bounds.size.height / 2));
        UIView *previous = sg_cardArtwork;
        restyleCardContent(card, frame.size.height);
        if (previous && previous != sg_cardArtwork) SGRBarMotionStop();
        if (roundCard) card.layer.cornerCurve = kCACornerCurveCircular;
        if (!duration && line && !line.hidden) placeUnnamedProgress(line, container.view, frame);
    }
    [sg_swipe followPager:binding.pager artwork:sg_cardArtwork];

    BOOL made = objc_getAssociatedObject(container.view, &kGlassKey) != nil;
    UIView *glass = SGGlassFor(container.view, &kGlassKey);
    if (!made && [glass isKindOfClass:UIVisualEffectView.class] && !SGBelowiOS26()) ((UIVisualEffectView *)glass).effect = SGRGlassEffect();
    sg_cardGlass = glass;
    glass.frame = frame;
    placeListeningBanner();
    SGShapeGlass(glass, radius, roundCard);
    if (duration) {
        [duration layoutIfNeeded];
        followDuration(duration, glass);
    }
    SGRDarkenLegacyBarGlass(glass);
    sg_glassRadius = radius;
    refreshMiniTint();
    SGRLookDressCard(glass, bar, radius);
    placeStripGlass(container.view, strip, frame, stripAbove);
    if (mini) placeRadioMini(container.view, bar, mini, frame, radius);
    watchCard(container.view, frame, radius);

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLog(@"now playing card %@ at %@ (bar %@, container %@)", card.class, NSStringFromCGRect(frame),
              NSStringFromCGRect(bar.frame), NSStringFromCGRect(container.view.bounds));
    });
    static dispatch_once_t jamOnce;
    if (strip) dispatch_once(&jamOnce, ^{
        SGLog(@"now playing card in a Jam: %@ at %@, strip %@ at %@ (bar %@)", card.class, NSStringFromCGRect(frame), strip.class,
              NSStringFromCGRect(SGFrameIn(strip, container.view)), NSStringFromCGRect(bar.frame));
    });
}

%hook _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *container = (UIViewController *)self, *child = container.childViewControllers.firstObject;
    if (!barIsActiveForView(container.viewIfLoaded)) {
        styleNowPlayingBar(container);
        return;
    }
    if (child.viewIfLoaded.superview == container.view && [child isKindOfClass:SGClassOnce(NSClassFromString(@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController"))]) {
        [child.view setNeedsLayout];
    } else styleNowPlayingBar(container);
}
%end

// The page the bar stands in passes touches outside the bar through, and the bar in the tab bar's row is
// below the page's bounds: a touch there reaches the bar only through this. Only the narrowed card takes
// one: the container's view keeps the screen's width, and took the touches meant for the tab bar's circles.
// Only the container's view moves to the row, by a transform; Spotify's layout view above it stays at the
// bar's old place and took every touch there (#70), so a touch on nothing of the moved bar's goes through.
// Next's whole touch target is reached here too (nextButtonHit), and the iPad capsule where it has grown past the
// page's bounds (capsuleIn), which UIKit asks the page about only once its pointInside: says the touch is its.
%group SGRBarTouchHooks
%hook SGRBarTouchView
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    BOOL inside = %orig;
    return inside || CGRectContainsPoint(capsuleIn((UIView *)self), point);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    UIView *next = skipButtonHit(sg_nextButton, (UIView *)self, point, event)
        ?: skipButtonHit(sg_previousButton, (UIView *)self, point, event)
        ?: skipButtonHit(sg_playButton, (UIView *)self, point, event);
    if (next) return next;
    UIView *card = sg_container.viewIfLoaded;
    if (!hit || ![hit isDescendantOfView:card]) {
        UIView *inside = capsuleHit((UIView *)self, point, event);
        if (inside) return inside;
    }
    UIView *moved = sg_inline;
    if (![moved isDescendantOfView:(UIView *)self] || (hit && [hit isDescendantOfView:moved])) return hit;
    UIView *inside = [moved hitTest:[(UIView *)self convertPoint:point toView:moved] withEvent:event];
    return inside && inside != moved ? inside : nil;
}
%end
%end

%group SGRWideTouch
%hook SGRChromePassthroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    return !hit && sg_wide ? capsuleHit((UIView *)self, point, event) : hit;
}
%end
%end

// A page lays out again when Spotify moves its text, which it does after the first pass at launch.
%hook _TtC18NowPlaying_BarImpl17InformationCellV2
- (void)layoutSubviews {
    %orig;
    if (sgr_nowPlayingRoot && [(UIView *)self isDescendantOfView:sgr_nowPlayingRoot]) placeText((UIView *)self);
}
%end

%hook _TtC18NowPlaying_BarImpl15InformationCell
- (void)layoutSubviews {
    %orig;
    if (sgr_nowPlayingRoot && [(UIView *)self isDescendantOfView:sgr_nowPlayingRoot]) placeText((UIView *)self);
}
%end

// A page's marquee lays out again when Spotify gives it a new track, which nothing else of the bar's does.
%hook _TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel
- (void)layoutSubviews {
    %orig;
    UIView *root = sgr_nowPlayingRoot;
    if (!root || ![(UIView *)self isDescendantOfView:root]) return;
    for (UIView *v = (UIView *)self; v && v != root; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:kPageId]) {
            placeText(v);
            return;
        }
    }
}
%end

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *parent = ((UIViewController *)self).parentViewController;
    if ([NSStringFromClass(parent.class) containsString:@"NowPlayingBarContainer"]) styleNowPlayingBar(parent);
    else {
        UIView *bar = ((UIViewController *)self).view;
        if (SGBarInSheet(bar)) restoreSheetProgress(bar);
        SGRBarPlaceConnect(bar);
    }
}
%end

static SGRBarOptionsWatcher *sg_optionsWatcher;

%group SGRLegacyDuration
%hook _TtC18NowPlaying_BarImpl22DurationViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *duration = ((UIViewController *)self).viewIfLoaded;
    if (sg_durationFollower.duration == duration && [duration isDescendantOfView:sg_container.viewIfLoaded])
        [sg_durationFollower follow:duration glass:sg_cardGlass];
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    SGPlayerBarDrop = ^CGFloat { return sg_inline.transform.ty; };
    SGPlayerBarRow = ^CGRect(UIView *host) {
        CGRect row = SGRTabBarGlassRow(host);
        return !CGRectIsNull(row) || sg_inline ? row : SGRNowPlayingCardFrameIn(host, NULL);
    };
    %init;
    sg_swipe = [SGRBarSwipe new];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRRadioDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        UIViewController *container = sg_container;
        if (container.isViewLoaded) styleNowPlayingBar(container);
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGPageThemeDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
        for (SGRBarText *text in sg_barTexts.allObjects) {
            text.title.textColor = SGRLookNow().barInk ?: SGRBarTextInk(NO);
            text.wrappedTitle.textColor = text.title.textColor;
            text.artists.textColor = artistsInk();
        }
        showPlayerOptions();
        refreshMiniTint();
        [sgr_nowPlayingRoot setNeedsLayout];
    }];
    for (NSString *name in @[SGRKeyMiniTintMode, SGRPlayingColourDidChangeNotification, SGAccentWashDidChangeNotification,
                             UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { refreshMiniTint(); }];
    }
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { settleCard(); }];
    Class duration = NSClassFromString(@"NowPlaying_BarImpl.DurationViewController");
    if (SGBelowiOS26() && duration) {
        %init(SGRLegacyDuration, _TtC18NowPlaying_BarImpl22DurationViewController = duration);
    }
    Class touch = SGFileprivateViewClass("_TtC22NowPlaying_BarPageImplP33_CCC0D2EEA6D4725EECD8965E8C38C86D20TouchPassthroughView", UIView.class);
    if (touch) {
        %init(SGRBarTouchHooks, SGRBarTouchView = touch);
    } else SGLog(@"TouchPassthroughView not found, its hooks are inactive");
    Class chrome = SGFileprivateViewClass("_TtC31ClientChrome_ChromeContainerKitP33_BB570FA113CAEAA6C85B3EBF0D5834A715PassthroughView", UIView.class);
    if (chrome) {
        %init(SGRWideTouch, SGRChromePassthroughView = chrome);
    }
    sg_optionsWatcher = [SGRBarOptionsWatcher new];
    SGAddPlayerStateObserver(sg_optionsWatcher);
    ensureBarActivityObserver();
    sg_showTitles = showTitlesEnabled();
    for (NSString *name in @[SGSimplifyTitlesDidChangeNotification, SGTranslatedTitleDidChangeNotification,
                             SGTitleTranslationSettingsDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            // The next layout places every page after the player has applied its own settings notification.
            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL enabled = showTitlesEnabled();
                if (!enabled && !sg_showTitles) return;
                sg_showTitles = enabled;
                if (!barIsActiveForView(sgr_nowPlayingRoot)) {
                    sg_barNeedsStyle = YES;
                    return;
                }
                [sgr_nowPlayingRoot setNeedsLayout];
            });
        }];
    }
    // Posted on the main thread.
    [NSNotificationCenter.defaultCenter addObserverForName:SGRAccentDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { showPlayerOptions(); }];
    SGRequireClasses(@[
        @"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController",
        @"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController",
        @"_TtCE14Encore_TextKitO16EncoreFoundation6Encore12MarqueeLabel",
        @"_TtC18NowPlaying_BarImpl17InformationCellV2",
    ]);
}
