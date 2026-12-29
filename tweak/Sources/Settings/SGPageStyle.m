#import "SGPageStyle.h"
#import "SGPageTheme.h"
#import "SGRestartBar.h"
#import <CoreText/SFNTLayoutTypes.h>
#import "Core/SGBackdropLuma.h"
#import "Core/SGCore.h"
#import <objc/runtime.h>
#import <objc/message.h>

static UIFont *sg_spotifyFont;
id<SGPageTheme> SGPageColors;

void SGOfferRestart(NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.redesign.restart.alert.title", @"Restart Spotify")
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.later", @"Later") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.redesign.action.restart_now", @"Restart Now") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { SGRestartSpotify(); }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

// The dark appearance's secondary label, fixed rather than dynamic so a view that is not set dark reads it too.
UIColor *SGGrey(void) { return SGPageColors.secondary ?: [UIColor colorWithWhite:1 alpha:UIAccessibilityDarkerSystemColorsEnabled() ? 0.85 : 0.7]; }

// Spotify's typeface at the sizes of its own lists, asked for by name so the app font of Shared/Fonts follows,
// and the system font before Spotify has registered it. Grown with Dynamic Type through the accessibility
// sizes, with no cap: the rows laid out by hand measure their text from these fonts.
static UIFont *cachedScaledFont(UIFontTextStyle style, CGFloat size, BOOL bold, UIFont *__strong *slot,
                                UIContentSizeCategory __strong *cachedCategory, BOOL *cachedCustom) {
    UIContentSizeCategory category = UITraitCollection.currentTraitCollection.preferredContentSizeCategory;
    if (!category || [category isEqualToString:UIContentSizeCategoryUnspecified]) {
        category = UIApplication.sharedApplication.preferredContentSizeCategory;
    }
    NSString *face = bold ? @"SpotifyMixUI-Bold" : @"SpotifyMixUI-Regular";
    UIFont *base = nil;
    if (!*cachedCustom) base = [UIFont fontWithName:face size:size];
    BOOL custom = *cachedCustom || base != nil;
    if (*slot && *cachedCustom == custom &&
        (*cachedCategory == category || [*cachedCategory isEqualToString:category])) {
        return *slot;
    }
    if (!base) {
        base = (custom ? [UIFont fontWithName:face size:size] : nil) ?: [UIFont systemFontOfSize:size weight:bold ? UIFontWeightSemibold : UIFontWeightRegular];
    }
    UIFont *result = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base];
    *slot = result;
    *cachedCategory = [category copy];
    *cachedCustom = custom;
    return result;
}

UIFont *SGTitleFont(void) {
    static UIFont *cached;
    static UIContentSizeCategory category;
    static BOOL custom;
    return cachedScaledFont(UIFontTextStyleBody, 13, NO, &cached, &category, &custom);
}

UIFont *SGBoldTitleFont(void) {
    static UIFont *cached;
    static UIContentSizeCategory category;
    static BOOL custom;
    return cachedScaledFont(UIFontTextStyleBody, 13, YES, &cached, &category, &custom);
}

UIFont *SGPageFont(CGFloat size, BOOL bold) {
    UIFont *base = [UIFont fontWithName:bold ? @"SpotifyMixUI-Bold" : @"SpotifyMixUI-Regular" size:size]
        ?: [UIFont systemFontOfSize:size weight:bold ? UIFontWeightSemibold : UIFontWeightRegular];
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:base];
}

UIFont *SGSearchFont(void) {
    static UIFont *cached;
    static UIContentSizeCategory category;
    static BOOL custom;
    return cachedScaledFont(UIFontTextStyleSubheadline, 15, NO, &cached, &category, &custom);
}

UIFont *SGSubtitleFont(void) {
    static UIFont *cached;
    static UIContentSizeCategory category;
    static BOOL custom;
    return cachedScaledFont(UIFontTextStyleFootnote, 11, NO, &cached, &category, &custom);
}
UIFont *SGCappedFont(UIFont *font, CGFloat largest) {
    return font.pointSize > largest ? [font fontWithSize:largest] : font;
}

UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    UIContentSizeCategory current = UIApplication.sharedApplication.preferredContentSizeCategory;
    if (largest && UIContentSizeCategoryCompareToCategory(current, largest) == NSOrderedDescending) current = largest;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:current];
    CGFloat size = [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:traits].pointSize;
    return [UIFont systemFontOfSize:size weight:weight];
}

void SGPositionPinnedPreview(UITableView *table, UIView *header, CGFloat height) {
    UIEdgeInsets insets = table.contentInset;
    if (insets.top != height) {
        BOOL top = table.contentOffset.y <= 0.5 - table.adjustedContentInset.top;
        insets.top = height;
        table.contentInset = insets;
        table.verticalScrollIndicatorInsets = insets;
        if (top) table.contentOffset = CGPointMake(table.contentOffset.x, -table.adjustedContentInset.top);
    }
    header.frame = CGRectMake(0, table.contentOffset.y + table.adjustedContentInset.top - height, table.bounds.size.width, height);
    [table bringSubviewToFront:header];
}

void SGPresentInformation(UIViewController *presenter, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    if (!presenter || presenter.presentedViewController || [presenter isKindOfClass:UIDocumentPickerViewController.class] || presenter.isBeingDismissed) {
        SGPresentAfterMenu(alert);
        return;
    }
    SGPresentDark(alert);
    [presenter presentViewController:alert animated:YES completion:nil];
}

void SGAskToErase(NSString *title, NSString *message, NSString *button, void (^then)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { then(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentAfterMenu(alert);
}

UIFont *SGMonospacedDigitsFont(UIFont *font) {
    if (!font) return nil;
    NSArray *features = @[@{UIFontFeatureTypeIdentifierKey: @(kNumberSpacingType), UIFontFeatureSelectorIdentifierKey: @(kMonospacedNumbersSelector)}];
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorFeatureSettingsAttribute: features}];
    return [UIFont fontWithDescriptor:descriptor size:font.pointSize];
}

