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
@end

@implementation SGRSearchHint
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
}
- (NSString *)suffix {
    UITextView *field = self.field;
    if (!field.isFirstResponder || field.markedTextRange || !SGShownUnder(field, nil) ||
        ![self.suggestion isDescendantOfView:self.row] || ![self.row isDescendantOfView:self.list] ||
        !SGShownUnder(self.suggestion, nil)) return nil;
    NSString *typed = field.text, *query = self.suggestion.text;
    if (!NSEqualRanges(field.selectedRange, NSMakeRange(typed.length, 0))) return nil;
    return completionSuffix(typed, query);
}
- (void)accept {
    if (self.hidden) return;
    self.hidden = YES;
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
    if (!CGRectIntersectsRect(bounds, caret) || available < font.pointSize) {
        [self invalidate:nil];
        return;
    }
    self.titleLabel.font = font;
    self.titleLabel.adjustsFontForContentSizeCategory = field.adjustsFontForContentSizeCategory;
    self.contentHorizontalAlignment = rtl ? UIControlContentHorizontalAlignmentRight : UIControlContentHorizontalAlignmentLeft;
    [self setTitle:suffix forState:UIControlStateNormal];
    CGFloat width = MIN(available, MAX(SGRGlassCircleSize, ceil(self.titleLabel.intrinsicContentSize.width)));
    CGRect target = CGRectMake(rtl ? edge - width : edge, CGRectGetMidY(caret) - SGRGlassCircleSize / 2, width, SGRGlassCircleSize);
    self.frame = CGRectIntersection(field.superview.bounds, [field convertRect:target toView:field.superview]);
    self.accessibilityValue = [field.text stringByAppendingString:suffix];
    self.hidden = NO;
}
@end

static void removeCompletion(UICollectionView *list) {
    SGRSearchHint *hint = objc_getAssociatedObject(list, &kHint);
    if (!hint) return;
    [hint stopObserving];
    [hint invalidate:nil];
    [hint removeFromSuperview];
    objc_setAssociatedObject(hint.row, &kHintRow, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kHint, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void updateCompletion(UICollectionView *list) {
    SGRSearchHint *hint = objc_getAssociatedObject(list, &kHint);
    UICollectionViewCell *row = nil;
    NSIndexPath *selected = nil;
    UILabel *label = nil;
    UITextView *field = autocomplete(list) && list.window ? searchField(list) : nil;
    NSString *typed = field.text;
    BOOL hasSuggestions = NO;
    if (field) {
        BOOL reink = sg_color && hint && ![hint.typed isEqual:typed];
        for (NSIndexPath *path in [list.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)]) {
            UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
            if (cell.superview != list) continue;
            UIView *query = queryRow(cell);
            if (!query || !SGShownUnder(query, list)) continue;
            UILabel *candidate = suggestionLabel(query);
            if (!candidate) continue;
            hasSuggestions = YES;
            if (reink) inkSuggestion(candidate, typed);
            if (row || !completionSuffix(typed, candidate.text)) continue;
            label = candidate;
            row = cell;
            selected = path;
            if (!reink) break;
        }
    }
    if (hint && (hint.field != field || !hasSuggestions)) {
        removeCompletion(list);
        hint = nil;
    }
    if (!hasSuggestions) return;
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
    [hint setTitleColor:SGRSecondary() forState:UIControlStateNormal];
    [hint showCompletion];
}

static BOOL currentWinner(SGRSearchHint *hint, UICollectionView *list) {
    UICollectionViewCell *row = hint.row;
    UILabel *label = hint.suggestion;
    if (row.superview != list || !CGRectIntersectsRect(row.frame, list.bounds) ||
        !samePath([list indexPathForCell:row], hint.path) || !SGShownUnder(label, list)) return NO;
    UIView *query = queryRow(row);
    if (![query.accessibilityIdentifier isEqual:kSuggestionRow] || ![label isDescendantOfView:query]) return NO;
    NSString *suffix = completionSuffix(hint.typed, label.text);
    return suffix && (hint.hidden || [hint.currentTitle isEqual:suffix]);
}

// A sibling can lay out before the winning cell processes a Spotify edit.
static void updateRowCompletion(UICollectionView *list, UICollectionViewCell *cell, UILabel *text, UITextView *field) {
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
    if (SGShownUnder(text, list) && completionSuffix(hint.typed, text.text)) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!hint.path || (path && [path compare:hint.path] == NSOrderedAscending)) updateCompletion(list);
    }
}

// The row groups its own accessibility, and its 50x48 save slot forwards touches to an 18pt button.
// Expose that action beside the group without getting between SwipeView and its touch forwarder.
@interface SGRSearchSave : UIView
@property(nonatomic, weak) UIButton *stock;
@property(nonatomic, strong) UIView *plate;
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

static void removeSave(UICollectionViewCell *cell) {
    SGRSearchSave *save = objc_getAssociatedObject(cell, &kSave);
    if (!save) return;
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
    save.stock = stock;
    save.frame = SGFrameIn(slot, cell.contentView);
    UIView *plate = save.plate;
    if (plate.superview != slot) [slot insertSubview:plate atIndex:0];
    CGFloat side = MIN(SGRGlassCircleSize, MIN(slot.bounds.size.width, slot.bounds.size.height)) - SGRGrid;
    plate.bounds = CGRectMake(0, 0, side, side);
    plate.center = CGPointMake(CGRectGetMidX(slot.bounds), CGRectGetMidY(slot.bounds));
    plate.layer.cornerRadius = side / 2;
    plate.backgroundColor = SGRBackgroundCard(nil) ?: cardColor(SGRNeutralField());
}

static void resetActions(UICollectionViewCell *cell) {
    objc_setAssociatedObject(cell, &kReconfiguredWinner, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRSearchHint *hint = objc_getAssociatedObject(cell, &kHintRow);
    if (hint) removeCompletion(hint.list);
    removeSave(cell);
}
