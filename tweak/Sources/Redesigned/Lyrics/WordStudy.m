#import "WordStudy.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

@interface SGRStudyWords : NSObject
@property (nonatomic, copy) NSString *text, *translation;
@property (nonatomic, copy) NSArray<NSString *> *tokens, *readings;
@property (nonatomic, copy) NSArray<NSValue *> *ranges, *clocks;
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *rows;
@end

@implementation SGRStudyWords
- (instancetype)initWithLine:(SGKaraokeLine *)line style:(SGRKaraokeStyle *)style {
    if (!(self = [super init])) return nil;
    _text = SGKaraokeLineText(line);
    _translation = line.translation;
    SGLyricsPreparedExtras *extras = style.extras[line.words];
    if (!extras) return nil; // A correction can precede publication of its measured style.
    SGKaraokeLine *spoken = line.pronunciation ?: extras.pronunciation;
    NSArray<NSValue *> *spans = extras.wordRanges;
    NSArray<NSValue *> *source = line.pronunciation ? spans : extras.sourceRanges;
    NSMutableArray *tokens = [NSMutableArray array], *ranges = [NSMutableArray array];
    NSMutableArray *readings = [NSMutableArray array], *clocks = [NSMutableArray array];
    // Provider clocks often describe syllables rather than lexical words.
    __block NSUInteger first = 0;
    [_text enumerateSubstringsInRange:NSMakeRange(0, _text.length) options:NSStringEnumerationByWords
        usingBlock:^(NSString *token, NSRange range, NSRange enclosing, BOOL *stop) {
            while (NSMaxRange([spans[first] rangeValue]) <= range.location) first++;
            NSUInteger last = first;
            while (NSMaxRange([spans[last] rangeValue]) < NSMaxRange(range)) last++;
            [tokens addObject:token];
            [ranges addObject:[NSValue valueWithRange:range]];
            [clocks addObject:[NSValue valueWithCGPoint:CGPointMake(line.words[first].start, line.words[last].end)]];
            NSMutableString *reading = [NSMutableString string];
            if (source.count == spoken.words.count) {
                for (NSUInteger i = 0; i < source.count; i++) {
                    NSRange span = [source[i] rangeValue];
                    if (!span.length || !NSIntersectionRange(span, range).length || NSMaxRange(span) > self.text.length) continue;
                    NSRange part = NSIntersectionRange(span, range);
                    part.location -= span.location;
                    NSString *piece = spoken.words[i].text;
                    if (part.length != span.length) piece = SGRKaraokeReadingFragment(piece, [self.text substringWithRange:span], part);
                    if (piece.length) [reading appendString:piece];
                }
            }
            NSString *hint = reading.length ? reading : [token stringByApplyingTransform:NSStringTransformToLatin reverse:NO];
            [readings addObject:hint ?: token];
        }];
    _tokens = tokens;
    _ranges = ranges;
    _readings = readings;
    _clocks = clocks;
    return self;
}
@end

static NSDictionary *sampleGlosses(void) {
    static NSDictionary *words;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        words = @{@"light":@[@"laɪt", @"glow"], @"comes":@[@"kʌmz", @"arrives"], @"over":@[@"oʊvər", @"above"],
                  @"the":@[@"ðə", @"article"], @"water":@[@"wɔːtər", @"sea"], @"hold":@[@"hoʊld", @"grip"],
                  @"on":@[@"ɒn", @"firmly"], @"to":@[@"tə", @"toward"], @"night":@[@"naɪt", @"dark"],
                  @"we":@[@"wiː", @"us"], @"sing":@[@"sɪŋ", @"chant"], @"it":@[@"ɪt", @"song"],
                  @"louder":@[@"laʊdər", @"stronger"], @"until":@[@"əntɪl", @"till"], @"morning":@[@"mɔːrnɪŋ", @"dawn"]};
    });
    return words;
}

static NSNotificationName const studyRetried = @"spotifyglass.studyRetried";

static UILabel *studyLabel(UIFont *font) {
    UILabel *chip = [UILabel new];
    chip.font = font;
    chip.numberOfLines = 0;
    chip.lineBreakMode = NSLineBreakByCharWrapping;
    chip.textAlignment = NSTextAlignmentCenter;
    chip.textColor = UIColor.labelColor;
    chip.backgroundColor = UIColor.secondarySystemBackgroundColor;
    chip.layer.cornerRadius = 7;
    chip.clipsToBounds = YES;
    return chip;
}

