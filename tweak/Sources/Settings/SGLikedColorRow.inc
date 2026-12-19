#import "SGLikedColor.h"

static SGModRow *SGLikedColorRow(NSInteger accent, void (*picker)(NSString *, NSInteger, NSArray *, void (^)(NSInteger))) {
    NSString *title = SGL(@"liked.color", @"Multi-select color");
    NSArray *choices = @[SGL(@"liked.follow", @"Follow Accent"), SGL(@"settings.appearance.accent_preset.choice.custom", @"Custom")];
    SGModRow *row = SGMenuRow(title, choices, ^NSString *{
        return choices[SGLikedCustomRGB() >= 0];
    }, ^(NSInteger index) {
        if (!index) SGSetInt(SGKeyLikedColor, -1);
        else {
            NSInteger current = SGLikedCustomRGB();
            picker(title, current < 0 ? accent : current, @[], ^(NSInteger rgb) { SGSetInt(SGKeyLikedColor, rgb); });
        }
    });
    return SGWithSymbol(SGSearchIdentified(row, SGKeyLikedColor), @"checkmark.circle");
}
