// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The satellites watched for their passes: which, and the notifications macOS shows before each pass. macOS keeps them, so they come
// with the Map closed, or Nextpad++ quit; they go as far ahead as the passes were worked out (24 hours).
//
// Settings:  mapWatchSatellites (stored key: never renamed).
// Threading: called on the main thread.
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

namespace passalerts {

/// How long before a pass its notification comes (seconds), and the elevation (degrees) a pass must reach to have one.
constexpr double kBefore = 600, kLeastElevation = 10;

/// The satellites watched, by catalog number.
std::vector<long long> watched();
bool watching(long long catalog);
/// Watches a satellite, or stops. The first asks macOS whether notifications may be shown; `denied` runs when they may not.
void setWatching(long long catalog, bool on, void (^denied)(void) = nil);

/// A pass to be told of: whose, when it rises and sets (Unix seconds), how high it goes (degrees).
struct Pass {
    long long catalog = 0;
    std::string name;
    double rise = 0, set = 0, highest = 0;
};
/// The notifications made afresh for `passes`, in place of those waiting: one for each still to rise and high enough.
void schedule(const std::vector<Pass> &passes);
/// What a pass's notification says. For the harness too.
std::string titleOf(const Pass &pass);
std::string textOf(const Pass &pass);

}  // namespace passalerts
