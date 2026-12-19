#import "../dispatch-clock.h"
void HarnessBeginGlyphClose(void) { HarnessStartClock(); }
void HarnessFinishGlyphClose(void) {
    HARNESS_CHECK(harnessTimers.count == 1);
    HarnessAdvanceClock(220 * NSEC_PER_MSEC);
    HarnessStopClock();
}
#define dispatch_time HarnessTime
#define dispatch_after HarnessAfter
#ifdef SG_LYRICS_TRANSLATION_ACTIVITY
#define SG_LYRICS_FIXTURE_ACTIVITY
#import "translation-activity.h"
#endif
#import "Redesigned/Kit/SGRDownload.m"
