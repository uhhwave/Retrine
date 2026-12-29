// A local file's own cover where the native player shows Spotify's placeholder (Shared/LocalFiles/
// LocalCover.m finds it). Spotify's player keeps a list of covers scrolled sideways, a cell per track in
// the queue (Native/Player/Player.x), and the cell under the list's middle is the one playing; the cover
// is the largest image view in it, 354pt across, with a 64pt glyph standing in while it has no picture.
// The cover fills an empty view; a metadata thumbnail may upgrade our provisional system artwork.
// A cover-tilt view outside the list (the cover inspected full screen) gets the same.
//
// A picture of the mod's is remembered with the track it was put in for, so a cell reused for another
// track loses it, and Spotify's own picture, once it comes, is never replaced.
#import "Core/SGCore.h"
#import "Headers/SPTPlayer.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/PlayerState.h"
#import "LocalCoverFill.h"
#import "Native/Player/FrontCover.h"

static __weak UIScrollView *sg_list;
static NSHashTable<UIView *> *sg_tilts;
// The player can replace the shared lookup before we get a chance to clear the previous fallback.
static NSMapTable<UIView *, UIImageView *> *filled;

static void clearCover(UIView *root) {
    SGLocalCoverClear([filled objectForKey:root]);
    [filled removeObjectForKey:root];
}

static void fillCover(UIView *root) {
    BOOL local = SGLocalFileIs(SGURIString(SGPlayerState().track.URI));
    UIImageView *view = local ? SGNativeCoverImage(root) : nil;
    UIImageView *previous = [filled objectForKey:root];
    if (previous && previous != view) clearCover(root);
    if (!view) return;
    SGLocalCoverFill(view);
    if (objc_getAssociatedObject(view, &imageKey)) {
        if (!filled) filled = [NSMapTable weakToWeakObjectsMapTable];
        if (previous != view) [filled setObject:view forKey:root];
    } else if (previous == view) [filled removeObjectForKey:root];
}

static void fillFront(UIScrollView *list) {
    UIView *cell = SGNativeFrontCell(list);
    if (!SGNativeIsCoverCell(cell)) return;
    sg_list = list;
    fillCover(cell);
}

static void reuseCover(UIView *cell) {
    clearCover(cell);
    SGNativeForgetCover(cell);
}

// The track changing, or the now playing info catching up with it a moment later, lays nothing out. The
// retries below cover the first seconds; artwork arriving after them is announced by LocalCover.m when the
// now playing info changes, which coverLoaded: answers.
@interface SGLocalCoverWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGLocalCoverWatcher
- (void)coverLoaded:(NSNotification *)note {
    if (![note.object isEqual:SGURIString(SGPlayerState().track.URI)]) return;
    UIScrollView *list = sg_list;
    if (list.window) fillFront(list);
    for (UIView *tilt in sg_tilts) if (tilt.window) [tilt setNeedsLayout];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    for (NSNumber *delay in @[@0, @1.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIScrollView *list = sg_list;
            if (list.window) fillFront(list);
        });
    }
}
@end

%hook _TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView
- (void)layoutSubviews {
    %orig;
    fillFront((UIScrollView *)self);
}
%end

%hook _TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl
- (void)prepareForReuse {
    reuseCover((UIView *)self);
    %orig;
}
%end

%hook _TtC28NowPlaying_ContentLayersImpl22LegacyCoverArtCellImpl
- (void)prepareForReuse {
    reuseCover((UIView *)self);
    %orig;
}
%end

%hook _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView
- (void)layoutSubviews {
    %orig;
    UIView *tilt = (UIView *)self;
    if (tilt.bounds.size.width < SGNativeCoverMinWidth) return;
    // In the list the front cell is the list's to fill; elsewhere, only inside the player, since album
    // pages show their covers in the same view.
    BOOL player = NO;
    for (UIView *view = tilt.superview; view; view = view.superview) {
        if (SGNativeIsCoverCell(view)) return;
        player = player || SGClassNamed(view.class, @"NowPlaying");
    }
    if (player) {
        if (!sg_tilts) sg_tilts = [NSHashTable weakObjectsHashTable];
        [sg_tilts addObject:tilt];
        fillCover(tilt);
    }
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
    static SGLocalCoverWatcher *watcher;
    watcher = [SGLocalCoverWatcher new];
    SGAddPlayerStateObserver(watcher);
    [NSNotificationCenter.defaultCenter addObserver:watcher selector:@selector(coverLoaded:)
        name:SGLocalFileFallbackCoverDidChangeNotification object:nil];
    SGRequireClasses(@[
        @"_TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView",
        @"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView",
        @"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl",
    ]);
}
