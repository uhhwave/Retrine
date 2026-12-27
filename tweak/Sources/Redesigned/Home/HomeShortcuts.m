#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/AudioEffects/AudioEffectsPage.h"
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRFocus.h"
#import "Redesigned/Theme/AppLook.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Radio/RadioBrowser.h"
#import "HomeShortcuts.h"

static const CGFloat kStripVerticalInset = 6;
static const CGFloat kPillMinHeight = 44;
static const CGFloat kPillMinWidth = 96;
static const CGFloat kPillMaxWidth = 210;
static const CGFloat kTileMinHeight = 48;
static const CGFloat kItemGap = 8;
static const CGFloat kIconSide = 17;
static const CGFloat kIconGap = 8;
static const CGFloat kHorizontalPad = 14;

#pragma mark - persistence & catalog

NSArray<NSDictionary<NSString *, NSString *> *> *SGRHomeCustomShortcuts(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyHomeCustomShortcuts];
    return SGRHomeCustomShortcutsValid(stored) ? stored : @[];
}

void SGRHomeSaveCustomShortcuts(NSArray<NSDictionary<NSString *, NSString *> *> *shortcuts) {
    NSArray *clean = SGRHomeCustomShortcutsValid(shortcuts) ? [shortcuts copy] : @[];
    if (clean.count) [NSUserDefaults.standardUserDefaults setObject:clean forKey:SGRKeyHomeCustomShortcuts];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeCustomShortcuts];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeCustomShortcutsChanged object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeShelvesChanged object:nil];
}

BOOL SGRHomeAddCustomShortcut(NSDictionary<NSString *, NSString *> *shortcut) {
    if (![shortcut isKindOfClass:NSDictionary.class]) return NO;
    NSMutableArray *list = [SGRHomeCustomShortcuts() mutableCopy];
    if (list.count >= SGRHomeMaxCustomShortcuts) return NO;
    NSString *identifier = shortcut[SGRHomeShortcutKeyID];
    for (NSDictionary *existing in list) {
        if ([existing[SGRHomeShortcutKeyID] isEqualToString:identifier]) return NO;
    }
    [list addObject:shortcut];
    if (!SGRHomeCustomShortcutsValid(list)) return NO;
    SGRHomeSaveCustomShortcuts(list);
    return YES;
}

void SGRHomeRemoveCustomShortcutWithID(NSString *identifier) {
    if (!identifier.length) return;
    NSMutableArray *list = [SGRHomeCustomShortcuts() mutableCopy];
    NSUInteger before = list.count;
    [list filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, NSDictionary *bindings) {
        return ![item[SGRHomeShortcutKeyID] isEqualToString:identifier];
    }]];
    if (list.count != before) SGRHomeSaveCustomShortcuts(list);
}

NSInteger SGRHomeStoredShortcutRows(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyHomeShortcutRows];
    return sgr_homeIsNonBoolNumber(raw) ? SGRHomeClampShortcutRows([raw integerValue]) : 0;
}
void SGRHomeSetShortcutRows(NSInteger rows) {
    NSInteger clamped = SGRHomeClampShortcutRows(rows);
    if (clamped == 0) [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeShortcutRows];
    else [NSUserDefaults.standardUserDefaults setInteger:clamped forKey:SGRKeyHomeShortcutRows];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeCustomShortcutsChanged object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeShelvesChanged object:nil];
}

BOOL SGRHomeRadioShortcutAvailable(void) {
    return NSClassFromString(@"SGRRadioBrowser") != nil && SGRRadioLocation() != SGRRadioDisabled;
}