// Measure with the displaying label so script fallback and composed characters use the same line breaks.
static NSArray<UILabel *> *studyContinuations(UILabel *chip, CGFloat width, CGFloat budget, CGFloat padding) {
    NSString *text = chip.text;
    NSMutableArray *parts = [NSMutableArray array];
    CGSize constraint = CGSizeMake(width, CGFLOAT_MAX);
    // A hard line break starts a new page, not a label containing two empty lines.
    [text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        NSMutableArray<NSNumber *> *ends = [NSMutableArray arrayWithObject:@0];
        [line enumerateSubstringsInRange:NSMakeRange(0, line.length) options:NSStringEnumerationByComposedCharacterSequences
            usingBlock:^(NSString *part, NSRange range, NSRange enclosing, BOOL *end) {
                [ends addObject:@(NSMaxRange(range))];
            }];
        for (NSUInteger start = 0; start + 1 < ends.count;) {
            UILabel *label = parts.count ? studyLabel(chip.font) : chip;
            NSUInteger from = ends[start].unsignedIntegerValue;
            NSUInteger lo = start + 1, hi = ends.count;
            while (lo + 1 < hi) {
                NSUInteger mid = lo + (hi - lo) / 2;
                label.text = [line substringWithRange:NSMakeRange(from, ends[mid].unsignedIntegerValue - from)];
                if (ceil([label sizeThatFits:constraint].height) <= budget - padding) lo = mid;
                else hi = mid;
            }
            label.text = [line substringWithRange:NSMakeRange(from, ends[lo].unsignedIntegerValue - from)];
            CGFloat height = ceil([label sizeThatFits:constraint].height);
            label.frame = CGRectMake(0, 0, width, MIN(budget, height + padding));
            [parts addObject:label];
            start = lo;
        }
    }];
    return parts;
}

@implementation SGRWordStudy {
    SGRStudyWords *_words;
    BOOL _right, _rtl, _preview, _showTranslation;
    UIFont *_font;
    NSArray<NSArray<UILabel *> *> *_chips;
    NSArray<UILabel *> *_lit;
    double _time;
    dispatch_block_t _resize;
    UIScrollView *_pages;
    CGFloat _available, _viewport, _measuredHeight;
    BOOL _compact;
}

- (instancetype)initWithLine:(SGKaraokeLine *)line index:(NSInteger)index style:(SGRKaraokeStyle *)style
                       width:(CGFloat)width size:(CGFloat)size preview:(BOOL)preview {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, width, 0)])) return nil;
    _index = index;
    _words = [[SGRStudyWords alloc] initWithLine:line style:style];
    if (!_words.tokens.count) return nil;
    _preview = preview;
    _right = alignsRight(line);
    _rtl = SGRKaraokeReadsRightToLeft(_words.text);
    _showTranslation = !style.translation && _words.translation.length;
    _font = [UIFont systemFontOfSize:MAX(12, size * 0.46) weight:UIFontWeightMedium];
    _time = -1;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    return self;
}

- (void)loadWithResize:(dispatch_block_t)resize {
    if (_preview || !SGFlag(SGRKeyLyricsStudy, NO)) return;
    _resize = [resize copy];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(retried:) name:studyRetried object:nil];
    __weak typeof(self) weak = self;
    SGLyricsStudy(_words.text, _words.tokens, NO, ^(NSArray *rows, BOOL retry) {
        if (rows) [weak applyRows:rows];
    });
}

- (void)retried:(NSNotification *)note {
    SGRStudyWords *words = note.object;
    if ([_words.text isEqual:words.text] && [_words.tokens isEqual:words.tokens]) [self applyRows:words.rows];
}

- (void)applyRows:(NSArray *)rows {
    if (_words.rows == rows || !SGFlag(SGRKeyLyricsStudy, NO)) return;
    _words.rows = rows;
    if (!_chips) return;
    [self render];
    _resize();
}

- (CGFloat)fitBelowLine:(CGFloat)lineHeight viewport:(CGFloat)height compact:(BOOL)compact {
    if (!_chips || _available != height - lineHeight || _viewport != height || _compact != compact) {
        _viewport = height;
        _available = height - lineHeight;
        _compact = compact;
        [self render];
    }
    return _measuredHeight;
}

