#import <Foundation/Foundation.h>

@class UIImage;
enum { SGMetadataShow = 11 };
NSString *SGShowCoverIn(NSData *reply, NSString *showURI);
void SGSpotifyShowCover(NSString *showURI, void (^done)(UIImage *cover));
