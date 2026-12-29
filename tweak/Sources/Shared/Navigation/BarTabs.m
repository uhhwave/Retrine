#import "BarTabs.h"
#import "Shared/MusicRecognition/MusicRecognition.h"
#import "StockNavbar.h"
#import <objc/runtime.h>

NSString *const SGBarTabKeyID = @"id";
NSString *const SGBarTabKeyTitle = @"title";
NSString *const SGBarTabKeyURI = @"uri";

NSString *SGBarStockTabID(NSString *label, NSString *page) {
    NSDictionary<NSString *, NSString *> *named = @{
        @"spotify:home": @"tab:home", @"spotify:search": @"tab:search", @"spotify:collection": @"tab:collection",
        @"spotify:create-menu": @"tab:create",
    };
    for (NSString *known in named) if (SGRNavbarSamePage(page, known)) return named[known];
    if ([page hasPrefix:@"spotify:upsell"] || [page hasPrefix:@"spotify:premium"]) return @"tab:upsell";
    return label;
}

static char kIdentKey, kURIKey;
static NSMapTable<NSString *, UIView *> *sg_tabs;

void SGBarTabPlaced(NSString *ident, NSString *uri, UIView *item) {
    if (objc_getAssociatedObject(item, &kURIKey) != uri) objc_setAssociatedObject(item, &kURIKey, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if ([SGBarTabID(item) isEqualToString:ident] && [sg_tabs objectForKey:ident] == item) return;
    if (!sg_tabs) sg_tabs = [NSMapTable strongToWeakObjectsMapTable];
    [sg_tabs setObject:item forKey:ident];
    objc_setAssociatedObject(item, &kIdentKey, ident, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

UIView *SGBarTab(NSString *ident) {
    UIView *item = ident ? [sg_tabs objectForKey:ident] : nil;
    return item.superview && [SGBarTabID(item) isEqualToString:ident] ? item : nil;
}

NSString *SGBarTabID(UIView *item) {
    return item ? objc_getAssociatedObject(item, &kIdentKey) : nil;
}

static BOOL hasPage(NSString *ident, NSString *uri) {
    if ([ident isEqualToString:@"tab:create"] || [ident isEqualToString:@"tab:upsell"]) return NO;
    return !SGIsMusicURI(uri) && ![uri hasPrefix:@"spotify:create-menu"] && ![uri hasPrefix:@"spotify:now-playing"];
}

BOOL SGBarTabHasPage(UIView *item) {
    return item && hasPage(SGBarTabID(item), objc_getAssociatedObject(item, &kURIKey));
}

NSArray<NSDictionary *> *SGBarTabsWithPage(NSArray<NSDictionary *> *shown) {
    NSMutableArray<NSDictionary *> *tabs = [NSMutableArray array];
    for (NSDictionary *tab in shown) {
        if (hasPage(tab[SGBarTabKeyID], tab[SGBarTabKeyURI])) [tabs addObject:tab];
    }
    return tabs;
}
