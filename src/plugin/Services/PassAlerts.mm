// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The satellites watched and their notifications (interface in PassAlerts.h). UNUserNotificationCenter's delegate is the host's and
// left alone: with none, macOS shows a notification in front of the host too.
//
// See: https://developer.apple.com/documentation/usernotifications (read 2026-12-28).
#import "Services/PassAlerts.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Strings.h"

#import <UserNotifications/UserNotifications.h>

#include "adif_settings.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <ctime>

namespace passalerts {

namespace {

NSString *const kPrefix = @"adiflint.pass.";
constexpr size_t kMost = 40;  // macOS keeps 64 of an app's at most

// None in a process that isn't an app (the harness): asking for its center would raise.
UNUserNotificationCenter *center() {
    return NSBundle.mainBundle.bundleIdentifier.length ? UNUserNotificationCenter.currentNotificationCenter : nil;
}

std::string clockOf(double unixTime) {
    const time_t at = (time_t)std::llround(unixTime);
    struct tm utc {};
    char text[8] = "";
    if (gmtime_r(&at, &utc)) std::strftime(text, sizeof text, "%H:%M", &utc);
    return text;
}

}  // namespace

std::vector<long long> watched() {
    std::vector<long long> out;
    for (const std::string &one : adif::settings::mapWatchSatellites.items())
        if (const long long catalog = std::atoll(one.c_str()); catalog > 0) out.push_back(catalog);
    return out;
}

bool watching(long long catalog) {
    const std::vector<long long> all = watched();
    return std::find(all.begin(), all.end(), catalog) != all.end();
}

void setWatching(long long catalog, bool on, void (^denied)(void)) {
    ADIF_ASSERT_MAIN("the satellites watched");
    std::vector<long long> all = watched();
    all.erase(std::remove(all.begin(), all.end(), catalog), all.end());
    if (on) all.push_back(catalog);
    std::string text;
    for (const long long one : all) text += (text.empty() ? "" : ",") + std::to_string(one);
    adif::settings::mapWatchSatellites.set(text);
    if (!on) return;
    [center() requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
                            completionHandler:^(BOOL granted, NSError *) {
                                if (!granted && denied) dispatch_async(dispatch_get_main_queue(), denied);
                            }];
}

std::string titleOf(const Pass &pass) { return trf("{satellite} rises at {time} UTC", {{"satellite", pass.name}, {"time", clockOf(pass.rise)}}); }

std::string textOf(const Pass &pass) {
    return trf("Up for {minutes} min, {elevation}° at its highest.", {{"minutes", std::to_string(std::lround((pass.set - pass.rise) / 60))},
                                                                     {"elevation", std::to_string(std::lround(pass.highest))}});
}

void schedule(const std::vector<Pass> &passes) {
    ADIF_ASSERT_MAIN("the passes' notifications");
    UNUserNotificationCenter *to = center();
    if (!to) return;
    const double now = NSDate.date.timeIntervalSince1970;
    std::vector<Pass> next;
    for (const Pass &p : passes)
        if (p.highest >= kLeastElevation && p.rise > now + 5 && p.set > p.rise) next.push_back(p);
    std::sort(next.begin(), next.end(), [](const Pass &a, const Pass &b) { return a.rise < b.rise; });
    if (next.size() > kMost) next.resize(kMost);
    NSMutableArray<UNNotificationRequest *> *requests = [NSMutableArray array];
    for (const Pass &p : next) {
        if (p.rise - kBefore <= now) continue;  // its notification has been, or it is too late for one
        UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
        content.title = ADIFString(titleOf(p));
        content.body = ADIFString(textOf(p));
        content.sound = UNNotificationSound.defaultSound;
        [requests addObject:[UNNotificationRequest
                                requestWithIdentifier:[NSString stringWithFormat:@"%@%lld.%zu", kPrefix, p.catalog, (size_t)requests.count]
                                              content:content
                                              trigger:[UNTimeIntervalNotificationTrigger triggerWithTimeInterval:p.rise - kBefore - now repeats:NO]]];
    }
    [to getPendingNotificationRequestsWithCompletionHandler:^(NSArray<UNNotificationRequest *> *waiting) {
        NSMutableArray<NSString *> *old = [NSMutableArray array];
        for (UNNotificationRequest *r in waiting)
            if ([r.identifier hasPrefix:kPrefix]) [old addObject:r.identifier];
        [to removePendingNotificationRequestsWithIdentifiers:old];
        for (UNNotificationRequest *r in requests) [to addNotificationRequest:r withCompletionHandler:nil];
    }];
}

}  // namespace passalerts