BOOL SGAccessibilityTextSize(void) {
    return UIContentSizeCategoryIsAccessibilityCategory(UIApplication.sharedApplication.preferredContentSizeCategory);
}

CGFloat SGTextHeight(NSString *text, UIFont *font, CGFloat width) {
    if (!text.length) return 0;
    return ceil([text boundingRectWithSize:CGSizeMake(MAX(1, width), CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: font} context:nil].size.height);
}

CGFloat SGSliderTextHeight(NSString *title, NSString *subtitle, CGFloat width) {
    CGFloat line = ceil(SGTitleFont().lineHeight);
    CGFloat height = SGAccessibilityTextSize() ? SGTextHeight(title, SGTitleFont(), width) + line : line;
    return height + SGTextHeight(subtitle, SGSubtitleFont(), width);
}

CGFloat SGLayOutSliderText(UILabel *title, UILabel *value, UILabel *subtitle, CGFloat x, CGFloat y, CGFloat width) {
    CGFloat line = ceil(title.font.lineHeight);
    BOOL stacked = SGAccessibilityTextSize();
    // Right to left, the value sits at the left end of the line and the title at the right.
    BOOL rtl = title.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    title.numberOfLines = stacked ? 0 : 1;
    value.textAlignment = stacked ? NSTextAlignmentNatural : rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
    if (stacked) {
        CGFloat height = SGTextHeight(title.text, title.font, width);
        title.frame = CGRectMake(x, y, width, height);
        y += height;
        value.frame = CGRectMake(x, y, width, line);
    } else {
        [value sizeToFit];
        CGFloat valueWidth = MIN(width, MAX(value.bounds.size.width, 44));
        CGFloat titleWidth = MAX(1, width - valueWidth - 8);
        value.frame = CGRectMake(rtl ? x : x + width - valueWidth, y, valueWidth, line);
        title.frame = CGRectMake(rtl ? x + width - titleWidth : x, y, titleWidth, line);
    }
    y += line;
    if (subtitle && !subtitle.hidden && subtitle.text.length) {
        subtitle.numberOfLines = 0;
        CGFloat height = SGTextHeight(subtitle.text, subtitle.font, width);
        subtitle.frame = CGRectMake(x, y, width, height);
        y += height;
    }
    return y;
}

UIFont *SGSpotifyListFont(void) { return sg_spotifyFont ?: [UIFont systemFontOfSize:13 weight:UIFontWeightBold]; }

UIImageView *SGSymbolView(NSString *name, CGFloat size, UIImageSymbolWeight weight, CGFloat box) {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
    UIImageView *view = [[UIImageView alloc] initWithImage:image];
    view.tintColor = SGPagePrimary();
    view.contentMode = UIViewContentModeCenter;
    view.frame = CGRectMake(0, 0, box, box);
    return view;
}

// A gray note in a wrapper view, for the table header and footer.
UIView *SGNote(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    UIView *wrapper = [UIView new];
    [wrapper addSubview:label];
    return wrapper;
}

