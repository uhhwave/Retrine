// The lyric card's picker (LyricCardPicker.h): format and card options at the top, then the song's lines, a tap
// picking one or putting it back; the card takes them in the song's order. With a card's worth picked, the lines
// left are dimmed and read as unavailable, and a tap on one says how many a card holds.
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "LyricCardPicker.h"

static NSString *const kLineCell = @"line", *const kOptionCell = @"option";

typedef NS_ENUM(NSInteger, SGROptionRow) {
    SGROptionRowFormat = 0,
    SGROptionRowPronunciation = 1,
    SGROptionRowMark = 2,
};

@interface _SGRLyricVideoCancel : NSObject
- (void)markCancelled;
- (BOOL)isCancelled;
@end

@implementation _SGRLyricVideoCancel {
    atomic_bool _cancelled;
}
- (void)markCancelled {
    atomic_store(&_cancelled, true);
}
- (BOOL)isCancelled {
    return atomic_load(&_cancelled);
}
@end

static NSString *mostLinesText(void) {
    return [NSString stringWithFormat:SGL(@"settings.lyrics.card.most", @"Choose up to %lu lines."), (unsigned long)SGRLyricCardMostLines];
}

@interface SGRLyricCardPicker : UITableViewController
@end

@implementation SGRLyricCardPicker {
    NSArray<SGRLyricCardLine *> *_lines;
    NSString *_track;
    NSMutableIndexSet *_picked;
    NSUInteger _first;   // the line held to open the picker, shown in the middle as it opens
    BOOL _hasPronunciation, _pronunciation, _showMark, _sharing;
    SGRLyricCardFormat _format;
    UIBarButtonItem *_share;
    _SGRLyricVideoCancel *_cancel;
}

- (instancetype)initWithLines:(NSArray<SGRLyricCardLine *> *)lines picked:(NSUInteger)picked pronunciation:(BOOL)pronunciation
                        track:(NSString *)track {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _lines = [lines copy];
    _track = [track copy];
    _first = picked;
    _picked = picked < lines.count ? [NSMutableIndexSet indexSetWithIndex:picked] : [NSMutableIndexSet indexSet];
    for (SGRLyricCardLine *line in lines) _hasPronunciation |= line.pronunciation.length > 0;
    _pronunciation = pronunciation && _hasPronunciation;
    _format = SGRLyricCardFormatImage;
    _showMark = YES;
    self.title = SGL(@"settings.lyrics.card.title", @"Lyric Card");
    return self;
}

- (void)dealloc {
    [_cancel markCancelled];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                          target:self action:@selector(cancel)];
    _share = [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.lyrics.card.share", @"Share") style:UIBarButtonItemStyleDone
                                             target:self action:@selector(share)];
    _share.accessibilityLabel = SGL(@"settings.lyrics.card.share.label", @"Share lyric card");
    self.navigationItem.rightBarButtonItem = _share;
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:kLineCell];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:kOptionCell];
    [self updateShare];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_first >= _lines.count) return;
    [self.tableView layoutIfNeeded];
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)_first inSection:[self linesSection]]
                          atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    _first = NSNotFound;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [_cancel markCancelled];
    }
}

- (BOOL)hasSyncedSelection {
    if (_picked.count > 0) {
        __block BOOL synced = NO;
        [_picked enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
            if (_lines[idx].hasTiming) {
                synced = YES;
                *stop = YES;
            }
        }];
        return synced;
    }
    for (SGRLyricCardLine *line in _lines) {
        if (line.hasTiming) return YES;
    }
    return NO;
}

- (NSArray<NSNumber *> *)optionRows {
    NSMutableArray<NSNumber *> *rows = [NSMutableArray arrayWithObject:@(SGROptionRowFormat)];
    if (_hasPronunciation) [rows addObject:@(SGROptionRowPronunciation)];
    if (_format == SGRLyricCardFormatVideo) [rows addObject:@(SGROptionRowMark)];
    return rows;
}

- (NSInteger)linesSection {
    return 1;
}