- (void)render {
    for (UIView *view in self.subviews) [view removeFromSuperview];
    _pages = nil;
    _lit = nil;
    self.userInteractionEnabled = NO;
    CGFloat width = self.bounds.size.width, gap = 5, x = 0, y = gap, height = 0;
    const CGFloat padding = 6;
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:_font
        compatibleWithTraitCollection:self.traitCollection];
    NSMutableArray *chips = [NSMutableArray array], *labels = [NSMutableArray array], *groups = [NSMutableArray array];
    NSUInteger row = 0;
    BOOL translation = _showTranslation && !_words.rows;
    NSUInteger count = _words.tokens.count + translation;
    for (NSUInteger i = 0; i <= count; i++) {
        UILabel *chip = nil;
        BOOL footer = translation && i == _words.tokens.count;
        CGSize size = CGSizeZero;
        if (i < count) {
            chip = studyLabel(font);
            NSMutableArray *parts = nil;
            if (footer) chip.text = _words.translation;
            else {
                NSString *word = _words.tokens[i];
                NSArray *gloss = _preview ? sampleGlosses()[word.lowercaseString] : _words.rows[i];
                NSString *reading = gloss ? gloss[0] : _words.readings[i];
                parts = [NSMutableArray arrayWithObject:word];
                if (![word isEqual:reading]) [parts addObject:reading];
                if (gloss) [parts addObject:gloss[1]];
                chip.text = [parts componentsJoinedByString:@"\n"];
            }
            [labels addObject:chip.text];
            size = [chip sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
            if (_compact && parts && size.height + padding + 2 * gap > _available) {
                chip.text = [parts componentsJoinedByString:@" · "];
                size = [chip sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
            }
            size.width = MIN(width, ceil(size.width) + 12);
            size.height = ceil(size.height) + padding;
            if (_compact && size.height + 2 * gap > _available) size.width = width;
        }
        if (x && (!chip || footer || x + size.width > width)) {
            CGFloat origin = _right ? width - x + gap : 0;
            for (NSUInteger j = row; j < i; j++) {
                UILabel *item = chips[j];
                CGRect frame = item.frame;
                frame.origin.x = origin + (_rtl ? x - gap - CGRectGetMaxX(frame) : frame.origin.x);
                item.frame = frame;
            }
            y += height + gap;
            x = height = 0;
            row = i;
        }
        if (!chip) break;
        chip.frame = CGRectMake(x, y, size.width, size.height);
        [self addSubview:chip];
        [chips addObject:chip];
        [groups addObject:@[chip]];
        x += size.width + gap;
        height = MAX(height, size.height);
    }
    _measuredHeight = y;
    self.accessibilityLabel = [labels componentsJoinedByString:@". "];
    // When the complete stack cannot fit, page by whole visual rows, following the word clock.
    if (_viewport > 0 && y > _available) {
        _pages = [UIScrollView new];
        _pages.pagingEnabled = YES;
        _pages.showsHorizontalScrollIndicator = NO;
        _pages.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        self.userInteractionEnabled = !_preview;
        [self addSubview:_pages];
        CGFloat previous = -1, left = -width;
        y = 0;
        for (NSUInteger i = 0; i < chips.count; i++) {
            UILabel *chip = chips[i];
            CGRect frame = chip.frame;
            if (frame.origin.y != previous) {
                previous = frame.origin.y;
                left += width;
            }
            CGFloat inset = gap;
            if (_compact && frame.size.height + 2 * gap > _available) {
                CGFloat room = MAX(0, _available - ceil(font.lineHeight));
                inset = MIN(gap, room / 2);
                groups[i] = studyContinuations(chip, width, _available - 2 * inset, MIN(padding, room - 2 * inset));
            }
            for (UILabel *part in groups[i]) {
                if (part != chip) left += width;
                CGRect piece = part.frame;
                piece.origin.x += left;
                piece.origin.y = inset;
                part.frame = piece;
                [_pages addSubview:part];
                y = MAX(y, CGRectGetMaxY(piece) + inset);
            }
        }
        _pages.contentSize = CGSizeMake(left + width, y);
        if (!_compact) y = MIN(y, _viewport);
        _pages.frame = CGRectMake(0, 0, width, y);
    }
    _chips = groups;
    self.bounds = CGRectMake(0, 0, width, y);
    [self showTime:_time];
}

- (void)showTime:(double)ms {
    _time = ms;
    NSArray<UILabel *> *current = nil;
    for (NSUInteger i = 0; i < _words.clocks.count; i++) {
        CGPoint clock = _words.clocks[i].CGPointValue;
        if (clock.x <= ms && ms < clock.y) { current = _chips[i]; break; }
    }
    if (current == _lit) return;
    for (UILabel *part in _lit) {
        part.backgroundColor = UIColor.secondarySystemBackgroundColor;
        part.textColor = UIColor.labelColor;
    }
    _lit = current;
    for (UILabel *part in _lit) {
        part.backgroundColor = UIColor.labelColor;
        part.textColor = UIColor.systemBackgroundColor;
    }
    if (_pages && current) {
        CGFloat width = self.bounds.size.width;
        _pages.contentOffset = CGPointMake(floor(CGRectGetMidX(current.firstObject.frame) / width) * width, 0);
    }
}

- (NSUInteger)sourceOffsetAt:(CGPoint)point {
    if (_pages) point = [_pages convertPoint:point fromView:self];
    for (NSUInteger i = 0; i < _words.ranges.count; i++) {
        for (UILabel *part in _chips[i])
            if (CGRectContainsPoint(part.frame, point)) return _words.ranges[i].rangeValue.location;
    }
    return NSNotFound;
}
@end

@interface SGRStudyController : UITableViewController
@property (nonatomic, strong) SGRStudyWords *words;
@property (nonatomic) NSUInteger selected;
@property (nonatomic) BOOL dismissed;
@property (nonatomic, copy) NSString *status;
@property (nonatomic) BOOL retry;
@property (nonatomic) BOOL corrected;
@end

@implementation SGRStudyController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.lyrics.study.title", @"Word study");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    if (!self.corrected) [self loadWords];
}

