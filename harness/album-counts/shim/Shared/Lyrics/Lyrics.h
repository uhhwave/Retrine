#import <Foundation/Foundation.h>
// This fixture never links UIKit.
void SGSpclientHeaders(void (^use)(NSDictionary<NSString *, NSString *> *headers));
NSDictionary<NSString *, NSString *> *SGSpclientCurrentHeaders(void);
