#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGEffectiveAccent.h"

static NSString *const SGKeyLikedColor = @"spotifyglass.liked.selectionColor";

static inline NSInteger SGLikedCustomRGB(void) {
    NSInteger rgb = SGInt(SGKeyLikedColor, -1);
    return rgb >= 0 && rgb <= 0xFFFFFF ? rgb : -1;
}

static inline UIColor *SGLikedColor(SGAccentReader effective) {
    NSInteger rgb = SGLikedCustomRGB();
    if (rgb < 0 && effective) rgb = effective();
    return rgb < 0 ? SGGreen() : SGColorRGB(rgb);
}