NSArray<NSDictionary<NSString *, NSString *> *> *SGRHomeBuiltInShortcutCatalog(void) {
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *items = [NSMutableArray arrayWithArray:@[
        @{SGRHomeShortcutKeyID: @"listeningStats",
          SGRHomeShortcutKeyTitle: SGL(@"settings.home.shortcut.listening_stats", @"Listening Stats"),
          SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetListeningStats,
          SGRHomeShortcutKeySymbol: @"chart.bar.xaxis"},
        @{SGRHomeShortcutKeyID: @"audioEffects",
          SGRHomeShortcutKeyTitle: SGL(@"settings.home.shortcut.audio_effects", @"Audio Effects"),
          SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetAudioEffects,
          SGRHomeShortcutKeySymbol: @"slider.vertical.3"},
        @{SGRHomeShortcutKeyID: @"retrineSettings",
          SGRHomeShortcutKeyTitle: SGL(@"settings.home.shortcut.retrine_settings", @"Retrine Settings"),
          SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetRetrineSettings,
          SGRHomeShortcutKeySymbol: @"gearshape.fill"},
        @{SGRHomeShortcutKeyID: @"likedSongs",
          SGRHomeShortcutKeyTitle: SGL(@"settings.home.shortcut.liked_songs", @"Liked Songs"),
          SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetLikedSongs,
          SGRHomeShortcutKeySymbol: @"heart.fill"},
        @{SGRHomeShortcutKeyID: @"localFiles",
          SGRHomeShortcutKeyTitle: SGL(@"settings.home.shortcut.local_files", @"Local Files"),
          SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetLocalFiles,
          SGRHomeShortcutKeySymbol: @"folder.fill"},
    ]];
    if (SGRHomeRadioShortcutAvailable()) {
        [items addObject:@{SGRHomeShortcutKeyID: @"radio",
                           SGRHomeShortcutKeyTitle: SGL(@"settings.home.shortcut.radio", @"Radio"),
                           SGRHomeShortcutKeyTarget: SGRHomeShortcutTargetRadio,
                           SGRHomeShortcutKeySymbol: @"dot.radiowaves.left.and.right"}];
    }
    return items;
}

NSString *SGRHomeShortcutDisplaySubtitle(NSDictionary<NSString *, NSString *> *shortcut) {
    NSString *target = shortcut[SGRHomeShortcutKeyTarget];
    if ([target isEqualToString:SGRHomeShortcutTargetListeningStats])
        return SGL(@"settings.home.shortcut.listening_stats.subtitle", @"Retrine listening history and top charts");
    if ([target isEqualToString:SGRHomeShortcutTargetAudioEffects])
        return SGL(@"settings.home.shortcut.audio_effects.subtitle", @"Equalizer and sound effects");
    if ([target isEqualToString:SGRHomeShortcutTargetRetrineSettings])
        return SGL(@"settings.home.shortcut.retrine_settings.subtitle", @"Open Retrine preferences");
    if ([target isEqualToString:SGRHomeShortcutTargetLikedSongs])
        return SGL(@"settings.home.shortcut.liked_songs.subtitle", @"Your saved tracks in Spotify");
    if ([target isEqualToString:SGRHomeShortcutTargetLocalFiles])
        return SGL(@"settings.home.shortcut.local_files.subtitle", @"Browse imported local audio");
    if ([target isEqualToString:SGRHomeShortcutTargetRadio])
        return SGL(@"settings.home.shortcut.radio.subtitle", @"Browse live radio stations");
    return target ?: @"";
}

#pragma mark - execution

static BOOL presentModPage(UIViewController *page, UIView *sourceView) {
    if (!page) return NO;
    UIWindow *window = sourceView.window ?: SGAppWindow();
    UIViewController *host = SGTopControllerInWindow(window, nil, nil) ?: SGTopController();
    if (!host || (host.presentedViewController && !host.presentedViewController.isBeingDismissed)) return NO;
    SGShowPage(host, page);
    return YES;
}

static BOOL presentRadio(UIView *sourceView) {
    Class browserClass = NSClassFromString(@"SGRRadioBrowser");
    if (!browserClass || SGRRadioLocation() == SGRRadioDisabled) return NO;
    UIWindow *window = sourceView.window ?: SGAppWindow();
    UIViewController *host = SGTopControllerInWindow(window, nil, nil) ?: SGTopController();
    if (!host || [host isKindOfClass:browserClass] || host.presentedViewController) return NO;
    UIViewController *browser = [browserClass new];
    if ([browser respondsToSelector:NSSelectorFromString(@"setFromHome:")]) {
        [browser setValue:@YES forKey:@"fromHome"];
    }
    if (host.navigationController) {
        [host.navigationController pushViewController:browser animated:!SGRReduceMotion()];
        return YES;
    }
    browser.modalPresentationStyle = UIModalPresentationFullScreen;
    SGPresentDark(browser);
    [host presentViewController:browser animated:!SGRReduceMotion() completion:nil];
    return YES;
}

