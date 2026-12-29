#import "WebRemote.h"
#import "SGRemoteHTTP.h"
#import "Core/SGCore.h"
#import "Core/SGKeychain.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"

static NSString *const service = @"app.retrine.webremote";
static NSString *const account = @"passcode";
static const NSInteger defaultPort = 8492, firstPort = 1024;
static const NSUInteger minimumCharacters = 4, maximumCharacters = 128;
static const NSUInteger randomCodeBytes = 12;

static BOOL validCode(NSString *value) {
    if (![value isKindOfClass:NSString.class] || [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].length) return NO;
    __block NSUInteger count = 0;
    [value enumerateSubstringsInRange:NSMakeRange(0, value.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *part, NSRange r, NSRange enclosing, BOOL *stop) { count++; }];
    return count >= minimumCharacters && count <= maximumCharacters && [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 512;
}

BOOL SGWebRemoteSave(NSString *value) {
    return validCode(value) && SGKeychainStore(service, account, value) == errSecSuccess;
}

NSString *SGWebRemotePasscode(void) {
    NSString *value = SGKeychainRead(service, account);
    if (value.length) return value;
    NSString *generated = SGRemoteRandom(randomCodeBytes);
    return SGWebRemoteSave(generated) ? generated : nil;
}

BOOL SGWebRemoteForget(void) {
    SGSetEnabled(SGKeyWebRemote, NO);
    SGSetEnabled(SGKeyWebRemoteOpen, NO);
    SGWebRemoteApply();
    return SGKeychainForget(service);
}

static BOOL validPort(NSInteger port) { return port >= firstPort && port <= UINT16_MAX; }
uint16_t SGWebRemotePort(void) {
    NSInteger port = SGInt(SGKeyWebRemotePort, defaultPort);
    return validPort(port) ? (uint16_t)port : defaultPort;
}

static NSString *title(void) { return SGL(@"webremote.title", @"Web remote"); }
static NSString *errorMessage(void) { return SGL(@"webremote.key_error", @"Keychain unavailable"); }
static NSString *status(void) {
    if (!SGHidden(SGKeyWebRemote)) return SGL(@"common.off", @"Off");
    if (SGWebRemoteURL()) return SGWebRemoteURL();
    int error = SGWebRemoteError();
    if (error == ENETDOWN) return SGL(@"webremote.no_wifi", @"Connect to Wi-Fi or Ethernet");
    if (error == EACCES) return errorMessage();
    if (error) return [NSString stringWithFormat:SGL(@"webremote.failed", @"Cannot listen (error %d)"), error];
    return SGL(@"webremote.starting", @"Starting…");
}

static void copyValue(NSString *value, BOOL sensitive) {
    [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text":value}]
        options:sensitive ? @{UIPasteboardOptionLocalOnly:@YES, UIPasteboardOptionExpirationDate:[NSDate dateWithTimeIntervalSinceNow:60]} : @{}];
    SGShowToast(title(), SGL(@"webremote.copied", @"Copied to clipboard"));
}

static void present(UIAlertController *alert) {
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void show(BOOL regenerate) {
    NSString *code = regenerate ? SGRemoteRandom(randomCodeBytes) : SGWebRemotePasscode();
    if (!code || (regenerate && !SGWebRemoteSave(code))) {
        SGPresentInformation(SGTopController(), title(), errorMessage());
        return;
    }
    if (regenerate) SGWebRemoteApply();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title() message:code preferredStyle:UIAlertControllerStyleAlert];
    SGViewSetRedactsDiagnosticText(alert.view, YES);
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.lyrics.hold.copy", @"Copy") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) { copyValue(code, YES); }]];
    present(alert);
}

static void edit(NSString *label, BOOL port) {
    NSString *hint = port ? @"1024–65535" : SGL(@"webremote.length", @"4–128 characters");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:label message:hint preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.secureTextEntry = !port;
        if (port) {
            field.text = @(SGWebRemotePort()).stringValue;
            field.keyboardType = UIKeyboardTypeNumberPad;
        }
    }];
    __weak UIAlertController *weak = alert;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *value = weak.textFields.firstObject.text;
        if (port ? (!validPort(value.integerValue) || [value rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].length)
                 : !validCode(value)) {
            SGPresentInformation(SGTopController(), label, hint);
            return;
        }
        if (port) SGSetInt(SGKeyWebRemotePort, value.integerValue);
        else if (!SGWebRemoteSave(value)) { SGPresentInformation(SGTopController(), label, errorMessage()); return; }
        SGWebRemoteApply();
    }]];
    present(alert);
}

SGModPage *SGWebRemotePage(void) {
    SGModRow *enabled = SGAppliesAtOnce(SGOptionRow(title(), nil, SGKeyWebRemote));
    enabled.changed = ^(BOOL on) { SGWebRemoteApply(); };
    SGModRow *url = SGStatActionRow(SGL(@"webremote.url", @"LAN address"), nil, ^NSString *{ return status(); }, ^{
        if (SGWebRemoteURL()) copyValue(SGWebRemoteURL(), NO);
        else if (SGHidden(SGKeyWebRemote)) SGWebRemoteApply();
    });
    SGModRow *auth = SGAppliesAtOnce(SGShownRow(SGL(@"webremote.require", @"Require passcode"), nil, SGKeyWebRemoteOpen));
    auth.changed = enabled.changed;
    NSString *custom = SGL(@"webremote.set", @"Set passcode");
    NSString *port = SGL(@"settings.wireguard.port", @"Port");
    SGModSection *security = SGSection(SGL(@"webremote.security", @"Security"), @[
        auth,
        SGActionRow(SGL(@"webremote.show", @"Show or copy passcode"), nil, ^{ show(NO); }),
        SGActionRow(custom, nil, ^{ edit(custom, NO); }),
        SGActionRow(SGL(@"webremote.regenerate", @"Generate new passcode"), nil, ^{ show(YES); })
    ]);
    SGModRow *portRow = SGStatActionRow(port, nil, ^NSString *{ return @(SGWebRemotePort()).stringValue; }, ^{ edit(port, YES); });
    return [[SGModPage alloc] initWithTitle:title() intro:nil sections:@[
        SGSection(nil, @[enabled, url]), security, SGSection(SGL(@"webremote.network", @"Network"), @[portRow])
    ] footer:SGL(@"webremote.footer", @"Open the address on the same trusted LAN. HTTP is not encrypted. Without a passcode anyone on the network can control playback. Pauses in the background and resumes on return.")];
}
