// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Text between the plugin and the core: see Strings.h.
#import "Foundation/Strings.h"
#include "adif_tools.h"

#include <os/lock.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>

NSString *ADIFString(const std::string &s) {
    NSString *r = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding];
    return r ?: [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSISOLatin1StringEncoding];
}

std::string ADIFStd(NSString *s) {
    const char *p = s.UTF8String;
    return p ? std::string(p) : std::string();
}

int ADIFNaturalCompare(const std::string &a, const std::string &b) { return adif::naturalCompare(a, b); }

std::string ADIFJoined(const std::vector<std::string> &v, const char *sep) {
    std::string out;
    for (const std::string &s : v) out += (out.empty() ? "" : sep) + s;
    return out;
}

#pragma mark - Counts

namespace {

// The formatters for counts, one for each number of decimals, kept rather than made for each count, until the region changes: a
// formatter keeps what its locale said when it was made, so the change notice drops them all. Used, never changed, from any thread (NSNumberFormatter is
// thread-safe on macOS 10.9 and later, used so); the lock guards only the cache. ADIFLINT_TEST_REGION (the harness's) names a region
// in place of the Mac's, so that a check reading a count doesn't depend on the Mac it runs on.
os_unfair_lock countLock = OS_UNFAIR_LOCK_INIT;
NSNumberFormatter *countFormatters[3];
std::string countRegion;  // the test's region the formatters were made for; empty: the Mac's

NSNumberFormatter *countFormatter(int decimals) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSCurrentLocaleDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *) {
                                                        os_unfair_lock_lock(&countLock);
                                                        for (NSNumberFormatter *__strong &f : countFormatters) f = nil;
                                                        os_unfair_lock_unlock(&countLock);
                                                    }];
    });
    const char *test = getenv("ADIFLINT_TEST_REGION");
    std::string region = test ? test : "";
    os_unfair_lock_lock(&countLock);
    if (region != countRegion) {
        for (NSNumberFormatter *__strong &f : countFormatters) f = nil;
        countRegion = region;
    }
    NSNumberFormatter *f = countFormatters[decimals];
    if (!f) {
        f = [[NSNumberFormatter alloc] init];
        f.numberStyle = NSNumberFormatterDecimalStyle;
        f.locale = region.empty() ? NSLocale.autoupdatingCurrentLocale : [NSLocale localeWithLocaleIdentifier:@(region.c_str())];
        f.minimumFractionDigits = f.maximumFractionDigits = (NSUInteger)decimals;
        countFormatters[decimals] = f;
    }
    os_unfair_lock_unlock(&countLock);
    return f;
}

}  // namespace

std::string ADIFCount(double n, int decimals) {
    decimals = std::clamp(decimals, 0, 2);
    return ADIFStd([countFormatter(decimals) stringFromNumber:@(decimals ? n : (double)std::llround(n))]);
}
