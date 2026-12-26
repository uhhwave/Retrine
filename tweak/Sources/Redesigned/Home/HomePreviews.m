#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Home.h"

BOOL SGRHomeHidesPreviews(void) {
    return SGRedesignedUI() && !SGHidden(SGRKeyHomePreviews);
}
