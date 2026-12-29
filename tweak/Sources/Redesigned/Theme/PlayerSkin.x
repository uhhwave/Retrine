#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Gestures/Gestures.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/VitrineDJ/PlayerQueue.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "PlayerSkin.h"
#import "SkinStyles.h"

static NSString *const kListIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
// The pages were laid out for an upright iPhone.
static const CGFloat kWidest = 500;
static char kSkinKey;

static SGRPlayerStyle sg_style;
static __weak SGRSkinView *sg_skin;
static BOOL sg_following;

BOOL SGRPlayerSkinShowing(void) {
    return sg_skin.showing;
}

static UIView *spotifyControl(UIView *list, NSString *identifier) {
    static NSMutableDictionary<NSString *, NSMutableData *> *keys;   // a cache key each, SGRFindByIdentifier's
    if (!keys) keys = [NSMutableDictionary dictionary];
    NSMutableData *key = keys[identifier] ?: (keys[identifier] = [NSMutableData dataWithLength:1]);
    if ([identifier isEqualToString:@"now-playing-minimize-button"]) {
        return SGRFindByIdentifier(list, identifier, key.bytes) ?: spotifyControl(list, @"mobile-nowplaying-close-button");
    }
    return SGRFindByIdentifier(list, identifier, key.bytes);
}

// Sideways the player is a window of its own (Player/PlayerLandscape.x) with its own look, which no style changes. The list
// under it stays upright, so the style is still in place, its motion and clocks held, when the phone turns back.
static BOOL wanted(UIView *list) {
    SPTPlayerState *state = SGPlayerState();
    NSString *playing = SGURIString(state.track.URI);
    CGSize size = list.bounds.size;
    return SGRPlayerStylesFitDevice()
        && ([playing hasPrefix:@"spotify:track:"] || [playing hasPrefix:@"spotify:local:"])
        && size.width > 0 && size.width < kWidest && size.width < size.height
        && !SGRPlayerPageOpen() && !SGRPlayerVideoShowing() && !SGIsDJSession(state)
        && ![SGURIString(state.contextURI) hasPrefix:SGDJMark];
}

static UIScrollView *playerList(void) {
    for (UIView *view = SGRPlayerSpotifyView(); view; view = view.superview) {
        if ([view isKindOfClass:UIScrollView.class] && [view.accessibilityIdentifier isEqual:kListIdentifier])
            return (UIScrollView *)view;
    }
    return nil;
}

BOOL SGRPlayerSkinFits(void) {
    return wanted(playerList());
}

static UIViewController *presentedOver(UIView *view) {
    Class container = SGClassOnce(NSClassFromString(@"_TtC23NowPlaying_ViewPageImpl26NowPlayingOverlayContainer"));
    for (UIResponder *owner = view; owner; owner = owner.nextResponder) {
        if ([owner isKindOfClass:container]) return (UIViewController *)owner;
    }
    return nil;
}

// Spotify's own page of controls is still under a style. VoiceOver passes it by while the style shows; the cards below it
// stay in the list for it.
static void silence(SGRSkinView *skin) {
    for (UIView *view in skin.superview.subviews) {
        if (SGClassEndsWith(view.class, @"SupplementaryItemView") && view.accessibilityElementsHidden != skin.showing) view.accessibilityElementsHidden = skin.showing;
    }
}

static void show(SGRSkinView *skin, BOOL shown, SGRSkinView *retire) {
    if (skin.showing == shown) {
        [retire removeFromSuperview];
        return;
    }
    BOOL animated = skin.window && !SGRPlayerIsTransitioning();
    if (shown) {
        if (skin.hidden) skin.alpha = animated ? 0 : 1;
        skin.hidden = NO;
    }
    skin.showing = shown;
    silence(skin);
    void (^change)(void) = ^{ skin.alpha = shown ? 1 : 0; };
    void (^done)(BOOL) = ^(BOOL finished) {
        if (!skin.showing && skin.alpha == 0) skin.hidden = YES;
        [retire removeFromSuperview];
    };
    if (animated) SGRAnimate(SGRMotionFade, change, done);
    else { change(); done(YES); }
    // What moves behind the player stops under it: the field, and the clip and the visualizer, which ask again when
    // this is posted (they already do for a window that covers them).
    SGRPlayerHoldField();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    [presentedOver(skin) setNeedsStatusBarAppearanceUpdate];
    if (animated && !sg_following && !SGRPlayerLandscapeCovers(skin.window)) UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
}

void SGRPlayerSkinUpdate(void) {
    SGRSkinView *skin = sg_skin;
    if (!skin.superview) return;
    show(skin, wanted(skin.superview), nil);
    if (skin.showing) [skin refresh];
}

UIAction *SGRPlayerSkinDeviceItem(void) {
    // The sideways player opens the same menu and has a button for it.
    if (!sg_skin.showing || SGRPlayerLandscapeCovers(sg_skin.window) || (sg_style != SGRPlayerStylePrint && sg_style != SGRPlayerStyleRecord)) return nil;
    return [UIAction actionWithTitle:SGL(@"settings.home.pill.devices", @"Devices") image:[UIImage systemImageNamed:@"hifispeaker"] identifier:SGRMenuStyleDevice handler:^(UIAction *action) {
        [sg_skin fire:@"Components.ConnectButtonOutputSwitcher"];
    }];
}

