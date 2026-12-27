#import <UIKit/UIKit.h>
#import "RadioCatalog.h"

NSArray *SGRRadioPalette(SGRStation *station);
void SGRRadioArtwork(SGRStation *station, BOOL thumbnail, void (^display)(UIImage *image));