// Header and footer views keep the height they are given, so size them to their text. Only the
// size is compared: the table moves the footer's origin itself, and reassigning on that would
// loop forever.
void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom) {
    UILabel *label = wrapper.subviews.firstObject;
    label.textColor = SGGrey();
    label.font = SGSubtitleFont();
    CGFloat inset = table.layoutMargins.left + 16;
    CGFloat width = table.bounds.size.width - inset - table.layoutMargins.right - 16;
    CGFloat height = ceil([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    label.frame = CGRectMake(inset, top, width, height);
    CGSize size = CGSizeMake(table.bounds.size.width, top + height + bottom);
    if (CGSizeEqualToSize(wrapper.bounds.size, size)) return;
    wrapper.frame = (CGRect){wrapper.frame.origin, size};
    if (wrapper == table.tableHeaderView) table.tableHeaderView = wrapper;
    else table.tableFooterView = wrapper;
}

// The bars found in a window, held weakly and hidden or not, so a layout measures them without
// walking the window's view tree (Spotify's is large, and a scroll lays the table out on every frame).
@interface SGBarsMemory : NSObject
@property (nonatomic, weak) UITableView *lastTable;
@property (nonatomic, strong) NSHashTable<UIView *> *bars;
@property (nonatomic) NSUInteger generation;
@end

@implementation SGBarsMemory
@end

static const void *kBarsMemoryKey = &kBarsMemoryKey;

static Class tabBarClass, nowPlayingClass;

// Counts the times a bar was put into a window or taken out of one, anywhere. UIKit calls
// -didMoveToWindow on the main thread, where the layouts that read this run too.
static NSUInteger barGeneration;

// The bar classes tell the count when one of their views changes window, which is the one signal a table has
// that a bar came or went. The classes are the ones the walk below recognizes, and each is given its own
// -didMoveToWindow that counts and then runs the one it had; no other class and no UIView method is touched.
static void hookBarMoves(Class cls) {
    SEL moved = @selector(didMoveToWindow);
    Method method = class_getInstanceMethod(cls, moved);
    IMP original = method_getImplementation(method);
    class_replaceMethod(cls, moved, imp_implementationWithBlock(^(UIView *view) {
        barGeneration++;
        ((void (*)(UIView *, SEL))original)(view, moved);
    }), method_getTypeEncoding(method));
    // Instances may already have moved into a cached window before this hook.
    barGeneration++;
}

static void countBarMoves(void) {
    if (tabBarClass && nowPlayingClass) return;
    if (!tabBarClass) {
        Class tab = objc_lookUpClass("_TtC23NavigationUI_TabBarImpl10TabBarView");
        for (Class ancestor = tab; ancestor; ancestor = class_getSuperclass(ancestor)) {
            if (ancestor != UIView.class) continue;
            tabBarClass = tab;
            hookBarMoves(tab);
            break;
        }
    }
    if (!nowPlayingClass) {
        nowPlayingClass = SGFileprivateViewClass("_TtC22NowPlaying_BarPageImplP33_CCC0D2EEA6D4725EECD8965E8C38C86D20TouchPassthroughView", UIView.class);
        if (nowPlayingClass) hookBarMoves(nowPlayingClass);
    }
}

// All pages in this window share its walk until a bar comes or goes.
static NSArray<UIView *> *barsIn(UIWindow *window, UITableView *table) {
    SGBarsMemory *memory = objc_getAssociatedObject(window, kBarsMemoryKey);
    if (memory.lastTable != table || memory.generation != barGeneration) countBarMoves();
    memory.lastTable = table;
    if (memory && memory.generation == barGeneration) return memory.bars.allObjects;
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    SGForEachView(window, ^(UIView *v) {
        if ((tabBarClass && [v isKindOfClass:tabBarClass]) || (nowPlayingClass && [v isKindOfClass:nowPlayingClass])) [found addObject:v];
    });
    if (!memory) {
        memory = [SGBarsMemory new];
        memory.lastTable = table;
        objc_setAssociatedObject(window, kBarsMemoryKey, memory, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    memory.bars = [NSHashTable weakObjectsHashTable];
    for (UIView *bar in found) [memory.bars addObject:bar];
    memory.generation = barGeneration;
    return found;
}

CGFloat (^SGPlayerBarDrop)(void);
CGRect (^SGPlayerBarRow)(UIView *host);
CGRect (^SGPageAccessoryRow)(UIView *host);
NSNotificationName const SGPlayerBarMovedNotification = @"SGPlayerBarMoved";

void SGPlayerBarMoved(void) {
    SGRestartBarFollowPlayer();
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerBarMovedNotification object:nil];
}

CGFloat SGBarBottomInsetForView(UIView *view, CGFloat *floating) {
    UIWindow *window = view.window;
    CGFloat drop = SGPlayerBarDrop ? MAX(0, SGPlayerBarDrop()) : 0;
    CGFloat top = window.bounds.size.height, moved = top;
    BOOL oneRow = window.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact;
    for (UIView *v in window ? barsIn(window, (UITableView *)view) : nil) {
        if (v.hidden || v.alpha == 0 || v.bounds.size.height == 0) continue;
        BOOL player = [v isKindOfClass:nowPlayingClass];
        if (oneRow && player) continue;
        CGFloat y = SGFrameIn(v, window).origin.y;
        top = MIN(top, y);
        moved = MIN(moved, y + (player ? drop : 0));
    }
    CGFloat height = window.bounds.size.height, safe = view.safeAreaInsets.bottom;
    if (floating) {
        // Spotify reserves the expanded player in the safe area even when its card drops into
        // the tab row. The page itself can end above the window bottom at the offline banner.
        CGFloat foot = SGPlayerBarDrop && !oneRow && top < height ? CGRectGetMaxY(SGFrameIn(view, window)) : height;
        CGFloat covered = foot - moved;
        CGRect row = SGPageAccessoryRow && !oneRow && window ? SGPageAccessoryRow(window) : CGRectNull;
        if (!CGRectIsNull(row)) *floating = CGRectGetMaxY(SGFrameIn(view, window)) - CGRectGetMinY(row) - safe;
        else *floating = (moved > top ? covered : MAX(safe, covered)) - safe;
    }
    return MAX(0, height - top - safe);
}

// The now playing bar and the tab bar float over the content, and the safe area does not cover
// them, so the pages inset themselves by however much of the window the bars take.
void SGInsetForBars(UITableView *table) {
    CGFloat floating, bottom = SGBarBottomInsetForView(table, &floating);
    SGPlaceRestartBar(table, floating);
    bottom += SGRestartBarRoom(table);
    if (table.contentInset.bottom == bottom) return;
    UIEdgeInsets inset = table.contentInset;
    inset.bottom = bottom;
    table.contentInset = inset;
    table.verticalScrollIndicatorInsets = inset;
}

static BOOL roomy(UIView *view) {
    UITraitCollection *traits = view.traitCollection;
    return traits.horizontalSizeClass == UIUserInterfaceSizeClassRegular && traits.verticalSizeClass == UIUserInterfaceSizeClassRegular;
}

static BOOL oneSided(UIView *view) {
    return fabs(view.safeAreaInsets.left - view.safeAreaInsets.right) >= 1;
}

void SGFitPageColumn(UITableViewController *page) {
    static const CGFloat kColumn = 672;
    UITableView *table = page.tableView;
    UIEdgeInsets added = page.additionalSafeAreaInsets, safe = table.safeAreaInsets;
    CGFloat side = 0;
    if (roomy(table)) {
        CGFloat margin = table.layoutMargins.left - safe.left;
        CGFloat room = table.bounds.size.width - (safe.left - added.left) - (safe.right - added.right);
        side = MAX(0, (room - kColumn) / 2 - margin);
    }
    if (added.left == side && added.right == side) return;
    added.left = added.right = side;
    page.additionalSafeAreaInsets = added;
}

UIEdgeInsets SGPageColumnSides(UIView *view) {
    UIEdgeInsets safe = view.safeAreaInsets;
    return roomy(view) || oneSided(view) ? UIEdgeInsetsMake(0, safe.left, 0, safe.right) : UIEdgeInsetsZero;
}

// Include the inactive fold so the bars stay put as the screen bends.
static CGFloat foldEnd(UIView *view) {
    SEL regions = NSSelectorFromString(@"reservedRegionsOfKind:options:");
    if (![view respondsToSelector:regions]) return 0;
    id kind = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"UIViewReservedRegionKind"), NSSelectorFromString(@"divisionRegionKind"));
    const NSUInteger includeInactive = 1;
    for (id region in ((NSArray *(*)(id, SEL, id, NSUInteger))objc_msgSend)(view, regions, kind, includeInactive)) {
        CGRect frame = [[region valueForKey:@"frame"] CGRectValue];
        if (frame.size.height > frame.size.width) return CGRectGetMaxX(frame);
    }
    return 0;
}

BOOL SGPageBarSpan(UIView *host, UITableView *table, CGFloat widest, CGFloat *x, CGFloat *width) {
    static const CGFloat kLeastBar = 200;
    if (!roomy(table) && !oneSided(table)) {
        CGRect row = SGPageAccessoryRow && host.traitCollection.verticalSizeClass != UIUserInterfaceSizeClassCompact
            ? SGPageAccessoryRow(host) : CGRectNull;
        if (CGRectIsNull(row)) return NO;
        *width = MIN(row.size.width, widest);
        *x = CGRectGetMidX(row) - *width / 2;
        return YES;
    }
    UIEdgeInsets margins = table.layoutMargins;
    CGFloat left = margins.left, right = host.bounds.size.width - margins.right, fold = foldEnd(host);
    if (fold > left && right - fold >= kLeastBar) left = fold;
    *width = MIN(right - left, widest);
    *x = left == fold ? left : (left + right - *width) / 2;
    return YES;
}

// The pages follow the running look's accent color, read here by its key so the page framework depends on no
// layer: the native look's (Native/Appearance) or the redesign's (Redesigned/Kit/SGRAccent.h).
static NSString *const kAccentKey = @"spotifyglass.accent";
static NSString *const kRedesignAccentKey = @"spotifyglass.redesign.accent";

static UIColor *lookAccent(void) {
    NSInteger rgb = SGInt(SGRedesignedUI() ? kRedesignAccentKey : kAccentKey, -1);
    if (rgb < 0 || rgb > 0xFFFFFF) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

UIColor *SGGreen(void) { return SGPageColors.accent ?: lookAccent() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1]; }
// Relative sRGB luminance, shared by filled controls and small marks on the dark cards.
static CGFloat luminance(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    [color getRed:&r green:&g blue:&b alpha:&a];
    CGFloat (^linear)(CGFloat) = ^CGFloat(CGFloat c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); };
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
}

