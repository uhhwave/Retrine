#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "AdBlock.h"
#import "Shared/Privacy/Privacy.h"
#import "Shared/SponsorBlock/SponsorBlock.h"
#import "Shared/Player/PlayerSettings.h"
#import "Shared/Flags/Flags.h"

NSString *SGFakePremiumWarningText(void) {
    return SGL(@"settings.privacy.spoof_premium.warning", @"This is the part of EeveeSpotify that Spotify's takedown went after, and it has not been tested here. It can end in a forced logout or worse for the account. A Premium account gains nothing from it.");
}

// Every switch here forces a flag Spotify ships on to off, so the titles name the blocking: on stops
// the thing, off is Spotify's own value. Hide ads and Hide upsells already force the first two
// sections off, which locks those rows.
static UIViewController *adFlagsPage(void) {
    NSMutableArray<SGModRow *> *upsells = [NSMutableArray array];
    NSString *shuffleKey = @"ios-feature-shuffletoggleupsell.is_enabled_pt2";
    SGFlagCatalog catalog = SGGetFlagCatalog();
    for (NSUInteger i = 0; i < catalog.count; i++) {
        if (strcmp(catalog.entries[i].key, shuffleKey.UTF8String) == 0) {
            [upsells addObject:SGSearchKeywords(SGKillRow(SGL(@"settings.privacy.shuffle_offer", @"Hide the shuffle toggle offer"), shuffleKey),
                SGL(@"settings.privacy.hide_shuffle_upsell.title", @"Hide the shuffle toggle upsell"))];
            break;
        }
    }
    [upsells addObject:SGSearchKeywords(SGKillRow(SGL(@"settings.privacy.video_offer", @"Hide the shuffle offer in the video player"), @"ios-feature-nowplaying-modes.video_first_shuffle_upsell_enabled"),
        SGL(@"settings.privacy.hide_video_shuffle_upsell.title", @"Hide the shuffle upsell in the video player"))];
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.privacy.offer_flags", @"Ad and offer flags") intro:SGRestartNote sections:@[
        SGNotedSection(SGL(@"settings.privacy.ads.header", @"Ads"), @[
            SGKillRow(SGL(@"settings.privacy.block_open_ad.title", @"Block the ad when the app opens"), @"ios-feature-adonappopen.enabled"),
            SGKillRow(SGL(@"settings.privacy.opening_card", @"Block the opening ad’s card"), @"ios-feature-adonappopen.cta_card_enabled"),
        ], SGL(@"settings.privacy.ads.footer", @"Locked while Hide ads is on.")),
        SGNotedSection(SGL(@"settings.privacy.offers", @"Offers"), upsells, SGL(@"settings.privacy.offers.note", @"Locked while Hide Premium offers is on.")),
        SGSection(SGL(@"settings.privacy.interventions.header", @"Reduce interventions"), @[
            SGFlagRow(SGL(@"settings.privacy.reduce_interventions.title", @"Reduce interventions"), @"ios-messaging-reduceinterventions-impl.enabled"),
        ]),
        SGSection(SGL(@"settings.privacy.tooltips.header", @"Tooltips"), @[
            SGKillRow(SGL(@"settings.privacy.hide_smart_shuffle_tip.title", @"Hide the smart shuffle helper"), @"ios-messaging-reduceinterventions-impl.enable_message_smart_shuffle_helper_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_data_saver_tip.title", @"Hide the data saver tip"), @"ios-feature-nowplayingbar.data_saver_tooltip"),
            SGKillRow(SGL(@"settings.privacy.suggestions_offer", @"Hide the player suggestions offer"), @"ios-messaging-reduceinterventions-impl.enable_message_reinvent_free_n_p_v_suggestions_upsell"),
            SGKillRow(SGL(@"settings.privacy.hide_ai_playlist_tip.title", @"Hide the AI playlist creation tip"), @"ios-messaging-reduceinterventions-impl.enable_message_your_library_ai_playlist_creation_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_watch_feed_tip.title", @"Hide the watch feed explorer tip"), @"ios-messaging-reduceinterventions-impl.enable_message_watch_feed_entity_explorer_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_account_switch_tip.title", @"Hide the account switching tip"), @"ios-messaging-reduceinterventions-impl.enable_message_account_switching_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_concert_notif_tip.title", @"Hide the concert notifications tip"), @"ios-messaging-reduceinterventions-impl.enable_message_live_events_concert_notifications_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_live_event_tip.title", @"Hide the live event tip"), @"ios-messaging-reduceinterventions-impl.enable_message_live_events_event_entity_safe_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_venue_tip.title", @"Hide the live event venue tip"), @"ios-messaging-reduceinterventions-impl.enable_message_live_events_event_entity_venuename_header_tooltip"),
            SGKillRow(SGL(@"settings.privacy.hide_puffin_nudge.title", @"Hide the Puffin nudge"), @"ios-messaging-reduceinterventions-impl.enable_message_puffin_nudge_end_optimization"),
        ]),
    ] footer:nil];
}

