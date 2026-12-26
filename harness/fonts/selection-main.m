#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Fonts/Fonts.h"
#import "../harness-fail.h"

#import <CoreText/CoreText.h>
#import "Shared/Fonts/FontDesign.h"

SGAppFont SGAppFontChosen(void) {
    NSInteger font = SGInt(SGKeyAppFont, SGAppFontSpotify);
    return font >= SGAppFontSpotify && font <= SGAppFontLibrary ? font : SGAppFontSpotify;
}
NSArray<NSString *> *SGAppFontNames(void) {
    return @[@"Default", @"San Francisco", @"SF Rounded", @"New York", @"SF Mono"];
}
NSArray<NSString *> *SGAppFontFamilies(void) { return @[@"Avenir Next", @"Georgia"]; }

static void checkWeights(SGAppFont choice, NSString *name, NSArray<NSString *> *names) {
    UIFontWeight weights[] = {UIFontWeightRegular, UIFontWeightMedium, UIFontWeightBold, UIFontWeightBold};
    NSArray<UIFont *> *actual = @[[UIFont systemFontOfSize:17], [UIFont systemFontOfSize:17 weight:UIFontWeightMedium],
                                 [UIFont systemFontOfSize:17 weight:UIFontWeightBold], [UIFont boldSystemFontOfSize:17]];
    for (NSUInteger i = 0; i < actual.count; i++) {
        UIFont *font = designed(choice, name, choice == SGAppFontCustom ? SGCustomFontFaces() : nil, actual[i], weights[i]);
        UIFont *named = [UIFont fontWithName:names[i] size:17];
        HARNESS_CHECK([font.fontName isEqual:names[i]] && font.pointSize == 17);
        NSDictionary *traits = CFBridgingRelease(CTFontCopyTraits((__bridge CTFontRef)font));
        NSDictionary *expected = CFBridgingRelease(CTFontCopyTraits((__bridge CTFontRef)named));
        HARNESS_CHECK([traits[UIFontWeightTrait] isEqual:expected[UIFontWeightTrait]]);
    }
}

void SGCheckFontWeights(void) {
    checkWeights(SGAppFontCustom, SGRegisteredCustomFont(), @[@"SpaceMono-Regular", @"SpaceMono-Bold", @"SpaceMono-Bold", @"SpaceMono-Bold"]);
    checkWeights(SGAppFontFamily, @"Avenir Next", @[@"AvenirNext-Regular", @"AvenirNext-Medium", @"AvenirNext-Bold", @"AvenirNext-Bold"]);
    checkWeights(SGAppFontFamily, @"Chalkduster", @[@"Chalkduster", @"Chalkduster", @"Chalkduster", @"Chalkduster"]);
    puts("PASS production weight routing: imported and system weights, single-face fallback");
}

void SGCheckFontSelection(void);

int main(void) {
    @autoreleasepool {
        SGCheckFontSelection();
        [NSRunLoop.mainRunLoop run];
        HARNESS_FAIL(@"font selection returned without completing");
    }
}
