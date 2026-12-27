// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The amateur satellites for the Map: orbits from CelesTrak's amateur group, and transmitters from SatNOGS DB (CC BY-SA 4.0:
// never bundled, credited where shown). Both are kept in the plugin config folder, so they work in Offline Mode too. Asked only
// while wanted: CelesTrak every 2 hours at most, SatNOGS once a day (adif::sat::askAgainAt), across restarts.
//
// Settings:      satelliteElementsNextAt, satelliteTransmittersNextAt (when each may be asked again).
// Notifications: ADIFSatellitesChangedNotification.
// Network:       GET requests to celestrak.org and db.satnogs.org through Foundation/Network.h's downloads session; none in Offline
//                Mode or on a slow network connection.
// Threading:     called on the main thread; SatNOGS's answer (2.3 MB on 2026-12-26) is read on a background queue.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_satellites.h"

#include <string>
#include <vector>

/// Posted on the main thread when the satellites have changed (read from the copy kept, or an answer came), when a request ends with
/// a problem, and when Offline Mode or Slow Network Connection changes while they are wanted.
extern NSString *const ADIFSatellitesChangedNotification;

namespace satellites {

/// A satellite: its elements, the name amateurs know it by, SGP4 set up from them, and its transmitters SatNOGS says are still heard.
struct Satellite {
    adif::sat::Elements elements;
    std::string name;
    adif::sat::Orbit orbit;
    std::vector<adif::sat::Transmitter> transmitters;
};

/// Whether the satellites are wanted now (the Map open with the layer). True reads the copies kept the first time and asks for what
/// is due, then looks every 10 minutes; false stops that, keeping what was read.
void setWanted(bool wanted);
/// Every satellite in CelesTrak's amateur group that SGP4 can place, in the group's order; empty before the first answer or copy.
const std::vector<Satellite> &all();
/// Whether SatNOGS's transmitters are known: until they are, a satellite without one may only not have been asked about.
bool transmittersKnown();
/// The status line: how many and when their orbits were downloaded, or why there are none (Offline Mode, asking, a problem).
std::string status();
/// Asks again for what is due, and says what it did or when CelesTrak may be asked next.
std::string refreshNow();

}  // namespace satellites
