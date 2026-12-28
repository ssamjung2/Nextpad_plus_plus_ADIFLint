// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the Static Map's view (StaticMapView.mm) and its layers (StaticMapLayers.mm) share: where a place falls on the map drawn,
// what its menu has chosen (Show, Overlays, Region, Size), and the layers under the contact.
//
// Settings:  staticMapSize, staticMapShow, staticMapOverlays, staticMapRegion, staticMapMyRegion, staticMapSpotsColour,
//            staticMapChosenColour, staticMapHistoryColour (adif_settings.h).
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/BaseMap.h"

#include <string>
#include <utility>
#include <vector>

namespace staticmap {

/// The map as drawn: its rectangle in the view, and the degrees it spans (east past 180 when it crosses the date line).
struct Projection {
    NSRect map = NSZeroRect;
    double west = -180, south = -85, east = 180, north = 85;
    /// Where a longitude and latitude fall, the longitude taken on the map's side of the date line.
    NSPoint point(double lon, double lat) const;
    /// The longitude and latitude at a point of the view (the longitude as the map spans it).
    void place(NSPoint p, double *lon, double *lat) const;
    /// The same map, as the world under it is drawn (basemap::draw).
    basemap::Frame frame() const;
    /// A ring of (lon, lat) wherever the map shows it; closed when asked.
    NSBezierPath *path(const std::vector<std::pair<double, double>> &ring, bool closed) const;
};

/// Whether Show has this ticked: "contact", "spots" or "history".
bool showing(const char *what);
/// Whether this overlay is on: "grids", "countries", "states", "cqzones", "ituzones" or "daynight".
bool overlayOn(const char *what);
/// Show's or Overlays' item ticked or unticked (Show with nothing ticked is kept as "none", not its default).
void toggleShow(const char *what);
void toggleOverlay(const char *what);
/// The region chosen, in degrees; false while it follows the contact.
bool regionBox(double *west, double *south, double *east, double *north);
/// The map's height for the size chosen (Small, Medium, Large); 0 for Fill the Frame.
double sizeHeight(const std::string &size);

/// The overlays on, drawn thin over the land; Countries: their names.
void drawOverlays(const Projection &p);
/// A dot colour by its kept name ("red"), or nil for "" (the standard one).
NSColor *dotColour(const std::string &name);
/// Your QSOs (Show's Log History) as small dots, the confirmed ones solid; how many were placed.
size_t drawHistory(const Projection &p);
/// The hunt's spots (Show's Spots) as small dots, those you need green (in a colour of your own: the others fainter);
/// the one chosen in the Spots panel a larger dot, rimmed in white, with its call. How many.
size_t drawSpots(const Projection &p);

}  // namespace staticmap
