#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRPageTitle.h"

%ctor {
    if (!SGRedesignedUI()) return;
    SGRPassView(NSClassFromString(@"Profile_CommonImpl.ProfileView"), ^(UIView *page) {
        SGRDisableLargeTitle(SGRNavigationPage(page).navigationItem);
        if (!SGBelowiOS26()) return;
        static char headerKey, moreKey, trailingKey, pinnedKey, backKey;
        UIView *header = SGRFindByIdentifier(page, @"Components.UI.ProfileHeader", &headerKey);
        if (!page.window || !header) return;
        UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &moreKey);
        UIView *trailing = SGRFindByIdentifier(header, @"Components.UI.NavigationBarContextMenuButton", &trailingKey);
        if (SGRPinnedMore(page, &pinnedKey, more ?: trailing)) {
            SGRBlankView(more);
            SGRBlankView(trailing);
        }
        SGRGlassBackButton(SGRFindByIdentifier(header, @"Components.Header.UI.BackButton", &backKey));
        SGRGlassIdentifiedControls(header, @[@"Components.UI.ShareButton"]);
    });
}
