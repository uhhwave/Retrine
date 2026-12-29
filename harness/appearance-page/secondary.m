#import "../harness-fail.h"
#import "SGRGlass.h"
#import "Playlist.h"
#import "SGRSheetPopups.m"
#import "ProfilePlaylists.m"

@interface HarnessShareMenu : UIViewController @end
@implementation HarnessShareMenu @end
@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell : UICollectionViewCell @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell @end

@interface _TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar @end

@interface BackPaneObserver : NSObject @end
@implementation BackPaneObserver
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    HARNESS_CHECK(CGPointEqualToPoint([(UIView *)object center], CGPointMake(32, 37)));
}
@end

void HarnessCheckBackButton(UIView *host) {
    UIView *bar = [[_TtC28EncoreConsumerMobile_BaseKit19HeaderNavigationBar alloc] initWithFrame:host.bounds];
    bar.accessibilityIdentifier = @"PremiumDestinationPage.HeaderNavigationBar";
    UIView *button = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 64)];
    button.accessibilityIdentifier = @"Components.Header.UI.BackButton";
    button.backgroundColor = UIColor.grayColor;
    button.clipsToBounds = YES;
    [bar addSubview:button];
    UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(16, 21, 32, 32)];
    disc.layer.cornerRadius = 16;
    disc.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
    [button addSubview:disc];
    UIImage *image = [UIImage systemImageNamed:@"chevron.left"];
    UIImageView *icon = [[UIImageView alloc] initWithImage:image];
    icon.frame = CGRectMake(8, 8, 16, 16);
    [disc addSubview:icon];
    [host addSubview:bar];
    [bar layoutIfNeeded];
    UIView *pane = button.subviews.firstObject;
    HARNESS_CHECK(SGRIsGlassShape(pane) && CGSizeEqualToSize(pane.bounds.size, CGSizeMake(44, 44)));
    HARNESS_CHECK(CGPointEqualToPoint(pane.center, CGPointMake(32, 37)));
    HARNESS_CHECK([pane isKindOfClass:SGLegacyGlassView.class]);
    SGLegacyGlassView *glass = (id)pane;
    HARNESS_CHECK(glass.capsule && glass.cornerRadius == 22);
    HARNESS_CHECK(!button.clipsToBounds && !button.opaque && !disc.opaque);
    HARNESS_CHECK(!button.layer.backgroundColor || CGColorGetAlpha(button.layer.backgroundColor) == 0);
    HARNESS_CHECK(!disc.layer.backgroundColor || CGColorGetAlpha(disc.layer.backgroundColor) == 0);
    UIView *film = [UIView new];
    film.backgroundColor = UIColor.whiteColor;
    [glass.contentView addSubview:film];
    [button insertSubview:disc atIndex:0];
    BackPaneObserver *observer = [BackPaneObserver new];
    [pane addObserver:observer forKeyPath:@"center" options:0 context:NULL];
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
    [pane removeObserver:observer forKeyPath:@"center"];
    HARNESS_CHECK(button.subviews.firstObject == pane && CGPointEqualToPoint(pane.center, CGPointMake(32, 37)));
    HARNESS_CHECK([film.backgroundColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(icon.image == image && !icon.hidden && icon.alpha == 1 && icon.window == host.window);
    [bar removeFromSuperview];
}

// Each places its children only in its own layout, the way ElementView and ImageViewHolder (fill) and Encore's stack
// view (tile at 16,8) do under Liked Songs' Add songs row: below the cell's layout, after its pass has returned.
@interface HarnessFillLayout : UIView @end
@implementation HarnessFillLayout
- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView *child in self.subviews) child.frame = self.bounds;
}
@end
@interface _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder : HarnessFillLayout @end
@implementation _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder @end
@interface HarnessAddElement : HarnessFillLayout @end
@implementation HarnessAddElement
- (void)layoutSubviews {
    [super layoutSubviews];
    self.subviews.firstObject.accessibilityIdentifier = @"PlaylistCuration.AddButton";
}
@end
@interface HarnessTileStack : UIView @end
@implementation HarnessTileStack
- (void)layoutSubviews {
    [super layoutSubviews];
    self.subviews.firstObject.frame = CGRectMake(16, 8, 48, 48);
}
@end

static UIView *addTile(UIView *holder) {
    UIView *tile = [UIView new];
    tile.backgroundColor = [UIColor colorWithWhite:0x1F / 255.0 alpha:1];
    UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus"]];
    plus.frame = CGRectMake(12, 12, 24, 24);
    plus.tintColor = UIColor.whiteColor;
    [tile addSubview:plus];
    [holder addSubview:tile];
    return tile;
}

