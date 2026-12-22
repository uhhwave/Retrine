#import "Shared/Fonts/Fonts.h"

static UIFontDescriptorSystemDesign designOf(SGAppFont font) {
    switch (font) {
    case SGAppFontRounded: return UIFontDescriptorSystemDesignRounded;
    case SGAppFontSerif: return UIFontDescriptorSystemDesignSerif;
    case SGAppFontMono: return UIFontDescriptorSystemDesignMonospaced;
    default: return UIFontDescriptorSystemDesignDefault;
    }
}

// The family's upright face nearest the weight, so an italic file never stands in for regular text.
static UIFont *family(NSString *name, CGFloat size, UIFontWeight weight) {
    UIFontDescriptor *descriptor = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
        UIFontDescriptorFamilyAttribute: name,
        UIFontDescriptorTraitsAttribute: @{UIFontWeightTrait: @(weight), UIFontSlantTrait: @0},
    }];
    return [UIFont fontWithDescriptor:descriptor size:size];
}

// A system descriptor can encode the weight as a UI usage rather than a weight trait.
static UIFont *designed(SGAppFont choice, NSString *name, UIFont *font, UIFontWeight weight) {
    if (choice < SGAppFontRounded || !font) return font;
    if (choice >= SGAppFontCustom) return family(name, font.pointSize, weight) ?: font;
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorWithDesign:designOf(choice)];
    return descriptor ? [UIFont fontWithDescriptor:descriptor size:font.pointSize] : font;
}
