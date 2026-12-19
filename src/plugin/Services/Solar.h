// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Space weather for the Map from NOAA's Space Weather Prediction Center (services.swpc.noaa.gov, public domain): the solar
// flux, the K and A indices, X-rays and the NOAA scales for the solar tile and Band Conditions, and the OVATION aurora for the
// Aurora layer. Asked only while the Map is open with them turned on (mapSolar, mapAurora: the Map's settings), every 15
// minutes at most (SWPC asks clients to time requests to each product's refresh). AppKit and Foundation.
//
// Notifications: ADIFSolarChangedNotification.
// Network:       GET requests for five SWPC files (the indices) and the OVATION aurora's, through Foundation/Network.h's
//                downloads session; none in Offline Mode or on a slow network connection.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_solar.h"

#include <string>

/// Posted when a round of requests has ended (the space weather may have changed, or a problem with it), and when Offline Mode
/// changes once the requests have started.
extern NSString *const ADIFSolarChangedNotification;

namespace solar {

/// What the Map shows now: the indices (the solar tile, Band Conditions), the aurora. Either true starts the requests and their
/// 15-minute timer, asking at once for what is newly wanted; both false stop the timer, keeping what was read.
void setWanted(bool indices, bool aurora);
/// The space weather from the last answers; empty before the first.
const adif::SpaceWeather &weather();
/// The OVATION aurora from the last answer; empty before the first.
const adif::AuroraGrid &aurora();
/// The status line: "NOAA SWPC: updated 14:02 UTC (every 15 minutes)", or why not (Offline Mode, asking, a problem, not asked yet).
std::string status();
/// Asks again now, unless it asked in the last minute or nothing is wanted; says what it did.
std::string refreshNow();

}  // namespace solar
