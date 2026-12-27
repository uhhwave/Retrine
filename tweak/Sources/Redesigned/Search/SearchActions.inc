#import "SearchCompletion.inc"

static char kHint, kHintRow, kReconfiguredWinner, kSave;

static void updateCompletion(UICollectionView *list);

static NSString *completionSuffix(NSString *typed, NSString *query) {
    if (!typed.length || !query.length) return nil;
    NSRange match = [query rangeOfString:typed options:NSAnchoredSearch | NSCaseInsensitiveSearch];
    if (match.location == NSNotFound || NSMaxRange(match) == query.length) return nil;
    return [query substringFromIndex:NSMaxRange(match)];
}

@interface SGRSearchHint : UIButton
@property(nonatomic, weak) UICollectionView *list;
@property(nonatomic, weak) UITextView *field;
@property(nonatomic, weak) UICollectionViewCell *row;
@property(nonatomic, weak) UILabel *suggestion;
@property(nonatomic, copy) NSIndexPath *path;
@property(nonatomic, copy) NSString *typed;
@property(nonatomic, strong) UIImageView *arrow;
@property(nonatomic, strong) UIAccessibilityCustomAction *action;
@end

@implementation SGRSearchHint
- (CGRect)titleRectForContentRect:(CGRect)rect {
    rect.size.width -= kArrowGap + kArrowSide;
    if (self.contentHorizontalAlignment == UIControlContentHorizontalAlignmentRight) rect.origin.x += kArrowGap + kArrowSide;
    return [super titleRectForContentRect:rect];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL rtl = self.contentHorizontalAlignment == UIControlContentHorizontalAlignmentRight;
    self.arrow.frame = CGRectMake(rtl ? 0 : self.bounds.size.width - kArrowSide, (self.bounds.size.height - kArrowSide) / 2, kArrowSide, kArrowSide);
}
- (void)stopObserving {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_field removeObserver:self forKeyPath:@"selectedRange" context:&kHint];
    [_field removeObserver:self forKeyPath:@"selectedTextRange" context:&kHint];
    _field = nil;
}
- (void)dealloc {
    [self stopObserving];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kHint) [self refresh:nil];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}
- (void)invalidate:(NSNotification *)note {
    self.hidden = YES;
    if (self.action) {
        NSMutableArray *actions = [self.field.accessibilityCustomActions mutableCopy];
        [actions removeObject:self.action];
        self.field.accessibilityCustomActions = actions;
        self.action = nil;
    }
}
- (NSString *)suffix {
    UITextView *field = self.field;
    if (!field.isFirstResponder || field.markedTextRange || !SGShownUnder(field, nil) ||
        ![self.suggestion isDescendantOfView:self.row] || ![self.row isDescendantOfView:self.list] ||
        !suggestionShown(self.suggestion, self.row, nil)) return nil;
    NSString *typed = field.text, *query = self.suggestion.text;
    if (!NSEqualRanges(field.selectedRange, NSMakeRange(typed.length, 0))) return nil;
    return completionSuffix(typed, query);
}
- (void)accept {
    if (self.hidden) return;
    [self invalidate:nil];
    NSString *suffix = [self suffix];
    if ([suffix isEqual:self.currentTitle]) [self.field insertText:suffix];
}
- (void)refresh:(NSNotification *)note {
    updateCompletion(self.list);
}
- (void)showCompletion {
    UITextView *field = self.field;
    NSString *suffix = [self suffix];
    if (!suffix) {
        [self invalidate:nil];
        return;
    }
    CGRect caret = [field caretRectForPosition:field.endOfDocument];
    NSWritingDirection direction = [field baseWritingDirectionForPosition:field.endOfDocument inDirection:UITextStorageDirectionBackward];
    BOOL rtl = direction == NSWritingDirectionRightToLeft ||
        (direction == NSWritingDirectionNatural && field.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    CGRect bounds = field.bounds;
    CGFloat gap = 2;
    CGFloat edge = rtl ? CGRectGetMinX(caret) - gap : CGRectGetMaxX(caret) + gap;
    CGFloat available = rtl ? edge - CGRectGetMinX(bounds) : CGRectGetMaxX(bounds) - edge;
    UIFont *font = field.font ?: [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    if (!CGRectIntersectsRect(bounds, caret) || available < kLeastRoom + kArrowSide + kArrowGap) {
        [self invalidate:nil];
        return;
    }
    self.titleLabel.font = font;
    self.titleLabel.adjustsFontForContentSizeCategory = field.adjustsFontForContentSizeCategory;
    self.contentHorizontalAlignment = rtl ? UIControlContentHorizontalAlignmentRight : UIControlContentHorizontalAlignmentLeft;
    [self setTitle:suffix forState:UIControlStateNormal];
    CGFloat width = MIN(available, ceil(self.titleLabel.intrinsicContentSize.width) + kArrowSide + kArrowGap);
    CGRect target = CGRectMake(rtl ? edge - width : edge, CGRectGetMidY(caret) - SGRGlassCircleSize / 2, width, SGRGlassCircleSize);
    self.frame = CGRectIntersection(field.superview.bounds, [field convertRect:target toView:field.superview]);
    NSString *whole = [field.text stringByAppendingString:suffix];
    if (!self.action || ![whole isEqual:self.accessibilityValue]) {
        [self invalidate:nil];
        self.accessibilityValue = whole;
        __weak SGRSearchHint *weak = self;
        NSString *name = [NSString stringWithFormat:SGL(@"settings.search_tab.completion.action", @"Complete to %@"), whole];
        self.action = [[UIAccessibilityCustomAction alloc] initWithName:name actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
            if (!weak || weak.hidden || action != weak.action) return NO;
            [weak accept];
            return YES;
        }];
        field.accessibilityCustomActions = [(field.accessibilityCustomActions ?: @[]) arrayByAddingObject:self.action];
    }
    if (!self.arrow.image || rtl != (self.arrow.transform.a < 0)) {
        self.arrow.image = [UIImage systemImageNamed:@"arrow.right"
                                  withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightSemibold]];
        self.arrow.transform = CGAffineTransformMakeScale(rtl ? -1 : 1, 1);
    }
    self.hidden = NO;
}
@end