- (BOOL)isOption:(NSIndexPath *)path {
    return path.section == 0;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == [self linesSection] ? (NSInteger)_lines.count : (NSInteger)[self optionRows].count;
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == [self linesSection]) return mostLinesText();
    return [self hasSyncedSelection] ? nil : SGL(@"settings.lyrics.card.needs_synced", @"Video requires synced lyrics.");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if ([self isOption:path]) {
        UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:kOptionCell forIndexPath:path];
        SGROptionRow kind = (SGROptionRow)[self optionRows][(NSUInteger)path.row].integerValue;
        UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
        if (kind == SGROptionRowFormat) {
            content.text = SGL(@"settings.lyrics.card.format", @"Format");
            cell.contentConfiguration = content;
            UISegmentedControl *segment = [[UISegmentedControl alloc] initWithItems:@[
                SGL(@"settings.lyrics.card.format.image", @"Image"),
                SGL(@"settings.lyrics.card.format.video", @"Video"),
            ]];
            BOOL synced = [self hasSyncedSelection];
            [segment setEnabled:synced forSegmentAtIndex:SGRLyricCardFormatVideo];
            segment.selectedSegmentIndex = synced ? _format : SGRLyricCardFormatImage;
            segment.enabled = !_sharing;
            [segment sizeToFit];
            [segment addTarget:self action:@selector(formatChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = segment;
        } else if (kind == SGROptionRowPronunciation) {
            content.text = SGL(@"settings.lyrics.card.pronunciation", @"Show Pronunciation");
            cell.contentConfiguration = content;
            UISwitch *toggle = [UISwitch new];
            toggle.on = _pronunciation;
            toggle.enabled = !_sharing;
            toggle.accessibilityLabel = content.text;
            [toggle addTarget:self action:@selector(pronunciationToggled:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        } else {
            content.text = SGL(@"settings.lyrics.card.mark", @"Retrine Watermark");
            cell.contentConfiguration = content;
            UISwitch *toggle = [UISwitch new];
            toggle.on = _showMark;
            toggle.enabled = !_sharing;
            toggle.accessibilityLabel = content.text;
            [toggle addTarget:self action:@selector(markToggled:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
        }
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:kLineCell forIndexPath:path];
    NSUInteger row = (NSUInteger)path.row;
    SGRLyricCardLine *line = _lines[row];
    BOOL picked = [_picked containsIndex:row];
    BOOL unavailable = !picked && _picked.count >= SGRLyricCardMostLines;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = line.text;
    content.secondaryText = _pronunciation ? line.pronunciation : nil;
    content.textProperties.color = unavailable ? UIColor.tertiaryLabelColor : UIColor.labelColor;
    content.secondaryTextProperties.color = unavailable ? UIColor.tertiaryLabelColor : UIColor.secondaryLabelColor;
    cell.contentConfiguration = content;
    SGViewSetRedactsDiagnosticText(cell, line.redactsDiagnosticText);
    cell.accessoryType = picked ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (picked ? UIAccessibilityTraitSelected : 0)
                             | (unavailable ? UIAccessibilityTraitNotEnabled : 0);
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if ([self isOption:path] || _sharing) return;
    NSUInteger row = (NSUInteger)path.row;
    if ([_picked containsIndex:row]) {
        [_picked removeIndex:row];
    } else if (_picked.count < SGRLyricCardMostLines) {
        [_picked addIndex:row];
    } else {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, mostLinesText());
        return;
    }
    if (![self hasSyncedSelection] && _format == SGRLyricCardFormatVideo) {
        _format = SGRLyricCardFormatImage;
    }
    // Every line shown: reaching the most a card holds, or leaving it, dims or brightens the rest.
    [table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    [table reconfigureRowsAtIndexPaths:table.indexPathsForVisibleRows];
    [self updateShare];
}

- (void)formatChanged:(UISegmentedControl *)segment {
    SGRLyricCardFormat next = segment.selectedSegmentIndex == SGRLyricCardFormatVideo ? SGRLyricCardFormatVideo : SGRLyricCardFormatImage;
    if (next == SGRLyricCardFormatVideo && ![self hasSyncedSelection]) {
        next = SGRLyricCardFormatImage;
        segment.selectedSegmentIndex = SGRLyricCardFormatImage;
    }
    if (_format == next) return;
    _format = next;
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationAutomatic];
}

- (void)pronunciationToggled:(UISwitch *)toggle {
    _pronunciation = toggle.on;
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:[self linesSection]] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)markToggled:(UISwitch *)toggle {
    _showMark = toggle.on;
}

- (void)updateShare {
    _share.enabled = _picked.count > 0 && !_sharing;
}

- (void)cancel {
    [_cancel markCancelled];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)share {
    if (_sharing || !_picked.count) return;
    _sharing = YES;
    [self updateShare];
    __weak SGRLyricCardPicker *weakSelf = self;
    NSArray<SGRLyricCardLine *> *selected = [_lines objectsAtIndexes:_picked];
    if (_format == SGRLyricCardFormatVideo && [self hasSyncedSelection]) {
        _cancel = [_SGRLyricVideoCancel new];
        _SGRLyricVideoCancel *cancel = _cancel;
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:spinner];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
        SGRShareLyricCardVideo(selected, _pronunciation, _showMark, _track, self, _share, ^BOOL {
            return [cancel isCancelled];
        }, ^(BOOL shared) {
            SGRLyricCardPicker *picker = weakSelf;
            if (!picker) return;
            picker->_sharing = NO;
            picker->_cancel = nil;
            picker.navigationItem.rightBarButtonItem = picker->_share;
            [picker updateShare];
            [picker.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
            if (shared) [picker dismissViewControllerAnimated:YES completion:nil];
        });
        return;
    }
    SGRShareLyricCard(selected, _pronunciation, _track, self, _share, ^(BOOL shared) {
        SGRLyricCardPicker *picker = weakSelf;
        if (!picker) return;
        picker->_sharing = NO;
        [picker updateShare];
        if (shared) [picker dismissViewControllerAnimated:YES completion:nil];
    });
}

@end

void SGRPresentLyricCardPicker(NSArray<SGRLyricCardLine *> *lines, NSUInteger picked, BOOL pronunciation, NSString *trackID) {
    UIViewController *top = SGTopController();
    if (!top || !lines.count) return;
    SGRLyricCardPicker *picker = [[SGRLyricCardPicker alloc] initWithLines:lines picked:picked pronunciation:pronunciation track:trackID];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(navigation);
    [top presentViewController:navigation animated:YES completion:nil];
}
