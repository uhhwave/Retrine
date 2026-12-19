#import <UIKit/UIKit.h>

#define SGRKeyPodcast @"spotifyglass.redesign.podcast"

extern BOOL (*SGRPodcastPresent)(UIView *source);
BOOL SGRPresentPodcastSheet(UIView *source);
void SGRPodcastLayoutPage(UIView *page);
void SGRPodcastStyleCell(UICollectionViewCell *cell);
