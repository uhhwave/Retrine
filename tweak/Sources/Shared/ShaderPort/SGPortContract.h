#import <Foundation/Foundation.h>

// Workshop exports name the entry points, helper functions and record types
// with the exporting tool's namespace. Bind them as one contract.
static inline NSString *SGPortContractSource(NSString *source, BOOL draft) {
    NSString *declaration = draft
        ? @"\\bfn\\s+([a-z]+)\\s*\\(\\s*\\w+\\s*:\\s*vec2(?:f|\\s*<\\s*f32\\s*>)\\s*,?\\s*\\)\\s*->\\s*vec[34](?:f|\\s*<\\s*f32\\s*>)"
        : @"\\b([a-z]+)(Line)?Vertex\\s*\\(";
    NSRegularExpression *signature = [NSRegularExpression regularExpressionWithPattern:declaration options:0 error:nil];
    NSString *prefix = nil;
    for (NSTextCheckingResult *match in [signature matchesInString:source options:0 range:NSMakeRange(0, source.length)]) {
        NSString *name = [source substringWithRange:[match rangeAtIndex:1]];
        if (!draft) {
            NSString *fragment = [name stringByAppendingString:[match rangeAtIndex:2].length ? @"LineFragment" : @"Fragment"];
            if (![source containsString:fragment]) continue;
        }
        if ([name isEqual:@"clover"] || (prefix && ![prefix isEqual:name])) return source;
        prefix = name;
    }
    if (!prefix) return source;
    NSMutableString *canonical = source.mutableCopy;
    for (NSString *name in @[prefix, prefix.capitalizedString, prefix.uppercaseString]) {
        NSString *replacement = [name isEqual:prefix] ? @"clover" : [name isEqual:prefix.uppercaseString] ? @"CLOVER" : @"Clover";
        NSString *pattern = [NSString stringWithFormat:@"\\b%@(?=[A-Z_]|\\b)", name];
        [canonical replaceOccurrencesOfString:pattern withString:replacement options:NSRegularExpressionSearch
                                       range:NSMakeRange(0, canonical.length)];
    }
    return canonical;
}
