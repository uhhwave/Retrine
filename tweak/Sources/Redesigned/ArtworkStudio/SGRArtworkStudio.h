#import "Shared/ArtworkManager/SGArtworkStudio.h"

@class SGRHeaderInfo;
UIViewController *SGRArtworkManager(void);
UIViewController *SGRFolderCoverManager(void);
void SGROpenAlbumStudio(UIViewController *owner, NSString *uri, NSString *album, NSString *artist, SGArtworkKind kind);
void SGREditSavedArtistLogo(UIViewController *owner, NSString *uri, NSString *name);
void SGRBindAlbumLogo(SGRHeaderInfo *info, NSString *uri, NSString *title, NSString *artist);
UIImage *SGRDesignCover(UIImageView *view, NSString *uri, UIImage *source);
void SGRDesignMotion(CALayer *motion, NSString *uri);
