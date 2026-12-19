// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's signposts: an os_signpost interval for each frame, each layer it draws, the Night pass, the parks placed, the
// terrain, the paths projected, each kept thing made again (MapCaches.h: a cache's miss), the hit test under the pointer, a view
// change, a gesture (from its first step to its end, each step, and from its end until its sharp frame is drawn) and the list's
// refill, so Instruments' os_signpost instrument shows where a frame goes. They draw nothing. When nothing records, an interval
// costs some 0.6 µs (measured on an M2 Max): about 40 of them a frame.
//
// Log:       subsystem org.nextpad.adiflint, category map.
// Threading: the main thread (the drawing and the list).
// Tests:     the Map benchmark (tools/map-benchmark.sh) reads each interval's time through the timing hook, which is off
//            (nullptr) unless the benchmark sets it (+[ADIFMapView setTimingHook:]): a branch an interval.
#pragma once

#include <mach/mach_time.h>
#include <os/signpost.h>

#include <cstdint>

namespace mapview {

/// The log the Map's signposts go to: subsystem org.nextpad.adiflint, category map.
os_log_t signposts();

/// Told each interval as it ends: its name, and its start and end in mach_absolute_time units. For the benchmark only.
using TimingHook = void (*)(const char *name, uint64_t start, uint64_t end);
/// The benchmark's hook; nullptr (as it starts) when nothing reads the intervals.
extern TimingHook timingHook;

/// The end of an interval MAP_INTERVAL began: its signpost, then the timing hook's call when one is set.
struct IntervalEnd {
    const char *name;  ///< the interval's name, a string literal
    void (*end)();     ///< ends its signpost interval (the os_signpost_interval_end MAP_INTERVAL wrote)
    uint64_t start;    ///< its start for the timing hook (mach_absolute_time), 0 when the hook was off
    /// Taken at the interval's start: its start read only while the timing hook is on.
    IntervalEnd(const char *n, void (*e)()) : name(n), end(e), start(timingHook ? mach_absolute_time() : 0) {}
    /// The interval ended as the scope ends: its signpost, then the hook, when one is set.
    ~IntervalEnd() {
        end();
        if (timingHook) timingHook(name, start, mach_absolute_time());
    }
    IntervalEnd(const IntervalEnd &) = delete;
    IntervalEnd &operator=(const IntervalEnd &) = delete;
};

/// An interval begun by hand, one that runs from one call to another (a gesture's): its start for the timing hook, 0 when it is off.
inline uint64_t intervalStart() { return timingHook ? mach_absolute_time() : 0; }
/// An interval begun by hand ended: the hook told, when it was on as it began.
inline void intervalEnded(const char *name, uint64_t start) {
    if (timingHook && start) timingHook(name, start, mach_absolute_time());
}

}  // namespace mapview

/// An interval named `literal` begun here and ended by MAP_INTERVAL_END with the same name and `start` (a uint64_t kept between them),
/// for one that spans calls; at most one of a name at a time.
#define MAP_INTERVAL_BEGIN(literal, start)                                                \
    do {                                                                                  \
        os_signpost_interval_begin(mapview::signposts(), OS_SIGNPOST_ID_EXCLUSIVE, literal); \
        (start) = mapview::intervalStart();                                               \
    } while (0)
/// The end of an interval MAP_INTERVAL_BEGIN began, with its name and the `start` it set: its signpost, then the timing hook.
#define MAP_INTERVAL_END(literal, start)                                                  \
    do {                                                                                  \
        os_signpost_interval_end(mapview::signposts(), OS_SIGNPOST_ID_EXCLUSIVE, literal);  \
        mapview::intervalEnded(literal, start);                                           \
    } while (0)

/// Pastes two tokens (MAP_INTERVAL_JOIN's step, so that its arguments are expanded first).
#define MAP_INTERVAL_JOIN2(a, b) a##b
/// Pastes two tokens, expanded: MAP_INTERVAL's variable named for its line, so several in one scope don't clash.
#define MAP_INTERVAL_JOIN(a, b) MAP_INTERVAL_JOIN2(a, b)
/// An interval named `literal` from here to the end of the enclosing scope. The name is a string literal, as os_signpost's macros
/// need (os/signpost.h); intervals of one name never overlap (the main thread), so they share OS_SIGNPOST_ID_EXCLUSIVE.
#define MAP_INTERVAL(literal)                                                                  \
    os_signpost_interval_begin(mapview::signposts(), OS_SIGNPOST_ID_EXCLUSIVE, literal);       \
    const mapview::IntervalEnd MAP_INTERVAL_JOIN(mapInterval, __LINE__)(literal, [] {          \
        os_signpost_interval_end(mapview::signposts(), OS_SIGNPOST_ID_EXCLUSIVE, literal);     \
    })