BOOL SGRHomeExecuteShortcut(NSDictionary<NSString *, NSString *> *shortcut, UIView *sourceView) {
    if (!NSThread.isMainThread || ![shortcut isKindOfClass:NSDictionary.class]) return NO;
    NSString *target = SGRHomeNormalizeShortcutTarget(shortcut[SGRHomeShortcutKeyTarget]);
    if (!target.length) return NO;
    if ([target isEqualToString:SGRHomeShortcutTargetListeningStats]) {
        return presentModPage(SGListeningStatsPage(), sourceView);
    }
    if ([target isEqualToString:SGRHomeShortcutTargetAudioEffects]) {
        SGDSPShowSettingsSheet(sourceView ?: SGAppWindow());
        return YES;
    }
    if ([target isEqualToString:SGRHomeShortcutTargetRetrineSettings]) {
        SGOpenModSettings(sourceView ?: SGAppWindow());
        return YES;
    }
    if ([target isEqualToString:SGRHomeShortcutTargetLocalFiles]) {
        UIViewController *page = SGLocalMusicLibraryPage();
        if (page && presentModPage(page, sourceView)) return YES;
        return SGOpenSpotifyURI([NSURL URLWithString:@"spotify:local-files"]);
    }
    if ([target isEqualToString:SGRHomeShortcutTargetRadio]) {
        return presentRadio(sourceView);
    }
    NSURL *uri = SGSpotifyURIFromText(target) ?: [NSURL URLWithString:target];
    if (!uri) return NO;
    if (SGOpenSpotifyURI(uri)) return YES;
    if ([uri.scheme.lowercaseString isEqualToString:@"https"]) {
        [UIApplication.sharedApplication openURL:uri options:@{} completionHandler:nil];
        return YES;
    }
    return NO;
}

#pragma mark - Liquid Glass shortcut tile & strip view

static UIColor *tileSurfaceColor(void) {
    UIColor *bgCard = SGRBackgroundCard(@"home");
    if (bgCard) return bgCard;
    SGRThemePalette *theme = SGRThemeStyle ? SGRThemeForPage(@"home") : nil;
    UIColor *base = theme.card ?: SGRStockElevated(UIColor.blackColor);
    if (SGRReduceTransparency()) return base;
    if (SGRFocus() && SGRHomeShortcutGlass()) return [base colorWithAlphaComponent:SGRGallery() ? 0.34 : 0.54];
    return SGRHomeShortcutGlass() ? [base colorWithAlphaComponent:0.72] : base;
}

static void styleGlassPane(UIView *pane) {
    SGRThemePalette *theme = SGRThemeStyle ? SGRThemeForPage(@"home") : nil;
    UIUserInterfaceStyle style = theme ? theme.style : UIUserInterfaceStyleDark;
    if (pane.overrideUserInterfaceStyle != style) pane.overrideUserInterfaceStyle = style;
    if ([pane isKindOfClass:UIVisualEffectView.class]) {
        UIVisualEffectView *glass = (UIVisualEffectView *)pane;
        UIVisualEffect *effect = SGRGlassEffect();
        if (@available(iOS 26.0, *)) {
            if ([glass.effect isKindOfClass:UIGlassEffect.class] && [effect isKindOfClass:UIGlassEffect.class]) {
                UIColor *was = ((UIGlassEffect *)glass.effect).tintColor;
                UIColor *now = ((UIGlassEffect *)effect).tintColor;
                if (was != now && ![was isEqual:now]) glass.effect = effect;
            } else {
                glass.effect = effect;
            }
        } else {
            glass.effect = effect;
        }
    }
    pane.hidden = SGRReduceTransparency();
}

@interface SGRHomeShortcutTileButton : UIControl
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *shortcut;
- (instancetype)initWithShortcut:(NSDictionary<NSString *, NSString *> *)shortcut compact:(BOOL)compact;
- (void)applyPalette;
- (CGFloat)preferredPillWidth;
@end

@implementation SGRHomeShortcutTileButton {
    UIView *_surface;
    UIView *_glassPane;
    UIImageView *_icon;
    UILabel *_title;
    BOOL _compact;
}

