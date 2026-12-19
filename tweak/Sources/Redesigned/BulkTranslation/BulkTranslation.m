#import "BulkTranslation.h"
#import "BulkSession.h"
#import "Core/SGCore.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

@interface SGRBulkSheet : UIViewController
@property (nonatomic, strong) SGRBulkSession *session;
@end

static __weak SGRBulkSheet *currentSheet;

@implementation SGRBulkSheet {
    UILabel *_headline, *_detail, *_counts, *_warning;
    UIProgressView *_bar;
    UIButton *_confirm, *_cancel;
}
- (UILabel *)label:(UIFontTextStyle)style {
    UILabel *label = [UILabel new];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.modalInPresentation = YES;
    _headline = [self label:UIFontTextStyleTitle2];
    _detail = [self label:UIFontTextStyleBody];
    _counts = [self label:UIFontTextStyleSubheadline];
    _counts.textColor = UIColor.secondaryLabelColor;
    _warning = [self label:UIFontTextStyleHeadline];
    _warning.textColor = UIColor.systemOrangeColor;
    _bar = [UIProgressView new];
    _confirm = [UIButton buttonWithConfiguration:UIButtonConfiguration.filledButtonConfiguration primaryAction:nil];
    [_confirm setTitle:SGL(@"bulk.start", @"Start Translation") forState:UIControlStateNormal];
    [_confirm addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];
    _cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [_cancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_headline, _detail, _bar, _counts, _warning, _confirm]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 18;
    UIScrollView *scroll = [UIScrollView new];
    [self.view addSubview:scroll];
    [self.view addSubview:_cancel];
    [scroll addSubview:stack];
    for (UIView *view in @[scroll, stack, _cancel]) view.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor constant:28],
        [scroll.bottomAnchor constraintEqualToAnchor:_cancel.topAnchor constant:-8],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [_cancel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_cancel.heightAnchor constraintGreaterThanOrEqualToConstant:48],
        [_cancel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8]
    ]];
    [self refresh];
}
- (void)confirm { [_session confirm]; }
- (void)cancel {
    if (_session.active && _session.stage != SGRBulkConfirm) { [_session cancel]; return; }
    if (_session.active) [_session cancel];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.presentingViewController || self.isBeingDismissed) [_session cancel];
}
- (void)refresh {
    SGRBulkSession *s = _session;
    _confirm.hidden = s.stage != SGRBulkConfirm;
    _bar.hidden = s.stage != SGRBulkRunning;
    _warning.text = nil;
    _counts.text = nil;
    _headline.text = SGL(@"bulk.title", @"Translate Lyrics in Bulk");
    [_cancel setTitle:s.active ? SGL(@"common.cancel", @"Cancel") : SGL(@"common.done", @"Done") forState:UIControlStateNormal];
    if (s.stage == SGRBulkLoading) {
        _detail.text = SGL(@"bulk.loading", @"Loading tracks…");
        if (s.pages) _counts.text = [NSString stringWithFormat:SGL(@"bulk.pages", @"Pages: %lu · Unique songs: %lu"), (unsigned long)s.pages, (unsigned long)s.total];
    } else if (s.stage == SGRBulkConfirm) {
        NSString *language = [NSLocale.currentLocale localizedStringForLocaleIdentifier:s.language] ?: s.language;
        _detail.text = [NSString stringWithFormat:SGL(@"bulk.provider", @"%@ · %@"), SGRAutoTranslatorName(s.provider), language];
        _counts.text = [NSString stringWithFormat:SGL(@"bulk.confirm", @"Unique songs: %lu\nTo translate: %lu\nAlready saved: %lu (skipped)"),
            (unsigned long)s.total, (unsigned long)s.remaining, (unsigned long)s.saved];
        if (SGRBulkPaid(s.provider)) _warning.text = [NSString stringWithFormat:SGL(@"bulk.cost", @"API usage: Lyrics for up to %lu songs will be sent to this provider. Each song may require multiple requests, use quota and incur charges."), (unsigned long)s.remaining];
    } else {
        if (s.stage == SGRBulkRunning) {
            _headline.text = [NSString stringWithFormat:SGL(@"bulk.progress", @"Translating %lu / %lu"), (unsigned long)s.current, (unsigned long)s.remaining];
            _bar.progress = (float)(s.current - 1) / s.remaining;
            _detail.text = s.track.title ?: SGRAutoTranslatorName(s.provider);
        } else {
            if (s.stage == SGRBulkCancelled) _headline.text = SGL(@"bulk.cancelled", @"Translation cancelled");
            else if (!s.message) _headline.text = SGL(@"bulk.complete", @"Translation complete");
            _detail.text = s.message;
            if (s.remaining) _warning.text = SGL(@"bulk.kept", @"Translations already saved are kept.");
        }
        if (s.remaining) _counts.text = [NSString stringWithFormat:SGL(@"bulk.summary", @"Translated: %lu · Failed: %lu\nAlready saved: %lu\nSkipped (no lyrics or no translation needed): %lu"),
            (unsigned long)s.translated, (unsigned long)s.failed, (unsigned long)s.saved, (unsigned long)s.skipped];
    }
    if (s.pause) _warning.text = [NSString stringWithFormat:SGL(@"bulk.pause", @"Service busy. Retrying in %.0f seconds…"), ceil(s.pause)];
    _warning.hidden = !_warning.text.length;
    _counts.hidden = !_counts.text.length;
}
@end

void SGRPresentBulkTranslation(UIViewController *presenter, NSString *uri) {
    if (currentSheet) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, currentSheet.view);
        return;
    }
    SGRBulkSheet *sheet = [SGRBulkSheet new];
    currentSheet = sheet;
    sheet.session = [SGRBulkSession new];
    __weak SGRBulkSheet *weak = sheet;
    sheet.session.changed = ^{ [weak refresh]; };
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    SGPresentDark(sheet);
    [presenter presentViewController:sheet animated:YES completion:^{
        [sheet.session load:uri language:SGLyricsGeminiLanguage()];
    }];
}
