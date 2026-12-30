// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Repeating and one-shot timers (ui::every, ui::after): made one way, run only while their owner lasts. The clocks' shared tick on
// the second (ui::onTheSecond).
//
// Threading: the main thread: made there (asserted in a build without NDEBUG) and run on the main run loop.
// See:       docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "Repeat work"; Foundation/Chores.h for work an hour or more apart.
#pragma once

#import <Foundation/Foundation.h>

/// A clock's place on the shared tick (ui::onTheSecond), stopped as a timer is.
@protocol ADIFTicking <NSObject>
/// Still ticking: neither invalidated nor its owner gone.
@property(nonatomic, readonly, getter=isValid) BOOL valid;
/// No more ticks; the shared timer stops with the last clock.
- (void)invalidate;
@end

namespace ui {

/// The run-loop modes a timer runs in: the default mode, as scheduledTimerWithTimeInterval: schedules it (not while a menu is
/// open or a control is tracked), or the common modes on the main run loop (then too).
enum class TimerModes { Default, Common };

/// Runs `block` every `seconds`, the first time `seconds` from now, or at `firstFire` when one is given. With an owner (held
/// weakly) the block isn't run once the owner is gone, and the timer stops then; with none it runs until it is invalidated.
/// The timer is returned, to be invalidated. `tolerance`: how late the system may fire it, at least a tenth of `seconds` (Apple's
/// rule for a repeating timer, so the system can group wake-ups; each fire is still reckoned from the first, so a clock doesn't
/// drift). Main thread (asserted).
NSTimer *every(NSTimeInterval seconds, id owner, void (^block)(NSTimer *timer), TimerModes modes = TimerModes::Default,
               NSDate *firstFire = nil, NSTimeInterval tolerance = 0);
/// Runs `block` once, `seconds` from now; otherwise as every, but `tolerance` as given (none by default).
NSTimer *after(NSTimeInterval seconds, id owner, void (^block)(NSTimer *timer), TimerModes modes = TimerModes::Default,
               NSTimeInterval tolerance = 0);
/// Runs `block` as each second of the clock turns, for every clock at once: one timer (ui::every's, in the common modes, so a clock
/// keeps time while a menu is open or a window is resized) fired a hundredth of a second after each whole second, made with the first
/// clock and stopped with the last. While `owner` lasts (held weakly) and until invalidated. Its caller pauses it while it isn't seen
/// (invalidated, and asked for again as it shows).
id<ADIFTicking> onTheSecond(id owner, void (^block)(void));

}  // namespace ui
