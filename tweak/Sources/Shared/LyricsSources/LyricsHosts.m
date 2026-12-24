#import "LyricsHosts.h"
static NSString *const kBiniFileHost = @"lrc.red";
static NSString *const kLyricsRequestOrigin = @"Retrine.Lyrics.RequestOrigin";
// ALSong (Alsong.m) serves its SOAP catalog over plain HTTP only. This one host, on port 80, is the
// only plain HTTP a lyrics request may use; the app's ATS exception names the same host alone.
static NSString *const kAlsongHost = @"lyrics.alsong.co.kr";

BOOL SGLyricsProviderURLAllowed(NSURL *url) {
    NSString *scheme = url.scheme.lowercaseString, *host = url.host.lowercaseString;
    if (!host || url.user || url.password) return NO;
    if ([scheme isEqualToString:@"http"])
        return [host isEqualToString:kAlsongHost] && (!url.port || url.port.integerValue == 80);
    return [scheme isEqualToString:@"https"] && (!url.port || url.port.integerValue == 443) &&
        [SGLyricsProviderHosts() containsObject:host];
}
void SGLyricsMarkRequest(NSMutableURLRequest *request) {
    [NSURLProtocol removePropertyForKey:kLyricsRequestOrigin inRequest:request];
    if (SGLyricsProviderURLAllowed(request.URL))
        [NSURLProtocol setProperty:request.URL.absoluteString forKey:kLyricsRequestOrigin inRequest:request];
}
BOOL SGLyricsRequestIsMarked(NSURLRequest *request) {
    return SGLyricsProviderURLAllowed(request.URL) &&
        [[NSURLProtocol propertyForKey:kLyricsRequestOrigin inRequest:request] isEqual:request.URL.absoluteString];
}
BOOL SGLyricsBiniFileURLAllowed(NSURL *url) {
    return SGLyricsProviderURLAllowed(url) && [url.host.lowercaseString isEqualToString:kBiniFileHost];
}

NSSet<NSString *> *SGLyricsBlockedProviderHosts(void) {
    // Genius.m and SGGeniusSearchURL: search and song embeds share this host.
    static NSSet *hosts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ hosts = [NSSet setWithObject:@"genius.com"]; });
    return hosts;
}

NSArray<NSString *> *SGLyricsPlusHosts(void) {
    return @[@"lyricsplus.binimum.org", @"lyricsplus.prjktla.my.id", @"lyrics.geeked.wtf"];
}

static NSDictionary<NSString *, NSArray<NSString *> *> *providerHosts(void) {
    static NSDictionary *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        catalog = @{
            @"binilyrics": @[kBiniFileHost, @"lyrics-api.binimum.org"],
            @"amll": @[@"api.amll.dev"],
            @"lyricsplus": SGLyricsPlusHosts(),
            @"bugs": @[@"music.bugs.co.kr", @"m.bugs.co.kr"],
            @"alsong": @[kAlsongHost, @"itunes.apple.com"],
            @"deezer": @[@"auth.deezer.com", @"pipe.deezer.com", @"api.deezer.com"],
            @"genie": @[@"www.genie.co.kr", @"dn.genie.co.kr"],
            @"kugou": @[@"krcs.kugou.com", @"lyrics.kugou.com"],
            @"lrclib": @[@"lrclib.net"],
            @"open-lyrics": @[@"itunes.apple.com", @"api.liriqo-alfarrizi.my.id", @"api.lrcmux.dev", @"lyrics.paxsenix.org"],
            @"musixmatch": @[@"apic-appmobile.musixmatch.com"],
            @"netease": @[@"music.163.com"],
            @"petitlyrics": @[@"p1.petitlyrics.com"],
            @"qqmusic": @[@"c.y.qq.com", @"u.y.qq.com"],
            @"spicylyrics": @[@"api.spicylyrics.org"],
            @"unison": @[@"unison.boidu.dev"],
            @"genius": SGLyricsBlockedProviderHosts().allObjects,
        };
    });
    return catalog;
}

NSArray<NSString *> *SGLyricsHostsForProvider(NSString *key) {
    return providerHosts()[key];
}

NSSet<NSString *> *SGLyricsProviderHosts(void) {
    static NSSet *hosts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableSet *all = [NSMutableSet set];
        for (NSArray *group in providerHosts().allValues) [all addObjectsFromArray:group];
        hosts = [all copy];
    });
    return hosts;
}
