#import "RadioCatalog.h"

NSURL *SGRRadioPublicURL(NSString *text);
NSArray<SGRStation *> *SGRRadioCatalogWithDirectory(NSData *data);
void SGRRadioDiscover(NSString *country, void (^receive)(NSArray<SGRStation *> *stations));
// Completed catalog and artwork payloads are delivered on a utility queue, never on the stream queue.
void SGRRadioDownload(NSURL *url, void (^receive)(NSData *data));
