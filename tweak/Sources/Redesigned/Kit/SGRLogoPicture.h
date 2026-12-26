#import "Shared/ArtworkManager/SGArtworkStudio.h"

// Read on the logo media queue. An untimed multi-page picture is a still.
@interface SGRLogoFrames : NSObject
@property (nonatomic, readonly) NSArray<NSNumber *> *delays;
@property (nonatomic, readonly) CGRect ink;
@property (nonatomic, readonly) BOOL clear;
@property (nonatomic, readonly) UIImage *poster;
+ (instancetype)readPick:(NSURL *)file progress:(NSProgress *)progress error:(NSError **)error;
- (UIImage *)frameAt:(NSUInteger)index;
@end

BOOL SGRLogoHasTransparency(UIImage *image);
UIImage *SGRLogoCrop(UIImage *image, CGRect trim, UIColor *color);

// Only the extra, non-destructive controls. The Studio continues to own the master, design and scale.
@interface SGRLogoLook : NSObject
@property (nonatomic) CGRect trim;
@property (nonatomic) UIColor *color;
@property (nonatomic) CGFloat place, size;
@property (nonatomic) SGRLogoFrames *frames;
@property (nonatomic, readonly) BOOL active;
+ (instancetype)readAt:(NSURL *)folder;
- (BOOL)writeTo:(NSURL *)folder error:(NSError **)error;
@end

NSURL *SGRLogoFolder(NSString *revision);
// Main thread. Studio assigns an album master revision inside SGArtworkSave.
NSString *SGRAlbumLogoLookID(NSString *uri, NSString *master);
BOOL SGRSaveAlbumLogo(NSString *uri, NSString *expectedMaster, NSString *title, NSString *artist,
                      SGArtworkDesign design, NSData *png, NSString *lookID, NSError **error);
void SGRWatchLogoRemovals(void);
void SGRReserveLogoRevision(NSString *revision);
void SGRFinishLogoRevision(NSString *revision, BOOL committed);
UIImage *SGRLogoRender(UIImage *master, SGRLogoLook *look, SGArtworkDesign design, CGRect *ink,
                       SGArtistLogoAdjustments *adjustments, UIColor *accent);
