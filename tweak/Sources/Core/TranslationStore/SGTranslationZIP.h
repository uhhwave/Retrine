#import <Foundation/Foundation.h>

BOOL SGTranslationWriteZIP(NSArray *records, NSURL *url, NSError **error);
BOOL SGTranslationReadTransfer(NSURL *url, BOOL (^consume)(NSString *, NSData *), NSError **error);
