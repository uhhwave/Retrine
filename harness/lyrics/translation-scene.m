#define SG_LYRICS_FIXTURE_ACTIVITY
#import "translation-activity.h"
#import "Core/SGViewTree.m"

#ifdef SG_LYRICS_TRANSLATION_ACTIVITY
#undef activationState
// Other Catalyst processes own desktop focus. Supply the lifecycle inputs only
// to the view and glyph gates, keeping real attachment and interruption handling.
@implementation UIApplication (LyricsFixture)
- (UIApplicationState)lyricsApplicationState { return UIApplicationStateActive; }
@end
@implementation UIScene (LyricsFixture)
- (UISceneActivationState)lyricsActivationState {
    return self.activationState == UISceneActivationStateUnattached ?
        UISceneActivationStateUnattached : UISceneActivationStateForegroundActive;
}
@end

#endif
