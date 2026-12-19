// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Map Detail: OpenStreetMap's streets, buildings, land use, water and place names on the Map when zoomed in, for the regions
// downloaded in Settings → Reference Data → Map detail and kept in <config>/maps/ as "<name> z<zoom> <build>.pmtiles". The Map
// draws only from those files (Protomaps asks that its builds not be hotlinked). © OpenStreetMap contributors, ODbL: credited
// wherever the Map draws it.
//
// Notifications: ADIFMapDetailChangedNotification.
// Network:       Protomaps' list of builds (build-metadata.protomaps.dev/builds.json, read 2026-10-18), then a region cut by byte
//                ranges from the newest daily planet build (build.protomaps.com) as `pmtiles extract` does (adif_pmtiles.h), 4
//                requests at once at most, through Foundation/Network.h's downloads session (not offline or on a slow network).
// Threading:     the main thread; a region's tiles are worked out on a global queue, the result back on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_pmtiles.h"

#include <array>
#include <memory>
#include <string>
#include <vector>

/// Posted on the main queue when a region was downloaded or removed, or the maps folder changed (a file added by hand).
extern NSString *const ADIFMapDetailChangedNotification;
@class NSBezierPath;

namespace mapdetail {

/// What can be downloaded: its id ("view", the area shown on the Map when it is open; "state:WI"; "country:Italy") and its name.
struct Choice {
    std::string id, name;
};
/// Every choice: the area shown on the Map first when `mapOpen`, then the US states, then the countries, each sorted by name.
std::vector<Choice> choices(bool mapOpen);
/// Sets where "view" finds the longitudes and latitudes the Map shows (west, south, east, north); the handler gives false when
/// there is no area to download (the Map's shownArea, set up by ADIFLint.mm).
void setShownAreaHandler(bool (^handler)(std::array<double, 4> *box));
/// That area, through the handler (Settings → Reference Data, the regions' list); false when no handler is set or it has none.
bool shownArea(std::array<double, 4> *box);

/// How much detail: the highest zoom kept. Its texts are English, marked for translation (N_).
struct Level {
    int zoom;           ///< the highest zoom kept
    const char *word;   ///< the Detail control's name for it: "Detailed"
    const char *title;  ///< its tooltip, with the zoom: "Streets and buildings (zoom 15)"
    const char *name;   ///< what it holds, in a few words, for a region's card: "streets and buildings"
    const char *what;   ///< what it holds, in sentences, for the Detail control's description
};
/// The levels, the most detail first.
const std::vector<Level> &levels();
/// The level kept at that zoom; nullptr for none.
const Level *levelAt(int zoom);

/// A downloaded region, its file open for drawing.
struct Region {
    std::string path, name, build;                    ///< its file, its name, and the build it was cut from (YYYYMMDD)
    int maxZoom = 0;                                  ///< the highest zoom it holds
    uint64_t bytes = 0;                               ///< the file's size
    std::shared_ptr<adif::pmtiles::Archive> archive;  ///< the file, open
    std::array<double, 4> bounds{};                   ///< west, south, east, north, from the file's header
};
/// The downloaded regions, open for drawing, sorted by file name. Read again when the maps folder changes (files added by hand
/// show too), which also posts ADIFMapDetailChangedNotification, later, on the main queue.
const std::vector<Region> &regions();
/// A downloaded region's outline for its Settings card: the state's or country's rings, north up, the longitude narrowed by the
/// latitude; nil when it has none (the area shown on the Map).
NSBezierPath *outlinePath(const Region &region);
/// Removes a downloaded region's file (its path, as regions() gives it), and posts ADIFMapDetailChangedNotification. False with
/// `*why` set during a download, or for a file that isn't a downloaded region's.
bool remove(const std::string &path, std::string *why);

/// Checks a choice at a zoom: the newest build, then the region's directories, and what the download would take. Calls `done`
/// once, with a sentence to show. Refused while busy, with no plugin settings folder, or for a region unknown or too large at
/// that zoom; ended after two minutes.
void check(const std::string &choice, int zoom, void (^done)(BOOL ok, NSString *message));
/// Downloads what check() found: `progress` messages as it goes, then `done`. Refused without a check, or without the room on
/// disk for the region and 200 MB more.
void download(void (^progress)(NSString *message), void (^done)(BOOL ok, NSString *message));
/// Stops a check or a download: nothing is kept, and its caller is told so.
void stop();
/// Whether a check or a download is under way.
bool busy();

}  // namespace mapdetail
