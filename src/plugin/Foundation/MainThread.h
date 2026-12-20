// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The main-thread rule, asserted: AppKit, the host's messages, the settings registry, the notifications and their observers, the
// panel table and the services' own state belong to the main thread (CONTRIBUTING.md, "Threading"). ADIF_ASSERT_MAIN says so where
// such code is entered. A build without NDEBUG (CMake's Debug) stops there, naming what was reached and the queue it was reached
// from; a build with NDEBUG (CMake's Release, what ships) compiles it to nothing, as <dispatch/queue.h> compiles out
// dispatch_assert_queue_debug and <assert.h> assert. NSAssert isn't used: NS_BLOCK_ASSERTIONS, which turns it off, is Xcode's, and
// CMake's Release doesn't define it.
//
// Threading: any thread: it is the check.
// See:       CONTRIBUTING.md, "Threading".
#pragma once

#ifndef NDEBUG

#include <pthread.h>

namespace mainthread {

/// Says on stderr that `what` was reached off the main thread, with the queue it was on and the file and line of the assert, and
/// aborts, as a failed assert does.
[[noreturn]] void offMain(const char *what, const char *file, int line);
/// Asserts the main thread where the registry reads and writes its store (adif_settings.h's thread check) and where any notification
/// named ADIF… is posted (one observer of every name, told on the posting thread). Installed once, before the settings are read.
void watch();

}  // namespace mainthread

/// `what` (a C string: "ADIFSpotsChangedNotification posted", "a message to Nextpad++") is the main thread's: in a build without
/// NDEBUG, reached on another thread it stops the process, naming it. `what` is evaluated only then.
#define ADIF_ASSERT_MAIN(what) (pthread_main_np() ? (void)0 : mainthread::offMain((what), __FILE__, __LINE__))

#else

#define ADIF_ASSERT_MAIN(what) ((void)0)

#endif
