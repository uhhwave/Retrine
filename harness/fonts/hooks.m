#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Fonts/FontLibrary.h"
#import "../harness-fail.h"

NSInteger SGInt(NSString *key, NSInteger fallback) { return [key isEqual:SGKeyAppFont] ? SGAppFontCustom : fallback; }
BOOL SGRedesignedUI(void) { return NO; }
NSString *SGL(NSString *key, NSString *english) { return english; }
NSString *SGFontLibraryRegister(NSString *identifier) { return nil; }
void SGFontPinLaunchFiles(NSArray *files, NSString *identifier) {}

NSString *SGRegisterCustomFont(void) { return @(getenv("IMPORT_FAMILY")); }

// Stand in for the commercial faces only at UIKit's final descriptor lookup.
static UIFont *(*originalName)(id, SEL, NSString *, CGFloat);
static UIFont *(*lookup)(id, SEL, UIFontDescriptor *, CGFloat);
static UIFont *fixture(id cls, SEL cmd, UIFontDescriptor *descriptor, CGFloat size) {
    if ([descriptor.fontAttributes[UIFontDescriptorFamilyAttribute] isEqual:@"Circular Std"]) {
        descriptor = [descriptor fontDescriptorWithFamily:@"Georgia"];
    }
    return lookup(cls, cmd, descriptor, size);
}

static void installHooks(void);
#include "Fonts.inc"

static void installHooks(void) {
    Method name = class_getClassMethod(UIFont.class, @selector(fontWithName:size:));
    Method descriptor = class_getClassMethod(UIFont.class, @selector(fontWithDescriptor:size:));
    originalName = (void *)method_setImplementation(name, (IMP)byName);
    lookup = (void *)method_setImplementation(descriptor, (IMP)byDescriptor);
}

int main(void) {
    @autoreleasepool {
        launch();
        NSString *family = @(getenv("IMPORT_FAMILY"));
        if ([family isEqual:@"Circular Std"]) {
            HARNESS_CHECK(SGAppFontDrawn() == SGAppFontCustom);
            HARNESS_CHECK([SGAppFontFamilyDrawn() isEqual:@"Circular Std"]);
            HARNESS_CHECK([[UIFont fontWithName:@"CircularSpotifyTxT-Bold" size:18].fontName isEqual:@"Georgia-Bold"]);
            UIFontDescriptor *book = [UIFontDescriptor fontDescriptorWithName:@"CircularSpotifyTxT-Book" size:18];
            HARNESS_CHECK([[UIFont fontWithDescriptor:book size:0].fontName isEqual:@"Georgia"]);
        } else {
            HARNESS_CHECK(SGAppFontDrawn() == SGAppFontSpotify);
        }
        printf("FontsHooks: %s passed\n", family.UTF8String);
    }
}
