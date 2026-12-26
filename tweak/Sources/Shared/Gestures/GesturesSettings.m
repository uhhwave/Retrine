// The Gestures page: the grid over a player-shaped preview, a cell tapped to say what a double tap
// there does, under it the split, the seek step and a reset.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Gestures.h"

static const CGFloat kPreviewHeight = 260;
static const CGFloat kPreviewRatio = 0.46;   // a phone, standing

static NSString *cellLabel(SGGestureAction action) {
    if (action == SGGestureSeekBack) return [NSString stringWithFormat:SGL(@"settings.gestures.seek_back.format", @"−%gs"), SGGestureStep()];
    if (action == SGGestureSeekForward) return [NSString stringWithFormat:SGL(@"settings.gestures.seek_forward.format", @"+%gs"), SGGestureStep()];
    NSArray<NSString *> *names = SGGestureActionNames();
    return action >= 0 && action < (NSInteger)names.count ? names[(NSUInteger)action] : @"";
}

#pragma mark - the preview

// The grid the player is read against, drawn at the size of a phone and read the same way, so what
// the page shows and what the double tap does cannot drift apart.
@interface SGZoneGridView : UIView
@property (nonatomic, copy) void (^picked)(NSInteger cell);
- (void)reload;
@end

@implementation SGZoneGridView {
    NSMutableArray<UILabel *> *_labels;
    UIView *_frame;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _labels = [NSMutableArray array];
    _frame = [[UIView alloc] initWithFrame:CGRectZero];
    _frame.layer.cornerRadius = 18;
    _frame.layer.cornerCurve = kCACornerCurveContinuous;
    _frame.layer.borderWidth = 1;
    _frame.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
    _frame.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
    _frame.clipsToBounds = YES;
    [self addSubview:_frame];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)];
    [_frame addGestureRecognizer:tap];
    [self reload];
    return self;
}

- (void)reload {
    self.userInteractionEnabled = SGFlag(SGKeyGestures, NO);
    self.alpha = self.userInteractionEnabled ? 1 : SGWaitingAlpha;
    NSArray<NSNumber *> *zones = SGGestureZones();
    while (_labels.count > zones.count) {
        [_labels.lastObject removeFromSuperview];
        [_labels removeLastObject];
    }
    while (_labels.count < zones.count) {
        UILabel *label = [UILabel new];
        label.textColor = UIColor.whiteColor;
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.layer.borderWidth = 0.5;
        label.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
        [_frame addSubview:label];
        [_labels addObject:label];
    }
    [zones enumerateObjectsUsingBlock:^(NSNumber *action, NSUInteger index, BOOL *stop) {
        UILabel *label = self->_labels[index];
        SGGestureAction value = (SGGestureAction)action.integerValue;
        label.text = cellLabel(value);
        label.textColor = value == SGGestureNothing ? SGGrey() : UIColor.whiteColor;
    }];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat height = self.bounds.size.height;
    CGFloat width = height * kPreviewRatio;
    UIEdgeInsets sides = SGPageColumnSides(self);
    _frame.frame = CGRectMake((self.bounds.size.width + sides.left - sides.right - width) / 2, 0, width, height);

    NSInteger columns, rows;
    SGGestureGrid(&columns, &rows);
    CGFloat cellWidth = width / columns, cellHeight = height / rows;
    UIFont *font = SGCappedFont(SGSubtitleFont(), 15);
    __block CGFloat longest = 1;
    for (UILabel *label in _labels) {
        [label.text enumerateSubstringsInRange:NSMakeRange(0, label.text.length) options:NSStringEnumerationByWords
            usingBlock:^(NSString *word, NSRange range, NSRange enclosing, BOOL *stop) {
                longest = MAX(longest, [word sizeWithAttributes:@{NSFontAttributeName: font}].width);
            }];
    }
    UIFont *fitted = SGCappedFont(font, MAX(9, font.pointSize * (cellWidth - 2) / longest));
    [_labels enumerateObjectsUsingBlock:^(UILabel *label, NSUInteger index, BOOL *stop) {
        NSInteger column = (NSInteger)index % columns, row = (NSInteger)index / columns;
        label.font = fitted;
        label.frame = CGRectMake(column * cellWidth, row * cellHeight, cellWidth, cellHeight);
    }];
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    NSInteger cell = SGGestureCellAt([tap locationInView:_frame], _frame.bounds.size);
    if (cell >= 0 && self.picked) self.picked(cell);
}

@end

#pragma mark - the page

@interface SGGesturesPage : SGModPage
@property (nonatomic, strong) SGZoneGridView *grid;
@end

@implementation SGGesturesPage

