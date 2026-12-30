// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Chores: the plugin's work on a schedule of an hour or more (the local database's upkeep, the weekly look for a newer ADIF
// version), each given to the system's NSBackgroundActivityScheduler, which runs it when energy, heat and load allow. A view's
// repeating tick is a timer's (ui::every, Foundation/Timers.h).
//
// Identifiers: org.nextpad.adiflint.chore.<name>, the system's record of each across launches (never renamed).
// Threading:   scheduled, stopped and run on the main thread: the scheduler calls its block on a queue of its own, which hands the
//              work to the main queue; the scheduler is told when the work has ended.
// Tests:       +[ADIFChores choreForTests:], runForTests:deferring:done: and setTimeForTests:to:, by the runtime (no header names them).
// See:         CONTRIBUTING.md, "Threading"; docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "Do a chore".
#pragma once

#import <Foundation/Foundation.h>

namespace chores {

/// How a chore's work ended: done, or cut short where it could stop safely because the system asked (what is left still due, so
/// the system runs the chore again when conditions allow).
enum class Ended { Done, Deferred };

/// Whether the system asks the work to stop where it safely can (the scheduler's shouldDefer while the run lasts; NO once it has
/// ended). Main thread.
using ShouldDefer = BOOL (^)(void);
/// Tells the system the run has ended: once, on the main thread, when the work returns or when work it started ends. A second
/// call does nothing.
using Finished = void (^)(Ended ended);
/// A chore's work, run on the main thread each time the system runs the chore. It must call `finished`, or the chore isn't run
/// again.
using Work = void (^)(ShouldDefer shouldDefer, Finished finished);

/// Schedules the chore `name` (lower case: its identifier is org.nextpad.adiflint.chore.<name>) to run about every `interval`
/// seconds, the system choosing the moment within `tolerance` before or after each nominal time; the first is `interval` from
/// now. With `firstAfter` (seconds, 0 or more) it also runs once that long from now, by a timer that may come as long again
/// late: a run of the plugin's own, which shouldDefer never asks to stop. One of that name already scheduled is stopped first.
/// Main thread.
void schedule(const char *name, NSTimeInterval interval, NSTimeInterval tolerance, Work work, NSTimeInterval firstAfter = -1);
/// Stops the chore `name`: its scheduler invalidated and its first run's timer too, so it isn't run again, and a run already on
/// its way to the main thread does nothing. Main thread.
void stop(const char *name);
/// Whether the chore `name` is scheduled. Main thread.
bool scheduled(const char *name);

}  // namespace chores
