#import "Redesigned/Kit/SGRAccent.h"
#import "Shared/Navigation/TabIcons.h"
#import "Settings/SGModPage.h"

UIColor *SGColorRGB(NSInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

NSInteger SGRPickedAccentRGB(void) {
    return SGInt(SGRKeyAccent, SGRDefaultAccent);
}

UIView *SGTabIconView(NSString *name, BOOL symbol, UIColor *color) {
    UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol ? name : @"star.fill"]];
    view.tintColor = color;
    return view;
}

NSString *SGTabIconSymbolName(UIView *icon) { return @"star.fill"; }
