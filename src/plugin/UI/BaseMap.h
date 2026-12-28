// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The world under a small flat map (the Static Map, the Logbook's Map): water, land, lakes, the international borders and, closer in,
// the states and provinces. Natural Earth's 1:50m, and its 1:10m detail (data/map-detail.bin) once a point of the view is a few
// kilometres. And that detail, read once, which the Interactive Map draws from too.
//
// Threading: the main thread.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_detail.h"

#include <utility>
#include <vector>

namespace basemap {

/// A map with longitude and latitude in straight lines: its rectangle in the view and the degrees it spans (east past 180, or west
/// before -180, when it crosses the date line).
struct Frame {
    NSRect map = NSZeroRect;
    double west = -180, south = -85, east = 180, north = 85;
    bool flipped = false;  ///< the view's y goes down
};

/// Natural Earth's 1:10m detail, read once from map-detail.bin beside the plugin; empty without it (maps then stay on the 1:50m).
const adif::MapDetail &detail();
/// A shape of (lon, lat) on the map, whole, at each turn of the world where it comes in sight; closed when asked.
NSBezierPath *path(const Frame &f, const std::vector<std::pair<double, double>> &shape, bool closed);
/// The world, filling the map's rectangle; the caller clips to it. Its paths are kept until the frame changes.
void draw(const Frame &f);

}  // namespace basemap
