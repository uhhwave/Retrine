#import "Core/SGCore.h"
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
    UIViewController *content = attributionContent(page);
    if (attributionSpinner(content) && page.preferredContentSize.height != kAttributionProgressHeight) return;
    if ([content isKindOfClass:NSClassFromString(@"Artist_ArtistAttributionPageImpl.ArtistAttributionBottomSheetViewController")]) {
        // viewWillAppear reports padding alone before the row stack is laid out.
        UIView *rows = SGFirstView(content.viewIfLoaded, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier isEqual:@"Encore.StackView"];
        });
        if (rows && CGRectGetHeight(rows.bounds) == 0) return;
    }
    if (owner.sheetPresentationController && !owner.isBeingPresented) {
        [owner.sheetPresentationController animateChanges:^{
            %orig;
        }];
    } else {
        %orig;
    }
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
    id<UIViewControllerTransitionCoordinator> coordinator = owner.transitionCoordinator;
    if (!animated || !owner.isBeingDismissed || [coordinator viewControllerForKey:UITransitionContextFromViewControllerKey] != owner) return;
    UIView *card = owner.viewIfLoaded;
    while (card && card.superview != coordinator.containerView) card = card.superview;
    if (!card) return;
    // The floating card is inset and scaled. Sliding by the content height
    // can leave its top edge inside the transition container.
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        CGFloat bottom = CGRectGetMaxY(context.containerView.bounds);
        CGRect end = card.frame;
        if (CGRectGetMinY(end) < bottom && CGRectGetMaxY(end) > bottom)
            card.center = CGPointMake(card.center.x, card.center.y + bottom - CGRectGetMinY(end));
    } completion:nil];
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
