// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Observing a notification (ui::observe): the plugin's one way to add an observer, delivered at once on the posting thread, and
// removed with an owner.
//
// Threading: the main thread: observers are added there, and ui::observe's are delivered on the posting thread, which the rule
//            makes the main thread (asserted in a build without NDEBUG, Foundation/MainThread.h).
// See:       docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "Observe a notification".
#pragma once

#import <Foundation/Foundation.h>

namespace ui {

/// Runs `block` for each `name` that `object` posts (anyone, when nil) to `center` (nil: the default centre), at once on the
/// posting thread, as `queue:nil` delivers it; in builds without NDEBUG it asserts that this is the main thread, naming the
/// notification. With an owner, it is removed when the owner is deallocated: pass one only where the block reaches its owner
/// through a weak reference and does nothing once it is gone, so the removal can't be seen. With none it lasts for the plugin's
/// life. The token returned removes it sooner (removeObserver:). Added on the main thread only (asserted).
id observe(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center = nil);
/// As observe, but delivered on the main queue (NSOperationQueue.mainQueue), with no check of the posting thread.
id observeOnMain(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center = nil);

}  // namespace ui