- (void)close { [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil]; }

- (void)loadWords {
    if (!SGFlag(SGRKeyLyricsStudy, NO)) return;
    BOOL retry = self.retry;
    self.retry = NO;
    self.status = SGL(@"settings.lyrics.study.loading", @"Looking up words…");
    [self.tableView reloadData];
    __weak typeof(self) weak = self;
    SGRStudyWords *words = self.words;
    SGLyricsStudy(words.text, words.tokens, retry, ^(NSArray *rows, BOOL canRetry) {
        if (!SGFlag(SGRKeyLyricsStudy, NO)) return;
        words.rows = rows;
        if (retry && rows) [NSNotificationCenter.defaultCenter postNotificationName:studyRetried object:words];
        SGRStudyController *sheet = weak;
        if (!sheet || sheet.navigationController.isBeingDismissed || sheet.dismissed) return;
        sheet.retry = canRetry;
        sheet.status = rows ? nil : canRetry ? SGL(@"settings.lyrics.retry", @"Retry")
            : SGL(@"settings.lyrics.study.setup", @"Set up a service in Lyrics › Translation & AI for meanings and usage notes.");
        [sheet.tableView reloadData];
    });
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.navigationController.isBeingDismissed || !self.navigationController.presentingViewController) self.dismissed = YES;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return 1 + self.words.tokens.count + (self.status != nil);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    content.textProperties.numberOfLines = content.secondaryTextProperties.numberOfLines = 0;
    content.secondaryTextProperties.color = UIColor.labelColor;
    if (!path.row) {
        content.text = self.words.text;
        content.secondaryText = self.words.translation;
        cell.accessibilityTraits |= UIAccessibilityTraitHeader;
    } else if (self.status && path.row == 1) {
        content.text = self.status;
        if (self.retry) {
            cell.accessibilityTraits |= UIAccessibilityTraitButton;
            content.textProperties.color = UIColor.linkColor;
        }
    } else {
        NSUInteger index = path.row - 1 - (self.status != nil);
        if (self.selected != NSNotFound && index <= self.selected) {
            index = index ? index - 1 : self.selected;
            if (index == self.selected) {
                cell.accessibilityTraits |= UIAccessibilityTraitSelected;
                cell.backgroundColor = UIColor.tertiarySystemFillColor;
            }
        }
        NSArray *row = self.words.rows[index];
        NSString *word = self.words.tokens[index], *reading = row ? row[0] : self.words.readings[index];
        content.text = [word isEqual:reading] ? word : [NSString stringWithFormat:@"%@  ·  %@", word, reading];
        if (row) content.secondaryText = [NSString stringWithFormat:@"%@\n%@", row[1], row[2]];
    }
    cell.contentConfiguration = content;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (self.retry && path.row == 1) [self loadWords];
}
@end

UINavigationController *SGRStudySheet(SGRKaraokeLineView *row, SGRKaraokeStyle *style, NSUInteger offset) {
    SGRStudyController *sheet = [[SGRStudyController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sheet.words = [[SGRStudyWords alloc] initWithLine:row.line style:style];
    if (!sheet.words) return nil;
    sheet.corrected = row.corrected;
    sheet.selected = [sheet.words.ranges indexOfObjectPassingTest:^BOOL(NSValue *span, NSUInteger i, BOOL *stop) {
        return NSLocationInRange(offset, span.rangeValue);
    }];
    sheet.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
        style:UIBarButtonItemStylePlain target:nil action:nil];
    sheet.navigationItem.leftBarButtonItem.accessibilityLabel = SGL(@"settings.lyrics.study.actions", @"Line actions");
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *presentation = nav.sheetPresentationController;
    presentation.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    presentation.prefersGrabberVisible = YES;
    presentation.prefersEdgeAttachedInCompactHeight = YES;
    return nav;
}
