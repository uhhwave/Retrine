#import "SGArtistProfileMenu.h"

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    SGArtistProfileInstall((UIViewController *)self);
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGArtistProfileInstall((UIViewController *)self);
}
%end
