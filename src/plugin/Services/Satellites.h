// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The amateur satellites for the Map and Operating Aids: orbits, launch dates and states from CelesTrak's amateur group, transmitters
// from SatNOGS DB (CC BY-SA 4.0) and what operators hear from AMSAT's status page (CC BY 4.0): never bundled, credited where shown.
// All are kept in the plugin config folder, so they work in Offline Mode too, and asked for only while wanted, no more often than
// adif::sat::askAgainAt says, across restarts.
//
// Settings:      satellite…NextAt (when each source may be asked again).
// Notifications: ADIFSatellitesChangedNotification, ADIFSatelliteInHandChangedNotification.
// Network:       GET to celestrak.org, db.satnogs.org and status.amsat.org by Network.h's downloads session; not offline or on a slow link.
// Threading:     called on the main thread; SatNOGS's answer (2.3 MB on 2026-12-26) is read on a background queue.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_satellites.h"

#include <string>
#include <vector>

/// Posted on the main thread when the satellites have changed (read from the copy kept, or an answer came), when a request ends with
/// a problem, and when Offline Mode or Slow Network Connection changes while they are wanted.
extern NSString *const ADIFSatellitesChangedNotification;
/// Posted on the main thread when the satellite in hand on the Map is another (satellites::inHand).
extern NSString *const ADIFSatelliteInHandChangedNotification;

namespace satellites {

/// A satellite: its elements, the name amateurs know it by, SGP4 set up from them, and its transmitters SatNOGS says are still heard.
struct Satellite {
    adif::sat::Elements elements;
    std::string name;  ///< AMSAT's where it lists it, else from CelesTrak's (adif::sat::shortName)
    adif::sat::Orbit orbit;
    std::vector<adif::sat::Transmitter> transmitters;
    std::vector<adif::sat::Heard> reports;  ///< what operators told AMSAT in the last three days, a row a mode; empty once a day old
};

/// Who wants the satellites: the Map, open with the layer; Operating Aids, showing one while the Map's layer is ticked.
enum class Client { Map, Aids };
/// Whether `client` wants the satellites now. While one does, the copies kept are read the first time and what is due is asked for,
/// then looked for every 10 minutes; with none that stops, keeping what was read.
void setWanted(Client client, bool wanted);
/// Reads the copies kept, once, and asks for nothing: for one who may not fetch them (the Map's layer never ticked).
void readKept();
/// The satellite a name means (adif::sat::nameKey: "AO-7", "ao7", ARISS for the ISS), CelesTrak's name for it too, or null.
const Satellite *named(const std::string &name);
/// The satellite in hand on the Map, by name: the one chosen there, else the one its filter names On the Air; "" none.
const std::string &inHand();
/// The Map's: sets it, and posts ADIFSatelliteInHandChangedNotification when it is another.
void setInHand(const std::string &name);
/// Every satellite in CelesTrak's amateur group that SGP4 can place, in the group's order, then those only AMSAT lists; empty before the first answer or copy.
const std::vector<Satellite> &all();
/// When a satellite was launched ("1974-11-15"); only the year until CelesTrak's catalog is known or has it; for one released from the
/// ISS, which the catalog dates by the station's own launch, that it was, in words. "" when nothing says.
std::string launched(const Satellite &satellite);
/// Whether a satellite can be used now (adif::sat::stateOf), as it reads ("Partly working"), and why, in a sentence naming who says so.
adif::sat::State stateOf(const Satellite &satellite);
std::string stateName(adif::sat::State state);
std::string stateReason(const Satellite &satellite);
/// When operators last heard it, to the minute ("2026-12-28 04:45 UTC"), "" not in the last three days; and their reports, a line a mode.
std::string lastHeard(const Satellite &satellite);
std::vector<std::string> reportLines(const Satellite &satellite);
/// Whether SatNOGS's transmitters are known: until they are, a satellite without one may only not have been asked about.
bool transmittersKnown();
/// The status line: how many and when their orbits were downloaded, or why there are none (Offline Mode, asking, a problem).
std::string status();
/// Asks again for what is due, and says what it did or when CelesTrak may be asked next.
std::string refreshNow();

}  // namespace satellites
