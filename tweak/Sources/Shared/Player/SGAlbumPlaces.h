#import "SGPlace.h"

#define SGKeyAlbumPlaces @"spotifyglass.albumPlaces"

SGPlace *SGAlbumPlace(NSString *albumURI);
void SGContinueAlbum(SGPlace *place);
void SGGoToPlace(SGPlace *place);
NSString *SGPlaceTitle(SGPlace *place);
NSString *SGPlaceLine(SGPlace *place);
NSString *SGPlaceSpoken(SGPlace *place);
NSString *SGSpokenTime(double seconds);
BOOL SGOffersGoBack(void);
