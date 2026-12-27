#import <Foundation/Foundation.h>

dispatch_queue_t SGRRadioNetworkQueue(void);

// All methods and callbacks run on SGRRadioNetworkQueue. Call next only
// after the consumer has accepted the preceding bytes.
@interface SGRRadioHTTP : NSObject
@property (nonatomic, copy) void (^response)(NSHTTPURLResponse *, dispatch_block_t next);
@property (nonatomic, copy) void (^body)(NSData *, dispatch_block_t next);
@property (nonatomic, copy) void (^done)(BOOL success);
- (void)start:(NSURL *)url media:(BOOL)media range:(NSString *)range;
- (void)finish:(BOOL)success;
- (void)cancel;
@end
