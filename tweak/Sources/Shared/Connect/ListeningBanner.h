#import <UIKit/UIKit.h>

#define SGHideListeningBanner @"spotifyglass.nowPlayingBar.hideListeningBanner"

NSArray<NSArray<NSString *> *> *SGListeningBannerFormats(void);
BOOL SGApplyListeningBanner(UIView *tooltip, NSArray<NSArray<NSString *> *> *formats);
