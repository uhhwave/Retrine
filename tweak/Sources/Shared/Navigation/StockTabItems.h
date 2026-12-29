#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "Shared/WireGuard/SGWGABI.h"

@interface SGStockTabItems : NSObject
+ (NSDictionary<NSString *, NSString *> *)pagesIn:(UIView *)bar;
@end

static inline BOOL SGStockListAvailable(void) {
    Class list = NSClassFromString(@"_TtC28NavigationUI_TabBarItemsImpl29TabBarItemsNavigationListImpl");
    return SGWGMethodMatches(class_getInstanceMethod(list, @selector(items)), "@", @[]);
}

static inline NSDictionary *SGStockListPages(NSArray *items) {
    if (![items isKindOfClass:NSArray.class]) return @{};
    NSMutableDictionary *pages = [NSMutableDictionary dictionary];
    SEL viewURI = NSSelectorFromString(@"viewURI");
    for (id item in items) {
        Class cls = object_getClass(item);
        if (!SGWGMethodMatches(class_getInstanceMethod(cls, @selector(title)), "@", @[]) ||
            !SGWGMethodMatches(class_getInstanceMethod(cls, viewURI), "@", @[])) continue;
        id title = [item title], uri = ((id (*)(id, SEL))objc_msgSend)(item, viewURI);
        NSString *page = [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : [uri isKindOfClass:NSString.class] ? uri : nil;
        if ([title isKindOfClass:NSString.class] && page.length) pages[title] = page;
    }
    return pages;
}