// The switches first and what they have stopped last, so the counters bury no setting.
// The counters are stored under their English labels (AdBlock.m); only the rows read them translated.
static NSString *counterTitle(NSString *label) {
    NSDictionary<NSString *, NSString *> *titles = @{
        @"Ad services": SGL(@"settings.privacy.counter.ad_services", @"Ad services"),
        @"Upsell services": SGL(@"settings.privacy.counter.offer_services", @"Offer services"),
        @"Popups": SGL(@"settings.privacy.counter.popups", @"Popups"),
        @"Page components": SGL(@"settings.privacy.counter.page_components", @"Page components"),
        @"Feed sections": SGL(@"settings.privacy.counter.feed_sections", @"Feed sections"),
        @"Requests": SGL(@"settings.privacy.counter.requests", @"Requests"),
        @"Config rewrites": SGL(@"settings.privacy.counter.changed", @"Ad settings changed"),
    };
    return titles[label] ?: label;
}

static UIViewController *statisticsPage(void) {
    NSMutableArray<SGModRow *> *counts = [NSMutableArray array];
    for (NSString *label in SGAdBlockLabels()) {
        [counts addObject:SGStatRow(counterTitle(label), ^NSString *{
            NSUInteger checked = SGAdBlockChecked(label);
            return checked == NSNotFound ? @(SGAdBlockCount(label)).stringValue
                : [NSString stringWithFormat:SGL(@"settings.privacy.count.format", @"%lu of %lu"), (unsigned long)SGAdBlockCount(label), (unsigned long)checked];
        })];
    }
    [counts addObject:SGStatRow(SGL(@"settings.privacy.total.title", @"Total"), ^NSString *{
        return @(SGAdBlockCount(nil)).stringValue;
    })];
    __block __weak SGModPage *weakPage;
    [counts addObject:SGEraseRow(SGL(@"settings.privacy.reset_counters.action", @"Reset the counters"), nil, ^{
        SGAskToErase(SGL(@"settings.privacy.reset.confirm", @"Reset the counters?"), SGL(@"settings.privacy.reset.note", @"They start again from 0."), SGL(@"common.reset", @"Reset"), ^{
            SGResetAdBlock();
            [weakPage tick];
        });
    })];
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.privacy.blocked", @"Blocked so far") intro:nil sections:@[
        SGNotedSection(SGL(@"settings.privacy.blocked_stats.header", @"Ads blocked so far"), counts,
                       SGL(@"settings.privacy.blocked_stats.footer", @"\"3 of 214\" is 3 stopped of 214 checked. 0 of 0 means Spotify never asked, so that part does nothing on this version.")),
        SGPrivacyCountersSection(^{ [weakPage tick]; }),
    ] footer:nil];
    weakPage = page;
    return page;
}

UIViewController *SGAdsSettingsPage(void) {
    SGModRow *statistics = SGSearchIdentified(SGPageRow(SGL(@"settings.privacy.blocked", @"Blocked so far"),
        ^UIViewController *{ return statisticsPage(); }), @"page.ads.statistics");
    SGSearchKeywords(statistics, SGL(@"settings.privacy.statistics.title", @"Blocked statistics"));
    statistics.value = ^NSString *{
        return [NSString stringWithFormat:SGL(@"settings.privacy.statistics.summary", @"Ads %@ · Telemetry %@"), @(SGAdBlockCount(nil)), @(SGBlockedCount(nil))];
    };
    SGModRow *fakePremium = SGOptionRow(SGL(@"settings.privacy.spoof_premium.title", @"Spoof Premium"), nil, SGKeyFakePremium);
    fakePremium.warning = SGFakePremiumWarning;

    NSMutableArray<SGModRow *> *ads = [NSMutableArray arrayWithObjects:
        SGWithSymbol(SGOptionRow(SGL(@"settings.privacy.hide_ads.title", @"Hide ads"), nil, SGKeyHideAds), @"speaker.slash"),
        SGSearchKeywords(SGWithSymbol(SGOptionRow(SGL(@"settings.privacy.hide_offers", @"Hide Premium offers"), nil, SGKeyHideUpsells), @"hand.raised"),
                         SGL(@"settings.privacy.hide_upsells.title", @"Hide upsells")), nil];
    [ads addObject:SGSearchKeywords(SGWithSymbol(SGPageRow(SGL(@"settings.privacy.offer_flags", @"Ad and offer flags"), ^UIViewController *{ return adFlagsPage(); }), @"flag"),
                                    SGL(@"settings.privacy.ad_flags.row.title", @"Ad and upsell flags"))];

    return [[SGModPage alloc] initWithTitle:SGL(@"settings.privacy.title", @"Premium, ads & privacy") intro:SGRestartNote sections:@[
        SGNotedSection(SGL(@"settings.privacy.ads_section.header", @"Ads"), ads, SGL(@"settings.privacy.ads.footer_note", @"Audio ads between songs need Spoof Premium.")),
        SGNotedSection(SGL(@"settings.privacy.premium.header", @"Premium"), @[
            SGWithSymbol(fakePremium, @"crown"),
        ], SGL(@"settings.privacy.premium.footer", @"Free accounts only.")),
        SGPrivacySection(),
        SGSection(nil, @[statistics]),
    ] footer:nil];
}

UIViewController *SGPodcastsSettingsPage(void) {
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.trim_silence.section", @"Podcasts") intro:nil sections:@[
        SGSponsorBlockSettingsSection(),
        SGSection(nil, @[SGTrimSilenceRow(), SGTrimSavedRow(), SGEpisodeStepRow()]),
    ] footer:nil];
}
