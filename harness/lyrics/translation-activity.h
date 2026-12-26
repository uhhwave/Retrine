#import <UIKit/UIKit.h>

#ifdef SG_LYRICS_TRANSLATION_ACTIVITY
@interface UIApplication (LyricsFixture)
- (UIApplicationState)lyricsApplicationState;
@end
@interface UIScene (LyricsFixture)
- (UISceneActivationState)lyricsActivationState;
@end
#define LyricsApplicationState lyricsApplicationState
#define LyricsWillResignActive @"lyrics.willResignActive"
#define LyricsDidEnterBackground @"lyrics.didEnterBackground"
#define LyricsDidBecomeActive @"lyrics.didBecomeActive"
#else
#define LyricsApplicationState applicationState
#define LyricsWillResignActive UIApplicationWillResignActiveNotification
#define LyricsDidEnterBackground UIApplicationDidEnterBackgroundNotification
#define LyricsDidBecomeActive UIApplicationDidBecomeActiveNotification
#endif

#if defined(SG_LYRICS_TRANSLATION_ACTIVITY) && defined(SG_LYRICS_FIXTURE_ACTIVITY)
#define applicationState LyricsApplicationState
#define activationState lyricsActivationState
#define UIApplicationWillResignActiveNotification LyricsWillResignActive
#define UIApplicationDidEnterBackgroundNotification LyricsDidEnterBackground
#define UIApplicationDidBecomeActiveNotification LyricsDidBecomeActive
#define UISceneWillDeactivateNotification @"lyrics.sceneWillDeactivate"
#define UISceneDidEnterBackgroundNotification @"lyrics.sceneDidEnterBackground"
#define UISceneWillEnterForegroundNotification @"lyrics.sceneWillEnterForeground"
#define UISceneDidActivateNotification @"lyrics.sceneDidActivate"
#endif
