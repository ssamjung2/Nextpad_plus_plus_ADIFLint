// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// POTA park outlines for the Map (Settings → Reference Data → Park outlines), for one POTA location at a time (US-IL, DE-HE,
// VK-NSW…), downloaded only when asked and kept in the plugin config folder (parks/<location>.outlines). An exact reference wins
// over a match by name; OpenStreetMap's over pota-map.info's.
//
// Settings:      parkOutlinesOn (whether the Map draws them).
// Notifications: ADIFParkOutlinesChangedNotification.
// Network:       OpenStreetMap through Overpass (areas tagged with the parks' references, in the location's box; ODbL), then
//                pota-map.info for AT, CH, CZ, DE, DK and LU (its file for the location, else the country's) or PAD-US at the
//                USGS for US parks (units matched by name and by POTA's place for the park); one request at a time, through
//                Foundation/Network.h's outlines session (not offline or on a slow network).
#pragma once

#import <Foundation/Foundation.h>

#include "adif_outlines.h"

#include <string>
#include <vector>

/// Posted on the main thread when outlines are downloaded or removed (whether they are shown is a setting's change:
/// ADIFSettingChangedNotification, parkOutlinesOn).
extern NSString *const ADIFParkOutlinesChangedNotification;

namespace parkoutlines {

/// The POTA locations of the active parks in the park list, sorted ("US-IL"); empty before the list is downloaded.
std::vector<std::string> locations();
/// A location downloaded: how many of its parks have an outline, from which source, of how many parks in POTA's list; the
/// file's size and when it was downloaded.
struct Downloaded {
    std::string location;                    ///< "US-IL"
    size_t outlines = 0, parks = 0;          ///< its parks with an outline, of its active parks with a place in POTA's list
    size_t osm = 0, potaMap = 0, padUs = 0;  ///< the outlines from each source
    long long bytes = 0;                     ///< the file's size
    std::string date;                        ///< when the file was written: "2026-10-20", local time
};
/// The locations downloaded, sorted by location. A park across a border counts in each location it is in.
std::vector<Downloaded> downloaded();
/// A location's active parks with a place, in POTA's list (0 for text not shaped like a location).
size_t parksIn(const std::string &location);
/// Over them all: "3 locations, 2.4 MB: 412 of 590 parks have an outline (70%)."; nothing downloaded: "None downloaded.".
std::string summary(const std::vector<Downloaded> &all);
/// Where one location's outlines came from: "OSM 12, PAD-US 142"; "none" when they came from none.
std::string sources(const Downloaded &d);

/// Every outline downloaded, read once and again after a change.
const std::vector<adif::ParkOutline> &all();
/// One park's outline, by its reference; nullptr when it has none.
const adif::ParkOutline *find(const std::string &ref);
/// Counts the changes (a download or a removal), for what draws the outlines to know its pictures are stale.
size_t generation();

/// Whether the Map draws park outlines (Settings → Reference Data, Parks): on until turned off.
bool shown();
/// Turns the outlines on or off; saved, and the change posts ADIFSettingChangedNotification (parkOutlinesOn).
void setShown(bool on);

/// Downloads a location's outlines, replacing what it had. `progress` says what it is doing; `done` how many of its parks have
/// one, or why there are none. One download at a time; refused offline and for a location with no parks in POTA's list.
void download(const std::string &location, void (^progress)(NSString *what), void (^done)(BOOL ok, NSString *message));
/// Whether a download is running.
bool busy();
/// Removes a location's outlines (its file), and posts ADIFParkOutlinesChangedNotification.
void remove(const std::string &location);

}  // namespace parkoutlines
