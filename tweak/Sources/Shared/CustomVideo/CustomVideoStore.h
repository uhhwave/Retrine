#import <Foundation/Foundation.h>

NSString *SGCustomVideoKey(NSString *uri);
NSArray<NSString *> *SGCustomVideoExtensions(void);

typedef void (^SGCustomVideoImport)(NSURL *copy);
typedef NS_ENUM(NSInteger, SGCustomVideoImportResult) {
    SGCustomVideoImportFailed,
    SGCustomVideoImportSaved,
    SGCustomVideoImportSuperseded
};

// Main-thread index. Import consumes only disposable copies supplied by a picker.
@interface SGCustomVideoStore : NSObject
- (NSURL *)fileForTrack:(NSString *)uri;
- (SGCustomVideoImport)beginImportForTrack:(NSString *)uri completion:(void (^)(SGCustomVideoImportResult))completion;
- (BOOL)removeForTrack:(NSString *)uri;
@end