UIColor *SGOnAccent(void) {
    CGFloat light = luminance(SGGreen());
    return (light + 0.05) / 0.05 >= 1.05 / (light + 0.05) ? UIColor.blackColor : UIColor.whiteColor;
}

UIColor *SGAccentMark(void) {
    if (SGPageColors) return SGPageColors.accent;
    CGFloat contrast = (luminance(SGGreen()) + 0.05) / (luminance(SGCardBackground()) + 0.05);
    return contrast >= (UIAccessibilityDarkerSystemColorsEnabled() ? 4.5 : 3) ? SGGreen() : UIColor.whiteColor;
}

UIColor *SGAccentFill(void) {
    UIColor *accent = SGGreen();
    if (SGPageColors) return accent;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [accent getRed:&r green:&g blue:&b alpha:&a];
    CGFloat minimum = 3 * (luminance(SGCardBackground()) + 0.05) - 0.05;
    for (CGFloat white = 0; white < 1; white += 0.05) {
        UIColor *fill = white == 0 ? accent : [UIColor colorWithRed:r + (1 - r) * white green:g + (1 - g) * white blue:b + (1 - b) * white alpha:1];
        if (luminance(fill) >= minimum) return fill;
    }
    return accent;
}

const CGFloat SGCardRadius = 26;

void SGDressTable(UITableView *table) {
    table.backgroundColor = SGPageBackground();
    table.separatorColor = SGPageColors.hairline ?: [UIColor colorWithWhite:1 alpha:0.1];
    table.sectionHeaderTopPadding = 0;
}

UIColor *SGRed(void) {
    if (SGPageColors.style == UIUserInterfaceStyleLight) return [UIColor colorWithRed:0.64 green:0.03 blue:0.06 alpha:1];
    return [UIColor colorWithRed:0xFF / 255.0 green:0x45 / 255.0 blue:0x3A / 255.0 alpha:1];
}
UIColor *SGPageBackground(void) { return SGPageColors.canvas ?: UIColor.blackColor; }
UIColor *SGCardBackground(void) { return SGPageColors.card ?: [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:1]; }

// 29pt with a 7pt continuous corner and the glyph at 16pt, the size Settings draws its own; a row's title
// starts 13pt after it, as before the tiles grew, so the pages' own separator insets still line up.
const CGFloat SGTileRowInset = 16 + 29 + 13;

UIImage *SGTileImageTinted(NSString *symbol, UIColor *color) {
    if (!symbol || !color) return nil;
    static NSCache<NSArray *, UIImage *> *tiles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tiles = [NSCache new];
        tiles.countLimit = 64;
    });
    // A system color is drawn in its dark appearance, the one the pages wear, whatever the phone's.
    color = [color resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    CGFloat red, green, blue, alpha;
    NSArray *key = [color getRed:&red green:&green blue:&blue alpha:&alpha]
        ? @[[symbol copy], @(red), @(green), @(blue), @(alpha), @(format.scale)] : nil;
    UIImage *cached = key ? [tiles objectForKey:key] : nil;
    if (cached) return cached;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGRect box = CGRectMake(0, 0, 29, 29);
    UIImage *tile = [[[UIGraphicsImageRenderer alloc] initWithSize:box.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:7] fill];
        // A wide glyph is fitted inside the square's padding rather than over its edge.
        CGSize size = glyph.size;
        CGFloat fit = MIN(1, MIN(21 / size.width, 21 / size.height));
        size = CGSizeMake(size.width * fit, size.height * fit);
        [glyph drawInRect:CGRectMake((box.size.width - size.width) / 2, (box.size.height - size.height) / 2, size.width, size.height)];
    }];
    tile = [tile imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if (key) [tiles setObject:tile forKey:key];
    return tile;
}

