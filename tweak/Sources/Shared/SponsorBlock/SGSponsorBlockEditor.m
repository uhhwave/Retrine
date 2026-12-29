// Submit and vote as EeveeSpotify Reincarnated has them (GPL-3.0).
#import "SGSponsorBlockEditor.h"
#import "SponsorBlock.h"
#import "SGSponsorBlockContribute.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/PlayerState.h"
#import "Core/SGBackdropLuma.h"
#import "Core/SGViewTree.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/SGRowMenu.h"

static const NSTimeInterval kPreviewLead = 3;
static NSString *const kSubmissionEnded = @"SGSponsorBlockSubmissionEnded";
static BOOL sg_submitting, sg_voting;

static NSString *userAgent(void) {
    return [@"Retrine/" stringByAppendingString:@(SG_VERSION)];
}

static NSString *timeText(double seconds) {
    if (seconds < 0) return @"–";
    long tenths = lround(seconds * 10), minutes = tenths / 600;
    double rest = (tenths % 600) / 10.0;
    return minutes < 60 ? [NSString stringWithFormat:@"%ld:%04.1f", minutes, rest]
                        : [NSString stringWithFormat:@"%ld:%02ld:%04.1f", minutes / 60, minutes % 60, rest];
}

static NSString *categoryName(NSString *category) {
    return SGSponsorBlockCategoryTitles()[[SGSponsorBlockCategories() indexOfObject:category]];
}

static NSString *actionName(NSString *action) {
    if ([action isEqualToString:@"mute"]) return SGL(@"sponsorblock.mute", @"Mute");
    if ([action isEqualToString:@"full"]) return SGL(@"sponsorblock.full", @"Whole episode");
    return SGL(@"settings.sponsorblock.skip", @"Skip");
}

static NSString *segmentText(SGSponsorBlockSegment *segment) {
    if ([segment.actionType isEqualToString:@"full"]) return actionName(segment.actionType);
    return [NSString stringWithFormat:SGL(@"sponsorblock.range", @"%@ · %@ – %@"), actionName(segment.actionType), timeText(segment.start), timeText(segment.end)];
}

static NSString *playingEpisode(void) {
    NSString *episode = SGSponsorBlockEpisodeID(SGURIString(SGPlayerState().track.URI));
    if (!episode) return nil;
    id<SPTPlayer> player = SGPlayer();
    SPTPlayerState *live = [player respondsToSelector:@selector(state)] ? player.state : nil;
    return !live || [episode isEqual:SGSponsorBlockEpisodeID(SGURIString(live.track.URI))] ? episode : nil;
}

static double playerPosition(void) {
    SPTPlayerState *state = SGPlayerState();
    double position = state.isPaused ? state.positionAsOfTimestamp : state.position;
    return isfinite(position) && position > 0 ? position : 0;
}

// After a menu's pick as well, which may still be closing.
static void present(UIViewController *controller) {
    SGPresentAfterMenu(controller);   // dark, as SGPresentDark does
}

// What went well, in a notice that goes by itself. By name, as the editor's harness links this file without it.
static void showDone(NSString *title) {
    Class notice = NSClassFromString(@"SGGlassNotice");
    [notice showIn:nil title:title detail:nil symbol:@"checkmark.circle"];
}

static void showResult(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    present(alert);
}

BOOL SGSponsorBlockContributeAvailable(void) {
    return SGHidden(SGKeySponsorBlock) && SGHidden(SGKeySponsorBlockContribute) && playingEpisode().length;
}

static BOOL current(NSString *episode, NSString *server) {
    return [episode isEqual:playingEpisode()] && [server isEqual:SGSponsorBlockServer()] && SGSponsorBlockContributeAvailable();
}

static void withUserID(NSString *server, void (^proceed)(void)) {
    NSString *other = SGSponsorBlockOtherUserIDServer(server);
    if (!other) {
        SGSponsorBlockMakeUserID(server);
        proceed();
        return;
    }
    NSString *message = [NSString stringWithFormat:SGL(@"sponsorblock.other_note", @"Your private ID belongs to %@. The server is now %@. The ID controls everything you have submitted, so send it only to a server you trust."),
                         other, SGSponsorBlockServerName(server)];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"sponsorblock.other", @"Another Server") message:message preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *fresh = [UIAlertAction actionWithTitle:SGL(@"sponsorblock.new_id", @"Make a New ID") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGSponsorBlockMakeUserID(server);
        proceed();
    }];
    [alert addAction:fresh];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"sponsorblock.reuse", @"Use My Existing ID") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGSponsorBlockUseOtherUserID(server);
        proceed();
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    alert.preferredAction = fresh;
    present(alert);
}

static NSString *voteNote(NSString *server) {
    NSString *name = SGSponsorBlockServerName(server);
    return [name isEqualToString:@"sponsor.ajay.app"] ? SGL(@"sponsorblock.public", @"Votes are public.")
        : [NSString stringWithFormat:SGL(@"sponsorblock.public_server", @"Votes are public.\nServer: %@"), name];
}

