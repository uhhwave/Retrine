#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRPageStyle.h"

#define SGRKeyCoverBeside @"spotifyglass.redesign.pages.coverBeside"

// Whether a header in `space` may stand beside its cover; -sgr_coverBesideIn: decides by what fits.
BOOL SGRCoverBesideEligible(UIView *space);

// Album and playlist supply their existing containers; the Kit owns fitting and live invalidation.
@interface SGRHeaderInfo (CoverBeside)
@property (nonatomic, readonly) BOOL sgr_coverBeside;
- (CGRect)sgr_styleCover:(SGRPageStyle)style top:(CGFloat)top;
- (void)sgr_besideTypography:(BOOL)beside traits:(UITraitCollection *)traits;
- (CGRect)sgr_coverBesideIn:(UIView *)space available:(CGRect)available fitHeight:(BOOL)fitHeight
                 direction:(UIUserInterfaceLayoutDirection)direction
             stackedParent:(UIView *)parent stackedFrame:(CGRect)frame
                      more:(UIView *)more download:(UIView *)download
                   refresh:(dispatch_block_t)refresh;
@end
