// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGShaderPort.h"
@class SGKaraokeLine;

// Main queue. A nil result can be pending; refresh(NO) means the requested cue cannot be supplied.
NSData *SGPortCardFor(SGPortShader *pick, NSArray<SGKaraokeLine *> *lines, UIImage *cover,
                      NSInteger index, BOOL resting, void (^refresh)(BOOL available));
void SGPortCardsReset(void);
BOOL SGPortHasCachedCards(void);
