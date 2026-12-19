#import "Shared/ArtistProfile/SGArtistProfileStore.h"
@implementation SGAccountScope
+ (instancetype)current { return nil; }
@end
BOOL SGArtistProfileUsage(SGAccountScope *account, NSUInteger *count, uint64_t *bytes) { return NO; }
SGProfileClearResult SGArtistProfilesClear(SGAccountScope *account) { return SGProfileClearFailed; }
