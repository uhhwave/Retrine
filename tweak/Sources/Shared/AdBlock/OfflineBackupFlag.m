#import "AdBlock.h"
#import "Core/SGFlagForce.h"

// Offline Backup's switch (Settings, Offline access) is shown only when the build patched Spotify for it; the
// switch stays the user's. An override from the All flags page still wins.
__attribute__((constructor)) static void registerOfflineBackupForcer(void) {
    SGRegisterFlagForcer(NO, ^id(NSString *key) {
        return [key isEqualToString:@"ios-feature-settings.enable_offline_listening_toggle"] && SGOfflineBackupPatched() ? @YES : nil;
    }, nil);
}
