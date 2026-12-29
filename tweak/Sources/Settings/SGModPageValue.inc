static char kUnderKey;   // on a cell, whether it was laid out with its value under the title

static BOOL sameText(NSString *a, NSString *b) {
    return a == b || [a isEqualToString:b];
}

static BOOL hasInfo(SGModRow *row) {
    return row.info || row.looks || row.help;
}

static BOOL showsChevron(SGModRow *row) {
    return row.page || (row.action && row.actionStyle == SGActionStyleEdit);
}

static BOOL valueGoesUnder(SGModRow *row, NSString *value, UIButton *menu) {
    if (!row.value) return NO;
    // SGMenuButton already measured the value and omitted its title when the value didn't fit.
    if (menu) return value ? menu.configuration.attributedTitle == nil : SGAccessibilityTextSize();
    if (SGAccessibilityTextSize()) return YES;
    return !row.key && !row.readSwitch && SGValueTooWide(value, hasInfo(row));
}

static UIColor *titleColor(SGModRow *row) {
    if (row.color || !row.action || row.page || row.checked) return row.color;
    switch (row.actionStyle) {
        case SGActionStyleDo: case SGActionStyleLeave: return SGAccentMark();
        case SGActionStyleErase: return SGRed();
        default: return nil;
    }
}

static NSString *stackedValue(SGModRow *row, NSString *value) {
    return row.subtitle.length ? [NSString stringWithFormat:@"%@\n%@", row.subtitle, value ?: @""] : value ?: @"";
}

// The swatch is drawn into an image, past the accent hooks on layer backgrounds (see SGColorRGB).
static UIView *valueView(SGModRow *row, NSString *value, BOOL under) {
    if (showsChevron(row)) return row.value && !under ? SGValueAndChevron(value) : SGChevronView();
    if (under) return nil;
    UILabel *label = SGValueLabel(value);
    if (!row.swatch) return label;
    CGFloat side = 16;
    UIColor *fill = row.swatch();
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [fill setFill];
        [context fillRect:CGRectMake(0, 0, side, side)];
    }];
    UIImageView *swatch = [[UIImageView alloc] initWithImage:image];
    swatch.clipsToBounds = YES;
    swatch.layer.cornerRadius = 4;
    swatch.layer.cornerCurve = kCACornerCurveContinuous;
    swatch.layer.borderWidth = 1 / UIScreen.mainScreen.scale;
    swatch.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
    return SGReadingPair(swatch, label, 8);
}
