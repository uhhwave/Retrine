#import <Foundation/Foundation.h>
#import "Core/SGPrefs.h"

#define SGKeyQueueToastStyle @"spotifyglass.queueToast.style"
#define SGKeyQueueToastSeconds @"spotifyglass.queueToast.seconds"
#define SGKeyQueueToastSwipe @"spotifyglass.queueToast.swipe"
enum { SGQueueToastMaxSeconds = 3 };

static inline NSInteger SGQueueToastSeconds(void) {
    NSInteger seconds = SGInt(SGKeyQueueToastSeconds, 0);
    return seconds >= 1 && seconds <= SGQueueToastMaxSeconds ? seconds : 0;
}

typedef NS_ENUM(NSInteger, SGQueueToastStyle) {
    SGQueueToastDefault,
    SGQueueToastCompact,
    SGQueueToastHidden,
};
