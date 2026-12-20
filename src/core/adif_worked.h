// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Where a QSO counts on the Map's area layers: its US state and county, CQ zone and ITU zone. Each comes from the record's
// own field, else from where the QSO was (its place inside the area's outline: LAT/LON or a 6-character grid, or for a
// state a 4-character square wholly inside it), else from the country data for its call. The Map shades the areas worked
// and says where each one's QSOs came from. Also here: the DXCC entity at a place, an overlay's areas indexed for finding
// the one at a point, and POTA parks by place for the Map's park filter.
// Threading: areaIndex keeps each index once built, unlocked; call it from one thread (the main thread).
#pragma once

#include "adif_country.h"
#include "adif_parks.h"
#include "adif_world.h"

#include <array>
#include <cstddef>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace adif {

// MARK: - Points in areas

/// Whether a point is inside the rings, even-odd: inside an odd number of them (a ring inside another is a hole). Rings are
/// (lon, lat) and not closed.
bool pointInRings(const std::vector<std::vector<std::pair<double, double>>> &rings, double lon, double lat);

/// The DXCC entity whose land (dxccRings) holds a place: inside an odd number of its rings, and of several such, the one
/// whose ring is smallest by its box (an entity on an island inside another's); 0 when none holds it (at sea, or an entity
/// with no land at this scale).
int dxccAt(const std::map<int, std::vector<RingRef>> &land, double lat, double lon);

// MARK: - Overlay areas

/// An overlay's areas with their bounding boxes, for finding the area at a point.
class AreaIndex {
public:
    /// What the lookups return when no area matches.
    static constexpr size_t npos = (size_t)-1;
    /// Reads every area of the overlay and boxes it.
    explicit AreaIndex(Overlay o);
    /// How many areas it has.
    size_t size() const { return areas_.size(); }
    /// Area `i` (i below size()).
    const OverlayArea &area(size_t i) const { return areas_[i]; }
    /// The first area holding the point, or npos. `prefix` keeps to areas whose name starts with it ("WI," for Wisconsin's
    /// counties).
    size_t at(double lon, double lat, std::string_view prefix = {}) const;
    /// The area with this name exactly, else npos.
    size_t byName(std::string_view name) const;
    /// Counties: the area whose countyKey() is the county's, else npos.
    size_t byCounty(std::string_view cnty) const;

private:
    std::vector<OverlayArea> areas_;
    std::vector<std::array<double, 4>> boxes_;  // west, south, east, north
    std::unordered_map<std::string, size_t> names_, counties_;
};
/// The index of an overlay, built on first use and kept; not locked (see Threading above).
const AreaIndex &areaIndex(Overlay o);

/// A US county as CNTY writes it ("MO,St. Louis", "IL,LaSalle", "wi,dane") reduced to a key the Map's counties ("MO,Saint
/// Louis", "IL,La Salle") reduce to as well: upper case, accented Latin letters as plain ones, full stops, apostrophes and
/// hyphens as spaces, a trailing "County", "Parish", "Borough" or "Census Area" dropped, "Saint" as "ST" and "Sainte" as
/// "STE", then spaces removed ("MO,STLOUIS"). "" when it isn't "state,county" with a 2-letter state.
std::string countyKey(std::string_view cnty);

// MARK: - A QSO's areas

/// What a QSO says about where it was.
struct QsoPlaceFacts {
    int dxcc = 0;      ///< the record's DXCC, else the country data's for its call
    std::string cont;  ///< the record's CONT, else the country data's
    std::string state, cnty;  ///< the record's STATE and CNTY
    int cqz = 0, ituz = 0;      ///< the record's
    int ctyCq = 0, ctyItu = 0;  ///< the country data's for its call
    bool exact = false;         ///< lat and lon say where it was (LAT/LON or a grid of 6 or more characters)
    double lat = 0, lon = 0;    ///< that place, in degrees, when `exact`
    std::string grid4;  ///< its 4-character square, when it has one (not a placeholder)
    bool ctyPlaced = false;  ///< the country data has a place for its entity
    double ctyLat = 0, ctyLon = 0;  ///< that place, in degrees
};
/// Where a QSO counts (see the top of this file). State and county only for US entities, or when no DXCC is known; a county
/// from CNTY must be in the state, when that is known; zones from the record only within 1 to 40 (CQ) and 1 to 90 (ITU).
QsoAreas resolveAreas(const QsoPlaceFacts &q);

/// DXCC entities whose STATE is a US state: the United States, Alaska, Hawaii.
bool isUsEntity(int dxcc);
/// The facts of one of the map's QSOs; `countries` may be null or empty.
QsoPlaceFacts placeFacts(const MapQso &m, const CountryTable *countries);

// MARK: - POTA parks by place

/// A park's US county, for the Map's park filter: the Map's county holding its place ("IL,Cook"); "" when it has no place,
/// its location isn't in the US, or no county holds it.
std::string parkCounty(const PotaPark &p);
/// The places chosen: POTA locations (none: every location), and US counties ("IL,Cook"), each narrowing the parks of its
/// own state to the counties chosen there.
struct ParkPlaces {
    std::set<std::string> locations;  ///< "US-IL", "CA-ON", as POTA writes them
    std::set<std::string> counties;   ///< countyKey()s: "IL,COOK"
    /// Whether any place is chosen.
    bool any() const { return !locations.empty() || !counties.empty(); }
};
/// Whether a park is in them, given its county (parkCounty, worked out once by the caller); true when none is chosen.
bool parkInPlaces(const PotaPark &p, const ParkPlaces &places, std::string_view county);
/// The POTA location a place is in: the US state there ("US-IL"), else the first location of the nearest active park within
/// 300 km; "" when there is none.
std::string parkLocationAt(const PotaParks &parks, double lat, double lon);

}  // namespace adif
