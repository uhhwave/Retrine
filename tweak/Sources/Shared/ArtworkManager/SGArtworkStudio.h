#import <UIKit/UIKit.h>
#import "Shared/AnimatedArtwork/SGArtistLogos.h"

#define SGKeyArtworkDesigns @"spotifyglass.artwork.designs"
#define SGArtworkStudioChanged @"app.retrine.artworkStudio.changed"

typedef NS_ENUM(NSInteger, SGArtworkKind) {
    SGArtworkAll, SGArtworkCover, SGArtworkAlbumLogo, SGArtworkArtistLogo
};
typedef NS_ENUM(NSInteger, SGArtworkEffect) {
    SGArtworkOriginal, SGArtworkShadow, SGArtworkGlow, SGArtworkGlass, SGArtworkVignette, SGArtworkMonochrome, SGArtworkWhiteLogo
};
typedef struct {
    CGFloat x, y, scale;
    SGArtworkEffect effect;
} SGArtworkDesign;
static const CGFloat SGArtworkMinScale = 0.5, SGArtworkMaxScale = 2;
static const SGArtworkDesign SGArtworkDefault = {0.5, 0.5, 1, SGArtworkOriginal};
SGArtworkDesign SGArtworkClamp(SGArtworkDesign design);
NSString *SGArtworkEffectName(SGArtworkEffect effect);
UIImage *SGArtworkRender(UIImage *image, SGArtworkDesign design, CGFloat maxPixels, BOOL cover);
CIImage *SGArtworkMonochromeImage(CIImage *source);
UIImage *SGArtworkRenderLogo(UIImage *image, SGArtworkDesign design, CGRect *ink,
                             SGArtistLogoAdjustments *adjustments, UIColor *accent, CGFloat thumbnailPixels);
UIImage *SGArtworkOverlay(SGArtworkEffect effect, CGSize size);

// Main thread. The portable snapshot never contains a file name or image data.
BOOL SGArtworkValidDesigns(id designs);
NSDictionary *SGArtworkDesigns(NSError **error);
BOOL SGArtworkRestore(NSDictionary *designs, NSError **error);
NSDictionary *SGArtworkRecord(SGArtworkKind kind, NSString *uri);
SGArtworkDesign SGArtworkReadDesign(NSDictionary *record);
BOOL SGArtworkSave(SGArtworkKind kind, NSString *uri, NSString *title, NSString *artist,
                   SGArtworkDesign design, NSData *normalizedLogo, NSError **error);
void SGArtworkSaveArtist(SGArtistLogoEdit *edit, NSString *name, NSURL *replacement, NSProgress *progress,
                         SGArtistLogoAdjustments adjustments, SGArtworkDesign design, void (^done)(NSError *));
BOOL SGArtworkDeleteArtists(NSSet<NSString *> *uris, BOOL all, NSError **error);
BOOL SGArtworkForget(SGArtworkKind kind, NSArray<NSString *> *uris, NSError **error);
NSDictionary<NSString *, NSString *> *SGAlbumLogoRevisions(NSError **error);
void SGAlbumLogoRead(NSString *uri, void (^done)(UIImage *image));
