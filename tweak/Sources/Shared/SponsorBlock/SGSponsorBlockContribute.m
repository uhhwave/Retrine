// Request shapes adapted from EeveeSpotify Reincarnated's SponsorBlockReporter (GPL-3.0).
#import "SGSponsorBlockContribute.h"
#import "Core/SGKeychain.h"
#import "Core/SGLocalize.h"

static NSString *const kKeychainService = @"Retrine.SponsorBlock";

@implementation SGSponsorBlockDraft
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _identifier = NSUUID.UUID.UUIDString;
    _start = _end = -1;
    _category = @"sponsor";
    _action = @"skip";
    return self;
}
@end

NSArray<NSString *> *SGSponsorBlockActions(NSString *category) {
    if ([category isEqualToString:@"sponsor"] || [category isEqualToString:@"selfpromo"]) return @[@"skip", @"mute", @"full"];
    if ([category isEqualToString:@"exclusive_access"]) return @[@"full"];
    return @[@"skip", @"mute"];
}

static NSString *origin(NSString *server) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:server];
    NSString *scheme = parts.scheme.lowercaseString;
    NSNumber *port = parts.port ?: ([scheme isEqualToString:@"http"] ? @80 : @443);
    return [NSString stringWithFormat:@"%@://%@:%@", scheme, parts.host.lowercaseString, port];
}

NSString *SGSponsorBlockServerName(NSString *server) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:server];
    BOOL usual = !parts.port || parts.port.intValue == ([parts.scheme.lowercaseString isEqualToString:@"http"] ? 80 : 443);
    return usual ? parts.host.lowercaseString : [NSString stringWithFormat:@"%@:%@", parts.host.lowercaseString, parts.port];
}

NSString *SGSponsorBlockUserID(NSString *server) {
    NSString *stored = SGKeychainRead(kKeychainService, origin(server));
    return SGSponsorBlockUserIDIsValid(stored) ? stored : nil;
}

static NSString *otherOrigin(NSString *server) {
    if (SGSponsorBlockUserID(server)) return nil;
    NSArray<NSString *> *accounts = SGKeychainAccounts(kKeychainService);
    NSString *last = [NSUserDefaults.standardUserDefaults stringForKey:SGKeySponsorBlockUserIDServer];
    return last && [accounts containsObject:last] ? last : accounts.firstObject;
}

NSString *SGSponsorBlockOtherUserIDServer(NSString *server) {
    NSString *other = otherOrigin(server);
    return other ? SGSponsorBlockServerName(other) : nil;
}

static BOOL storeUserID(NSString *userID, NSString *server) {
    if (SGKeychainStore(kKeychainService, origin(server), userID) != errSecSuccess) return NO;
    if (userID) [NSUserDefaults.standardUserDefaults setObject:origin(server) forKey:SGKeySponsorBlockUserIDServer];
    return YES;
}

void SGSponsorBlockUseOtherUserID(NSString *server) {
    NSString *other = otherOrigin(server);
    NSString *value = other ? SGKeychainRead(kKeychainService, other) : nil;
    if (value) storeUserID(value, server);
}

BOOL SGSponsorBlockForgetUserIDs(void) {
    if (!SGKeychainForget(kKeychainService)) return NO;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeySponsorBlockUserIDServer];
    return YES;
}

// The server ignores shorter IDs. 64 hex digits is the public ID, not the private one.
BOOL SGSponsorBlockUserIDIsValid(NSString *text) {
    if (text.length < 30 || text.length > 128) return NO;
    if ([text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return NO;
    NSCharacterSet *notHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet;
    return text.length != 64 || [text rangeOfCharacterFromSet:notHex].location != NSNotFound;
}

BOOL SGSponsorBlockSetUserID(NSString *text, NSString *server) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return SGSponsorBlockUserIDIsValid(trimmed) && storeUserID(trimmed, server);
}

NSString *SGSponsorBlockMakeUserID(NSString *server) {
    NSString *stored = SGSponsorBlockUserID(server);
    if (stored) return stored;
    static const char characters[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    NSMutableString *made = [NSMutableString stringWithCapacity:36];
    for (int i = 0; i < 36; i++) [made appendFormat:@"%c", characters[arc4random_uniform(sizeof(characters) - 1)]];
    return storeUserID(made, server) ? made : nil;
}

BOOL SGSponsorBlockResetUserID(NSString *server) {
    return storeUserID(nil, server);
}

static NSDictionary *allDrafts(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeySponsorBlockDrafts] ?: @{};
}

NSArray<SGSponsorBlockDraft *> *SGSponsorBlockDrafts(NSString *episodeID) {
    NSMutableArray<SGSponsorBlockDraft *> *drafts = [NSMutableArray array];
    NSArray *stored = episodeID ? allDrafts()[episodeID] : nil;
    if (![stored isKindOfClass:NSArray.class]) return drafts;
    for (NSDictionary *entry in stored) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        SGSponsorBlockDraft *draft = [SGSponsorBlockDraft new];
        draft.identifier = entry[@"id"];
        draft.start = [entry[@"start"] doubleValue];
        draft.end = [entry[@"end"] doubleValue];
        draft.category = entry[@"category"];
        draft.action = entry[@"action"];
        [drafts addObject:draft];
    }
    return drafts;
}

