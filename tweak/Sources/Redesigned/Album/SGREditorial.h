#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRTokens.h"

static inline NSMutableParagraphStyle *SGREditorialSpacing(UIFont *font) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineSpacing = ceil(font.lineHeight / 10);
    style.paragraphSpacing = 2 * style.lineSpacing;
    return style;
}

static inline NSAttributedString *SGREditorialPreview(NSString *summary, UIFont *font, BOOL more, BOOL compact) {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:summary ?: @""
        attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:SGRSecondary()}];
    if (more) {
        NSString *suffix = [@"\u00a0" stringByAppendingString:SGL(@"menu.more", @"More")];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:suffix attributes:@{
            NSFontAttributeName:[UIFont systemFontOfSize:font.pointSize weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName:SGRPrimary()}]];
    }
    NSShadow *shadow = [NSShadow new];
    shadow.shadowColor = [UIColor colorWithWhite:0 alpha:0.55];
    shadow.shadowBlurRadius = 2;
    shadow.shadowOffset = CGSizeMake(0, 1);
    NSMutableParagraphStyle *style = SGREditorialSpacing(font);
    if (compact) {
        // The playlist reserves two native lines; both the shadow offset and leading count toward their height.
        style.lineSpacing = shadow.shadowOffset.height;
        style.maximumLineHeight = ceil(font.lineHeight) - style.lineSpacing;
    }
    [text addAttributes:@{NSParagraphStyleAttributeName:style, NSShadowAttributeName:shadow}
                  range:NSMakeRange(0, text.length)];
    return text;
}

static inline void SGRPresentEditorial(NSString *title, NSString *body) {
    UIViewController *sheet = [UIViewController new];
    UITextView *text = [UITextView new];
    text.editable = NO;
    text.adjustsFontForContentSizeCategory = YES;
    text.backgroundColor = UIColor.systemBackgroundColor;
    text.textContainerInset = UIEdgeInsetsMake(20, 16, 24, 16);
    UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    text.attributedText = [[NSAttributedString alloc] initWithString:body attributes:@{
        NSFontAttributeName:font, NSForegroundColorAttributeName:UIColor.labelColor,
        NSParagraphStyleAttributeName:SGREditorialSpacing(font)}];
    sheet.view = text;
    sheet.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    sheet.title = title;
    __weak UIViewController *weakSheet = sheet;
    sheet.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
            [weakSheet dismissViewControllerAnimated:YES completion:nil];
        }]];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:sheet];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    navigation.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent,
                                                       UISheetPresentationControllerDetent.largeDetent];
    SGPresentDark(navigation);
    [SGTopController() presentViewController:navigation animated:YES completion:nil];
}
