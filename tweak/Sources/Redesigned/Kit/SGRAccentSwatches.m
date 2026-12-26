#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "SGRAccent.h"
#import "SGRAccentSwatches.h"

@interface SGRSwatches : NSObject
@property (nonatomic, copy) NSString *title, *key, *accentKey, *asideKey;
@property (nonatomic, copy) NSArray<NSNumber *> *colors;
@property (nonatomic, copy) NSArray<NSString *> *names;
@property (nonatomic, copy) dispatch_block_t changed;
@end

@implementation SGRSwatches
- (BOOL)accent { return [_key isEqual:SGRKeyAccent]; }
- (NSInteger)stored {
    if (_accentKey && SGHidden(_accentKey)) return SGRGlassColorAccent;
    return SGInt(_key, self.accent ? SGRDefaultAccent : SGRGlassColorNone);
}
- (NSUInteger)chosen {
    NSInteger rgb = self.stored;
    NSUInteger index = [_colors indexOfObject:@(rgb)];
    if (index != NSNotFound) return index;
    return rgb < 0 || rgb > 0xFFFFFF ? 0 : _colors.count;
}
- (void)store:(NSInteger)rgb {
    if (self.accent) SGSetInt(_key, rgb);
    else {
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        // The original key is RGB-only. Older readers get a snapshot; this version follows the live accent.
        if (rgb == SGRGlassColorAccent) {
            [store setBool:YES forKey:_accentKey];
            rgb = SGRAccentRGB();
        } else [store removeObjectForKey:_accentKey];
        if (rgb == SGRGlassColorNone) [store removeObjectForKey:_key];
        else [store setInteger:rgb forKey:_key];
        SGPrefsChanged();
    }
    _changed();
}
- (void)choosePreset:(NSUInteger)index {
    NSInteger current = self.stored, next = _colors[index].integerValue;
    if (next == current) return;
    if (self.chosen == _colors.count) SGSetInt(_asideKey, current);
    [self store:next];
}
- (void)pickCustom:(dispatch_block_t)picked {
    NSInteger aside = SGInt(_asideKey, -1);
    NSInteger initial = self.chosen == _colors.count ? self.stored :
        aside >= 0 && aside <= 0xFFFFFF ? aside : self.accent ? SGRPickedAccentRGB() : SGRAccentRGB();
    void (^apply)(NSInteger) = ^(NSInteger rgb) {
        SGSetInt(self.asideKey, rgb);
        [self store:rgb];
        picked();
    };
    if (!self.accent) {
        SGPickColor(_title, initial, apply);
        return;
    }
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray *recent = SGRAccentRecentFrom([store objectForKey:SGRKeyAccentRecent]);
    SGRPickAccent(SGL(@"settings.appearance.accent_picker.title", @"Accent color"), initial, recent, ^(NSInteger rgb) {
        [store setObject:SGRAccentRecentAdding(recent, rgb, SGRPickedAccentRGB()) forKey:SGRKeyAccentRecent];
        apply(rgb);
    });
}
@end

// Drawn into an image, past the accent hooks on layer colors (see SGColorRGB).
static UIImage *circle(UIColor *fill, BOOL custom, BOOL chosen) {
    CGFloat side = 40, middle = side / 2, radius = 15;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGPoint center = CGPointMake(middle, middle);
        if (!custom && fill) {
            [fill setFill];
            [[UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:0 endAngle:2 * M_PI clockwise:YES] fill];
        } else if (!custom) {
            CGFloat reach = (radius - 1) * M_SQRT1_2;
            UIBezierPath *line = [UIBezierPath bezierPathWithArcCenter:center radius:radius - 1 startAngle:0 endAngle:2 * M_PI clockwise:YES];
            [line moveToPoint:CGPointMake(middle - reach, middle + reach)];
            [line addLineToPoint:CGPointMake(middle + reach, middle - reach)];
            line.lineWidth = 2;
            [SGGrey() setStroke];
            [line stroke];
        } else {
            for (int i = 0; i < 36; i++) {
                UIBezierPath *wedge = [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:i * M_PI / 18
                                                                  endAngle:(i + 1.3) * M_PI / 18 clockwise:YES];
                [wedge addLineToPoint:center];
                [[UIColor colorWithHue:i / 36.0 saturation:0.85 brightness:1 alpha:1] setFill];
                [wedge fill];
            }
            [chosen ? fill : UIColor.blackColor setFill];
            [[UIBezierPath bezierPathWithArcCenter:center radius:10 startAngle:0 endAngle:2 * M_PI clockwise:YES] fill];
            if (!chosen) {
                [UIColor.whiteColor setFill];
                UIRectFill(CGRectMake(middle - 5, middle - 1, 10, 2));
                UIRectFill(CGRectMake(middle - 1, middle - 5, 2, 10));
            }
        }
        if (!chosen) return;
        UIBezierPath *ring = [UIBezierPath bezierPathWithArcCenter:center radius:18.5 startAngle:0 endAngle:2 * M_PI clockwise:YES];
        ring.lineWidth = 2;
        [UIColor.whiteColor setStroke];
        [ring stroke];
    }];
}

