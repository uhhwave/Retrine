#import "SGAppBackgroundSettings.h"
#import "SGAppBackgroundView.h"
#import "SGParticles.h"
#import "Core/SGCore.h"

static NSString *particleTitle(void) {
    return SGL(@"settings.particles.title", @"Background particles");
}

static NSArray<NSString *> *presets(void) {
    return @[SGL(@"settings.particles.sakura", @"Sakura"),
             SGL(@"settings.particles.snow", @"Snow"),
             SGL(@"settings.particles.galaxy", @"Galaxy"),
             SGL(@"settings.particles.nature", @"Nature"),
             SGL(@"settings.particles.magic", @"Magic"),
             SGL(@"settings.particles.fire", @"Fire"),
             SGL(@"settings.particles.rain", @"Rain"),
             SGL(@"settings.particles.aurora", @"Aurora")];
}

static SGModRow *slider(NSString *label, SGParticleRange range) {
    BOOL speed = [range.key isEqual:SGKeyParticleSpeed];
    SGModRow *row = SGSliderRow(label, nil, range.minimum, range.maximum, 5,
        ^double{ return SGParticleValue(range); },
        ^(double n){ SGSetInt(range.key, lround(n)); },
        ^NSString *(double n){
            return speed ? [NSString stringWithFormat:@"%.2f×", n / 100] : [NSString stringWithFormat:@"%.0f%%", n];
        });
    row.neutral = @(range.initial);
    return SGSearchIdentified(row, range.key);
}

@interface SGParticlePage : SGBackgroundPreviewPage
@end

@implementation SGParticlePage
- (void)viewDidLoad {
    [super viewDidLoad];
    [self.preview addSubview:[[SGParticleOverlayView alloc] initWithFrame:self.preview.bounds]];
}

- (instancetype)init {
    self = [super initWithTitle:particleTitle() intro:nil sections:@[] footer:nil];
    if (!self) return nil;
    __weak typeof(self) page = self;
    SGModRow *toggle = SGAppliesAtOnce(SGOptionRow(particleTitle(), nil, SGKeyParticles));
    SGModRow *preset = SGChoiceRow(SGL(@"settings.particles.preset", @"Preset"), nil, SGKeyParticlePreset, presets(), SGParticleSakura);
    SGModRow *custom = SGOptionRow(SGL(@"settings.particles.custom", @"Use custom color"), nil, SGKeyParticleCustom);
    NSString *label = SGL(@"settings.particles.color", @"Particle color");
    SGModRow *color = SGStatActionRow(label, nil, ^NSString *{
        return [NSString stringWithFormat:@"#%06lX", (unsigned long)SGParticleColor()];
    }, ^{
        SGPickColor(label, SGParticleColor(), ^(NSInteger rgb){
            SGSetInt(SGKeyParticleRGB, rgb);
            [page.tableView reloadData];
        });
    });
    color.swatch = ^UIColor *{ return SGColorRGB(SGParticleColor()); };
    SGModRow *reset = SGActionRow(SGL(@"settings.particles.reset", @"Restore preset color"), nil, ^{
        SGSetEnabled(SGKeyParticleCustom, NO);
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyParticleRGB];
        [page refreshVisibility];
        [page.tableView reloadData];
    });
    NSArray *controls = @[slider(SGL(@"settings.particles.speed", @"Speed"), SGParticleSpeed),
                          slider(SGL(@"settings.particles.density", @"Density"), SGParticleDensity),
                          slider(SGL(@"settings.particles.size", @"Size"), SGParticleSize),
                          slider(SGL(@"settings.particles.opacity", @"Opacity"), SGParticleOpacity)];
    for (SGModRow *row in [controls arrayByAddingObjectsFromArray:@[preset, custom]])
        row.visible = ^BOOL{ return SGHidden(SGKeyParticles); };
    color.visible = reset.visible = ^BOOL{ return SGHidden(SGKeyParticles) && SGHidden(SGKeyParticleCustom); };
    [self updateIntro:nil sections:@[SGNotedSection(nil, @[toggle, preset],
        SGL(@"settings.particles.note", @"Particles appear on browsing pages and pause with Reduce Motion, Low Power Mode or Optimized Mode.")),
        SGSection(nil, controls), SGSection(nil, @[custom, color, reset])]];
    return self;
}
@end

SGModRow *SGParticleSettingsRow(void) {
    SGModRow *row = SGPageRow(particleTitle(), ^UIViewController *{ return [SGParticlePage new]; });
    row.value = ^NSString *{ return SGHidden(SGKeyParticles) ? presets()[SGParticleSelection()] : SGL(@"common.off", @"Off"); };
    return SGSearchIdentified(SGSearchKeywords(SGWithSymbol(row, @"sparkles"),
        [presets() componentsJoinedByString:@" "]), @"appearance.particles");
}
