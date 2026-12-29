#import "SGTranslationTransfer.h"
#import "SGTranslationFiles+Import.h"
#import "SGTranslationZIP.h"
#import "SGTranslationStage.h"
#import "Core/SGFileHash.h"
#import <sys/stat.h>

static BOOL bad(NSError **error) {
    if (error) *error = SGTranslationStorageError(@"Invalid or unsupported translation archive.");
    return NO;
}
static NSString *identity(NSDictionary *record) {
    return SGTranslationRecordIdentity(record);
}
static NSString *filenameIdentity(NSDictionary *record, BOOL caseSensitive) {
    NSString *key = [record[@"key"] precomposedStringWithCanonicalMapping];
    if (!caseSensitive) key = [key stringByFoldingWithOptions:NSCaseInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    return [record[@"namespace"] stringByAppendingFormat:@"/%@", key];
}
static BOOL acceptsFilename(NSString *incoming, NSString *existing, NSError **error) {
    return !existing || [incoming compare:existing options:NSLiteralSearch] == NSOrderedSame || bad(error);
}
static NSMutableDictionary *destinationAliases(SGTranslationFiles *store, NSSet<NSString *> *targets, BOOL caseSensitive, NSError **error) {
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    BOOL ok = [store enumerateRecords:^BOOL(NSDictionary *existing, NSError **problem) {
        NSString *identity = filenameIdentity(existing, caseSensitive);
        if (![targets containsObject:identity]) return YES;
        if (!acceptsFilename(existing[@"key"], aliases[identity], problem)) return NO;
        aliases[identity] = existing[@"key"];
        return YES;
    } includeRecovery:NO error:error];
#ifdef SG_LYRICS_TEST_STORE
    extern void SGLyricsTestAliasLookupSize(NSUInteger);
    SGLyricsTestAliasLookupSize(aliases.count);
#endif
    return ok ? aliases : nil;
}

@implementation SGTranslationTransfer
+ (BOOL)discardStage:(NSDictionary *)stage store:(SGTranslationFiles *)store error:(NSError **)error {
    if (!stage) return YES;
    NSString *name = stage[@"directory"];
    if (![name isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:name]) return bad(error);
    NSError *failure = nil;
    NSDictionary *pending = [self pendingStage:store error:&failure];
    if (failure) { if (error) *error = failure; return NO; }
    if ([pending[@"directory"] isEqual:name]) return bad(error);
    NSURL *directory = [[store.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:name];
    struct stat st;
    if (lstat(directory.fileSystemRepresentation, &st) != 0) {
        if (errno == ENOENT) return YES;
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }
    return [NSFileManager.defaultManager removeItemAtURL:directory error:error];
}
+ (BOOL)reclaimStaging:(SGTranslationFiles *)store error:(NSError **)error {
    __block NSError *failure = nil;
    NSDictionary *pending = [self pendingStage:store error:&failure];
    if (failure) { if (error) *error = failure; return NO; }
    NSURL *root = [store.root URLByAppendingPathComponent:@"TranslationImports"];
    struct stat st;
    if (lstat(root.fileSystemRepresentation, &st) != 0) {
        if (errno == ENOENT) return YES;
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }
    if (!S_ISDIR(st.st_mode)) return bad(error);
    NSDirectoryEnumerator *entries = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:nil
        options:NSDirectoryEnumerationSkipsSubdirectoryDescendants errorHandler:^BOOL(NSURL *url, NSError *problem) { failure = problem; return NO; }];
    for (;;) { @autoreleasepool {
        NSURL *entry = [entries nextObject];
        if (!entry || failure) break;
        if ([entry.lastPathComponent isEqual:pending[@"directory"]]) continue;
        if (![self discardStage:@{@"directory":entry.lastPathComponent} store:store error:&failure]) break;
    }}
    if (failure && error) *error = failure;
    return !failure;
}
+ (NSDictionary *)pendingStage:(SGTranslationFiles *)store error:(NSError **)error {
    return SGTranslationPendingStage(store, error);
}
+ (NSArray<NSURL *> *)exportRecords:(NSArray<NSDictionary *> *)selection sessionRecords:(NSDictionary<NSString *, NSDictionary *> *)sessionRecords
                             store:(SGTranslationFiles *)store error:(NSError **)error {
    BOOL sessionOnly = selection.count > 0;
    NSMutableSet *selected = [NSMutableSet set];
    for (NSDictionary *record in selection) {
        NSString *key = identity(record);
        if (!key) { bad(error); return nil; }
        if (!sessionRecords[key]) sessionOnly = NO;
        [selected addObject:key];
    }
    NSURL *directory = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:NO attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:error]) return nil;
    NSURL *snapshot = [directory URLByAppendingPathComponent:@"snapshot"];
    if (![NSFileManager.defaultManager createDirectoryAtURL:snapshot withIntermediateDirectories:NO attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:error]) {
        NSError *cleanup = nil;
        [NSFileManager.defaultManager removeItemAtURL:directory error:&cleanup];
        if (cleanup && error) *error = cleanup;
        return nil;
    }
    BOOL (^selectedRecord)(NSDictionary *) = ^BOOL(NSDictionary *record) { return !selection || [selected containsObject:identity(record)]; };
    BOOL (^keep)(NSDictionary *, NSError **) = ^BOOL(NSDictionary *record, NSError **failure) {
        if (!SGTranslationEnvelopeValid(record)) return bad(failure);
        NSString *name = [SGDataSHA256([identity(record) dataUsingEncoding:NSUTF8StringEncoding]) stringByAppendingString:@".json"];
        return [store writeJSON:record to:[snapshot URLByAppendingPathComponent:name] grandfather:YES allowed:nil error:failure];
    };
    NSError *failure = nil;
    BOOL ok = sessionOnly || [store enumerateRecords:^BOOL(NSDictionary *descriptor, NSError **problem) {
        if (!selectedRecord(descriptor)) return YES;
        NSDictionary *record = [store record:descriptor error:problem];
        if (!record) {
            if (problem) *problem = SGTranslationStorageError([@"Could not export saved record: " stringByAppendingString:identity(descriptor)]);
            return NO;
        }
        if (sessionRecords[identity(record)]) {
            if (!selection && ![record[@"recovery"] boolValue])
                return keep(SGTranslationEnvelope(record[@"namespace"], record[@"key"], record[@"lines"], YES), problem);
            return YES;
        }
        return keep(record, problem);
    } includeRecovery:YES error:&failure];
    if (ok) for (NSDictionary *record in sessionRecords.allValues) {
        @autoreleasepool { if (selectedRecord(record)) ok = keep(record, &failure); }
        if (!ok) break;
    }
    // The executor keeps this disk snapshot consistent with saves/imports/deletes. Only
    // one record body and one bounded ZIP volume's directory are retained in memory.
    __block NSError *enumerationError = nil;
    NSDirectoryEnumerator *enumerator = ok ? [NSFileManager.defaultManager enumeratorAtURL:snapshot includingPropertiesForKeys:nil
        options:NSDirectoryEnumerationSkipsSubdirectoryDescendants errorHandler:^BOOL(NSURL *url, NSError *problem) {
            enumerationError = problem; return NO;
        }] : nil;
    NSMutableArray *files = [NSMutableArray array], *part = [NSMutableArray array];
    NSUInteger bytes = 0;
    for (;;) {
      @autoreleasepool {
        NSURL *file = [enumerator nextObject];
        if (!file) break;
        NSNumber *size = nil;
        ok = [file getResourceValue:&size forKey:NSURLFileSizeKey error:&failure] && size.unsignedLongLongValue <= SGTranslationRecordBytes;
        NSData *data = ok ? [NSData dataWithContentsOfURL:file options:0 error:&failure] : nil;
        if (!data) { ok = NO; break; }
        if (part.count && (part.count >= SGTranslationTransferEntries - 1 || bytes + data.length > SGTranslationTransferBytes - SGTranslationRecordBytes)) {
            NSURL *url = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@"translations-%lu.zip", (unsigned long)files.count + 1]];
            if (!SGTranslationWriteZIP(part, url, &failure)) { ok = NO; break; }
            [files addObject:url]; [part removeAllObjects]; bytes = 0;
        }
        [part addObject:@{@"url":file, @"name":file.lastPathComponent, @"sha256":SGDataSHA256(data)}];
        bytes += data.length;
      }
    }
    if (enumerationError) { failure = enumerationError; ok = NO; }
    if (ok && !part.count) ok = bad(&failure);
    if (ok) {
        BOOL single = !files.count && part.count == 1;
        NSURL *url = [directory URLByAppendingPathComponent:single ? @"translation.json" :
            [NSString stringWithFormat:@"translations-%lu.zip", (unsigned long)files.count + 1]];
        if (single) {
            NSData *data = [NSData dataWithContentsOfURL:part[0][@"url"] options:0 error:&failure];
            id record = data ? SGTranslationReadJSON(data, &failure) : nil;
            ok = record && [store writeJSON:record to:url grandfather:YES allowed:nil error:&failure];
        } else ok = SGTranslationWriteZIP(part, url, &failure);
        if (ok) [files addObject:url];
    }
    NSError *cleanup = nil;
    if (![NSFileManager.defaultManager removeItemAtURL:ok ? snapshot : directory error:&cleanup]) { failure = cleanup; ok = NO; }
    if (!ok && error) *error = [NSError errorWithDomain:@"Retrine.TranslationStorage" code:1 userInfo:@{
        NSLocalizedDescriptionKey:selection ? (failure.localizedDescription ?: @"Could not write export.") :
            [NSString stringWithFormat:@"Full export could not read all records in %@: %@", store.root.path, failure.localizedDescription ?: @"Export failed."],
        NSUnderlyingErrorKey:failure ?: SGTranslationStorageError(@"Could not write export.")}];
    return ok ? files : nil;
}
+ (NSDictionary *)stageURL:(NSURL *)url store:(SGTranslationFiles *)store error:(NSError **)error {
    if (![store prepare:error]) return nil;
    if (![self reclaimStaging:store error:error]) return nil;
    NSNumber *authority = [store importAuthority:error];
    if (!authority) return nil;
    NSError *pendingError = nil;
    if ([self pendingStage:store error:&pendingError]) {
        if (error) *error = SGTranslationStorageError(@"Resume the interrupted import before starting another.");
        return nil;
    }
    if (pendingError) { if (error) *error = pendingError; return nil; }
    NSURL *directory = [[store.root URLByAppendingPathComponent:@"TranslationImports"] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSMutableArray *records = [NSMutableArray array];
    NSMutableSet *identities = [NSMutableSet set];
    NSMutableDictionary *digests = [NSMutableDictionary dictionary];
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    NSNumber *caseSensitive = nil;
    if (![store.root getResourceValue:&caseSensitive forKey:NSURLVolumeSupportsCaseSensitiveNamesKey error:error] || !caseSensitive) return nil;
    __block NSUInteger stagedBytes = 0;
    __block NSDictionary *manifest = nil;
    __block NSError *failure = nil;
    BOOL archive = ![url.pathExtension.lowercaseString isEqual:@"json"];
    BOOL ok = SGTranslationReadTransfer(url, ^BOOL(NSString *name, NSData *data) {
        id record = SGTranslationReadJSON(data, &failure);
        if ([name isEqual:@"manifest.json"] && archive) {
            if (![record isKindOfClass:NSDictionary.class] || record[@"records"] == nil) return bad(&failure);
            manifest = record; return YES;
        }
        if (!SGTranslationEnvelopeValid(record) || [identities containsObject:identity(record)]) return bad(&failure);
        if (![record[@"recovery"] boolValue]) {
            NSString *alias = filenameIdentity(record, caseSensitive.boolValue);
            if (!acceptsFilename(record[@"key"], aliases[alias], &failure)) return NO;
            aliases[alias] = record[@"key"];
        }
        [identities addObject:identity(record)];
        digests[name] = SGDataSHA256(data);
        NSDictionary *item = SGTranslationStageDescriptor(record, records.count);
        NSData *canonical = [NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:&failure];
        if (!canonical || canonical.length > SGTranslationTransferBytes - stagedBytes) return bad(&failure);
        stagedBytes += canonical.length;
        if (![store writeJSON:record to:[directory URLByAppendingPathComponent:item[@"file"]] grandfather:YES allowed:nil error:&failure]) return NO;
        [records addObject:item];
        return YES;
    }, &failure);
    if (ok && archive) ok = SGTranslationArchiveIndexValid(manifest, digests);
    if (ok) {
        NSDictionary *existing = destinationAliases(store, [NSSet setWithArray:aliases.allKeys], caseSensitive.boolValue, &failure);
        ok = existing != nil;
        for (NSString *alias in aliases) {
            if (!ok || !acceptsFilename(aliases[alias], existing[alias], &failure)) { ok = NO; break; }
        }
    }
    if (!ok || !records.count) {
        NSError *cleanup = nil;
        if ([NSFileManager.defaultManager fileExistsAtPath:directory.path] && ![NSFileManager.defaultManager removeItemAtURL:directory error:&cleanup] && !failure) failure = cleanup;
        if (error) *error = failure ?: SGTranslationStorageError(@"Invalid archive; no saved records were changed.");
        return nil;
    }
    NSUInteger added = 0, matching = 0, conflicts = 0;
    for (NSDictionary *item in records) { @autoreleasepool {
        NSDictionary *existing = [store read:item[@"namespace"] key:item[@"key"] error:&failure];
        if (failure) break;
        if (existing) matching++; else added++;
        NSData *data = [store data:[directory URLByAppendingPathComponent:item[@"file"]] missing:NO error:&failure];
        NSDictionary *incoming = data ? SGTranslationReadJSON(data, &failure) : nil;
        if (!incoming) break;
        for (NSString *line in incoming[@"lines"]) if (existing[line] && ![existing[line] isEqual:incoming[@"lines"][line]]) { conflicts++; break; }
    }}
    if (failure) {
        NSError *cleanup = nil;
        [self discardStage:@{@"directory":directory.lastPathComponent} store:store error:&cleanup];
        if (error) *error = cleanup ?: failure;
        return nil;
    }
    return @{@"version":@1, @"authority":authority, @"directory":directory.lastPathComponent, @"records":records, @"completed":@0,
        @"added":@(added), @"matching":@(matching), @"conflicts":@(conflicts)};
}
+ (NSDictionary *)applyStage:(NSDictionary *)stage replace:(BOOL)replace store:(SGTranslationFiles *)store allowed:(BOOL (^)(void))allowed error:(NSError **)error {
    NSMutableDictionary *progress = [stage mutableCopy];
    progress[@"replace"] = @(replace);
    NSURL *directory = SGTranslationBeginStage(progress, store, allowed, error);
    if (!directory) return progress;
    NSArray *items = stage[@"records"];
    __block NSError *failure = nil;
    NSNumber *caseSensitive = nil;
    if (![store.root getResourceValue:&caseSensitive forKey:NSURLVolumeSupportsCaseSensitiveNamesKey error:&failure] || !caseSensitive) {
        if (error) *error = failure ?: SGTranslationStorageError(@"Could not determine translation filesystem naming rules.");
        return progress;
    }
    NSMutableSet *targets = [NSMutableSet set];
    for (NSUInteger i = [stage[@"completed"] unsignedIntegerValue]; i < items.count; i++) {
        NSDictionary *item = items[i];
        if (![item[@"recovery"] boolValue]) [targets addObject:filenameIdentity(item, caseSensitive.boolValue)];
    }
    NSMutableDictionary *aliases = destinationAliases(store, targets, caseSensitive.boolValue, &failure);
    if (!aliases) { if (error) *error = failure; return progress; }
    [store withImportAccounting:^{
      for (NSUInteger i = [stage[@"completed"] unsignedIntegerValue]; i < items.count; i++) { @autoreleasepool {
        if (allowed && !allowed()) { failure = SGTranslationStorageError(@"Import interrupted; committed records were kept."); break; }
        NSDictionary *item = items[i];
        BOOL permitted = [store permitsImport:item authority:stage[@"authority"] error:&failure];
        if (failure) break;
        if (permitted) {
            NSData *data = [store data:[directory URLByAppendingPathComponent:item[@"file"]] missing:NO error:&failure];
            if (!data) break;
            NSDictionary *record = SGTranslationReadJSON(data, &failure);
            if (!SGTranslationEnvelopeValid(record) || ![SGTranslationStageDescriptor(record, i) isEqual:item]) { bad(&failure); break; }
            NSString *alias = [record[@"recovery"] boolValue] ? nil : filenameIdentity(record, caseSensitive.boolValue);
            if (alias && !acceptsFilename(record[@"key"], aliases[alias], &failure)) break;
            BOOL ok = [record[@"recovery"] boolValue] ? [store installRecovery:record grandfather:NO allowed:allowed error:&failure] :
                [store save:record[@"lines"] space:record[@"namespace"] key:record[@"key"] replace:replace preserveMissing:NO grandfather:NO allowed:allowed error:&failure];
            if (!ok) break;
            if (alias) {
                NSURL *destination = [[store.root URLByAppendingPathComponent:record[@"namespace"]] URLByAppendingPathComponent:record[@"key"]];
                NSString *actualName = nil;
                if (![destination getResourceValue:&actualName forKey:NSURLNameKey error:&failure] || !actualName) {
                    if (!failure) bad(&failure);
                    break;
                }
                aliases[alias] = actualName;
            }
        }
        if (!SGTranslationAdvanceStage(progress, !permitted, store, allowed, &failure)) break;
      }}
    }];
    if (failure && error) *error = failure;
    if ([progress[@"completed"] unsignedIntegerValue] == items.count && !failure) {
        if (![NSFileManager.defaultManager removeItemAtURL:directory error:error]) return progress;
    }
    return progress;
}
@end
