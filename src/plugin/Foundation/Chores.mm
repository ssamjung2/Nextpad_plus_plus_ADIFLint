// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Chores: see Chores.h. Its parts: the chores kept, a run (from the scheduler's queue to the main thread), and the tests' entries.
#import "Foundation/Chores.h"

#import "Foundation/MainThread.h"
#import "Foundation/Strings.h"
#import "Foundation/Timers.h"

#include "adif_settings.h"

#include <pthread.h>

#include <map>
#include <string>

namespace chores {
namespace {

// Each application has one namespace of activity identifiers, and an activity registered under an identifier already in use
// replaces that one's criteria (xpc/activity.h, xpc_activity_register, which NSBackgroundActivityScheduler.h says it fronts; macOS
// 27.2 SDK, read 2026-12-02). The plugin's chores share Nextpad++'s namespace, so they are named in the plugin's family, one
// scheduler kept for each.
NSString *const kFamily = @"org.nextpad.adiflint.chore.";

struct Chore {
    NSBackgroundActivityScheduler *scheduler = nil;
    Work work = nil;
    NSTimeInterval firstAfter = -1;  // the first run's delay (none: -1)
    NSTimer *first = nil;            // the first run's timer, until it fires
    unsigned long made = 0;          // which scheduling this is (the tests tell a chore scheduled again from the one before)
};
std::map<std::string, Chore> gChores;  // the main thread's
unsigned long gMade = 0;
std::map<std::string, bool> gWorkOnMain;  // the tests': whether each chore's last run started its work on the main thread

// Who answers shouldDefer during a run: the scheduler, in a run the system started; nobody (NO), in the first run, the plugin's
// own; the test, in one it started.
enum class Asked { Scheduler, Nobody, TestGoesOn, TestDefers };

NSString *identifierOf(const std::string &name) { return [kFamily stringByAppendingString:ADIFString(name)]; }

// On the main thread: the chore's work, unless the chore was stopped (or scheduled again) since the system called its block.
void runOnMain(const std::string &name, NSBackgroundActivityScheduler *scheduler, NSBackgroundActivityCompletionHandler completion,
               Asked asked) {
    ADIF_ASSERT_MAIN(("a chore's work (" + ADIFStd(identifierOf(name)) + ")").c_str());
    auto it = gChores.find(name);
    if (it == gChores.end() || !scheduler || it->second.scheduler != scheduler) {
        // Invalidating a scheduler doesn't stop a run under way (NSBackgroundActivityScheduler.h, invalidate): it ends here, undone.
        completion(NSBackgroundActivityResultFinished);
        return;
    }
    gWorkOnMain[name] = pthread_main_np() != 0;
    __block bool ended = false;
    Finished finished = ^(Ended how) {
        if (ended) return;
        ended = true;
        completion(how == Ended::Deferred ? NSBackgroundActivityResultDeferred : NSBackgroundActivityResultFinished);
    };
    ShouldDefer shouldDefer = ^BOOL {
        // The scheduler answers while its run lasts, its block returned included, until the completion is called; asked after
        // that, it raises NSRangeException ("may only be called during the invocation of the activity block or asynchronous
        // activity": seen on macOS 27.2, 2026-12-02).
        if (ended) return NO;
        return asked == Asked::Scheduler ? scheduler.shouldDefer : asked == Asked::TestDefers;
    };
    it->second.work(shouldDefer, finished);
}

// On the scheduler's queue (or a test's, standing for it): the work handed to the main thread, which owns what a chore touches
// (settings, notifications, the services' state). The name is copied: a block keeps a C++ reference as a reference, and the caller's
// string is gone by the time the main queue runs it.
void handOver(std::string name, NSBackgroundActivityScheduler *scheduler, NSBackgroundActivityCompletionHandler completion, Asked asked) {
    dispatch_async(dispatch_get_main_queue(), ^{ runOnMain(name, scheduler, completion, asked); });
}

}  // namespace

void schedule(const char *name, NSTimeInterval interval, NSTimeInterval tolerance, Work work, NSTimeInterval firstAfter) {
    ADIF_ASSERT_MAIN("a chore scheduled (chores::schedule)");
    stop(name);
    std::string key = name;
    NSBackgroundActivityScheduler *scheduler = [[NSBackgroundActivityScheduler alloc] initWithIdentifier:identifierOf(key)];
    scheduler.repeats = YES;
    scheduler.interval = interval;
    // The system's default is half the interval, but the property reads 0 until set (macOS 27.2): set, so it reads as given.
    scheduler.tolerance = tolerance;
    // qualityOfService stays NSQualityOfServiceBackground, "the recommended value for most activities" (NSBackgroundActivityScheduler.h).
    gChores[key] = {scheduler, work, firstAfter, nil, ++gMade};
    if (firstAfter >= 0)
        gChores[key].first = ui::after(firstAfter, nil, ^(NSTimer *) {
            auto it = gChores.find(key);
            if (it == gChores.end() || it->second.scheduler != scheduler) return;
            it->second.first = nil;
            runOnMain(key, scheduler, ^(NSBackgroundActivityResult) {}, Asked::Nobody);
        }, ui::TimerModes::Default, firstAfter);
    __weak NSBackgroundActivityScheduler *weakScheduler = scheduler;  // it keeps this block: no cycle
    [scheduler scheduleWithBlock:^(NSBackgroundActivityCompletionHandler completion) {
        // On a serial background queue of the system's (com.apple.xpc.activity.<identifier>, seen on macOS 27.2).
        handOver(key, weakScheduler, completion, Asked::Scheduler);
    }];
}

void stop(const char *name) {
    ADIF_ASSERT_MAIN("a chore stopped (chores::stop)");
    auto it = gChores.find(name);
    if (it == gChores.end()) return;
    [it->second.scheduler invalidate];
    [it->second.first invalidate];
    gChores.erase(it);
}

bool scheduled(const char *name) {
    ADIF_ASSERT_MAIN("a chore asked after (chores::scheduled)");
    return gChores.count(name) != 0;
}

}  // namespace chores

