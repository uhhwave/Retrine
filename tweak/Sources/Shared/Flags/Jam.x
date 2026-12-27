#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Shared/Flags/Flags.h"
#import "Shared/WireGuard/SGWGABI.h"

static BOOL disabled;

BOOL SGJamDisabledAtLaunch(void) {
    return disabled;
}

static BOOL jamEntryFlag(NSString *key) {
    static NSSet *flags;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        flags = [NSSet setWithArray:@[
            @"ios-sociallistening-configuration-impl.free_user_enabled_to_host_in_person_jam",
            @"ios-sociallistening-configuration-impl.premium_gated_start_jam_buttons_enabled",
            @"ios-sociallistening-configuration-impl.social_radar_enabled",
            @"ios-sociallistening-joingroupsession-impl.is_nearby_jam_invite_deeplink_enabled",
            @"ios-feature-sociallisteningconnectentitylogic.nearby_session_invitation_enabled",
            @"ios-feature-sociallisteninginvitationflow.enable_social_radar_onboarding",
            @"ios-jam-devicepickerintegration-impl.show_social_radar_status_indicator",
            @"ios-jam-remote-notifications.is_remote_notifications_enabled",
            @"ios-jam-remote-notifications.is_resolve_and_notify_enabled",
            @"ios-jam-listeningactivityintegration.enable_messaging_header",
            @"ios-jam-listeningactivityintegration.enable_messaging_header_jam_label",
            @"ios-jam-listeningactivityintegration.enable_listen_along_join_sheet",
            @"ios-jam-listeningactivityintegration.enable_nearby_aware_join_sheet",
            @"ios-jam-queueintegrationimpl.enable_listen_along_queue_header",
            @"ios-referrals-jamqueueentrypointimpl.referrals_jam_queue_enabled",
            @"ios-feature-nowplaying.jam_queue_button_enabled",
            @"ios-feature-nowplaying.social_npv_listening_along_enabled",
            @"ios-feature-nowplayingbar.social_npb_listening_along_enabled",
            @"ios-system-smartshuffle.jam_education_snackbar_enabled",
            @"ios-feature-carplayv2.npv_jam_queue_enabled",
            @"ios-carplay-queue-page-impl.jam_listen_along_enabled",
            @"ios-carplay-now-playing-impl.jam_participant_count_enabled",
        ]];
    });
    return [flags containsObject:key];
}

// 9.2.10 JamCapabilitiesProvider maps a missing attribute to no host, join or upsell
// capabilities. Read after UCS resolution so cached accounts and Spoof Premium agree.
%hook SPTCoreProductState
- (NSString *)stringForKey:(NSString *)key {
    if ([key isEqualToString:@"jam-social-session"]) return nil;
    return %orig;
}
%end

%ctor {
    disabled = SGHidden(SGKeyHideJam);
    SGRegisterFlagForcer(YES, ^id(NSString *key) {
        return disabled && jamEntryFlag(key) ? @NO : nil;
    }, ^id(NSString *key) {
        return jamEntryFlag(key) && SGHidden(SGKeyHideJam) ? @NO : nil;
    });
    if (!disabled) return;
    Class state = NSClassFromString(@"SPTCoreProductState");
    if (!SGWGMethodMatches(class_getInstanceMethod(state, @selector(stringForKey:)), "@", @[@"@"])) {
        SGLog(@"jam: product state string API unavailable");
        return;
    }
    %init;
}
