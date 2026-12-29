#import "MusicResults.h"
#import "AudD.h"
#import "Core/SGCore.h"
#import "Core/SGKeychain.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"

static NSString *const service = @"app.retrine.audd";
static NSString *const account = @"token";

NSString *SGMusicToken(void) { return SGKeychainRead(service, account); }
BOOL SGMusicForgetToken(void) { return SGKeychainForget(service); }

static NSString *title(void) { return SGL(@"settings.tabbar.preset.music_recognition", @"Music Recognition"); }
static NSString *keyLabel(void) { return SGL(@"recognition.key", @"AudD API key"); }
static NSString *consent(void) {
    return SGL(@"recognition.consent", @"Saving a key allows AudD to receive a short audio clip when you choose AudD or when ShazamKit is unavailable in Automatic mode. Remove the key to stop sharing.");
}
static void keyError(void) {
    SGPresentInformation(SGTopController(), keyLabel(), SGL(@"webremote.key_error", @"Keychain unavailable"));
}
static void editKey(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:keyLabel() message:consent() preferredStyle:UIAlertControllerStyleAlert];
    SGViewSetRedactsDiagnosticText(alert.view, YES);
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.secureTextEntry = YES;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *weak = alert;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *token = weak.textFields.firstObject.text;
        if (!SGAudDValidToken(token) || SGKeychainStore(service, account, token) != errSecSuccess) keyError();
    }];
    save.enabled = NO;
    [alert.textFields.firstObject addAction:[UIAction actionWithHandler:^(UIAction *action) {
        save.enabled = SGAudDValidToken(weak.textFields.firstObject.text);
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:save];
    if (SGMusicToken().length) [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { if (!SGMusicForgetToken()) keyError(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

@interface SGMusicSettings : SGModPage
@end
@implementation SGMusicSettings
- (instancetype)init {
    if (!(self = [super initWithTitle:title() intro:nil sections:@[] footer:nil])) return nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGMusicHistoryChanged object:NSUserDefaults.standardUserDefaults];
    [self refresh:nil];
    return self;
}
- (void)refresh:(NSNotification *)note {
    SGModRow *identify = SGActionRow(SGL(@"recognition.now", @"Identify Song Now"), nil, ^{ SGPresentMusicRecognition(YES); });
    identify.searchIdentifier = @"musicRecognition.now";
    SGModRow *key = SGActionRow(keyLabel(), nil, ^{ editKey(); });
    key.searchIdentifier = @"musicRecognition.audd";
    SGModSection *provider = SGSection(nil, @[
        SGChoiceRow(SGL(@"recognition.engine", @"Recognition engine"), nil, SGKeyMusicEngine,
                    @[SGL(@"common.automatic", @"Automatic"), @"ShazamKit", @"AudD"], SGMusicAutomatic), key
    ]);
    provider.footer = consent();
    NSMutableArray *sections = [NSMutableArray arrayWithArray:@[SGSection(nil, @[identify]), provider, SGSection(nil, @[
        SGSwitchRow(SGL(@"recognition.lyrics", @"Show live lyrics automatically"), nil, SGKeyMusicLyrics),
        SGSwitchRow(SGL(@"recognition.pause", @"Pause Spotify while listening"), nil, SGKeyMusicPause)
    ])]];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *entry in SGMusicHistory(NSUserDefaults.standardUserDefaults)) {
        SGModRow *row = SGActionRow(entry[@"title"], entry[@"artist"], ^{
            SGOpenSpotifyURI([NSURL URLWithString:entry[@"uri"]]);
        });
        row.searchExcluded = YES;
        [rows addObject:row];
    }
    if (rows.count) {
        [rows addObject:SGEraseRow(SGL(@"recognition.clear", @"Clear History"), nil, ^{ SGMusicClear(NSUserDefaults.standardUserDefaults); })];
        [sections addObject:SGSection(SGL(@"recognition.history", @"Recent Recognitions"), rows)];
    }
    [self updateIntro:nil sections:sections];
}
@end

SGModPage *SGMusicRecognitionPage(void) { return [SGMusicSettings new]; }
