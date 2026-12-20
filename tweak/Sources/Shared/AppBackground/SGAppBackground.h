#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSNotificationName const SGBackgroundThemeWillChange = @"SGBackgroundThemeWillChange";
static inline const void *SGBackgroundCanvasKey(void) { return sel_registerName("sg_backgroundCanvas"); }
static inline BOOL SGBackgroundLayer(CALayer *layer) {
    return [layer isKindOfClass:objc_lookUpClass("SGAppBackgroundLayer")];
}

extern CGColorRef (*SGBackgroundPaint)(CALayer *layer, CGColorRef color);
CGColorRef SGBackgroundUnderlyingFill(UIView *view);
void SGBackgroundRefreshRoot(UIView *root);

static inline NSString *SGBrowsingPage(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier hasPrefix:@"HomePageView"]) return @"home";
    if ([identifier isEqual:@"BrowsePage.ContentScrollView"] ||
        [identifier hasPrefix:@"SearchUIContainerViewController"] ||
        [identifier isEqual:@"AutocompleteSERPViewController"] ||
        [identifier isEqual:@"FilterSERPViewController"] ||
        [identifier isEqual:@"search.results"]) return @"";
    if ([view isKindOfClass:objc_lookUpClass("_TtC28YourLibrary_YourLibraryXImpl15YourLibraryView")] ||
        [view isKindOfClass:objc_lookUpClass("_TtC22YourLibrary_FolderImpl10FolderView")]) return @"library";
    if ([view isKindOfClass:objc_lookUpClass("_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView")] ||
        [view isKindOfClass:objc_lookUpClass("_TtC32CreativeWorkPlatform_TemplateKit12TemplateView")]) return @"detail";
    UIResponder *owner = view.nextResponder;
    if (![owner isKindOfClass:UIViewController.class]) return nil;
    if ([owner isKindOfClass:objc_lookUpClass("_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController")] ||
        [owner isKindOfClass:objc_lookUpClass("_TtC19Home_FunkisPageImpl20FunkisViewController")]) return @"home";
    if ([owner isKindOfClass:objc_lookUpClass("_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController")] ||
        [owner isKindOfClass:objc_lookUpClass("_TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController")]) return @"detail";
    if ([owner isKindOfClass:objc_lookUpClass("_TtC21Browse_BrowsePageImpl24BrowsePageViewController")]) return @"";
    return nil;
}