UIImage *SGTileImage(NSString *symbol) {
    return SGTileImageTinted(symbol, [UIColor colorWithRed:0x8E / 255.0 green:0x8E / 255.0 blue:0x93 / 255.0 alpha:1]);
}

UIImageView *SGChevronView(void) {
    UIImageView *chevron = SGSymbolView(@"chevron.forward", 13, UIImageSymbolWeightSemibold, 16);
    chevron.tintColor = [SGPagePrimary() colorWithAlphaComponent:UIAccessibilityDarkerSystemColorsEnabled() ? 0.55 : 0.3];
    return chevron;
}

UIImageView *SGOutsideArrow(void) {
    UIImageView *arrow = SGSymbolView(@"arrow.up.right", 13, UIImageSymbolWeightSemibold, 16);
    arrow.tintColor = SGChevronView().tintColor;
    return arrow;
}

@interface SGReadingPairView : UIView
@property (nonatomic, strong) UIView *first, *second;
@property (nonatomic) BOOL hasInfo;
@end

@implementation SGReadingPairView
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat firstWidth = _first.bounds.size.width, secondWidth = _second.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _first.center = CGPointMake(rtl ? width - firstWidth / 2 : firstWidth / 2, height / 2);
    _second.center = CGPointMake(rtl ? secondWidth / 2 : width - secondWidth / 2, height / 2);
}
@end

UIView *SGReadingPair(UIView *first, UIView *second, CGFloat gap) {
    CGFloat height = MAX(first.bounds.size.height, second.bounds.size.height);
    SGReadingPairView *pair = [[SGReadingPairView alloc] initWithFrame:CGRectMake(0, 0, first.bounds.size.width + gap + second.bounds.size.width, height)];
    pair.first = first;
    pair.second = second;
    [pair addSubview:first];
    if (second) [pair addSubview:second];
    return pair;
}

static const CGFloat kValueMaxWidth = 170;

BOOL SGValueTooWide(NSString *value, BOOL besideInfo) {
    CGFloat room = kValueMaxWidth - (besideInfo ? 50 : 0);   // the ⓘ and its gap
    return ceil([value sizeWithAttributes:@{NSFontAttributeName: SGTitleFont()}].width) > room;
}

UILabel *SGValueLabel(NSString *value) {
    UILabel *label = [UILabel new];
    label.font = SGTitleFont();
    label.textColor = SGGrey();
    label.text = value;
    [label sizeToFit];
    return label;
}

UIView *SGLabelAndChevron(UILabel *label) {
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [label sizeToFit];
    if (label.bounds.size.width > kValueMaxWidth) label.bounds = CGRectMake(0, 0, kValueMaxWidth, label.bounds.size.height);
    return SGReadingPair(label, SGChevronView(), 6);
}

UIView *SGValueAndChevron(NSString *value) { return SGLabelAndChevron(SGValueLabel(value)); }

void SGEndWithValue(UITableViewCell *cell, NSString *value) {
    if (!SGAccessibilityTextSize()) {
        cell.accessoryView = SGValueAndChevron(value);
        return;
    }
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    content.secondaryText = content.secondaryText.length ? [NSString stringWithFormat:@"%@\n%@", value, content.secondaryText] : value;
    cell.contentConfiguration = content;
    cell.accessoryView = SGChevronView();
}

UIButton *SGMenuButton(NSString *title, NSString *value, BOOL besideInfo, NSArray<UIMenuElement *> *items) {
    UIButtonConfiguration *look = [UIButtonConfiguration plainButtonConfiguration];
    NSString *shown = SGAccessibilityTextSize() || SGValueTooWide(value, besideInfo) ? nil : value;   // under the title instead
    look.attributedTitle = shown ? [[NSAttributedString alloc] initWithString:shown attributes:@{NSFontAttributeName: SGTitleFont()}] : nil;
    look.titleLineBreakMode = NSLineBreakByTruncatingTail;
    look.image = [UIImage systemImageNamed:@"chevron.up.chevron.down" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold]];
    look.imagePlacement = NSDirectionalRectEdgeTrailing;
    look.imagePadding = 5;
    look.baseForegroundColor = SGGrey();
    // With the value under the title the arrows are all there is to touch, so they keep about 44pt of width.
    look.contentInsets = NSDirectionalEdgeInsetsMake(14, shown ? 12 : 32, 14, 0);
    UIButton *button = [UIButton buttonWithConfiguration:look primaryAction:nil];
    button.menu = [UIMenu menuWithChildren:items];
    button.showsMenuAsPrimaryAction = YES;
    button.accessibilityLabel = title;
    button.accessibilityValue = value;
    [button sizeToFit];
    CGFloat most = kValueMaxWidth + 30;
    if (button.bounds.size.width > most) button.bounds = CGRectMake(0, 0, most, button.bounds.size.height);
    return button;
}

void SGEndWithMenu(UITableViewCell *cell, UIView *end, NSString *value) {
    cell.accessoryView = end;
    if (!SGAccessibilityTextSize() && !SGValueTooWide(value, end != SGEndWithoutInfo(end))) return;
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    content.secondaryText = content.secondaryText.length ? [NSString stringWithFormat:@"%@\n%@", value, content.secondaryText] : value;
    cell.contentConfiguration = content;
}

UIView *SGEndWithoutInfo(UIView *end) {
    SGReadingPairView *pair = (SGReadingPairView *)end;
    return [pair isKindOfClass:SGReadingPairView.class] && pair.hasInfo ? pair.second : end;
}

