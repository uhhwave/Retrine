#import "SGTranslationStage.h"
#import "SGTranslationFiles+Import.h"
#import "Core/SGFileHash.h"
#import <sys/stat.h>

static BOOL invalid(NSError **error) {
    if (error) *error = SGTranslationStorageError(@"Invalid translation import metadata.");
    return NO;
}

BOOL SGTranslationArchiveIndexValid(NSDictionary *manifest, NSDictionary *digests) {
    if (![manifest[@"type"] isEqual:@"vitrine.saved-archive"] || !SGTranslationUnsignedInteger(manifest[@"version"]) ||
        ![manifest[@"version"] isEqual:@1] || manifest.count != 3 || ![manifest[@"records"] isKindOfClass:NSArray.class] ||
        [manifest[@"records"] count] != digests.count) return NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (id entry in manifest[@"records"]) {
        if (![entry isKindOfClass:NSDictionary.class] || [entry count] != 2 || ![entry[@"name"] isKindOfClass:NSString.class] ||
            [seen containsObject:entry[@"name"]] || ![digests[entry[@"name"]] isEqual:entry[@"sha256"]]) return NO;
        [seen addObject:entry[@"name"]];
    }
    return YES;
}

static NSString *filename(NSUInteger index) {
    return [NSString stringWithFormat:@"%lu.json", (unsigned long)index];
}

NSDictionary *SGTranslationStageDescriptor(NSDictionary *record, NSUInteger index) {
    NSMutableDictionary *item = [@{@"file":filename(index), @"namespace":record[@"namespace"],
        @"key":record[@"key"], @"recovery":record[@"recovery"]} mutableCopy];
    if ([record[@"recovery"] boolValue]) item[@"recoveryKey"] = SGTranslationRecoveryKey(record);
    return item;
}

static BOOL recordsValid(id records, NSUInteger count) {
    if (![records isKindOfClass:NSArray.class] || [records count] != count) return NO;
    NSMutableSet *identities = [NSMutableSet set];
    NSUInteger index = 0;
    for (id item in records) {
        if (![item isKindOfClass:NSDictionary.class] || ![item[@"file"] isEqual:filename(index++)] ||
            !SGTranslationBoolean(item[@"recovery"])) return NO;
        if ([item count] != ([item[@"recovery"] boolValue] ? 5 : 4)) return NO;
        NSString *identity = SGTranslationRecordIdentity(item);
        if (!identity || [identities containsObject:identity]) return NO;
        [identities addObject:identity];
    }
    return YES;
}

static BOOL progressValid(NSDictionary *stage, NSUInteger count) {
    NSArray *fields = @[@"directory", @"version", @"authority", @"replace", @"completed", @"deleted",
                        @"added", @"matching", @"conflicts", @"records", @"count", @"sha256"];
    for (id field in stage) if (![fields containsObject:field]) return NO;
    if ([stage[@"version"] isEqual:@1] && (stage[@"count"] || stage[@"sha256"])) return NO;
    if (!count || count >= SGTranslationTransferEntries ||
        ![stage[@"directory"] isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:stage[@"directory"]] ||
        !SGTranslationBoolean(stage[@"replace"]) || !SGTranslationUnsignedInteger(stage[@"authority"]) ||
        !SGTranslationUnsignedInteger(stage[@"completed"]) || [stage[@"completed"] unsignedIntegerValue] > count) return NO;
    for (NSString *field in @[@"added", @"matching", @"conflicts", @"deleted"]) {
        id number = stage[field];
        if (number && (!SGTranslationUnsignedInteger(number) || [number unsignedIntegerValue] > count)) return NO;
    }
    return [stage[@"deleted"] unsignedIntegerValue] <= [stage[@"completed"] unsignedIntegerValue] &&
        (!stage[@"added"] || !stage[@"matching"] ||
         [stage[@"added"] unsignedIntegerValue] + [stage[@"matching"] unsignedIntegerValue] == count);
}

