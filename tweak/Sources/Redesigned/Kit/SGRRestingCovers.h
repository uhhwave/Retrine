#import <UIKit/UIKit.h>

#define SGRKeyRestingCovers @"spotifyglass.redesign.home.motion"

@interface SGRRestingCover : NSObject
@property (nonatomic, copy) NSString *link, *title, *artist;
@property (nonatomic) BOOL movesOnNextPage;
@end

typedef UIImageView *(^SGRRestingPicture)(UIView *view);
typedef SGRRestingCover *(^SGRRestingAlbum)(UIView *view);

void SGRRestingCoverNote(UIView *view, BOOL entered, SGRRestingPicture picture, SGRRestingAlbum album);
void SGRRestingCoversMoved(void);
