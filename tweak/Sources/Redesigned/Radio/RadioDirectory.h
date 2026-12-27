#import "RadioCatalog.h"

NSURL *SGRRadioPublicURL(NSString *text);
NSArray<SGRStation *> *SGRRadioCatalogWithDirectory(NSData *data);
void SGRRadioDiscover(NSString *country, void (^receive)(NSArray<SGRStation *> *stations));
void SGRRadioDownload(NSURL *url, void (^receive)(NSData *data));
