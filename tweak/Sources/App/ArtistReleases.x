#import "Core/SGViewTree.h"
#import "Redesigned/Artist/ArtistDiscography.h"
#import "Redesigned/Kit/SGRPass.h"
#import <objc/runtime.h>

static Class releasesPage;
static NSString *const listID = @"Releases.Page.CollectionView";

static UIViewController *releasesOwner(UIView *view) {
    UIResponder *owner = view.nextResponder;
    while (owner && ![owner isKindOfClass:releasesPage]) owner = owner.nextResponder;
    return (UIViewController *)owner;
}

// A diffable update can lay out only the collection, not its controller.
static void snapshotChanged(UICollectionView *list) {
    if ([list.accessibilityIdentifier isEqual:listID]) [releasesOwner(list).viewIfLoaded setNeedsLayout];
}

%hook UICollectionView
- (void)reloadData {
    %orig;
    snapshotChanged((UICollectionView *)self);
}
- (void)performBatchUpdates:(dispatch_block_t)updates completion:(void (^)(BOOL))completion {
    UICollectionView *list = (id)self;
    if (![list.accessibilityIdentifier isEqual:listID]) {
        %orig;
        return;
    }
    // Hidden collections can complete an update without a layout preparation.
    %orig(updates, ^(BOOL finished) {
        if (completion) completion(finished);
        snapshotChanged(list);
    });
}
%end

%hook UICollectionViewLayout
- (void)prepareForCollectionViewUpdates:(NSArray<UICollectionViewUpdateItem *> *)updates {
    %orig;
    snapshotChanged(((UICollectionViewLayout *)self).collectionView);
}
%end

// Show all is a separate destination shared by both looks, not a Music page hook.
%ctor {
    releasesPage = NSClassFromString(@"CreatorPages_ReleasesPageImpl.ReleasesViewController");
    if (!releasesPage) return;
    %init;
    SGRPassView(NSClassFromString(SGRReleaseChipClass), ^(UIView *chip) {
        UIView *strip = chip.superview;
        while (strip && ![strip.accessibilityIdentifier isEqual:SGRReleaseChipsID]) strip = strip.superview;
        UIViewController *page = releasesOwner(strip);
        if (!page) return;
        static char key;
        NSNumber *selection = SGRArtistReleaseFilter(strip);
        NSNumber *previous = objc_getAssociatedObject(page, &key);
        if (selection == previous || [selection isEqual:previous]) return;
        objc_setAssociatedObject(page, &key, selection, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [page.viewIfLoaded setNeedsLayout];
    });
    SGRPassController(releasesPage, ^(UIViewController *page) {
        static char listKey;
        UICollectionView *list = (id)SGFindRemembered(page.viewIfLoaded, &listKey, ^BOOL(UIView *view) {
            return [view isKindOfClass:UICollectionView.class] && [view.accessibilityIdentifier isEqual:listID];
        });
        [SGRArtistDiscography layoutReleases:list controller:page];
    });
}
