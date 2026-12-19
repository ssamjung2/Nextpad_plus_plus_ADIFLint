// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Repeating and one-shot timers: see Timers.h. Its parts: a timer made, and the shared tick on the second.
#import "Foundation/Timers.h"

#import "Foundation/MainThread.h"

#include <algorithm>
#include <cmath>

// A clock on the shared tick: its block, while its owner lasts and until invalidated.
@interface ADIFSecondTick : NSObject <ADIFTicking>
@property(nonatomic, weak) id owner;
@property(nonatomic, copy) void (^block)(void);
@property(nonatomic) BOOL invalidated;
@end

namespace {

NSTimer *make(NSTimeInterval seconds, BOOL repeats, id owner, void (^block)(NSTimer *), ui::TimerModes modes, NSDate *firstFire,
              NSTimeInterval tolerance) {
    // The default mode's timer goes on the current thread's run loop, which a queue's thread doesn't run: there it would never fire.
    ADIF_ASSERT_MAIN("a timer made (ui::every, ui::after)");
    void (^run)(NSTimer *) = block;
    if (owner) {
        __weak id weakOwner = owner;
        run = ^(NSTimer *timer) {
            if (!weakOwner) {  // its owner is gone: nothing more to do
                [timer invalidate];
                return;
            }
            block(timer);
        };
    }
    NSTimer *timer;
    if (modes == ui::TimerModes::Default && !firstFire) {
        timer = [NSTimer scheduledTimerWithTimeInterval:seconds repeats:repeats block:run];  // the current run loop's default mode
    } else {
        timer = [NSTimer timerWithTimeInterval:seconds repeats:repeats block:run];
        if (firstFire) timer.fireDate = firstFire;
        [NSRunLoop.mainRunLoop addTimer:timer forMode:modes == ui::TimerModes::Common ? NSRunLoopCommonModes : NSDefaultRunLoopMode];
    }
    if (tolerance > 0) timer.tolerance = tolerance;  // none is a timer's own
    return timer;
}

}  // namespace

namespace ui {

NSTimer *every(NSTimeInterval seconds, id owner, void (^block)(NSTimer *timer), TimerModes modes, NSDate *firstFire, NSTimeInterval tolerance) {
    return make(seconds, YES, owner, block, modes, firstFire, std::max(tolerance, seconds / 10));
}

NSTimer *after(NSTimeInterval seconds, id owner, void (^block)(NSTimer *timer), TimerModes modes, NSTimeInterval tolerance) {
    return make(seconds, NO, owner, block, modes, nil, tolerance);
}

}  // namespace ui

#pragma mark - The shared tick on the second

namespace {

NSMutableArray<ADIFSecondTick *> *gTicks;  // the clocks on it, in the order they came
NSTimer *gSecond;                          // its timer, while it has a clock

// Each clock still ticking runs, in order; one that stopped leaves, and the timer with the last.
void tickClocks() {
    for (ADIFSecondTick *t in [gTicks copy]) {
        if (t.valid) t.block();
        else [gTicks removeObject:t];
    }
    if (gTicks.count) return;
    [gSecond invalidate];
    gSecond = nil;
}

}  // namespace

@implementation ADIFSecondTick
- (BOOL)isValid {
    return !_invalidated && _owner;
}
- (void)invalidate {
    _invalidated = YES;
}
@end

namespace ui {

id<ADIFTicking> onTheSecond(id owner, void (^block)(void)) {
    ADIF_ASSERT_MAIN("a clock on the shared tick (ui::onTheSecond)");
    ADIFSecondTick *t = [[ADIFSecondTick alloc] init];
    t.owner = owner;
    t.block = block;
    if (!gTicks) gTicks = [NSMutableArray array];
    [gTicks addObject:t];
    if (!gSecond || !gSecond.valid) {
        // Each fire reckoned from the first, a hundredth after a whole second: the clocks' seconds turn together, and with the clock's.
        const double wait = 1 - std::fmod(NSDate.date.timeIntervalSince1970, 1);
        gSecond = every(1, nil, ^(NSTimer *) { tickClocks(); }, TimerModes::Common, [NSDate dateWithTimeIntervalSinceNow:wait + 0.01]);
    }
    return t;
}

}  // namespace ui
