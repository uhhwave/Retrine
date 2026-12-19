#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#include <stdatomic.h>

NSNotificationName const SGLockArtworkOverrideChanged = @"SGLockArtworkOverrideChanged";
static atomic_bool shaderOwnsArtwork;

BOOL SGShaderPortLockOverride(void) {
    return atomic_load(&shaderOwnsArtwork);
}

void SGShaderPortSetLockOverride(BOOL active) {
    if (atomic_exchange(&shaderOwnsArtwork, active) == active) return;
    [NSNotificationCenter.defaultCenter postNotificationName:SGLockArtworkOverrideChanged object:nil];
}
