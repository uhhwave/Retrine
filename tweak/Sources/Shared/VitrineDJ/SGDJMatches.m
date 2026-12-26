#import "SGDJMatches.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ModelDownload/SGModelPicker.h"
#import "SGDJMatch.h"
#import "VitrineDJ.h"

// Made by harness/vitrine-dj/song_match.py. Another run of it can give other bytes, so upload these.
static NSString *const kFile = @"songs.vsm";
static const SGModelFile kSmall[] = {{kFile, 14099707, "960062d8505e99b607d9db8e86d48c80e6c269e1b55457bf1409cbb5b45d4adf"}};
static const SGModelFile kLarge[] = {{kFile, 30802772, "f6c801b8b2935b226dd1c7f315e3be23bc9a54071a62b6456da64724054089ae"}};
static const SGModelFiles kFiles[] = {
    {@"song-match-500k", @"download-500k", @"spotifyglass.vitrineDJ.match.500k.downloadPaused", kSmall, 1},
    {@"song-match-1m", @"download-1m", @"spotifyglass.vitrineDJ.match.1m.downloadPaused", kLarge, 1},
};

static SGModelStore *files(void) {
    static SGModelStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [[SGModelStore alloc] initWithModels:kFiles count:sizeof kFiles / sizeof kFiles[0]
                                                repo:@"https://huggingface.co/My-Name-Is-Jeff/vitrine-dj/resolve/main/" folder:@"DJ" key:SGKeyVitrineDJMatchFile];
        store.notification = @"SGDJMatchChangedNotification";
        store.tag = @"vitrine dj";
        store.owner = SGL(@"settings.dj.retrine.title", @"Retrine DJ");
        store.noun = SGL(@"settings.dj.model.noun", @"the match file");
    });
    return store;
}

void SGDJMatch(NSArray<NSString *> *songs, BOOL waits, void (^done)(NSArray<NSString *> *nearest)) {
    NSURL *folder = SGHidden(SGKeyVitrineDJMatch) ? files().url : nil;
    if (!folder) { done(nil); return; }
    dispatch_async(dispatch_get_global_queue(waits ? QOS_CLASS_USER_INITIATED : QOS_CLASS_UTILITY, 0), ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        NSData *file = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:kFile] options:NSDataReadingMappedAlways error:nil];
        NSArray<NSString *> *nearest = SGDJNearest(file, songs);
        SGLog(@"vitrine dj: song match on %lu songs %@, %.0f ms", (unsigned long)songs.count, nearest ? @"done" : @"knows too few of them", (CFAbsoluteTimeGetCurrent() - start) * 1000);
        dispatch_async(dispatch_get_main_queue(), ^{ done(nearest); });
    });
}

@interface SGDJMatchPicker : SGModelPicker
@end

@implementation SGDJMatchPicker
- (NSString *)summaryOf:(NSInteger)model {
    return (model ? SGL(@"settings.dj.match.large_detail", @"Also has less common songs") : SGL(@"settings.dj.match.small_detail", @"The songs in the most playlists. Recommended"));
}
- (NSString *)downloadTitle { return (self.store.pausedBytes ? SGL(@"settings.dj.model.continue", @"Carry on with the download?") : SGL(@"settings.dj.match.download_title", @"Download the match file?")); }
- (NSString *)downloadMessageAfter:(NSString *)failure {
    return [NSString stringWithFormat:SGL(@"settings.dj.match.download_message", @"%@%@ from Hugging Face. It waits for Wi-Fi unless you let it use cellular. It stays on this iPhone, and nothing about what you play leaves it."),
            failure, self.store.sizeText];
}
- (NSString *)switchMessage { return SGL(@"settings.dj.match.switch_message", @"The match file coming in stops, and what has come in is kept for when you choose it again."); }
- (NSString *)removeName { return SGL(@"settings.dj.match.remove", @"Remove match file"); }
- (NSString *)removeTitle { return (SGL(@"settings.dj.match.remove_title", @"Remove the match file?")); }
- (NSString *)removeMessage { return [NSString stringWithFormat:SGL(@"settings.dj.match.remove_message", @"It frees %@. Until you download it again, the DJ picks songs as before."), self.store.sizeText]; }
- (NSString *)othersName { return SGL(@"settings.dj.match.remove_other", @"Remove the other match file"); }
- (NSString *)othersTitle { return (SGL(@"settings.dj.match.remove_other_title", @"Remove the other match file?")); }
- (NSString *)othersMessage {
    return [NSString stringWithFormat:SGL(@"settings.dj.match.remove_other_message", @"The DJ uses only the chosen match file. Removing the other one frees %@, and choosing it again downloads it again."), SGModelBytes(self.store.otherBytes)];
}
@end

NSArray<SGModSection *> *SGDJMatchSettingsSections(void) {
    SGModRow *match = SGOptionRow(SGL(@"settings.dj.match.title", @"Song match"), SGL(@"settings.dj.match.subtitle", @"The DJ picks songs that go together better. Needs a download"), SGKeyVitrineDJMatch);
    match.waitsOn = SGKeyVitrineDJ;
    match.appliesAtOnce = YES;
    // A download goes on only while its card shows how far it is.
    match.changed = ^(BOOL on) { if (!on) [files() cancel]; };
    SGModRow *file = SGStatRow(SGL(@"settings.dj.match.file", @"Match file"), nil);
    file.searchIdentifier = SGKeyVitrineDJMatchFile;
    file.visible = ^BOOL { return SGHidden(SGKeyVitrineDJMatch); };
    file.searchKeywords = [@[SGL(@"settings.dj.match.small", @"500,000 songs"), SGL(@"settings.dj.match.large", @"1 million songs"), SGL(@"settings.dj.match.remove", @"Remove match file"), SGL(@"settings.dj.match.remove_other", @"Remove the other match file")] componentsJoinedByString:@"\n"];
    __block SGDJMatchPicker *picker = nil;
    file.cell = ^UITableViewCell *(UITableView *table) {
        if (!files()) {
            UITableViewCell *cell = SGDequeueCell(table, @"missingMatch");
            SGFillCell(cell, SGL(@"settings.dj.model.unavailable", @"Unavailable"), nil, nil, nil);
            return cell;
        }
        if (!picker) picker = [[SGDJMatchPicker alloc] initWithStore:files() titles:@[SGL(@"settings.dj.match.small", @"500,000 songs"), SGL(@"settings.dj.match.large", @"1 million songs")] name:SGL(@"settings.dj.match.file", @"Match file") changed:^{}];
        [picker refresh];
        return picker;
    };
    return @[SGSection(nil, @[match]), SGNotedSection(SGL(@"settings.dj.match.file", @"Match file"), @[file],
        SGL(@"settings.dj.match.footer", @"The file says which songs people put in the same playlists. In a blind test, both files gave equally good sets. The DJ uses the file for radios and for requests such as a mood, a genre or songs like another one. New releases are not in it, so they are not matched. Turning Song match off keeps the file."))];
}
