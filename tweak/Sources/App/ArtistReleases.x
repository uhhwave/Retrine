#import "Core/SGViewTree.h"
#import "Redesigned/Artist/ArtistReleasesPass.h"
#import "Redesigned/Kit/SGRPass.h"

static Class releasesPage;
static NSString *const listID = @"Releases.Page.CollectionView";

static UIViewController *releasesOwner(UIView *view) {
    UIResponder *owner = view.nextResponder;
    while (owner && ![owner isKindOfClass:releasesPage]) owner = owner.nextResponder;
    return (UIViewController *)owner;
}

// A diffable update can lay out only the collection, not its controller.
static void snapshotChanged(UICollectionView *list) {
    if ([list.accessibilityIdentifier isEqual:listID]) [SGRArtistDiscography snapshotChanged:releasesOwner(list)];
}

%hook UICollectionView
- (void)reloadData {
    %orig;
    snapshotChanged((UICollectionView *)self);
}
- (void)performBatchUpdates:(dispatch_block_t)updates completion:(void (^)(BOOL))completion {
    UICollectionView *list = (id)self;
    // The preview (track six + More) and the expanded tracks + Less replace one another.
    // Cross-fading both sets at fixed positions while the releases slide through them overlaps them.
    if (SGRArtistHasPopularToggle(list)) {
        [UIView performWithoutAnimation:^{
            %orig(updates, completion);
        }];
        return;
    }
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
- (void)adjustedContentInsetDidChange {
    %orig;
    UICollectionView *list = (id)self;
    if ([list.accessibilityIdentifier isEqual:listID]) [SGRArtistDiscography insetsChanged:list controller:releasesOwner(list)];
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
        if (strip && chip.window) [SGRArtistDiscography chipsChanged:strip controller:releasesOwner(strip)];
    });
    SGRPassController(releasesPage, ^(UIViewController *page) {
        static char listKey;
        UICollectionView *list = (id)SGFindRemembered(page.viewIfLoaded, &listKey, ^BOOL(UIView *view) {
            return [view isKindOfClass:UICollectionView.class] && [view.accessibilityIdentifier isEqual:listID];
        });
        [SGRArtistDiscography layoutReleases:list controller:page];
    });
}
