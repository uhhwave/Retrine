#import "SGLibraryArtwork.h"
#import "SGFolderCovers.h"
#import <objc/runtime.h>

static char kFolderKey;

static NSString *folderURI(UIView *cell, UIView *host) {
    if (!cell.window || cell.hidden || ![host isDescendantOfView:cell]) return nil;
    if (!gridArtwork(host) && ![itemAround(cell, host).accessibilityIdentifier isEqual:@"Folder.Row.Library"]) return nil;
    return [SGRLibraryItem folderURIIn:cell];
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
    NSString *uri = folderURI(cell, host);
    if (!uri) { [binding clear]; return; }
    if (!binding) {
        binding = [SGLibraryFolderCover new];
        binding.cell = cell;
        binding.concealed = NSMapTable.weakToStrongObjectsMapTable;
        [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(changed:) name:SGFolderCoverChanged object:nil];
        [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(changed:) name:UIApplicationWillEnterForegroundNotification object:nil];
        objc_setAssociatedObject(cell, &kFolderKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
        if (!owner.window || owner.hidden || ![target isDescendantOfView:owner] ||
            artworkIn(owner) != target || ![uri isEqual:folderURI(owner, target)]) {
            [live clear];
            return;
        }
        if (!image) return;
        UIImageView *overlay = [[UIImageView alloc] initWithImage:image];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        overlay.contentMode = UIViewContentModeScaleAspectFill;
        overlay.clipsToBounds = YES;
        live.overlay = overlay;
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
