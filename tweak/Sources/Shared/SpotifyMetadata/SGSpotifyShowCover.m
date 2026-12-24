#import <UIKit/UIKit.h>
#import "SGShowCover.h"
#import "SGSpotifyMetadata.h"
#import "SGSpotifyAlbumIdentity.h"

void SGSpotifyShowCover(NSString *showURI, void (^done)(UIImage *cover)) {
    if (!SGSpotifyValidURI(showURI, @"show")) { done(nil); return; }
    static NSCache<NSString *, UIImage *> *kept;
    if (!kept) {
        kept = [NSCache new];
        kept.countLimit = 10;
    }
    UIImage *known = [kept objectForKey:showURI];
    if (known) {
        done(known);
        return;
    }
    void (^finish)(UIImage *) = ^(UIImage *cover) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (cover) [kept setObject:cover forKey:showURI];
            done(cover);
        });
    };
    NSData *body = SGSpotifyExtensionRequest(@[showURI], @[@(SGMetadataShow)]);
    SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *failure) {
        NSString *picture = status == 200 ? SGShowCoverIn(data, showURI) : nil;
        if (!picture) {
            finish(nil);
            return;
        }
        NSURL *url = [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:picture]];
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *bytes, NSURLResponse *response, NSError *error) {
            finish(bytes ? [[UIImage imageWithData:bytes] imageByPreparingForDisplay] : nil);
        }] resume];
    });
}
