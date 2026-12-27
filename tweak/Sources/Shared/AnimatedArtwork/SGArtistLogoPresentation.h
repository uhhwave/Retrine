#import "SGArtistLogos.h"

// Presentation only. A miss requires a normal store transaction, not an Automatic fallback.
@interface SGArtistLogoEdit (Presentation)
+ (instancetype)knownChoiceForArtist:(NSString *)uri;
- (BOOL)canPresentReadImage;
@end
