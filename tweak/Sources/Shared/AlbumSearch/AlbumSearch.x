#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumPage.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/LikedSongs/ArtistList.h"
#import "Shared/LikedSongs/TrackActions.inc"
#import "Shared/LikedSongs/LikedSearch.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumTracks.h"
#import "AlbumSearch.h"

static id<SGPlaybackCommand> playAlbum(NSString *albumURI, NSArray<NSString *> *uris, NSURL *selected) {
    id<SGContextPlayer> player = SGPlayer();
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    if (![player respondsToSelector:@selector(playContext:options:)] ||
        ![trackClass instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) return nil;
    NSURL *album = [NSURL URLWithString:albumURI];
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:uris.count];
    for (NSString *uri in uris) {
        SPTPlayerTrack *track = [[trackClass alloc] initWithURI:[NSURL URLWithString:uri] albumURI:album artistURI:nil andUID:nil];
        if (!track) return nil;
        [tracks addObject:track];
    }
    SPTPlayerContext *context = SGTrackContext(tracks, album);
    SPTPlayOptions *options = SGTrackPlayOptions(selected, NO);
    return context && options ? [player playContext:context options:options] : nil;
}

static BOOL trackList(UIView *view) {
    return [view isKindOfClass:UICollectionView.class] && SGClassNamed(view.superview.class, @"CreativeWorkTemplateListView");
}

static UICollectionView *albumList(UIView *page) {
    static char key;
    return (id)SGFindRemembered(page, &key, ^BOOL(UIView *v) { return trackList(v); });
}

static UIScrollView *albumOverlay(UIView *page) {
    static char key;
    return (id)SGFindRemembered(page, &key, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIScrollView.class] &&
            [v.accessibilityIdentifier isEqual:@"PCFFTabLayoutViewController.overlayScrollView"];
    });
}

static UIControl *trackMenuButton(UICollectionView *list, NSString *uri) {
    NSString *identifier = [SGAlbumQueueButtonPrefix stringByAppendingString:[uri componentsSeparatedByString:@":"].lastObject];
    for (UICollectionViewCell *cell in list.visibleCells) {
        UIControl *button = (id)SGFirstView(cell, ^BOOL(UIView *view) {
            return [view isKindOfClass:UIControl.class] && [view.accessibilityIdentifier isEqual:identifier];
        });
        if (button.enabled) return button;
    }
    return nil;
}

static BOOL openTrackMenu(UIControl *button) {
    if (button.allControlEvents & UIControlEventPrimaryActionTriggered)
        [button sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    else if (button.allControlEvents & UIControlEventTouchUpInside)
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    else return [button accessibilityActivate];
    return YES;
}

static NSArray<UIAction *> *trackActions(SGTrackSearchResults *panel, UIView *page, NSString *albumURI, NSString *uri) {
    __weak SGTrackSearchResults *weak = panel;
    __weak UIView *weakPage = page;
    void (^failed)(void) = ^{
        [SGGlassNotice showIn:weak.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                       detail:nil symbol:@"exclamationmark.circle"];
    };
    NSMutableArray *actions = [NSMutableArray array];
    [actions addObject:[UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
        image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) {
            if (!SGAddTracksToPlaylist(@[uri])) failed();
        }]];
    [actions addObject:[UIAction actionWithTitle:SGL(@"album.search.like", @"Add to Liked Songs")
        image:[UIImage systemImageNamed:@"heart"] identifier:nil handler:^(UIAction *action) {
            if (!SGLikeTrackURI(uri)) failed();
        }]];
    [actions addObject:[UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
        image:[UIImage systemImageNamed:@"text.line.first.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) {
            SGQueueTracksWithConfirmation(@[uri], weak.window);
        }]];
    if (trackMenuButton(albumList(page), uri)) {
        [actions addObject:[UIAction actionWithTitle:SGL(@"settings.album.hide.more.title", @"More options")
            image:[UIImage systemImageNamed:@"ellipsis"] identifier:nil handler:^(UIAction *action) {
                UIView *live = weakPage;
                if ([SGAlbumPageURI(live) isEqual:albumURI] && openTrackMenu(trackMenuButton(albumList(live), uri))) return;
                [SGGlassNotice showIn:weak.window title:SGL(@"album.search.menu_failed", @"Can’t open track options. Try ⋯ next to the track on the album.")
                                     detail:nil symbol:@"exclamationmark.circle"];
            }]];
    }
    return actions;
}

@interface SGAlbumSearch : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIView *page;
@property (nonatomic, strong) UIPanGestureRecognizer *pull;
@property (nonatomic, weak) SGTrackSearchResults *panel;
@end

@implementation SGAlbumSearch
- (void)detach {
    [self.page removeGestureRecognizer:self.pull];
    self.pull = nil;
    [self.panel dismiss];
    [self.panel removeFromSuperview];
}

