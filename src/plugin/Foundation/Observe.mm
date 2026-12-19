// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Observing a notification: see Observe.h. Its parts: an observer's token kept by its owner, and the observers' one way in.
#import "Foundation/Observe.h"

#import "Foundation/MainThread.h"

#import <objc/runtime.h>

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
    ADIF_ASSERT_MAIN([@"an observer added for " stringByAppendingString:name ?: @"every notification"].UTF8String);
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
        ADIF_ASSERT_MAIN([note.name stringByAppendingString:@", observed with ui::observe, posted"].UTF8String);
        run(note);
    };
#endif
    return add(name, object, nil, owner, block, center);
}

id observeOnMain(NSNotificationName name, id object, id owner, void (^block)(NSNotification *note), NSNotificationCenter *center) {
    return add(name, object, NSOperationQueue.mainQueue, owner, block, center);
}

}  // namespace ui
