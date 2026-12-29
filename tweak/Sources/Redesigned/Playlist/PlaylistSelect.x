// Playlist redesign: Select mode, from the Select chip over the songs. A picked row gets no grey behind it (its tick says
// it is picked), the Select chip is filled with the accent color while the mode is on, the tiles that appear (✕, Add to
// playlist, Add to queue, Remove) are glass on iOS 26 with Glass playlist chips on (always below iOS 26), and their row
// follows the now playing bar into the minimized tab bar's row and back.
// Threading: main thread only.
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Playlist.h"

@protocol SGRSelectEncoreIcon <NSObject>
@property (nonatomic, strong) UIColor *foregroundColor;
@end

static char kPaneKey, kInkKey, kWatchedKey, kPaintKey;
static const CGFloat kHighlightRadius = 6;
static Class sHostClass;
static BOOL sGlassTiles;
static __weak UIView *sg_tiles;

static UIColor *inkOnAccent(UIColor *accent) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![accent getRed:&r green:&g blue:&b alpha:&a]) return UIColor.blackColor;
    CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luma > 0.45 ? UIColor.blackColor : UIColor.whiteColor;
}

static void unshadeRow(UIView *row) {
    for (UIView *sub in row.subviews) {
        if ([sub isMemberOfClass:UIView.class] && fabs(sub.layer.cornerRadius - kHighlightRadius) < 0.5 && sub.layer.backgroundColor) sub.layer.hidden = YES;
    }
}

static void follow(void) {
    UIView *tiles = sg_tiles;
    if (!tiles.window) return;
    CGFloat shift = SGPlayerBarDrop ? SGPlayerBarDrop() : 0;
    CGAffineTransform move = tiles.hidden ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, shift);
    if (!CGAffineTransformEqualToTransform(tiles.transform, move)) tiles.transform = move;
}

static void followSoon(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ follow(); });
}

static void paintSelect(UIView *chip);

@interface SGRSelectRowWatch : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, strong) CALayer *layer;
@property (nonatomic, copy) NSString *path;
@property (nonatomic) void *context;
@end

@implementation SGRSelectRowWatch
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    UIView *view = _view;
    if (!view) return;
    if (context == &kPaintKey) {
        paintSelect(view.superview);
        __weak UIView *weakView = view;
        dispatch_async(dispatch_get_main_queue(), ^{ paintSelect(weakView.superview); });
    } else if (view.hidden) follow();
    else followSoon();
}
- (void)dealloc {
    [_layer removeObserver:self forKeyPath:_path context:_context];
}
@end

static void observe(UIView *view, NSString *path, void *context) {
    CALayer *layer = view.layer;
    if (!layer) return;
    const void *key = context ?: &kWatchedKey;
    if (objc_getAssociatedObject(view, key)) return;
    SGRSelectRowWatch *watcher = [SGRSelectRowWatch new];
    watcher.view = view;
    watcher.layer = layer;
    watcher.path = path;
    watcher.context = context;
    [layer addObserver:watcher forKeyPath:path options:0 context:context];
    objc_setAssociatedObject(view, key, watcher, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void watch(UIView *tiles) {
    sg_tiles = tiles;
    observe(tiles, @"hidden", NULL);
}

static void paintSelect(UIView *chip) {
    if (![chip.accessibilityIdentifier isEqualToString:@"PlaylistCuration.SelectButton"]) return;
    UIView *pane = SGRPlaylistChipGlass(chip);
    UIColor *accent = SGRAccent();
    Class iconClass = NSClassFromString(@"SPTEncoreIconView");
    for (UIView *part in chip.subviews) {
        if (part == pane || [part isKindOfClass:UIVisualEffectView.class] || SGClassNamed(part.class, @"Loading")) continue;
        observe(part, @"backgroundColor", &kPaintKey);
        BOOL on = part.layer.backgroundColor && CGColorGetAlpha(part.layer.backgroundColor) > 0.05;
        if (!on && !objc_getAssociatedObject(part, &kInkKey)) continue;
        if (on && !CGColorEqualToColor(part.layer.backgroundColor, accent.CGColor)) part.backgroundColor = accent;
        UIColor *ink = on ? inkOnAccent(accent) : UIColor.whiteColor;
        objc_setAssociatedObject(part, &kInkKey, on ? ink : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGForEachView(part, ^(UIView *v) {
            if ([v isKindOfClass:UILabel.class]) {
                if (![((UILabel *)v).textColor isEqual:ink]) ((UILabel *)v).textColor = ink;
            } else if (iconClass && [v isKindOfClass:iconClass] && [v respondsToSelector:@selector(foregroundColor)]) {
                id<SGRSelectEncoreIcon> icon = (id)v;
                if (![icon.foregroundColor isEqual:ink]) icon.foregroundColor = ink;
            }
        });
    }
}

BOOL SGRPlaylistSelecting(UIView *chip) {
    for (UIView *part in chip.subviews) {
        if (objc_getAssociatedObject(part, &kInkKey)) return YES;
    }
    return NO;
}

UIView *SGRPlaylistSelectHost(UIView *tile) {
    UIView *host = tile.superview;
    while (host && !(sHostClass && [host isMemberOfClass:sHostClass])) host = host.superview;
    return host;
}

static void glass(UIView *tile) {
    UIView *pane = SGRGlassCapsuleInside(tile, &kPaneKey, tile.bounds.size, NO);
    for (UIView *part in tile.subviews) {
        if (part == pane) continue;
        if (part.layer.backgroundColor) part.backgroundColor = UIColor.clearColor;
        for (UIView *sub in part.subviews) {
            if ([sub isKindOfClass:UIVisualEffectView.class]) SGRConcealView(sub);
        }
    }
}

static void glassTile(UIView *tile) {
    if (!tile.window || tile.bounds.size.width <= 1) return;
    paintSelect(tile);
    UIView *host = SGRPlaylistSelectHost(tile);
    if (!host) return;
    if (sGlassTiles) glass(tile);
    UIView *tiles = host;
    while (tiles.superview && fabs(tiles.superview.bounds.size.height - host.bounds.size.height) < 0.5) tiles = tiles.superview;
    watch(tiles);
    followSoon();
}

%ctor {
    if (!SGRedesignedUI()) return;
    sGlassTiles = SGBelowiOS26() || SGHidden(SGRKeyPlaylistGlassChips);
    Class rowClass = NSClassFromString(@"_TtC30ListUXPlatform_ListSelectionKit21SelectableContentView")
        ?: NSClassFromString(@"ListUXPlatform_ListSelectionKit.SelectableContentView");
    if (rowClass) SGRPassView(rowClass, ^(UIView *row) { unshadeRow(row); });
    sHostClass = NSClassFromString(@"_TtC42ListUXPlatformConsumers_DefaultToolbarImpl30SecondaryToolbarPinnedChipHost")
        ?: NSClassFromString(@"ListUXPlatformConsumers_DefaultToolbarImpl.SecondaryToolbarPinnedChipHost");
    SGRPassView(NSClassFromString(@"Toolbar_ChipKit.ToolbarChipControl"), ^(UIView *tile) { glassTile(tile); });
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerBarMovedNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { follow(); }];
}
