#import "AudD.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#include <math.h>

float SGMusicRMS(const float *samples, NSUInteger count) {
    double sum = 0;
    for (NSUInteger i = 0; i < count; i++) sum += samples[i] * samples[i];
    return count && isfinite(sum) ? fmin(1, sqrt(sum / count)) : 0;
}

void SGMusicErasePCM(float *samples, NSUInteger capacity) {
    size_t bytes = capacity * sizeof(float);
    if (bytes) memset_s(samples, bytes, 0, bytes);
}

void SGMusicErase(NSMutableData *data) {
    if (data.length) memset_s(data.mutableBytes, data.length, 0, data.length);
    data.length = 0;
}

enum { wavHeaderBytes = 44, maxSamples = SGMusicSampleRateHz * SGMusicMaxSeconds };

NSMutableData *SGMusicWAV(const float *samples, NSUInteger count) {
    if (!samples || !count || count > maxSamples) return nil;
    uint32_t bytes = (uint32_t)(count * sizeof(int16_t));
    NSMutableData *wav = [NSMutableData dataWithLength:wavHeaderBytes + bytes];
    uint8_t *p = wav.mutableBytes;
    memcpy(p, "RIFF\0\0\0\0WAVEfmt \x10\0\0\0\1\0\1\0", 24);
    uint32_t size = CFSwapInt32HostToLittle(bytes + wavHeaderBytes - 8);
    memcpy(p + 4, &size, sizeof size);
    uint32_t rate = CFSwapInt32HostToLittle(SGMusicSampleRateHz);
    memcpy(p + 24, &rate, sizeof rate);
    uint32_t byteRate = CFSwapInt32HostToLittle(SGMusicSampleRateHz * sizeof(int16_t));
    memcpy(p + 28, &byteRate, sizeof byteRate);
    memcpy(p + 32, "\2\0\x10\0data", 8);
    bytes = CFSwapInt32HostToLittle(bytes);
    memcpy(p + 40, &bytes, sizeof bytes);
    uint16_t *pcm = (uint16_t *)(p + wavHeaderBytes);
    for (NSUInteger i = 0; i < count; i++) {
        float value = isfinite(samples[i]) ? samples[i] : 0;
        pcm[i] = CFSwapInt16HostToLittle((int16_t)lrintf(fmaxf(-1, fminf(1, value)) * INT16_MAX));
    }
    return wav;
}