static void sendVote(SGSponsorBlockSegment *segment, SGSponsorBlockVote type, NSString *category) {
    NSString *server = segment.server;
    if (sg_voting || !current(segment.episode, server)) return;
    withUserID(server, ^{
        if (sg_voting || !current(segment.episode, server)) return;
        sg_voting = YES;
        NSURLRequest *request = SGSponsorBlockVoteRequest(server, segment.uuid, type, category, userAgent());
        SGSponsorBlockSend(request, ^(NSString *problem, BOOL answered) {
            sg_voting = NO;
            if (!problem || !answered) {
                SGSponsorBlockReload(segment.episode);
                [NSNotificationCenter.defaultCenter postNotificationName:kSubmissionEnded object:segment.episode];
            }
            if (!current(segment.episode, server)) return;
            if (problem) {
                if (answered) showResult(SGL(@"sponsorblock.vote_refused", @"Vote Refused"), problem);
                else showResult(SGL(@"sponsorblock.vote_unknown", @"Vote Not Confirmed"), [NSString stringWithFormat:@"%@\n\n%@",
                    SGL(@"sponsorblock.vote_unknown_note", @"It is not known whether the vote arrived."), problem]);
                return;
            }
            showDone(SGL(@"sponsorblock.vote_sent", @"Vote sent"));
        });
    });
}
// The categories a segment can be said to be instead.
static NSArray<NSString *> *otherCategories(SGSponsorBlockSegment *segment) {
    NSMutableArray<NSString *> *others = [NSMutableArray array];
    for (NSString *category in SGSponsorBlockCategories()) {
        if (![category isEqualToString:segment.category] && [SGSponsorBlockActions(category) containsObject:segment.actionType]) [others addObject:category];
    }
    return others;
}

static NSString *voteTitle(SGSponsorBlockSegment *segment) {
    return [NSString stringWithFormat:SGL(@"sponsorblock.vote_note", @"%@, %@\n%@"), categoryName(segment.category), segmentText(segment), voteNote(segment.server)];
}

static UIAction *menuAction(NSString *title, void (^run)(void)) {
    return [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *action) { run(); }];
}

// The vote on a segment as a pull-down, for its row in the editor.
static UIMenu *voteMenu(SGSponsorBlockSegment *segment) {
    NSMutableArray<UIMenuElement *> *others = [NSMutableArray array];
    for (NSString *category in otherCategories(segment)) {
        [others addObject:menuAction(categoryName(category), ^{ sendVote(segment, SGSponsorBlockVoteWrong, category); })];
    }
    return [UIMenu menuWithTitle:voteTitle(segment) children:@[
        menuAction(SGL(@"sponsorblock.right", @"This segment is right"), ^{ sendVote(segment, SGSponsorBlockVoteRight, nil); }),
        menuAction(SGL(@"sponsorblock.wrong", @"This segment is wrong"), ^{ sendVote(segment, SGSponsorBlockVoteWrong, nil); }),
        [UIMenu menuWithTitle:SGL(@"sponsorblock.suggest", @"Suggest another category") children:others],
        menuAction(SGL(@"sponsorblock.undo_vote", @"Undo my vote"), ^{ sendVote(segment, SGSponsorBlockVoteUndo, nil); }),
    ]];
}

static UIAlertController *actionSheet(NSString *title, NSString *message) {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleActionSheet];
    UIView *source = SGTopController().view;
    sheet.popoverPresentationController.sourceView = source;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(source.bounds), CGRectGetMidY(source.bounds), 1, 1);
    sheet.popoverPresentationController.permittedArrowDirections = 0;
    return sheet;
}

static void addAction(UIAlertController *sheet, NSString *title, void (^run)(void)) {
    [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { run(); }]];
}

