#import "Core/SGCore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumQueue/AlbumPage.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/Player/SGAlbumPlaces.h"

static char kOfferedKey;
static NSString *continueTitle(void) { return SGL(@"playback.resume.continue_album", @"Continue this album"); }

@interface SGAlbumContinueOffer : NSObject <SGPlayerStateObserver>
@property (nonatomic, copy) NSString *album;
@end
@implementation SGAlbumContinueOffer
- (void)withdraw {
    if (!_album) return;
    _album = nil;
    [SGAlbumQueueNotice hideTitled:continueTitle()];
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if ([SGURIString(state.contextURI) isEqual:_album]) [self withdraw];
}
@end
static SGAlbumContinueOffer *sOffer;

%hook _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView
- (void)didMoveToWindow {
    %orig;
    UIView *page = (UIView *)self;
    if (!page.window) {
        if ([objc_getAssociatedObject(page, &kOfferedKey) isEqual:sOffer.album]) [sOffer withdraw];
        return;
    }
    if (objc_getAssociatedObject(page, &kOfferedKey)) return;
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *page = weakPage;
        if (!page.window || objc_getAssociatedObject(page, &kOfferedKey) || SGOffersGoBack() || SGAlbumQueueNotice.showsWork) return;
        SGPlace *place = SGAlbumPlace(SGAlbumPageURI(page));
        if (!place) return;
        objc_setAssociatedObject(page, &kOfferedKey, place.context, OBJC_ASSOCIATION_COPY_NONATOMIC);
        sOffer.album = place.context;
        NSString *title = continueTitle();
        [SGAlbumQueueNotice offerIn:page.window title:title detail:SGPlaceLine(place)
            label:[NSString stringWithFormat:@"%@, %@", title, SGPlaceSpoken(place)] symbol:@"play.circle" action:^{
                if ([place.context isEqual:sOffer.album]) SGContinueAlbum(place);
            }];
    });
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
    sOffer = [SGAlbumContinueOffer new];
    SGAddPlayerStateObserver(sOffer);
    [NSNotificationCenter.defaultCenter addObserver:sOffer selector:@selector(withdraw) name:SGAccountDidChange object:nil];
    SGRequireClasses(@[@"_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView"]);
}