#pragma mark - the row

// The title, the chosen color's name across from it (under it at the accessibility sizes), and the circles.
@interface SGRAccentCell : UITableViewCell
@property (nonatomic, copy) void (^changed)(void);
@property (nonatomic, strong) SGRSwatches *swatches;
- (void)show;
@end

@implementation SGRAccentCell {
    UILabel *_title, *_name;
    UIStackView *_heading;
    NSMutableArray<UIButton *> *_circles;
}

- (instancetype)initWithSwatches:(SGRSwatches *)swatches {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:swatches.key])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _title = [UILabel new];
    _title.textColor = SGPagePrimary();
    _title.numberOfLines = 0;
    _name = [UILabel new];
    _name.numberOfLines = 0;
    _name.isAccessibilityElement = NO;   // the chosen circle says it
    _heading = [[UIStackView alloc] initWithArrangedSubviews:@[_title, _name]];
    _heading.spacing = 3;
    _heading.layoutMargins = UIEdgeInsetsMake(0, 4, 0, 4);
    _heading.layoutMarginsRelativeArrangement = YES;

    UIStackView *row = [UIStackView new];
    // shortcut: seven equal columns, 44 pt wide from a 375 pt screen up; wrap them if more colors are added.
    row.distribution = UIStackViewDistributionFillEqually;
    _circles = [NSMutableArray array];
    for (NSUInteger i = 0; i < swatches.names.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = i;
        [button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        [button.heightAnchor constraintEqualToConstant:44].active = YES;
        [row addArrangedSubview:button];
        [_circles addObject:button];
    }

    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[_heading, row]];
    all.axis = UILayoutConstraintAxisVertical;
    all.spacing = 4;
    all.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:all];
    NSLayoutConstraint *bottom = [all.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6];
    bottom.priority = UILayoutPriorityDefaultHigh;   // gives way to the height the table tries first
    [NSLayoutConstraint activateConstraints:@[
        [all.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:11],
        [all.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
        [all.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
        bottom,
    ]];
    return self;
}

- (void)show {
    NSUInteger chosen = _swatches.chosen, custom = _swatches.colors.count;
    NSString *hex = chosen == custom ? [NSString stringWithFormat:@"#%06lX", (long)_swatches.stored] : nil;
    BOOL large = SGAccessibilityTextSize();
    _heading.axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _title.font = SGTitleFont();
    _title.text = _swatches.title;
    _name.font = SGTitleFont();
    _name.textColor = SGGrey();
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _name.textAlignment = large ? NSTextAlignmentNatural : rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
    _name.text = hex ?: _swatches.names[chosen];
    for (NSUInteger i = 0; i <= custom; i++) {
        UIButton *button = _circles[i];
        button.accessibilityLabel = _swatches.names[i];
        NSInteger rgb = i == custom ? _swatches.stored : _swatches.colors[i].integerValue;
        if (rgb == SGRGlassColorAccent) rgb = SGRAccentRGB();
        if (rgb < 0 && _swatches.accent) rgb = SGSpotifyGreen;
        [button setImage:circle(rgb < 0 ? nil : SGColorRGB(rgb), i == custom, i == chosen) forState:UIControlStateNormal];
        button.selected = i == chosen;
        button.accessibilityValue = i == chosen ? hex : nil;
    }
}

- (void)tapped:(UIButton *)button {
    __weak typeof(self) weakSelf = self;
    void (^redraw)(void) = ^{
        [weakSelf show];
        if (weakSelf.changed) weakSelf.changed();
    };
    if ((NSUInteger)button.tag == _swatches.colors.count) {
        [_swatches pickCustom:redraw];
        return;
    }
    [_swatches choosePreset:button.tag];
    redraw();
}

@end

static UITableViewCell *accentCell(UITableView *table, SGRSwatches *swatches) {
    SGRAccentCell *cell = [table dequeueReusableCellWithIdentifier:swatches.key]
        ?: [[SGRAccentCell alloc] initWithSwatches:swatches];
    cell.swatches = swatches;
    cell.backgroundColor = SGCardBackground();
    cell.separatorInset = UIEdgeInsetsMake(0, 16, 0, 0);
    // The other rows' switches wear the accent: they are read again, this one stays for VoiceOver to stay on.
    __weak UITableView *weakTable = table;
    __weak SGRAccentCell *weakCell = cell;
    if (swatches.accent) cell.changed = ^{
        NSMutableArray<NSIndexPath *> *others = [weakTable.indexPathsForVisibleRows mutableCopy];
        NSIndexPath *own = weakCell ? [weakTable indexPathForCell:weakCell] : nil;
        if (own) [others removeObject:own];
        [weakTable reloadRowsAtIndexPaths:others withRowAnimation:UITableViewRowAnimationNone];
    };
    [cell show];
    return cell;
}

static SGModRow *swatchRow(SGRSwatches *swatches) {
    SGModRow *row = [SGModRow new];
    row.title = swatches.title;
    row.searchIdentifier = swatches.key;
    NSArray *names = swatches.names;
    if (swatches.accent) names = [names arrayByAddingObject:SGL(@"settings.appearance.accent_preset.title", @"Accent color preset")];
    row.searchKeywords = [names componentsJoinedByString:@" "];
    row.cell = ^UITableViewCell *(UITableView *table) { return accentCell(table, swatches); };
    return row;
}

SGModRow *SGRAccentRow(void) {
    SGRSwatches *swatches = [SGRSwatches new];
    swatches.title = SGL(@"settings.appearance.accent_color.title", @"Accent color");
    swatches.key = SGRKeyAccent;
    swatches.asideKey = SGRKeyAccentCustom;
    swatches.colors = @[@(-1), @0x0091FF, @(SGAppleMusicRed), @(SGRDefaultAccent), @0xFF9F0A, @0xBF5AF2];
    swatches.names = @[@"Spotify", @"Apple Music", SGL(@"settings.appearance.accent.classic", @"Apple Music (Classic)"), @"Retrine",
                       SGL(@"settings.appearance.accent.orange", @"Orange"), SGL(@"settings.home.gradient.tint.purple", @"Purple"),
                       SGL(@"settings.appearance.accent.choice.custom", @"Custom")];
    swatches.changed = ^{ SGRAccentPreferencesChanged(); };
    SGModRow *row = swatchRow(swatches);
    return SGWithSymbol(row, @"paintpalette");
}

SGModRow *SGRGlassColorRow(NSString *title, NSString *key, NSString *accentKey, NSString *asideKey, dispatch_block_t changed) {
    SGRSwatches *swatches = [SGRSwatches new];
    swatches.title = title;
    swatches.key = key;
    swatches.accentKey = accentKey;
    swatches.asideKey = asideKey;
    swatches.colors = @[@(SGRGlassColorNone), @(SGRGlassColorAccent), @0x0091FF, @(SGAppleMusicRed), @0xFF9F0A, @0xBF5AF2];
    swatches.names = @[SGL(@"settings.appearance.glass_tint.none", @"None"), SGL(@"settings.appearance.accent_color.title", @"Accent color"),
                       SGL(@"settings.home.gradient.tint.blue", @"Blue"), SGL(@"settings.home.gradient.tint.red", @"Red"),
                       SGL(@"settings.appearance.accent.orange", @"Orange"), SGL(@"settings.home.gradient.tint.purple", @"Purple"),
                       SGL(@"settings.appearance.accent.choice.custom", @"Custom")];
    swatches.changed = changed;
    return swatchRow(swatches);
}
