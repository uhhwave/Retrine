#import <UIKit/UIKit.h>

#define SGKeyParticles @"spotifyglass.particles.enabled"
#define SGKeyParticlePreset @"spotifyglass.particles.preset"
#define SGKeyParticleSpeed @"spotifyglass.particles.speed"
#define SGKeyParticleDensity @"spotifyglass.particles.density"
#define SGKeyParticleSize @"spotifyglass.particles.size"
#define SGKeyParticleOpacity @"spotifyglass.particles.opacity"
#define SGKeyParticleCustom @"spotifyglass.particles.custom"
#define SGKeyParticleRGB @"spotifyglass.particles.rgb"

typedef NS_ENUM(NSInteger, SGParticlePreset) {
    SGParticleSakura, SGParticleSnow, SGParticleGalaxy, SGParticleNature,
    SGParticleMagic, SGParticleFire, SGParticleRain, SGParticleAurora, SGParticleCount
};

typedef struct {
    NSString *__unsafe_unretained key;
    NSInteger minimum, maximum, initial;
} SGParticleRange;

static const SGParticleRange SGParticleSpeed = {SGKeyParticleSpeed, 25, 200, 100};
static const SGParticleRange SGParticleDensity = {SGKeyParticleDensity, 20, 200, 100};
static const SGParticleRange SGParticleSize = {SGKeyParticleSize, 50, 180, 100};
static const SGParticleRange SGParticleOpacity = {SGKeyParticleOpacity, 15, 100, 70};

NSInteger SGParticleValue(SGParticleRange range);
SGParticlePreset SGParticleSelection(void);
NSInteger SGParticleColor(void);
CGFloat SGParticleMotionPolicy(BOOL reduce, BOOL lowPower, NSProcessInfoThermalState thermal, BOOL optimized);
CAEmitterLayer *SGParticleEmitter(CGSize size, CGFloat policy);
void SGBackgroundObserveParticlePages(void (*attach)(UIView *root));
BOOL SGParticlePageRoot(UIView *view);
void SGReconcileParticlePage(UIView *root);

@interface SGParticleOverlayView : UIView
@end
