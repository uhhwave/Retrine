#import "SGRLogoPicture.h"
#import <objc/runtime.h>
@class SGRHeaderInfo;

// Main thread. The image in the header remains its still layout reference.
void SGRStopLogo(SGRHeaderInfo *info);
void SGRPlayLogo(SGRHeaderInfo *info, SGRLogoLook *look, SGArtworkDesign design,
                 SGArtistLogoAdjustments adjustments, UIColor *accent);
static inline const void *SGRLogoMotionKey(void) { return sel_registerName("sgr_logoMotion"); }
static inline BOOL SGRLogoMoves(SGRHeaderInfo *info) {
    return objc_getAssociatedObject(info, SGRLogoMotionKey()) != nil;
}
