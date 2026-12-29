#import <Foundation/Foundation.h>
@class SGTranslationFiles;

NSDictionary *SGTranslationPendingStage(SGTranslationFiles *store, NSError **error);
NSURL *SGTranslationBeginStage(NSMutableDictionary *stage, SGTranslationFiles *store, BOOL (^allowed)(void), NSError **error);
BOOL SGTranslationAdvanceStage(NSMutableDictionary *stage, BOOL deleted, SGTranslationFiles *store, BOOL (^allowed)(void), NSError **error);
NSDictionary *SGTranslationStageDescriptor(NSDictionary *record, NSUInteger index);
BOOL SGTranslationArchiveIndexValid(NSDictionary *manifest, NSDictionary *digests);
