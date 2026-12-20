// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Signposts: see Signposts.h. Its parts: the logs, an interval's end, and the tests' way to set the timing hook.
#import "Foundation/Signposts.h"

#import <Foundation/Foundation.h>

#include <pthread.h>

namespace signposts {

os_log_t settings() {
    static os_log_t log = os_log_create("org.nextpad.adiflint", "settings");
    return log;
}

TimingHook timingHook = nullptr;

Interval::~Interval() {
    end_(log_, id_);
    if (TimingHook hook = timingHook) hook(name_, detail_, start_, mach_absolute_time(), pthread_main_np() != 0);
}

}  // namespace signposts

// The tests' entry, reached through the runtime (as the Map benchmark's +[ADIFMapView setTimingHook:]): no header names it.
@interface ADIFSignposts : NSObject
+ (void)setTimingHook:(signposts::TimingHook)hook;
@end

@implementation ADIFSignposts
+ (void)setTimingHook:(signposts::TimingHook)hook {
    signposts::timingHook = hook;
}
@end
