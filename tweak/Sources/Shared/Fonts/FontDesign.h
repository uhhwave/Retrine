#import "Shared/Fonts/Fonts.h"
#import "Shared/Fonts/FontFace.h"

static UIFontDescriptorSystemDesign designOf(SGAppFont font) {
    switch (font) {
    case SGAppFontRounded: return UIFontDescriptorSystemDesignRounded;
    case SGAppFontSerif: return UIFontDescriptorSystemDesignSerif;
    case SGAppFontMono: return UIFontDescriptorSystemDesignMonospaced;
    default: return UIFontDescriptorSystemDesignDefault;
    }
}

// The family's upright face nearest the weight, so an italic file never stands in for regular text.
static UIFont *family(NSString *name, NSArray<UIFontDescriptor *> *faces, CGFloat size, UIFontWeight weight) {
    if (faces.count) {
        static NSCache<UIFontDescriptor *, UIFont *> *masters;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ masters = [NSCache new]; });
        UIFontDescriptor *descriptor = SGFontFaceNearest(faces, weight);
        UIFont *face = [masters objectForKey:descriptor];
        if (!face) {
            face = SGFontFromFace(descriptor, size);
            if (!face) return nil;
            [masters setObject:face forKey:descriptor];
        }
        return CFBridgingRelease(CTFontCreateCopyWithAttributes((__bridge CTFontRef)face, size, NULL, NULL));
    }
    UIFontDescriptor *descriptor = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
        UIFontDescriptorFamilyAttribute: name,
        UIFontDescriptorTraitsAttribute: @{UIFontWeightTrait: @(weight), UIFontSlantTrait: @0},
    }];
    return [UIFont fontWithDescriptor:descriptor size:size];
}

// A system descriptor can encode the weight as a UI usage rather than a weight trait.
static UIFont *designed(SGAppFont choice, NSString *name, NSArray<UIFontDescriptor *> *faces, UIFont *font, UIFontWeight weight) {
    if (choice < SGAppFontRounded || !font) return font;
    if (choice >= SGAppFontCustom) return family(name, faces, font.pointSize, weight) ?: font;
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorWithDesign:designOf(choice)];
    return descriptor ? [UIFont fontWithDescriptor:descriptor size:font.pointSize] : font;
}
