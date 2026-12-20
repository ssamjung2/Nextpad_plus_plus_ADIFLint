// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Maidenhead locators, ADIF Locations, and great-circle distance and bearing, for ADIF's DISTANCE and the maps. In ADIF
// 3.1.8, DISTANCE is "the distance between the logging station and the contacted station in kilometers via the specified
// signal path" (a Number >= 0); GRIDSQUARE and MY_GRIDSQUARE hold 2, 4, 6 or 8 characters. ANT_AZ is the antenna's
// azimuth, not the bearing, so only DISTANCE is written.
#pragma once

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

/// The centre of a 2, 4, 6 or 8 character locator, in degrees (north and east positive); false when it is not one.
bool gridToLatLon(std::string_view grid, double *lat, double *lon);
/// The edges of a 2, 4, 6 or 8 character locator, in degrees; false when it is not one.
bool gridBounds(std::string_view grid, double *west, double *south, double *east, double *north);
/// An ADIF Location (§III.A: XDDD MM.MMM, as LAT and LON hold) in degrees, north and east positive; false when it is not
/// one, or is a longitude where a latitude is wanted (or the other way round).
bool locationToDegrees(std::string_view v, bool latitude, double *degrees);
/// The short-path great-circle distance in km, on a sphere of radius 6371 km.
double greatCircleKm(double lat1, double lon1, double lat2, double lon2);
/// The initial bearing from the first point to the second, in degrees clockwise from true north, 0 to under 360.
double initialBearing(double lat1, double lon1, double lat2, double lon2);
/// DISTANCE between two locators, rounded to whole km; "" unless both are locators.
std::string gridDistanceKm(std::string_view myGrid, std::string_view grid);
/// "1,804 km at 268°" between two locators, for showing; "" unless both are locators.
std::string gridDistanceText(std::string_view myGrid, std::string_view grid);

/// A point's place in nearestPoints' answer.
struct PointDistance {
    size_t index = 0;            ///< The point's index in the list given.
    double km = 0, bearing = 0;  ///< Its distance from the place, and the initial bearing to it.
};
/// Points (lat, lon) by their distance from a place, nearest first (ties in the given order), at most `limit` of them.
std::vector<PointDistance> nearestPoints(const std::vector<std::pair<double, double>> &latLon, double lat, double lon, size_t limit);

}  // namespace adif