static void showCategoryVote(SGSponsorBlockSegment *segment) {
    UIAlertController *sheet = actionSheet(SGL(@"sponsorblock.suggest", @"Suggest another category"), voteNote(segment.server));
    for (NSString *category in otherCategories(segment)) {
        addAction(sheet, categoryName(category), ^{ sendVote(segment, SGSponsorBlockVoteWrong, category); });
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    present(sheet);
}

// The vote asked from the player's banner, which is gone by now and leaves nothing to hang a menu from.
static void SGSponsorBlockShowVote(SGSponsorBlockSegment *segment) {
    if (sg_voting || !current(segment.episode, segment.server)) return;
    UIAlertController *sheet = actionSheet(SGL(@"settings.sponsorblock.title", @"SponsorBlock"), voteTitle(segment));
    addAction(sheet, SGL(@"sponsorblock.right", @"This segment is right"), ^{ sendVote(segment, SGSponsorBlockVoteRight, nil); });
    addAction(sheet, SGL(@"sponsorblock.wrong", @"This segment is wrong"), ^{ sendVote(segment, SGSponsorBlockVoteWrong, nil); });
    addAction(sheet, SGL(@"sponsorblock.suggest", @"Suggest another category"), ^{ showCategoryVote(segment); });
    addAction(sheet, SGL(@"sponsorblock.undo_vote", @"Undo my vote"), ^{ sendVote(segment, SGSponsorBlockVoteUndo, nil); });
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    present(sheet);
}

static UIVisualEffectView *sg_currentToast;

void SGSponsorBlockDismissToast(void) {
    if (sg_currentToast) SGStopBehind(sg_currentToast);
    [sg_currentToast removeFromSuperview];
    sg_currentToast = nil;
}

BOOL SGSponsorBlockShowToast(SGSponsorBlockSegment *segment, NSString *message, NSString *buttonTitle, dispatch_block_t action) {
    UIWindow *parent = SGTopController().view.window;
    if (!parent || !current(segment.episode, segment.server)) return NO;
    SGSponsorBlockDismissToast();
    UIVisualEffectView *toast = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    toast.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    toast.layer.masksToBounds = YES;
    UILabel *label = [UILabel new];
    label.text = message;
    label.textColor = UIColor.whiteColor;
    CGFloat size = MIN([UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline].pointSize, 21);
    label.font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    label.numberOfLines = 0;
    UIButton *actionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [actionButton setTitle:buttonTitle forState:UIControlStateNormal];
    actionButton.titleLabel.font = [UIFont systemFontOfSize:size weight:UIFontWeightBold];
    actionButton.titleLabel.numberOfLines = 0;
    actionButton.tintColor = SGGreen();
    UIButton *voteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [voteButton setImage:[UIImage systemImageNamed:@"hand.thumbsup"] forState:UIControlStateNormal];
    voteButton.tintColor = UIColor.whiteColor;
    voteButton.accessibilityLabel = SGL(@"sponsorblock.vote", @"Vote on this segment");
    __weak UIView *weakToast = toast;
    [actionButton addAction:[UIAction actionWithHandler:^(UIAction *a) {
        if (!sg_currentToast || weakToast != sg_currentToast) return;
        SGSponsorBlockDismissToast();
        action();
    }] forControlEvents:UIControlEventTouchUpInside];
    [voteButton addAction:[UIAction actionWithHandler:^(UIAction *a) {
        if (!sg_currentToast || weakToast != sg_currentToast) return;
        SGSponsorBlockDismissToast();
        SGSponsorBlockShowVote(segment);
    }] forControlEvents:UIControlEventTouchUpInside];
    BOOL closeable = SGKeepsControlsUp();
    UIButton *closeButton = nil;
    if (closeable) {
        closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [closeButton setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:
                               [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
        closeButton.tintColor = [UIColor colorWithWhite:1 alpha:0.75];
        closeButton.accessibilityLabel = SGL(@"common.close", @"Close");
        [closeButton addAction:[UIAction actionWithHandler:^(UIAction *a) {
            if (weakToast == sg_currentToast) SGSponsorBlockDismissToast();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    CGFloat width = parent.bounds.size.width - 32;
    CGFloat buttonWidth = MIN(width / 2, MAX(56, [actionButton sizeThatFits:CGSizeZero].width + 20));
    CGFloat trailing = closeable ? 44 : 6;
    CGFloat labelWidth = MAX(40, width - buttonWidth - 44 - trailing - 22);
    CGFloat height = MAX(44, MAX([label sizeThatFits:CGSizeMake(labelWidth, CGFLOAT_MAX)].height,
                                 [actionButton sizeThatFits:CGSizeMake(buttonWidth, CGFLOAT_MAX)].height) + 16);
    toast.frame = CGRectMake(16, parent.safeAreaInsets.top + 10, width, height);
    toast.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;
    SGShapeGlass(toast, MIN(24, height / 2), height <= 48);
    CGRect (^mirror)(CGRect) = ^CGRect(CGRect r) {
        if (toast.effectiveUserInterfaceLayoutDirection != UIUserInterfaceLayoutDirectionRightToLeft) return r;
        r.origin.x = width - CGRectGetMaxX(r);
        return r;
    };
    CGFloat right = width - trailing;
    if (closeButton) closeButton.frame = mirror(CGRectMake(right, 0, 44, height));
    right -= buttonWidth;
    actionButton.frame = mirror(CGRectMake(right, 0, buttonWidth, height));
    voteButton.frame = mirror(CGRectMake(right - 44, 0, 44, height));
    label.frame = mirror(CGRectMake(14, 0, labelWidth, height));
    for (UIView *view in @[label, voteButton, actionButton]) [toast.contentView addSubview:view];
    if (closeButton) [toast.contentView addSubview:closeButton];
    toast.layer.zPosition = 1;
    [parent addSubview:toast];
    SGKeepGlassReadableThen(toast, toast, ^(UIView *surface, BOOL dimmed) {
        actionButton.tintColor = dimmed ? UIColor.whiteColor : SGGreen();
    });
    SGMeasureBehind(toast, toast.bounds);
    sg_currentToast = toast;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
    if (!SGKeepsControlsUp()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (weakToast == sg_currentToast && !SGKeepsControlsUp()) SGSponsorBlockDismissToast();
        });
    }
    return YES;
}

static const CGFloat kControlsGap = 8;

@interface SGSponsorBlockControlsCell : UITableViewCell
@property (nonatomic, strong) UIView *controls;
@end

@implementation SGSponsorBlockControlsCell
- (void)setControls:(UIView *)controls {
    _controls = controls;
    if (SGAccessibilityTextSize()) [self addSubview:controls];
    else self.accessoryView = controls;
}

- (CGSize)controlsSizeIn:(CGFloat)width {
    if (_controls.superview != self || self.accessoryView == _controls) return CGSizeZero;
    width -= self.layoutMargins.left + self.layoutMargins.right;
    CGSize size = [_controls sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    return CGSizeMake(MIN(ceil(size.width), width), ceil(size.height));
}

- (CGSize)systemLayoutSizeFittingSize:(CGSize)target withHorizontalFittingPriority:(UILayoutPriority)horizontal verticalFittingPriority:(UILayoutPriority)vertical {
    CGSize size = [super systemLayoutSizeFittingSize:target withHorizontalFittingPriority:horizontal verticalFittingPriority:vertical];
    CGFloat controls = [self controlsSizeIn:target.width].height;
    if (controls) size.height += controls + 2 * kControlsGap;
    return size;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = [self controlsSizeIn:self.bounds.size.width];
    if (!size.height) return;
    CGRect content = self.contentView.frame;
    content.size.height = self.bounds.size.height - size.height - 2 * kControlsGap;
    self.contentView.frame = content;
    BOOL mirrored = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = mirrored ? self.bounds.size.width - self.layoutMargins.right - size.width : self.layoutMargins.left;
    _controls.frame = CGRectMake(x, CGRectGetMaxY(content) + kControlsGap, size.width, size.height);
}
@end

static UITableViewCell *valueCell(NSString *title, NSString *value) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = UIListContentConfiguration.valueCellConfiguration;
    content.text = title;
    content.secondaryText = value;
    cell.contentConfiguration = content;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

static UITableViewCell *buttonCell(NSString *title, UIColor *color, BOOL enabled) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = UIListContentConfiguration.cellConfiguration;
    content.text = title;
    content.textProperties.color = enabled ? color ?: SGAccentMark() : UIColor.tertiaryLabelColor;
    cell.contentConfiguration = content;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (enabled ? 0 : UIAccessibilityTraitNotEnabled);
    return cell;
}

@interface SGSponsorBlockConfirm : UITableViewController
@property (nonatomic, copy) NSString *episode, *episodeTitle, *server;
@property (nonatomic) double duration;
@property (nonatomic) SGSponsorBlockDraft *draft;
@end

@implementation SGSponsorBlockConfirm {
    BOOL _sending, _finished;
}

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"sponsorblock.submit", @"Submit segment");
    [NSNotificationCenter.defaultCenter addObserver:self.tableView selector:@selector(reloadData) name:kSubmissionEnded object:nil];
}

- (NSArray<NSArray<NSString *> *> *)summary {
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:@[SGL(@"sponsorblock.episode", @"Episode"), _episodeTitle ?: _episode]];
    [rows addObject:@[SGL(@"sponsorblock.category", @"Category"), categoryName(_draft.category)]];
    [rows addObject:@[SGL(@"sponsorblock.action", @"Action"), actionName(_draft.action)]];
    if (![_draft.action isEqualToString:@"full"]) {
        [rows addObject:@[SGL(@"sponsorblock.start", @"Start"), timeText(_draft.start)]];
        [rows addObject:@[SGL(@"sponsorblock.end", @"End"), timeText(_draft.end)]];
    }
    [rows addObject:@[SGL(@"sponsorblock.server", @"Server"), SGSponsorBlockServerName(_server)]];
    return rows;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? 1 : self.summary.count; }

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return section ? nil : SGL(@"sponsorblock.submit_note", @"This segment becomes public in the SponsorBlock database, under a public ID made from your private one. Check the times before you send it.");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (!path.section) return valueCell(self.summary[path.row][0], self.summary[path.row][1]);
    UITableViewCell *cell = buttonCell(SGL(@"sponsorblock.publish", @"Submit publicly"), nil, !sg_submitting && !_finished);
    if (_sending) {
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        cell.accessoryView = spinner;
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!path.section || sg_submitting || _finished) return;
    if (!current(_episode, _server)) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    __weak SGSponsorBlockConfirm *weakSelf = self;
    withUserID(_server, ^{ [weakSelf send]; });
}

- (void)hold:(BOOL)held sheet:(UINavigationController *)sheet {
    self.navigationItem.hidesBackButton = held;
    sheet.modalInPresentation = held;
    sheet.interactivePopGestureRecognizer.enabled = !held;
    if (@available(iOS 26.0, *)) sheet.interactiveContentPopGestureRecognizer.enabled = !held;
}

- (void)send {
    UINavigationController *sheet = self.navigationController;
    if (sg_submitting || _finished || sheet.topViewController != self || !current(_episode, _server)) return;
    if (![[SGSponsorBlockDrafts(_episode) valueForKey:@"identifier"] containsObject:_draft.identifier]) return;
    sg_submitting = _sending = YES;
    [self hold:YES sheet:sheet];
    [self.tableView reloadData];
    NSURLRequest *request = SGSponsorBlockSubmitRequest(_server, _episode, _draft, _duration, userAgent());
    NSString *episode = _episode;
    SGSponsorBlockDraft *draft = _draft;
    SGSponsorBlockSend(request, ^(NSString *problem, BOOL answered) {
        sg_submitting = self->_sending = NO;
        [self hold:NO sheet:sheet];
        BOOL refused = problem && answered;
        self->_finished = !refused;
        if (!problem) SGSponsorBlockDeleteDraft(draft, episode);
        if (!refused) SGSponsorBlockReload(episode);
        [NSNotificationCenter.defaultCenter postNotificationName:kSubmissionEnded object:episode];
        if (!refused && sheet.topViewController == self) [sheet popViewControllerAnimated:YES];
        if (!sheet.viewIfLoaded.window) return;
        if (!problem) showDone(SGL(@"sponsorblock.submitted", @"Segment submitted"));
        else if (refused) showResult(SGL(@"sponsorblock.refused", @"Submission Refused"), problem);
        else showResult(SGL(@"sponsorblock.unknown", @"Submission Not Confirmed"), [NSString stringWithFormat:
            SGL(@"sponsorblock.unknown_note", @"It is not known whether the segment arrived. Check the submitted segments before you send it again.\n\n%@"), problem]);
    });
}
@end

@interface SGSponsorBlockTimeline : UIView
@property (nonatomic) double duration, position;
@property (nonatomic) NSArray<SGSponsorBlockSegment *> *segments;
@property (nonatomic) NSArray<SGSponsorBlockDraft *> *drafts;
@end

@implementation SGSponsorBlockTimeline
- (void)drawRect:(CGRect)rect {
    if (_duration <= 0) return;
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height, y = height / 2 - 4;
    [UIColor.tertiarySystemFillColor setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, y, width, 8) cornerRadius:4] fill];
    for (SGSponsorBlockSegment *segment in _segments) {
        if ([segment.actionType isEqualToString:@"full"]) continue;
        [SGSponsorBlockCategoryColor(segment.category) setFill];
        UIRectFill(CGRectMake(width * segment.start / _duration, y, MAX(2, width * (segment.end - segment.start) / _duration), 8));
    }
    for (SGSponsorBlockDraft *draft in _drafts) {
        if (draft.start < 0 || [draft.action isEqual:@"full"]) continue;
        CGRect mark = CGRectMake(width * draft.start / _duration, y - 4, MAX(3, width * (draft.end - draft.start) / _duration), 16);
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:mark cornerRadius:2];
        [[SGSponsorBlockCategoryColor(draft.category) colorWithAlphaComponent:0.4] setFill];
        [UIColor.labelColor setStroke];
        [path fill];
        [path stroke];
    }
    [UIColor.labelColor setFill];
    UIRectFill(CGRectMake(MIN(width - 2, width * _position / _duration), 0, 2, height));
}
@end

