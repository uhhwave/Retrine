#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LocalFiles/LocalLyrics.h"
#import "Settings/SGSourcesPage.h"
#import "Settings/SGModPage.h"
#import "LyricsHosts.h"

// What the switches were called while Musixmatch was the only source; read once, to carry an
// existing install's settings over to the order.
static NSString *const kLegacyMusixmatch = @"spotifyglass.musixmatchLyrics";
static NSString *const kLegacyAllTracks = @"spotifyglass.musixmatchAllTracks";
static NSString *const kLegacyNetEase = @"spotifyglass.neteaseWordTiming";

#pragma mark - which sources there are, and in what order

NSArray<SGLyricsProvider *> *SGLyricsAllProviders(void) {
    static NSArray<SGLyricsProvider *> *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLyricsProvider *(^make)(NSString *, NSString *, NSString *, SGLyricsAsk) =
        ^(NSString *key, NSString *name, NSString *detail, SGLyricsAsk ask) {
            SGLyricsProvider *provider = [SGLyricsProvider new];
            provider.key = key;
            provider.name = name;
            provider.detail = detail;
            // A source that matches by Spotify's own track id has everything it needs from the
            // start; the rest wait for the player to name the track before they can search.
            provider.needsName = ![key isEqual:@"musixmatch"] && ![key isEqual:@"amll"] && ![key isEqual:SGSpicyLyricsKey];
            provider.untimed = [key isEqualToString:@"genius"];
            provider.lineTimingOnly = [key isEqual:@"bugs"] || [key isEqual:@"genie"] || [key isEqual:@"alsong"];
            provider.parallelWords = !provider.untimed && !provider.lineTimingOnly && ![key isEqual:SGImportedLRCKey]
                && ![key isEqual:@"lrclib"] && ![key isEqual:@"musixmatch"];
            provider.ask = ask;
            return provider;
        };
        all = @[
            make(SGImportedLRCKey, SGL(@"settings.lyricssources.importedlrc.title", @"Imported lyrics"), SGL(@"settings.lyricssources.importedlrc.subtitle", @"Your own LRC, TTML or text files"), SGImportedLRCAsk),
            make(@"binilyrics", @"BiniLyrics", SGL(@"settings.lyricssources.binilyrics.subtitle", @"Apple Music timing, by word or line"), SGBiniLyricsAsk),
            make(@"amll", @"AMLL", SGL(@"settings.lyricssources.amll.subtitle", @"Community word timing, limited catalog"), SGAMLLAsk),
            make(@"open-lyrics", @"Open Lyrics", SGL(@"settings.lyricssources.openlyrics.subtitle", @"Word and line timing, including Apple Music"), SGOpenLyricsAsk),
            make(@"lyricsplus", @"LyricsPlus", SGL(@"settings.lyricssources.lyricsplus.subtitle", @"Word and line timing, multiple catalogs"), SGLyricsPlusAsk),
            make(@"musixmatch", @"Musixmatch", SGL(@"settings.lyricssources.musixmatch.subtitle", @"Spotify's licensed catalog"), SGMusixmatchAsk),
            make(@"unison", @"Unison", SGL(@"settings.lyricssources.unison.subtitle", @"Hand-timed, few tracks"), SGUnisonAsk),
            make(@"netease", @"NetEase", SGL(@"settings.lyricssources.netease.subtitle", @"Word timing, censored"), SGNetEaseAsk),
            make(@"lrclib", @"LRCLIB", SGL(@"settings.lyricssources.lrclib.subtitle", @"Mostly line timing, some word timing or untimed"), SGLrcLibAsk),
            make(@"bugs", @"Bugs", SGL(@"settings.lyricssources.bugs.subtitle", @"Line timing, Korean catalog"), SGBugsAsk),
            make(@"genie", @"Genie", SGL(@"settings.lyricssources.genie.subtitle", @"Line timing, Korean catalog"), SGGenieAsk),
            make(@"alsong", @"ALSong", SGL(@"settings.lyricssources.alsong.subtitle", @"Line timing, may include pronunciation and Korean translation"), SGAlsongAsk),
            make(@"petitlyrics", @"PetitLyrics", SGL(@"settings.lyricssources.petitlyrics.subtitle", @"Word, line or no timing, Japanese catalog"), SGPetitLyricsAsk),
            make(SGSpicyLyricsKey, @"Spicy Lyrics", SGL(@"settings.lyricssources.spicylyrics.subtitle", @"Word, line or no timing, your own key"), SGSpicyLyricsAsk),
            make(@"qqmusic", @"QQ Music", SGL(@"settings.lyricssources.qqmusic.subtitle", @"Line timing, Chinese catalog"), SGQQMusicAsk),
            make(@"kugou", @"KuGou", SGL(@"settings.lyricssources.kugou.subtitle", @"Word timing, Chinese catalog"), SGKuGouAsk),
            make(@"deezer", @"Deezer", SGL(@"settings.lyricssources.deezer.subtitle", @"Word and line timing, your own ARL"), SGDeezerAsk),
            make(@"genius", @"Genius", SGL(@"settings.lyricssources.genius.subtitle", @"Untimed, when no other has lyrics"), SGGeniusAsk),
        ];
    });
    return all;
}

