#import "Core/SGViewTree.h"

static inline BOOL SGBarInSheet(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:@"sheet-view"] || [NSStringFromClass(v.class) containsString:@"SheetImpl"]) return YES;
    }
    return NO;
}

static inline UIView *SGBarDuration(UIView *bar) {
    static char key;
    return SGFindRemembered(bar, &key, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqualToString:@"now-playing-bar-duration"];
    });
}

// The height keeps out a view of the same module that can hold the track card too.
static inline BOOL SGBarJamStrip(UIView *view) {
    return view.bounds.size.height <= 60 && SGClassNamed(view.class, @"AttachmentsImpl") && SGClassNamed(view.class, @"Hat");
}

static const CGFloat SGBarLineMaxHeight = 3;
static inline BOOL SGBarProgressLine(UIView *view) {
    CGSize size = view.frame.size;
    return size.height <= SGBarLineMaxHeight && size.width >= 200 && view.superview.bounds.size.height >= 40;
}

// A slot already hidden by Spotify must not become visible when the bar replaces it.
static inline BOOL SGHideBarLine(UIView *__weak *current, UIView *line) {
    static __weak UIView *owned;
    UIView *previous = *current;
    BOOL changed = previous != line;
    if (changed) {
        *current = line;
        UIView *restore = owned;
        owned = nil;
        restore.hidden = NO;
    }
    if (line && !line.hidden) {
        owned = line;
        line.hidden = YES;
        return YES;
    }
    return changed;
}
