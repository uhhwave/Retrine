#import "MusicRecognition.h"

typedef NS_ENUM(NSInteger, SGMusicEngine) { SGMusicAutomatic, SGMusicShazam, SGMusicAudD };
typedef NS_ENUM(NSInteger, SGMusicActivity) { SGMusicActive, SGMusicInactive, SGMusicBackground };
typedef NS_ENUM(NSInteger, SGMusicState) {
    SGMusicReady, SGMusicPreparing, SGMusicListening, SGMusicMatching, SGMusicMatched,
    SGMusicDenied, SGMusicOffline, SGMusicUnavailable, SGMusicMiss, SGMusicError
};

@interface SGMusicMatch : NSObject
@property (nonatomic, copy) NSString *title, *artist, *album, *isrc, *trackURI;
@property (nonatomic, copy) NSURL *artworkURL;
@property (nonatomic) NSTimeInterval offset, matchedAt;
@end

@class SGRecognitionSession;
@protocol SGRecognitionSource <NSObject>
- (void)prepare:(SGRecognitionSession *)session generation:(NSUInteger)generation;
- (BOOL)listen:(SGMusicEngine)engine keepAudio:(BOOL)keepAudio;
- (void)stopAudio;
- (void)identify:(SGMusicEngine)engine;
- (void)cancel;
@end

// All transitions and deliveries are on main. One source per explicit start.
@interface SGRecognitionSession : NSObject
@property (nonatomic, readonly) NSUInteger generation;
@property (nonatomic, readonly) SGMusicState state;
@property (nonatomic, copy) void (^changed)(SGMusicState, SGMusicMatch *);
@property (nonatomic, copy) void (^meter)(CGFloat);
- (void)start:(id<SGRecognitionSource>)source engine:(SGMusicEngine)engine authorizedAudD:(BOOL)authorized;
- (void)requestingPermission:(NSUInteger)generation;
- (void)activity:(SGMusicActivity)activity generation:(NSUInteger)generation;
- (void)permission:(BOOL)granted active:(BOOL)active generation:(NSUInteger)generation;
- (void)captured:(NSUInteger)generation startedAt:(NSTimeInterval)startedAt;
- (void)finish:(SGMusicState)state match:(SGMusicMatch *)match generation:(NSUInteger)generation;
- (void)cancel;
@end

BOOL SGMusicOfflineError(NSError *error);
id<SGRecognitionSource> SGMusicCapture(void);

@interface SGMusicClock : NSObject
@property (nonatomic, readonly) BOOL paused;
@property (nonatomic) NSTimeInterval delta;
- (instancetype)initWithMatch:(SGMusicMatch *)match;
- (void)toggleAt:(NSTimeInterval)now;
- (NSTimeInterval)secondsAt:(NSTimeInterval)now;
- (NSInteger)lineAt:(NSTimeInterval)now startsMS:(NSArray<NSNumber *> *)starts;
@end
