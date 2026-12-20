#import <UIKit/UIKit.h>

// Main thread. A newer request or mode selection retires outstanding provider deliveries.
UIImage *SGBackgroundPhotoImage(void);
void SGBackgroundLoadPhoto(void);
NSUInteger SGBackgroundCancelImport(void);
void SGBackgroundImportPhoto(NSUInteger ticket, NSItemProvider *provider, void (^finished)(BOOL success));
BOOL SGBackgroundRemovePhoto(void);