- (void)viewDidLoad {
    [super viewDidLoad];
    _grid = [[SGZoneGridView alloc] initWithFrame:CGRectMake(0, 12, 0, kPreviewHeight)];
    __weak typeof(self) weakSelf = self;
    _grid.picked = ^(NSInteger cell) { [weakSelf pickActionFor:cell]; };
    [self leadWithPreview:_grid below:nil];
}

- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    _grid.frame = CGRectMake(0, 12, width, kPreviewHeight);
    return CGRectGetMaxY(_grid.frame);
}

- (BOOL)previewStays { return NO; }

- (void)pickActionFor:(NSInteger)cell {
    NSArray<NSString *> *names = SGGestureActionNames();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.gestures.pick_action.title", @"Double tap here")
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
        [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGSetGestureZone(cell, (SGGestureAction)index);
            [self.grid reload];
        }]];
    }];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    // Over the middle of the page: hung from the grid, the list has no room for its last rows and does not say so.
    UIView *window = self.view.window;
    sheet.popoverPresentationController.sourceView = window;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(window.bounds), CGRectGetMidY(window.bounds), 0, 0);
    sheet.popoverPresentationController.permittedArrowDirections = 0;
    SGPresentDark(sheet);
    [self presentViewController:sheet animated:YES completion:nil];
}

@end

UIViewController *SGGesturesSettingsPage(void) {
    __block __weak SGGesturesPage *page;
    SGModRow *on = SGOptionRow(SGL(@"settings.gestures.enable.title", @"Double tap the player"), SGL(@"settings.gestures.enable.subtitle", @"Tap a cell to set it"), SGKeyGestures);
    on.changed = ^(BOOL value) { [page.grid reload]; };
    NSArray *splits = SGGestureSplitNames();
    SGModRow *split = SGMenuRow(SGL(@"settings.gestures.split.header", @"Split"), splits, ^{ return splits[SGGestureSplit()]; }, ^(NSInteger index) {
        SGSetInt(SGKeyGestureSplit, index);
        [page.grid reload];
    });
    NSMutableArray<NSString *> *steps = [NSMutableArray array], *speeds = [NSMutableArray array];
    for (NSNumber *step in SGGestureStepChoices()) [steps addObject:[NSString stringWithFormat:SGL(@"settings.gestures.step_seconds.format", @"%@ seconds"), step]];
    for (NSNumber *speed in SGGestureHoldSpeedChoices()) [speeds addObject:SGGestureHoldSpeedLabel(speed.doubleValue)];
    SGModRow *step = SGMenuRow(SGL(@"settings.gestures.step.header", @"Seek step"), steps, ^{ return steps[SGGestureStepChoice()]; }, ^(NSInteger index) {
        SGSetInt(SGKeyGestureStep, index);
        [page.grid reload];
    });
    SGModRow *hold = SGSwitchRow(SGL(@"settings.gestures.hold.edge", @"Hold edge to change speed"),
        SGL(@"settings.gestures.hold.subtitle", @"Either side of the cover, until you let go"), SGKeyGestureHold);
    SGModRow *speed = SGMenuRow(SGL(@"settings.gestures.hold_speed.header", @"Hold speed"), speeds,
        ^{ return speeds[SGGestureHoldSpeedChoice()]; }, ^(NSInteger index) { SGSetInt(SGKeyGestureHoldSpeed, index); });
    speed.visible = ^BOOL { return SGGestureHoldEnabled(); };
    SGModRow *reset = SGEraseRow(SGL(@"settings.gestures.reset", @"Reset gestures"), nil, ^{
        SGAskToErase(SGL(@"settings.gestures.confirm", @"Reset gestures?"), SGL(@"settings.gestures.reset.note", @"Every zone goes back to its first gesture."), SGL(@"common.reset", @"Reset"), ^{
            SGResetGestureZones();
            [page.grid reload];
        });
    });
    split.waitsOn = step.waitsOn = reset.waitsOn = SGKeyGestures;
    SGGesturesPage *made = [[SGGesturesPage alloc] initWithTitle:on.title intro:nil sections:@[
        SGNotedSection(nil, @[on, SGSearchIdentified(split, SGKeyGestureSplit), SGSearchIdentified(step, SGKeyGestureStep)],
                       SGL(@"settings.gestures.footer.note", @"Spotify's own buttons keep their taps.")),
        SGNotedSection(nil, @[hold, SGSearchIdentified(speed, SGKeyGestureHoldSpeed)],
                       SGL(@"settings.gestures.hold_speed.note", @"With Pitch follows speed on, the pitch rises with the speed.")),
        SGSection(nil, @[reset]),
    ] footer:nil];
    page = made;
    return made;
}
