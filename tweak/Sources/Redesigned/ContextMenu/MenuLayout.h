#import <Foundation/Foundation.h>

#define SGRKeyMenuIcons @"spotifyglass.redesign.menuIcons"
#define SGRKeyPlayerMenuLayout @"spotifyglass.redesign.playerMenuLayout"

typedef NSDictionary<NSString *, NSArray<NSString *> *> SGRMenuLayout;
SGRMenuLayout *SGRPlayerMenuLayout(void);
BOOL SGRPlayerMenuLayoutIsDefault(SGRMenuLayout *layout);
BOOL SGRShowMenuIcons(void);
