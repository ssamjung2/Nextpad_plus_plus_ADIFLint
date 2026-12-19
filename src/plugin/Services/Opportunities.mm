// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's spots as the other panels ask about them: see Opportunities.h. Its parts: the notification's name and the table.
#import "Services/Opportunities.h"

NSString *const ADIFOpportunitiesChangedNotification = @"ADIFOpportunitiesChangedNotification";

namespace {

opportunities::Calls gCalls = {};  // setCalls'

}  // namespace

namespace opportunities {

void setCalls(const Calls &calls) { gCalls = calls; }

std::vector<ChaseLine> chaseLines(const std::string &call, const std::string &freqMHz, const std::string &mode) {
    return gCalls.chaseLines ? gCalls.chaseLines(call, freqMHz, mode) : std::vector<ChaseLine>();
}

bool nextOpportunity(int step) { return gCalls.nextOpportunity && gCalls.nextOpportunity(step); }

std::vector<std::pair<std::string, std::string>> spotInfoFor(const std::string &call, size_t most) {
    return gCalls.spotInfoFor ? gCalls.spotInfoFor(call, most) : std::vector<std::pair<std::string, std::string>>();
}

bool spotPlaceFor(const std::string &call, double *lat, double *lon, std::string *grid) {
    return gCalls.spotPlaceFor && gCalls.spotPlaceFor(call, lat, lon, grid);
}

std::string stationHome() { return gCalls.stationHome ? gCalls.stationHome() : std::string(); }

}  // namespace opportunities
