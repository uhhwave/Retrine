#import "Core/SGViewTree.h"
#import "SongMenu.h"

static inline UILabel *SGSongMenuArtistLabel(UIView *sheet, UIView **root, UILabel **title) {
    *root = SGFirstView(sheet, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:@"Components.UI.ContextMenuHeader"];
    });
    __block UILabel *name = nil;
    UILabel *artist = (UILabel *)SGFirstView(*root, ^BOOL(UIView *child) {
        if (![child isKindOfClass:UILabel.class] || ![child.accessibilityIdentifier isEqual:@"Encore.Label-internal"]) return NO;
        if (name) return YES;
        name = (UILabel *)child;
        return NO;
    });
    if (title) *title = name;
    return artist;
}

static inline void SGSongMenuSetSubtitle(UIView *root, UILabel *label, NSString *text) {
    NSString *artist = label.text;
    if (!text || [text isEqual:artist]) return;
    NSMutableAttributedString *styled = label.attributedText.mutableCopy;
    if (styled.length) {
        [styled replaceCharactersInRange:NSMakeRange(0, styled.length) withString:text];
        label.attributedText = styled;
    } else label.text = text;
    for (UIView *view = label; view; view = view.superview) {
        NSString *spoken = view.accessibilityLabel;
        if ([spoken hasSuffix:artist] && ![spoken hasSuffix:text])
            view.accessibilityLabel = [[spoken substringToIndex:spoken.length - artist.length] stringByAppendingString:text];
        if (view == root) break;
    }
}
