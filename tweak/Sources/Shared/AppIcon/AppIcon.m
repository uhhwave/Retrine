#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "AppIcon.h"

static id ofClass(id value, Class kind) {
    return [value isKindOfClass:kind] ? value : nil;
}

static NSDictionary *alternateIcons(void) {
    NSDictionary *icons = ofClass([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIcons"], NSDictionary.class);
    return ofClass(icons[@"CFBundleAlternateIcons"], NSDictionary.class);
}

// The names Info.plist declares, sorted, so the list reads the same each time.
static NSArray<NSString *> *iconNames(void) {
    return [alternateIcons().allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)] ?: @[];
}

static NSString *label(NSString *name) {
    return name ? [name stringByReplacingOccurrencesOfString:@"_" withString:@" "] : SGL(@"settings.appicon.choice.default", @"Default");
}

// The image an icon is drawn from, the last of its CFBundleIconFiles: scripts/pipeline.sh puts an alternate's
// <name>@2x.png and @3x.png at the bundle's root under its own name, and the primary icon's names are Spotify's.
static UIImage *iconImage(NSString *icon) {
    NSDictionary *icons = ofClass([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIcons"], NSDictionary.class);
    NSDictionary *entry = ofClass(icon ? alternateIcons()[icon] : icons[@"CFBundlePrimaryIcon"], NSDictionary.class);
    NSArray *files = ofClass(entry[@"CFBundleIconFiles"], NSArray.class);
    NSString *file = ofClass(files.lastObject, NSString.class) ?: icon;
    return file ? [UIImage imageNamed:file] : nil;
}

static UIImage *picture(NSString *name, CGSize size) {
    UIImage *icon = iconImage(name);
    if (!icon) return nil;
    CGRect box = (CGRect){CGPointZero, size};
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blackColor setFill];   // what iOS puts under an icon that is transparent
        UIRectFill(box);
        [icon drawInRect:box];
    }];
}

// iOS answers with the old icon until it has set the new one, so the ring goes by the card tapped until then. Main thread only.
static NSInteger asked = NSNotFound;
static NSUInteger asks;

static void setIcon(NSString *icon, NSInteger index) {
    asked = index;
    NSUInteger ask = ++asks;
    [UIApplication.sharedApplication setAlternateIconName:icon completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (ask == asks) asked = NSNotFound; });
        if (!error) return;   // iOS says so itself when it worked
        SGLog(@"app icon: %@ not set: %@", label(icon), SGErrorCode(error));
        // A re-signed install, or a call while the app is not frontmost, can be refused; without
        // a word the row looks broken. The handler can run off the main thread.
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPresentInformation(SGTopController(), SGL(@"settings.appicon.error.alert.title", @"The icon did not change"), error.localizedDescription);
        });
    }];
}

SGModRow *SGAppIconRow(void) {
    NSArray<NSString *> *names = iconNames();
    if (!names.count || !UIApplication.sharedApplication.supportsAlternateIcons) return nil;
    NSMutableArray<NSString *> *choices = [NSMutableArray arrayWithObject:label(nil)];
    for (NSString *name in names) [choices addObject:label(name)];
    NSString *(^nameAt)(NSInteger) = ^NSString *(NSInteger index) { return index > 0 ? names[(NSUInteger)index - 1] : nil; };
    SGModRow *row = SGPictureRow(SGL(@"settings.appicon.title", @"App icon"), choices, ^NSInteger {
        if (asked != NSNotFound) return asked;
        NSString *current = UIApplication.sharedApplication.alternateIconName;
        if (!current) return 0;
        NSUInteger at = [names indexOfObject:current];
        return at == NSNotFound ? -1 : (NSInteger)at + 1;   // no ring for one the IPA no longer carries
    }, ^(NSInteger index) { setIcon(nameAt(index), index); },
       ^UIImage *(NSInteger index, CGSize size) { return picture(nameAt(index), size); });
    row.searchIdentifier = @"page.appicon";
    row.iconPictures = YES;
    row.slowPicture = YES;   // an IPA can carry dozens
    return SGAppliesAtOnce(row);
}
