#import <Foundation/Foundation.h>
#define SGLog(...) NSLog(__VA_ARGS__)
BOOL SGHidden(NSString *key);
void SGSetEnabled(NSString *key, BOOL on);
void SGMigrateKey(NSString *from, NSString *to);
