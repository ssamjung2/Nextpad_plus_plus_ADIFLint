// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The hunt, one everywhere (adif_hunt.h): its ticks and Needed (kept in the settings), the band and mode group chosen with it
// (the Spots panel's band strip and the Map's band filter are one; the Activation view's mode toggle sets the mode), what the hunt
// reads about the log (the whole active log's worked index, every program's references worked here and in the Worked Before
// folder, today's QSOs), and the stations the hunt shows now, which Operating Aids asks about. The Spots panel and the Map's On the
// Air read and set it; neither imports the other.
//
// Settings:      huntTicks, huntNeeded; mapOperatingStyle and mapSpotsProgram read once (stored keys: never renamed).
// Notifications: ADIFHuntChangedNotification, ADIFHuntShownNotification (the stations shown, where, and the one chosen).
// Threading:     the main thread.
#pragma once

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

#include "adif_hunt.h"

#include <string>
#include <vector>

#ifdef __OBJC__
/// Posted on the main thread when the hunt's ticks, Needed, band or mode group change, after the change.
extern NSString *const ADIFHuntChangedNotification;
/// Posted on the main thread when the stations the hunt shows change (setShown with other calls than before).
extern NSString *const ADIFHuntShownNotification;
#endif

namespace hunt {

/// The hunt chosen. The first read moves an earlier version's operating style in once: Chasing is DX with Needed first.
adif::hunt::Hunt current();
/// Ticks the hunt's ticks (Tick bits), kept, and tells.
void setTicks(unsigned ticks);
/// Sets Needed, kept, and tells.
void setNeeded(adif::hunt::Needed needed);
/// The band chosen ("" every band), as ADIF writes it ("20m"). Not kept: chosen anew each session, as the Map's band filter.
std::string band();
/// Chooses the band ("" every band), and tells when it changed.
void setBand(const std::string &band);
/// The mode group chosen: -1 every mode, else adif::modeGroup's (0 CW, 1 phone, 2 data). Not kept.
int modeGroup();
/// Chooses the mode group (-1 every mode), and tells when it changed.
void setModeGroup(int group);

/// What the hunt reads about the log, for the active document: built again when it, the UTC day, the Worked Before folder's index or
/// the activation changes, otherwise kept; its ticks in force (Context::hunted) as the hunt is now.
const adif::hunt::Context &context();
/// The log's worked index the context points at.
const adif::WorkedIndex &worked();
/// Where you are, for each spot's distance and bearing: Settings → Your Station's grid, else the active log's most used
/// MY_GRIDSQUARE (as the Map's home); "" when neither says.
std::string homeGrid();

/// A station the hunt shows, where its spot places it: for the Static Map.
struct Placed {
    std::string call;
    double lat = 0, lon = 0;
    bool needed = false;  ///< something you need (the Spots panel's green), or an opportunity on the Map
    bool operator==(const Placed &o) const { return call == o.call && lat == o.lat && lon == o.lon && needed == o.needed; }
};

/// The stations a part of the window shows from the hunt now (`who`: "spots", "map"), kept as lookupCall gives their calls, and
/// those of them placed; ADIFHuntShownNotification when either changed.
void setShown(const char *who, const std::vector<std::string> &calls, std::vector<Placed> placed = {});
/// Whether any part shows this station from the hunt now (its portable parts left off).
bool shows(const std::string &call);
/// The stations the Spots panel lists, placed; else the Map's On the Air: the hunt's spots, for the Static Map.
const std::vector<Placed> &placed();
/// The station chosen in the Spots panel ("" when none, or several), told with ADIFHuntShownNotification.
void setChosen(const std::string &call);
std::string chosen();

}  // namespace hunt