- (instancetype)initWithShortcut:(NSDictionary<NSString *, NSString *> *)shortcut compact:(BOOL)compact {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _shortcut = [shortcut copy];
    _compact = compact;
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.cornerRadius = SGRHomeTileRadius;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = shortcut[SGRHomeShortcutKeyTitle];
    self.accessibilityIdentifier = [@"retrine.home.shortcut." stringByAppendingString:shortcut[SGRHomeShortcutKeyID] ?: @"item"];

    _surface = [UIView new];
    _surface.userInteractionEnabled = NO;
    _surface.accessibilityElementsHidden = YES;
    [self addSubview:_surface];

    if (SGRHomeShortcutGlass()) {
        _glassPane = SGRGlassPane();
        if (_glassPane) {
            _glassPane.userInteractionEnabled = NO;
            [_surface addSubview:_glassPane];
        }
    }

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:kIconSide weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:shortcut[SGRHomeShortcutKeySymbol] ?: @"link" withConfiguration:cfg]
        ?: [UIImage systemImageNamed:@"link" withConfiguration:cfg];
    _icon = [[UIImageView alloc] initWithImage:img];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _icon.userInteractionEnabled = NO;
    _icon.accessibilityElementsHidden = YES;
    [self addSubview:_icon];

    _title = [UILabel new];
    _title.text = shortcut[SGRHomeShortcutKeyTitle];
    _title.numberOfLines = compact ? 1 : 2;
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    _title.userInteractionEnabled = NO;
    _title.accessibilityElementsHidden = YES;
    [self addSubview:_title];

    [self applyPalette];
    [self addTarget:self action:@selector(activated) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)activated {
    SGRHomeExecuteShortcut(_shortcut, self);
}

- (void)applyPalette {
    SGRThemePalette *theme = SGRThemeStyle ? SGRThemeForPage(@"home") : nil;
    UIColor *fill = tileSurfaceColor();
    if (SGRLookNow().tile) fill = SGRLookNow().tile(fill);
    _surface.backgroundColor = fill;
    if (SGRThemeStyle) SGRThemeStyle(_surface, nil, SGRBackgroundCard(@"home") ?: theme.card);
    if (_glassPane) {
        styleGlassPane(_glassPane);
        SGShapeGlass(_glassPane, SGRHomeTileRadius, NO);
        SGRGlassBacks(_glassPane, self);
    }
    UIColor *primary = theme.primary ?: SGRPrimary();
    UIColor *accent = theme.accent ?: SGRAccent();
    _title.textColor = primary;
    _icon.tintColor = accent;
    if (SGRThemeStyle) SGRThemeStyle(_title, primary, nil);
    self.layer.cornerRadius = SGRHomeShortcutGlass() ? SGRHomeTileRadius : SGRRadiusCover;
}

- (CGFloat)preferredPillWidth {
    CGSize textSize = [_title sizeThatFits:CGSizeMake(kPillMaxWidth, kPillMinHeight)];
    CGFloat width = kHorizontalPad + kIconSide + kIconGap + ceil(textSize.width) + kHorizontalPad;
    return MIN(kPillMaxWidth, MAX(kPillMinWidth, width));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _surface.frame = b;
    if (_glassPane) {
        _glassPane.frame = _surface.bounds;
        SGShapeGlass(_glassPane, self.layer.cornerRadius, NO);
        SGRGlassBacks(_glassPane, self);
    }
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat iconY = round((b.size.height - kIconSide) / 2);
    CGFloat pad = _compact ? kHorizontalPad : 12;
    CGFloat iconX = rtl ? b.size.width - pad - kIconSide : pad;
    _icon.frame = CGRectMake(iconX, iconY, kIconSide, kIconSide);
    CGFloat textX = rtl ? pad : pad + kIconSide + kIconGap;
    CGFloat textWidth = MAX(0, b.size.width - 2 * pad - kIconSide - kIconGap);
    _title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.frame = CGRectMake(textX, 0, textWidth, b.size.height);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    BOOL reduce = SGRReduceMotion();
    void (^apply)(void) = ^{
        self.alpha = highlighted ? 0.82 : 1.0;
        if (!reduce) {
            self.transform = highlighted ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity;
        } else if (!CGAffineTransformIsIdentity(self.transform)) {
            self.transform = CGAffineTransformIdentity;
        }
    };
    if (reduce) {
        [UIView animateWithDuration:0.12 animations:apply];
    } else {
        SGRAnimate(SGRMotionPress, apply, nil);
    }
}

