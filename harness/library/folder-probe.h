#import <UIKit/UIKit.h>
#import <sys/stat.h>

@interface FolderImageCache : NSCache
@end

int folderStat(int directory, const char *path, struct stat *info, int flags);

#define fstatat folderStat
#define NSCache FolderImageCache
