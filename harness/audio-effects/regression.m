#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#include <pthread.h>
#include <stdatomic.h>
#include <unistd.h>
#include <math.h>
#include "Shared/AudioEffects/SGDSPEngine.h"
#include "Shared/Player/SGRenderGate.h"
#import "../reader-handoff.h"

static int failures;
static void check(bool ok, const char *name) {
    printf("%s %s\n", ok ? "ok" : "FAIL", name);
    failures += !ok;
}

// Suspend only the selected writer, after the real gate closes, not while preparing the room.
static _Thread_local bool holdWriter;
static dispatch_semaphore_t setterEntered, releaseSetter;
static void closeAndHold(SGRenderGate *gate) {
    SGRenderGateClose(gate);
    if (!holdWriter) return;
    holdWriter = false;
    dispatch_semaphore_signal(setterEntered);
    dispatch_semaphore_wait(releaseSetter, DISPATCH_TIME_FOREVER);
}
#define SGRenderGateClose closeAndHold
#import "Shared/AudioEffects/SGDSPEngine.m"
#undef SGRenderGateClose

static void constantBlock(SGDSPEngine *engine, float *left, float *right) {
    for (unsigned i = 0; i < kSGDSPEngineBlock; ++i) left[i] = right[i] = 1;
    SGDSPEngineProcess(engine, left, right, kSGDSPEngineBlock);
}

static void limiter(void) {
    SGDSPEngine *engine = SGDSPEngineCreate(48000);
    SGDSPEngineSetOutput(engine, 0, -12, 60);
    float left[kSGDSPEngineBlock], right[kSGDSPEngineBlock];
    constantBlock(engine, left, right);
    constantBlock(engine, left, right);
    bool ok = true;
    for (unsigned i = 0; i < kSGDSPEngineBlock; ++i)
        ok &= fabsf(left[i] - 0.25118864f) < 0.000001f && fabsf(right[i] - 0.25118864f) < 0.000001f;
    check(ok, "standalone -12 dB limiter at unity post gain");
    SGDSPEngineFree(engine);
}

static void *changeRoom(void *context) {
    holdWriter = true;
    SGDSPEngineSetReverb(context, true, 1, 0);
    return NULL;
}

static pthread_t holdRoomChange(SGDSPEngine *engine) {
    setterEntered = dispatch_semaphore_create(0);
    releaseSetter = dispatch_semaphore_create(0);
    pthread_t writer;
    HARNESS_CHECK(!pthread_create(&writer, NULL, changeRoom, engine));
    HARNESS_CHECK(!dispatch_semaphore_wait(setterEntered, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)));
    return writer;
}

static void contention(bool wet) {
    SGDSPEngine *engine = SGDSPEngineCreate(48000);
    SGDSPEngineSetOutput(engine, -12, 0, 60);
    SGDSPEngineSetReverb(engine, true, 0, 0);
    if (wet) HARNESS_CHECK(SGDSPEngineSetDDC(engine, true, "SR_44100:0.5,0,0,0,0\nSR_48000:0.5,0,0,0,0", NULL, 0));
    float left[kSGDSPEngineBlock], right[kSGDSPEngineBlock];
    for (unsigned i = 0; i < 4; ++i) constantBlock(engine, left, right);
    pthread_t writer = holdRoomChange(engine);
    // No retired state: maintenance must finish even with configuration admission held.
    dispatch_semaphore_t collected = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        SGDSPEngineCollect(engine);
        dispatch_semaphore_signal(collected);
    });
    bool collectedEarly = !dispatch_semaphore_wait(collected, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
    check(collectedEarly, "steady-state collection needs no configuration admission");
    bool ok = true;
    float previous = left[kSGDSPEngineBlock - 1], maximum = 0;
    enum { heldBlocks = 8 };
    for (unsigned block = 0; block < heldBlocks + 3; ++block) {
        if (block == heldBlocks) {
            check(SGDSPEngineReadStats(engine, false).dry == heldBlocks, "every held block refused effects admission");
            dispatch_semaphore_signal(releaseSetter);
            pthread_join(writer, NULL);
        }
        constantBlock(engine, left, right);
        for (unsigned i = 0; i < kSGDSPEngineBlock; ++i) {
            maximum = fmaxf(maximum, fabsf(left[i] - previous));
            previous = left[i];
            ok &= isfinite(left[i]) && left[i] == right[i];
            // The FIFO delays each one-block transition by one block.
            if (wet && (block == 1 || block == heldBlocks + 1)) continue;
            float expected = wet && (!block || block > heldBlocks) ? 0.12559432f : 0.25118864f;
            ok &= fabsf(left[i] - expected) < 0.000001f;
        }
    }
    if (!collectedEarly) dispatch_semaphore_wait(collected, DISPATCH_TIME_FOREVER);
    check(ok && maximum < 0.001f, wet ? "smooth wet-to-dry and readmission under -12 dB post gain" :
          "in-flight effect update never bypasses -12 dB post gain");
    printf("held gate: %llu refused blocks, maximum jump %.7f\n", SGDSPEngineReadStats(engine, false).dry, maximum);
    SGDSPEngineFree(engine);
}