@end

@interface SGRHomeShortcutsStripView : UIView
- (void)reloadShortcuts;
- (CGFloat)preferredHeightForWidth:(CGFloat)width;
@end

@implementation SGRHomeShortcutsStripView {
    UIScrollView *_scroll;
    NSMutableArray<SGRHomeShortcutTileButton *> *_buttons;
    NSArray<NSDictionary<NSString *, NSString *> *> *_items;
    NSInteger _rowsSetting;
    NSMutableArray<id> *_observers;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.accessibilityIdentifier = @"retrine.home.customShortcutsStrip";
    _buttons = [NSMutableArray array];
    _observers = [NSMutableArray array];

    _scroll = [UIScrollView new];
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = NO;
    _scroll.delaysContentTouches = NO;
    _scroll.clipsToBounds = NO;
    _scroll.backgroundColor = UIColor.clearColor;
    [self addSubview:_scroll];

    __weak typeof(self) weakSelf = self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGRHomeCustomShortcutsChanged, SGRHomeShelvesChanged]) {
        [_observers addObject:[center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_block_t work = ^{ [weakSelf reloadShortcuts]; };
            if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
        }]];
    }
    for (NSString *name in @[SGPageThemeDidChange, SGAppBackgroundChanged, SGRAccentDidChangeNotification,
                             UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                             UIAccessibilityDarkerSystemColorsStatusDidChangeNotification]) {
        [_observers addObject:[center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_block_t work = ^{ [weakSelf rethemeButtons]; };
            if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
        }]];
    }
    [self reloadShortcuts];
    return self;
}

- (void)dealloc {
    for (id observer in _observers) [NSNotificationCenter.defaultCenter removeObserver:observer];
}

- (void)rethemeButtons {
    for (SGRHomeShortcutTileButton *button in _buttons) [button applyPalette];
}

- (void)reloadShortcuts {
    NSArray<NSDictionary<NSString *, NSString *> *> *nextItems = SGRHomeCustomShortcuts();
    NSInteger nextRows = SGRHomeStoredShortcutRows();
    if ([_items isEqualToArray:nextItems] && _rowsSetting == nextRows && _buttons.count == nextItems.count) {
        [self rethemeButtons];
        return;
    }
    _items = [nextItems copy];
    _rowsSetting = nextRows;
    for (UIView *button in _buttons) [button removeFromSuperview];
    [_buttons removeAllObjects];
    BOOL compact = (_rowsSetting == 0);
    for (NSDictionary<NSString *, NSString *> *entry in _items) {
        SGRHomeShortcutTileButton *button = [[SGRHomeShortcutTileButton alloc] initWithShortcut:entry compact:compact];
        [_scroll addSubview:button];
        [_buttons addObject:button];
    }
    [self setNeedsLayout];
}

- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    if (!_items.count) return 0;
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    if (_rowsSetting == 0) {
        CGFloat pillH = MAX(kPillMinHeight, ceil(font.lineHeight) + 22);
        return pillH + 2 * kStripVerticalInset;
    }
    NSUInteger rowCount = SGRHomeCustomShortcutsRowCount(_items.count, _rowsSetting);
    CGFloat tileH = MAX(kTileMinHeight, ceil(font.lineHeight * 2) + 12);
    return rowCount * tileH + (rowCount > 1 ? (rowCount - 1) * kItemGap : 0) + 2 * kStripVerticalInset;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _scroll.frame = b;
    if (!_buttons.count || b.size.width <= 0) {
        _scroll.contentSize = CGSizeZero;
        return;
    }
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    if (_rowsSetting == 0) {
        CGFloat pillH = MAX(kPillMinHeight, ceil(font.lineHeight) + 22);
        CGFloat y = kStripVerticalInset;
        CGFloat x = SGRSideMargin;
        NSMutableArray<NSNumber *> *widths = [NSMutableArray arrayWithCapacity:_buttons.count];
        for (SGRHomeShortcutTileButton *button in _buttons) {
            CGFloat w = [button preferredPillWidth];
            [widths addObject:@(w)];
            x += w + kItemGap;
        }
        CGFloat contentW = MAX(b.size.width, x - kItemGap + SGRSideMargin);
        _scroll.contentSize = CGSizeMake(contentW, b.size.height);
        _scroll.alwaysBounceHorizontal = contentW > b.size.width + 1;
        __block CGFloat cursor = rtl ? contentW - SGRSideMargin : SGRSideMargin;
        [_buttons enumerateObjectsUsingBlock:^(SGRHomeShortcutTileButton *button, NSUInteger i, BOOL *stop) {
            CGFloat w = widths[i].doubleValue;
            if (rtl) cursor -= w;
            button.frame = CGRectMake(cursor, y, w, pillH);
            cursor += rtl ? -kItemGap : (w + kItemGap);
        }];
        return;
    }
    NSUInteger rowCount = SGRHomeCustomShortcutsRowCount(_buttons.count, _rowsSetting);
    CGFloat tileH = MAX(kTileMinHeight, ceil(font.lineHeight * 2) + 12);
    CGFloat tileW = floor((b.size.width - 2 * SGRSideMargin - kItemGap) / 2);
    NSUInteger columns = MAX((NSUInteger)2, (_buttons.count + rowCount - 1) / rowCount);
    CGFloat contentW = 2 * SGRSideMargin + columns * tileW + (columns > 1 ? (columns - 1) * kItemGap : 0);
    _scroll.contentSize = CGSizeMake(MAX(b.size.width, contentW), b.size.height);
    _scroll.alwaysBounceHorizontal = contentW > b.size.width + 1;

    [_buttons enumerateObjectsUsingBlock:^(SGRHomeShortcutTileButton *button, NSUInteger i, BOOL *stop) {
        NSUInteger row, col;
        if (_buttons.count <= rowCount * 2) {
            row = i / 2;
            col = i % 2;
        } else {
            row = i % rowCount;
            col = i / rowCount;
        }
        CGFloat originX = rtl
            ? _scroll.contentSize.width - SGRSideMargin - (col + 1) * tileW - col * kItemGap
            : SGRSideMargin + col * (tileW + kItemGap);
        CGFloat originY = kStripVerticalInset + row * (tileH + kItemGap);
        button.frame = CGRectMake(originX, originY, tileW, tileH);
    }];
}

@end

UIView *SGRHomeCustomShortcutsStrip(void) {
    return [[SGRHomeShortcutsStripView alloc] initWithFrame:CGRectZero];
}

CGFloat SGRHomeCustomShortcutsStripHeight(CGFloat width) {
    NSArray *items = SGRHomeCustomShortcuts();
    if (!items.count || SGHidden(SGRKeyHomeHideCustomShortcuts)) return 0;
    NSInteger rowsSetting = SGRHomeStoredShortcutRows();
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    if (rowsSetting == 0) {
        return MAX(kPillMinHeight, ceil(font.lineHeight) + 22) + 2 * kStripVerticalInset;
    }
    NSUInteger rowCount = SGRHomeCustomShortcutsRowCount(items.count, rowsSetting);
    CGFloat tileH = MAX(kTileMinHeight, ceil(font.lineHeight * 2) + 12);
    return rowCount * tileH + (rowCount > 1 ? (rowCount - 1) * kItemGap : 0) + 2 * kStripVerticalInset;
}

void SGRHomeRefreshCustomShortcutsStrip(UIView *strip) {
    if ([strip isKindOfClass:SGRHomeShortcutsStripView.class]) {
        [(SGRHomeShortcutsStripView *)strip reloadShortcuts];
    }
}

@implementation SGRHomeShortcuts
+ (BOOL)shouldShowStrip {
    return !SGHidden(SGRKeyHomeHideCustomShortcuts) && SGRHomeCustomShortcuts().count > 0;
}
+ (UIView *)makeStrip {
    return SGRHomeCustomShortcutsStrip();
}
+ (CGFloat)stripHeightForWidth:(CGFloat)width {
    return SGRHomeCustomShortcutsStripHeight(width);
}
+ (void)refreshStrip:(UIView *)strip {
    SGRHomeRefreshCustomShortcutsStrip(strip);
}
@end
