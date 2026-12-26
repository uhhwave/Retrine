#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Fonts/FontLibrary.h"
#import "../harness-fail.h"

static UIFont *(*originalName)(id, SEL, NSString *, CGFloat);
static UIFont *(*lookup)(id, SEL, UIFontDescriptor *, CGFloat);
static UIFont *(*weighted)(id, SEL, CGFloat, UIFontWeight);
static UIFont *(*regular)(id, SEL, CGFloat);
static UIFont *(*originalBold)(id, SEL, CGFloat);

static void installHooks(void);
#include "Fonts.inc"

static void installHooks(void) {
    Method name = class_getClassMethod(UIFont.class, @selector(fontWithName:size:));
    Method descriptor = class_getClassMethod(UIFont.class, @selector(fontWithDescriptor:size:));
    originalName = (void *)method_setImplementation(name, (IMP)byName);
    lookup = (void *)method_setImplementation(descriptor, (IMP)byDescriptor);
    weighted = (void *)method_setImplementation(class_getClassMethod(UIFont.class, @selector(systemFontOfSize:weight:)), (IMP)byWeight);
    regular = (void *)method_setImplementation(class_getClassMethod(UIFont.class, @selector(systemFontOfSize:)), (IMP)bySize);
    originalBold = (void *)method_setImplementation(class_getClassMethod(UIFont.class, @selector(boldSystemFontOfSize:)), (IMP)byBold);
}

static NSURL *expect(UIFont *font, NSString *leaf) {
    HARNESS_CHECK(font);
    NSURL *url = CFBridgingRelease(CTFontCopyAttribute((__bridge CTFontRef)font, kCTFontURLAttribute));
    HARNESS_CHECK([url.path hasSuffix:[@"Retrine/Font/" stringByAppendingString:leaf]]);
    return url;
}

int main(void) {
    @autoreleasepool {
        NSString *family = @(getenv("IMPORT_FAMILY"));
        BOOL pair = family.length && ![family isEqual:@"My Arial"];
        NSString *heavy = pair ? @"Bold.ttf" : @"Regular.ttf";
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        [store setInteger:SGAppFontCustom forKey:SGKeyAppFont];
        [store setObject:family.length ? family : @"Regular" forKey:SGKeyAppFontName];
        [store setObject:pair ? @[@"Regular.ttf", @"Bold.ttf"] : @[@"Regular.ttf"] forKey:SGKeyAppFontFiles];
        launch();
        HARNESS_CHECK(SGAppFontDrawn() == SGAppFontCustom);
        HARNESS_CHECK([SGAppFontFamilyDrawn() isEqual:family.length ? family : @"Regular"]);
        expect([UIFont fontWithName:@"CircularSpotifyTxT-Bold" size:18], heavy);
        expect([UIFont fontWithDescriptor:[UIFontDescriptor fontDescriptorWithName:@"CircularSpotifyTxT-Book" size:18] size:0], @"Regular.ttf");
        expect([UIFont fontWithName:@"SpotifyMixUI-Regular" size:17], @"Regular.ttf");
        expect([UIFont fontWithName:@"SpotifyMixUI-Bold" size:17], heavy);
        UIFontDescriptor *asked = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
            UIFontDescriptorFamilyAttribute: @"Spotify Mix UI", UIFontDescriptorTraitsAttribute: @{UIFontWeightTrait: @(UIFontWeightBold)}}];
        expect([UIFont fontWithDescriptor:asked size:17], heavy);
        UIFont *system = [UIFont systemFontOfSize:20];
        NSURL *file = expect(system, @"Regular.ttf");
        expect([UIFont boldSystemFontOfSize:20], heavy);
        expect([UIFont systemFontOfSize:20 weight:UIFontWeightBold], heavy);
        if ([family isEqual:@"Spotify Mix UI"])
            HARNESS_CHECK(CTFontManagerRegisterFontsForURL((__bridge CFURLRef)file, kCTFontManagerScopeProcess, NULL));
        expect([system fontWithSize:30], @"Regular.ttf");
        HARNESS_CHECK([system fontWithSize:30].pointSize == 30);
        UIFontDescriptor *digits = [system.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorFeatureSettingsAttribute:
            @[@{UIFontFeatureTypeIdentifierKey: @(kNumberSpacingType), UIFontFeatureSelectorIdentifierKey: @(kMonospacedNumbersSelector)}]}];
        expect([UIFont fontWithDescriptor:digits size:20], @"Regular.ttf");
        expect([[UIFontMetrics defaultMetrics] scaledFontForFont:system], @"Regular.ttf");
        printf("FontsHooks: %s passed\n", family.UTF8String);
    }
}
