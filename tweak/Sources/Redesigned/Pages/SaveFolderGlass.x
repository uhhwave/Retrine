#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "SavedInSheet.h"

static Class resolveClass(const char *mangled, NSString *demangled) {
    return (mangled ? objc_getClass(mangled) : Nil) ?: (demangled ? NSClassFromString(demangled) : Nil);
}

// The Saved in / Add-to-Playlist sheet (SavedInSheet.h) across both iOS 26+ and < iOS 26.
// Hooks container, main view, table, and table cells with mangled-first lookups so the sheet surface,
// top bar controls, header, playlist rows, New playlist glass tile, Done button, and selection marks
// all run reliably regardless of Swift demangling or layout order.
%ctor {
    if (!SGRedesignedUI()) return;
    BOOL legacy = SGBelowiOS26();
    Class containerVC = resolveClass("_TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController",
                                     @"PlaylistCuration_AddToPlaylistImpl.ATPContainerViewController");
    Class containerView = SGFileprivateViewClass("_TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView",
                                                 UIView.class);
    Class mainView = resolveClass("_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView",
                                  @"PlaylistCuration_AddToPlaylistImpl.ATPMainView");
    Class tableView = resolveClass("_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView",
                                   @"PlaylistCuration_AddToPlaylistImpl.ATPTableView");
    Class cellClass = resolveClass("SPTEncoreTableViewCell", @"SPTEncoreTableViewCell");
    SGLog(@"redesign saved in: hooks containerVC=%d container=%d main=%d table=%d cell=%d legacy=%d",
          containerVC != Nil, containerView != Nil, mainView != Nil, tableView != Nil, cellClass != Nil, legacy);

    SGRPassController(containerVC, ^(UIViewController *c) {
        if (c.viewIfLoaded) SGRSavedInStyleContainer(c.viewIfLoaded);
    });
    SGRPassView(containerView, ^(UIView *v) {
        SGRSavedInStyleContainer(v);
    });
    SGRPassView(mainView, ^(UIView *v) {
        SGRSavedInStyleSheet(v);
    });
    SGRPassView(tableView, ^(UIView *v) {
        if ([v isKindOfClass:UITableView.class]) SGRSavedInStyleList((UITableView *)v);
    });
    SGRPassView(cellClass, ^(UIView *v) {
        if ([v isKindOfClass:UITableViewCell.class]) SGRSavedInStyleCell((UITableViewCell *)v);
    });
}
