#import <Foundation/Foundation.h>

BOOL SGRemoteInterface(NSString *name, NSString *address);
BOOL SGRemotePeer(NSString *bound, NSString *address);
NSString *SGRemoteRandom(NSUInteger bytes);
BOOL SGRemoteEqual(NSString *candidate, NSString *expected);
NSString *SGRemoteArtwork(NSURL *url);
NSData *SGRemoteJSON(id object);
NSData *SGRemoteEvent(NSData *json);
NSData *SGRemoteResponse(NSInteger status, NSString *type, NSString *headers, NSData *body);

@interface SGRemoteRequest : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSDictionary *body;
@property (nonatomic, readonly) NSString *bearer, *cookie;
// 0: incomplete, 200: complete, otherwise HTTP error.
- (NSInteger)parse:(NSData *)data host:(NSString *)host;
@end

@interface SGRemoteAuth : NSObject
- (instancetype)initWithPasscode:(NSString *)passcode;
@property (nonatomic, readonly) BOOL required;
- (NSInteger)authorize:(SGRemoteRequest *)request peer:(NSString *)peer;
- (NSString *)issue;
- (void)revoke:(NSString *)token;
@end
