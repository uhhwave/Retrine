#import "Core/TranslationStore/SGTranslationFiles.h"
#import "Core/TranslationStore/SGTranslationTransfer.h"
#import "Core/TranslationStore/SGTranslationZIP.h"
#import "Core/SGFileHash.h"
#import "Shared/LyricsTranslation/TranslationLibrary.h"
#import "Shared/LyricsTranslation/TranslationInventory.h"
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <limits.h>
#import <stdlib.h>

static NSString *flushFailureDirectory, *flushFailureTarget;
static NSDictionary *flushFailureContents;
static NSUInteger largestAliasLookup;
static NSUInteger flushCount;
static NSUInteger accountingScans;
static BOOL launched;
BOOL SGLyricsTestProtectedDataAvailable(void) {
    return NSThread.isMainThread && (!getenv("SG_TEST_PRELAUNCH") || launched);
}
void SGLyricsTestAliasLookupSize(NSUInteger count) { largestAliasLookup = MAX(largestAliasLookup, count); }
void SGLyricsTestDirectoryScan(NSURL *directory) {
    if ([directory.lastPathComponent isEqual:@"TranslationState"]) accountingScans++;
}
int SGLyricsTestFsync(int fd) {
    flushCount++;
    char path[PATH_MAX], actual[PATH_MAX], expected[PATH_MAX];
    if (flushFailureDirectory) {
        CHECK(fcntl(fd, F_GETPATH, path) == 0);
        CHECK(realpath(path, actual) != NULL);
        CHECK(realpath(flushFailureDirectory.fileSystemRepresentation, expected) != NULL);
    }
    if (flushFailureDirectory && strcmp(actual, expected) == 0 &&
        (!flushFailureTarget || [NSFileManager.defaultManager fileExistsAtPath:flushFailureTarget])) {
        NSData *data = flushFailureContents ? [NSData dataWithContentsOfFile:flushFailureTarget] : nil;
        id value = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (!flushFailureContents || [value isEqual:flushFailureContents]) {
            fprintf(stderr, "Injected directory fsync EIO: %s\n", actual);
            errno = EIO; return -1;
        }
    }
    return fsync(fd);
}

static NSURL *storageFixture(void) {
    NSURL *root = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil]);
    return root;
}
static SGTranslationFiles *fixtureStore(NSURL *root) {
    return [[SGTranslationFiles alloc] initWithRoot:[root URLByAppendingPathComponent:@"Support"] legacy:[root URLByAppendingPathComponent:@"Legacy"]];
}
static void fixtureJSON(NSURL *file, id value) {
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]);
    CHECK([[NSJSONSerialization dataWithJSONObject:value options:0 error:nil] writeToURL:file atomically:YES]);
}
static void removeFixture(NSURL *root, const char *caller) {
    NSError *error = nil;
    BOOL removed = [NSFileManager.defaultManager removeItemAtURL:root error:&error];
    if (!removed) fprintf(stderr, "%s: removing %s: %s\n", caller, root.fileSystemRepresentation, error.description.UTF8String);
    CHECK(removed);
}
#define clearFixture(root) removeFixture(root, __func__)
static NSUInteger fixtureCount(SGTranslationFiles *store) { return [[store summary:nil][@"count"] unsignedIntegerValue]; }
static NSArray *fixtureRecords(SGTranslationFiles *store) {
    NSMutableArray *records = [NSMutableArray array];
    CHECK([store enumerateRecords:^BOOL(NSDictionary *descriptor, NSError **error) {
        NSDictionary *record = [store record:descriptor error:error];
        if (!record) return NO;
        [records addObject:record]; return YES;
    } includeRecovery:YES error:nil]);
    return records;
}

static void checkStorageLifecycle(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store prepare:nil]);
    // A directory in place of state.json is an I/O failure, not an absent file.
    NSURL *state = [store.root URLByAppendingPathComponent:@"TranslationState/state.json"];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:state withIntermediateDirectories:NO attributes:nil error:nil]);
    CHECK(![store removeRecords:@[] all:YES error:NULL]);
    BOOL unchanged = [[store importAuthority:nil] isEqual:@0];
    BOOL refused = ![fixtureStore(root) prepare:NULL];
    fprintf(stderr, "Failed deletion retained authority: %d; NULL-error read refused: %d\n", unchanged, refused);
    CHECK(unchanged && refused);
    CHECK([NSFileManager.defaultManager removeItemAtURL:store.root error:nil]);
    NSError *error = nil;
    BOOL saved = [store save:@{@"line":@"durable after recreation"} space:@"Translations" key:@"recreated.json"
        replace:YES preserveMissing:YES grandfather:NO allowed:nil error:&error];
    NSDictionary *reopened = [fixtureStore(root) read:@"Translations" key:@"recreated.json" error:nil];
    clearFixture(root);
    CHECK(saved && !error && [reopened[@"line"] isEqual:@"durable after recreation"]);
}

static void checkPrepareIdentity(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *state = [store.root URLByAppendingPathComponent:@"TranslationState"];
    NSURL *original = [root URLByAppendingPathComponent:@"original"];
    CHECK([store removeRecords:@[] all:YES error:nil]);
    CHECK([fm moveItemAtURL:state toURL:original error:nil]);
    CHECK([fm createDirectoryAtURL:state withIntermediateDirectories:NO attributes:nil error:nil]);
    CHECK([[store importAuthority:nil] isEqual:@0]);
    clearFixture(state);
    CHECK([fm moveItemAtURL:original toURL:state error:nil]);
    CHECK([[store importAuthority:nil] isEqual:@1]);
    CHECK([fm moveItemAtURL:state toURL:original error:nil]);
    CHECK([fm createSymbolicLinkAtURL:state withDestinationURL:original error:nil]);
    CHECK(![store prepare:nil]);
    clearFixture(state);
    fixtureJSON(state, @{});
    CHECK(![store prepare:nil]);
    clearFixture(state);
    CHECK([[store importAuthority:nil] isEqual:@0]);
    CHECK([store removeRecords:@[] all:YES error:nil]);
    CHECK([store bytes:nil] > 0);
    NSURL *backup = [root URLByAppendingPathComponent:@"old-root"];
    CHECK([fm moveItemAtURL:store.root toURL:backup error:nil]);
    CHECK([fm createSymbolicLinkAtURL:store.root withDestinationURL:backup error:nil]);
    CHECK(![store prepare:nil]);
    clearFixture(store.root);
    NSURL *pending = [store.root URLByAppendingPathComponent:@"AI/.pending-22BB227E-4E90-47FC-93AC-6E6E1D9CBADE"];
    fixtureJSON(pending, @{});
    CHECK([[store importAuthority:nil] isEqual:@0]);
    CHECK([store bytes:nil] == 0 && ![fm fileExistsAtPath:pending.path]);
    clearFixture(root);
}

