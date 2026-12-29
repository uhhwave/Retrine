#import <UIKit/UIKit.h>

#define SGRKeyPageAmbient @"spotifyglass.redesign.pageAmbient"
#define SGRKeyPageAmbientSpeed @"spotifyglass.redesign.pageAmbient.speed"
#define SGRKeyPageAmbientBeat @"spotifyglass.redesign.pageAmbient.beat"
#define SGRPageAmbientChanged @"SGRPageAmbientChanged"

static inline NSInteger SGRPageAmbientSpeed(void) {
    NSNumber *speed = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPageAmbientSpeed];
    return [speed isEqual:@0] ? 0 : [speed isEqual:@2] ? 2 : 1;
}

void SGRLayoutPageAmbient(UIView *owner, UIView *page, UIScrollView *list);
UIView *SGRBackgroundAmbient(UIView *host);
