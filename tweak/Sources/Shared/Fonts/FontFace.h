#import <CoreText/CoreText.h>
#import <UIKit/UIKit.h>

static inline UIFontDescriptor *SGFontFaceNearest(NSArray<UIFontDescriptor *> *faces, UIFontWeight weight) {
    UIFontDescriptor *nearest = nil;
    BOOL slanted = NO;
    double width = 0, distance = 0;
    NSUInteger variations = 0;
    for (UIFontDescriptor *face in faces) {
        NSDictionary *traits = [face objectForKey:UIFontDescriptorTraitsAttribute];
        NSDictionary *axes = [face objectForKey:(__bridge NSString *)kCTFontVariationAttribute];
        BOOL italic = [traits[UIFontSlantTrait] doubleValue] != 0;
        double stretch = fabs([traits[UIFontWidthTrait] doubleValue]) + (axes[@(0x77647468)] != nil);
        double delta = fabs([traits[UIFontWeightTrait] doubleValue] - weight);
        if (nearest && (italic != slanted ? italic : stretch != width ? stretch > width :
            delta != distance ? delta > distance : axes.count >= variations)) continue;
        nearest = face;
        slanted = italic;
        width = stretch;
        distance = delta;
        variations = axes.count;
    }
    return nearest;
}

static inline UIFont *SGFontFromFace(UIFontDescriptor *face, CGFloat size) {
    if (!face) return nil;
    return CFBridgingRelease(CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)face, size, NULL));
}
