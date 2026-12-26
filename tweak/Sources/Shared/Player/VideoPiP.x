#import "Core/SGCore.h"
#import "PlayerSettings.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/LyricsPiP/LyricsPiP.h"

@interface SPTVideoSurfaceImpl : UIView
@property (nonatomic, copy) NSString *identifier;
- (void)setAllowsPictureInPicture:(BOOL)allows;
@end

// A surface can already be armed when a sample-buffer controller takes over.
static NSMapTable<SPTVideoSurfaceImpl *, NSNumber *> *requests;
static BOOL customPiP;

%hook SPTVideoSurfaceImpl
- (void)setAllowsPictureInPicture:(BOOL)allows {
    if (!SGInt(SGKeyPictureInPicture, YES)) allows = NO;
    else if (SGEnabled(SGKeyPictureInPicture) && [self.identifier isEqualToString:@"now-playing-view"]) {
        [requests setObject:@(allows) forKey:self];
        allows = !customPiP && !SGLyricsPiPStarting() && !SGLyricsPiPActive();
        %orig(allows);
        return;
    }
    [requests removeObjectForKey:self];
    %orig(allows);
}
%end

%ctor {
    Class surfaceClass = NSClassFromString(@"SPTVideoSurfaceImpl");
    if (!class_getInstanceMethod(surfaceClass, @selector(setAllowsPictureInPicture:)) ||
        !class_getInstanceMethod(surfaceClass, @selector(identifier))) {
        SGLog(@"SPTVideoSurfaceImpl is missing its PiP setter or identifier; leaving Spotify's PiP unchanged");
        return;
    }
    requests = [NSMapTable weakToStrongObjectsMapTable];
    for (NSString *name in @[SGCustomVideoPiPChangedNotification, SGLyricsPiPDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.name isEqual:SGCustomVideoPiPChangedNotification]) customPiP = [note.object boolValue];
            for (SPTVideoSurfaceImpl *surface in requests.keyEnumerator.allObjects)
                [surface setAllowsPictureInPicture:[requests objectForKey:surface].boolValue];
        }];
    }
    %init;
}
