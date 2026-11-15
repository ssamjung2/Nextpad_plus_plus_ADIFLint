// Observing a notification (ui::observe): delivered as the plugin's observers always were, and removed with an owner.
#pragma once

#import <Foundation/Foundation.h>

namespace ui {

// Runs `block` for each `name` that `object` posts (anyone, when nil) to `center` (nil: the default centre), at once on the
// posting thread, as `queue:nil` delivers it; in builds without NDEBUG it asserts that this is the main thread. With an
// owner, it is removed when the owner is deallocated: pass one only where the block reaches its owner through a weak
// reference and does nothing once it is gone, so the removal can't be seen. With none it lasts for the plugin's life. The
// token returned removes it sooner (removeObserver:).
id observe(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center = nil);
// The same, delivered on the main queue (NSOperationQueue.mainQueue), for the observers that are given it.
id observeOnMain(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center = nil);

}  // namespace ui
