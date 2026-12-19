// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The main-thread rule, asserted: see MainThread.h. Its parts: the failure, and the watch on the registry and the posts. Nothing
// here is built with NDEBUG.
#import "Foundation/MainThread.h"

#ifndef NDEBUG

#import <Foundation/Foundation.h>

#include "adif_settings.h"

#include <cstdio>
#include <cstdlib>
#include <string>

#include <dispatch/dispatch.h>

namespace mainthread {

void offMain(const char *what, const char *file, int line) {
    const char *queue = dispatch_queue_get_label(DISPATCH_CURRENT_QUEUE_LABEL);
    std::fprintf(stderr, "ADIF Lint: %s off the main thread (on the queue \"%s\"), %s:%d\n", what ? what : "(unnamed)",
                 queue && *queue ? queue : "none", file, line);
    std::fflush(stderr);
    std::abort();
}

void watch() {
    ADIF_ASSERT_MAIN("the main-thread watch installed");
    static bool watching = false;
    if (watching) return;
    watching = true;
    adif::settings::setThreadCheck([](const char *key, const char *doing) {
        ADIF_ASSERT_MAIN((*key ? "the setting " + std::string(key) + " " + doing : "the settings registry: " + std::string(doing)).c_str());
    });
    // Every post of the plugin's own notifications, on the thread that posts it: an observer delivered on the main queue
    // (ui::observeOnMain) would otherwise hide a post from another thread.
    [NSNotificationCenter.defaultCenter addObserverForName:nil
                                                    object:nil
                                                     queue:nil
                                                usingBlock:^(NSNotification *note) {
                                                    if ([note.name hasPrefix:@"ADIF"])
                                                        ADIF_ASSERT_MAIN([note.name stringByAppendingString:@" posted"].UTF8String);
                                                }];
}

}  // namespace mainthread

#endif
