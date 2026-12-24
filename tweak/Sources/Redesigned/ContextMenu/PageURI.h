#import "Shared/ContextMenu/SGMenuPageURI.h"
#import "Shared/ContextMenu/SGFolderMenu.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static inline UIView *SGRFolderMenuButton(UIViewController *sheet) {
    UIView *button = SGFolderMenuSource(sheet);
    return [button.accessibilityIdentifier isEqual:SGFolderHeaderIdentifier] ? button : nil;
}

static inline NSString *SGRCreativeWorkURI(UIView *page) {
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *uri = SGRPageURI(r, @"spt_pageURI") ?: SGRPageURI(r, @"URI");
        if ([uri hasPrefix:@"spotify:show:"] || [uri isEqual:@"spotify:local-files"] || SGSpotifyValidURI(uri, @"album")) return uri;
    }
    return nil;
}
