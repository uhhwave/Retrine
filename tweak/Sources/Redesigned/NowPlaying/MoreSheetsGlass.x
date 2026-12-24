#import "Core/SGCore.h"
#import <objc/runtime.h>
#import "Redesigned/Kit/SGRSurface.h"
#import "Shared/ContextMenu/SGMenuPageURI.h"

static UIViewController *attributionSheet(UIViewController *artist) {
    UIViewController *owner = artist.parentViewController;
    Class sheet = NSClassFromString(@"NavigationUI_SheetImpl.ContainerViewController");
    while (owner && ![owner isKindOfClass:sheet]) owner = owner.parentViewController;
    return [owner.viewIfLoaded.accessibilityIdentifier isEqual:@"sheet-view"] ? owner : nil;
}

static void attributionBacking(UIView *sheet) {
    if (SGBelowiOS26() && !CGRectIsEmpty(sheet.bounds)) SGRSheetPaneSurface(sheet);
    else sheet.backgroundColor = [UIColor.secondarySystemBackgroundColor resolvedColorWithTraitCollection:
        [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
}

static BOOL attributionPage(UIViewController *page) {
    NSString *uri = [SGRPageURI(page, @"URI") componentsSeparatedByString:@"?"].firstObject;
    return [uri isEqual:@"spotify:artist-attribution"] || [uri hasPrefix:@"spotify:artist-attribution:"];
}

static UIViewController *attributionContent(UIViewController *page) {
    return page.childViewControllers.firstObject.childViewControllers.lastObject;
}

static BOOL attributionSpinner(UIViewController *content) {
    return [content isKindOfClass:NSClassFromString(@"Tome_PageLoaderViewImpl.SpinnerLoadingView")];
}

// Encore's three-dot indicator occupies 144 pt. Its page requests half the
// available height, while an unset height makes the hugging detent full screen.
static const CGFloat kAttributionProgressHeight = 144;

static BOOL attributionSizeReady(UIViewController *page) {
    UIViewController *content = attributionContent(page);
    if (attributionSpinner(content)) return page.preferredContentSize.height == kAttributionProgressHeight;
    if ([content isKindOfClass:NSClassFromString(@"Artist_ArtistAttributionPageImpl.ArtistAttributionBottomSheetViewController")]) {
        // viewWillAppear reports padding alone before the row stack is laid out.
        UIView *rows = SGFirstView(content.viewIfLoaded, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier isEqual:@"Encore.StackView"];
        });
        if (rows && CGRectGetHeight(rows.bounds) == 0) return NO;
    }
    return YES;
}

@interface SGRAttributionDismissal : NSObject
@property(nonatomic, weak) UIViewController *page;
@property(nonatomic) CGSize size;
@property(nonatomic) BOOL deferred;
@property(nonatomic) BOOL restoring;
@end
@implementation SGRAttributionDismissal
@end

static char kAttributionDismissal;

