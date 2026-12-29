#import "Navbar.h"
#import "BarGeometry.h"
#import "Redesigned/Kit/SGRTokens.h"

typedef NS_ENUM(NSInteger, SGRCollapsedSearch) {
    SGRCollapsedNotSearch, SGRCollapsedCustomSearch, SGRCollapsedStockSearch
};

static inline id SGRCollapsedTrailing(NSArray *tabs, NSArray *apart, BOOL (^matches)(id, NSString *),
                                     SGRCollapsedSearch (^search)(id)) {
    if (!SGEnabled(SGRKeyNavbarCollapsedLink)) {
        NSString *picked = [NSUserDefaults.standardUserDefaults stringForKey:SGRKeyNavbarCollapsedTrailing];
        if (picked.length) {
            for (id tab in tabs) if (matches(tab, picked)) return tab;
        }
    }
    if (apart.count) return apart.lastObject;
    id custom = nil;
    for (id tab in tabs) {
        SGRCollapsedSearch kind = search(tab);
        if (kind == SGRCollapsedStockSearch) return tab;
        if (!custom && kind == SGRCollapsedCustomSearch) custom = tab;
    }
    return custom;
}

static inline id SGRCollapsedLeading(NSArray *main, NSArray *apart, id active, id trailing) {
    if (active && active != trailing) return active;
    for (id tab in main) if (tab != trailing) return tab;
    for (id tab in apart) if (tab != trailing) return tab;
    return main.firstObject ?: apart.firstObject;
}

typedef struct {
    CGRect leading, trailing, slot;
    CGFloat diameter;
} SGRCollapsedFrames;

// Native bars include the transparent platter insets, even when their circles are scaled.
static inline SGRCollapsedFrames SGRCollapsedBarFrames(CGRect row, BOOL rtl, BOOL trailing, CGFloat diameter) {
    CGFloat width = SGRBarApartItemWidthPt + 2 * SGRBarPlatterInsetPt;
    CGFloat shift = (SGRBarApartItemWidthPt - diameter) / 2;
    CGRect left = CGRectMake(CGRectGetMinX(row) - shift, CGRectGetMinY(row), width, row.size.height);
    CGRect right = CGRectMake(CGRectGetMaxX(row) - width + shift, CGRectGetMinY(row), width, row.size.height);
    CGFloat reserved = diameter + SGRGrid;
    CGRect slot = CGRectInset(row, SGRBarPlatterInsetPt, 0);
    if (!rtl || trailing) slot.origin.x += reserved;
    slot.size.width -= trailing ? 2 * reserved : reserved;
    return (SGRCollapsedFrames){rtl ? right : left, rtl ? left : right, slot, diameter};
}
