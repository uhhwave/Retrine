#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "RedesignHelp.h"

static UILabel *label(NSString *text, UIFontTextStyle style) {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.text = text;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    return label;
}

static UIImage *sample(BOOL redesigned) {
    CGSize size = CGSizeMake(150, 260);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        void (^fill)(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, UIColor *) = ^(CGFloat x, CGFloat y, CGFloat width, CGFloat height, CGFloat corner, UIColor *color) {
            [color setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, width, height) cornerRadius:corner] fill];
        };
        UIColor *accent = redesigned ? SGAccentMark() : UIColor.systemGreenColor;
        UIColor *grey = [UIColor colorWithWhite:1 alpha:0.32];
        fill(0, 0, size.width, size.height, 18, redesigned ? UIColor.blackColor : SGColorRGB(0x121212));
        fill(redesigned ? 124 : 10, 14, 16, 16, 8, UIColor.systemOrangeColor);
        if (redesigned) fill(10, 18, 70, 9, 4, UIColor.whiteColor);
        else for (NSInteger i = 0; i < 3; i++) fill(31 + 37 * i, 14, 32, 16, 8, grey);
        NSArray *colors = @[UIColor.systemIndigoColor, UIColor.systemOrangeColor, UIColor.systemTealColor, UIColor.systemPinkColor, UIColor.systemBlueColor];
        for (NSInteger i = 0; i < 5; i++) {
            CGFloat y = 39 + i * 29;
            fill(10, y, 24, 24, redesigned ? 4 : 1, colors[i]);
            fill(40, y + 4, i % 2 ? 65 : 78, 5, 2, UIColor.whiteColor);
            fill(40, y + 14, 42, 4, 2, grey);
            if (!redesigned) fill(131, y + 8, 9, 9, 4.5, accent);
        }
        fill(7, 188, 136, 26, redesigned ? 13 : 3, redesigned ? grey : SGColorRGB(0x523B65));
        fill(12, 192, 18, 18, redesigned ? 9 : 2, colors.firstObject);
        fill(36, 199, 57, 4, 2, UIColor.whiteColor);
        fill(119, 197, 3, 8, 1, UIColor.whiteColor);
        fill(124, 197, 3, 8, 1, UIColor.whiteColor);
        if (redesigned) fill(7, 220, 136, 30, 15, grey);
        NSArray *icons = @[@"house.fill", @"magnifyingglass", @"books.vertical.fill", @"plus"];
        for (NSInteger i = 0; i < 4; i++) {
            UIImage *icon = [[UIImage systemImageNamed:icons[i]] imageWithTintColor:i == 2 ? accent : UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            [icon drawInRect:CGRectMake(18 + i * 34, 229, 12, 12)];
        }
    }];
}

static UIStackView *example(BOOL redesigned) {
    UIImageView *image = [[UIImageView alloc] initWithImage:sample(redesigned)];
    image.contentMode = UIViewContentModeScaleAspectFit;
    [image.heightAnchor constraintEqualToConstant:260].active = YES;
    [image setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    NSString *name = redesigned ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    NSString *note = redesigned ? SGL(@"settings.redesign.help.on", @"Retrine’s Apple Music-inspired player, lyrics and glass tab bar.")
                                : SGL(@"settings.redesign.help.off", @"Spotify’s own screens, with extra options for each.");
    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[image, label(name, UIFontTextStyleHeadline), label(note, UIFontTextStyleSubheadline)]];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 8;
    return column;
}

void SGShowRedesignHelp(void) {
    UIViewController *top = SGTopController();
    if (!top || top.presentedViewController) return;
    UIViewController *help = [UIViewController new];
    SGPresentDark(help);
    help.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:help.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [help.view addSubview:scroll];
    UIStackView *looks = [[UIStackView alloc] initWithArrangedSubviews:@[example(NO), example(YES)]];
    looks.spacing = 16;
    looks.axis = SGAccessibilityTextSize() ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    looks.alignment = SGAccessibilityTextSize() ? UIStackViewAlignmentFill : UIStackViewAlignmentTop;
    looks.distribution = UIStackViewDistributionFillEqually;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        label(SGL(@"settings.redesign.title", @"Redesigned UI"), UIFontTextStyleTitle2), looks,
        label(SGL(@"settings.redesign.help.shared", @"Each look keeps its own settings. Shared features work in both. Restart Spotify to switch looks."), UIFontTextStyleBody)]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 20;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UILayoutGuide *guide = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:32],
        [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-24],
    ]];
    help.sheetPresentationController.prefersGrabberVisible = YES;
    [top presentViewController:help animated:YES completion:nil];
}
