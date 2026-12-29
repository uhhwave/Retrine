#import <Foundation/Foundation.h>

#define SGKeyWebRemote @"spotifyglass.webRemote.enabled"
#define SGKeyWebRemoteOpen @"spotifyglass.webRemote.open"
#define SGKeyWebRemotePort @"spotifyglass.webRemote.port"

@class SGModPage;
SGModPage *SGWebRemotePage(void);
BOOL SGWebRemoteForget(void);
NSString *SGWebRemotePasscode(void);
BOOL SGWebRemoteSave(NSString *value);
uint16_t SGWebRemotePort(void);
void SGWebRemoteApply(void);
NSString *SGWebRemoteURL(void);
int SGWebRemoteError(void);