UIView *SGWithInfo(UIView *end, void (^tapped)(void)) {
    UIButton *info = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *symbol = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    [info setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:symbol] forState:UIControlStateNormal];
    info.tintColor = SGGrey();
    info.accessibilityLabel = SGL(@"settings.page.info.a11y", @"About this setting");
    [info addAction:[UIAction actionWithHandler:^(UIAction *action) { tapped(); }] forControlEvents:UIControlEventTouchUpInside];
    info.frame = CGRectMake(0, 0, 44, 44);
    if ([end isKindOfClass:UISwitch.class]) [end sizeToFit];
    SGReadingPairView *box = (SGReadingPairView *)SGReadingPair(info, end, 0);
    box.hasInfo = YES;
    return box;
}

static char kGlassSheetKey;

void SGGlassSheet(UINavigationController *sheet) {
    if (@available(iOS 26, *)) {
        objc_setAssociatedObject(sheet, &kGlassSheetKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sheet.view.backgroundColor = UIColor.clearColor;
    }
}

BOOL SGOnGlassSheet(UIViewController *page) {
    return objc_getAssociatedObject(page.navigationController, &kGlassSheetKey) != nil;
}

CGFloat SGSectionHeaderHeight(void) { return UITableViewAutomaticDimension; }
const CGFloat SGSectionGap = 20;

@interface SGPageCell : UITableViewCell
@property (nonatomic) CGFloat endAlpha;
@end

@implementation SGPageCell
- (void)placeEnd {
    UIView *end = self.accessoryView;
    if (!end) return;
    if (end.alpha != self.endAlpha) end.alpha = self.endAlpha;
    if (self.editing) return;
    CGRect frame = end.frame;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    frame.origin.x = rtl ? self.safeAreaInsets.left + 16 : self.bounds.size.width - self.safeAreaInsets.right - 16 - frame.size.width;
    end.frame = frame;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self placeEnd];
}

- (CGSize)systemLayoutSizeFittingSize:(CGSize)size withHorizontalFittingPriority:(UILayoutPriority)horizontal verticalFittingPriority:(UILayoutPriority)vertical {
    CGSize fitting = [super systemLayoutSizeFittingSize:size withHorizontalFittingPriority:horizontal verticalFittingPriority:vertical];
    [self placeEnd];
    return fitting;
}
@end

void SGSetEndAlpha(UITableViewCell *cell, CGFloat alpha) {
    if ([cell isKindOfClass:SGPageCell.class]) ((SGPageCell *)cell).endAlpha = alpha;
    cell.accessoryView.alpha = alpha;
}

void SGSeparatorFrom(UITableViewCell *cell, CGFloat start) {
    static CGFloat end;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        end = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil].separatorInset.right;
    });
    cell.separatorInset = UIEdgeInsetsMake(0, start, 0, end);
}

// The type the titles are drawn in. Equal parts, while each word fits one in type no smaller than 11 pt; where the
// longest does not ("Meilleure qualité" among four), `byWords` is set and each part is as wide as its word.
static UIFont *segmentFont(NSArray<NSString *> *titles, CGFloat width, BOOL *byWords) {
    static const CGFloat kSmallest = 11, kPadding = 12;
    UIFont *font = SGTitleFont();
    CGFloat widest = 0, all = 0, room = width / MAX((CGFloat)1, titles.count) - kPadding;
    for (NSString *title in titles) {
        CGFloat word = [title sizeWithAttributes:@{NSFontAttributeName: font}].width;
        widest = MAX(widest, word);
        all += word;
    }
    if (byWords) *byWords = NO;
    if (room <= 0 || widest <= room) return font;
    CGFloat equal = floor(font.pointSize * room / widest);
    if (equal >= kSmallest) return [font fontWithSize:equal];
    if (byWords) *byWords = YES;
    CGFloat space = width - kPadding * titles.count;
    return all <= space ? font : [font fontWithSize:MAX(kSmallest, floor(font.pointSize * space / all))];
}

static CGFloat segmentHeight(UIFont *font) { return MAX(32, ceil(font.lineHeight) + 14); }

CGFloat SGSegmentsHeight(NSArray<NSString *> *titles, CGFloat width) {
    return segmentHeight(segmentFont(titles, width, NULL));
}

CGFloat SGFitSegments(UISegmentedControl *control, CGFloat width) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSUInteger i = 0; i < control.numberOfSegments; i++) [titles addObject:[control titleForSegmentAtIndex:i] ?: @""];
    BOOL byWords;
    UIFont *font = segmentFont(titles, width, &byWords);
    // Called from layout, and setting the same font or widths again would ask for another.
    if (control.apportionsSegmentWidthsByContent != byWords) control.apportionsSegmentWidthsByContent = byWords;
    NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: SGPagePrimary()};
    NSDictionary *current = [control titleTextAttributesForState:UIControlStateNormal];
    if (![current[NSFontAttributeName] isEqual:font] || ![current[NSForegroundColorAttributeName] isEqual:SGPagePrimary()]) {
        [control setTitleTextAttributes:attributes forState:UIControlStateNormal];
    }
    return segmentHeight(font);
}

void SGDressSearchBar(UISearchBar *bar) {
    bar.searchBarStyle = UISearchBarStyleMinimal;
    bar.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    bar.keyboardAppearance = SGPageKeyboard();
    bar.tintColor = SGAccentMark();
    bar.searchTextField.font = SGSearchFont();
    bar.searchTextField.textColor = SGPagePrimary();
    bar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    bar.autocorrectionType = UITextAutocorrectionTypeNo;
}

CGFloat SGSearchBarHeight(void) { return MAX(44, ceil(SGSearchFont().lineHeight) + 22); }

void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title;
    content.secondaryText = subtitle;
    content.textProperties.font = SGTitleFont();
    content.textProperties.color = color ?: SGPagePrimary();
    content.secondaryTextProperties.font = SGSubtitleFont();
    content.secondaryTextProperties.color = SGGrey();
    content.textToSecondaryTextVerticalPadding = 2;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(11, 16, 11, 16);
    if (symbolName) {
        content.image = [UIImage systemImageNamed:symbolName withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]];
        content.imageProperties.tintColor = content.textProperties.color;
        content.imageToTextPadding = 13;
    }
    cell.contentConfiguration = content;
    cell.backgroundColor = SGCardBackground();
    SGSeparatorFrom(cell, symbolName ? 48 : 16);
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
}

