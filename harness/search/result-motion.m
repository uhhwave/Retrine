#import "Redesigned/Kit/SGRRestingCovers.h"

@interface SGRSearchResultAlbum : NSObject
+ (NSArray<NSString *> *)albumIn:(UIView *)element;
@end
@implementation SGRSearchResultAlbum
+ (NSArray<NSString *> *)albumIn:(UIView *)element {
    return [element.accessibilityIdentifier isEqual:@"Components.UI.TrackRowSearch"] ? @[@"spotify:album:0000000000000000000001", @"Album", @"Artist"] : nil;
}
@end
@implementation SGRRestingCover
@end

SGRRestingPicture searchPicture;
SGRRestingAlbum searchAlbum;

void SGRRestingCoverNote(UIView *view, BOOL entered, SGRRestingPicture picture, SGRRestingAlbum album) {
    searchPicture = [picture copy];
    searchAlbum = [album copy];
}
void SGRRestingCoversMoved(void) {}
