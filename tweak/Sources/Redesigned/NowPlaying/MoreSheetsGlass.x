#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Shared/WireGuard/SGWGABI.h"

static UIViewController *attributionSheet(UIViewController *artist) {
    UIViewController *owner = artist.parentViewController;
    Class sheet = NSClassFromString(@"NavigationUI_SheetImpl.ContainerViewController");
    while (owner && ![owner isKindOfClass:sheet]) owner = owner.parentViewController;
    return [owner.viewIfLoaded.accessibilityIdentifier isEqual:@"sheet-view"] ? owner : nil;
}

%group SGRArtistSheet
%hook _TtC32Artist_ArtistAttributionPageImpl42ArtistAttributionBottomSheetViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *artist = (UIViewController *)self;
    UIViewController *owner = attributionSheet(artist);
    UIView *sheet = owner.viewIfLoaded;
    if (!sheet || ![artist.viewIfLoaded isDescendantOfView:sheet]) return;
    [UIView performWithoutAnimation:^{
        if (SGBelowiOS26()) SGRSheetSurface(artist);
        else {
            // The template fades inside the already moving sheet. Keep the
            // backing on the sheet with the grabber, outside the loading page.
            sheet.backgroundColor = [UIColor.secondarySystemBackgroundColor resolvedColorWithTraitCollection:
                [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
        }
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
    if ([artist isSubclassOfClass:UIViewController.class] && SGWGMethodMatches(class_getInstanceMethod(artist, layout), "v", @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(artist, @selector(viewWillDisappear:)), "v", @[@"B"])) {
        %init(SGRArtistSheet, _TtC32Artist_ArtistAttributionPageImpl42ArtistAttributionBottomSheetViewController = artist);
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