static void faultDuringChanges(void) {
    SGDSPEngine *engine = SGDSPEngineCreate(48000);
    SGDSPEngineSetOutput(engine, 0, -12, 10);
    SGDSPEngineSetReverb(engine, true, 0, 0);
    const char *bad = "SR_44100:1e40,0,0,0,0\nSR_48000:1e40,0,0,0,0";
    check(SGDSPEngineSetDDC(engine, true, bad, NULL, 0), "load a stable filter that exceeds Float32 headroom");
    float left[kSGDSPEngineBlock], right[kSGDSPEngineBlock];
    constantBlock(engine, left, right);
    constantBlock(engine, left, right);
    check(left[0] == 0 && right[0] == 0 && SGDSPEngineReadStats(engine, false).numericalFaults == (1u << SlotDDC),
          "overflow silences the offending block");

    pthread_t writer = holdRoomChange(engine);
    dispatch_group_t config = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0);
    dispatch_group_async(config, queue, ^{ SGDSPEngineCollect(engine); });
    dispatch_group_async(config, queue, ^{
        SGDSPEngineSetDDC(engine, false, NULL, NULL, 0);
        SGDSPEngineSetDDC(engine, true, "SR_44100:0.125,0,0,0,0\nSR_48000:0.125,0,0,0,0", NULL, 0);
    });
    bool limited = true;
    for (int i = 0; i < 3; i++) {
        constantBlock(engine, left, right);
        for (unsigned j = 0; j < kSGDSPEngineBlock; j++)
            limited &= fabsf(left[j] - 0.25118864f) < 1e-6 && fabsf(right[j] - 0.25118864f) < 1e-6;
    }
    dispatch_semaphore_signal(releaseSetter);
    pthread_join(writer, NULL);
    dispatch_group_wait(config, DISPATCH_TIME_FOREVER);
    check(limited, "mandatory limiter holds during fault bypass and concurrent configuration");
    for (int i = 0; i < 8; i++) constantBlock(engine, left, right);
    SGDSPEngineStats stats = SGDSPEngineReadStats(engine, false);
    check(stats.faults == 1 && !stats.numericalFaults && fabsf(left[0] - 0.125f) < 1e-5 && fabsf(right[0] - 0.125f) < 1e-5,
          "collection cannot retire the user's healthy replacement");
    SGDSPEngineFree(engine);
}

typedef struct {
    SGRenderGate gate;
    atomic_bool closed, transferred;
    int owner;
} Handoff;

static void *transfer(void *context) {
    Handoff *handoff = context;
    SGRenderGateClose(&handoff->gate);
    atomic_store(&handoff->closed, true);
    harnessRetiring = YES;
    while (!SGRenderGateIdle(&handoff->gate)) HarnessWriterSleep(100);
    handoff->owner = 2;
    SGRenderGateOpen(&handoff->gate);
    atomic_store(&handoff->transferred, true);
    return NULL;
}

static void admission(void) {
    Handoff handoff = {.owner = 1};
    check(SGRenderGateEnter(&handoff.gate), "first post-render reader admitted");
    pthread_t writer;
    HarnessStartHandoff();
    pthread_create(&writer, NULL, transfer, &handoff);
    HarnessWaitForHeldReader();
    check(!atomic_load(&handoff.transferred) && handoff.owner == 1,
          "ownership waits for the admitted post-render reader, without a timeout");
    bool entered = SGRenderGateEnter(&handoff.gate);
    check(!entered, "another output cannot enter during handoff");
    if (entered) SGRenderGateLeave(&handoff.gate);
    SGRenderGateLeave(&handoff.gate);
    dispatch_semaphore_signal(harnessResumeWriter);
    pthread_join(writer, NULL);
    entered = SGRenderGateEnter(&handoff.gate);
    check(entered && handoff.owner == 2, "next output enters after the old reader exits");
    if (entered) SGRenderGateLeave(&handoff.gate);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        limiter();
        if (argc == 1 || strcmp(argv[1], "limiter")) {
            contention(false);
            contention(true);
            faultDuringChanges();
            admission();
        }
        return failures ? 1 : 0;
    }
}