static NSURL *stageDirectory(SGTranslationFiles *store, NSDictionary *stage, NSError **error) {
    NSURL *root = [store.root URLByAppendingPathComponent:@"TranslationImports"];
    NSURL *directory = [root URLByAppendingPathComponent:stage[@"directory"]];
    struct stat st;
    if (lstat(root.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode) ||
        lstat(directory.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) {
        invalid(error); return nil;
    }
    return directory;
}

static NSURL *receiptURL(SGTranslationFiles *store) {
    return [store.root URLByAppendingPathComponent:@"TranslationState/import.json"];
}

static NSArray *loadManifest(SGTranslationFiles *store, NSURL *directory, NSDictionary *stage, NSError **error) {
    NSData *data = [store data:[directory URLByAppendingPathComponent:@"manifest.json"] missing:NO error:error];
    if (!data) return nil;
    if (![SGDataSHA256(data) isEqual:stage[@"sha256"]]) { invalid(error); return nil; }
    return SGTranslationReadJSON(data, error);
}

NSDictionary *SGTranslationPendingStage(SGTranslationFiles *store, NSError **error) {
    if (![store prepare:error]) return nil;
    NSData *data = [store data:receiptURL(store) missing:YES error:error];
    if (!data) return nil;
    NSDictionary *stage = SGTranslationReadJSON(data, error);
    if (![stage isKindOfClass:NSDictionary.class] || !SGTranslationUnsignedInteger(stage[@"version"])) {
        invalid(error); return nil;
    }
    BOOL legacy = [stage[@"version"] isEqual:@1];
    NSArray *records = stage[@"records"];
    if (legacy ? ![records isKindOfClass:NSArray.class] :
        (![stage[@"version"] isEqual:@2] || records || !SGTranslationUnsignedInteger(stage[@"count"]) || !SGTranslationDigestValid(stage[@"sha256"]))) {
        invalid(error); return nil;
    }
    NSUInteger count = legacy ? records.count : [stage[@"count"] unsignedIntegerValue];
    if (!progressValid(stage, count) || (legacy && !recordsValid(records, count))) { invalid(error); return nil; }
    if ([stage[@"completed"] unsignedIntegerValue] == count || [store deleteAllSupersedesAuthority:stage[@"authority"]]) return nil;
    NSURL *directory = stageDirectory(store, stage, error);
    if (!directory || legacy) return directory ? stage : nil;
    records = loadManifest(store, directory, stage, error);
    if (!records) return nil;
    if (!recordsValid(records, count)) { invalid(error); return nil; }
    NSMutableDictionary *pending = [stage mutableCopy];
    pending[@"records"] = records;
    return pending;
}

static NSMutableDictionary *compactReceipt(NSDictionary *stage) {
    NSMutableDictionary *receipt = [stage mutableCopy];
    [receipt removeObjectForKey:@"records"];
    return receipt;
}

BOOL SGTranslationAdvanceStage(NSMutableDictionary *stage, BOOL deleted, SGTranslationFiles *store, BOOL (^allowed)(void), NSError **error) {
    NSMutableDictionary *receipt = compactReceipt(stage);
    receipt[@"completed"] = @([stage[@"completed"] unsignedIntegerValue] + 1);
    if (deleted) receipt[@"deleted"] = @([stage[@"deleted"] unsignedIntegerValue] + 1);
    if (![store writeJSON:receipt to:receiptURL(store) grandfather:YES allowed:allowed error:error]) return NO;
    stage[@"completed"] = receipt[@"completed"];
    if (deleted) stage[@"deleted"] = receipt[@"deleted"];
    return YES;
}

NSURL *SGTranslationBeginStage(NSMutableDictionary *stage, SGTranslationFiles *store, BOOL (^allowed)(void), NSError **error) {
    if (![store prepare:error]) return nil;
    NSArray *records = stage[@"records"];
    if (![records isKindOfClass:NSArray.class] || !progressValid(stage, records.count) ||
        !recordsValid(records, records.count) || !SGTranslationUnsignedInteger(stage[@"version"])) {
        invalid(error); return nil;
    }
    NSURL *directory = stageDirectory(store, stage, error);
    if (!directory) return nil;
    if ([stage[@"version"] isEqual:@1]) {
        NSURL *manifest = [directory URLByAppendingPathComponent:@"manifest.json"];
        if (![store writeJSON:records to:manifest grandfather:YES allowed:allowed error:error]) return nil;
        NSData *data = [store data:manifest missing:NO error:error];
        if (!data) return nil;
        stage[@"sha256"] = SGDataSHA256(data);
        stage[@"count"] = @(records.count);
        stage[@"version"] = @2;
    } else {
        if (![stage[@"version"] isEqual:@2] || !SGTranslationUnsignedInteger(stage[@"count"]) ||
            [stage[@"count"] unsignedIntegerValue] != records.count) { invalid(error); return nil; }
        NSArray *saved = loadManifest(store, directory, stage, error);
        if (!saved) return nil;
        if (![saved isEqual:records]) { invalid(error); return nil; }
    }
    return [store writeJSON:compactReceipt(stage) to:receiptURL(store) grandfather:YES allowed:allowed error:error] ? directory : nil;
}
