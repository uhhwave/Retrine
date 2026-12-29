#import <Foundation/Foundation.h>

typedef NSDictionary *(^SGRemoteState)(void);
typedef BOOL (^SGRemoteControl)(NSDictionary *command);
typedef void (^SGRemoteStatus)(NSString *url, int error);
typedef void (^SGRemoteViewers)(BOOL present);

// Main queue, including callbacks. A nil passcode explicitly selects open access.
@interface SGRemoteServer : NSObject
- (instancetype)initWithResources:(NSURL *)resources state:(SGRemoteState)state control:(SGRemoteControl)control
                          viewers:(SGRemoteViewers)viewers;
- (void)start:(uint16_t)port passcode:(NSString *)passcode status:(SGRemoteStatus)status;
- (void)stateChanged;
- (void)stop;
@end
