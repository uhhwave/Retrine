#import <Foundation/Foundation.h>

typedef NSString *(*SGStockPageLookup)(NSString *);
NSString *SGStockNavbarPage(NSString *title);
NSDictionary *SGStockNavbarAliases(id<NSFastEnumeration> missing, id<NSFastEnumeration> available, SGStockPageLookup lookup);
NSDictionary<NSString *, NSString *> *SGRNavbarPageSymbols(void);
BOOL SGRNavbarSamePage(NSString *uri, NSString *other);
