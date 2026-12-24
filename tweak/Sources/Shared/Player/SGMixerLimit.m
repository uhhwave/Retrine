// The list player's mixer thread hands its sound to the driver through a token bucket: 10 s of frames up front,
// then sample rate x 1.2 / 1000 frames for each millisecond that passes. Speed through SpeedPitch.x drains the
// mixer faster than that, so at 1.5x the bucket is empty after about 30 s and from then on the core delivers
// 1.2x; the player reports buffering, and the sound pauses and resumes (issue #103, notes/speed-rebuffer.md).
// No driver or buffer setting changes the refill.
//
// The bucket's clock is a std::function whose target tail-calls std::chrono::steady_clock::now, so the
// return address that call sees is in the bucket itself. Its two reads are told by the code they return to
// (one of each in 9.1.78 to 9.2.4; 9.1.90 at 0x104cfea50 and 0x104cfea94):
//
//   elapsed:  bl clock; ldp x9, x8, [bucket, #0x30]; sub; mov w10, #0x4240; movk w10, #0xf, lsl #16; sdiv
//   last:     add x0, bucket, #0x10; bl clock; str x0, [bucket, #0x38]
//
// Those two reads get a timeline that runs max(1, speed) times as fast, so the bucket refills at 1.2x the
// chosen speed. Every other caller gets the real time. The warped timeline starts equal to the real one and is
// never behind it; it is used only once both reads have been seen, so the bucket never subtracts a real time
// from a warped one, and the first warped elapsed read at most refills a little early.
//
// Threading: now() runs on any thread and takes no lock and allocates nothing. The timeline changes on the
// main thread only; only the writer retries if a bucket read crosses its rebase.
#import "SGMixerLimit.h"
#import <dlfcn.h>
#import <stdatomic.h>
#import <time.h>
#if __has_feature(ptrauth_calls)
#import <ptrauth.h>
#endif
#import "Core/SGCore.h"
#import "Core/SGRebind.h"

static const char *const kSteadyNow = "_ZNSt3__16chrono12steady_clock3nowEv";

// The time_point's nanoseconds, returned in x0.
typedef int64_t (*SteadyNow)(void);
static SteadyNow sg_realNow;
static BOOL sg_inline;   // hooked in place: every caller in the process comes through
static SGInlineHook sg_inlineHook;

typedef struct {
    int64_t base, warpedBase;
    float rate;
} Timeline;

static struct {
    _Atomic int64_t base, warpedBase;
    _Atomic float rate;
} sg_timelines[2];
// The low byte flags reads crossing a rebase. Only the main thread changes
// the generation, with a word CAS conditional on that byte still being clear.
static uint64_t sg_publication;
static _Atomic int64_t sg_committedBase;
enum { kGeneration = 1 << 8 };

enum { kElapsedRead = 1, kLastRead = 2, kBothReads = kElapsedRead | kLastRead };
static atomic_bool sg_elapsedSeen, sg_lastSeen;
// Even at 1x the timeline keeps the offset accumulated since the first speedup.
static atomic_bool sg_warping;

static int64_t project(Timeline timeline, int64_t real) {
    return timeline.warpedBase + (int64_t)((double)(real - timeline.base) * timeline.rate);
}

static uint64_t generation(void) {
    return __atomic_load_n(&sg_publication, __ATOMIC_SEQ_CST) / kGeneration;
}

static Timeline snapshot(uint64_t version) {
    unsigned index = version & 1;
    return (Timeline){sg_timelines[index].base, sg_timelines[index].warpedBase, sg_timelines[index].rate};
}

static int64_t warped(SteadyNow clock) {
    uint64_t version = generation();
    for (int attempt = 0; attempt < 2; attempt++) {
        Timeline timeline = snapshot(version);
        int64_t real = clock();
        // On little-endian Darwin an aligned atomic byte store invalidates
        // the writer's word CAS without a load-exclusive loop on the reader.
        __atomic_store_n((unsigned char *)&sg_publication, 1, __ATOMIC_SEQ_CST);
        uint64_t next = generation();
        if (next == version) return project(timeline, real);
        version = next;
    }
    // Two publications crossed this call. The writer recorded at least the
    // first one's exact rebase point before it could publish the second.
    return atomic_load(&sg_committedBase);
}

