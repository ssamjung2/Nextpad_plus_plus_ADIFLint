// SPDX-License-Identifier: GPL-3.0-or-later

// Waiting: the run loop run for a fixed time, or until what is awaited has come (waitUntil, for anything a fixture, timer or the
// window server answers), the plugin's queued follow-ups, the document's follow-ups, and the timers the plugin makes, captured.

#import "Harness.h"

void pump(double seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// Runs the run loop until `arrived` holds or `seconds` have passed, and says which: for what comes when it comes (a fixture's answer
// through the network's stand-ins, a timer, the window server), so a slow run waits longer instead of checking too soon. At the time
// limit the check after it fails, as it would have after a fixed wait.
bool waitUntil(const std::function<bool()> &arrived, double seconds) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!arrived()) {
        if (limit.timeIntervalSinceNow <= 0) return false;
        pump(0.05);
    }
    return true;
}
// What the plugin queues on the main queue for a moment later (dispatch_after: the Map's list 1/6 s after a change) has run once a
// marker queued for later still has: queuedAfter queues one `seconds` from now and waits for it.
bool queuedAfter(double seconds, double limit) {
    __block bool ran = false;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ ran = true; });
    return waitUntil(^bool { return ran; }, limit);
}
// The panels and tools that follow the active document (the Log Table, the log tools, Activations & Spots) do so 0.25 s after the
// plugin has checked it again and said so (ADIFDocumentChanged; ADIFLint.mm's followDocumentSoon). For each such notice the harness
// queues a marker 0.3 s on, which runs after their follow-up: documentFollowed(since) waits until they have followed a check made after
// `since` (gDocChecks before the change).
int gDocChecks = 0;
static int gDocFollowed = 0;
void watchDocument() {
    [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFDocumentChanged" object:nil queue:nil usingBlock:^(NSNotification *) {
        int n = ++gDocChecks;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ gDocFollowed = std::max(gDocFollowed, n); });
    }];
}
bool documentFollowed(int since, double limit) {
    return waitUntil([&] { return gDocFollowed > since; }, limit);
}

// The timers +[NSTimer timerWithTimeInterval:repeats:block:] makes while captureTimers is on (ui::every's, in the common modes): a
// check fires a panel's own timer (Activations & Spots' minute) rather than wait for it. Those +scheduledTimerWithTimeInterval:repeats:
// block: makes (ui::every's in the default mode: the Map's sun minute and beacons, the spot feeds', NOAA SWPC's) are kept apart, in
// gScheduledMade.
NSMutableArray<NSTimer *> *gTimersMade, *gScheduledMade;
@interface NSTimer (HarnessCapture)
@end
@implementation NSTimer (HarnessCapture)
+ (NSTimer *)harness_timerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block {
    NSTimer *t = [self harness_timerWithTimeInterval:interval repeats:repeats block:block];  // NSTimer's own: the two are exchanged
    [gTimersMade addObject:t];
    return t;
}
+ (NSTimer *)harness_scheduledTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block {
    NSTimer *t = [self harness_scheduledTimerWithTimeInterval:interval repeats:repeats block:block];  // NSTimer's own, exchanged
    [gScheduledMade addObject:t];
    return t;
}
@end
void captureTimers(bool on) {
    static bool capturing = false;
    if (on == capturing) return;
    capturing = on;
    if (on) gTimersMade = [NSMutableArray array], gScheduledMade = [NSMutableArray array];
    method_exchangeImplementations(class_getClassMethod(NSTimer.class, @selector(timerWithTimeInterval:repeats:block:)),
                                   class_getClassMethod(NSTimer.class, @selector(harness_timerWithTimeInterval:repeats:block:)));
    method_exchangeImplementations(class_getClassMethod(NSTimer.class, @selector(scheduledTimerWithTimeInterval:repeats:block:)),
                                   class_getClassMethod(NSTimer.class, @selector(harness_scheduledTimerWithTimeInterval:repeats:block:)));
}

void waitForStatus(NSWindow *w, NSString *needle, double seconds) {
    for (int i = 0; i < (int)(seconds / 0.05) && ![labelWithLines(w.contentView, 3) containsString:needle]; ++i) pump(0.05);
}