SGLyricsProvider *SGLyricsProviderFor(NSString *key) {
    for (SGLyricsProvider *provider in SGLyricsAllProviders()) {
        if ([provider.key isEqualToString:key]) return provider;
    }
    return nil;
}

// An install from before the order existed keeps what it had: the sources it was using, in the only
// order there was. Nothing is switched on for it that it had not already asked for.
static NSArray<NSString *> *fromLegacyKeys(void) {
    if (!SGFlag(kLegacyMusixmatch, NO)) return @[];
    NSMutableArray<NSString *> *order = [NSMutableArray arrayWithObject:@"musixmatch"];
    if (SGFlag(kLegacyNetEase, NO)) [order addObject:@"netease"];
    return order;
}

static NSArray<NSString *> *defaultOrder(void) {
    NSMutableArray *order = [@[SGImportedLRCKey, @"binilyrics", @"amll", @"open-lyrics", @"lyricsplus", @"musixmatch"] mutableCopy];
    if (SGSpicyLyricsKeySet()) [order addObject:SGSpicyLyricsKey];
    if (SGDeezerARLSet()) [order addObject:@"deezer"];
    [order addObject:@"lrclib"];
    NSString *language = [NSLocale componentsFromLocaleIdentifier:NSLocale.preferredLanguages.firstObject ?: @""][NSLocaleLanguageCode];
    if ([language isEqual:@"ko"]) return [order arrayByAddingObject:@"genie"];
    if ([language isEqual:@"ja"]) return [order arrayByAddingObject:@"petitlyrics"];
    if ([language isEqual:@"zh"]) return [order arrayByAddingObject:@"kugou"];
    return order;
}

static void rememberCatalog(NSUserDefaults *defaults) {
    NSArray *known = [defaults arrayForKey:SGKeyLyricsKnownProviders];
    NSMutableOrderedSet *seen = [NSMutableOrderedSet orderedSetWithArray:known ?: @[]];
    for (SGLyricsProvider *provider in SGLyricsAllProviders()) [seen addObject:provider.key];
    if (seen.count != known.count) [defaults setObject:seen.array forKey:SGKeyLyricsKnownProviders];
}

NSArray<NSString *> *SGLyricsOrder(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *stored = [defaults arrayForKey:SGKeyLyricsProviders];
    if (stored) rememberCatalog(defaults);
    // Stock mode leaves sources off until the user saves an order.
    if (!stored && SGHidden(SGKeyStock)) return @[];
    NSArray *legacy = fromLegacyKeys();
    NSArray *keys = [stored isKindOfClass:NSArray.class] ? stored : legacy.count ? legacy : defaultOrder();
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (id key in keys) {
        if ([key isKindOfClass:NSString.class] && SGLyricsProviderFor(key) && ![order containsObject:key]) [order addObject:key];
    }
    return order;
}

void SGLyricsSetOrder(NSArray<NSString *> *keys) {
    if (NSThread.isMainThread) SGRestartWillChange(SGKeyLyricsProviders, ^id { return @(SGLyricsOrder().count > 0); });
    [NSUserDefaults.standardUserDefaults setObject:keys ?: @[] forKey:SGKeyLyricsProviders];
    rememberCatalog(NSUserDefaults.standardUserDefaults);
    if (NSThread.isMainThread) SGLyricsRevokeChangedRefreshes();
}

NSArray *SGLyricsSelection(void) {
    return @[SGLyricsOrder(), @((BOOL)(SGInt(SGKeyLyricsAskMode, 1) != 0 || SGFlag(SGKeyLyricsPreferWordTiming, NO))),
             @(SGSpicyLyricsKeySet()), @(SGDeezerARLSet()), @(SGLyricsJoinsPair())];
}

// With EeveeSpotify injected, its own lyrics answer Spotify's requests and the mod's stand aside: two
// tweaks holding and answering the same request froze Spotify after launch.
BOOL SGLyricsEnabled(void) {
    return SGLyricsOrder().count > 0 && !SGLyricsStandAsideForEevee();
}

#pragma mark - the language of translations

NSArray<NSString *> *SGLyricsTranslationLanguages(void) {
    return @[@"", @"ar", @"zh-Hans", @"zh-Hant", @"cs", @"da", @"nl", @"en", @"fi", @"fr", @"de", @"el", @"he",
             @"hi", @"hu", @"id", @"it", @"ja", @"ko", @"nb", @"pl", @"pt", @"ro", @"ru", @"sk", @"es", @"sv",
             @"th", @"tr", @"uk", @"vi"];
}

NSArray<NSString *> *SGLyricsTranslationLanguageNames(void) {
    NSLocale *english = [NSLocale localeWithLocaleIdentifier:@"en"];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *tag in SGLyricsTranslationLanguages()) {
        [names addObject:tag.length ? [english localizedStringForLocaleIdentifier:tag] ?: tag : SGL(@"settings.lyricssources.translationlanguage.choice.any", @"Any · iPhone's language")];
    }
    return names;
}