static SGRSkinView *make(void) {
    switch (sg_style) {
        case SGRPlayerStylePrint: return [SGRSkinPrint new];
        case SGRPlayerStyleRecord: return [SGRSkinRecord new];
        case SGRPlayerStyleHandheld: return [SGRSkinHandheld new];
        case SGRPlayerStyleWater: return [SGRSkinWater new];
        case SGRPlayerStyleAmp: return [SGRSkinAmp new];
        case SGRPlayerStyleMedia9: return [SGRSkinMedia9 new];
        case SGRPlayerStyleMedia11: return [SGRSkinMedia11 new];
        case SGRPlayerStyleStandard: break;
    }
    return nil;
}

static void place(UIScrollView *list) {
    if (!list) return;
    SGRSkinView *skin = objc_getAssociatedObject(list, &kSkinKey);
    SGRSkinView *retire = nil;
    if (skin && skin.tag != sg_style) {
        objc_setAssociatedObject(list, &kSkinKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (sg_skin == skin) sg_skin = nil;
        skin.userInteractionEnabled = NO;
        skin.accessibilityElementsHidden = YES;
        if (sg_style == SGRPlayerStyleStandard) {
            show(skin, NO, skin);
            return;
        }
        skin.showing = NO;
        retire = skin;
        skin = nil;
    }
    if (sg_style == SGRPlayerStyleStandard) return;
    if (!skin) {
        skin = make();
        skin.tag = sg_style;
        skin.hidden = YES;
        __weak UIView *weakList = list;
        skin.spotify = ^UIView *(NSString *identifier) {
            UIView *strong = weakList;
            return strong ? spotifyControl(strong, identifier) : nil;
        };
        objc_setAssociatedObject(list, &kSkinKey, skin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign player style: %@ made", skin.class);
    }
    sg_skin = skin;
    CGRect frame = {{0, -list.adjustedContentInset.top}, list.bounds.size};
    if (!CGRectEqualToRect(skin.frame, frame)) skin.frame = frame;
    // In a language read from right to left the list is a mirror, and turns only its own cells back.
    BOOL mirror = [list convertPoint:CGPointMake(1, 0) toView:nil].x < [list convertPoint:CGPointZero toView:nil].x;
    if (mirror != (skin.transform.a < 0)) skin.transform = CGAffineTransformMakeScale(mirror ? -1 : 1, 1);
    if (skin.superview != list) [list addSubview:skin];
    else if (list.subviews.lastObject != skin) [list bringSubviewToFront:skin];
    SGGestureAttach(skin);   // the double tap is on the cover, which is under a style
    show(skin, wanted(list), retire);
    silence(skin);
}

@interface SGRSkinWatcher : NSObject <SGPlayerStateObserver>
@end
@implementation SGRSkinWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state { SGRPlayerSkinUpdate(); }
@end

%group SGRPlayerSkinHooks
%hook _TtC21NowPlaying_ScrollImpl23NPVScrollViewController
- (void)viewDidLayoutSubviews {
    %orig;
    static char kListKey;
    UIView *list = SGRFindByIdentifier(((UIViewController *)self).view, kListIdentifier, &kListKey);
    if ([list isKindOfClass:UIScrollView.class]) place((UIScrollView *)list);
}
%end

// Saving a song changes the button and tells nobody the mod listens to.
%hook UIButton
- (void)setSelected:(BOOL)selected {
    %orig;
    SGRSkinView *skin = sg_skin;
    if (skin.showing && [self.accessibilityIdentifier isEqualToString:@"Components.UI.AddToButton"] && [self isDescendantOfView:skin.superview]) [skin likeChanged];
}
%end

%hook _TtC23NowPlaying_ViewPageImpl26NowPlayingOverlayContainer
// Spotify presents the player over the app, whose own controllers keep deciding the status bar without this.
- (BOOL)modalPresentationCapturesStatusBarAppearance {
    if (sg_style == SGRPlayerStyleStandard) return %orig;
    return YES;
}
- (UIStatusBarStyle)preferredStatusBarStyle {
    if (sg_style == SGRPlayerStyleStandard) return %orig;
    SGRSkinView *skin = sg_skin;
    // While the player is on its way the app shows behind the status bar.
    return skin.showing && skin.isLight && !SGRPlayerIsTransitioning() ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent;
}
- (UIViewController *)childViewControllerForStatusBarStyle {
    if (sg_style == SGRPlayerStyleStandard) return %orig;
    return nil;
}
%end
%end

static void readStyle(void) {
    sg_style = SGRPlayerStylePicked();
    static SGRSkinWatcher *watcher;
    if (watcher || sg_style == SGRPlayerStyleStandard) return;
    watcher = [SGRSkinWatcher new];
    SGAddPlayerStateObserver(watcher);
    void (^statusBar)(id) = ^(id owner) { [presentedOver(sg_skin) setNeedsStatusBarAppearanceUpdate]; };
    SGRObservePlayerTransition(watcher, statusBar);
    %init(SGRPlayerSkinHooks);
    SGRequireClasses(@[@"_TtC21NowPlaying_ScrollImpl23NPVScrollViewController", @"_TtC23NowPlaying_ViewPageImpl26NowPlayingOverlayContainer"]);
}

void SGRPlayerSkinFollowStyle(void) {
    if (!SGRedesignedUI() || !SGRPlayerStylesFitDevice()) return;
    readStyle();
    sg_following = YES;
    place(playerList());
    sg_following = NO;
}

%ctor {
    if (!SGRedesignedUI() || !SGRPlayerStylesFitDevice()) return;
    readStyle();
}
