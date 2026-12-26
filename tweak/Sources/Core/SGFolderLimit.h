#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
void SGFolderTrim(NSURL *folder, unsigned long long limit, BOOL (^_Nullable spare)(NSURL *file));
void SGFileUsed(NSURL *file);
NS_ASSUME_NONNULL_END
