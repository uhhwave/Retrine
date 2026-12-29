#import <Foundation/Foundation.h>

typedef NSString *(*SGStockPageLookup)(NSString *);
NSDictionary<NSString *, NSString *> *SGRNavbarStockURIs(void);
void SGSetStockNavbarURIs(NSDictionary<NSString *, NSString *> *urisByTitle, void (*refresh)(void));
NSString *SGStockNavbarPage(NSString *title);
NSDictionary *SGStockNavbarAliases(id<NSFastEnumeration> missing, id<NSFastEnumeration> available, SGStockPageLookup lookup);
NSDictionary<NSString *, NSString *> *SGRNavbarPageSymbols(void);
BOOL SGRNavbarSamePage(NSString *uri, NSString *other);
