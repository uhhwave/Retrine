#import <UIKit/UIKit.h>

@interface SGRPlaylistEditSheet : NSObject
+ (void)presentForURI:(NSString *)uri
          spotifyName:(NSString *)spotifyName
   spotifyDescription:(NSString *)spotifyDescription
               anchor:(UIView *)anchor
     nativeEditAction:(dispatch_block_t)nativeEditAction;
@end

void SGRPlaylistSaveEdit(NSString *uri, NSString *name, NSString *description);
void SGRPlaylistClearEdit(NSString *uri);
void SGRPlaylistPresentEditSheet(NSString *uri, NSString *spotifyName, NSString *spotifyDescription,
                                 UIView *anchor, dispatch_block_t nativeEditAction);

// Safe dynamic launcher so standalone harnesses that don't link PlaylistEditSheet.m still link cleanly.
static inline void SGRPlaylistOpenEditSheet(NSString *uri, NSString *spotifyName, NSString *spotifyDescription,
                                            UIView *anchor, dispatch_block_t nativeEditAction) {
    Class sheet = NSClassFromString(@"SGRPlaylistEditSheet");
    if (sheet) [sheet presentForURI:uri spotifyName:spotifyName spotifyDescription:spotifyDescription anchor:anchor nativeEditAction:nativeEditAction];
}