static void replaceDraft(SGSponsorBlockDraft *draft, NSString *episodeID, BOOL keep) {
    if (!episodeID.length) return;
    NSMutableDictionary *all = [allDrafts() mutableCopy];
    NSMutableArray *entries = [all[episodeID] mutableCopy] ?: [NSMutableArray array];
    NSUInteger index = [entries indexOfObjectPassingTest:^BOOL(NSDictionary *other, NSUInteger i, BOOL *stop) {
        return [other[@"id"] isEqualToString:draft.identifier];
    }];
    if (index != NSNotFound) [entries removeObjectAtIndex:index];
    if (keep) [entries insertObject:@{@"id": draft.identifier, @"start": @(draft.start), @"end": @(draft.end),
                                      @"category": draft.category, @"action": draft.action}
                            atIndex:index == NSNotFound ? entries.count : index];
    all[episodeID] = entries.count ? entries : nil;
    [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeySponsorBlockDrafts];
}

void SGSponsorBlockSaveDraft(SGSponsorBlockDraft *draft, NSString *episodeID) {
    replaceDraft(draft, episodeID, YES);
}

void SGSponsorBlockDeleteDraft(SGSponsorBlockDraft *draft, NSString *episodeID) {
    replaceDraft(draft, episodeID, NO);
}

NSString *SGSponsorBlockDraftProblem(SGSponsorBlockDraft *draft, double duration) {
    if (![SGSponsorBlockActions(draft.category) containsObject:draft.action]) return SGL(@"sponsorblock.invalid_action", @"This category does not allow this action");
    if ([draft.action isEqualToString:@"full"]) return nil;
    if (draft.start < 0) return SGL(@"sponsorblock.mark_start", @"Mark the start");
    if (draft.end < 0) return SGL(@"sponsorblock.mark_end", @"Mark the end");
    if (draft.end <= draft.start) return SGL(@"sponsorblock.order", @"The end must be after the start");
    if ([draft.category isEqualToString:@"sponsor"] && [draft.action isEqualToString:@"skip"] && draft.end - draft.start < 1) {
        return SGL(@"sponsorblock.too_short", @"A sponsor segment must be at least 1 second long");
    }
    if (duration > 0 && draft.end > duration) return SGL(@"sponsorblock.too_long", @"The end is past the end of the episode");
    return nil;
}

static NSMutableURLRequest *post(NSString *server, NSString *path, NSArray<NSURLQueryItem *> *query, NSString *userAgent) {
    NSURLComponents *components = [NSURLComponents componentsWithString:server];
    NSString *base = components.path;
    if ([base hasSuffix:@"/api"]) base = [base substringToIndex:base.length - 4];
    components.path = [base stringByAppendingString:path];
    components.queryItems = query;
    // The server reads a bare + in a query as a space, and NSURLComponents leaves it bare.
    components.percentEncodedQuery = [components.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
    request.HTTPMethod = @"POST";
    [request setValue:userAgent forHTTPHeaderField:@"User-Agent"];
    return request;
}

static double milliseconds(double seconds) {
    return round(seconds * 1000) / 1000;
}

NSURLRequest *SGSponsorBlockSubmitRequest(NSString *server, NSString *episodeID, SGSponsorBlockDraft *draft,
                                          double duration, NSString *userAgent) {
    NSString *userID = SGSponsorBlockUserID(server);
    if (!userID) return nil;
    BOOL full = [draft.action isEqualToString:@"full"];
    NSMutableDictionary *body = [@{
        @"service": @"Spotify", @"videoID": episodeID, @"userID": userID, @"userAgent": userAgent,
        @"segments": @[@{
            @"segment": full ? @[@0, @0] : @[@(milliseconds(draft.start)), @(milliseconds(draft.end))],
            @"category": draft.category, @"actionType": draft.action,
        }],
    } mutableCopy];
    if (duration > 0) body[@"videoDuration"] = @(milliseconds(duration));
    NSMutableURLRequest *request = post(server, @"/api/skipSegments", nil, userAgent);
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    return request;
}

NSURLRequest *SGSponsorBlockVoteRequest(NSString *server, NSString *uuid, SGSponsorBlockVote type, NSString *category,
                                        NSString *userAgent) {
    NSString *userID = SGSponsorBlockUserID(server);
    if (!userID) return nil;
    return post(server, @"/api/voteOnSponsorTime", @[
        [NSURLQueryItem queryItemWithName:@"UUID" value:uuid],
        [NSURLQueryItem queryItemWithName:@"userID" value:userID],
        category ? [NSURLQueryItem queryItemWithName:@"category" value:category]
                 : [NSURLQueryItem queryItemWithName:@"type" value:@(type).stringValue],
    ], userAgent);
}

@interface SGSponsorBlockNoRedirect : NSObject <NSURLSessionTaskDelegate>
@end
@implementation SGSponsorBlockNoRedirect
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
@end

void SGSponsorBlockSend(NSURLRequest *request, void (^completion)(NSString *problem, BOOL answered)) {
    if (!request) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(SGL(@"sponsorblock.no_id", @"No private ID for this server"), YES); });
        return;
    }
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.timeoutIntervalForRequest = 15;
        configuration.HTTPCookieStorage = nil;
        configuration.URLCredentialStorage = nil;
        configuration.URLCache = nil;
        session = [NSURLSession sessionWithConfiguration:configuration delegate:[SGSponsorBlockNoRedirect new] delegateQueue:nil];
    });
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *refusal = nil;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (error) {
            refusal = error.localizedDescription;
        } else if (status < 200 || status >= 300) {
            NSString *text = [[[NSString alloc] initWithData:data ?: NSData.data encoding:NSUTF8StringEncoding]
                              stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!text.length || [text hasPrefix:@"<"]) text = [NSHTTPURLResponse localizedStringForStatusCode:status];
            if (text.length > 1000) text = [text substringToIndex:1000];
            refusal = [NSString stringWithFormat:@"%@ (%ld)", text, (long)status];
        }
        // A proxy giving up does not mean the server refused the submission.
        BOOL answered = !error && status != 502 && status != 504;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(refusal, answered); });
    }] resume];
}