static void checkTileGlass(UIView *tile, BOOL solid) {
    HARNESS_CHECK(CGSizeEqualToSize(tile.bounds.size, CGSizeMake(48, 48)) && !SGIsVisibleColor(tile.layer.backgroundColor));
    HARNESS_CHECK(tile.subviews.count == 2 && SGRIsGlassShape(tile.subviews.firstObject) &&
                  [tile.subviews.lastObject isKindOfClass:UIImageView.class]);
    if (SGBelowiOS26()) return;
    HARNESS_CHECK(tile.layer.cornerRadius == 6);
    if (solid) return;
    if (@available(iOS 26, *)) {
        UIView *pane = tile.subviews.firstObject;
        HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && pane.window && !pane.hidden &&
                      CGRectEqualToRect(pane.frame, tile.bounds) &&
                      [((UIVisualEffectView *)pane).effect isKindOfClass:UIGlassEffect.class]);

        // The simulator doesn't refract glass. Check the transparent corner and visible + independently.
        enum { scale = 3, side = 48 * scale };
        uint8_t pixels[side][side][4] = {};
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(pixels, side, side, 8, sizeof pixels[0], rgb,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(rgb);
        HARNESS_CHECK(ctx);
        CGContextScaleCTM(ctx, scale, scale);
        [tile.layer renderInContext:ctx];
        CGContextRelease(ctx);
        HARNESS_CHECK(pixels[0][0][3] < 128 && pixels[side / 2][side / 2][0] > 200);
    }
}

static void HarnessAddSongsFirstLoad(UIView *host, BOOL stock, BOOL solid, BOOL lateMount) {
    UICollectionViewCell *add = [[_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell alloc]
        initWithFrame:CGRectMake(0, 0, 390, 64)];
    add.traitOverrides.displayScale = 3;
    if (lateMount) {
        [host addSubview:add];
        [add layoutIfNeeded];
    }
    UIView *element = [[HarnessAddElement alloc] initWithFrame:add.contentView.bounds];
    UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
    if (!lateMount) row.accessibilityIdentifier = @"PlaylistCuration.AddButton";
    row.backgroundColor = UIColor.blackColor;
    [element addSubview:row];
    UIView *stack = [[HarnessTileStack alloc] initWithFrame:CGRectZero];
    stack.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [row addSubview:stack];
    Class holderClass = lateMount ? _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder.class : HarnessFillLayout.class;
    UIView *holder = [[holderClass alloc] initWithFrame:CGRectZero];
    holder.clipsToBounds = YES;
    [stack addSubview:holder];
    UIView *tile = addTile(holder);
    if (lateMount && !stock) {
        [row addObserver:element forKeyPath:@"tag" options:0 context:NULL];
        HARNESS_CHECK(object_getClass(row) != row.class);
    }
    [add.contentView addSubview:element];
    if (lateMount) {
        // The already visible cell gets no second layout before its newly mounted content draws.
        [element layoutIfNeeded];
    } else {
        [host addSubview:add];
        [add layoutIfNeeded];
    }
    HARNESS_CHECK(CGSizeEqualToSize(row.bounds.size, add.bounds.size));
    if (stock) {
        HARNESS_CHECK(SGIsVisibleColor(tile.layer.backgroundColor) && tile.subviews.count == 1);
        [add removeFromSuperview];
        return;
    }
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    checkTileGlass(tile, solid);

    [tile removeFromSuperview];
    tile = addTile(holder);
    row.backgroundColor = UIColor.blackColor;
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    checkTileGlass(tile, solid);
    if (lateMount) [row removeObserver:element forKeyPath:@"tag"];
    [add removeFromSuperview];
}

