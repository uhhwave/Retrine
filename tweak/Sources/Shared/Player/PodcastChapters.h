#import <Foundation/Foundation.h>
@class SPTPlayerState;

extern NSNotificationName const SGPodcastChaptersDidLoadNotification;
@interface SGPodcastChapter : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic) NSInteger startMs, endMs;
@end

NSData *SGPodcastChaptersRequest(NSString *episodeURI);
NSArray<SGPodcastChapter *> *SGPodcastChaptersInDescription(NSString *text, NSInteger episodeDurationMs);
NSArray<SGPodcastChapter *> *SGPodcastChaptersInReply(NSData *reply, NSString *episodeURI, BOOL *answered);
NSArray<SGPodcastChapter *> *SGPodcastChaptersForURI(NSString *episodeURI);
BOOL SGPodcastChaptersFailedForURI(NSString *episodeURI);
void SGPodcastChaptersPrefetch(NSString *episodeURI);
SGPodcastChapter *SGPodcastChapterAt(SPTPlayerState *state, NSInteger positionMs);
void SGPodcastChapterTrace(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *SGPodcastChaptersDiagnosticsText(void);