typedef NS_ENUM(NSInteger, SGEditorSection) { SGEditorPlayback, SGEditorDraft, SGEditorDrafts, SGEditorSegments, SGEditorSectionCount };
typedef NS_ENUM(NSInteger, SGEditorRow) { SGRowStart, SGRowEnd, SGRowCategory, SGRowAction, SGRowPreviewStart, SGRowPreviewEnd, SGRowSubmit, SGRowDelete, SGRowNew };

@interface SGSponsorBlockEditorPage : UITableViewController
@end

@implementation SGSponsorBlockEditorPage {
    NSString *_episode, *_episodeTitle;
    double _duration;
    SGSponsorBlockDraft *_draft;
    NSArray<SGSponsorBlockDraft *> *_drafts;
    NSArray<SGSponsorBlockSegment *> *_segments;
    NSString *_segmentsNote;
    NSUInteger _load;
    SGSponsorBlockTimeline *_timeline;
    UILabel *_clock;
    NSTimer *_timer;
    BOOL _wasPaused, _wasLive;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _episode = playingEpisode();
    _episodeTitle = SGPlayerState().track.trackTitle;
    _duration = SGPlayerState().duration;
    _draft = SGSponsorBlockDrafts(_episode).lastObject;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.sponsorblock.title", @"SponsorBlock");
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                         target:self action:@selector(close)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(submissionEnded:) name:kSubmissionEnded object:nil];
    _clock = [UILabel new];
    _clock.font = [UIFont monospacedDigitSystemFontOfSize:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline].pointSize weight:UIFontWeightRegular];
    _clock.textColor = UIColor.secondaryLabelColor;
    _clock.textAlignment = NSTextAlignmentCenter;
    _clock.adjustsFontSizeToFitWidth = YES;
    CGFloat clockHeight = MAX(24, ceil(_clock.font.lineHeight)), timelineTop = 8 + clockHeight;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, timelineTop + 32)];
    _timeline = [[SGSponsorBlockTimeline alloc] initWithFrame:CGRectZero];
    _timeline.backgroundColor = UIColor.clearColor;
    _timeline.contentMode = UIViewContentModeRedraw;
    _timeline.duration = _duration;
    for (UIView *view in @[_clock, _timeline]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [header addSubview:view];
        NSLayoutConstraint *trailing = [view.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-20];
        trailing.priority = UILayoutPriorityRequired - 1;
        [NSLayoutConstraint activateConstraints:@[
            [view.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20], trailing,
            [view.topAnchor constraintEqualToAnchor:header.topAnchor constant:view == _clock ? 4 : timelineTop],
            [view.heightAnchor constraintEqualToConstant:view == _clock ? clockHeight : 24],
        ]];
    }
    self.tableView.tableHeaderView = header;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self loadSegments];
    [self changed];
    [_timer invalidate];
    __weak SGSponsorBlockEditorPage *weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    _timer.tolerance = 0.025;
    [self tick];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}

