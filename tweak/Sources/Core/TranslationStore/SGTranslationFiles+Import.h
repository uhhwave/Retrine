#import "SGTranslationFiles.h"

BOOL SGTranslationUnsignedInteger(id number);
BOOL SGTranslationBoolean(id value);
BOOL SGTranslationDigestValid(id value);

@interface SGTranslationFiles ()
- (NSData *)data:(NSURL *)url missing:(BOOL)missing error:(NSError **)error;
- (BOOL)deleteAllSupersedesAuthority:(NSNumber *)authority;
- (void)withImportAccounting:(void (^)(void))apply;
@end