static SGRAttributionDismissal *attributionDismissal(UIViewController *owner) {
    SGRAttributionDismissal *pending = objc_getAssociatedObject(owner, &kAttributionDismissal);
    if (pending) return pending;
    id<UIViewControllerTransitionCoordinator> coordinator = owner.transitionCoordinator;
    if (!owner.isBeingDismissed && !coordinator.initiallyInteractive) return nil;
    if ([coordinator viewControllerForKey:UITransitionContextFromViewControllerKey] != owner) return nil;
    pending = [SGRAttributionDismissal new];
    UIViewController *restingPage = owner.childViewControllers.firstObject;
    CGSize restingSize = restingPage.preferredContentSize;
    if (owner.sheetPresentationController && isfinite(restingSize.height) && restingSize.height > 0 &&
        attributionPage(restingPage) && attributionSizeReady(restingPage)) {
        pending.page = restingPage;
        pending.size = restingSize;
    }
    UIView *card = owner.viewIfLoaded;
    while (card && card.superview != coordinator.containerView) card = card.superview;
    CGPoint center = card.center;
    BOOL registered = [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!card) return;
        // A scaled, inset card can still straddle the bottom after UIKit slides it.
        CGFloat bottom = CGRectGetMaxY(context.containerView.bounds);
        CGRect end = card.frame;
        if (CGRectGetMinY(end) < bottom && CGRectGetMaxY(end) > bottom)
            card.center = CGPointMake(card.center.x, card.center.y + bottom - CGRectGetMinY(end));
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (context.isCancelled) {
            card.center = center;
            UIViewController *page = pending.page;
            if (page.parentViewController == owner && (pending.deferred || !CGSizeEqualToSize(page.preferredContentSize, pending.size))) {
                pending.restoring = YES;
                if (!CGSizeEqualToSize(page.preferredContentSize, pending.size)) page.preferredContentSize = pending.size;
                if (pending.restoring) [owner preferredContentSizeDidChangeForChildContentContainer:page];
            }
        }
        objc_setAssociatedObject(owner, &kAttributionDismissal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }];
    if (!registered) return nil;
    objc_setAssociatedObject(owner, &kAttributionDismissal, pending, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return pending;
}

%group SGRArtistSheet
%hook _TtC22NavigationUI_SheetImpl23ContainerViewController
- (void)viewDidLoad {
    %orig;
    UIViewController *owner = (UIViewController *)self;
    UIViewController *page = owner.childViewControllers.firstObject;
    if (![owner.viewIfLoaded.accessibilityIdentifier isEqual:@"sheet-view"] || !attributionPage(page)) return;
    [UIView performWithoutAnimation:^{
        attributionBacking(owner.viewIfLoaded);
        if (attributionSpinner(attributionContent(page)))
            page.preferredContentSize = CGSizeMake(page.preferredContentSize.width, kAttributionProgressHeight);
    }];
}
- (void)preferredContentSizeDidChangeForChildContentContainer:(id<UIContentContainer>)child {
    UIViewController *owner = (UIViewController *)self;
    UIViewController *page = owner.childViewControllers.firstObject;
    if (child != page || ![owner.viewIfLoaded.accessibilityIdentifier isEqual:@"sheet-view"] || !attributionPage(page)) {
        %orig;
        return;
    }
    SGRAttributionDismissal *pending = objc_getAssociatedObject(owner, &kAttributionDismissal);
    if (pending.restoring) {
        pending.restoring = NO;
        %orig;
        return;
    }
    if (!attributionSizeReady(page)) return;
    UISheetPresentationController *sheet = owner.sheetPresentationController;
    if (!sheet || owner.isBeingPresented) {
        %orig;
        return;
    }
    pending = attributionDismissal(owner);
    if (pending) {
        CGSize size = page.preferredContentSize;
        if (!isfinite(size.height) || size.height <= 0) return;
        pending.page = page;
        pending.size = size;
        pending.deferred = YES;
        return;
    }
    if (owner.isBeingDismissed || owner.transitionCoordinator.isInteractive) {
        %orig;
        return;
    }
    [sheet animateChanges:^{
        %orig;
    }];
}
%end