static void removeCompletion(UICollectionView *list) {
    SGRSearchHint *hint = objc_getAssociatedObject(list, &kHint);
    if (!hint) return;
    [hint invalidate:nil];
    [hint stopObserving];
    [hint removeFromSuperview];
    objc_setAssociatedObject(hint.row, &kHintRow, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kHint, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void updateCompletion(UICollectionView *list) {
    if (sg_suggestionsMode != SGRSearchSuggestionsChips) {
        removeCompletion(list);
        return;
    }
    SGRSearchHint *hint = objc_getAssociatedObject(list, &kHint);
    UICollectionViewCell *row = nil;
    NSIndexPath *selected = nil;
    UILabel *label = nil;
    UITextView *field = autocomplete(list) && list.window ? searchField(list) : nil;
    NSString *typed = field.text;
    BOOL hasSuggestions = NO;
    SGRSearchPills *pills = nil;
    NSMutableArray<UIView *> *rows = nil;
    NSMutableArray<NSString *> *titles = nil;
    if (field) {
        BOOL reink = sg_color && hint && ![hint.typed isEqual:typed];
        for (NSIndexPath *path in [list.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)]) {
            UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
            if (cell.superview != list) continue;
            UIView *query = queryRow(cell);
            if (!query || !suggestionShown(query, cell, list)) continue;
            BOOL folded = objc_getAssociatedObject(cell, &kPillNatural) != nil;
            if (folded && !path.section && !path.item) {
                pills = objc_getAssociatedObject(cell, &kPillsKey);
                if (!pills) {
                    pills = [[SGRSearchPills alloc] initWithFrame:cell.bounds];
                    objc_setAssociatedObject(cell, &kPillsKey, pills, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    [cell addSubview:pills];
                }
                rows = [NSMutableArray array];
                titles = [NSMutableArray array];
            }
            UILabel *candidate = suggestionLabel(query);
            if (!candidate) continue;
            hasSuggestions = YES;
            if (folded) {
                [rows addObject:query];
                [titles addObject:candidate.text];
            } else if (reink) inkSuggestion(candidate, typed);
            if (row || !completionSuffix(typed, candidate.text)) continue;
            label = candidate;
            row = cell;
            selected = path;
            if (!reink && !pills) break;
        }
    }
    if (hint && (hint.field != field || !hasSuggestions)) {
        removeCompletion(list);
        hint = nil;
    }
    if (!hasSuggestions) {
        [pills showRows:@[] titles:@[] typed:@""];
        return;
    }
    if (!hint) {
        hint = [SGRSearchHint buttonWithType:UIButtonTypeCustom];
        hint.list = list;
        hint.field = field;
        [field addObserver:hint forKeyPath:@"selectedRange" options:0 context:&kHint];
        [field addObserver:hint forKeyPath:@"selectedTextRange" options:0 context:&kHint];
        hint.isAccessibilityElement = YES;
        hint.accessibilityTraits = UIAccessibilityTraitButton;
        hint.accessibilityLabel = SGL(@"settings.search.accept", @"Complete search");
        hint.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        hint.arrow = [UIImageView new];
        hint.arrow.contentMode = UIViewContentModeCenter;
        hint.arrow.tintColor = SGRPrimary();
        hint.arrow.backgroundColor = SGRSolidGlassFill();
        hint.arrow.layer.cornerRadius = kArrowSide / 2;
        [hint addSubview:hint.arrow];
        [hint addTarget:hint action:@selector(accept) forControlEvents:UIControlEventTouchUpInside];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:hint selector:@selector(refresh:) name:UITextViewTextDidChangeNotification object:field];
        [center addObserver:hint selector:@selector(refresh:) name:UITextViewTextDidBeginEditingNotification object:field];
        [center addObserver:hint selector:@selector(invalidate:) name:UITextViewTextDidEndEditingNotification object:field];
        [center addObserver:hint selector:@selector(invalidate:) name:NSTextStorageDidProcessEditingNotification object:field.textStorage];
        objc_setAssociatedObject(list, &kHint, hint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [field.superview addSubview:hint];
    }
    if (hint.row != row) {
        objc_setAssociatedObject(hint.row, &kHintRow, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        hint.row = row;
        if (row) objc_setAssociatedObject(row, &kHintRow, hint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    hint.suggestion = label;
    hint.path = selected;
    hint.typed = typed;
    [hint setTitleColor:SGRTertiary() forState:UIControlStateNormal];
    [hint showCompletion];
    if (pills) {
        NSUInteger shown = hint.hidden ? NSNotFound : [rows indexOfObjectIdenticalTo:queryRow(row)];
        if (shown != NSNotFound) {
            [rows removeObjectAtIndex:shown];
            [titles removeObjectAtIndex:shown];
        }
        [pills showRows:rows titles:titles typed:typed ?: @""];
    }
}

static BOOL currentWinner(SGRSearchHint *hint, UICollectionView *list) {
    UICollectionViewCell *row = hint.row;
    UILabel *label = hint.suggestion;
    if (row.superview != list || (!objc_getAssociatedObject(row, &kPillNatural) && !CGRectIntersectsRect(row.frame, list.bounds)) ||
        !samePath([list indexPathForCell:row], hint.path) || !suggestionShown(label, row, list)) return NO;
    UIView *query = queryRow(row);
    if (![query.accessibilityIdentifier isEqual:kSuggestionRow] || ![label isDescendantOfView:query]) return NO;
    NSString *suffix = completionSuffix(hint.typed, label.text);
    return suffix && (hint.hidden || [hint.currentTitle isEqual:suffix]);
}

// A sibling can lay out before the winning cell processes a Spotify edit.
static void updateRowCompletion(UICollectionView *list, UICollectionViewCell *cell, UILabel *text, UITextView *field) {
    if (sg_suggestionsMode != SGRSearchSuggestionsChips) return;
    SGRSearchHint *hint = objc_getAssociatedObject(list, &kHint);
    if (!list.window || !autocomplete(list)) {
        if (hint) removeCompletion(list);
        return;
    }
    if (!hint || hint.field != field || ![hint.typed isEqual:field.text] ||
        (hint.path && !currentWinner(hint, list))) {
        updateCompletion(list);
        return;
    }
    if (hint.row == cell) {
        if (text == hint.suggestion) [hint showCompletion];
        else updateCompletion(list);
        return;
    }
    if (suggestionShown(text, cell, list) && completionSuffix(hint.typed, text.text)) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!hint.path || (path && [path compare:hint.path] == NSOrderedAscending)) updateCompletion(list);
    }
}

// The row groups its own accessibility, and its 50x48 save slot forwards touches to an 18pt button.
// Expose that action beside the group without getting between SwipeView and its touch forwarder.
@interface SGRSearchSave : UIView
@property(nonatomic, weak) UIButton *stock;
@property(nonatomic, strong) UIView *plate;
@property(nonatomic) CGFloat nativeTX;
@property(nonatomic) CGFloat placedTX;
@end

@implementation SGRSearchSave
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return NO; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSString *)accessibilityLabel {
    return self.stock.accessibilityLabel ?: SGL(@"settings.player.hide.add_to_playlist.title", @"Add to playlist");
}
- (NSString *)accessibilityValue {
    return self.stock.selected ? SGL(@"settings.headgestures.teach.result.saved", @"Saved") :
        SGL(@"settings.translation.library.unsavedlabel", @"Not saved");
}
- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton | (self.stock.selected ? UIAccessibilityTraitSelected : 0) |
        (self.stock.enabled ? 0 : UIAccessibilityTraitNotEnabled);
}
- (BOOL)accessibilityActivate {
    UIButton *stock = self.stock;
    if (!stock.enabled || !self.superview || ![stock isDescendantOfView:self.superview] || !SGShownUnder(stock, nil)) return NO;
    [stock sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}
@end

static void offsetSave(SGRSearchSave *save, CGFloat offset) {
    UIButton *stock = save.stock;
    CGAffineTransform transform = stock.transform;
    if (transform.tx != save.placedTX) save.nativeTX = transform.tx;
    save.placedTX = save.nativeTX + offset;
    if (transform.tx == save.placedTX) return;
    transform.tx = save.placedTX;
    stock.transform = transform;
}

static void alignSave(UIView *row, UIView *card) {
    SGRSearchSave *save = objc_getAssociatedObject(row, &kSave);
    if (!save) return;
    UIView *plate = save.plate, *slot = plate.superview;
    CGRect bounds = slot.bounds;
    CGPoint center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    if (card) {
        CGRect face = SGFrameIn(card, slot);
        CGFloat radius = CGRectGetWidth(plate.bounds) / 2;
        // Keep the whole circle inside Spotify's original forwarding area.
        if (row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            center.x = MIN(CGRectGetMaxX(bounds) - radius, MAX(center.x, CGRectGetMinX(face) + kCardPadding + radius));
        else
            center.x = MAX(CGRectGetMinX(bounds) + radius, MIN(center.x, CGRectGetMaxX(face) - kCardPadding - radius));
    }
    plate.center = center;
    // Auto Layout keeps the button centered in the slot, even on a slot-only layout.
    offsetSave(save, center.x - CGRectGetMidX(bounds));
}

static void removeSave(UICollectionViewCell *cell) {
    SGRSearchSave *save = objc_getAssociatedObject(cell, &kSave);
    if (!save) return;
    offsetSave(save, 0);
    [save.plate removeFromSuperview];
    [save removeFromSuperview];
    objc_setAssociatedObject(cell, &kSave, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void updateSave(UICollectionViewCell *cell, BOOL result) {
    static char trackKey, slotKey, stockKey;
    UIView *track = result ? SGFindRemembered(cell.contentView, &trackKey, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"Components.UI.TrackRowSearch"];
    }) : nil;
    UIView *slot = SGFindIdentifier(track, @"Components.TrackRowSearch.SaveButton", &slotKey);
    UIButton *stock = (UIButton *)SGFindRemembered(slot, &stockKey, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIButton.class] && [v.accessibilityIdentifier isEqual:@"Components.UI.AddToButton"];
    });
    if (!stock || !SGShownUnder(stock, cell) || stock.alpha <= 0 || CGRectIsEmpty(slot.bounds)) {
        removeSave(cell);
        return;
    }
    SGRSearchSave *save = objc_getAssociatedObject(cell, &kSave);
    if (!save) {
        save = [SGRSearchSave new];
        save.plate = [UIView new];
        save.plate.userInteractionEnabled = NO;
        save.plate.accessibilityElementsHidden = YES;
        [cell.contentView addSubview:save];
        objc_setAssociatedObject(cell, &kSave, save, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (save.stock != stock) {
        offsetSave(save, 0);
        save.stock = stock;
        save.nativeTX = save.placedTX = stock.transform.tx;
    }
    save.frame = SGFrameIn(slot, cell.contentView);
    UIView *plate = save.plate;
    if (plate.superview != slot) [slot insertSubview:plate atIndex:0];
    CGFloat side = MIN(SGRGlassCircleSize, MIN(slot.bounds.size.width, slot.bounds.size.height)) - SGRGrid;
    plate.bounds = CGRectMake(0, 0, side, side);
    plate.layer.cornerRadius = side / 2;
    plate.backgroundColor = SGRBackgroundCard(nil) ?: cardColor(SGRNeutralField());
    SGRSearchWash *wash = objc_getAssociatedObject(cell, &kRow);
    alignSave(cell, wash.card.superview == cell ? wash.card : nil);
}

static void resetActions(UICollectionViewCell *cell) {
    objc_setAssociatedObject(cell, &kReconfiguredWinner, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRSearchHint *hint = objc_getAssociatedObject(cell, &kHintRow);
    if (hint) removeCompletion(hint.list);
    removeSave(cell);
}
