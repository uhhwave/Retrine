#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Home.h"

BOOL SGHomeHidesPreviews(void) {
    return SGNativeUI() && SGHidden(SGHideHomePreviews);
}