- (void)close {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)loadSegments {
    __weak SGSponsorBlockEditorPage *weakSelf = self;
    NSUInteger load = ++_load;
    SGSponsorBlockFetchSegments(_episode, [NSSet setWithArray:SGSponsorBlockCategories()], YES, ^(NSArray<SGSponsorBlockSegment *> *segments) {
        SGSponsorBlockEditorPage *page = weakSelf;
        if (!page || page->_load != load || (!segments && page->_segments.count)) return;
        page->_segments = segments;
        page->_segmentsNote = !segments ? SGL(@"sponsorblock.load_error", @"Segments could not be loaded. Check your connection, then open this page again.") : segments.count ? nil : SGL(@"sponsorblock.empty", @"No segments for this episode yet.");
        page->_timeline.segments = segments;
        [page.tableView reloadData];
        [page->_timeline setNeedsDisplay];
    });
}

- (BOOL)live {
    return [_episode isEqualToString:playingEpisode()];
}

- (void)tick {
    BOOL live = self.live, paused = SGPlayerState().isPaused;
    _clock.text = live ? [NSString stringWithFormat:@"%@ / %@", timeText(playerPosition()), timeText(_duration)] : SGL(@"sponsorblock.changed", @"Something else is playing");
    _timeline.position = live ? playerPosition() : 0;
    [_timeline setNeedsDisplay];
    if (paused != _wasPaused || live != _wasLive) {
        _wasPaused = paused;
        _wasLive = live;
        [self.tableView reloadData];
    }
}

