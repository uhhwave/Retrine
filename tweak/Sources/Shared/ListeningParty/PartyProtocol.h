#import <Foundation/Foundation.h>

enum { SGPartyMessageBytes = 2048, SGPartyInboundBytes = 16384 };
NSString *SGPartyFormatCode(NSString *text);
BOOL SGPartyValidCode(NSString *code);
BOOL SGPartyValidNickname(NSString *nickname);
BOOL SGPartyValidPlayback(NSDictionary *playback);
NSString *SGPartyEncode(NSDictionary *message);
NSDictionary *SGPartyDecode(NSData *data);
NSURL *SGPartyEndpoint(NSString *address);
NSURLSession *SGPartySession(id<NSURLSessionDelegate> delegate);
