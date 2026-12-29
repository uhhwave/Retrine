#import "PartyProtocol.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static BOOL matches(id value, NSString *pattern) {
    return [value isKindOfClass:NSString.class] &&
        [value rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

NSString *SGPartyFormatCode(NSString *text) {
    NSString *plain = [[text.uppercaseString stringByReplacingOccurrencesOfString:@"-" withString:@""]
                       stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (plain.length <= 4 || !matches(plain, @"\\A[A-Z0-9]+\\z")) return plain;
    return [NSString stringWithFormat:@"%@-%@", [plain substringToIndex:4], [plain substringFromIndex:4]];
}

BOOL SGPartyValidCode(NSString *code) {
    return matches(code, @"\\A[A-Z0-9]{4}-[A-Z0-9]{4}\\z");
}

BOOL SGPartyValidNickname(NSString *nickname) {
    return nickname.length && [nickname lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 64 &&
        [nickname lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding] / 4 <= 24 &&
        [nickname rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

static BOOL number(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()
        && isfinite([value doubleValue]) && [value doubleValue] >= 0;
}

BOOL SGPartyValidPlayback(NSDictionary *playback) {
    if (![playback isKindOfClass:NSDictionary.class]) return NO;
    NSString *state = playback[@"trackState"];
    if ([state isEqual:@"playable"]) {
        if (!SGSpotifyValidURI(playback[@"trackUri"], @"track")) return NO;
    } else if (![@[@"local_excluded", @"ad", @"unavailable", @"idle"] containsObject:state] ||
               ![playback[@"trackUri"] isEqual:@""]) return NO;
    id playing = playback[@"isPlaying"];
    return [playing isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)playing) == CFBooleanGetTypeID()
        && [playback[@"trackTitle"] isKindOfClass:NSString.class] && [playback[@"artistName"] isKindOfClass:NSString.class]
        && number(playback[@"positionMs"]) && number(playback[@"durationMs"]) && number(playback[@"playbackRate"])
        && number(playback[@"sentAtMs"]) && number(playback[@"seq"]);
}

NSString *SGPartyEncode(NSDictionary *message) {
    if (![message isKindOfClass:NSDictionary.class] || ![NSJSONSerialization isValidJSONObject:message]) return nil;
    if ([message[@"type"] isEqual:@"sync"] && !SGPartyValidPlayback(message)) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil];
    return data.length <= SGPartyMessageBytes ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

static BOOL role(id value) {
    return [value isEqual:@"host"] || [value isEqual:@"guest"];
}

NSDictionary *SGPartyDecode(NSData *data) {
    if (!data.length || data.length > SGPartyInboundBytes ||
        ![[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]) return nil;
    NSDictionary *packet = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![packet isKindOfClass:NSDictionary.class]) return nil;
    NSString *type = packet[@"type"];
    if ([type isEqual:@"error"]) return [packet[@"code"] isKindOfClass:NSString.class] ? packet : nil;
    if ([type isEqual:@"closed"]) return [packet[@"reason"] isKindOfClass:NSString.class] ? packet : nil;
    if ([type isEqual:@"pong"])
        return number(packet[@"seq"]) && number(packet[@"clientTimeMs"]) && number(packet[@"serverTimeMs"]) ? packet : nil;
    NSArray *members = packet[@"members"];
    if (![members isKindOfClass:NSArray.class]) return nil;
    for (NSDictionary *entry in members) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"id"] isKindOfClass:NSString.class] ||
            ![entry[@"nickname"] isKindOfClass:NSString.class] || !role(entry[@"role"])) return nil;
    }
    if ([type isEqual:@"members"]) return packet;
    if (!SGPartyValidCode(packet[@"roomCode"]) || !number(packet[@"serverTimeMs"])) return nil;
    if (packet[@"playback"] != NSNull.null && !SGPartyValidPlayback(packet[@"playback"])) return nil;
    if ([type isEqual:@"state"]) return packet;
    NSString *tokenPattern = @"\\A[a-fA-F0-9]{32}\\z";
    if (![type isEqual:@"welcome"] || !matches(packet[@"roomToken"], tokenPattern) ||
        !matches(packet[@"memberToken"], tokenPattern) || ![packet[@"memberId"] isKindOfClass:NSString.class] ||
        !role(packet[@"role"]) || !number(packet[@"maxMembers"]) ||
        [packet[@"maxMembers"] integerValue] < 16 || [packet[@"maxMembers"] integerValue] > 32) return nil;
    return packet;
}

NSURL *SGPartyEndpoint(NSString *address) {
    NSString *relay = @"wss://party.retrine.app/ws";
    return !address || [address isEqualToString:relay] ? [NSURL URLWithString:relay] : nil;
}
