// The device button and progress line of Spotify's own now playing bar, hidden independently.
//
// Tree (trees/test6.txt): the button row is a UIStackView holding Connect_EntryPointsImpl.ConnectStateView
// (the connected device) and .ConnectButtonView, each wrapped; hiding the wrapper closes the gap.
// The ConnectStateView under the title ("playing on ...") sits in InformationContainer and stays.
#import "Core/SGCore.h"
#import "Shared/Player/SGBarProgress.h"
#import "NowPlayingBar.h"

static BOOL insideClass(UIView *view, NSString *marker) {
    for (UIView *v = view; v; v = v.superview) if ([NSStringFromClass(v.class) containsString:marker]) return YES;
    return NO;
}

static void hideConnectButton(UIView *bar) {
    SGForEachView(bar, ^(UIView *v) {
        NSString *name = NSStringFromClass(v.class);
        if (![name containsString:@"ConnectButtonView"] && ![name containsString:@"ConnectStateView"]) return;
        if (insideClass(v, @"InformationContainer")) return;
        UIView *item = v;
        while (item.superview && ![item.superview isKindOfClass:UIStackView.class]) item = item.superview;
        if (item.superview && !item.hidden) item.hidden = YES;
    });
}

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *bar = ((UIViewController *)self).view;
    static __weak UIView *hiddenLine;
    if (SGBarInSheet(bar)) {
        if ([hiddenLine isDescendantOfView:bar]) SGHideBarLine(&hiddenLine, nil);
        return;
    }
    if (SGHidden(SGHideBarConnect)) hideConnectButton(bar);
    if (SGHidden(SGHideBarProgress)) {
        UIView *line = SGBarDuration(bar) ?: SGFirstView(bar, ^BOOL(UIView *v) {
            if (!SGBarProgressLine(v)) return NO;
            for (UIView *p = v; p != bar; p = p.superview) if (SGBarJamStrip(p)) return NO;
            return YES;
        });
        SGHideBarLine(&hiddenLine, line);
    } else if (hiddenLine) SGHideBarLine(&hiddenLine, nil);
}
%end

%group ListeningBanner
%hook SGNativeTooltip
- (void)layoutSubviews {
    %orig;
    SGApplyListeningBanner((UIView *)self, SGListeningBannerFormats());
}
%end
%end

%ctor {
    if (!SGNativeUI()) return;
    Class tooltip = NSClassFromString(@"Messaging_TooltipPresenterImpl.TooltipContainerView");
    if (tooltip) {
        %init(ListeningBanner, SGNativeTooltip = tooltip);
    }
    if (!SGHidden(SGHideBarConnect) && !SGHidden(SGHideBarProgress)) return;
    %init;
    SGRequireClasses(@[@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController"]);
}
