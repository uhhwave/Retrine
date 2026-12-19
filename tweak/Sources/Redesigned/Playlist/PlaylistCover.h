#import <UIKit/UIKit.h>

extern NSNotificationName const SGRPlaylistCoverChanged;
NSURL *SGRPlaylistCoverFile(NSString *uri);
NSURL *SGRPlaylistCoverStill(NSURL *file);
BOOL SGRPlaylistCoverMenu(UIView *hero, NSString *uri);
void SGRPlaylistImportCover(NSString *uri, NSItemProvider *provider, void (^done)(NSError *));
BOOL SGRPlaylistRemoveCover(NSString *uri, NSError **error);
