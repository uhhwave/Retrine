#import "SGArtworkStudio.h"
#import "Core/SGDataRoot.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import <fcntl.h>
#import <dirent.h>
#import <sys/stat.h>
#import <unistd.h>

static NSURL *root;
static int rootFD = -1;
static struct stat directoryID;
static NSString *const manifest = @"choices.plist";
static NSDictionary *snapshot;
static NSDictionary *artistUpdate;
static NSString *prefix(SGArtworkKind kind) {
    return @[@"", @"cover/", @"albumLogo/", @"artistLogo/"][kind];
}
static NSString *keyFor(SGArtworkKind kind, NSString *uri) {
    return [prefix(kind) stringByAppendingString:uri];
}
static BOOL validNumber(id n, double low, double high) {
    return [n isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)n) == CFNumberGetTypeID() &&
        [n doubleValue] >= low && [n doubleValue] <= high;
}
static BOOL validGeneration(NSNumber *n) {
    return [n isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)n) == CFNumberGetTypeID() &&
        !CFNumberIsFloatType((__bridge CFNumberRef)n) && [n isEqualToNumber:@(n.unsignedLongLongValue)];
}
BOOL SGArtworkValidDesigns(id designs) {
    if (![designs isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in designs) {
        if (![key isKindOfClass:NSString.class]) return NO;
        SGArtworkKind kind = SGArtworkCover;
        while (kind <= SGArtworkArtistLogo && ![key hasPrefix:prefix(kind)]) kind++;
        if (kind > SGArtworkArtistLogo ||
            !SGSpotifyValidURI([key substringFromIndex:prefix(kind).length], kind == SGArtworkArtistLogo ? @"artist" : @"album")) return NO;
        NSDictionary *row = designs[key];
        if (![row isKindOfClass:NSDictionary.class] || row.count != 6 ||
            ![row[@"title"] isKindOfClass:NSString.class] || ![row[@"artist"] isKindOfClass:NSString.class] ||
            !validNumber(row[@"x"], 0, 1) || !validNumber(row[@"y"], 0, 1) ||
            !validNumber(row[@"scale"], SGArtworkMinScale, SGArtworkMaxScale) ||
            !validNumber(row[@"effect"], SGArtworkOriginal, kind == SGArtworkAlbumLogo ? SGArtworkWhiteLogo : SGArtworkMonochrome) ||
            [row[@"effect"] doubleValue] != [row[@"effect"] integerValue]) return NO;
    }
    return YES;
}
static BOOL corrupt(NSError **error) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
    return NO;
}
static BOOL uuid(id value) {
    return [value isKindOfClass:NSString.class] && [[[[NSUUID alloc] initWithUUIDString:value] UUIDString] isEqual:value];
}
static NSString *logoFile(NSString *revision) {
    return [revision stringByAppendingPathExtension:@"png"];
}
static BOOL systemError(NSError **error) {
    if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
    return NO;
}
static BOOL sameObject(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}
static BOOL anchored(NSError **error) {
    struct stat path, descriptor;
    if (lstat(root.fileSystemRepresentation, &path) || fstat(rootFD, &descriptor)) return systemError(error);
    return (S_ISDIR(path.st_mode) && sameObject(path, directoryID) && sameObject(descriptor, directoryID)) || corrupt(error);
}
static BOOL openRoot(NSError **error) {
    if (rootFD >= 0) return anchored(error);
    NSURL *support = SGDataRoot(NSApplicationSupportDirectory);
    if (!support) return corrupt(error);
    if (![NSFileManager.defaultManager createDirectoryAtURL:support withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    root = [support URLByAppendingPathComponent:@"ArtworkStudio" isDirectory:NO];
    if (mkdir(root.fileSystemRepresentation, 0700) && errno != EEXIST) return systemError(error);
    int fd = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return systemError(error);
    if (fstat(fd, &directoryID) || ((directoryID.st_mode & ALLPERMS) != 0700 && fchmod(fd, 0700))) {
        systemError(error);
        close(fd);
        return NO;
    }
    rootFD = fd;
    if (anchored(error) && [root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error] && anchored(error))
        return YES;
    close(fd);
    rootFD = -1;
    return NO;
}
static BOOL discard(NSString *name, const struct stat *owner, NSError **error) {
    if (!anchored(error)) return NO;
    struct stat st;
    if (fstatat(rootFD, name.fileSystemRepresentation, &st, AT_SYMLINK_NOFOLLOW))
        return errno == ENOENT || systemError(error);
    if (!S_ISREG(st.st_mode) || (owner && !sameObject(st, *owner))) return YES;
    return !unlinkat(rootFD, name.fileSystemRepresentation, 0) || errno == ENOENT || systemError(error);
}
static BOOL cleanup(NSError **error) {
    if (!anchored(error)) return NO;
    int fd = openat(rootFD, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) return systemError(error);
    DIR *dir = fdopendir(fd);
    if (!dir) { systemError(error); close(fd); return NO; }
    NSSet *live = [NSSet setWithArray:[snapshot[@"logos"] allValues]];
    NSMutableArray *obsolete = [NSMutableArray array];
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(dir);
        if (!entry) break;
        NSString *name = [[NSString alloc] initWithBytes:entry->d_name length:entry->d_namlen encoding:NSUTF8StringEncoding];
        NSString *revision = name.stringByDeletingPathExtension;
        if (uuid(revision) && ([name.pathExtension isEqual:@"pending"] ||
            ([name.pathExtension isEqual:@"png"] && ![live containsObject:revision]))) [obsolete addObject:name];
    }
    BOOL ok = !errno || systemError(error);
    closedir(dir);
    if (!ok) return NO;
    for (NSString *name in obsolete) if (!discard(name, NULL, error)) return NO;
    return anchored(error);
}
static NSDictionary *resolvedUpdate(NSDictionary *data, BOOL committed) {
    NSDictionary *update = data[@"artistUpdate"];
    NSMutableDictionary *designs = [data[@"designs"] mutableCopy];
    if (committed) designs[keyFor(SGArtworkArtistLogo, update[@"uri"])] = update[@"design"];
    return @{@"logos":data[@"logos"], @"designs":designs.copy};
}
static BOOL publishSnapshot(NSDictionary *next, NSError **error);
static NSDictionary *resolvedDeletion(NSDictionary *data, NSError **error) {
    NSDictionary *pending = data[@"artistUpdate"];
    NSArray *deleted = pending[@"delete"];
    if (pending.count != 2 || ![deleted isKindOfClass:NSArray.class] || !pending[@"all"] ||
        CFGetTypeID((__bridge CFTypeRef)pending[@"all"]) != CFBooleanGetTypeID()) {
        corrupt(error);
        return nil;
    }
    for (NSString *uri in deleted) if (!SGSpotifyValidURI(uri, @"artist")) { corrupt(error); return nil; }
    NSArray *artists = SGArtistLogoURIs(error);
    if (!artists || !SGArtistLogosReclaimOrphans(error)) return nil;
    NSSet *live = [NSSet setWithArray:artists];
    NSMutableDictionary *designs = [data[@"designs"] mutableCopy];
    if ([pending[@"all"] boolValue] && !live.count) {
        for (NSString *key in designs.allKeys)
            if ([key hasPrefix:prefix(SGArtworkArtistLogo)]) [designs removeObjectForKey:key];
    } else {
        for (NSString *uri in deleted)
            if (![live containsObject:uri]) [designs removeObjectForKey:keyFor(SGArtworkArtistLogo, uri)];
    }
    return @{@"logos":data[@"logos"], @"designs":designs.copy};
}
static BOOL load(NSError **error) {
    if (!openRoot(error)) return NO;
    if (snapshot) return YES;
    NSDictionary *data = @{@"logos":@{}, @"designs":@{}};
    int fd = openat(rootFD, manifest.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd >= 0) {
        struct stat st;
        if (fstat(fd, &st) || !S_ISREG(st.st_mode)) { close(fd); return corrupt(error); }
        NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
        NSData *bytes = [handle readDataToEndOfFileAndReturnError:error];
        if (!bytes) return NO;
        data = [NSPropertyListSerialization propertyListWithData:bytes options:0 format:NULL error:error];
        if (![data isKindOfClass:NSDictionary.class] || data.count != 2 + (data[@"artistUpdate"] != nil) || !SGArtworkValidDesigns(data[@"designs"]) ||
            ![data[@"logos"] isKindOfClass:NSDictionary.class]) return corrupt(error);
        for (NSString *uri in data[@"logos"])
            if (!SGSpotifyValidURI(uri, @"album") || !uuid(data[@"logos"][uri])) return corrupt(error);
        NSDictionary *pending = data[@"artistUpdate"];
        if ([pending isKindOfClass:NSDictionary.class] && pending[@"delete"]) {
            data = resolvedDeletion(data, error);
            if (!data) return NO;
        } else if (pending) {
            if (![pending isKindOfClass:NSDictionary.class] || pending.count != 4 || !uuid(pending[@"revision"]) ||
                !SGSpotifyValidURI(pending[@"uri"], @"artist") || !validGeneration(pending[@"generation"]) ||
                !pending[@"design"] || !SGArtworkValidDesigns(@{keyFor(SGArtworkArtistLogo, pending[@"uri"]):pending[@"design"]}))
                return corrupt(error);
            SGArtistLogoEdit *current = [SGArtistLogoEdit beginForArtist:pending[@"uri"] error:error];
            if (!current) return NO;
            NSError *problem = nil;
            uint64_t generation = SGArtistLogoChoiceGeneration(&problem);
            if (problem) { if (error) *error = problem; return NO; }
            data = resolvedUpdate(data, [current.revisionID isEqual:pending[@"revision"]] &&
                generation > [pending[@"generation"] unsignedLongLongValue]);
        }
        // An unrelated artist can advance the legacy generation after this decision.
        if (pending && !publishSnapshot(data, error)) return NO;
    } else if (errno != ENOENT) return systemError(error);
    snapshot = data;
    if (!cleanup(error)) { snapshot = nil; return NO; }
    return YES;
}
static BOOL publishFile(NSData *data, NSString *destination, struct stat *installed, NSError **error) {
    if (!anchored(error)) return NO;
    NSString *pending = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"pending"];
    int fd = openat(rootFD, pending.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return systemError(error);
    struct stat owner, current;
    BOOL known = !fstat(fd, &owner) || systemError(error);
    BOOL ok = known;
    for (size_t offset = 0; ok && offset < data.length;) {
        ssize_t n = write(fd, (const uint8_t *)data.bytes + offset, data.length - offset);
        if (n <= 0) ok = n ? systemError(error) : corrupt(error);
        else offset += n;
    }
    if (ok && fsync(fd)) ok = systemError(error);
    if (close(fd) && ok) ok = systemError(error);
    if (ok) ok = anchored(error);
    if (ok && fstatat(rootFD, pending.fileSystemRepresentation, &current, AT_SYMLINK_NOFOLLOW)) ok = systemError(error);
    if (ok && (!sameObject(owner, current) || current.st_size != (off_t)data.length)) ok = corrupt(error);
    if (ok && renameat(rootFD, pending.fileSystemRepresentation, rootFD, destination.fileSystemRepresentation)) ok = systemError(error);
    if (!ok && known) discard(pending, &owner, NULL);
    if (ok && installed) *installed = owner;
    return ok;
}
static BOOL publishSnapshot(NSDictionary *next, NSError **error) {
    NSData *plist = [NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    return plist && publishFile(plist, manifest, NULL, error);
}
static BOOL commit(NSDictionary *designs, NSDictionary *logos, NSString *uri, NSError **error) {
    NSMutableDictionary *next = [@{@"logos":logos.copy, @"designs":designs.copy} mutableCopy];
    next[@"artistUpdate"] = artistUpdate;
    if (!publishSnapshot(next, error)) return NO;
    BOOL replaced = ![snapshot[@"logos"] isEqual:logos];
    snapshot = next;
    BOOL ok = !replaced || cleanup(error);
    [NSNotificationCenter.defaultCenter postNotificationName:SGArtworkStudioChanged object:uri];
    return ok;
}
BOOL SGArtworkDeleteArtists(NSSet<NSString *> *uris, BOOL all, NSError **error) {
    if (!load(error)) return NO;
    if (artistUpdate) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil];
        return NO;
    }
    NSMutableDictionary *staged = snapshot.mutableCopy;
    staged[@"artistUpdate"] = @{@"delete":uris.allObjects ?: @[], @"all":@(all)};
    if (!publishSnapshot(staged, error)) return NO;
    // Keep the journal authoritative if the legacy transaction or cleanup fails partway.
    snapshot = nil;
    for (NSString *uri in uris) if (![[SGArtistLogoEdit beginForArtist:uri error:error] remove:error]) return NO;
    NSDictionary *next = resolvedDeletion(staged, error);
    if (!next || !publishSnapshot(next, error)) return NO;
    snapshot = next;
    [NSNotificationCenter.defaultCenter postNotificationName:SGArtworkStudioChanged object:uris.count == 1 ? uris.anyObject : nil];
    return YES;
}
NSDictionary *SGArtworkDesigns(NSError **error) {
    return load(error) ? snapshot[@"designs"] : nil;
}
BOOL SGArtworkRestore(NSDictionary *designs, NSError **error) {
    if (!SGArtworkValidDesigns(designs)) return corrupt(error);
    return load(error) && commit(designs, snapshot[@"logos"], nil, error);
}
NSDictionary *SGArtworkRecord(SGArtworkKind kind, NSString *uri) {
    return uri ? SGArtworkDesigns(nil)[keyFor(kind, uri)] : nil;
}
SGArtworkDesign SGArtworkReadDesign(NSDictionary *row) {
    if (!row) return SGArtworkDefault;
    return (SGArtworkDesign){[row[@"x"] doubleValue], [row[@"y"] doubleValue],
        [row[@"scale"] doubleValue], [row[@"effect"] integerValue]};
}
static NSDictionary *designRow(NSString *title, NSString *artist, SGArtworkDesign design) {
    SGArtworkDesign d = SGArtworkClamp(design);
    return @{@"title":title ?: @"", @"artist":artist ?: @"", @"scale":@(d.scale),
        @"effect":@(d.effect), @"x":@(d.x), @"y":@(d.y)};
}
void SGArtworkSaveArtist(SGArtistLogoEdit *edit, NSString *name, NSURL *replacement, NSProgress *progress,
                         SGArtistLogoAdjustments adjustments, SGArtworkDesign design, void (^done)(NSError *)) {
    NSError *error = nil;
    if (!load(&error)) { done(error); return; }
    if (artistUpdate || !edit || edit.superseded || (!replacement && !edit.revisionID)) {
        done([NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]);
        return;
    }
    uint64_t generation = SGArtistLogoChoiceGeneration(&error);
    if (error) { done(error); return; }
    // The legacy manifest rename decides which design survives interruption. Publish both
    // candidates first, before the legacy store can retire the previous master.
    NSMutableDictionary *staged = snapshot.mutableCopy;
    staged[@"artistUpdate"] = @{@"uri":edit.artistURI, @"generation":@(generation),
        @"revision":replacement ? edit.replacementRevisionID : edit.revisionID, @"design":designRow(name, name, design)};
    if (!publishSnapshot(staged, &error)) { done(error); return; }
    artistUpdate = staged[@"artistUpdate"];
    snapshot = staged;
    void (^finish)(NSError *) = ^(NSError *failure) {
        snapshot = resolvedUpdate(snapshot, !failure);
        artistUpdate = nil;
        NSError *cleanupError = nil;
        if (!publishSnapshot(snapshot, &cleanupError)) NSLog(@"[Retrine] artwork transaction cleanup: %@", cleanupError);
        if (!failure) [NSNotificationCenter.defaultCenter postNotificationName:SGArtistLogosDidChangeNotification object:edit.artistURI];
        done(failure);
    };
    if (replacement) [edit importFile:replacement adjustments:adjustments progress:progress done:finish];
    else dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *why = nil;
        [edit saveAdjustments:adjustments error:&why];
        dispatch_async(dispatch_get_main_queue(), ^{ finish(why); });
    });
}
BOOL SGArtworkSave(SGArtworkKind kind, NSString *uri, NSString *title, NSString *artist,
                   SGArtworkDesign design, NSData *png, NSError **error) {
    if (!load(error)) return NO;
    NSDictionary *row = designRow(title, artist, design);
    if (!uri || !SGArtworkValidDesigns(@{keyFor(kind, uri):row}) || (png && kind != SGArtworkAlbumLogo)) return corrupt(error);
    NSMutableDictionary *designs = [snapshot[@"designs"] mutableCopy], *logos = [snapshot[@"logos"] mutableCopy];
    designs[keyFor(kind, uri)] = row;
    struct stat installed;
    if (png) {
        logos[uri] = NSUUID.UUID.UUIDString;
        if (!publishFile(png, logoFile(logos[uri]), &installed, error)) return NO;
    }
    if (commit(designs, logos, uri, error)) return YES;
    if (png && ![logos[uri] isEqual:snapshot[@"logos"][uri]]) discard(logoFile(logos[uri]), &installed, NULL);
    return NO;
}
BOOL SGArtworkForget(SGArtworkKind kind, NSArray *uris, NSError **error) {
    if (!load(error)) return NO;
    NSMutableDictionary *designs = [snapshot[@"designs"] mutableCopy], *logos = [snapshot[@"logos"] mutableCopy];
    if (!uris) {
        for (NSString *key in designs.allKeys)
            if ([key hasPrefix:prefix(kind)]) [designs removeObjectForKey:key];
        if (kind == SGArtworkAlbumLogo) [logos removeAllObjects];
    }
    for (NSString *uri in uris) {
        [designs removeObjectForKey:keyFor(kind, uri)];
        if (kind == SGArtworkAlbumLogo) [logos removeObjectForKey:uri];
    }
    if (designs.count == [snapshot[@"designs"] count] && logos.count == [snapshot[@"logos"] count]) return YES;
    return commit(designs, logos, uris.count == 1 ? uris.firstObject : nil, error);
}
NSDictionary *SGAlbumLogoRevisions(NSError **error) {
    return load(error) ? snapshot[@"logos"] : nil;
}
void SGAlbumLogoRead(NSString *uri, void (^done)(UIImage *)) {
    NSString *revision = SGAlbumLogoRevisions(nil)[uri];
    if (!revision) { done(nil); return; }
    int fd = openat(rootFD, logoFile(revision).fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    SGArtistLogoPerformMedia(^{
        UIImage *image = fd < 0 ? nil : SGArtistLogoReadMaster(fd, nil, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            done([revision isEqual:SGAlbumLogoRevisions(nil)[uri]] ? image : nil);
        });
    });
}
