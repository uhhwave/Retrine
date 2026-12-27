#import <UIKit/UIKit.h>

void SGObserveArtistImages(void (^update)(UIImageView *, NSString *));
void SGBindStatsArtist(UICollectionViewCell *cell, NSString *uri);

static inline NSString *SGArtistPortraitKey(NSString *identifier) {
    const NSUInteger fileIDLength = 40;
    if (identifier.length > fileIDLength) {
        unichar delimiter = [identifier characterAtIndex:fileIDLength];
        if (delimiter != '?' && delimiter != '#') return nil;
        identifier = [identifier substringToIndex:fileIDLength];
    }
    if (identifier.length != fileIDLength || ![identifier hasPrefix:@"ab676161"]) return nil;
    for (NSUInteger i = 8; i < identifier.length; i++) {
        unichar c = [identifier characterAtIndex:i];
        if (!(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f')) return nil;
    }
    return [identifier substringFromIndex:16];
}
