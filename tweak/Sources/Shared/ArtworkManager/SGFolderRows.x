#import "SGLibraryArtwork.h"
#import "SGFolderCovers.h"
#import <objc/runtime.h>

static char kFolderKey;

static BOOL folderCandidate(UIView *cell, UIView *host) {
    return cell.window && !cell.hidden && [host isDescendantOfView:cell] &&
        (gridArtwork(host) || [itemAround(cell, host).accessibilityIdentifier isEqual:@"Folder.Row.Library"]);
}

@interface SGLibraryFolderCover : NSObject
@property (nonatomic, weak) UIView *cell, *host;
@property (nonatomic, copy) NSString *uri;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, strong) UIImageView *overlay;
@property (nonatomic, strong) NSMapTable<UIView *, NSNumber *> *concealed;
@end

@implementation SGLibraryFolderCover
- (void)clear {
    _generation++;
    [_overlay removeFromSuperview];
    _overlay = nil;
    for (UIView *view in _concealed) if (!view.alpha) view.alpha = [_concealed objectForKey:view].doubleValue;
    [_concealed removeAllObjects];
    _host = nil;
    _uri = nil;
}
- (void)changed:(NSNotification *)note {
    [self clear];
    [_cell setNeedsLayout];
}
- (void)display {
    UIView *host = _host;
    if (!_overlay || !host) return;
    SGForEachView(host, ^(UIView *view) {
        if (view == host || !view.alpha || !(SGClassEndsWith(view.class, @"FolderArtworkView") ||
            SGClassEndsWith(view.class, @"EncoreImageView"))) return;
        [self.concealed setObject:@(view.alpha) forKey:view];
        view.alpha = 0;
    });
    _overlay.frame = host.bounds;
    if (_overlay.superview != host) [host addSubview:_overlay];
    else if (host.subviews.lastObject != _overlay) [host bringSubviewToFront:_overlay];
}
@end

static void clearFolder(UIView *cell) {
    SGLibraryFolderCover *binding = objc_getAssociatedObject(cell, &kFolderKey);
    [binding clear];
}

static void folderArtwork(UIView *cell) {
    SGLibraryFolderCover *binding = objc_getAssociatedObject(cell, &kFolderKey);
    UIView *host = artworkIn(cell);
    if (!folderCandidate(cell, host)) { [binding clear]; return; }
    BOOL empty = [SGFolderCovers knownEmpty];
    NSString *uri = empty ? nil : [SGRLibraryItem folderURIIn:cell];
    if (!empty && !uri) { [binding clear]; return; }
    if (!binding) {
        binding = [SGLibraryFolderCover new];
        binding.cell = cell;
        [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(changed:) name:SGFolderCoverChanged object:nil];
        [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(changed:) name:UIApplicationWillEnterForegroundNotification object:nil];
        objc_setAssociatedObject(cell, &kFolderKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (empty) {
        if (binding.uri) [binding clear];
        return;
    }
    if (binding.host == host && [binding.uri isEqual:uri]) {
        [binding display];
        return;
    }
    [binding clear];
    binding.uri = uri;
    binding.host = host;
    NSUInteger generation = binding.generation;
    __weak SGLibraryFolderCover *weakBinding = binding;
    [SGFolderCovers load:uri done:^(UIImage *image) {
        SGLibraryFolderCover *live = weakBinding;
        if (!live || live.generation != generation) return;
        UIView *owner = live.cell, *target = live.host;
        if (!folderCandidate(owner, target) || artworkIn(owner) != target ||
            [SGFolderCovers knownEmpty] || ![uri isEqual:[SGRLibraryItem folderURIIn:owner]]) {
            [live clear];
            return;
        }
        if (!image) return;
        UIImageView *overlay = [[UIImageView alloc] initWithImage:image];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        overlay.contentMode = UIViewContentModeScaleAspectFill;
        overlay.clipsToBounds = YES;
        live.overlay = overlay;
        if (!live.concealed) live.concealed = NSMapTable.weakToStrongObjectsMapTable;
        [live display];
    }];
}

%hook _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
- (void)prepareForReuse {
    clearFolder((UIView *)self);
    %orig;
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (UIView *)self;
    if (!cell.window) clearFolder(cell);
    else [cell setNeedsLayout];
}
- (void)layoutSubviews {
    UIView *cell = (UIView *)self;
    if (cell.hidden || !cell.window) clearFolder(cell);
    %orig;
    folderArtwork(cell);
}
%end

%group SGFolderAnchors
%hook SGFolderAnchorCell
- (void)prepareForReuse {
    clearFolder((UIView *)self);
    %orig;
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (UIView *)self;
    if (!cell.window) clearFolder(cell);
    else [cell setNeedsLayout];
}
- (void)layoutSubviews {
    UIView *cell = (UIView *)self;
    if (cell.hidden || !cell.window) clearFolder(cell);
    %orig;
    folderArtwork(cell);
}
%end
%end

%ctor {
    %init;
    Class anchor = NSClassFromString(@"_TtC21YourLibrary_CommonKit35YourLibraryAnchorCollectionViewCell");
    if (anchor) %init(SGFolderAnchors, SGFolderAnchorCell = anchor);
}
