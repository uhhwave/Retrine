#import "Core/SGCore.h"
#import "ListeningBanner.h"

@interface SGListeningTooltip : NSObject
+ (NSString *)titleIn:(UIViewController *)controller;
@end

static id stringsAsset(NSBundle *bundle, NSString *name) {
    NSData *data = bundle ? [[NSDataAsset alloc] initWithName:name bundle:bundle].data : nil;
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

// Video nudges share both the presenter and the Connect anchor, but not this title.
NSArray<NSArray<NSString *> *> *SGListeningBannerFormats(void) {
    static NSArray *formats;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [NSBundle.mainBundle URLForResource:@"SPTStrings" withExtension:@"bundle"];
        NSBundle *bundle = url ? [NSBundle bundleWithURL:url] : nil;
        NSArray *keys = stringsAsset(bundle, @"_i18n.KEYS");
        NSDictionary *files = stringsAsset(bundle, @"_i18n.INDEX");
        if (![keys isKindOfClass:NSArray.class] || ![files isKindOfClass:NSDictionary.class]) return;
        NSUInteger index = [keys indexOfObject:@"SPTConnectNotifications:sChangeNetworkNudgeText"];
        if (index == NSNotFound) return;
        NSMutableArray *found = [NSMutableArray array];
        for (NSString *language in [NSBundle.mainBundle.preferredLocalizations arrayByAddingObject:@"en"]) {
            NSString *file = files[language];
            if (![file isKindOfClass:NSString.class]) continue;
            NSArray *values = stringsAsset(bundle, [@"_i18n." stringByAppendingString:file]);
            if (![values isKindOfClass:NSArray.class] || index >= values.count || ![values[index] isKindOfClass:NSString.class]) continue;
            NSArray *parts = [values[index] componentsSeparatedByString:@"%1$@"];
            if (parts.count == 2 && ![found containsObject:parts]) [found addObject:parts];
        }
        formats = found;
    });
    return formats;
}

BOOL SGApplyListeningBanner(UIView *tooltip, NSArray<NSArray<NSString *> *> *formats) {
    BOOL listening = SGFirstView(tooltip, ^BOOL(UIView *view) {
        NSString *text = [view isKindOfClass:UILabel.class] ? ((UILabel *)view).text : view.accessibilityLabel;
        // SwiftUI can insert key-press responders between a hosting view and its controller.
        for (UIResponder *next = view.nextResponder; next && ![next isKindOfClass:UIView.class]; next = next.nextResponder) {
            if (![next isKindOfClass:UIViewController.class]) continue;
            text = [SGListeningTooltip titleIn:(UIViewController *)next] ?: text;
            break;
        }
        for (NSArray<NSString *> *parts in formats) {
            NSString *prefix = parts.firstObject, *suffix = parts.lastObject;
            if (text.length > prefix.length + suffix.length && (!prefix.length || [text hasPrefix:prefix]) &&
                (!suffix.length || [text hasSuffix:suffix])) return YES;
        }
        return NO;
    }) != nil;
    static char hiddenKey;
    BOOL hide = listening && SGHidden(SGHideListeningBanner);
    if (hide && !tooltip.hidden) {
        tooltip.hidden = YES;
        objc_setAssociatedObject(tooltip, &hiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (!hide && objc_getAssociatedObject(tooltip, &hiddenKey)) {
        tooltip.hidden = NO;
        objc_setAssociatedObject(tooltip, &hiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return listening;
}
