#import <UIKit/UIKit.h>
#import "SGFolderURI.h"

#define SGFolderCoverChanged @"app.retrine.folderCover.changed"

@interface SGFolderCovers : NSObject
+ (BOOL)knownEmpty;
+ (NSDictionary<NSString *, NSString *> *)titles;
+ (NSString *)revisionForURI:(NSString *)uri;
+ (void)load:(NSString *)uri done:(void (^)(UIImage *))done;
+ (BOOL)remove:(NSSet<NSString *> *)uris error:(NSError **)error;
@end

typedef NS_ENUM(NSInteger, SGFolderEditResult) {
    SGFolderEditFailed, SGFolderEditCommitted, SGFolderEditSuperseded
};

@interface SGFolderEdit : NSObject
+ (instancetype)begin:(NSString *)uri;
- (SGFolderEditResult)save:(NSURL *)photo title:(NSString *)title;
- (SGFolderEditResult)remove;
@end
