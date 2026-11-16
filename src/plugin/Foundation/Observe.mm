// Observing a notification (Observe.h): the observers' one way in, and their removal with an owner.
#import "Foundation/Observe.h"

#import <objc/runtime.h>

#include <cassert>

// An observer's token, attached to its owner: when the owner is deallocated, this goes with it and removes the observer.
@interface ADIFObservation : NSObject {
@public
    NSNotificationCenter *_center;
    id _token;
}
@end

@implementation ADIFObservation
- (void)dealloc {
    [_center removeObserver:_token];
}
@end

namespace {

id add(NSNotificationName name, id object, NSOperationQueue *queue, id owner, void (^block)(NSNotification *), NSNotificationCenter *center) {
    if (!center) center = NSNotificationCenter.defaultCenter;
    id token = [center addObserverForName:name object:object queue:queue usingBlock:block];
    if (owner) {
        ADIFObservation *kept = [ADIFObservation new];
        kept->_center = center;
        kept->_token = token;
        objc_setAssociatedObject(owner, (__bridge const void *)kept, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);  // its own key: an owner may have many
    }
    return token;
}

}  // namespace

namespace ui {

id observe(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center) {
#ifndef NDEBUG
    void (^run)(NSNotification *) = block;
    block = ^(NSNotification *note) {
        // Delivered on the posting thread: an observer that touches views is safe only while every post is on the main thread.
        assert(NSThread.isMainThread && "a notification observed with ui::observe was posted off the main thread");
        run(note);
    };
#endif
    return add(name, object, nil, owner, block, center);
}

id observeOnMain(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center) {
    return add(name, object, NSOperationQueue.mainQueue, owner, block, center);
}

}  // namespace ui