%hook _TtC32Artist_ArtistAttributionPageImpl42ArtistAttributionBottomSheetViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *artist = (UIViewController *)self;
    UIViewController *owner = attributionSheet(artist);
    UIView *sheet = owner.viewIfLoaded;
    if (!sheet || ![artist.viewIfLoaded isDescendantOfView:sheet]) return;
    [UIView performWithoutAnimation:^{
        attributionBacking(sheet);
        // PageLoader adds its explicit opacity animation under a separate key after didMove.
        [artist.viewIfLoaded.layer removeAnimationForKey:@"fadeIn"];
        if (!owner.isBeingPresented) return;
        for (UIView *view = artist.viewIfLoaded; view && view != sheet; view = view.superview) {
            view.alpha = 1;
            [view.layer removeAnimationForKey:@"opacity"];
        }
    }];
}
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    UIViewController *owner = attributionSheet((UIViewController *)self);
    if (animated && owner) attributionDismissal(owner);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    SEL layout = @selector(viewDidLayoutSubviews);
    Class artist = NSClassFromString(@"Artist_ArtistAttributionPageImpl.ArtistAttributionBottomSheetViewController");
    Class container = NSClassFromString(@"NavigationUI_SheetImpl.ContainerViewController");
    if ([artist isSubclassOfClass:UIViewController.class] && SGWGMethodMatches(class_getInstanceMethod(artist, layout), "v", @[]) &&
        [container isSubclassOfClass:UIViewController.class] && SGWGMethodMatches(class_getInstanceMethod(container, @selector(viewDidLoad)), "v", @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(container, @selector(preferredContentSizeDidChangeForChildContentContainer:)), "v", @[@"@"]) &&
        SGWGMethodMatches(class_getInstanceMethod(artist, @selector(viewWillDisappear:)), "v", @[@"B"])) {
        %init(SGRArtistSheet, _TtC32Artist_ArtistAttributionPageImpl42ArtistAttributionBottomSheetViewController = artist,
            _TtC22NavigationUI_SheetImpl23ContainerViewController = container);
    }
    if (!SGBelowiOS26()) return;
    for (NSString *name in @[@"_TtC30PlaybackControl_SleepTimerImpl21OptionsViewController",
            @"_TtC20Connect_VolumeUXImpl25BottomSheetViewController",
            @"_TtC46MusicPlaybackSpeed_SpeedControlBottomSheetImpl37SpeedControlBottomSheetViewController",
            @"_TtC34NowPlaying_ContextMenuSettingsImpl27AudioSettingsViewController", @"_TtC34NowPlaying_ContextMenuSettingsImpl27VideoSettingsViewController",
            @"_TtC32EpisodeChapters_ChaptersListImpl30ChaptersListViewControllerImpl", @"_TtC37Audiobook_ChaptersBottomSheetPageImpl33ChaptersBottomSheetViewController",
            @"_TtC20Lyrics_SelectionImpl26LyricsPickerViewController", @"_TtC29Lyrics_LanguagePickerPageImpl39TranslationLanguagePickerViewController",
            @"_TtC41Reporting_ReportActionContextMenuItemImpl29ReportSheetPageViewController", @"_TtC26NavigationUI_InfoSheetImpl23InfoSheetViewController",
            @"_TtC33AlignedCuration_FirstSavePageImpl28FirstSaveSheetViewController", @"_TtC39Collection_SnoozeRecommendationPageImpl34SnoozeRecommendationViewController",
            @"_TtC29MarkAsPlayed_MarkAsPlayedImpl26MarkAsPlayedViewController", @"_TtC46PlaylistCollaboration_PlaylistInviteDialogImpl34PlaylistInviteDialogViewController",
            @"_TtC33Betamax_AudioLanguageSelectorImpl35AudioLanguageSelectorViewController", @"_TtC21Betamax_SubtitlesImpl32SubtitlesSelectionViewController",
            @"_TtC24ContextMenu_InternalImpl25ContextMenuViewController", @"Connect_ContextMenuPageImpl.ContextMenuViewController",
            @"SPTSortingFilteringPickerViewController",
            @"PodcastPlaybackSpeed_UIImpl.PlaybackSpeedViewController", @"Transcript_ReadAlongImpl.ReportReadAlongViewController",
            @"Ratings_CommonImpl.RatingsAndReviewsRatePodcastViewController"]) {
        Class cls = NSClassFromString(name);
        if (![cls isSubclassOfClass:UIViewController.class]) continue;
        Method method = class_getInstanceMethod(cls, layout);
        IMP original = method_getImplementation(method);
        IMP dressed = imp_implementationWithBlock(^(UIViewController *controller) {
            ((void (*)(id, SEL))original)(controller, layout);
            SGRSheetSurface(controller);
        });
        class_replaceMethod(cls, layout, dressed, method_getTypeEncoding(method));
    }
}
