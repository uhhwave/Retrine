#import "RadioCatalog.h"

@implementation SGRStation
- (instancetype)initWithID:(NSString *)stationID name:(NSString *)name country:(NSString *)country
                    region:(NSString *)region language:(NSString *)language genre:(SGRRadioFilter)genre
                      mood:(SGRRadioFilter)mood streams:(NSArray<NSURL *> *)streams artwork:(NSURL *)artwork {
    if (!(self = [super init])) return nil;
    _stationID = [stationID copy];
    _name = [name copy];
    _countryCode = [country copy];
    _region = [region copy];
    _languageCode = [language copy];
    _genre = genre;
    _mood = mood;
    _streams = [streams copy];
    _artworkURL = artwork;
    uint32_t seed = 0;
    for (NSUInteger i = 0; i < stationID.length; i++) seed = 31 * seed + [stationID characterAtIndex:i];
    _hue = (seed % 360) / 360.0;
    return self;
}

- (NSString *)symbol {
    switch (_genre) {
        case SGRRadioIndie: return @"bolt.fill";
        case SGRRadioJazz: return @"music.note";
        case SGRRadioLoFi: return @"headphones";
        case SGRRadioRock: return @"guitars.fill";
        case SGRRadioClassical: return @"pianokeys";
        case SGRRadioWorld: return @"globe.americas.fill";
        case SGRRadioHipHop: return @"mic.fill";
        case SGRRadioAmbient: return @"moon.stars.fill";
        case SGRRadioPop: return @"sparkles";
        default: return @"waveform";
    }
}
@end

