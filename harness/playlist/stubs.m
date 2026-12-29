#import "../shared/redesigned-page-stubs.m"
#import "../shared/no-music-spectrum.h"
#import "../album/motion-player-double.h"
#import "Shared/ArtistProfile/SGArtistProfileStore.h"

NSNotificationName const SGArtistProfileDidChange = @"SGArtistProfileDidChange";
NSNotificationName const SGAccountDidChange = @"SGAccountDidChange";
static SGArtistProfile *fixtureProfile;
@interface SGArtistProfile ()
@property (nonatomic, strong, readwrite) UIImage *poster;
@end
@implementation SGArtistProfile
+ (NSArray *)artistsForAccount:(SGAccountScope *)scope { return nil; }
+ (UIImage *)avatarForArtist:(NSString *)uri account:(SGAccountScope *)scope { return nil; }
+ (instancetype)forArtist:(NSString *)uri {
    return [uri isEqual:@"spotify:artist:1Xyo4u8uXC1ZmMpatF05PJ"] ? fixtureProfile : nil;
}
@end

void SetPlaylistArtistPoster(UIImage *poster) {
    fixtureProfile = poster ? [SGArtistProfile new] : nil;
    fixtureProfile.poster = poster;
}

#ifndef SGR_ROWS_THEME
UIColor *SGRThemeBackgroundSource(UIView *view, CGColorRef displayed) { return nil; }
#else
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Kit/SGRField.h"
#include "gen/theme-palette.inc"
static BOOL painting;
static UIColor *lyricsBackdrop(void) { return nil; }
UIColor *SGRLookSourceInk(UIColor *color) { return color; }
BOOL SGRAccentIsToken(UIColor *color) { return NO; }
#include "gen/theme-background.inc"
#include "gen/theme-setter.inc"

void bindShapes(NSArray<UIView *> *shapes, SGRThemePalette *palette) {
    painting = YES;
    if (palette) bindings = [NSMapTable weakToWeakObjectsMapTable];
    for (UIView *shape in shapes) {
        if (palette) {
            SGRThemePaint *paint = [SGRThemePaint new];
            paint.palette = palette;
            captureBackground(paint, shape.backgroundColor);
            setBinding(shape, paint);
            shape.backgroundColor = background(paint);
        } else {
            shape.backgroundColor = [bindings objectForKey:shape].background;
            setBinding(shape, nil);
        }
    }
    painting = NO;
}
#endif

NSURL *SGDataRoot(NSSearchPathDirectory directory) {
    return [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
}
CGFloat SGMotionPixels(void) { return 360; }
void (^pendingPlaylistPoster)(UIImage *);
void SGMotionPoster(NSURL *file, void (^done)(UIImage *)) {
    pendingPlaylistPoster = [done copy];
}

// Shared/AlbumQueue/AlbumQueueMenu.x: the ⋯ menu's album queue is a part of a native menu, not of the page.
void SGAlbumQueueMarkSource(UIView *view) {}
UIView *SGRArtistPageOf(UIView *view) { return nil; }
CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) { return CGRectNull; }
UIView *SGRInlineGlassSource(CGFloat *shift) { return nil; }
void SGRRowPlaceMore(UIView *row, UIView *title) {}
BOOL SGRPlaylistSelecting(UIView *chip) { return ((UIControl *)chip).selected; }
UIView *SGRPlaylistSelectHost(UIView *tile) { return nil; }

// SGPageStyle.m: the cover viewer is presented over whatever is on top of the harness's window.
UIViewController *SGTopController(void) {
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIViewController *top = scene.windows.firstObject.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}
