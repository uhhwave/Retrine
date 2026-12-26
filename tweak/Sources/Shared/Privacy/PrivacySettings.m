#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Privacy.h"

SGModSection *SGPrivacySection(void) {
    return SGSection(SGL(@"settings.privacy.section.header", @"Privacy"), @[
        SGWithSymbol(SGSwitchRow(SGL(@"settings.privacy.block_telemetry.title", @"Block telemetry"), SGL(@"settings.privacy.block_telemetry.subtitle", @"Spotify's own events still go out, since Recents is built from them"), SGKeyBlockTelemetry), @"antenna.radiowaves.left.and.right.slash"),
        SGAppliesAtOnce(SGWithSymbol(SGSwitchRow(SGL(@"settings.privacy.clean_links.title", @"Clean shared links"), SGL(@"settings.privacy.clean_links.subtitle", @"Takes the tracking (si, utm) off the links you copy or share"), SGKeyCleanLinks), @"link")),
    ]);
}

SGModSection *SGPrivacyCountersSection(dispatch_block_t reset) {
    NSMutableArray<SGModRow *> *counts = [NSMutableArray array];
    for (NSString *label in SGBlockedLabels()) {
        [counts addObject:SGStatRow(label, ^NSString *{
            return @(SGBlockedCount(label)).stringValue;
        })];
    }
    [counts addObject:SGStatRow(SGL(@"settings.privacy.telemetry_total.title", @"Total"), ^NSString *{
        return @(SGBlockedCount(nil)).stringValue;
    })];
    [counts addObject:SGEraseRow(SGL(@"settings.privacy.reset_telemetry.action", @"Reset the telemetry counters"), nil, ^{
        SGAskToErase(SGL(@"settings.privacy.reset_telemetry.confirm", @"Reset the telemetry counters?"), SGL(@"settings.privacy.reset.note", @"They start again from 0."), SGL(@"common.reset", @"Reset"), ^{
            SGResetBlocked();
            reset();
        });
    })];
    return SGSection(SGL(@"settings.privacy.telemetry_stats.header", @"Telemetry blocked so far"), counts);
}