#pragma mark - Entries for the tests

// Reached through the runtime (as +[ADIFSignposts setTimingHook:]): no header names them.
@interface ADIFChores : NSObject
@end

@implementation ADIFChores

// The chore `name`'s scheduler as the system was given it: identifier, interval, tolerance, repeats, qualityOfService; firstAfter
// (-1 none) and firstPending (its timer not fired yet); made (larger each time a chore is scheduled). nil when none is scheduled.
+ (NSDictionary *)choreForTests:(NSString *)name {
    auto it = chores::gChores.find(ADIFStd(name));
    if (it == chores::gChores.end()) return nil;
    NSBackgroundActivityScheduler *s = it->second.scheduler;
    return @{
        @"identifier" : s.identifier,
        @"interval" : @(s.interval),
        @"tolerance" : @(s.tolerance),
        @"repeats" : @(s.repeats),
        @"qualityOfService" : @(s.qualityOfService),
        @"firstAfter" : @(it->second.firstAfter),
        @"firstPending" : @(it->second.first != nil),
        @"made" : @(it->second.made)
    };
}

// Runs the chore `name` once as its scheduler does, handed over from a background queue, shouldDefer answering `deferring`. `done`
// is told on the main queue the result the scheduler would be told (an NSBackgroundActivityResult) and whether the work started on
// the main thread. NO when no chore of that name is scheduled.
+ (BOOL)runForTests:(NSString *)name deferring:(BOOL)deferring done:(void (^)(NSInteger result, BOOL workOnMain))done {
    std::string key = ADIFStd(name);
    auto it = chores::gChores.find(key);
    if (it == chores::gChores.end()) return NO;
    NSBackgroundActivityScheduler *scheduler = it->second.scheduler;
    dispatch_queue_t queue = dispatch_queue_create(
        "org.nextpad.adiflint.chore.tests", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_BACKGROUND, 0));
    dispatch_async(queue, ^{
        chores::handOver(key, scheduler, ^(NSBackgroundActivityResult result) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(result, chores::gWorkOnMain[key]); });
        }, deferring ? chores::Asked::TestDefers : chores::Asked::TestGoesOn);
    });
    return YES;
}

// Keeps `seconds` (a time, in seconds since 1970) as `key`, a number the plugin keeps for itself (a chore's last run, such as
// dbLastBackupEpoch or adifCheckedAt), through its declaration; NO for any other key.
+ (BOOL)setTimeForTests:(NSString *)key to:(long long)seconds {
    std::string k = ADIFStd(key);
    const adif::settings::Spec *spec = adif::settings::declarationOf(k);
    if (!spec || k != spec->key || spec->type != adif::settings::Type::number || spec->kind != adif::settings::Kind::internal) return NO;
    adif::settings::setTextNamed(k, std::to_string(seconds));
    return YES;
}

@end