- (void)refreshDrafts {
    _drafts = SGSponsorBlockDrafts(_episode);
    _timeline.drafts = _drafts;
    [_timeline setNeedsDisplay];
    [NSNotificationCenter.defaultCenter postNotificationName:SGSponsorBlockSegmentsDidChangeNotification object:nil];
}

- (void)stored {
    SGSponsorBlockSaveDraft(_draft, _episode);
    [self refreshDrafts];
}

- (void)changed {
    [self refreshDrafts];
    if (_draft && ![[_drafts valueForKey:@"identifier"] containsObject:_draft.identifier]) _draft = _drafts.lastObject;
    [self.tableView reloadData];
}

- (void)submissionEnded:(NSNotification *)note {
    if (![note.object isEqual:_episode]) return;
    if (self.navigationController.topViewController == self) [self loadSegments];
    [self changed];
}

- (NSArray<NSNumber *> *)draftRows {
    if (!_draft) return @[@(SGRowNew)];
    BOOL timed = ![_draft.action isEqualToString:@"full"];
    NSMutableArray *rows = [NSMutableArray array];
    if (timed) [rows addObjectsFromArray:@[@(SGRowStart), @(SGRowEnd)]];
    [rows addObjectsFromArray:@[@(SGRowCategory), @(SGRowAction)]];
    if (timed) [rows addObjectsFromArray:@[@(SGRowPreviewStart), @(SGRowPreviewEnd)]];
    [rows addObjectsFromArray:@[@(SGRowSubmit), @(SGRowDelete), @(SGRowNew)]];
    return rows;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return SGEditorSectionCount; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == SGEditorPlayback) return 1;
    if (section == SGEditorDraft) return self.draftRows.count;
    if (section == SGEditorDrafts) return _drafts.count > 1 ? _drafts.count : 0;
    return _segments.count;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section == SGEditorDraft) return SGL(@"sponsorblock.yours", @"Your segment");
    if (section == SGEditorDrafts) return _drafts.count > 1 ? SGL(@"sponsorblock.drafts", @"Drafts") : nil;
    if (section == SGEditorSegments) return SGL(@"sponsorblock.segments", @"Submitted segments");
    return nil;
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == SGEditorDraft) return SGL(@"sponsorblock.draft_note", @"A draft stays on this phone until you submit or delete it. Retrine acts only on Skip segments.");
    if (section == SGEditorSegments) return _segmentsNote ?: SGL(@"sponsorblock.vote_hint", @"Tap a segment to vote on it.");
    return nil;
}

