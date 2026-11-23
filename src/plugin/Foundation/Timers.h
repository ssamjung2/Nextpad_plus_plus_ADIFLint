// Repeating and one-shot timers (ui::every, ui::after): made one way, run only while their owner lasts.
//
// Threading: the main thread: made there (asserted in a build without NDEBUG) and run on the main run loop.
#pragma once

#import <Foundation/Foundation.h>

namespace ui {

// The run-loop modes a timer runs in: the default mode, as scheduledTimerWithTimeInterval: schedules it (not while a menu is
// open or a control is tracked), or the common modes on the main run loop (then too).
enum class TimerModes { Default, Common };

// Runs `block` every `seconds`, the first time `seconds` from now, or at `firstFire` when one is given. With an owner (held
// weakly) the block isn't run once the owner is gone, and the timer stops then; with none it runs until it is invalidated.
// The timer is returned, to be invalidated. `tolerance`: how late the system may fire it (none, as every timer has now).
NSTimer *every(NSTimeInterval seconds, id owner, void (^block)(NSTimer *timer), TimerModes modes = TimerModes::Default, NSDate *firstFire = nil,
               NSTimeInterval tolerance = 0);
// Runs `block` once, `seconds` from now; otherwise as every.
NSTimer *after(NSTimeInterval seconds, id owner, void (^block)(NSTimer *timer), TimerModes modes = TimerModes::Default, NSTimeInterval tolerance = 0);

}  // namespace ui