NSString *SGLyricsTranslationLanguage(void) {
    NSArray<NSString *> *tags = SGLyricsTranslationLanguages();
    NSInteger index = SGInt(SGKeyLyricsTranslationLanguage, 0);
    return index > 0 && index < (NSInteger)tags.count ? tags[(NSUInteger)index] : nil;
}

// Once, at launch: the keys Musixmatch owned alone become an order, so the Lyrics page opens on what
// the install was already doing rather than on nothing.
void SGLyricsMigrateLegacyKeys(void) {
    SGMigrateKey(SGKeyLyricsTypeFirst, SGKeyLyricsAskMode);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults objectForKey:SGKeyLyricsProviders]) return;
    NSArray<NSString *> *order = fromLegacyKeys();
    if (!order.count) return;
    SGLyricsSetOrder(order);
    SGSetEnabled(SGKeyLyricsAllTracks, SGFlag(kLegacyAllTracks, NO));
    SGLog(@"lyrics: carried the Musixmatch switches over as %@", [order componentsJoinedByString:@", "]);
}

static NSString *hostStatus(NSString *key) {
    NSMutableArray *states = [NSMutableArray array];
    for (NSString *host in SGLyricsHostsForProvider(key)) {
        NSString *label;
        switch (SGLyricsHostHealth(host)) {
            case SGLyricsHostHealthy: continue;
            case SGLyricsHostDegraded: label = SGL(@"settings.lyricssources.health.degraded", @"Slow or unstable"); break;
            case SGLyricsHostCooling: label = SGL(@"settings.lyricssources.health.cooling", @"Cooling down"); break;
            case SGLyricsHostDisabled: label = SGL(@"settings.lyricssources.health.disabled", @"Temporarily disabled"); break;
        }
        [states addObject:[NSString stringWithFormat:@"%@ · %@", label, host]];
    }
    return [states componentsJoinedByString:@"\n"];
}

UIViewController *SGLyricsSourcesPage(void) {
    NSMutableArray<SGSource *> *all = [NSMutableArray array];
    for (SGLyricsProvider *provider in SGLyricsAllProviders()) {
        // The page is made on every open, so a key refused since the last one says so here.
        NSString *detail = [provider.key isEqualToString:SGSpicyLyricsKey] ? SGSpicyLyricsStatus() ?: provider.detail : provider.detail;
        if ([provider.key isEqualToString:@"musixmatch"] && SGMusixmatchQuiet()) detail = SGL(@"settings.lyricssources.offers.unanswered", @"Not answering right now");
        SGSource *source = [SGSource sourceWithKey:provider.key name:provider.name detail:detail];
        source.status = ^{ return hostStatus(provider.key); };
        [all addObject:source];
    }
    dispatch_block_t resetServers = ^{
        SGLyricsResetHostRateLimits();
        SGSpicyLyricsResetCooldown();
    };
    SGModRow *retry = SGActionRow(SGL(@"settings.lyricssources.health.retry", @"Re-enable servers and clear cooldowns"), nil, resetServers);
    retry.symbol = @"arrow.clockwise";
    SGModRow *reset = SGActionRow(SGL(@"settings.lyricssources.reset", @"Reset to default"),
        SGL(@"settings.lyricssources.reset.subtitle", @"Restore the recommended sources and order, and clear server cooldowns."), ^{
            resetServers();
            SGLyricsSetOrder(defaultOrder());
        });
    reset.symbol = @"arrow.counterclockwise";
    return SGSourcesPageMake(SGL(@"settings.lyricssources.title", @"Lyrics sources"), SGL(@"settings.lyricssources.intro", @"Drag to set source priority. Choose how sources are asked in Request mode & lyric types. In All at once mode, the first word-timed answer wins regardless of order. Deezer uses your own login cookie when you add it."),
                             all, ^NSArray<NSString *> * { return SGLyricsOrder(); }, ^(NSArray<NSString *> *keys) { SGLyricsSetOrder(keys); }, @[retry, reset]);
}

SGLyricsTypes SGLyricsSourceTypes(NSString *key) {
    if (!key.length || [key isEqualToString:SGImportedLRCKey]) return SGLyricsTypesAny;
    id stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLyricsSourceTypes][key];
    if (![stored isKindOfClass:NSNumber.class]) return SGLyricsTypesAny;
    NSInteger value = [stored integerValue];
    return value >= SGLyricsTypesAny && value <= SGLyricsTypesWords ? value : SGLyricsTypesAny;
}

void SGLyricsSetSourceTypes(NSString *key, SGLyricsTypes types) {
    if (!key.length || [key isEqualToString:SGImportedLRCKey] || types < SGLyricsTypesAny || types > SGLyricsTypesWords) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *stored = [[defaults dictionaryForKey:SGKeyLyricsSourceTypes] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (types == SGLyricsTypesAny) [stored removeObjectForKey:key];
    else stored[key] = @(types);
    [defaults setObject:stored forKey:SGKeyLyricsSourceTypes];
}
