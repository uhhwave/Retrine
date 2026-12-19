#import "SGArtistIdentity.h"
#import "Core/SGViewTree.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <objc/message.h>

@interface SGArtistHeaderField : NSObject
+ (NSString *)uri:(id)header;
@end

NSString *SGArtistIdentity(UIView *header) {
    if (!header) return nil;
    __block NSString *artist;
    __block BOOL conflict = NO;
    void (^consider)(id) = ^(id value) {
        if ([value isKindOfClass:NSURL.class]) value = [value absoluteString];
        if (!SGSpotifyValidURI(value, @"artist")) return;
        if (artist && ![artist isEqual:value]) conflict = YES;
        artist = value;
    };
    for (UIResponder *r = header.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        for (NSString *key in @[@"spt_pageURI", @"URI"]) {
            SEL selector = NSSelectorFromString(key);
            if (SGWGMethodMatches(class_getInstanceMethod(object_getClass(r), selector), "@", @[]))
                consider(((id (*)(id, SEL))objc_msgSend)(r, selector));
        }
    }
    consider([SGArtistHeaderField uri:header]);
    SGForEachView(header, ^(UIView *view) {
        NSString *identifier = view.accessibilityIdentifier;
        if ([identifier hasPrefix:SGAlbumQueueButtonPrefix])
            consider([@"spotify:artist:" stringByAppendingString:[identifier substringFromIndex:SGAlbumQueueButtonPrefix.length]]);
    });
    return conflict ? nil : artist;
}
