#import "Settings/SGModPage.h"
#import "SGRPageAmbient.h"

static inline NSArray<SGModRow *> *SGRPageAmbientRows(void) {
    SGModRow *ambient = SGOptionRow(SGL(@"settings.home.ambient.title", @"Flowing background"),
        SGL(@"settings.home.ambient.subtitle", @"Let the current cover’s colors drift across Home and Your Library"), SGRKeyPageAmbient);
    SGModRow *beat = SGOptionRow(SGL(@"settings.home.ambient.beat", @"Pulse to the beat"), nil, SGRKeyPageAmbientBeat);
    void (^changed)(BOOL) = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPageAmbientChanged object:nil];
    };
    beat.changed = ambient.changed = changed;
    NSArray *speeds = @[SGL(@"settings.home.ambient.slow", @"Slow"), SGL(@"settings.home.ambient.normal", @"Normal"),
                        SGL(@"settings.home.ambient.fast", @"Fast")];
    SGModRow *speed = SGMenuRow(SGL(@"settings.home.ambient.speed", @"Motion speed"), speeds, ^NSString *{
        return speeds[SGRPageAmbientSpeed()];
    }, ^(NSInteger index) {
        [NSUserDefaults.standardUserDefaults setInteger:index forKey:SGRKeyPageAmbientSpeed];
        changed(YES);
    });
    beat.waitsOn = speed.waitsOn = SGRKeyPageAmbient;
    return @[SGAppliesAtOnce(ambient), SGAppliesAtOnce(speed), SGAppliesAtOnce(beat)];
}