void SGFillActionCell(UITableViewCell *cell, NSString *title, NSString *subtitle, BOOL erases) {
    SGFillCell(cell, title, subtitle, erases ? SGRed() : SGAccentMark(), nil);
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessibilityTraits = UIAccessibilityTraitButton;
}

UIView *SGSectionHeader(UITableView *table, NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = SGSubtitleFont();
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.accessibilityTraits = UIAccessibilityTraitHeader;
    UIView *header = [UIView new];
    [header addSubview:label];
    NSLayoutConstraint *trailing = [label.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16];
    trailing.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16], trailing,
        [label.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-7],
        [label.topAnchor constraintGreaterThanOrEqualToAnchor:header.topAnchor constant:7],
        [header.heightAnchor constraintGreaterThanOrEqualToConstant:38],
    ]];
    return header;
}

static const CGFloat kFooterTop = 8, kFooterBottom = 4;

static CGFloat footerTextHeight(UITableView *table, NSString *text) {
    // An inset grouped table narrows its footers by its side margins, and the label wraps at that width.
    CGFloat inset = table.style == UITableViewStyleInsetGrouped ? table.layoutMargins.left + table.layoutMargins.right : 0;
    CGFloat width = MAX(table.bounds.size.width - inset - 32, 100);
    return ceil([text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                   options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: SGSubtitleFont()}
                                   context:nil].size.height);
}

UIView *SGSectionFooter(UITableView *table, NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    label.frame = CGRectMake(16, kFooterTop, table.bounds.size.width - 32, footerTextHeight(table, text));
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionFooterHeight(table, text))];
    [footer addSubview:label];
    return footer;
}

CGFloat SGSectionFooterHeight(UITableView *table, NSString *text) {
    return kFooterTop + footerTextHeight(table, text) + kFooterBottom;
}

UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:identifier]
        ?: [[SGPageCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    SGSetEndAlpha(cell, 1);
    return cell;
}

// Spotify's list titles carry its typeface at 13pt.
void SGAdoptFonts(UIView *list, UIView *row) {
    if (sg_spotifyFont) return;
    SGForEachView(list, ^(UIView *v) {
        if (sg_spotifyFont || ![v isKindOfClass:UILabel.class] || SGIsInside(v, row)) return;
        UILabel *label = (UILabel *)v;
        if (label.text.length >= 2 && label.font.pointSize == 13) sg_spotifyFont = label.font;
    });
}

UIViewController *SGTopController(void) {
    UIViewController *top = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden) continue;
            if (!top || window.isKeyWindow) top = window.rootViewController;
        }
    }
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

@interface SGPopoverStyle : NSObject <UIPopoverPresentationControllerDelegate>
@end

@implementation SGPopoverStyle
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller
                                                               traitCollection:(UITraitCollection *)traits {
    return UIModalPresentationNone;
}
@end

void SGPresentPopover(UIViewController *panel, UIView *from) {
    if (!from.window) return;
    static SGPopoverStyle *style;
    if (!style) style = [SGPopoverStyle new];
    panel.modalPresentationStyle = UIModalPresentationPopover;
    UIPopoverPresentationController *popover = panel.popoverPresentationController;
    popover.sourceView = from;
    popover.sourceRect = from.bounds;
    // A phone on its side has room for a panel beside the button, not over or under it.
    BOOL sideways = from.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact;
    // Nothing fits beside a whole row.
    sideways = sideways && from.bounds.size.width < from.window.bounds.size.width / 2;
    popover.permittedArrowDirections = sideways ? UIPopoverArrowDirectionLeft | UIPopoverArrowDirectionRight
                                                : UIPopoverArrowDirectionUp | UIPopoverArrowDirectionDown;
    popover.delegate = style;
    SGPresentAfterMenu(panel);
}

// Runs `then` with the top controller once no menu or file picker is still going away.
static void whenSettled(void (^then)(UIViewController *top)) {
    __block int tries = 0;
    __block void (^again)(void);
    again = ^{
        UIViewController *top = SGTopController();
        // A file picker calls its delegate before it starts to close, and takes what is presented over it along.
        BOOL picker = [top isKindOfClass:UIDocumentPickerViewController.class];
        if ((picker || top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator) && ++tries < (picker ? 100 : 20)) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), again);
            return;
        }
        again = nil;
        then(top);
    };
    dispatch_async(dispatch_get_main_queue(), again);
}

void SGPresentAfterMenu(UIViewController *panel) {
    SGPresentDark(panel);
    UIView *from = panel.modalPresentationStyle == UIModalPresentationPopover ? panel.popoverPresentationController.sourceView : nil;
    whenSettled(^(UIViewController *top) {
        if (from && (!from.window || from.window != top.viewIfLoaded.window)) return;
        [top presentViewController:panel animated:YES completion:nil];
    });
}

#pragma mark - notes that only inform

@interface SGInfoPanel : UIViewController
- (instancetype)initWithTitle:(NSString *)title message:(NSString *)message width:(CGFloat)width;
@end

@implementation SGInfoPanel {
    UILabel *_heading;
    UIScrollView *_scroll;
}

static const CGFloat kInfoPad = 16, kInfoGap = 8;

