#import <Foundation/Foundation.h>

static inline BOOL SGValidFolderURI(NSString * _Nullable uri) {
    if (![uri isKindOfClass:NSString.class]) return NO;
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:
            @"\\Aspotify:user:[A-Za-z0-9._~-]+:folder:[0-9a-f]{16}\\z" options:0 error:nil];
    });
    return [pattern firstMatchInString:uri options:0 range:NSMakeRange(0, uri.length)] != nil;
}