- (BOOL)coveredByPresentation {
    UIView *host = self.page.superview;
    if (!host || host.window || self.panel.superview != host) return NO;
    for (UIResponder *r = self.page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *controller = (id)r;
        return controller.presentedViewController && !controller.isMovingFromParentViewController && !controller.isBeingDismissed;
    }
    return NO;
}

- (void)update {
    if (!SGEnabled(SGKeyAlbumPullSearch) || (!self.page.window && ![self coveredByPresentation])) {
        if (self.pull) [self detach];
    } else if (!self.pull) {
        // Short releases may not bounce. Measure the finger's travel, not the list's overscroll.
        self.pull = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
        self.pull.cancelsTouchesInView = NO;
        self.pull.delegate = self;
        [self.page addGestureRecognizer:self.pull];
    }
}

- (void)defaultsChanged:(NSNotification *)note {
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGPrefsChanged();
        [weak update];
    });
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (self.panel.superview) return NO;
    UIView *page = self.page;
    UIScrollView *list = nil;
    BOOL header = NO;
    for (UIView *v = touch.view; v && v != page; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) {
            if (!trackList(v)) return NO;
            list = (id)v;
            break;
        }
        if ([v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.Header"] ||
            [v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.Components.UI.CreativeWorkHeader"]) {
            header = YES;
            break;
        }
    }
    if (!header && !list) return NO;
    // The header and the track list are siblings. PCFF scrolls both via a separate overlay.
    UIScrollView *overlay = albumOverlay(page);
    if (!list) list = albumList(page);
    return (overlay || list) && SGSearchScrollDistance(overlay) <= 0 && SGSearchScrollDistance(list) <= 0;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    UIPanGestureRecognizer *pan = (id)gesture;
    CGPoint velocity = [pan velocityInView:self.page];
    return velocity.y > fabs(velocity.x) && SGAlbumPageURI(self.page) != nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (void)pan:(UIPanGestureRecognizer *)pan {
    UIView *page = self.page;
    if (pan.state != UIGestureRecognizerStateEnded || !page.window || self.panel.superview ||
        [pan translationInView:page].y < SGTrackSearchPullDistance || !SGEnabled(SGKeyAlbumPullSearch)) return;
    NSString *albumURI = SGAlbumPageURI(page);
    NSString *path = SGSpotifyAlbumMetadataPath(albumURI);
    if (!path) return;
    SGTrackSearchResults *panel = [SGTrackSearchResults new];
    self.panel = panel;
    __weak UIView *weakPage = page;
    if (!SGFlag(SGKeyArtistSearchPinned, NO))
        [panel followAlbumOverlay:albumOverlay(page) list:albumList(page)];
    __weak SGTrackSearchResults *weak = panel;
    panel.albumMenu = ^NSArray<UIAction *> *(NSString *uri) {
        return trackActions(weak, weakPage, albumURI, uri);
    };
    [panel showOn:page playAlbumTrack:^BOOL(NSArray<NSString *> *tracks, NSURL *selected) {
        if (!weakPage.window || ![SGAlbumPageURI(weakPage) isEqual:albumURI]) return NO;
        void (^failed)(NSError *) = ^(NSError *error) {
            UIWindow *window = weakPage.window;
            if (window) [SGGlassNotice showIn:window title:SGL(@"settings.localmusic.failed", @"Spotify could not play this.")
                                       detail:nil symbol:@"exclamationmark.circle"];
        };
        id<SGPlaybackCommand> task = playAlbum(albumURI, tracks, selected);
        if (!task) { failed(nil); return NO; }
        if ([task respondsToSelector:@selector(addErrorCallback:on:)]) [task addErrorCallback:failed on:dispatch_get_main_queue()];
        return YES;
    }];
    panel.cancelRequest = SGSpotifyMetadataRequest(path, nil, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableArray *tracks = [NSMutableArray array];
        NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
        BOOL valid = !error && status == 200 && SGSpotifyVisitAlbum(data, ^BOOL(NSString *uri, NSString *title, NSUInteger number) {
            [tracks addObject:uri];
            if (title.length) metadata[uri] = @[title, @""];
            return YES;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            SGTrackSearchResults *live = weak;
            if (!live.cancelRequest) return;
            live.cancelRequest = nil;
            if (![SGAlbumPageURI(weakPage) isEqual:albumURI]) { [live dismiss]; return; }
            [live setTracks:valid ? tracks : nil metadata:metadata];
        });
    });
}
@end

%hook _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView
- (void)didMoveToWindow {
    %orig;
    static char key;
    UIView *page = (UIView *)self;
    SGAlbumSearch *search = objc_getAssociatedObject(page, &key);
    if (!page.window) {
        [search update];
        if (search.pull) return;
        search.page = nil;
        if (search) [NSNotificationCenter.defaultCenter removeObserver:search];
        objc_setAssociatedObject(page, &key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!search) {
        search = [SGAlbumSearch new];
        search.page = page;
        [NSNotificationCenter.defaultCenter addObserver:search selector:@selector(defaultsChanged:)
            name:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults];
        objc_setAssociatedObject(page, &key, search, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [search update];
}
%end
