// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Signposts: os_signpost intervals round what the plugin does that takes time (Settings' window and pages made, a Keychain query,
// TQSL's certificates read), so Instruments' os_signpost instrument shows where an open goes. They change nothing; when nothing
// records, an interval costs about a microsecond.
//
// Log:       subsystem org.nextpad.adiflint, a category each part: settings (Settings, the accounts' Keychain, TQSL's files).
// Threading: any thread: each interval has an id of its own, so intervals on two threads never pair up wrongly.
// Tests:     the harness reads each interval through the timing hook (+[ADIFSignposts setTimingHook:], by the runtime), which is
//            off (nullptr) unless a test sets it: a branch an interval. The Map's drawing has its own (Panels/Map/MapSignposts.h).
#pragma once

#include <mach/mach_time.h>
#include <os/signpost.h>

#include <cstdint>

namespace signposts {

/// The log Settings' intervals go to: subsystem org.nextpad.adiflint, category settings.
os_log_t settings();

/// Told each interval as it ends: its name, what it was for (its detail, "" none), its start and end in mach_absolute_time units,
/// and whether it ran on the main thread. Called on the interval's own thread. For the tests only.
using TimingHook = void (*)(const char *name, const char *detail, uint64_t start, uint64_t end, bool mainThread);
/// The tests' hook; nullptr (as it starts) when nothing reads the intervals.
extern TimingHook timingHook;

/// An interval SIGNPOST_INTERVAL began: ended, and told to the timing hook when one is set, at the end of its scope.
class Interval {
public:
    /// Ends the interval in os_signpost (a lambda of the macro's, as os_signpost_interval_end needs the name as a literal).
    using End = void (*)(os_log_t log, os_signpost_id_t id);
    /// Begun by SIGNPOST_INTERVAL_FOR, never made by hand; the start is read only while the timing hook is set.
    Interval(const char *name, const char *detail, os_log_t log, os_signpost_id_t id, End end)
        : name_(name), detail_(detail ? detail : ""), log_(log), id_(id), end_(end), start_(timingHook ? mach_absolute_time() : 0) {}
    /// Ends the interval, and tells the timing hook when one is set.
    ~Interval();
    Interval(const Interval &) = delete;
    Interval &operator=(const Interval &) = delete;

private:
    const char *name_, *detail_;
    os_log_t log_;
    os_signpost_id_t id_;
    End end_;
    uint64_t start_;
};

}  // namespace signposts

/// Pastes two tokens: SIGNPOST_JOIN's step, so that __LINE__ is expanded first.
#define SIGNPOST_JOIN2(a, b) a##b
/// `a` and `b` (expanded) as one name: each interval's variables are named by their line.
#define SIGNPOST_JOIN(a, b) SIGNPOST_JOIN2(a, b)
/// An interval named `literal` (a string literal, as os_signpost's macros need) in `log`, from here to the end of the enclosing
/// scope; `detail` (a C string, or nullptr) says what it was for, in Instruments and to the timing hook.
#define SIGNPOST_INTERVAL_FOR(log, literal, detail)                                                                              \
    const os_log_t SIGNPOST_JOIN(signpostLog, __LINE__) = (log);                                                                 \
    const os_signpost_id_t SIGNPOST_JOIN(signpostId, __LINE__) = os_signpost_id_generate(SIGNPOST_JOIN(signpostLog, __LINE__)); \
    const char *SIGNPOST_JOIN(signpostDetail, __LINE__) = (detail);                                                              \
    os_signpost_interval_begin(SIGNPOST_JOIN(signpostLog, __LINE__), SIGNPOST_JOIN(signpostId, __LINE__), literal, "%{public}s",  \
                               SIGNPOST_JOIN(signpostDetail, __LINE__) ? SIGNPOST_JOIN(signpostDetail, __LINE__) : "");         \
    const signposts::Interval SIGNPOST_JOIN(signpostInterval, __LINE__)(                                                         \
        literal, SIGNPOST_JOIN(signpostDetail, __LINE__), SIGNPOST_JOIN(signpostLog, __LINE__), SIGNPOST_JOIN(signpostId, __LINE__), \
        [](os_log_t l, os_signpost_id_t i) { os_signpost_interval_end(l, i, literal); })
/// An interval named `literal` in `log`, with no detail.
#define SIGNPOST_INTERVAL(log, literal) SIGNPOST_INTERVAL_FOR(log, literal, nullptr)
