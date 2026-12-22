#import <Foundation/Foundation.h>

// The receipt belongs to this particular linked import, not to a name in Files.
BOOL SGWriteImportedLyricIf(NSString *text, NSURL *url, BOOL (^available)(void), NSDictionary **receipt, NSError **error);
BOOL SGRemoveRetiredLyricIf(NSURL *folder, id receipt, BOOL (^available)(void), BOOL *removed);

static inline BOOL SGWriteImportedLyric(NSString *text, NSURL *url, NSDictionary **receipt, NSError **error) {
    return SGWriteImportedLyricIf(text, url, nil, receipt, error);
}
static inline BOOL SGRemoveRetiredLyric(NSURL *folder, id receipt, BOOL *removed) {
    return SGRemoveRetiredLyricIf(folder, receipt, nil, removed);
}