- (instancetype)initWithTitle:(NSString *)title message:(NSString *)message width:(CGFloat)width {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _heading = [UILabel new];
    _heading.font = SGBoldTitleFont();
    _heading.textColor = UIColor.whiteColor;
    _heading.numberOfLines = 0;
    _heading.text = title;
    _heading.accessibilityTraits = UIAccessibilityTraitHeader;
    UILabel *body = [UILabel new];
    body.font = SGTitleFont();
    body.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    body.numberOfLines = 0;
    body.text = message;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_heading, body]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = kInfoGap;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:stack];
    [self.view addSubview:_scroll];
    UILayoutGuide *room = self.view.safeAreaLayoutGuide;   // leaves out the arrow
    UILayoutGuide *content = _scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_scroll.topAnchor constraintEqualToAnchor:room.topAnchor], [_scroll.bottomAnchor constraintEqualToAnchor:room.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:room.leadingAnchor], [_scroll.trailingAnchor constraintEqualToAnchor:room.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:kInfoPad],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-kInfoPad],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:kInfoPad],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-kInfoPad],
        [stack.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-2 * kInfoPad],
    ]];
    CGFloat text = width - 2 * kInfoPad;
    self.preferredContentSize = CGSizeMake(width, SGTextHeight(title, _heading.font, text) + kInfoGap
                                                      + SGTextHeight(message, body.font, text) + 2 * kInfoPad);
    return self;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_scroll flashScrollIndicators];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _heading);
}

- (BOOL)accessibilityPerformEscape {
    [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
    return YES;
}

@end

void SGShowInfo(NSString *title, NSString *message, UIView *from) {
    if (!from.window) return;
    CGFloat width = MIN(SGAccessibilityTextSize() ? 420 : 320, from.window.bounds.size.width - 32);
    SGPresentPopover([[SGInfoPanel alloc] initWithTitle:title message:message width:width], from);
}

UIView *SGWithInfoText(UIView *end, NSString *title, NSString *message) {
    __block __weak UIView *weakBox;
    UIView *box = SGWithInfo(end, ^{ SGShowInfo(title, message, weakBox.subviews.firstObject); });   // the ⓘ
    weakBox = box;
    return box;
}

// A plain view around the glass: UIKit puts a depth of its own on an effect view, and the tracker under the note goes by
// the note's (SGBrightBehind).
@interface SGToast : UIView
@property (nonatomic, strong) UIVisualEffectView *glass;
@end

@implementation SGToast

- (void)willMoveToSuperview:(UIView *)superview {
    [super willMoveToSuperview:superview];
    if (!superview) SGStopBehind(self);
}

- (void)dismiss {
    [UIView animateWithDuration:0.25 animations:^{ self.alpha = 0; } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}

- (BOOL)accessibilityActivate {
    [self dismiss];
    return YES;
}

@end

static __weak SGToast *sg_toast;

void SGShowToast(NSString *title, NSString *message) {
    whenSettled(^(UIViewController *top) {
        UIWindow *window = top.view.window;
        if (!window) return;
        [sg_toast removeFromSuperview];
        SGToast *toast = [SGToast new];
        sg_toast = toast;
        toast.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        SGShapeGlass(glass, 22, NO);
        toast.glass = glass;
        [toast addSubview:glass];
        NSMutableArray<UILabel *> *lines = [NSMutableArray array];
        for (NSString *text in message.length ? @[title, message] : @[title]) {
            UILabel *label = [UILabel new];
            BOOL first = !lines.count;
            label.font = SGCappedFont(first ? SGBoldTitleFont() : SGSubtitleFont(), first ? 28 : 24);
            label.textColor = first ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:0.85];
            label.textAlignment = NSTextAlignmentCenter;
            label.numberOfLines = 0;
            label.text = text;
            [lines addObject:label];
        }
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:lines];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 4;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [glass.contentView addSubview:stack];
        NSString *spoken = message.length ? [NSString stringWithFormat:@"%@. %@", title, message] : title;
        toast.isAccessibilityElement = YES;
        toast.accessibilityLabel = spoken;
        [toast addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:toast action:@selector(dismiss)]];
        toast.translatesAutoresizingMaskIntoConstraints = NO;
        // Over its siblings by depth too, so the tracker under it measures what they draw.
        toast.layer.zPosition = 1;
        [window addSubview:toast];
        UILayoutGuide *room = window.safeAreaLayoutGuide;
        NSLayoutConstraint *fill = [toast.widthAnchor constraintEqualToAnchor:room.widthAnchor constant:-32];
        fill.priority = UILayoutPriorityDefaultHigh;
        [NSLayoutConstraint activateConstraints:@[
            fill, [toast.widthAnchor constraintLessThanOrEqualToConstant:420],
            [toast.centerXAnchor constraintEqualToAnchor:room.centerXAnchor],
            [toast.topAnchor constraintEqualToAnchor:room.topAnchor constant:8],
            [stack.topAnchor constraintEqualToAnchor:toast.topAnchor constant:12],
            [stack.bottomAnchor constraintEqualToAnchor:toast.bottomAnchor constant:-12],
            [stack.leadingAnchor constraintEqualToAnchor:toast.leadingAnchor constant:18],
            [stack.trailingAnchor constraintEqualToAnchor:toast.trailingAnchor constant:-18],
        ]];
        // Dimmed as the tab bar is, when what is behind is bright.
        [window layoutIfNeeded];
        SGKeepGlassReadable(toast, glass);
        SGMeasureBehind(toast, toast.bounds);
        toast.alpha = 0;
        [UIView animateWithDuration:0.25 animations:^{ toast.alpha = 1; }];
        // Queued, so that what VoiceOver says of the screen coming back does not cut it off.
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
            [[NSAttributedString alloc] initWithString:spoken attributes:@{UIAccessibilitySpeechAttributeQueueAnnouncement: @YES}]);
        NSTimeInterval shown = MIN(10, MAX(3, spoken.length * 0.065));
        __weak SGToast *weakToast = toast;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(shown * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakToast dismiss]; });
    });
}

// The fork's repo. Its links stay hidden while this is nil.
NSString *const SGRepoURL = @"https://github.com/oneulddu/Retrine";

void SGOpenURL(NSString *url) {
    NSURL *target = url ? [NSURL URLWithString:url] : nil;
    if (![target.scheme.lowercaseString isEqual:@"https"] || !target.host.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];
    });
}
