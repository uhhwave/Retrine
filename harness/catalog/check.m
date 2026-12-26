#import "../harness-fail.h"
#import "Core/SGDataRoot.h"
#import "Core/SGFolderLimit.h"
#import "Shared/AnimatedArtwork/SGCatalogStore.h"

static NSURL *root;
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
static NSString *const logo = @"logo\n720\nfixture";
static const NSTimeInterval day = 24 * 3600;

static id readAnswer(NSString *key) {
    __block BOOL finished = NO;
    __block id answer;
    SGCatalogRead(key, 30 * day, ^id(id value) {
        return [value isKindOfClass:NSData.class] ? value : nil;
    }, ^(id value, BOOL found) {
        answer = found ? value ?: NSNull.null : nil;
        finished = YES;
    });
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!finished && until.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:until];
    HARNESS_CHECK(finished);
    return answer;
}

static void checkBudget(void) {
    NSURL *dir = [root URLByAppendingPathComponent:@"files" isDirectory:YES];
    NSFileManager *fm = NSFileManager.defaultManager;
    HARNESS_CHECK([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]);
    NSArray *names = @[@"playing", @"read", @"unused", @"new"];
    for (NSUInteger i = 0; i < names.count; i++) {
        NSURL *file = [dir URLByAppendingPathComponent:names[i]];
        HARNESS_CHECK([[NSMutableData dataWithLength:100] writeToURL:file atomically:YES]);
        NSDate *date = [NSDate dateWithTimeIntervalSinceNow:-(double)(names.count - i) * day];
        HARNESS_CHECK([file setResourceValue:date forKey:NSURLContentModificationDateKey error:nil]);
        HARNESS_CHECK([file setResourceValue:date forKey:NSURLContentAccessDateKey error:nil]);
    }
    SGFileUsed([dir URLByAppendingPathComponent:@"read"]);
    SGFolderTrim(dir, 200, ^BOOL(NSURL *file) { return [file.lastPathComponent isEqual:@"playing"]; });
    NSArray *kept = [fm contentsOfDirectoryAtPath:dir.path error:nil];
    HARNESS_CHECK(kept.count == 2 && [kept containsObject:@"playing"] && [kept containsObject:@"read"]);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 3);
        root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSData *image = [@"fixture" dataUsingEncoding:NSUTF8StringEncoding];
        if ([@(argv[2]) isEqual:@"save"]) {
            SGCatalogSave(logo, image);
            SGCatalogSave(@"absent", nil);
            HARNESS_CHECK(readAnswer(@"absent") == NSNull.null);
            return 0;
        }
        HARNESS_CHECK([readAnswer(logo) isEqual:image]);
        HARNESS_CHECK(!readAnswer(@"logo\n360\nfixture"));
        HARNESS_CHECK(readAnswer(@"absent") == NSNull.null);
        NSURL *dir = [root URLByAppendingPathComponent:@"Catalog"];
        for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:0 error:nil])
            HARNESS_CHECK([file setResourceValue:[NSDate dateWithTimeIntervalSinceNow:-8 * day] forKey:NSURLContentModificationDateKey error:nil]);
        HARNESS_CHECK(!readAnswer(@"absent"));
        HARNESS_CHECK([readAnswer(logo) isEqual:image]);
        SGCatalogSave(@"bad", @{@"wrong": @YES});
        HARNESS_CHECK(!readAnswer(@"bad"));
        SGCatalogSave(@"sponsorblock|fixture", image);
        __block BOOL cleared = NO;
        SGCatalogArtworkFiles(YES, ^(uint64_t bytes, BOOL ok) { cleared = ok && bytes > 0; });
        HARNESS_CHECK(!readAnswer(logo) && cleared);
        HARNESS_CHECK([readAnswer(@"sponsorblock|fixture") isEqual:image]);
        checkBudget();
    }
    return 0;
}
