#import "Core/SGFlagForce.h"
#import "Core/SGPrefs.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/Flags/Flags.h"

@interface SPTCoreProductState : NSObject
@property NSDictionary *attributes;
- (NSString *)stringForKey:(NSString *)key;
@end

@implementation SPTCoreProductState
- (NSString *)stringForKey:(NSString *)key { return self.attributes[key]; }
@end

static void check(BOOL ok, NSString *name) {
    if (!ok) {
        NSLog(@"FAIL %@", name);
        exit(1);
    }
}

static SGPBField *entry(NSString *key, NSString *value) {
    NSData *attribute = SGPBSerialize(@[SGPBString(4, value)]);
    return SGPBBytes(1, SGPBSerialize(@[SGPBString(1, key), SGPBBytes(2, attribute)]));
}

static void checkAccount(NSString *capability, BOOL spoof, BOOL disabled) {
    NSData *account = SGPBSerialize(@[entry(@"jam-social-session", capability), entry(@"type", @"free"),
                                      entry(@"connect", @"enabled")]);
    if (spoof) account = SGPatchAccountAttributes(account);
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    for (SGPBField *field in SGPBParse(account)) {
        NSArray *pair = SGPBParse(field.payload);
        NSArray *value = SGPBParse(SGPBFirst(pair, 2).payload);
        attributes[SGPBText(SGPBFirst(pair, 1))] = SGPBText(SGPBFirst(value, 4));
    }
    SPTCoreProductState *state = [SPTCoreProductState new];
    state.attributes = attributes;
    NSString *jam = [state stringForKey:@"jam-social-session"];
    check(disabled ? !jam : [jam isEqual:capability], @"Jam capability seen by the host");
    check([[state stringForKey:@"connect"] isEqual:@"enabled"], @"Connect stays available");
    check([[state stringForKey:@"type"] isEqual:spoof ? @"premium" : @"free"], @"Spoof Premium stays independent");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL disabled = argc > 1;
        for (NSString *level in @[@"BASIC", @"EXPANDED"]) {
            checkAccount(level, NO, disabled);
            checkAccount(level, YES, disabled);
        }
        NSString *host = @"ios-sociallistening-configuration-impl.free_user_enabled_to_host_in_person_jam";
        [NSUserDefaults.standardUserDefaults registerDefaults:@{[SGFlagOverridePrefix stringByAppendingString:host]: @YES}];
        check([SGForcedFlagValue(host) isEqual:disabled ? @NO : @YES], @"Jam wins over an explicit host override only when disabled");
        for (NSString *flag in @[@"ios-sociallistening-configuration-impl.premium_gated_start_jam_buttons_enabled",
                                 @"ios-feature-nowplaying.jam_queue_button_enabled",
                                 @"ios-jam-devicepickerintegration-impl.show_social_radar_status_indicator",
                                 @"ios-feature-sociallisteningconnectentitylogic.nearby_session_invitation_enabled"]) {
            id value = SGForcedFlagValue(flag);
            check(disabled ? [value isEqual:@NO] : !value, flag);
        }
        check(!SGForcedFlagValue(@"ios-feature-nowplaying-elements.enable_connect_bottom_sheet"), @"Connect sheet unchanged");
        BOOL beatsOverride;
        id locked = SGLockedFlagValue(host, &beatsOverride);
        check(disabled ? [locked isEqual:@NO] && beatsOverride : !locked, @"All flags reflects Disable Jam");
        printf("Disable Jam=%d: PASS\n", disabled);
    }
    return 0;
}
