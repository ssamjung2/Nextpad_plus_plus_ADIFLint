// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's waits: the run loop run for a fixed time, or until what is awaited has come (waitUntil, for anything a fixture, timer
// or the window server answers); the plugin's queued follow-ups; the document's follow-ups; the timers the plugin makes, captured;
// and a status line's words. The declarations are in Harness.h.

#import "Harness.h"

void pump(double seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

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
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(),
                       ^{ gDocFollowed = std::max(gDocFollowed, n); });
    }];
}
bool documentFollowed(int since, double limit) {
    return waitUntil([&] { return gDocFollowed > since; }, limit);
}

// Captured so that a check fires a panel's own timer (Activations & Spots' minute) rather than wait for it. The scheduled ones
// (ui::every's in the default mode, Foundation/Timers.mm) are kept apart.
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

