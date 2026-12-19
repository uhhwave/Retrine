#import <UIKit/UIKit.h>

@interface SGAlbumQueuePage : NSObject
+ (NSString *)albumURI:(id)controller;
@end

static inline NSString *SGAlbumPageURI(UIView *page) {
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *uri = [SGAlbumQueuePage albumURI:r];
        if (uri) return uri;
    }
    return nil;
}