void HarnessAddSongs(UIView *host, BOOL solid) {
    BOOL stock = [NSProcessInfo.processInfo.arguments containsObject:@"expect-stock-tile"];
    HarnessAddSongsFirstLoad(host, stock, solid, NO);
    HarnessAddSongsFirstLoad(host, stock, solid, YES);
    if (stock) return;
    UICollectionViewCell *add = [[_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell alloc]
        initWithFrame:CGRectMake(0, 0, 390, 64)];
    add.traitOverrides.displayScale = 3;
    UIView *row = [[UIView alloc] initWithFrame:add.bounds];
    row.backgroundColor = UIColor.blackColor;
    [add.contentView addSubview:row];
    UIView *holder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    holder.accessibilityIdentifier = @"PlaylistCuration.AddButton";
    UIView *box = [[UIView alloc] initWithFrame:holder.bounds];
    box.backgroundColor = UIColor.grayColor;
    [holder addSubview:box];
    UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus"]];
    [box addSubview:plus];
    [row addSubview:holder];
    [host addSubview:add];
    [add setNeedsLayout];
    [add layoutIfNeeded];
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    [add prepareForReuse];
    holder.accessibilityIdentifier = nil;
    row.accessibilityIdentifier = @"Components.UI.AddMediaRow";
    UIBackgroundConfiguration *paint = UIBackgroundConfiguration.clearConfiguration;
    paint.backgroundColor = UIColor.blackColor;
    add.backgroundConfiguration = paint;
    row.backgroundColor = UIColor.blackColor;
    box.backgroundColor = UIColor.grayColor;
    [add setNeedsLayout];
    [add layoutIfNeeded];
    HARNESS_CHECK(!row.layer.backgroundColor || CGColorGetAlpha(row.layer.backgroundColor) == 0);
    UIColor *configured = add.backgroundConfiguration.backgroundColor;
    HARNESS_CHECK(!configured || CGColorGetAlpha(configured.CGColor) == 0);
    UIView *pane = box.subviews.firstObject;
    HARNESS_CHECK(!SGIsVisibleColor(box.layer.backgroundColor) && box.subviews.count == 2 &&
                  SGRIsGlassShape(pane) && box.subviews.lastObject == plus && plus.window);
    if (solid) HARNESS_CHECK([pane isMemberOfClass:UIView.class] && pane.backgroundColor && !pane.subviews.count);
    [add removeFromSuperview];
}

void HarnessSecondarySurfaces(UINavigationController *nav, UIViewController *visibility) {
    UIView *host = visibility.view;
    CGRect bounds = host.bounds;
    extern BOOL harnessSolidGlass;
    harnessSolidGlass = YES;
    HARNESS_CHECK(SGGlassPaneKind() == SGPaneSystem);
    HarnessAddSongs(host, YES);
    harnessSolidGlass = NO;
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, CGRectGetMaxY(bounds) - 94, bounds.size.width, 94)];
    plate.backgroundColor = UIColor.blackColor;
    [host addSubview:plate];
    UIButton *action = [[UIButton alloc] initWithFrame:CGRectInset(plate.frame, 32, 0)];
    action.frame = CGRectMake(32, plate.frame.origin.y + 8, action.bounds.size.width, 48);
    [host addSubview:action];
    selectionPlate(plate);
    HARNESS_CHECK(!plate.layer.backgroundColor || CGColorGetAlpha(plate.layer.backgroundColor) == 0);
    CGPoint center = CGPointMake(CGRectGetMidX(action.frame), CGRectGetMidY(action.frame));
    HARNESS_CHECK([host hitTest:center withEvent:nil] == action);
    UIView *painted = nil;
    for (UIView *view in host.subviews) {
        if (view.userInteractionEnabled || view == plate || view.frame.size.width != bounds.size.width) continue;
        if (CGRectGetMinY(view.frame) == CGRectGetMinY(plate.frame) - 30 &&
            CGRectGetMaxY(view.frame) == CGRectGetMaxY(plate.frame)) painted = view;
    }
    if (!painted || painted.window != host.window)
        HARNESS_FAIL(@"profile selection %@ button %@ backings %@", NSStringFromCGRect(plate.frame), NSStringFromCGRect(action.frame), host.subviews);
    [painted updateTraitsIfNeeded];
    HARNESS_CHECK(painted.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    [plate removeFromSuperview];
    selectionPlate(plate);
    HARNESS_CHECK(!painted.superview && CGColorEqualToColor(plate.layer.backgroundColor, UIColor.blackColor.CGColor));

    HarnessShareMenu *share = [HarnessShareMenu new];
    [nav pushViewController:share animated:NO];
    [nav.view layoutIfNeeded];
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 120, 328, 110)];
    [share.view addSubview:scroll];
    UIButton *row = [[UIButton alloc] initWithFrame:scroll.bounds];
    [scroll addSubview:row];
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectMake(256, 8, 56, 56)];
    [row addSubview:glyph];
    shareAction(glyph, HarnessShareMenu.class);
    UIView *backing = nil;
    for (UIView *view in scroll.subviews) {
        if (!view.userInteractionEnabled && CGRectEqualToRect(view.frame, glyph.frame)) backing = view;
    }
    HARNESS_CHECK(backing && backing.window == scroll.window);
    [backing updateTraitsIfNeeded];
    HARNESS_CHECK(backing.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    HARNESS_CHECK([scroll hitTest:CGPointMake(284, 36) withEvent:nil] == row);
    [glyph removeFromSuperview];
    shareAction(glyph, HarnessShareMenu.class);
    HARNESS_CHECK(!backing.superview);
}