@implementation SGRRadioQuery {
    NSLocale *_locale;
    NSString *_preferred;
}
- (instancetype)init {
    return [self initWithLocale:NSLocale.currentLocale preferredLanguage:NSLocale.preferredLanguages.firstObject];
}
- (instancetype)initWithLocale:(NSLocale *)locale preferredLanguage:(NSString *)language {
    if (!(self = [super init])) return nil;
    _locale = locale;
    _localCountry = locale.countryCode;
    _preferred = language ? [NSLocale localeWithLocaleIdentifier:language].languageCode : locale.languageCode;
    return self;
}
- (NSArray<SGRStation *> *)matches:(NSArray<SGRStation *> *)stations {
    NSArray<NSMutableArray *> *groups = @[[NSMutableArray array], [NSMutableArray array],
                                          [NSMutableArray array], [NSMutableArray array]];
    NSString *query = [_search stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (SGRStation *s in stations) {
        BOOL nearby = [s.countryCode isEqual:_localCountry], familiar = [s.languageCode isEqual:_preferred];
        if ((_local && !nearby) || (_country && ![s.countryCode isEqual:_country]) ||
            (_region && ![s.region isEqual:_region]) || (_language && ![s.languageCode isEqual:_language]) ||
            (_filter && s.genre != _filter && s.mood != _filter)) continue;
        if (query.length) {
            NSString *text = [@[s.name, s.region, s.countryCode, s.languageCode,
                [_locale localizedStringForCountryCode:s.countryCode] ?: @"",
                [_locale localizedStringForLanguageCode:s.languageCode] ?: @""] componentsJoinedByString:@" "];
            if ([text rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) continue;
        }
        [groups[(nearby ? 0 : 2) + (familiar ? 0 : 1)] addObject:s];
    }
    for (NSUInteger i = 1; i < groups.count; i++) [groups[0] addObjectsFromArray:groups[i]];
    return groups[0];
}
@end

static SGRStation *station(NSString *name, NSString *country, NSString *region, NSString *language,
                           SGRRadioFilter genre, SGRRadioFilter mood, NSString *primary, NSString *alternate) {
    NSURL *url = [NSURL URLWithString:primary];
    return [[SGRStation alloc] initWithID:primary name:name country:country region:region language:language
        genre:genre mood:mood streams:alternate ? @[url, [NSURL URLWithString:alternate]] : @[url] artwork:nil];
}

NSArray<SGRStation *> *SGRStations(SGRRadioFilter filter) {
    static NSArray<SGRStation *> *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        catalog = @[
            station(@"KEXP", @"US", @"Seattle", @"en", SGRRadioIndie, SGRRadioEnergy,
                    @"https://kexp.streamguys1.com/kexp160.aac", @"https://kexp.streamguys1.com/kexp64.aac"),
            station(@"Ambient Modern", @"US", @"Ohio", @"en", SGRRadioAmbient, SGRRadioChill,
                    @"https://radio.stereoscenic.com/mod-h", @"https://radio.stereoscenic.com/mod-s"),
            station(@"WWOZ New Orleans", @"US", @"New Orleans", @"en", SGRRadioJazz, SGRRadioChill,
                    @"https://wwoz-sc.streamguys1.com/wwoz-hi.mp3", @"https://wwoz-sc.streamguys1.com/wwoz-lo.mp3"),
            station(@"laut.fm · Lofi", @"DE", @"Konstanz", @"de", SGRRadioLoFi, SGRRadioFocus, @"https://stream.laut.fm/lofi", nil),
            station(@"Radio Paradise · Rock", @"US", @"California", @"en", SGRRadioRock, SGRRadioEnergy,
                    @"https://stream.radioparadise.com/rock-128", @"https://stream.radioparadise.com/rock-320"),
            station(@"WQXR", @"US", @"New York", @"en", SGRRadioClassical, SGRRadioFocus,
                    @"https://stream.wqxr.org/wqxr", @"https://stream.wqxr.org/wqxr.aac"),
            station(@"laut.fm · House", @"DE", @"Konstanz", @"de", SGRRadioElectronic, SGRRadioEnergy, @"https://stream.laut.fm/house", nil),
            station(@"Radio Paradise · Global", @"US", @"California", @"en", SGRRadioWorld, SGRRadioChill,
                    @"https://stream.radioparadise.com/world-128", @"https://stream.radioparadise.com/world-320"),
            station(@"laut.fm · Hiphop", @"DE", @"Konstanz", @"de", SGRRadioHipHop, SGRRadioEnergy, @"https://stream.laut.fm/hiphop", nil),
            station(@"Ambient Sleeping Pill", @"US", @"Ohio", @"en", SGRRadioAmbient, SGRRadioSleep,
                    @"https://radio.stereoscenic.com/asp-h", @"https://radio.stereoscenic.com/asp-s"),
            station(@"laut.fm · Electropop", @"DE", @"Konstanz", @"de", SGRRadioPop, SGRRadioEnergy, @"https://stream.laut.fm/electropop", nil),
            station(@"Radio Paradise · Mellow", @"US", @"California", @"en", SGRRadioRock, SGRRadioChill,
                    @"https://stream.radioparadise.com/mellow-128", @"https://stream.radioparadise.com/mellow-320"),
            station(@"CBS 표준FM", @"KR", @"서울", @"ko", SGRRadioWorld, SGRRadioFocus,
                    @"https://m-aac.cbs.co.kr/mweb_cbs981/_definst_/cbs981.stream/playlist.m3u8", nil),
            station(@"안동MBC FM4U", @"KR", @"안동", @"ko", SGRRadioPop, SGRRadioEnergy,
                    @"https://live.andongmbc.co.kr/live/fmlive/playlist.m3u8", nil),
            station(@"OBS 라디오", @"KR", @"경기도", @"ko", SGRRadioWorld, SGRRadioChill,
                    @"https://vod3.obs.co.kr:444/live/obsstream1/radio.stream/playlist.m3u8", nil),
            station(@"Retro-Ko Radio", @"JP", @"東京", @"ja", SGRRadioElectronic, SGRRadioEnergy,
                    @"https://radio.retroko.com/listen/retroko/radio.mp3", nil),
            station(@"Japan City Pop", @"JP", @"東京", @"ja", SGRRadioPop, SGRRadioChill,
                    @"https://play.streamafrica.net/japancitypop", nil),
            station(@"CNR 音乐之声", @"CN", @"北京", @"zh", SGRRadioPop, SGRRadioEnergy,
                    @"https://ngcdn001.cnr.cn/live/yyzs/index.m3u8", nil),
            station(@"VOV1", @"VN", @"Hà Nội", @"vi", SGRRadioWorld, SGRRadioFocus,
                    @"https://str.vov.gov.vn/vovlive/vov1vov5Vietnamese.sdp_aac/playlist.m3u8", nil),
            station(@"VOV Giao thông Mê Kông", @"VN", @"Mê Kông", @"vi", SGRRadioWorld, SGRRadioChill,
                    @"https://str.vov.gov.vn/vovlive/vovgtMeKong.sdp_aac/playlist.m3u8", nil),
            station(@"BBC World Service", @"GB", @"London", @"en", SGRRadioWorld, SGRRadioFocus,
                    @"https://stream.live.vc.bbcmedia.co.uk/bbc_world_service", nil),
            station(@"Heart Dance", @"GB", @"London", @"en", SGRRadioElectronic, SGRRadioEnergy,
                    @"https://media-ssl.musicradio.com/HeartDanceMP3", nil),
            station(@"SWR3", @"DE", @"Baden-Baden", @"de", SGRRadioPop, SGRRadioEnergy,
                    @"https://liveradio.swr.de/sw282p3/swr3/play.mp3", nil),
            station(@"FIP", @"FR", @"Paris", @"fr", SGRRadioWorld, SGRRadioChill,
                    @"https://stream.radiofrance.fr/fip/fip.m3u8", nil),
            station(@"Radio Classique", @"FR", @"Paris", @"fr", SGRRadioClassical, SGRRadioFocus,
                    @"https://radioclassique.ice.infomaniak.ch/radioclassique-high.mp3", nil),
            station(@"CBC Radio One", @"CA", @"Toronto", @"en", SGRRadioWorld, SGRRadioFocus,
                    @"https://cbcradiolive.akamaized.net/hls/live/2041036/ES_R1ETR/master.m3u8", nil),
            station(@"ABC Jazz", @"AU", @"Sydney", @"en", SGRRadioJazz, SGRRadioChill,
                    @"https://mediaserviceslive.akamaized.net/hls/live/2038319/abcjazz/index.m3u8", nil),
            station(@"triple j", @"AU", @"New South Wales", @"en", SGRRadioIndie, SGRRadioEnergy,
                    @"https://mediaserviceslive.akamaized.net/hls/live/2038308/triplejnsw/master.m3u8", nil),
            station(@"RNE Radio 3", @"ES", @"Madrid", @"es", SGRRadioIndie, SGRRadioChill,
                    @"https://rtvelivestream.rtve.es/rtvesec/rne/rne_r3_main.m3u8", nil),
            station(@"RAC1 +1", @"ES", @"Catalunya", @"ca", SGRRadioWorld, SGRRadioFocus,
                    @"https://playerservices.streamtheworld.com/api/livestream-redirect/RAC_MES_1.mp3", nil),
            station(@"Virgin Radio", @"IT", @"Milano", @"it", SGRRadioRock, SGRRadioEnergy,
                    @"https://icy.unitedradio.it/Virgin.mp3", nil),
            station(@"RDS", @"IT", @"Roma", @"it", SGRRadioPop, SGRRadioChill,
                    @"https://stream.rds.radio/audio/rds.stream_aac/playlist.m3u8", nil),
            station(@"Radio Nowy Świat", @"PL", @"Warszawa", @"pl", SGRRadioIndie, SGRRadioChill,
                    @"https://stream.nowyswiat.online/mp3", nil),
            station(@"ESKA · Gorąca 20", @"PL", @"Mazowieckie", @"pl", SGRRadioPop, SGRRadioEnergy,
                    @"https://waw.ic.smcdn.pl/6130-1.mp3", nil),
            station(@"ČRo Radiožurnál", @"CZ", @"Praha", @"cs", SGRRadioWorld, SGRRadioFocus,
                    @"https://rozhlas.stream/radiozurnal_aac_128.aac", nil),
            station(@"Rádio Beat", @"CZ", @"Praha", @"cs", SGRRadioRock, SGRRadioEnergy,
                    @"https://icecast2.play.cz/beat128aac", nil),
            station(@"Хіт FM", @"UA", @"Київ", @"uk", SGRRadioPop, SGRRadioChill,
                    @"https://online.hitfm.ua/HitFM_HD", nil),
            station(@"Kiss FM Ukrainian", @"UA", @"Київ", @"uk", SGRRadioElectronic, SGRRadioEnergy,
                    @"https://online.kissfm.ua/KissFM_Ukr", nil),
            station(@"NPO 3FM", @"NL", @"Hilversum", @"nl", SGRRadioIndie, SGRRadioEnergy,
                    @"https://icecast.omroep.nl/3fm-bb-mp3", nil),
            station(@"Band FM", @"BR", @"São Paulo", @"pt", SGRRadioPop, SGRRadioEnergy,
                    @"https://playerservices.streamtheworld.com/api/livestream-redirect/BANDFM_SPAAC", nil),
            station(@"La Ke Buena", @"MX", @"Ciudad de México", @"es", SGRRadioWorld, SGRRadioEnergy,
                    @"https://streaming.servicioswebmx.com/8218/stream", nil),
        ];
    });
    if (filter == SGRRadioAll) return catalog;
    NSMutableArray *matches = [NSMutableArray array];
    for (SGRStation *entry in catalog)
        if (entry.genre == filter || entry.mood == filter) [matches addObject:entry];
    return matches;
}
