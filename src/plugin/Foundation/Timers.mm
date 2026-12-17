// Repeating and one-shot timers (Timers.h): scheduled as the plugin's timers always were, and stopped with their owner.
#import "Foundation/Timers.h"

#import "Foundation/MainThread.h"

#include <algorithm>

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
