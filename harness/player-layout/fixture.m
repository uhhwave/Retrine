#import <UIKit/UIKit.h>
#import "Core/SGDataRoot.h"
#import "../harness-fail.h"

NSURL *layoutHome;
uint64_t layoutTime;
unsigned layoutRootReads;

static NSURL *fixtureRoot(NSSearchPathDirectory directory) {
    HARNESS_CHECK(directory == NSApplicationSupportDirectory && layoutHome);
    layoutRootReads++;
    return layoutHome;
}

#define SGDataRoot fixtureRoot
#define clock_gettime_nsec_np(clock) layoutTime
#import "Diagnostics/SGPlayerLayout.m"
