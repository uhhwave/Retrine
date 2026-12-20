#import "Popular.h"
#import <objc/runtime.h>

@interface SGPopularState : NSObject
@property (nonatomic, weak) UIView *subtitle, *expandedButton;
@property (nonatomic) CGFloat alpha, naturalHeight;
@property (nonatomic) BOOL clipped, hidden, excluded;
@property (nonatomic) UIViewAutoresizing resizing;
@end
@implementation SGPopularState @end

static char stateKey;

static SGPopularState *stateFor(UICollectionViewCell *cell) {
    SGPopularState *state = objc_getAssociatedObject(cell, &stateKey);
    if (!state) {
        state = [SGPopularState new];
        objc_setAssociatedObject(cell, &stateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void conceal(UICollectionViewCell *cell, SGPopularState *state) {
    UIView *content = cell.contentView;
    content.autoresizingMask &= ~UIViewAutoresizingFlexibleHeight;
    CGRect frame = CGRectMake(0, 0, cell.bounds.size.width, state.naturalHeight);
    if (!CGRectEqualToRect(content.frame, frame)) content.frame = frame;
    content.hidden = YES;
    cell.clipsToBounds = YES;
    cell.accessibilityElementsHidden = YES;
}

static void restoreSize(UICollectionViewCell *cell, SGPopularState *state) {
    if (!state.naturalHeight) return;
    UIView *content = cell.contentView;
    content.autoresizingMask = state.resizing;
    content.hidden = state.hidden;
    cell.clipsToBounds = state.clipped;
    cell.accessibilityElementsHidden = state.excluded;
    if (cell.bounds.size.height > 0) content.frame = cell.bounds;
    state.naturalHeight = 0;
}

static void restoreCount(SGPopularState *state) {
    if (state.subtitle.alpha == 0) state.subtitle.alpha = state.alpha;
    state.subtitle = nil;
}

void SGPopularReset(UICollectionViewCell *cell) {
    SGPopularState *state = objc_getAssociatedObject(cell, &stateKey);
    if (!state) return;
    restoreCount(state);
    restoreSize(cell, state);
    objc_setAssociatedObject(cell, &stateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGPopularFit(UICollectionViewCell *cell, SGPopularSong song, NSInteger limit, UICollectionViewLayoutAttributes *attributes) {
    SGPopularState *state = objc_getAssociatedObject(cell, &stateKey);
    if (!SGPopularShouldCollapse(cell, song, limit)) {
        restoreSize(cell, state);
        return;
    }
    if (!state) state = stateFor(cell);
    if (!state.naturalHeight) {
        if (attributes.size.height <= 0) return;
        state.resizing = cell.contentView.autoresizingMask;
        state.hidden = cell.contentView.hidden;
        state.clipped = cell.clipsToBounds;
        state.excluded = cell.accessibilityElementsHidden;
    }
    if (attributes.size.height > 0) state.naturalHeight = attributes.size.height;
    conceal(cell, state);
    attributes.size = CGSizeMake(attributes.size.width, 0);
}

void SGPopularLayout(UICollectionViewCell *cell, SGPopularSong song, NSInteger limit, BOOL hideCounts) {
    SGPopularState *state = objc_getAssociatedObject(cell, &stateKey);
    if (state.naturalHeight) {
        if (SGPopularShouldCollapse(cell, song, limit)) conceal(cell, state);
        else restoreSize(cell, state);
    }
    UIView *subtitle = nil;
    if (song.rank && hideCounts) {
        static char key;
        subtitle = SGFindIdentifier(cell.contentView, @"RetrievalRowElementUI.Subtitle.Label", &key);
    }
    if (state.subtitle != subtitle) {
        restoreCount(state);
        if (subtitle) {
            state = stateFor(cell);
            state.subtitle = subtitle;
            state.alpha = subtitle.alpha;
        }
    }
    if (subtitle.alpha != 0) subtitle.alpha = 0;

    // The collapsed sixth track and the expanded footer are different model cases.
    // Only activate the former, after the collection view's sizing transaction.
    if (!song.more) state.expandedButton = nil;
    if (!song.more || song.rank != SGPopularCollapsed + 1 || limit <= SGPopularCollapsed || !cell.window ||
        state.naturalHeight || cell.contentView.hidden || !cell.bounds.size.height) return;
    UIView *button = SGPopularButton(cell);
    if (!button || state.expandedButton == button) return;
    state = stateFor(cell);
    state.expandedButton = button;
    __weak UICollectionViewCell *weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionViewCell *live = weakCell;
        if (!live.window || objc_getAssociatedObject(live, &stateKey) != state ||
            SGPopularButton(live) != button || state.expandedButton != button || !SGShownUnder(button, live)) return;
        UIControl *control = (id)SGFirstView(button, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; });
        if (control && !control.enabled) return;
        if (control.allControlEvents & UIControlEventPrimaryActionTriggered)
            [control sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
        else if (control.allControlEvents & UIControlEventTouchUpInside)
            [control sendActionsForControlEvents:UIControlEventTouchUpInside];
        else [button accessibilityActivate];
    });
}
