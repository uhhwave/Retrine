#import <Foundation/Foundation.h>

// nil saves a definitive miss. Parsing runs off main; nil from parse rejects a damaged answer.
void SGCatalogSave(NSString *key, id value);
void SGCatalogRead(NSString *key, NSTimeInterval life, id (^parse)(id value), void (^done)(id value, BOOL found));
void SGCatalogArtworkFiles(BOOL clear, void (^done)(uint64_t bytes, BOOL complete));
