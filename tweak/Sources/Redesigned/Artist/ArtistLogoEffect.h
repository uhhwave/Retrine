// The effect an artist's logo is drawn through, and the Metal view that draws it. The shaders are Retrine's own, one
// small library compiled on the device the first time an effect is about to show and kept for the life of the app;
// nothing is fetched. Where Metal or the compile is not there, `drawn` is never called and the plain logo stays.
//
// The view draws the picture it is given inside the picture's own shape, plus SGRLogoEffectMargin around it for an
// effect that glows. It draws one frame when something it shows changed, and runs a clock only while `moves` and
// `shown` are YES, motion is neither reduced nor held (SGRReduceMotion) and there is something to move: an effect that
// drifts, or the device's tilt. Nothing is encoded, and no clock or sensor runs, while the app is not active.
//
// Threading: main thread only; pictures are prepared and drawables waited for off it.
#import <UIKit/UIKit.h>

// Stored by index under SGRKeyArtistLogoEffect: append, never reorder.
typedef NS_ENUM(NSInteger, SGRLogoEffect) {
    SGRLogoEffectOff,
    SGRLogoEffectSheen,
    SGRLogoEffectChrome,
    SGRLogoEffectGold,
    SGRLogoEffectHolographic,
    SGRLogoEffectNeon,
    SGRLogoEffectGlass,
    SGRLogoEffectEmboss,
    SGRLogoEffectRainbow,
    SGRLogoEffectSparkle,
    SGRLogoEffectPearl,
    SGRLogoEffectLiquidGlass,
    SGRLogoEffectTitanium,
    SGRLogoEffectPrism,
    SGRLogoEffectCount,
};
// The effect picked in Mod Settings; Off for an index this version does not know.
SGRLogoEffect SGRArtistLogoEffect(void);
// An album's title logo: the artist pick while SGRKeyAlbumLogoEffect (Album.h) is on, else Off.
SGRLogoEffect SGRAlbumLogoEffect(void);
// Every effect's name, in SGRLogoEffect's order, Off first.
NSArray<NSString *> *SGRLogoEffectNames(void);
// Whether the effect goes on by itself with no tilt to follow.
BOOL SGRLogoEffectDrifts(SGRLogoEffect effect);
// The room it needs around the picture, in points.
CGFloat SGRLogoEffectMargin(SGRLogoEffect effect);

@class SGRHeaderInfo;
// ArtistLogoEffectHost.m: `effect` over the logo `info` shows, now or later, following SGRKeyArtistLogoTilt; Off, or a
// logo that moves on its own, makes nothing. The artist header's pass is SGRArtistLogoEffectApply, with the artist pick.
void SGRLogoEffectApply(SGRHeaderInfo *info, SGRLogoEffect effect);
void SGRArtistLogoEffectApply(SGRHeaderInfo *info);

@interface SGRLogoEffectView : UIView
@property (nonatomic) SGRLogoEffect effect;
// In sight, as its owner sees it; NO draws nothing.
@property (nonatomic) BOOL shown;
@property (nonatomic) BOOL moves;
@property (nonatomic) BOOL tilts;
// A picture's first frame has been drawn: from here on the view can stand in for it.
@property (nonatomic, copy) dispatch_block_t drawn;
// `image` filling `frame`, cut to `room`, both in the view's bounds. `ink` replaces the picture's colors, nil keeps
// them; `paper` is a light page behind it, which the effects are darkened for.
- (void)showImage:(UIImage *)image frame:(CGRect)frame room:(CGRect)room ink:(UIColor *)ink paper:(BOOL)paper;
@end