// Which of the bucket's reads returns to `ret`, 0 for neither. Mask out the registers, keep the opcode and
// the immediates.
static unsigned bucketRead(const uint32_t *ret) {
    uint32_t next = ret[0];
    // ldp xA, xB, [xN, #0x30], then within four: mov wN, #0x4240; movk wN, #0xf, lsl #16 (1,000,000)
    if ((next & 0xFFC00000) == 0xA9400000 && ((next >> 15) & 0x7F) == 0x30 / 8) {
        for (int i = 1; i < 5; i++) {
            if ((ret[i] & 0x7FFFFFE0) == 0x52884800 && (ret[i + 1] & 0x7FFFFFE0) == 0x72A001E0) return kElapsedRead;
        }
        return 0;
    }
    // str x0, [xN, #0x38], with add x0, xN, #0x10 (the clock) before the call
    if ((next & 0xFFFFFC1F) == 0xF9000000 + ((0x38 / 8) << 10)) {
        uint32_t add = ret[-2];
        BOOL sameBucket = ((add >> 5) & 31) == ((next >> 5) & 31);
        return (add & 0xFFFFFC1F) == 0x91000000 + (0x10 << 10) && sameBucket ? kLastRead : 0;
    }
    return 0;
}

static int64_t now(void) {
    void *returnAddress = __builtin_return_address(0);
#if __has_feature(ptrauth_calls)
    returnAddress = ptrauth_strip(returnAddress, ptrauth_key_return_address);
#endif
    SteadyNow realNow = sg_inline ? (SteadyNow)SGInlineHookOriginal(&sg_inlineHook) : sg_realNow;
    if (!realNow) return (int64_t)clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (!atomic_load_explicit(&sg_warping, memory_order_acquire) ||
        (sg_inline && !SGCalledFromMainExecutable(returnAddress))) return realNow();
    unsigned read = bucketRead(returnAddress);
    if (!read) return realNow();
    atomic_bool *seen = read == kElapsedRead ? &sg_elapsedSeen : &sg_lastSeen;
    if (!atomic_load(seen)) atomic_store(seen, true);
    return atomic_load(read == kElapsedRead ? &sg_lastSeen : &sg_elapsedSeen) ? warped(realNow) : realNow();
}

BOOL SGMixerLimitInstall(void) {
    BOOL taken = NO;
    if (SGJailbroken()) {
        void *function = dlsym(RTLD_DEFAULT, kSteadyNow);
        if (function) {
            sg_inlineHook = (SGInlineHook){
                .function = function,
                .replacement = (void *)now,
                .original = (void **)&sg_realNow,
            };
            // Set first: once hooked, a call can arrive before the hook returns.
            sg_inline = YES;
            taken = SGHookFunctionInline(&sg_inlineHook);
        }
    } else {
        taken = SGRebindImport(kSteadyNow, (void *)now, (void **)&sg_realNow) && sg_realNow;
    }
    if (!taken) {
        SGLog(@"mixer limit: Spotify's steady_clock::now could be neither rebound nor hooked; above 1.2x the sound pauses");
        return NO;
    }
    int64_t start = sg_realNow();
    sg_timelines[0].base = sg_timelines[0].warpedBase = start;
    sg_timelines[0].rate = 1;
    return YES;
}

void SGMixerLimitSetSpeed(float speed) {
    if (!sg_realNow) return;
    float rate = fmaxf(1, speed);
    uint64_t version = generation();
    Timeline current = snapshot(version);
    if (rate == current.rate) return;
    // A reader at the old, faster rate after the sample could otherwise see
    // time run backwards on its next call. Re-sample on the writer instead.
    for (;;) {
        uint64_t state = version * kGeneration;
        __atomic_store_n(&sg_publication, state, __ATOMIC_SEQ_CST);
        atomic_thread_fence(memory_order_seq_cst);
        int64_t real = sg_realNow();
        int64_t at = project(current, real);
        unsigned index = (version + 1) & 1;
        sg_timelines[index].base = real;
        sg_timelines[index].warpedBase = at;
        sg_timelines[index].rate = rate;
        if (__atomic_compare_exchange_n(&sg_publication, &state, state + kGeneration, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST)) {
            atomic_store(&sg_committedBase, at);
            break;
        }
    }
    atomic_store_explicit(&sg_warping, true, memory_order_release);
    unsigned seen = (atomic_load(&sg_elapsedSeen) ? kElapsedRead : 0) | (atomic_load(&sg_lastSeen) ? kLastRead : 0);
    SGLog(@"mixer limit: follows %.2fx (Spotify's bucket %@)", rate,
          seen == kBothReads ? @"seen" : seen ? @"half seen, so it stays at 1.2x" : @"not seen yet");
}