static void checkPendingReclamation(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *name = @".pending-E51EAE06-F87E-49F3-B2A2-EFF4621AA574";
    NSArray *spaces = @[@"Translations", @"AI", @"TranslationRecovery", @"TranslationState"];
    for (NSString *space in spaces)
        fixtureJSON([[store.root URLByAppendingPathComponent:space] URLByAppendingPathComponent:name], @{});
    NSURL *legacy = [[store.legacy URLByAppendingPathComponent:@"AI"] URLByAppendingPathComponent:name];
    NSURL *stage = [[store.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:name];
    fixtureJSON(legacy, @{});
    fixtureJSON(stage, @{});
    NSURL *active = [store.root URLByAppendingPathComponent:@"Translations"];
    NSArray *malformed = @[@".pending-not-a-uuid", [name stringByAppendingString:@".json"],
        @".pending-aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"];
    for (NSString *other in malformed) fixtureJSON([active URLByAppendingPathComponent:other], @{});
    fixtureJSON([active URLByAppendingPathComponent:@"kept.json"], @{});
    NSUInteger before = accountingScans;
    CHECK([store migrateSpace:@"Translations" key:@"kept.json" error:nil]);
    CHECK([store read:@"Translations" key:@"kept.json" error:nil]);
    CHECK(accountingScans == before && [fm fileExistsAtPath:[active URLByAppendingPathComponent:name].path]);
    NSURL *link = [active URLByAppendingPathComponent:@".pending-A3926D68-309C-4115-9F2D-430EFDBD55AC"];
    CHECK([fm createSymbolicLinkAtURL:link withDestinationURL:stage error:nil]);
    NSError *error = nil;
    CHECK([store bytes:&error] == 0 && error);
    CHECK([fm destinationOfSymbolicLinkAtPath:link.path error:nil]);
    clearFixture(link);
    store.ceiling = 10; // Three malformed names plus two records, each containing {}.
    CHECK([store save:@{} space:@"AI" key:@"new.json" replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    for (NSString *space in spaces)
        CHECK(![fm fileExistsAtPath:[[store.root URLByAppendingPathComponent:space] URLByAppendingPathComponent:name].path]);
    for (NSString *other in malformed) CHECK([fm fileExistsAtPath:[active URLByAppendingPathComponent:other].path]);
    CHECK([fm fileExistsAtPath:legacy.path] && [fm fileExistsAtPath:stage.path]);
    CHECK(([[store summary:nil] isEqual:@{@"count":@2, @"bytes":@10}]));
    CHECK(![store save:@{} space:@"AI" key:@"over.json" replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    clearFixture(root);
}

static void checkStorageRetention(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    for (NSUInteger i = 0; i < 205; i++) {
        NSString *key = [NSString stringWithFormat:@"song-%lu.ko.json", (unsigned long)i];
        CHECK([store save:@{@"line":@"kept"} space:@"Translations" key:key replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    }
    SGTranslationFiles *reopened = fixtureStore(root);
    CHECK([[reopened read:@"Translations" key:@"song-0.ko.json" error:nil][@"line"] isEqual:@"kept"]);
    CHECK(fixtureCount(reopened) == 205);
    clearFixture(root);
}
static void checkMigrationResume(void) {
    NSURL *root = storageFixture();
    NSURL *legacy = [root URLByAppendingPathComponent:@"Legacy/Translations/song.ko.json"];
    fixtureJSON(legacy, @{@"line":@"legacy", @"other":@"retained"});
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store prepare:nil]);
    // A crash after the active commit but before the receipt leaves this observable state.
    fixtureJSON([root URLByAppendingPathComponent:@"Support/Translations/song.ko.json"], @{@"line":@"legacy", @"other":@"retained"});
    store = fixtureStore(root);
    CHECK([store migrate:nil]);
    CHECK([store migrate:nil]);
    CHECK(fixtureCount(store) == 1);
    CHECK([NSFileManager.defaultManager fileExistsAtPath:legacy.path]);
    CHECK([[store read:@"Translations" key:@"song.ko.json" error:nil][@"other"] isEqual:@"retained"]);
    clearFixture(root);
}
static void checkMigrationConflict(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store save:@{@"same":@"local"} space:@"Translations" key:@"song.ko.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    fixtureJSON([root URLByAppendingPathComponent:@"Legacy/Translations/song.ko.json"], @{@"same":@"legacy", @"new":@"addition"});
    CHECK([store migrate:nil]);
    CHECK(([[store read:@"Translations" key:@"song.ko.json" error:nil] isEqual:@{@"same":@"local", @"new":@"addition"}]));
    NSArray *records = fixtureRecords(store);
    CHECK(records.count == 2);
    NSDictionary *recovery = [records filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *r, NSDictionary *bindings) { return [r[@"recovery"] boolValue]; }]].firstObject;
    CHECK([recovery[@"lines"][@"same"] isEqual:@"legacy"]);
    clearFixture(root);
}
static void checkDeletionSuppression(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSURL *legacy = [root URLByAppendingPathComponent:@"Legacy/AI/hash.json"];
    fixtureJSON(legacy, @{@"":@""});
    CHECK([store migrate:nil]);
    CHECK([store removeRecords:@[] all:YES error:nil]);
    // Even a changed legacy digest after a downgrade cannot defeat the tombstone.
    fixtureJSON(legacy, @{@"new":@"changed"});
    store = fixtureStore(root);
    CHECK([store migrate:nil]);
    CHECK(![store read:@"AI" key:@"hash.json" error:nil]);
    CHECK(fixtureCount(store) == 0);
    clearFixture(root);
}
static void checkDeleteAllPreviousCache(void) {
    NSURL *root = storageFixture(), *support = [root URLByAppendingPathComponent:@"Support"];
    NSURL *cache = [root URLByAppendingPathComponent:@"Retrine"], *previous = [root URLByAppendingPathComponent:@"Vitrine"];
    NSURL *outside = [root URLByAppendingPathComponent:@"outside"];
    NSURL *untouched = [outside URLByAppendingPathComponent:@"Translations/keep.json"];
    NSFileManager *fm = NSFileManager.defaultManager;
    fixtureJSON(untouched, @{});
    CHECK([fm createSymbolicLinkAtURL:previous withDestinationURL:outside error:nil]);
    SGTranslationFiles *store = [[SGTranslationFiles alloc] initWithRoot:support renamedCache:cache];
    NSError *error = nil;
    CHECK(![store removeRecords:@[] all:YES error:&error] && error);
    CHECK([fm fileExistsAtPath:untouched.path] && [fm destinationOfSymbolicLinkAtPath:previous.path error:nil]);
    clearFixture(previous);
    NSURL *ai = [previous URLByAppendingPathComponent:@"AI/old.json"];
    NSURL *translations = [previous URLByAppendingPathComponent:@"Translations"];
    NSURL *other = [previous URLByAppendingPathComponent:@"Other/keep.json"];
    fixtureJSON(ai, @{@"line":@"old"});
    fixtureJSON(other, @{});
    store = [[SGTranslationFiles alloc] initWithRoot:support renamedCache:cache];
    CHECK([[store importAuthority:nil] isEqual:@1] && [store migrate:nil]);
    CHECK(![store read:@"AI" key:@"old.json" error:nil]);
    CHECK([fm createSymbolicLinkAtURL:translations withDestinationURL:outside error:nil]);
    error = nil;
    CHECK(![store removeRecords:@[] all:YES error:&error] && error);
    CHECK([fm fileExistsAtPath:untouched.path] && [fm destinationOfSymbolicLinkAtPath:translations.path error:nil]);
    clearFixture(translations);
    fixtureJSON([translations URLByAppendingPathComponent:@"old.json"], @{});
    flushFailureDirectory = previous.path;
    error = nil;
    BOOL removed = [store removeRecords:@[] all:YES error:&error];
    flushFailureDirectory = nil;
    CHECK(!removed && error.code == EIO);
    CHECK([store removeRecords:@[] all:YES error:nil]);
    CHECK(![fm fileExistsAtPath:translations.path] && ![fm fileExistsAtPath:ai.path]);
    CHECK([fm fileExistsAtPath:other.path] && [fm fileExistsAtPath:untouched.path]);
    clearFixture(root);
}
static void checkStoreAdmission(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store save:@{@"a":@"old"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    store.ceiling = 1;
    CHECK([store save:@{@"a":@"old"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    NSError *error = nil;
    CHECK(![store save:@{@"a":@"new"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:&error] && error);
    CHECK([[store read:@"Translations" key:@"song.json" error:nil][@"a"] isEqual:@"old"]);
    fixtureJSON([root URLByAppendingPathComponent:@"Legacy/Translations/migrated.json"], @{@"a":@"grandfathered"});
    CHECK([store migrate:nil]);
    CHECK([[store read:@"Translations" key:@"migrated.json" error:nil][@"a"] isEqual:@"grandfathered"]);
    clearFixture(root);
}
static void checkTransferMerge(void) {
    NSURL *root = storageFixture(), *target = storageFixture();
    SGTranslationFiles *source = fixtureStore(root), *destination = fixtureStore(target);
    NSString *hash = @"23b47f75127d4a814a5787252c0c079843b2b656118ac0e818720e49980b303a9.json";
    NSString *local = @"local-hash-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.ko.json";
    CHECK(([source save:@{@"":@"", @"line":@"incoming"} space:@"AI" key:hash replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]));
    CHECK([source save:@{@"line":@"local song"} space:@"Translations" key:local replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    CHECK(([destination save:@{@"line":@"existing", @"only-local":@"keep"} space:@"AI" key:hash replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]));
    NSError *error = nil;
    NSArray *exports = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:source error:&error];
    CHECK(exports.count == 1 && !error);
    NSDictionary *stage = [SGTranslationTransfer stageURL:exports.firstObject store:destination error:&error];
    CHECK(stage && !error);
    NSDictionary *result = [SGTranslationTransfer applyStage:stage replace:NO store:destination allowed:nil error:&error];
    CHECK([result[@"completed"] integerValue] == 2 && !error);
    CHECK(([[destination read:@"AI" key:hash error:nil] isEqual:@{@"line":@"existing", @"only-local":@"keep", @"":@""}]));
    CHECK([[destination read:@"Translations" key:local error:nil][@"line"] isEqual:@"local song"]);
    CHECK(fixtureCount(destination) == 3);
    stage = [SGTranslationTransfer stageURL:exports.firstObject store:destination error:&error];
    CHECK(stage);
    result = [SGTranslationTransfer applyStage:stage replace:YES store:destination allowed:nil error:&error];
    CHECK([result[@"completed"] integerValue] == 2 && !error);
    CHECK(([[destination read:@"AI" key:hash error:nil] isEqual:@{@"line":@"incoming", @"":@""}]));
    BOOL preserved = NO;
    for (NSDictionary *record in fixtureRecords(destination)) if ([record[@"recovery"] boolValue] && [record[@"lines"][@"only-local"] isEqual:@"keep"]) preserved = YES;
    CHECK(preserved);
    clearFixture([exports.firstObject URLByDeletingLastPathComponent]);
    clearFixture(root); clearFixture(target);
}
static void checkTransferRejection(void) {
    NSError *error = nil;
    CHECK(!SGTranslationReadJSON([@"{\"x\":1,\"\\u0078\":2}" dataUsingEncoding:NSUTF8StringEncoding], &error) && error);
    for (NSString *bad in @[@"\\q", @"\\u12xz", @"\\uD800", @"\\uDFFF"]) {
        NSString *json = [NSString stringWithFormat:@"{\"value\":\"%@\"}", bad];
        error = nil;
        CHECK(!SGTranslationReadJSON([json dataUsingEncoding:NSUTF8StringEncoding], &error) &&
              [error.localizedDescription isEqualToString:@"Invalid JSON or duplicate keys."]);
    }
    CHECK([SGTranslationReadJSON([@"{\"value\":\"\\uD83D\\uDE03\"}" dataUsingEncoding:NSUTF8StringEncoding], nil)[@"value"] isEqual:@"😃"]);
    CHECK(!SGTranslationRecordKeyValid(@"../escape.json"));
    CHECK(!SGTranslationRecordKeyValid(@"a\\b.json"));
    CHECK(!SGTranslationEnvelopeValid(@{@"type":@"vitrine.saved-record", @"version":@YES, @"namespace":@"AI", @"key":@"a.json", @"lines":@{}, @"recovery":@NO}));
    NSURL *root = storageFixture(), *target = storageFixture();
    SGTranslationFiles *store = fixtureStore(root), *destination = fixtureStore(target);
    CHECK([store save:@{@"line":@"first"} space:@"Translations" key:@"first.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    CHECK([store save:@{@"line":@"second"} space:@"Translations" key:@"second.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    error = nil;
    NSArray *files = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:store error:&error];
    CHECK(files && !error);
    NSMutableData *damaged = [[NSData dataWithContentsOfURL:files.firstObject] mutableCopy];
    NSURL *alias = [target URLByAppendingPathComponent:@"alias.zip"];
    CHECK([NSFileManager.defaultManager createSymbolicLinkAtURL:alias withDestinationURL:files.firstObject error:nil]);
    CHECK(![SGTranslationTransfer stageURL:alias store:destination error:nil]);
    // Corrupt the later manifest payload, leaving ZIP structure intact.
    NSData *needle = [@"vitrine.saved-archive" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange range = [damaged rangeOfData:needle options:0 range:NSMakeRange(0, damaged.length)];
    CHECK(range.location != NSNotFound);
    ((uint8_t *)damaged.mutableBytes)[range.location] ^= 1;
    CHECK([damaged writeToURL:files.firstObject atomically:YES]);
    CHECK(![SGTranslationTransfer stageURL:files.firstObject store:destination error:&error] && error);
    CHECK(fixtureCount(destination) == 0);
    clearFixture([files.firstObject URLByDeletingLastPathComponent]);
    clearFixture(root); clearFixture(target);
}
static void checkPendingMetadata(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSURL *receipt = [store.root URLByAppendingPathComponent:@"TranslationState/import.json"];
    NSString *name = NSUUID.UUID.UUIDString;
    NSURL *directory = [[store.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:name];
    NSURL *manifest = [directory URLByAppendingPathComponent:@"manifest.json"];
    NSDictionary *record = SGTranslationEnvelope(@"AI", @"a.json", @{@"a":@"one"}, YES);
    NSString *key = SGTranslationRecoveryKey(record);
    CHECK([SGTranslationRecordIdentity(record) isEqual:[@"recovery/" stringByAppendingString:key]]);
    NSDictionary *base = @{@"version":@1, @"directory":name, @"authority":@0, @"replace":@NO, @"completed":@0};
    NSDictionary *item = @{@"file":@"0.json", @"namespace":@"AI", @"key":@"a.json", @"recovery":@YES};
    for (NSDictionary *fields in @[@{}, @{@"lines":@{}}, @{@"recoveryKey":@"invalid.json"},
                                   @{@"recoveryKey":@42}, @{@"recoveryKey":@"../escape.json"},
                                   @{@"recoveryKey":@"invalid"}, @{@"recovery":@1, @"recoveryKey":key},
                                   @{@"recovery":@NO, @"recoveryKey":key}]) {
        NSMutableDictionary *broken = [item mutableCopy];
        [broken addEntriesFromDictionary:fields];
        NSError *error = nil;
        CHECK(![store permitsImport:broken authority:@0 error:&error] && error);
        NSMutableDictionary *progress = [base mutableCopy];
        progress[@"records"] = @[broken];
        fixtureJSON(manifest, @[broken]);
        fixtureJSON(receipt, progress);
        error = nil;
        CHECK(![SGTranslationTransfer pendingStage:store error:&error] && error);
        [progress removeObjectForKey:@"records"];
        progress[@"version"] = @2;
        progress[@"count"] = @1;
        progress[@"sha256"] = SGDataSHA256([NSData dataWithContentsOfURL:manifest]);
        fixtureJSON(receipt, progress);
        error = nil;
        CHECK(![SGTranslationTransfer pendingStage:store error:&error] && error);
    }
    NSError *error = nil;
    NSDictionary *missingKey = @{@"namespace":@"AI", @"recovery":@NO};
    CHECK(![store permitsImport:missingKey authority:@0 error:&error] && error);
    NSMutableDictionary *valid = [item mutableCopy];
    valid[@"recoveryKey"] = key;
    CHECK([store permitsImport:valid authority:@0 error:nil]);
    fixtureJSON(manifest, @[valid]);
    NSMutableDictionary *progress = [base mutableCopy];
    progress[@"records"] = @[valid];
    for (NSDictionary *fields in @[@{@"version":@YES}, @{@"authority":@NO}, @{@"completed":@0.5},
                                   @{@"deleted":@NO}, @{@"replace":@1}, @{@"added":@(-1)}]) {
        NSMutableDictionary *broken = [progress mutableCopy];
        [broken addEntriesFromDictionary:fields];
        fixtureJSON(receipt, broken);
        error = nil;
        CHECK(![SGTranslationTransfer pendingStage:store error:&error] && error);
    }
    [progress removeObjectForKey:@"records"];
    progress[@"version"] = @2;
    progress[@"count"] = @1;
    progress[@"sha256"] = SGDataSHA256([NSData dataWithContentsOfURL:manifest]);
    fixtureJSON(receipt, progress);
    error = nil;
    CHECK([SGTranslationTransfer pendingStage:store error:&error] && !error);
    progress[@"count"] = @2;
    fixtureJSON(receipt, progress);
    CHECK(![SGTranslationTransfer pendingStage:store error:&error] && error);
    progress[@"count"] = @1;
    progress[@"sha256"] = SGDataSHA256([NSData data]);
    fixtureJSON(receipt, progress);
    error = nil;
    CHECK(![SGTranslationTransfer pendingStage:store error:&error] && error);
    clearFixture(root);
}
static void checkInterruptedDeleteAll(void) {
    for (NSNumber *version in @[@1, @2]) {
        NSURL *root = storageFixture();
        SGTranslationFiles *store = fixtureStore(root);
        NSURL *receipt = [store.root URLByAppendingPathComponent:@"TranslationState/import.json"];
        NSURL *input = [root URLByAppendingPathComponent:@"incoming.json"];
        NSDictionary *old = SGTranslationEnvelope(@"AI", @"old.json", @{@"x":@"deleted"}, NO);
        fixtureJSON(input, old);
        NSError *error = nil;
        NSDictionary *stage = [SGTranslationTransfer stageURL:input store:store error:&error];
        CHECK(stage && !error);
        NSURL *directory = [[store.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:stage[@"directory"]];
        NSMutableDictionary *pending = [stage mutableCopy];
        pending[@"replace"] = @NO;
        if ([version isEqual:@2]) {
            [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:^BOOL {
                return ![NSFileManager.defaultManager fileExistsAtPath:receipt.path];
            } error:&error];
            CHECK(error);
            error = nil;
            pending = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:receipt]
                options:NSJSONReadingMutableContainers error:&error];
            CHECK([pending[@"version"] isEqual:@2] && !error);
        } else fixtureJSON(receipt, pending);
        CHECK([SGTranslationTransfer pendingStage:store error:&error] && !error);
        CHECK([store removeRecords:@[] all:YES error:&error] && !error);
        // Recreate the old interruption window: v1 lost the directory, v2 only its manifest.
        if ([version isEqual:@2]) fixtureJSON([directory URLByAppendingPathComponent:@"0.json"], old);
        store = fixtureStore(root);
        NSMutableDictionary *broken = [pending mutableCopy];
        broken[@"completed"] = @NO;
        fixtureJSON(receipt, broken);
        CHECK(![SGTranslationTransfer pendingStage:store error:&error] && error);
        error = nil;
        fixtureJSON(receipt, pending);
        CHECK(![SGTranslationTransfer pendingStage:store error:&error] && !error);
        CHECK([SGTranslationTransfer reclaimStaging:store error:&error] && !error);
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:directory.path]);
        fixtureJSON(input, SGTranslationEnvelope(@"AI", @"new.json", @{@"x":@"fresh"}, NO));
        stage = [SGTranslationTransfer stageURL:input store:store error:&error];
        CHECK(stage && !error);
        NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:nil error:&error];
        CHECK([report[@"completed"] isEqual:@1] && !error);
        CHECK([[store read:@"AI" key:@"new.json" error:&error][@"x"] isEqual:@"fresh"] && !error);
        CHECK(![store read:@"AI" key:@"old.json" error:&error] && !error);
        clearFixture(root);
    }
}
static void checkRecoveryCancellation(void) {
    for (NSNumber *direct in @[@YES, @NO]) {
        NSURL *root = storageFixture();
        SGTranslationFiles *store = fixtureStore(root);
        NSURL *directory = [store.root URLByAppendingPathComponent:@"TranslationRecovery"];
        BOOL (^allowed)(void) = ^BOOL {
            return ![NSFileManager.defaultManager fileExistsAtPath:directory.path];
        };
        NSError *error = nil;
        if (direct.boolValue) {
            NSURL *input = [root URLByAppendingPathComponent:@"incoming.json"];
            fixtureJSON(input, SGTranslationEnvelope(@"AI", @"a.json", @{@"x":@"one"}, YES));
            NSDictionary *stage = [SGTranslationTransfer stageURL:input store:store error:&error];
            CHECK(stage && !error);
            NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:allowed error:&error];
            CHECK(error && [report[@"completed"] isEqual:@0]);
            CHECK([[[SGTranslationTransfer pendingStage:store error:nil] objectForKey:@"completed"] isEqual:@0]);
        } else {
            CHECK([store save:@{@"x":@"one"} space:@"AI" key:@"a.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
            CHECK(![store save:@{@"x":@"two"} space:@"AI" key:@"a.json" replace:YES preserveMissing:YES grandfather:NO allowed:allowed error:&error]);
            CHECK(error && [[store read:@"AI" key:@"a.json" error:nil][@"x"] isEqual:@"one"]);
        }
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory.path error:nil];
        CHECK(files && !files.count);
        clearFixture(root);
    }
}
static void checkLegacyImportResume(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSString *name = NSUUID.UUID.UUIDString;
    NSURL *directory = [[store.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:name];
    NSURL *receipt = [store.root URLByAppendingPathComponent:@"TranslationState/import.json"];
    NSDictionary *recovery = SGTranslationEnvelope(@"AI", @"b.json", @{@"b":@"two"}, YES);
    NSArray *records = @[@{@"file":@"0.json", @"key":@"a.json", @"namespace":@"AI", @"recovery":@NO},
                         @{@"file":@"1.json", @"key":@"b.json", @"namespace":@"AI", @"recovery":@YES,
                           @"recoveryKey":SGTranslationRecoveryKey(recovery)}];
    fixtureJSON([directory URLByAppendingPathComponent:@"1.json"], recovery);
    fixtureJSON(receipt, @{@"version":@1, @"directory":name, @"records":records, @"completed":@1, @"deleted":@1,
                           @"replace":@YES, @"authority":@0, @"added":@2, @"matching":@0, @"conflicts":@0});
    NSError *error = nil;
    NSDictionary *pending = [SGTranslationTransfer pendingStage:store error:&error];
    CHECK(!error && [pending[@"completed"] isEqual:@1]);
    NSDictionary *done = [SGTranslationTransfer applyStage:pending replace:YES store:store allowed:nil error:&error];
    CHECK(!error && [done[@"completed"] isEqual:@2] && [done[@"deleted"] isEqual:@1]);
    CHECK([fixtureRecords(store) isEqual:@[recovery]]);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:directory.path]);
    CHECK(![SGTranslationTransfer pendingStage:store error:&error] && !error);
    clearFixture(root);
}
static NSUInteger checkImportResume(NSUInteger count) {
    NSURL *root = storageFixture(), *target = storageFixture();
    SGTranslationFiles *source = fixtureStore(root), *destination = fixtureStore(target);
    for (NSUInteger i = 0; i < count; i++) {
        NSString *path = [NSString stringWithFormat:@"AI/%lu.json", (unsigned long)i];
        fixtureJSON([source.root URLByAppendingPathComponent:path], @{@"a":@"one"});
    }
    NSArray *files = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:source error:nil];
    NSDictionary *stage = [SGTranslationTransfer stageURL:files.firstObject store:destination error:nil];
    CHECK(stage);
    NSError *error = nil;
    NSURL *receipt = [destination.root URLByAppendingPathComponent:@"TranslationState/import.json"];
    NSDictionary *partial = [SGTranslationTransfer applyStage:stage replace:NO store:destination allowed:^BOOL {
        NSData *data = [NSData dataWithContentsOfURL:receipt];
        NSDictionary *progress = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        return [progress[@"completed"] unsignedIntegerValue] < 1;
    } error:&error];
    CHECK(error && fixtureCount(destination) == 1);
    CHECK([partial[@"completed"] integerValue] == 1);
    NSData *data = [NSData dataWithContentsOfURL:receipt];
    NSDictionary *compact = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    CHECK([compact[@"version"] isEqual:@2] && !compact[@"records"] && [compact[@"count"] unsignedIntegerValue] == count);
    NSUInteger before = accountingScans;
    destination.ceiling = 1;
    CHECK(![destination save:@{} space:@"AI" key:@"extra.json" replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    CHECK(accountingScans == before + 1);
    destination = fixtureStore(target);
    error = nil;
    NSDictionary *pending = [SGTranslationTransfer pendingStage:destination error:&error];
    CHECK(pending && !error && [pending[@"completed"] integerValue] == 1);
    NSDictionary *done = [SGTranslationTransfer applyStage:pending replace:NO store:destination allowed:nil error:&error];
    CHECK(!error && [done[@"completed"] unsignedIntegerValue] == count && fixtureCount(destination) == count);
    NSURL *directory = [[destination.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:stage[@"directory"]];
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:directory.path]);
    CHECK(![SGTranslationTransfer pendingStage:destination error:&error] && !error);
    clearFixture([files.firstObject URLByDeletingLastPathComponent]);
    clearFixture(root); clearFixture(target);
    return data.length;
}
static void checkImportAccounting(void) {
    NSURL *root = storageFixture(), *target = storageFixture();
    SGTranslationFiles *source = fixtureStore(root), *destination = fixtureStore(target);
    for (NSUInteger i = 0; i < 11; i++) {
        NSString *path = [NSString stringWithFormat:@"AI/item-%lu.json", (unsigned long)i];
        fixtureJSON([source.root URLByAppendingPathComponent:path], @{@"x":@"y"});
    }
    NSArray *files = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:source error:nil];
    CHECK(files.count == 1);
    NSDictionary *stage = [SGTranslationTransfer stageURL:files.firstObject store:destination error:nil];
    NSArray *items = stage[@"records"];
    CHECK(items.count == 11);
    NSURL *active = [destination.root URLByAppendingPathComponent:@"AI"];
    NSString *key = items.firstObject[@"key"];
    NSDictionary *old = @{@"x":@"a much longer local value"};
    fixtureJSON([active URLByAppendingPathComponent:key], old);
    NSDictionary *recovery = SGTranslationEnvelope(@"AI", key, old, YES);
    NSMutableDictionary *receipt = [stage mutableCopy];
    [receipt removeObjectForKey:@"records"];
    receipt[@"version"] = @2;
    receipt[@"count"] = @11;
    receipt[@"sha256"] = SGDataSHA256([NSData data]);
    receipt[@"replace"] = @YES;
    receipt[@"completed"] = @10;
    NSUInteger overhead = [NSJSONSerialization dataWithJSONObject:recovery options:0 error:nil].length +
        [NSJSONSerialization dataWithJSONObject:receipt options:0 error:nil].length;
    // Each {"x":"y"} is nine bytes. The tenth progress update adds one digit,
    // leaving the last record exactly one byte over the normal limit.
    const off_t ceiling = 512LL * 1024 * 1024;
    off_t padding = ceiling + 1 - overhead - 11 * 9;
    NSURL *filler = [destination.root URLByAppendingPathComponent:@"TranslationState/filler"];
    int fd = open(filler.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
    CHECK(fd >= 0 && ftruncate(fd, padding) == 0 && close(fd) == 0);
    NSUInteger before = accountingScans;
    NSError *error = nil;
    NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:YES store:destination allowed:nil error:&error];
    NSUInteger scans = accountingScans - before;
    CHECK(error && [report[@"completed"] isEqual:@10] && scans == 1);
    CHECK([fixtureStore(target) bytes:nil] == ceiling - 8);
    CHECK([fixtureRecords(destination) containsObject:recovery]);
    CHECK(truncate(filler.fileSystemRepresentation, padding - 1) == 0);
    NSDictionary *pending = [SGTranslationTransfer pendingStage:destination error:nil];
    CHECK([pending[@"completed"] isEqual:@10]);
    NSURL *last = [active URLByAppendingPathComponent:items.lastObject[@"key"]];
    flushFailureDirectory = active.path;
    flushFailureTarget = last.path;
    error = nil;
    [SGTranslationTransfer applyStage:pending replace:YES store:destination allowed:nil error:&error];
    flushFailureDirectory = flushFailureTarget = nil;
    CHECK(error.code == EIO && [NSFileManager.defaultManager fileExistsAtPath:last.path]);
    destination = fixtureStore(target);
    pending = [SGTranslationTransfer pendingStage:destination error:nil];
    CHECK([pending[@"completed"] isEqual:@10]);
    error = nil;
    report = [SGTranslationTransfer applyStage:pending replace:YES store:destination allowed:nil error:&error];
    CHECK(!error && [report[@"completed"] isEqual:@11]);
    NSDictionary *summary = [fixtureStore(target) summary:nil];
    CHECK([summary[@"count"] isEqual:@12] && [summary[@"bytes"] longLongValue] == ceiling);
    fprintf(stderr, "Import accounting: %lu scan, 10 commits before quota, %lld bytes after retry\n",
        (unsigned long)scans, [summary[@"bytes"] longLongValue]);
    clearFixture([files.firstObject URLByDeletingLastPathComponent]);
    clearFixture(root); clearFixture(target);
}
static void checkDeletedImportAuthority(void) {
    NSURL *sourceRoot = storageFixture(), *targetRoot = storageFixture();
    SGTranslationFiles *source = fixtureStore(sourceRoot), *target = fixtureStore(targetRoot);
    CHECK([source save:@{@"a":@"first"} space:@"AI" key:@"a.json" replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    CHECK([source save:@{@"b":@"second"} space:@"AI" key:@"b.json" replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    NSArray *files = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:source error:nil];
    NSDictionary *stage = [SGTranslationTransfer stageURL:files.firstObject store:target error:nil];
    CHECK(stage);
    NSURL *receipt = [target.root URLByAppendingPathComponent:@"TranslationState/import.json"];
    NSError *error = nil;
    [SGTranslationTransfer applyStage:stage replace:NO store:target allowed:^BOOL {
        NSData *data = [NSData dataWithContentsOfURL:receipt];
        NSDictionary *progress = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        return [progress[@"completed"] unsignedIntegerValue] < 1;
    } error:&error];
    CHECK(error);
    NSDictionary *deleted = stage[@"records"][1];
    CHECK([target removeRecords:@[deleted] all:NO error:nil]);
    target = fixtureStore(targetRoot); error = nil;
    NSDictionary *pending = [SGTranslationTransfer pendingStage:target error:&error];
    NSDictionary *done = [SGTranslationTransfer applyStage:pending replace:NO store:target allowed:^BOOL { return YES; } error:&error];
    CHECK(!error && [done[@"deleted"] integerValue] == 1);
    CHECK(![target read:deleted[@"namespace"] key:deleted[@"key"] error:nil] && fixtureCount(target) == 1);
    clearFixture([files.firstObject URLByDeletingLastPathComponent]);
    clearFixture(sourceRoot); clearFixture(targetRoot);
}
static void checkUncertainCommitRetry(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store save:@{@"line":@"old"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    flushFailureDirectory = [store.root URLByAppendingPathComponent:@"Translations"].URLByResolvingSymlinksInPath.path;
    flushFailureTarget = [store.root URLByAppendingPathComponent:@"Translations/song.json"].path;
    flushFailureContents = @{@"line":@"new"};
    NSError *first = nil, *retry = nil;
    BOOL saved = [store save:@{@"line":@"new"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:&first];
    BOOL retried = [store save:@{@"line":@"new"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:&retry];
    flushFailureDirectory = flushFailureTarget = nil; flushFailureContents = nil;
    CHECK(!saved && first && !retried && retry);
    CHECK([store save:@{@"line":@"new"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    CHECK([[fixtureStore(root) read:@"Translations" key:@"song.json" error:nil][@"line"] isEqual:@"new"]);
    clearFixture(root);
}
static void checkDirectoryLinkDurability(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store prepare:nil]);
    flushFailureDirectory = store.root.URLByResolvingSymlinksInPath.path;
    flushFailureTarget = [store.root URLByAppendingPathComponent:@"Translations"].path;
    NSError *error = nil;
    BOOL saved = [store save:@{@"line":@"new"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:&error];
    flushFailureDirectory = flushFailureTarget = nil;
    CHECK(!saved && error);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:[store.root URLByAppendingPathComponent:@"Translations/song.json"].path]);
    CHECK([store save:@{@"line":@"new"} space:@"Translations" key:@"song.json" replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    clearFixture(root);
}
static void checkImportTraversal(void) {
    NSURL *root = storageFixture();
    // Independent Python zipfile fixture: a valid envelope/manifest with a traversal entry.
    NSString *encoded = @"UEsDBBQAAAAAAHBybF3IMp1rhQAAAIUAAAAOAAAALi4vZXNjYXBlLmpzb257InR5cGUiOiJ2aXRyaW5lLnNhdmVkLXJlY29yZCIsInZlcnNpb24iOjEsIm5hbWVzcGFjZSI6IlRyYW5zbGF0aW9ucyIsImtleSI6ImEua28uanNvbiIsImxpbmVzIjp7ImxpbmUiOiJpbmNvbWluZyJ9LCJyZWNvdmVyeSI6ZmFsc2V9UEsDBBQAAAAAAHBybF1kuMakngAAAJ4AAAANAAAAbWFuaWZlc3QuanNvbnsidHlwZSI6InZpdHJpbmUuc2F2ZWQtYXJjaGl2ZSIsInZlcnNpb24iOjEsInJlY29yZHMiOlt7Im5hbWUiOiIuLi9lc2NhcGUuanNvbiIsInNoYTI1NiI6Ijc2OWE5MTQ5MDljMzAwMjEzZTU2ZWUxODZlZjlkYjQ3NWM1NzU0OWY1YTg0YTc2MTBkZjU5OTk1YmNmNTEzZjcifV19UEsBAhQDFAAAAAAAcHJsXcgynWuFAAAAhQAAAA4AAAAAAAAAAAAAAIABAAAAAC4uL2VzY2FwZS5qc29uUEsBAhQDFAAAAAAAcHJsXWS4xqSeAAAAngAAAA0AAAAAAAAAAAAAAIABsQAAAG1hbmlmZXN0Lmpzb25QSwUGAAAAAAIAAgB3AAAAegEAAAAA";
    NSURL *url = [root URLByAppendingPathComponent:@"traversal.zip"];
    CHECK([[[NSData alloc] initWithBase64EncodedString:encoded options:0] writeToURL:url atomically:YES]);
    SGTranslationFiles *store = fixtureStore(root);
    NSError *error = nil;
    CHECK(![SGTranslationTransfer stageURL:url store:store error:&error] && error);
    CHECK(fixtureCount(store) == 0);
    clearFixture(root);
}
static void checkImportDuplicateIdentity(void) {
    NSURL *root = storageFixture();
    // The distinct ZIP names and matching manifest both identify the same saved record.
    NSString *encoded = @"UEsDBBQAAAAAAHBybF3IMp1rhQAAAIUAAAAGAAAAYS5qc29ueyJ0eXBlIjoidml0cmluZS5zYXZlZC1yZWNvcmQiLCJ2ZXJzaW9uIjoxLCJuYW1lc3BhY2UiOiJUcmFuc2xhdGlvbnMiLCJrZXkiOiJhLmtvLmpzb24iLCJsaW5lcyI6eyJsaW5lIjoiaW5jb21pbmcifSwicmVjb3ZlcnkiOmZhbHNlfVBLAwQUAAAAAABwcmxdyDKda4UAAACFAAAABgAAAGIuanNvbnsidHlwZSI6InZpdHJpbmUuc2F2ZWQtcmVjb3JkIiwidmVyc2lvbiI6MSwibmFtZXNwYWNlIjoiVHJhbnNsYXRpb25zIiwia2V5IjoiYS5rby5qc29uIiwibGluZXMiOnsibGluZSI6ImluY29taW5nIn0sInJlY292ZXJ5IjpmYWxzZX1QSwMEFAAAAAAAcHJsXVBshCD0AAAA9AAAAA0AAABtYW5pZmVzdC5qc29ueyJ0eXBlIjoidml0cmluZS5zYXZlZC1hcmNoaXZlIiwidmVyc2lvbiI6MSwicmVjb3JkcyI6W3sibmFtZSI6ImEuanNvbiIsInNoYTI1NiI6Ijc2OWE5MTQ5MDljMzAwMjEzZTU2ZWUxODZlZjlkYjQ3NWM1NzU0OWY1YTg0YTc2MTBkZjU5OTk1YmNmNTEzZjcifSx7Im5hbWUiOiJiLmpzb24iLCJzaGEyNTYiOiI3NjlhOTE0OTA5YzMwMDIxM2U1NmVlMTg2ZWY5ZGI0NzVjNTc1NDlmNWE4NGE3NjEwZGY1OTk5NWJjZjUxM2Y3In1dfVBLAQIUAxQAAAAAAHBybF3IMp1rhQAAAIUAAAAGAAAAAAAAAAAAAACAAQAAAABhLmpzb25QSwECFAMUAAAAAABwcmxdyDKda4UAAACFAAAABgAAAAAAAAAAAAAAgAGpAAAAYi5qc29uUEsBAhQDFAAAAAAAcHJsXVBshCD0AAAA9AAAAA0AAAAAAAAAAAAAAIABUgEAAG1hbmlmZXN0Lmpzb25QSwUGAAAAAAMAAwCjAAAAcQIAAAAA";
    NSURL *url = [root URLByAppendingPathComponent:@"duplicate.zip"];
    CHECK([[[NSData alloc] initWithBase64EncodedString:encoded options:0] writeToURL:url atomically:YES]);
    SGTranslationFiles *store = fixtureStore(root);
    NSError *error = nil;
    CHECK(![SGTranslationTransfer stageURL:url store:store error:&error] && error);
    CHECK(fixtureCount(store) == 0);
    clearFixture(root);
}
static void checkImportFilesystemAliases(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store prepare:nil]);
    NSNumber *caseSensitive = nil;
    CHECK([store.root getResourceValue:&caseSensitive forKey:NSURLVolumeSupportsCaseSensitiveNamesKey error:nil]);
    NSMutableArray *pairs = [NSMutableArray arrayWithObject:@[@"caf\u00e9.json", @"cafe\u0301.json"]];
    if (!caseSensitive.boolValue) [pairs addObject:@[@"Song.json", @"song.json"]];
    for (NSArray *pair in pairs) {
        NSDictionary *first = SGTranslationEnvelope(@"Translations", pair[0], @{@"line":@"local"}, NO);
        NSDictionary *second = SGTranslationEnvelope(@"Translations", pair[1], @{@"line":@"incoming"}, NO);
        NSArray *files = [SGTranslationTransfer exportRecords:@[first, second]
            sessionRecords:@{SGTranslationRecordIdentity(first):first, SGTranslationRecordIdentity(second):second}
            store:store error:nil];
        CHECK(files.count == 1);
        NSError *error = nil;
        CHECK(![SGTranslationTransfer stageURL:files[0] store:store error:&error] && error);
        CHECK(fixtureCount(store) == 0);
        clearFixture([files[0] URLByDeletingLastPathComponent]);
        CHECK([store save:first[@"lines"] space:@"Translations" key:pair[0] replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
        NSURL *incoming = [root URLByAppendingPathComponent:@"incoming.json"];
        __block NSString *storedKey = nil;
        CHECK([store enumerateRecords:^BOOL(NSDictionary *record, NSError **problem) {
            CHECK(!storedKey);
            storedKey = record[@"key"];
            return YES;
        } includeRecovery:YES error:nil]);
        CHECK(storedKey);
        NSData *storedBytes = [storedKey dataUsingEncoding:NSUTF8StringEncoding];
        NSString *alias = [storedBytes isEqual:[pair[0] dataUsingEncoding:NSUTF8StringEncoding]] ? pair[1] : pair[0];
        CHECK(![storedBytes isEqual:[alias dataUsingEncoding:NSUTF8StringEncoding]]);
        fixtureJSON(incoming, SGTranslationEnvelope(@"Translations", alias, @{@"line":@"incoming"}, NO)); error = nil;
        CHECK(![SGTranslationTransfer stageURL:incoming store:store error:&error] && error);
        CHECK([[store read:@"Translations" key:storedKey error:nil][@"line"] isEqual:@"local"]);
        CHECK([store removeRecords:@[first] all:NO error:nil]);
    }
    clearFixture(root);
}
static void checkImportAliasAfterPreview(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSURL *incoming = [root URLByAppendingPathComponent:@"incoming.json"];
    fixtureJSON(incoming, SGTranslationEnvelope(@"Translations", @"caf\u00e9.ko.json", @{@"line":@"incoming"}, NO));
    NSDictionary *stage = [SGTranslationTransfer stageURL:incoming store:store error:nil];
    CHECK(stage);
    CHECK([store save:@{@"line":@"local"} space:@"Translations" key:@"cafe\u0301.ko.json"
        replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    NSError *error = nil;
    NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:nil error:&error];
    CHECK(error && [report[@"completed"] integerValue] == 0);
    store = fixtureStore(root); error = nil;
    stage = [SGTranslationTransfer pendingStage:store error:&error];
    CHECK(stage && !error);
    report = [SGTranslationTransfer applyStage:stage replace:YES store:store allowed:nil error:&error];
    CHECK(error && [report[@"completed"] integerValue] == 0);
    CHECK([[store read:@"Translations" key:@"cafe\u0301.ko.json" error:nil][@"line"] isEqual:@"local"]);
    clearFixture(root);
}
static void checkRecoveryAliasRoundTrip(void) {
    NSURL *sourceRoot = storageFixture(), *targetRoot = storageFixture();
    SGTranslationFiles *source = fixtureStore(sourceRoot), *target = fixtureStore(targetRoot);
    CHECK([source save:@{@"line":@"previous"} space:@"Translations" key:@"caf\u00e9.json"
        replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    CHECK([source save:@{@"line":@"current"} space:@"Translations" key:@"caf\u00e9.json"
        replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    NSArray *files = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:source error:nil];
    CHECK(files.count == 1);
    NSError *error = nil;
    NSDictionary *stage = [SGTranslationTransfer stageURL:files[0] store:target error:&error];
    CHECK(stage && !error);
    NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:NO store:target allowed:nil error:&error];
    CHECK(!error && [report[@"completed"] integerValue] == 2);
    CHECK([[target read:@"Translations" key:@"cafe\u0301.json" error:nil][@"line"] isEqual:@"current"]);
    BOOL recovered = NO;
    for (NSDictionary *record in fixtureRecords(target)) if ([record[@"recovery"] boolValue])
        recovered = [record[@"lines"][@"line"] isEqual:@"previous"];
    CHECK(recovered);
    clearFixture([files[0] URLByDeletingLastPathComponent]);
    clearFixture(sourceRoot); clearFixture(targetRoot);
}
static void checkImportIgnoresRecoveryBodies(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store prepare:nil]);
    NSURL *recovery = [store.root URLByAppendingPathComponent:
        @"TranslationRecovery/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.json"];
    fixtureJSON(recovery, @[@"not a recovery envelope"]);
    NSURL *url = [root URLByAppendingPathComponent:@"incoming.json"];
    fixtureJSON(url, SGTranslationEnvelope(@"Translations", @"independent.json", @{@"line":@"imported"}, NO));
    NSError *error = nil;
    NSDictionary *stage = [SGTranslationTransfer stageURL:url store:store error:&error];
    CHECK(stage && !error);
    NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:nil error:&error];
    CHECK(!error && [report[@"completed"] integerValue] == 1);
    CHECK([[store read:@"Translations" key:@"independent.json" error:nil][@"line"] isEqual:@"imported"]);
    CHECK([NSFileManager.defaultManager fileExistsAtPath:recovery.path]);
    clearFixture(root);
}
static void checkImportAliasLookupBound(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    for (NSUInteger i = 0; i < 100; i++) {
        CHECK(([store save:@{@"local":@"kept"} space:@"Translations"
            key:[NSString stringWithFormat:@"record-%lu.json", (unsigned long)i]
            replace:NO preserveMissing:YES grandfather:NO allowed:nil error:nil]));
    }
    NSURL *url = [root URLByAppendingPathComponent:@"incoming.json"];
    fixtureJSON(url, SGTranslationEnvelope(@"Translations", @"record-0.json", @{@"incoming":@"added"}, NO));
    largestAliasLookup = 0;
    NSError *error = nil;
    NSDictionary *stage = [SGTranslationTransfer stageURL:url store:store error:&error];
    CHECK(stage && !error);
    NSURL *receipt = [store.root URLByAppendingPathComponent:@"TranslationState/import.json"];
    NSDictionary *report = [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:^BOOL {
        return ![NSFileManager.defaultManager fileExistsAtPath:receipt.path];
    } error:&error];
    CHECK(error && [report[@"completed"] integerValue] == 0);
    store = fixtureStore(root); error = nil;
    stage = [SGTranslationTransfer pendingStage:store error:&error];
    CHECK(stage && !error);
    report = [SGTranslationTransfer applyStage:stage replace:NO store:store allowed:nil error:&error];
    CHECK(!error && [report[@"completed"] integerValue] == 1);
    CHECK(largestAliasLookup == 1);
    CHECK(([[store read:@"Translations" key:@"record-0.json" error:nil] isEqual:@{@"local":@"kept", @"incoming":@"added"}]));
    clearFixture(root);
    largestAliasLookup = 0;
}
static void checkImportStagingLifecycle(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    NSURL *incoming = [root URLByAppendingPathComponent:@"incoming.json"];
    fixtureJSON(incoming, SGTranslationEnvelope(@"AI", @"opaque.json", @{@"line":@"kept"}, NO));
    NSDictionary *first = [SGTranslationTransfer stageURL:incoming store:store error:nil];
    CHECK(first);
    NSURL *staging = [store.root URLByAppendingPathComponent:@"TranslationImports"];
    NSDictionary *replacement = [SGTranslationTransfer stageURL:incoming store:store error:nil];
    CHECK(replacement);
    NSArray *remaining = [NSFileManager.defaultManager contentsOfDirectoryAtPath:staging.path error:nil];
    CHECK(remaining.count == 1 && [remaining[0] isEqual:replacement[@"directory"]]);
    CHECK([SGTranslationTransfer discardStage:replacement store:store error:nil]);
    CHECK([NSFileManager.defaultManager contentsOfDirectoryAtPath:staging.path error:nil].count == 0);
    CHECK([SGTranslationTransfer stageURL:incoming store:store error:nil]);
    CHECK([SGTranslationTransfer reclaimStaging:fixtureStore(root) error:nil]);
    CHECK([NSFileManager.defaultManager contentsOfDirectoryAtPath:staging.path error:nil].count == 0);
    clearFixture(root);
}
static void checkSessionExportUnavailableStore(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([@"unavailable" writeToURL:store.root atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    NSDictionary *record = SGTranslationEnvelope(@"AI", @"opaque.json", @{@"line":@"session answer"}, NO);
    NSDictionary *session = @{SGTranslationRecordIdentity(record):record};
    NSError *error = nil;
    NSArray *files = [SGTranslationTransfer exportRecords:@[record] sessionRecords:session store:store error:&error];
    CHECK(files.count == 1 && !error);
    NSDictionary *exported = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:files[0]] options:0 error:nil];
    CHECK([exported[@"lines"][@"line"] isEqual:@"session answer"]);
    clearFixture([files[0] URLByDeletingLastPathComponent]);
    CHECK(![SGTranslationTransfer exportRecords:nil sessionRecords:session store:store error:&error] && error);
    clearFixture(root);
}
static uint32_t fixtureWord(const uint8_t *bytes) {
    return bytes[0] | ((uint32_t)bytes[1] << 8) | ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24);
}
static void fixturePutWord(uint8_t *bytes, uint32_t value) {
    for (NSUInteger i = 0; i < 4; i++) bytes[i] = (uint8_t)(value >> (i * 8));
}
static void rejectZIP(NSURL *url, NSData *data) {
    CHECK([data writeToURL:url atomically:YES]);
    NSError *error = nil;
    CHECK(!SGTranslationReadTransfer(url, ^BOOL(NSString *name, NSData *body) { return YES; }, &error) && error);
}
static void checkZIPBoundaries(void) {
    NSURL *root = storageFixture();
    NSURL *url = [root URLByAppendingPathComponent:@"input.zip"];
    const uint8_t deflated[] = {0xcb, 0x48, 0xcd, 0xc9, 0xc9, 0x07, 0x00};
    const char name[] = "x.json";
    NSUInteger body = 30 + strlen(name), central = body + sizeof(deflated), end = central + 46 + strlen(name);
    NSMutableData *zip = [NSMutableData dataWithLength:end + 22];
    uint8_t *bytes = zip.mutableBytes;
    fixturePutWord(bytes, 0x04034b50);
    bytes[4] = 20;
    bytes[8] = 8;
    fixturePutWord(bytes + 14, 0x3610a686);
    bytes[18] = sizeof(deflated);
    bytes[22] = 5;
    bytes[26] = strlen(name);
    memcpy(bytes + 30, name, strlen(name));
    memcpy(bytes + body, deflated, sizeof(deflated));
    fixturePutWord(bytes + central, 0x02014b50);
    bytes[central + 4] = 20;
    memcpy(bytes + central + 6, bytes + 4, 26);
    memcpy(bytes + central + 46, name, strlen(name));
    fixturePutWord(bytes + end, 0x06054b50);
    bytes[end + 8] = bytes[end + 10] = 1;
    fixturePutWord(bytes + end + 12, (uint32_t)(end - central));
    fixturePutWord(bytes + end + 16, (uint32_t)central);
    CHECK([zip writeToURL:url atomically:YES]);
    __block NSData *decoded = nil;
    NSError *error = nil;
    CHECK(SGTranslationReadTransfer(url, ^BOOL(NSString *entry, NSData *data) {
        decoded = data;
        return [entry isEqual:@"x.json"];
    }, &error));
    CHECK(!error && [decoded isEqual:[@"hello" dataUsingEncoding:NSUTF8StringEncoding]]);
    rejectZIP(url, [zip subdataWithRange:NSMakeRange(0, zip.length - 1)]);
    for (NSNumber *offset in @[@(end), @30, @(body), @(central + 42)]) {
        NSMutableData *bad = [zip mutableCopy];
        ((uint8_t *)bad.mutableBytes)[offset.unsignedIntegerValue] ^= 4;
        rejectZIP(url, bad);
    }
    NSMutableData *crc = [zip mutableCopy];
    ((uint8_t *)crc.mutableBytes)[14] ^= 1;
    ((uint8_t *)crc.mutableBytes)[central + 16] ^= 1;
    rejectZIP(url, crc);
    NSMutableData *gap = [zip mutableCopy];
    [gap replaceBytesInRange:NSMakeRange(central, 0) withBytes:" " length:1];
    fixturePutWord((uint8_t *)gap.mutableBytes + end + 1 + 16, (uint32_t)central + 1);
    rejectZIP(url, gap);
    NSMutableData *empty = [NSMutableData dataWithLength:22];
    fixturePutWord(empty.mutableBytes, 0x06054b50);
    rejectZIP(url, empty);
    bytes[end + 9] = bytes[end + 11] = 0xff;
    rejectZIP(url, zip);
    CHECK(truncate(url.fileSystemRepresentation, SGTranslationTransferBytes + 1) == 0);
    error = nil;
    CHECK(!SGTranslationReadTransfer(url, ^BOOL(NSString *entry, NSData *data) { return YES; }, &error) && error);
    clearFixture(root);
}
static void checkImportExpansionBound(void) {
    NSURL *root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    for (NSUInteger i = 0; i < 31; i++) {
        NSString *key = [NSString stringWithFormat:@"entry-%lu.json", (unsigned long)i];
        CHECK([store save:@{@"line":@"small"} space:@"Translations" key:key replace:YES preserveMissing:YES grandfather:NO allowed:nil error:nil]);
    }
    NSArray *files = [SGTranslationTransfer exportRecords:nil sessionRecords:@{} store:store error:nil];
    CHECK(files.count == 1);
    NSMutableData *data = [[NSData dataWithContentsOfURL:files[0]] mutableCopy];
    uint8_t *bytes = data.mutableBytes;
    NSUInteger end = data.length - 22, central = fixtureWord(bytes + end + 16);
    CHECK(fixtureWord(bytes + end) == 0x06054b50 && (bytes[end + 10] | (bytes[end + 11] << 8)) == 32);
    NSMutableData *overlap = [data mutableCopy];
    uint8_t *headers = overlap.mutableBytes;
    uint32_t length = fixtureWord(headers + central + 20) + 1;
    fixturePutWord(headers + central + 20, length);
    fixturePutWord(headers + fixtureWord(headers + central + 42) + 18, length);
    rejectZIP(files[0], overlap);
    for (NSUInteger i = 0; i < 32; i++) {
        CHECK(central + 46 <= data.length && fixtureWord(bytes + central) == 0x02014b50);
        NSUInteger local = fixtureWord(bytes + central + 42);
        CHECK(local + 30 <= data.length);
        // Individually permitted claims whose aggregate must be refused before inflation.
        fixturePutWord(bytes + central + 24, 9 * 1024 * 1024);
        fixturePutWord(bytes + local + 22, 9 * 1024 * 1024);
        central += 46 + (bytes[central + 28] | (bytes[central + 29] << 8));
    }
    CHECK([data writeToURL:files[0] atomically:YES]);
    NSError *error = nil;
    CHECK(![SGTranslationTransfer stageURL:files[0] store:store error:&error]);
    CHECK([error.localizedDescription isEqual:@"Expanded translation archive exceeds 256 MiB."]);
    CHECK(fixtureCount(store) == 31);
    clearFixture([files[0] URLByDeletingLastPathComponent]); clearFixture(root);
}
static void checkSaveCompletionFailure(void) {
    SGLyricsDeleteSavedTranslations();
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
    lines[0].translationMade = YES; lines[0].translation = @"previous";
    __block BOOL completed = NO;
    SGLyricsSaveTranslationWithCompletion(@"completion-failure", @"ko", lines, ^(BOOL durable, NSError *error) {
        CHECK(durable && !error); completed = YES;
    });
    waitFor(^BOOL { return completed; });
    completed = NO;
    SGLyricsSavedTracks(@[@"completion-failure", @"absent"], @"ko", ^(NSSet *saved) {
        CHECK(NSThread.isMainThread && [saved isEqual:[NSSet setWithObject:@"completion-failure"]]);
        completed = YES;
    });
    waitFor(^BOOL { return completed; });
    completed = NO;
    SGLyricsSavedTracks(@[@"completion-failure"], @"en", ^(NSSet *saved) {
        CHECK(saved && !saved.count);
        completed = YES;
    });
    waitFor(^BOOL { return completed; });
    NSURL *blocked = [SGLyricsTestCacheRoot() URLByAppendingPathComponent:@"TranslationRecovery"];
    CHECK([@"not a directory" writeToURL:blocked atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    lines[0].translation = @"visible but unsaved"; completed = NO;
    SGLyricsSaveTranslationWithCompletion(@"completion-failure", @"ko", lines, ^(BOOL durable, NSError *error) {
        CHECK(!durable && error); completed = YES;
    });
    waitFor(^BOOL { return completed; });
    NSURL *file = [SGLyricsTestCacheRoot() URLByAppendingPathComponent:@"Translations/completion-failure.ko.json"];
    NSDictionary *disk = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:file] options:0 error:nil];
    CHECK([disk[@"line"] isEqual:@"previous"]);
    NSArray<SGKaraokeLine *> *visible = aiLines(@[@"line"]);
    SGLyricsSyncSavedTranslation(@"completion-failure", @"ko", visible);
    CHECK([visible[0].translation isEqual:@"visible but unsaved"]);
    completed = NO;
    SGLyricsSaveTranslationWithCompletion(@"unsaved-only", @"ko", lines, ^(BOOL durable, NSError *error) {
        CHECK(!durable && error);
        SGLyricsSavedTracks(@[@"unsaved-only"], @"ko", ^(NSSet *saved) {
            CHECK([saved containsObject:@"unsaved-only"]);
            completed = YES;
        });
    });
    waitFor(^BOOL { return completed; });
    SGLyricsDeleteSavedTranslations();
}
static void checkRestoreOverUnsaved(void) {
    for (NSNumber *ai in @[@NO, @YES]) {
        SGLyricsDeleteSavedTranslations();
        NSString *track = @"restore-unsaved", *space = ai.boolValue ? @"AI" : @"Translations";
        NSURL *root = SGLyricsTestCacheRoot(), *folder = [root URLByAppendingPathComponent:space];
        NSURL *copies = [root URLByAppendingPathComponent:@"TranslationRecovery"];
        void (^save)(NSString *, BOOL) = ^(NSString *value, BOOL durable) {
            __block BOOL finished = NO;
            void (^done)(BOOL, NSError *) = ^(BOOL ok, NSError *error) {
                CHECK(ok == durable && (error == nil) == durable);
                finished = YES;
            };
            if (ai.boolValue) SGLyricsSaveAIWithCompletion(@"notes", track, @"ko", @{@"line":value}, done);
            else {
                NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
                lines[0].translationMade = YES; lines[0].translation = value;
                SGLyricsSaveTranslationWithCompletion(track, @"ko", lines, done);
            }
            waitFor(^BOOL { return finished; });
            SGLyricsSavedAI(@"notes", @"barrier", @"ko");
        };
        NSString *(^read)(void) = ^NSString *{
            if (ai.boolValue) return SGLyricsSavedAI(@"notes", track, @"ko")[@"line"];
            NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
            SGLyricsSyncSavedTranslation(track, @"ko", lines);
            return lines[0].translation;
        };
        save(@"disk", YES);
        NSURL *file = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil].firstObject;
        CHECK(file);
        CHECK([@"not a directory" writeToURL:copies atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        save(@"unsaved", NO);
        CHECK([NSFileManager.defaultManager removeItemAtURL:copies error:nil]);
        NSDictionary *selected = SGTranslationEnvelope(space, file.lastPathComponent, @{@"line":@"restored"}, YES);
        fixtureJSON([copies URLByAppendingPathComponent:SGTranslationRecoveryKey(selected)], selected);
        NSDictionary *descriptor = SGTranslationRecordDescriptor(selected, 0);
        NSDictionary *displaced = SGTranslationEnvelope(space, file.lastPathComponent, @{@"line":@"unsaved"}, YES);
        NSURL *backupURL = [copies URLByAppendingPathComponent:SGTranslationRecoveryKey(displaced)];
        flushFailureDirectory = copies.path; flushFailureTarget = backupURL.path;
        __block BOOL finished = NO;
        SGSavedRestore(descriptor, ^(NSError *error) { CHECK(error); finished = YES; });
        waitFor(^BOOL { return finished; });
        CHECK([read() isEqual:@"unsaved"]);
        CHECK([[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:file] options:0 error:nil][@"line"] isEqual:@"disk"]);

        // Fail the final directory flush after rename: only the unsaved map can still serve this answer.
        flushFailureDirectory = folder.path; flushFailureTarget = file.path; flushFailureContents = selected[@"lines"];
        finished = NO;
        SGSavedRestore(descriptor, ^(NSError *error) { CHECK(error); finished = YES; });
        waitFor(^BOOL { return finished; });
        CHECK([read() isEqual:@"unsaved"]);
        flushFailureDirectory = flushFailureTarget = nil; flushFailureContents = nil;
        finished = NO;
        SGSavedRestore(descriptor, ^(NSError *error) { CHECK(!error); finished = YES; });
        waitFor(^BOOL { return finished; });
        CHECK([read() isEqual:@"restored"]);
        NSData *backup = [NSData dataWithContentsOfURL:backupURL];
        CHECK(backup && [[NSJSONSerialization JSONObjectWithData:backup options:0 error:nil] isEqual:displaced]);
        finished = NO;
        SGSavedRetry(^(NSError *error) { CHECK(!error); finished = YES; });
        waitFor(^BOOL { return finished; });
        NSData *disk = [NSData dataWithContentsOfURL:file];
        CHECK(disk && [[NSJSONSerialization JSONObjectWithData:disk options:0 error:nil] isEqual:selected[@"lines"]]);
    }
    SGLyricsDeleteSavedTranslations();
}

static SGRAutoTranslated holdAutomaticTranslation(NSString *track, NSArray *lines) {
    NSUInteger revision = SGRAutoTranslationClaim(track, @"ko", lines);
    CHECK(revision);
    __block SGRAutoTranslated held;
    SGRTranslateLyrics(lines, track, @"ko", revision,
        ^(NSArray *sent, NSString *song, NSString *target, SGRAutoTranslated progress, SGRAutoTranslated done) {
            held = [done copy];
        }, nil, nil);
    CHECK(held);
    return held;
}

static void checkLibraryTranslationScope(void) {
    SGLyricsDeleteSavedTranslations();
    NSString *previous = testLanguage;
    testLanguage = @"ko";
    testPlayingTrack = @"playing";
    SGRAutoTranslationSettingsChanged();
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"first"]);
    SGRAutoTranslated held = holdAutomaticTranslation(testPlayingTrack, lines);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __block SGLyricsLibraryChange change = SGLyricsLibraryRefresh;
    id observer = [center addObserverForName:SGLyricsAIResultDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        CHECK(NSThread.isMainThread && !note.object);
        change = [note.userInfo[SGLyricsLibraryChangeKey] integerValue];
    }];
    NSURL *root = storageFixture(), *file = [root URLByAppendingPathComponent:@"other.json"];
    NSDictionary *other = SGTranslationEnvelope(@"Translations", @"playing.en.json", @{@"line":@"other language"}, NO);
    fixtureJSON(file, other);
    __block BOOL finished = NO;
    SGSavedImport(file, NO, YES, ^(NSDictionary *report, NSError *error) { CHECK(report && !error); finished = YES; });
    waitFor(^BOOL { return finished; });
    finished = NO;
    SGSavedImport(file, NO, NO, ^(NSDictionary *report, NSError *error) { CHECK(report && !error); finished = YES; });
    waitFor(^BOOL { return finished; });
    CHECK(change == SGLyricsLibraryImport && SGRTranslationJobRunning(testPlayingTrack, @"ko"));
    clearFixture(root);
    finished = NO;
    SGSavedRetry(^(NSError *error) { CHECK(!error); finished = YES; });
    waitFor(^BOOL { return finished; });
    CHECK(change == SGLyricsLibraryRetry && SGRTranslationJobRunning(testPlayingTrack, @"ko"));
    NSDictionary *copy = SGTranslationEnvelope(@"Translations", @"other.ko.json", @{@"line":@"other song"}, YES);
    NSURL *copies = [SGLyricsTestCacheRoot() URLByAppendingPathComponent:@"TranslationRecovery"];
    fixtureJSON([copies URLByAppendingPathComponent:SGTranslationRecoveryKey(copy)], copy);
    finished = NO;
    SGSavedRestore(SGTranslationRecordDescriptor(copy, 0), ^(NSError *error) { CHECK(!error); finished = YES; });
    waitFor(^BOOL { return finished; });
    CHECK(change == SGLyricsLibraryRestore && SGRTranslationJobRunning(testPlayingTrack, @"ko"));
    NSDictionary *history = SGTranslationEnvelope(@"Translations", @"playing.ko.json", @{@"line":@"old"}, YES);
    fixtureJSON([copies URLByAppendingPathComponent:SGTranslationRecoveryKey(history)], history);
    finished = NO;
    SGSavedRemove(@[other, SGTranslationRecordDescriptor(history, 0)], NO, ^(NSError *error) { CHECK(!error); finished = YES; });
    waitFor(^BOOL { return finished; });
    CHECK(change == SGLyricsLibraryRemove);
    held(@[@"live answer"], nil);
    CHECK([lines[0].translation isEqual:@"live answer"]);

    for (NSNumber *all in @[@NO, @YES]) {
        if (all.boolValue) testPlayingTrack = @"second-song";
        lines = aiLines(@[@"next"]);
        held = holdAutomaticTranslation(testPlayingTrack, lines);
        finished = NO;
        SGSavedRemove(all.boolValue ? @[] : @[SGTranslationEnvelope(@"Translations", @"playing.ko.json", @{}, NO)],
                      all.boolValue, ^(NSError *error) { CHECK(!error); finished = YES; });
        waitFor(^BOOL { return finished; });
        CHECK(change == (all.boolValue ? SGLyricsLibraryDeleteAll : SGLyricsLibraryRemove));
        held(@[@"stale answer"], nil);
        CHECK(!lines[0].translation && !SGRAutoTranslationClaim(testPlayingTrack, @"ko", aiLines(@[@"new source"])));
    }
    [center removeObserver:observer];
    testLanguage = previous; testPlayingTrack = nil;
    SGRAutoTranslationSettingsChanged();
}

static void checkAIDeletionReadInvalidation(void) {
    SGLyricsDeleteSavedTranslations();
    SGLyricsSaveAI(@"notes", @"old-read", @"ko", @{@"line":@"old"});
    __block BOOL finished = NO;
    SGLyricsLoadSavedAI(@"notes", @"old-read", @"ko", ^(NSDictionary *answer, NSError *error) {
        CHECK(!answer && !error); finished = YES;
    });
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    SGLyricsDeleteSavedTranslations();
    waitFor(^BOOL { return finished; });
}
static void checkAIUnrelatedSaveRead(void) {
    SGLyricsDeleteSavedTranslations();
    SGLyricsSaveAI(@"notes", @"reading-A", @"ko", @{@"line":@"answer A"});
    __block BOOL finished = NO;
    SGLyricsLoadSavedAI(@"notes", @"reading-A", @"ko", ^(NSDictionary *answer, NSError *error) {
        CHECK(!error && [answer[@"line"] isEqual:@"answer A"]); finished = YES;
    });
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    SGLyricsSaveAI(@"notes", @"writing-B", @"ko", @{@"line":@"answer B"});
    waitFor(^BOOL { return finished; });
    SGLyricsDeleteSavedTranslations();
}
static void checkAIUnavailableStorage(void) {
    SGLyricsDeleteSavedTranslations();
    SGLyricsSaveAI(@"notes", @"unavailable-A", @"ko", @{@"line":@"saved note"});
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    NSURL *fixture = storageFixture(), *backup = [fixture URLByAppendingPathComponent:@"AI"];
    NSURL *folder = [SGLyricsTestCacheRoot() URLByAppendingPathComponent:@"AI"];
    CHECK([NSFileManager.defaultManager moveItemAtURL:folder toURL:backup error:nil]);
    CHECK([@"unavailable" writeToURL:folder atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    SGLyricsAIForgotten();
    CHECK(!SGLyricsAIValues(@"notes", @"unavailable-A", @"ko"));
    NSUInteger before = aiRequests;
    NSString *problem = nil;
    CHECK(!askAI(SGLyricsAIClaude, @"unavailable-A", @[@"line"], YES, &problem) && problem.length);
    CHECK(aiRequests == before);
    CHECK([NSFileManager.defaultManager removeItemAtURL:folder error:nil]);
    CHECK([NSFileManager.defaultManager moveItemAtURL:backup toURL:folder error:nil]);
    waitFor(^BOOL { return [SGLyricsAIValues(@"notes", @"unavailable-A", @"ko")[@"line"] isEqual:@"saved note"]; });
    problem = nil;
    CHECK(([askAI(SGLyricsAIClaude, @"unavailable-A", @[@"line"], YES, &problem) isEqual:@[@"saved note"]]));
    CHECK(!problem && aiRequests == before);
    clearFixture(fixture);
    SGLyricsDeleteSavedTranslations();
}
static void checkWarmAIReadPreparesOnce(void) {
    SGLyricsDeleteSavedTranslations();
    __block BOOL saved = NO;
    SGLyricsSaveAIWithCompletion(@"notes", @"warm-read", @"ko", @{@"line":@"saved note"}, ^(BOOL ok, NSError *error) {
        CHECK(ok && !error); saved = YES;
    });
    // The save enqueues its summary before completing; drain it before measuring the lookup.
    waitFor(^BOOL { return saved; });
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    NSUInteger before = flushCount;
    CHECK([SGLyricsSavedAI(@"notes", @"warm-read", @"ko")[@"line"] isEqual:@"saved note"]);
    CHECK(flushCount - before == 0);
    before = flushCount;
    CHECK(!SGLyricsSavedAI(@"notes", @"warm-missing", @"ko"));
    CHECK(flushCount - before == 0);
    SGLyricsDeleteSavedTranslations();
}
static void checkImportedReadInvalidation(void) {
    for (NSNumber *ai in @[@NO, @YES]) {
        SGLyricsDeleteSavedTranslations();
        NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]), *visible = aiLines(@[@"line"]);
        lines[0].translationMade = YES; lines[0].translation = @"old";
        if (ai.boolValue) SGLyricsSaveAI(@"notes", @"import-read", @"ko", @{@"line":@"old"});
        else SGLyricsSaveTranslation(@"import-read", @"ko", lines);
        SGLyricsSavedAI(@"notes", @"barrier", @"ko");
        NSString *space = ai.boolValue ? @"AI" : @"Translations";
        NSURL *folder = [SGLyricsTestCacheRoot() URLByAppendingPathComponent:space];
        NSURL *active = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil].firstObject;
        CHECK(active);
        NSURL *fixture = storageFixture(), *url = [fixture URLByAppendingPathComponent:@"incoming.json"];
        fixtureJSON(url, SGTranslationEnvelope(space, active.lastPathComponent, @{@"line":@"imported"}, NO));
        __block BOOL previewed = NO, loaded = NO, imported = NO;
        SGSavedImport(url, YES, YES, ^(NSDictionary *report, NSError *error) { CHECK(report && !error); previewed = YES; });
        waitFor(^BOOL { return previewed; });
        if (ai.boolValue) SGLyricsLoadSavedAI(@"notes", @"import-read", @"ko", ^(NSDictionary *answer, NSError *error) {
            CHECK(!error && [answer[@"line"] isEqual:@"imported"]); loaded = YES;
        });
        else SGLyricsLoadTranslation(@"import-read", @"ko", visible, ^BOOL { return YES; }, ^{
            CHECK([visible[0].translation isEqual:@"imported"]); loaded = YES;
        });
        SGLyricsSavedAI(@"notes", @"barrier", @"ko");
        SGSavedImport(url, YES, NO, ^(NSDictionary *report, NSError *error) {
            CHECK(!error && [report[@"completed"] integerValue] == 1); imported = YES;
        });
        waitFor(^BOOL { return loaded && imported; });
        if (ai.boolValue) CHECK([SGLyricsSavedAI(@"notes", @"import-read", @"ko")[@"line"] isEqual:@"imported"]);
        clearFixture(fixture);
    }
    SGLyricsDeleteSavedTranslations();
}
static void checkAsyncTranslationDeletion(void) {
    SGLyricsDeleteSavedTranslations();
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
    lines[0].translationMade = YES; lines[0].translation = @"saved";
    SGLyricsSaveTranslation(@"async-delete", @"ko", lines);
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    NSUInteger token = SGLyricsBeginTranslation(@"async-delete", @"ko");
    storeEntered = dispatch_semaphore_create(0);
    storeRelease = dispatch_semaphore_create(0);
    holdStore = YES;
    __block BOOL heartbeat = NO, finished = NO;
    SGLyricsDeleteTranslationWithCompletion(@"async-delete", @"ko", ^(NSError *error) {
        CHECK(NSThread.isMainThread && heartbeat && !error); finished = YES;
    });
    CHECK(!SGLyricsTranslationIsCurrent(@"async-delete", @"ko", token));
    CHECK(dispatch_semaphore_wait(storeEntered, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)) == 0);
    dispatch_async(dispatch_get_main_queue(), ^{ heartbeat = YES; dispatch_semaphore_signal(storeRelease); });
    waitFor(^BOOL { return finished; });
    SGLyricsSyncSavedTranslation(@"async-delete", @"ko", lines);
    CHECK(!lines[0].translation);
    SGLyricsDeleteSavedTranslations();
}
static void checkPreviewSurvivesUnlock(void) {
    SGLyricsDeleteSavedTranslations();
    NSURL *root = storageFixture(), *url = [root URLByAppendingPathComponent:@"incoming.json"];
    fixtureJSON(url, SGTranslationEnvelope(@"Translations", @"unlock-preview.ko.json", @{@"line":@"imported"}, NO));
    __block BOOL previewed = NO, imported = NO;
    SGSavedImport(url, NO, YES, ^(NSDictionary *report, NSError *error) { CHECK(report && !error); previewed = YES; });
    waitFor(^BOOL { return previewed; });
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationProtectedDataDidBecomeAvailable object:nil];
    SGSavedImport(url, NO, NO, ^(NSDictionary *report, NSError *error) {
        CHECK(!error && [report[@"completed"] integerValue] == 1); imported = YES;
    });
    waitFor(^BOOL { return imported; });
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
    SGLyricsSavedAI(@"notes", @"barrier", @"ko"); // Drain import's queued summary before measuring the lookup.
    NSUInteger before = flushCount;
    SGLyricsSyncSavedTranslation(@"unlock-preview", @"ko", lines);
    CHECK(flushCount - before == 0);
    CHECK([lines[0].translation isEqual:@"imported"]);
    before = flushCount;
    SGLyricsSyncSavedTranslation(@"missing-preview", @"ko", lines);
    CHECK(flushCount - before == 0 && !lines[0].translation);
    clearFixture(root);
    SGLyricsDeleteSavedTranslations();
}
// An individual delete leaves files in the pre-rename cache. APFS accepts
// either spelling, but a cold lookup must use the enumerated tombstone.
static void checkColdDeletedAlias(void) {
    NSURL *root = storageFixture();
    NSURL *active = [root URLByAppendingPathComponent:@"Support"];
    NSURL *cache = [root URLByAppendingPathComponent:@"Retrine"];
    NSURL *legacy = [root URLByAppendingPathComponent:@"Vitrine/Translations/caf\u00e9.ko.json"];
    fixtureJSON(legacy, @{@"line":@"deleted"});
    SGTranslationFiles *store = [[SGTranslationFiles alloc] initWithRoot:active renamedCache:cache];
    CHECK([store migrate:nil]);
    NSArray *records = fixtureRecords(store);
    CHECK(records.count == 1 && [store removeRecords:records all:NO error:nil]);
    NSString *key = records.firstObject[@"key"];
    NSString *alias = key.decomposedStringWithCanonicalMapping;
    if ([key compare:alias options:NSLiteralSearch] == NSOrderedSame) alias = key.precomposedStringWithCanonicalMapping;
    CHECK([key compare:alias options:NSLiteralSearch] != NSOrderedSame);
    CHECK([NSFileManager.defaultManager fileExistsAtPath:[legacy.URLByDeletingLastPathComponent URLByAppendingPathComponent:alias].path]);
    store = [[SGTranslationFiles alloc] initWithRoot:active renamedCache:cache];
    CHECK([store migrateSpace:@"Translations" key:alias error:nil]);
    CHECK(![store read:@"Translations" key:alias error:nil]);
    // On a case-insensitive volume this spelling also opens the very same file.
    NSString *caseAlias = [alias stringByReplacingOccurrencesOfString:@"caf" withString:@"Caf"];
    if ([NSFileManager.defaultManager fileExistsAtPath:[legacy.URLByDeletingLastPathComponent URLByAppendingPathComponent:caseAlias].path]) {
        CHECK([store migrateSpace:@"Translations" key:caseAlias error:nil]);
        CHECK(![store read:@"Translations" key:caseAlias error:nil]);
    }
    clearFixture(root);
}

// SGSavedRecords delivers its callback before it enqueues refreshSummary on the
// serial store queue. Let the listing finish enqueueing, then let the summary
// finish prepare: (which can recreate TranslationState). Empty-key reads are
// synchronous queue barriers that do not open or create anything on disk.
static void drainListingBeforeFixtureChange(void) {
    SGLyricsSavedAI(@"notes", @"", @"ko");
    SGLyricsSavedAI(@"notes", @"", @"ko");
}

static void checkColdReadFailure(void) {
    NSURL *root = SGLyricsTestCacheRoot();
    fixtureJSON([root URLByAppendingPathComponent:@"Legacy/Translations/broken.ko.json"], @[@"invalid legacy map"]);
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
    lines[0].translationMade = YES;
    lines[0].translation = @"on screen";
    __block BOOL finished = NO;
    SGLyricsLoadTranslation(@"broken", @"ko", lines, ^BOOL { return YES; }, ^{ finished = YES; });
    waitFor(^BOOL { return finished; });
    CHECK(lines[0].translationMade && [lines[0].translation isEqual:@"on screen"]);
    // The full maintenance scheduled behind the read must finish before teardown.
    finished = NO;
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *stats, NSString *warning) {
        CHECK(warning.length); finished = YES;
    });
    waitFor(^BOOL { return finished; });
    drainListingBeforeFixtureChange();
    clearFixture(root);
}

// The first delivery includes same-key legacy lines even while migration of the
// rest of the library is held. Listing afterwards must see the whole library.
static void checkFirstRecordRead(void) {
    NSURL *root = SGLyricsTestCacheRoot();
    fixtureJSON([root URLByAppendingPathComponent:@"Translations/first.ko.json"], @{@"a":@"primary"});
    fixtureJSON([root URLByAppendingPathComponent:@"Legacy/Translations/first.ko.json"], @{@"a":@"conflict", @"b":@"legacy"});
    fixtureJSON([root URLByAppendingPathComponent:@"Legacy/Translations/other.ko.json"], @{@"c":@"other"});
    dispatch_semaphore_t delivered = dispatch_semaphore_create(0);
    Method method = class_getInstanceMethod(SGTranslationFiles.class, @selector(migrate:));
    IMP original = method_getImplementation(method);
    IMP gated = imp_implementationWithBlock(^BOOL(SGTranslationFiles *store, NSError **error) {
        CHECK(!dispatch_semaphore_wait(delivered, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)));
        return ((BOOL (*)(id, SEL, NSError **))original)(store, @selector(migrate:), error);
    });
    method_setImplementation(method, gated);
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"a", @"b"]);
    __block BOOL loaded = NO, listed = NO;
    SGLyricsLoadTranslation(@"first", @"ko", lines, ^BOOL { return YES; }, ^{
        CHECK([lines[0].translation isEqual:@"primary"] && [lines[1].translation isEqual:@"legacy"]);
        dispatch_semaphore_signal(delivered);
        loaded = YES;
    });
    waitFor(^BOOL { return loaded; });
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *stats, NSString *warning) {
        CHECK(!warning && records.count == 3); // first, its recovery, and other
        listed = YES;
    });
    waitFor(^BOOL { return listed; });
    drainListingBeforeFixtureChange();
    method_setImplementation(method, original);
    imp_removeBlock(gated);
    clearFixture(root);
}
// Runs in its own process before anything opens the store: a failed startup pass leaves abandoned
// import stages, and the next maintenance chance must still reclaim them.
static void checkStartupReclaimRetry(void) {
    NSURL *root = SGLyricsTestCacheRoot();
    CHECK([[NSData data] writeToURL:root options:0 error:nil]);
    __block BOOL listed = NO;
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) { CHECK(warning.length); listed = YES; });
    waitFor(^BOOL { return listed; });
    drainListingBeforeFixtureChange();
    CHECK([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
    NSURL *abandoned = [[root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:abandoned withIntermediateDirectories:YES attributes:nil error:nil]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationProtectedDataDidBecomeAvailable object:nil];
    listed = NO;
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) { CHECK(!warning); listed = YES; });
    waitFor(^BOOL { return listed; });
    drainListingBeforeFixtureChange();
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:abandoned.path]);
    clearFixture(root);
}
static void checkStartupUnlock(void) {
    // Only substitute the OS base directory. SGDataRoot still inspects, renames and caches it.
    NSURL *base = storageFixture();
    Method directories = class_getInstanceMethod(NSFileManager.defaultManager.class, @selector(URLsForDirectory:inDomains:));
    IMP original = method_getImplementation(directories);
    IMP isolated = imp_implementationWithBlock(^NSArray *(NSFileManager *fm, NSSearchPathDirectory directory, NSSearchPathDomainMask domain) {
        if (directory == NSApplicationSupportDirectory) return @[base];
        return ((NSArray *(*)(id, SEL, NSSearchPathDirectory, NSSearchPathDomainMask))original)(fm, @selector(URLsForDirectory:inDomains:), directory, domain);
    });
    method_setImplementation(directories, isolated);
    NSURL *root = [base URLByAppendingPathComponent:@"Retrine"];
    NSURL *legacy = [base URLByAppendingPathComponent:@"Vitrine/Legacy/Translations/early.ko.json"];
    fixtureJSON(legacy, @{@"line":@"migrated"});
    NSString *orphan = [@"TranslationImports" stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:[[base URLByAppendingPathComponent:@"Vitrine"] URLByAppendingPathComponent:orphan]
        withIntermediateDirectories:YES attributes:nil error:nil]);
    __block BOOL listed = NO;
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) {
        CHECK(warning.length && !records.count); listed = YES;
    });
    waitFor(^BOOL { return listed; });
    CHECK([NSFileManager.defaultManager fileExistsAtPath:legacy.path]);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:root.path]);
    launched = !getenv("SG_TEST_LOCKED_LAUNCH");
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidFinishLaunchingNotification object:nil];
    if (!launched) {
        listed = NO;
        SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) {
            CHECK(warning.length && !records.count); listed = YES;
        });
        waitFor(^BOOL { return listed; });
        CHECK([NSFileManager.defaultManager fileExistsAtPath:legacy.path]);
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationProtectedDataDidBecomeAvailable object:nil];
    }
    listed = NO;
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) {
        CHECK(!warning && records.count == 1); listed = YES;
    });
    waitFor(^BOOL { return listed; });
    drainListingBeforeFixtureChange();
    method_setImplementation(directories, original);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:[root URLByAppendingPathComponent:orphan].path]);
    imp_removeBlock(isolated);
    clearFixture(base);
}
static void checkMigrationWarningPersists(void) {
    SGLyricsDeleteSavedTranslations();
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    CHECK([NSFileManager.defaultManager removeItemAtURL:SGLyricsTestCacheRoot() error:nil]);
    NSURL *legacy = [SGLyricsTestCacheRoot() URLByAppendingPathComponent:@"Legacy/Translations/unresolved.ko.json"];
    fixtureJSON(legacy, @[@"invalid mapping"]);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationProtectedDataDidBecomeAvailable object:nil];
    for (NSUInteger i = 0; i < 2; i++) {
        __block BOOL finished = NO;
        SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) {
            CHECK(summary && [summary[@"count"] integerValue] == 0 && warning.length);
            finished = YES;
        });
        waitFor(^BOOL { return finished; });
    }
    fixtureJSON(legacy, @{@"line":@"migrated"});
    __block BOOL retried = NO, inspected = NO;
    SGSavedRetry(^(NSError *error) { CHECK(!error); retried = YES; });
    waitFor(^BOOL { return retried; });
    SGSavedRecords(nil, ^(NSArray *records, NSString *next, NSDictionary *summary, NSString *warning) {
        CHECK(!warning && [summary[@"count"] integerValue] == 1); inspected = YES;
    });
    waitFor(^BOOL { return inspected; });
    NSArray<SGKaraokeLine *> *lines = aiLines(@[@"line"]);
    SGLyricsSyncSavedTranslation(@"unresolved", @"ko", lines);
    CHECK([lines[0].translation isEqual:@"migrated"]);
    SGLyricsDeleteSavedTranslations();
}
static void checkManagementPagination(void) {
    SGLyricsDeleteSavedTranslations();
    for (NSUInteger i = 0; i < 205; i++) SGLyricsSaveAI(@"notes", [NSString stringWithFormat:@"page-%lu", (unsigned long)i], @"ko", @{@"line":@"kept"});
    SGLyricsSavedAI(@"notes", @"barrier", @"ko");
    NSMutableSet *seen = [NSMutableSet set];
    NSString *cursor = nil;
    NSUInteger pages = 0;
    do {
        __block BOOL completed = NO;
        __block NSString *next = nil;
        SGSavedRecords(cursor, ^(NSArray *records, NSString *after, NSDictionary *summary, NSString *warning) {
            CHECK(!warning && [summary[@"count"] integerValue] == 205);
            CHECK(records.count == (pages < 2 ? 100 : 5));
            for (NSDictionary *record in records) {
                CHECK(![seen containsObject:record[@"key"]]);
                [seen addObject:record[@"key"]];
            }
            next = after; completed = YES;
        });
        waitFor(^BOOL { return completed; });
        cursor = next; pages++;
    } while (cursor);
    CHECK(pages == 3 && seen.count == 205);
    SGLyricsDeleteSavedTranslations();
}
static void checkDurableStorage(void) {
    // Startup maintenance can be the first reader, before main services queued work.
    NSURL *root = storageFixture();
    __block BOOL prepared;
    dispatch_group_t startup = dispatch_group_create();
    dispatch_group_async(startup, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        prepared = [fixtureStore(root) prepare:NULL];
    });
    dispatch_group_wait(startup, DISPATCH_TIME_FOREVER);
    clearFixture(root);
    CHECK(prepared);
    root = storageFixture();
    SGTranslationFiles *store = fixtureStore(root);
    CHECK([store prepare:nil]);
    flushFailureDirectory = [store.root URLByAppendingPathComponent:@"TranslationState"].path;
    flushFailureTarget = [store.root URLByAppendingPathComponent:@"TranslationState/state.json"].path;
    BOOL removed = [store removeRecords:@[] all:YES error:nil];
    flushFailureDirectory = flushFailureTarget = nil;
    NSNumber *version = [store importAuthority:nil];
    clearFixture(root);
    CHECK(!removed && [version isEqual:@1]);
    checkStorageLifecycle();
    checkPrepareIdentity();
    checkPendingReclamation();
    checkStorageRetention();
    checkMigrationResume();
    checkMigrationConflict();
    checkDeletionSuppression();
    checkDeleteAllPreviousCache();
    checkStoreAdmission();
    checkTransferMerge();
    checkTransferRejection();
    checkPendingMetadata();
    checkInterruptedDeleteAll();
    checkRecoveryCancellation();
    checkLegacyImportResume();
    NSUInteger smallReceipt = checkImportResume(2);
    CHECK(checkImportResume(64) == smallReceipt + 2);
    checkImportAccounting();
    checkDeletedImportAuthority();
    checkUncertainCommitRetry();
    checkDirectoryLinkDurability();
    checkImportTraversal();
    checkImportDuplicateIdentity();
    checkImportFilesystemAliases();
    checkImportAliasAfterPreview();
    checkRecoveryAliasRoundTrip();
    checkImportIgnoresRecoveryBodies();
    checkImportAliasLookupBound();
    checkImportStagingLifecycle();
    checkSessionExportUnavailableStore();
    checkZIPBoundaries();
    checkImportExpansionBound();
    checkSaveCompletionFailure();
    checkRestoreOverUnsaved();
    checkLibraryTranslationScope();
    checkAIDeletionReadInvalidation();
    checkAIUnrelatedSaveRead();
    checkAIUnavailableStorage();
    checkWarmAIReadPreparesOnce();
    checkImportedReadInvalidation();
    checkAsyncTranslationDeletion();
    checkPreviewSurvivesUnlock();
    checkMigrationWarningPersists();
    checkManagementPagination();
    puts("Durable JSON storage: retention, migration, recovery, suppression, admission and transfers passed");
}
