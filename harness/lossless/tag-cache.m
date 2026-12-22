#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
static NSString *root;
static NSUInteger opens;
static NSArray *fixtureDocuments(NSSearchPathDirectory d, NSSearchPathDomainMask m, BOOL tilde) { return @[root]; }
static OSStatus countedOpen(CFURLRef url, AudioFilePermissions permissions, AudioFileTypeID type, AudioFileID *file) {
    ++opens;
    return AudioFileOpenURL(url, permissions, type, file);
}
#define AudioFileOpenURL countedOpen
#define NSSearchPathForDirectoriesInDomains fixtureDocuments
#import "../../tweak/Sources/Shared/Lossless/SGLosslessStore.m"

static NSDictionary *readTags(NSString *path) {
    return tags(path, SGLosslessFileGeneration(path));
}

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "FAIL: %s\n", #expr); return 1; } } while (0)
int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *directory = @(argv[1]);
        NSString *path = [directory stringByAppendingPathComponent:@"one.m4a"];
        NSString *replacement = [directory stringByAppendingPathComponent:@"two.m4a"];
        root = [directory stringByAppendingPathComponent:@"tags"];
        NSString *library = SGLosslessStoreDirectory();
        NSFileManager *fm = NSFileManager.defaultManager;
        for (NSUInteger i = 0; i < 400; i++) @autoreleasepool {
            NSString *copy = [library stringByAppendingPathComponent:[NSString stringWithFormat:@"%zu.m4a", i]];
            CHECK([fm copyItemAtPath:path toPath:copy error:NULL]);
        }
        NSDate *mtime = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
        __weak NSDictionary *old;
        @autoreleasepool {
            NSDictionary *first = readTags(path);
            CHECK([first[@"title"] isEqual:@"First"] && readTags(path) == first);
            old = first;
        }
        CHECK(!rename(replacement.fileSystemRepresentation, path.fileSystemRepresentation));
        CHECK([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:mtime} ofItemAtPath:path error:nil]);
        CHECK([readTags(path)[@"title"] isEqual:@"Second"] && !old);
        opens = 0;
        @autoreleasepool {
            CHECK(!SGLosslessStoreFile(@"unknown", @"Second", 0.1, NULL));
        }
        NSUInteger cold = opens;
        CHECK(cold == 400);
        opens = 0;
        for (int i = 0; i < 2; i++) @autoreleasepool {
            CHECK(!SGLosslessStoreFile(@"unknown", @"Second", 0.1, NULL));
        }
        NSUInteger warm = opens;
        CHECK(!warm);
        NSString *changed = [library stringByAppendingPathComponent:@"3.m4a"];
        CHECK([[NSData dataWithContentsOfFile:path] writeToFile:changed atomically:NO]);
        CHECK([fm setAttributes:@{NSFileModificationDate:mtime} ofItemAtPath:changed error:NULL]);
        __weak SGLosslessTagSummary *removed;
        @autoreleasepool {
            CHECK(!SGLosslessStoreFile(@"unknown", @"Missing", 0.1, NULL));
            CHECK([SGLosslessStoreFile(@"unknown", @"Second", 0.1, NULL) isEqual:changed]);
            CHECK(!SGLosslessStoreFile(@"unknown", @"Second", 32, NULL));
            removed = sg_summaries[@"3.m4a"];
        }
        NSUInteger mutated = opens;
        CHECK(mutated == 1 && removed);
        CHECK([fm removeItemAtPath:changed error:NULL]);
        opens = 0;
        @autoreleasepool {
            CHECK(!SGLosslessStoreFile(@"unknown", @"Second", 0.1, NULL));
        }
        CHECK(!opens && !removed);
        printf("PASS AudioFileOpenURL cold=%zu two warm scans=%zu mutation=%zu deletion=%zu\n", cold, warm, mutated, opens);
        NSHashTable *live = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
        for (NSUInteger i = 0; i < 400; i++) @autoreleasepool {
            NSString *alias = [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"%zu.m4a", i]];
            CHECK([NSFileManager.defaultManager linkItemAtPath:path toPath:alias error:nil]);
            [live addObject:readTags(alias)];
        }
        CHECK(live.allObjects.count <= 256);
        puts("PASS tag replacement, generation retirement and bounded retention");
        return 0;
    }
}