- (UIButton *)menuButton:(NSArray<NSString *> *)values label:(NSString *)label current:(NSString *)current name:(NSString *(^)(NSString *))name picked:(void (^)(NSString *))picked {
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    for (NSString *value in values) {
        UIAction *action = [UIAction actionWithTitle:name(value) image:nil identifier:nil handler:^(UIAction *a) { picked(value); }];
        action.state = [value isEqualToString:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    UIButtonConfiguration *configuration = UIButtonConfiguration.plainButtonConfiguration;
    configuration.title = name(current);
    configuration.image = [UIImage systemImageNamed:@"chevron.up.chevron.down"];
    configuration.imagePlacement = NSDirectionalRectEdgeTrailing;
    configuration.imagePadding = 4;
    if (SGAccessibilityTextSize()) {
        NSDirectionalEdgeInsets insets = configuration.contentInsets;
        insets.leading = 0;
        configuration.contentInsets = insets;
        configuration.cornerStyle = UIButtonConfigurationCornerStyleFixed;
        configuration.background.cornerRadius = 0;
    }
    UIButton *button = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
    button.tintColor = SGAccentMark();
    button.menu = [UIMenu menuWithChildren:actions];
    button.showsMenuAsPrimaryAction = YES;
    button.accessibilityLabel = label;
    button.accessibilityValue = name(current);
    [button sizeToFit];
    return button;
}

- (UITableViewCell *)menuCell:(NSString *)title menu:(UIButton *)menu {
    SGSponsorBlockControlsCell *cell = [[SGSponsorBlockControlsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.contentConfiguration = valueCell(title, nil).contentConfiguration;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.controls = menu;
    return cell;
}

- (void)showTime:(double)time title:(NSString *)title on:(UITableViewCell *)cell {
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = title;
    content.secondaryText = timeText(time);
    content.secondaryTextProperties.font = [UIFont monospacedDigitSystemFontOfSize:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline].pointSize weight:UIFontWeightRegular];
    cell.contentConfiguration = content;
}

- (UITableViewCell *)timeCell:(SGEditorRow)row {
    BOOL start = row == SGRowStart;
    NSString *title = start ? SGL(@"sponsorblock.start", @"Start") : SGL(@"sponsorblock.end", @"End");
    double time = start ? _draft.start : _draft.end;
    SGSponsorBlockControlsCell *cell = [[SGSponsorBlockControlsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    [self showTime:time title:title on:cell];

    UIButton *now = [UIButton buttonWithConfiguration:UIButtonConfiguration.tintedButtonConfiguration primaryAction:nil];
    now.tintColor = SGAccentMark();
    [now setTitle:SGL(@"sponsorblock.now", @"Now") forState:UIControlStateNormal];
    now.enabled = self.live;
    now.accessibilityLabel = start ? SGL(@"sponsorblock.start_now", @"Set start to now") : SGL(@"sponsorblock.end_now", @"Set end to now");
    __weak SGSponsorBlockEditorPage *weakSelf = self;
    [now addAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf mark:start at:playerPosition()]; }] forControlEvents:UIControlEventTouchUpInside];
    [now sizeToFit];

    UIStepper *stepper = [UIStepper new];
    stepper.maximumValue = _duration > 0 ? _duration : 24 * 3600;
    stepper.stepValue = 0.1;
    stepper.value = MAX(0, time);
    stepper.enabled = time >= 0;
    stepper.accessibilityLabel = title;
    __weak UITableViewCell *weakCell = cell;
    [stepper addAction:[UIAction actionWithHandler:^(UIAction *action) {
        SGSponsorBlockEditorPage *page = weakSelf;
        if (!page) return;
        double value = ((UIStepper *)action.sender).value;
        if (start) page->_draft.start = value;
        else page->_draft.end = value;
        // A full reload would take the stepper from under the finger.
        [page showTime:value title:title on:weakCell];
        [page stored];
        NSUInteger submit = [page.draftRows indexOfObject:@(SGRowSubmit)];
        NSMutableArray *rows = [NSMutableArray arrayWithObject:[NSIndexPath indexPathForRow:submit inSection:SGEditorDraft]];
        if (page->_drafts.count > 1) {
            NSUInteger index = [[page->_drafts valueForKey:@"identifier"] indexOfObject:page->_draft.identifier];
            if (index != NSNotFound) [rows addObject:[NSIndexPath indexPathForRow:index inSection:SGEditorDrafts]];
        }
        [page.tableView reloadRowsAtIndexPaths:rows withRowAnimation:UITableViewRowAnimationNone];
    }] forControlEvents:UIControlEventValueChanged];

    CGFloat height = MAX(now.bounds.size.height, stepper.bounds.size.height);
    UIView *controls = [[UIView alloc] initWithFrame:CGRectMake(0, 0, now.bounds.size.width + 12 + stepper.bounds.size.width, height)];
    now.center = CGPointMake(now.bounds.size.width / 2, height / 2);
    stepper.center = CGPointMake(controls.bounds.size.width - stepper.bounds.size.width / 2, height / 2);
    [controls addSubview:now];
    [controls addSubview:stepper];
    cell.controls = controls;
    return cell;
}

- (void)mark:(BOOL)start at:(double)time {
    if (!self.live) return;
    if (_duration > 0) time = MIN(time, _duration);
    if (start) _draft.start = time;
    else _draft.end = time;
    [self stored];
    [self.tableView reloadData];
}

- (UITableViewCell *)draftCell:(SGEditorRow)row {
    __weak SGSponsorBlockEditorPage *weakSelf = self;
    switch (row) {
        case SGRowStart:
        case SGRowEnd:
            return [self timeCell:row];
        case SGRowCategory: {
            NSString *title = SGL(@"sponsorblock.category", @"Category");
            UIButton *menu = [self menuButton:SGSponsorBlockCategories() label:title current:_draft.category name:^(NSString *c) { return categoryName(c); } picked:^(NSString *category) {
                SGSponsorBlockEditorPage *page = weakSelf;
                if (!page) return;
                page->_draft.category = category;
                if (![SGSponsorBlockActions(category) containsObject:page->_draft.action]) page->_draft.action = SGSponsorBlockActions(category).firstObject;
                [page stored];
                [page.tableView reloadData];
            }];
            return [self menuCell:title menu:menu];
        }
        case SGRowAction: {
            NSString *title = SGL(@"sponsorblock.action", @"Action");
            UIButton *menu = [self menuButton:SGSponsorBlockActions(_draft.category) label:title current:_draft.action name:^(NSString *a) { return actionName(a); } picked:^(NSString *action) {
                SGSponsorBlockEditorPage *page = weakSelf;
                if (!page) return;
                page->_draft.action = action;
                [page stored];
                [page.tableView reloadData];
            }];
            return [self menuCell:title menu:menu];
        }
        case SGRowPreviewStart:
            return buttonCell(SGL(@"sponsorblock.preview_start", @"Play across the start"), nil, self.live && _draft.start >= 0);
        case SGRowPreviewEnd:
            return buttonCell(SGL(@"sponsorblock.preview_end", @"Play across the end"), nil, self.live && _draft.end >= 0);
        case SGRowSubmit: {
            NSString *problem = SGSponsorBlockDraftProblem(_draft, _duration);
            UITableViewCell *cell = buttonCell(SGL(@"sponsorblock.review", @"Review and submit"), nil, self.live && !problem);
            UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
            content.secondaryText = problem;
            cell.contentConfiguration = content;
            return cell;
        }
        case SGRowDelete:
            return buttonCell(SGL(@"sponsorblock.delete", @"Delete draft"), UIColor.systemRedColor, YES);
        case SGRowNew:
            return buttonCell(SGL(@"sponsorblock.new", @"Mark a new segment from here"), nil, self.live);
    }
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == SGEditorPlayback) {
        return buttonCell(SGPlayerState().isPaused ? SGL(@"sponsorblock.play", @"Play") : SGL(@"sponsorblock.pause", @"Pause"), nil, self.live && SGPlayer());
    }
    if (path.section == SGEditorDraft) return [self draftCell:self.draftRows[path.row].integerValue];
    if (path.section == SGEditorDrafts) {
        SGSponsorBlockDraft *draft = _drafts[path.row];
        NSString *value = [draft.action isEqual:@"full"] ? actionName(draft.action) : [NSString stringWithFormat:@"%@ – %@", timeText(draft.start), timeText(draft.end)];
        UITableViewCell *cell = valueCell(categoryName(draft.category), value);
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = [draft.identifier isEqualToString:_draft.identifier] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }
    SGSponsorBlockSegment *segment = _segments[path.row];
    UITableViewCell *cell = valueCell(categoryName(segment.category), segmentText(segment));
    UIImageView *arrows = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.up.chevron.down"]];
    arrows.tintColor = UIColor.tertiaryLabelColor;
    cell.accessoryView = arrows;
    SGRowMenu(cell, categoryName(segment.category), segmentText(segment), voteMenu(segment));
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (self.navigationController.topViewController != self) return;
    if (path.section == SGEditorPlayback) {
        if (!self.live) return;
        if (SGPlayerState().isPaused) [(id<SPTPlayer>)SGPlayer() resume:nil];
        else [(id<SPTPlayer>)SGPlayer() pause:nil];
    } else if (path.section == SGEditorDrafts) {
        _draft = _drafts[path.row];
        [table reloadData];
    } else if (path.section == SGEditorDraft) {
        [self runDraftRow:self.draftRows[path.row].integerValue];
    }
}

- (void)runDraftRow:(SGEditorRow)row {
    if (row == SGRowNew && self.live) {
        _draft = [SGSponsorBlockDraft new];
        [self mark:YES at:playerPosition()];
    } else if ((row == SGRowPreviewStart || row == SGRowPreviewEnd) && self.live) {
        double edge = row == SGRowPreviewStart ? _draft.start : _draft.end;
        if (edge < 0) return;
        [(id<SPTPlayer>)SGPlayer() seekTo:MAX(0, edge - kPreviewLead)];
        if (SGPlayerState().isPaused) [(id<SPTPlayer>)SGPlayer() resume:nil];
    } else if (row == SGRowSubmit && self.live && !SGSponsorBlockDraftProblem(_draft, _duration)) {
        SGSponsorBlockConfirm *confirm = [SGSponsorBlockConfirm new];
        confirm.episode = _episode;
        confirm.episodeTitle = _episodeTitle;
        confirm.duration = _duration;
        confirm.draft = _draft;
        confirm.server = SGSponsorBlockServer();
        [self.navigationController pushViewController:confirm animated:YES];
    } else if (row == SGRowDelete) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"sponsorblock.delete_confirm", @"Delete Draft?") message:nil preferredStyle:UIAlertControllerStyleAlert];
        __weak SGSponsorBlockEditorPage *weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"sponsorblock.delete.action", @"Delete Draft") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            SGSponsorBlockEditorPage *page = weakSelf;
            if (!page) return;
            SGSponsorBlockDeleteDraft(page->_draft, page->_episode);
            [page changed];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        present(alert);
    }
}
@end

void SGSponsorBlockShowContribute(void) {
    if (!SGSponsorBlockContributeAvailable()) return;
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:[SGSponsorBlockEditorPage new]];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ present(sheet); });
}