BOOL SGAudDValidToken(NSString *token) {
    return token.length && [token rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound &&
           [token rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

NSMutableData *SGAudDForm(NSString *token, NSData *wav, NSString *boundary) {
    if (!SGAudDValidToken(token) || wav.length <= wavHeaderBytes || wav.length > wavHeaderBytes + maxSamples * sizeof(int16_t)) return nil;
    NSString *prefix = [NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"api_token\"\r\n\r\n", boundary];
    NSString *file = [NSString stringWithFormat:@"\r\n--%@\r\nContent-Disposition: form-data; name=\"return\"\r\n\r\nspotify"
        @"\r\n--%@\r\nContent-Disposition: form-data; name=\"file\"; filename=\"sample.wav\"\r\nContent-Type: audio/wav\r\n\r\n", boundary, boundary];
    NSString *end = [NSString stringWithFormat:@"\r\n--%@--\r\n", boundary];
    NSMutableData *data = [NSMutableData dataWithCapacity:wav.length + [token lengthOfBytesUsingEncoding:NSUTF8StringEncoding] +
                           prefix.length + file.length + end.length];
    [data appendData:[prefix dataUsingEncoding:NSUTF8StringEncoding]];
    [data appendData:[token dataUsingEncoding:NSUTF8StringEncoding]];
    [data appendData:[file dataUsingEncoding:NSUTF8StringEncoding]];
    [data appendData:wav];
    [data appendData:[end dataUsingEncoding:NSUTF8StringEncoding]];
    return data;
}

static BOOL text(id value) {
    return [value isKindOfClass:NSString.class] && [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length];
}

SGMusicState SGAudDParse(NSData *response, SGMusicMatch **outMatch) {
    *outMatch = nil;
    if (!response.length || response.length > SGMusicResponseBytes) return SGMusicError;
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL];
    if (![root isKindOfClass:NSDictionary.class]) return SGMusicError;
    if ([root[@"status"] isEqual:@"error"]) return SGMusicUnavailable;
    if (![root[@"status"] isEqual:@"success"]) return SGMusicError;
    NSDictionary *song = root[@"result"];
    if ([song isEqual:NSNull.null]) return SGMusicMiss;
    if (![song isKindOfClass:NSDictionary.class] || !text(song[@"title"]) || !text(song[@"artist"])) return SGMusicError;
    SGMusicMatch *match = [SGMusicMatch new];
    match.title = song[@"title"];
    match.artist = song[@"artist"];
    if (song[@"album"] && ![song[@"album"] isEqual:NSNull.null]) {
        if (![song[@"album"] isKindOfClass:NSString.class]) return SGMusicError;
        match.album = song[@"album"];
    }
    NSString *time = song[@"timecode"];
    if (!text(time) || [time rangeOfString:@"\\A[0-9]{1,3}:[0-5][0-9]\\z" options:NSRegularExpressionSearch].location == NSNotFound)
        return SGMusicError;
    match.offset = time.integerValue * 60 + [time substringFromIndex:time.length - 2].integerValue;
    NSDictionary *spotify = song[@"spotify"];
    if (spotify && ![spotify isEqual:NSNull.null]) {
        if (![spotify isKindOfClass:NSDictionary.class]) return SGMusicError;
        NSString *uri = spotify[@"uri"];
        if (uri && !SGSpotifyValidURI(uri, @"track")) return SGMusicError;
        match.trackURI = uri;
        NSDictionary *ids = spotify[@"external_ids"], *album = spotify[@"album"];
        if ((ids && ![ids isKindOfClass:NSDictionary.class]) || (album && ![album isKindOfClass:NSDictionary.class])) return SGMusicError;
        if (ids[@"isrc"] && !text(ids[@"isrc"])) return SGMusicError;
        match.isrc = ids[@"isrc"];
        NSArray *images = album[@"images"];
        if (images && ![images isKindOfClass:NSArray.class]) return SGMusicError;
        NSDictionary *image = images.firstObject;
        if (image) {
            if (![image isKindOfClass:NSDictionary.class] || !text(image[@"url"])) return SGMusicError;
            NSURL *url = [NSURL URLWithString:image[@"url"]];
            if (![url.scheme isEqual:@"https"] || ![url.host isEqual:@"i.scdn.co"] || url.user || url.password) return SGMusicError;
            match.artworkURL = url;
        }
    }
    *outMatch = match;
    return SGMusicMatched;
}

@interface SGAudDTransfer () <NSURLSessionDataDelegate>
@end
@implementation SGAudDTransfer {
    NSURLSession *_session;
    NSMutableData *_body, *_response;
    void (^_completion)(SGMusicState, SGMusicMatch *);
}

- (void)send:(NSMutableData *)wav token:(NSString *)token completion:(void (^)(SGMusicState, SGMusicMatch *))completion {
    NSString *boundary = NSUUID.UUID.UUIDString;
    _body = SGAudDForm(token, wav, boundary);
    SGMusicErase(wav);
    if (!_body) { completion(SGMusicUnavailable, nil); return; }
    _completion = [completion copy];
    _response = [NSMutableData data];
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache = nil;
    config.HTTPCookieStorage = nil;
    config.HTTPShouldSetCookies = NO;
    config.URLCredentialStorage = nil;
    config.timeoutIntervalForResource = SGMusicMaxSeconds;
    _session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.audd.io/"]];
    request.HTTPMethod = @"POST";
    [request setValue:[@"multipart/form-data; boundary=" stringByAppendingString:boundary] forHTTPHeaderField:@"Content-Type"];
    [request setValue:@(_body.length).stringValue forHTTPHeaderField:@"Content-Length"];
    request.HTTPBodyStream = [NSInputStream inputStreamWithData:_body];
    [[_session dataTaskWithRequest:request] resume];
}
- (void)cancel {
    [_session invalidateAndCancel];
    _session = nil;
    _completion = nil;
    SGMusicErase(_body);
    _body = nil;
    _response = nil;
}
- (void)complete:(SGMusicState)state match:(SGMusicMatch *)match {
    void (^done)(SGMusicState, SGMusicMatch *) = _completion;
    [self cancel];
    if (done) done(state, match);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    BOOL ok = session == _session && [(NSHTTPURLResponse *)response statusCode] == 200 && response.expectedContentLength <= SGMusicResponseBytes;
    completionHandler(ok ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
    if (!ok && session == _session) [self complete:SGMusicUnavailable match:nil];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (session != _session) return;
    if (data.length > SGMusicResponseBytes - _response.length) [self complete:SGMusicError match:nil];
    else [_response appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (session != _session) return;
    SGMusicMatch *match = nil;
    SGMusicState state = error ? (SGMusicOfflineError(error) ? SGMusicOffline : SGMusicUnavailable) : SGAudDParse(_response, &match);
    [self complete:state match:match];
}
@end
