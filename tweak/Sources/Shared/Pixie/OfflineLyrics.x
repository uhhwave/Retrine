#import "OfflineLyricsStore.h"
#import "Shared/Lyrics/Lyrics.h"
#import <dlfcn.h>

BOOL SGPixieLyricsPatched(void) {
    BOOL (*exported)(void) = dlsym(RTLD_DEFAULT, "SAPOfflineLyricsPatched");
    return exported && exported();
}

BOOL SGPixieSavedLines(NSString *trackID, void (^done)(NSArray<SGKaraokeLine *> *lines, NSString *provider)) {
    if (!trackID.length || !SGPixieLyricsPatched()) return NO;
    [SGOfflineLyricsStore lines:trackID done:^(NSArray<NSString *> *texts, NSArray<NSNumber *> *starts, BOOL synced,
                                               NSString *provider) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray<SGKaraokeLine *> *lines = !texts.count ? nil
                : synced ? SGKaraokeEstimatedLines(starts, texts) : SGKaraokeStaticLines(texts);
            done(lines.count ? lines : nil, provider.length ? provider : @"Retrine");
        });
    }];
    return YES;
}
