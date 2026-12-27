// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the Map draws: the world (Natural Earth 1:110m and 1:50m, public domain; naturalearthdata.com terms read
// 2026-10-10; land, lakes, rivers, country borders and state/province lines from github.com/nvkelso/natural-earth-vector
// ca96624, converted by tools/gen_world_outline.py into adif_world_data.cpp), the overlays (adif_overlays_data.cpp, by
// tools/gen_map_overlays.py), and a log's grids, parks and your locations.
#pragma once

#include "adif_country.h"
#include "adif_lint.h"
#include "adif_parks.h"
#include "adif_tools.h"

#include <array>
#include <cstddef>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

// MARK: - The world

/// The world's layers, as shapes of (longitude, latitude) in degrees. Polygons (land, lakes) come ring by ring, holes as
/// rings of their own (fill them even-odd); the rest are lines.
enum class MapLayer { Land110, Land50, Lakes110, Lakes50, Rivers50, Borders50, States50 };
/// How many shapes a layer has.
size_t layerShapeCount(MapLayer l);
/// Shape `i` of a layer, (longitude, latitude) in degrees, to a hundredth of a degree; empty past the last.
std::vector<std::pair<double, double>> layerShape(MapLayer l, size_t i);
/// Shape `i`'s Natural Earth scalerank (rivers: 1, major, to 6); 0 where its layer has none.
int layerShapeRank(MapLayer l, size_t i);

// MARK: - Overlays

/// The overlays: US states, CQ zones, ITU zones, countries and US counties, each an area with a name (a postal code, a zone
/// number, a country's short name, "WI,Dane" as CNTY writes a county) and a place to write it; and the map subunits DXCC
/// entities are drawn on ("NAME|SU_A3|ADMIN": England, Alaska, Sardinia...).
enum class Overlay { UsStates, CqZones, ItuZones, Countries, UsCounties, Subunits };
/// An overlay's area.
struct OverlayArea {
    std::string name;  ///< as Overlay says for each overlay
    double labelLon = 0, labelLat = 0;  ///< where its name is written
    std::vector<std::vector<std::pair<double, double>>> rings;  ///< (lon, lat), not closed
};
/// How many areas an overlay has.
size_t overlayCount(Overlay o);
/// Area `i` of an overlay, read from the compiled-in data each time it is asked for.
OverlayArea overlayArea(Overlay o, size_t i);

/// A DXCC entity's place, as the country file gives it.
struct EntityPlace {
    int dxcc = 0;  ///< the entity's number
    double lat = 0, lon = 0;  ///< its place, in degrees
    std::string name;  ///< the country file's ("United States", "Cuba")
};
/// A ring of the map subunits.
struct RingRef {
    size_t area = 0, ring = 0;  ///< overlayArea(Overlay::Subunits, area).rings[ring]
};
/// The land that pictures each DXCC entity, as rings of the map subunits (England apart from Scotland, Alaska from the
/// lower 48), worked out from the country file's name and place for each entity (several places for one entity where the
/// file lists its parts, as Sicily under Italy):
///   - an entity has the ring its place is in; a place just offshore counts as in the country it names (the file puts Cuba
///     in the sea south of Cuba);
///   - of several entities in one ring, the land is the one's the country is named for, else the one nearest where the
///     country's name goes. The others are spots inside a larger country (the Vatican, Mount Athos, Guantanamo Bay) and
///     have no land at this scale. Parts of one land placed in one ring share it (England, Scotland and Wales; European and
///     Asiatic Russia), though the subunits mostly keep them apart;
///   - a country's other rings, over all its subunits, go with the nearest of those, nearest first (Sicily with Italy's
///     mainland), or with an island entity placed nearer to them than that (Maui with Hawaii, the Aleutians with Alaska,
///     the Canaries with the Canary Islands, not with Spain).
/// An entity with no land here (small islands, the spots above) has none: the Map draws it as a dot.
std::map<int, std::vector<RingRef>> dxccRings(const std::vector<EntityPlace> &places);

// MARK: - A log's QSOs on the map

/// A QSO confirmed by card, LoTW or eQSL: QSL_RCVD, LOTW_QSL_RCVD or EQSL_QSL_RCVD Y or V.
bool isConfirmed(const Record &r);

/// Where an area of QsoAreas came from: the record's field, where the QSO was, or the country data.
enum class AreaFrom { None, Field, Location, CountryFile };
/// Where a QSO counts on the Map's area layers (adif_worked resolves these): each from the record's field, else where the
/// QSO was, else the country data, and which of those it came from.
struct QsoAreas {
    std::string state;  ///< postal code; US QSOs only (DXCC 291, 6, 110, or none known)
    AreaFrom stateFrom = AreaFrom::None;  ///< where `state` came from
    std::string county;  ///< the Map's county ("WI,Dane")
    AreaFrom countyFrom = AreaFrom::None;  ///< where `county` came from
    bool countyUnmatched = false;  ///< CNTY was given but names no county the Map has
    int cq = 0, itu = 0;  ///< the CQ and ITU zones; 0 not known
    AreaFrom cqFrom = AreaFrom::None, ituFrom = AreaFrom::None;  ///< where each zone came from
    int dxcc = 0;      ///< DXCC, else the country data's
    std::string cont;  ///< CONT, else the country data's
    /// Where it was as closely as known: its exact place, else its grid square's centre, else its entity's (the country
    /// data); false when none of them.
    bool placed = false;
    double lat = 0, lon = 0;  ///< that place, in degrees
};

/// A QSO the Map shows.
struct MapQso {
    int group = -1, record = 0;  ///< DocModel group, 1-based record number
    /// CALL (upper case), QSO_DATE and TIME_ON for display, the band, SUBMODE (else MODE), and GRIDSQUARE as written.
    std::string call, date, time, band, mode, grid;
    std::string date8;   ///< QSO_DATE as written (YYYYMMDD)
    std::string myGrid;  ///< MY_GRIDSQUARE
    std::string name;    ///< NAME: the other station's operator
    int modeGroup = 2;   ///< 0 CW, 1 phone, 2 data (from MODE, as modeGroup() in adif_enrich.h)
    bool confirmed = false;  ///< by card, LoTW or eQSL (isConfirmed)
    bool byCard = false, byLotw = false, byEqsl = false;  ///< confirmed by each: QSL_RCVD, LOTW_QSL_RCVD, EQSL_QSL_RCVD (Y or V)
    /// Where the other station was, when the record says closely: LAT and LON, else a GRIDSQUARE of 6 or 8 characters (a
    /// 4-character square is 100 km or more across). LAT and LON are left out when they are a placeholder
    /// (isPlaceholderPlace) or, with a GRIDSQUARE, more than half a square outside it: a callbook fills them in from the
    /// station's address, which is not where it was when it worked portable, and the two can't tell which is right.
    bool located = false;
    double lat = 0, lon = 0;  ///< that place, in degrees, when `located`
    std::string locatedBy;  ///< "LAT/LON", or the grid
    std::string iota;       ///< IOTA, as iotaRef() writes it ("EU-005"); "" when none or not a reference
    /// POTA parks, as POTA's list writes them (potaListRef): the other station's (theirParks: POTA_REF, else SIG_INFO) and
    /// yours (myParks: MY_POTA_REF, else MY_SIG_INFO).
    std::vector<std::string> potaHunted, potaActivated;
    /// The record's own place fields, as written (adif_worked resolves them with the location): STATE and CONT upper case,
    /// CNTY, ARRL_SECT upper case.
    std::string state, cnty, cont, arrlSect;
    int dxcc = 0, cqz = 0, ituz = 0;  ///< DXCC, CQZ and ITUZ as written; 0 when not a number
    QsoAreas areas;  ///< resolved
};
/// A 4-character grid square the log's QSOs are in.
struct MapSquare {
    std::string grid;  ///< 4 characters, upper case ("FN31")
    size_t qsos = 0;   ///< how many QSOs are in it
    bool confirmed = false;  ///< any of them confirmed
    std::vector<std::string> calls;  ///< the first few
    std::vector<size_t> qsoIndex;    ///< into MapData::qsos
};
/// A reference the other station was at (a park, a summit, an island group...).
struct MapPark {
    std::string reference, grid;  ///< their reference and the QSO's grid
    std::string program;          ///< POTA, WWFF, SOTA, IOTA, or the SIG of another program
    size_t qso = 0;               ///< into MapData::qsos
    /// Whether it is on the Map's Parks layer (POTA, WWFF); the rest are other programs'.
    bool park() const { return program == "POTA" || program == "WWFF"; }
};
/// What the Map shows of a log.
struct MapData {
    std::vector<MapSquare> squares;   ///< from GRIDSQUARE and VUCC_GRIDS, in grid order
    /// The other station's references (POTA, WWFF, SOTA, IOTA, SIG_INFO), where GRIDSQUARE says where.
    std::vector<MapPark> parks;
    std::vector<std::string> mine;    ///< MY_GRIDSQUARE values (4 or more characters), each once
    std::vector<std::pair<std::string, bool>> calls;  ///< every CALL with whether that QSO is confirmed (entities)
    std::vector<MapQso> qsos;                         ///< the records shown, in log order (calls[i] is qsos[i]'s)
    size_t records = 0, withoutGrid = 0;  ///< the records shown, and those of them with no usable grid square
    std::set<std::string> satellites;  ///< every SAT_NAME in the log, whatever the filter, in capitals
    size_t unusedLatLon = 0;  ///< records whose LAT and LON were left out (MapQso::located)
};
/// Which records the map shows: empty means any. Within a kind any value matches; every kind given must match.
struct MapFilter {
    std::string band, mode;      ///< mode matches MODE or SUBMODE
    std::string from, to;        ///< QSO_DATE range, YYYYMMDD, both included
    /// 0 all, 1 confirmed (by any), 2 not confirmed; 3 confirmed on LoTW (LOTW_QSL_RCVD), 4 by eQSL (EQSL_QSL_RCVD), 5 by
    /// card (QSL_RCVD); 6 not confirmed on LoTW.
    int confirmed = 0;
    /// A mode group: -1 every mode, else adif::modeGroup's (0 CW, 1 phone, 2 data) of MODE, as the Logbook's filter bar counts it.
    int modeGroup = -1;
    /// Which records: 0 all; 1 without a grid square (no usable GRIDSQUARE or VUCC_GRIDS); 2 possible duplicates
    /// (findDuplicates in adif_tools: the same contact logged twice); 3 those in `problemGroups` (problemGroups below: an
    /// error or warning).
    int records = 0;
    std::set<int> problemGroups;  ///< for `records` 3
    /// Satellite QSOs: "" every QSO, "*" those by any satellite (PROP_MODE SAT or a SAT_NAME), else those by the one named (SAT_NAME,
    /// compared as sat::nameKey does).
    std::string satellite;
    /// Within this many km of home (great circle; 0: anywhere), the QSO where QsoAreas places it.
    double withinKm = 0, homeLat = 0, homeLon = 0;
    std::set<std::string> continents;  ///< AF AN AS EU NA OC SA (QsoAreas::cont)
    std::set<int> dxcc, cq, itu;       ///< DXCC entities, CQ zones, ITU zones (QsoAreas)
    std::set<std::string> states, counties;  ///< postal codes; the Map's counties ("WI,Dane")
    std::set<std::string> regions;           ///< adif_regions ids ("W9", "Census-Midwest", "ARRL-Central")
    std::set<std::string> potaLocations;     ///< POTA locations ("US-WI"): QSOs with a park there, by POTA's park list
    std::optional<std::set<int>> onlyGroups;  ///< When given, only these records (DocModel groups): the QSOs the Logbook chose
    /// Whether any place kind (or a distance) is given.
    bool any() const;
};
/// The records (DocModel groups) with an error or a warning, for MapFilter::records 3.
std::set<int> problemGroups(const LintResult &r);
/// What mapData can use: the country data for DXCC, zones and continents by call, and POTA's park list for parks'
/// locations. Either may be null.
struct MapContext {
    const CountryTable *countries = nullptr;  ///< the country data, or null
    const PotaParks *parks = nullptr;         ///< POTA's park list, or null
};
/// What the Map shows of a log: the records the filter passes, their squares, parks and your grids.
MapData mapData(std::string_view text, const DocModel &m, const MapFilter &filter, const MapContext &context = {});
/// Whether a QSO (with its areas resolved) passes the filter's place kinds.
bool placeMatches(const MapFilter &f, const MapQso &q, const PotaParks *parks);
/// The log's records on `band` and `mode` (empty: all; mode matches MODE or SUBMODE).
MapData mapData(std::string_view text, const DocModel &m, std::string_view band, std::string_view mode);

// MARK: - Places that mean "unknown"

// What programs write for "unknown", seen in a QRZ.com Logbook export (2026-10-09): the grids AA00 and JJ00 (their first
// square, alone or with subsquare aa), and LAT/LON at 0, 0 or at the centre of AA00aa or JJ00aa. The map draws no square,
// park or contact there.

/// Whether a grid is a placeholder for "unknown": AA00 or JJ00, alone, or with subsquare aa (and extended square 00).
bool isPlaceholderGrid(std::string_view grid);
/// Whether LAT/LON are a placeholder for "unknown": 0, 0, or the centre of AA00aa or JJ00aa.
bool isPlaceholderPlace(double lat, double lon);

// MARK: - IOTA

/// An IOTA island group, from IOTA's groups.json. The list is © RSGB and IOTA Ltd, who allow downloading it for personal
/// non-commercial use (iota-world.org, read 2026-10-13): the user downloads it from Settings and nothing of it ships with
/// the plugin. Its fields, read from the file 2026-10-13, are all strings: refno, name, dxcc_num, latitude_min,
/// latitude_max, longitude_min, longitude_max (and grp_region, whitelist, pc_credited, comment, unused).
struct IotaGroup {
    std::string ref, name;  ///< "EU-005", the group's name
    int dxcc = 0;           ///< its DXCC entity; 0 not given
    /// Its box, in degrees. east passes 180 when the box crosses the 180th meridian (AS-027: 178.25 to 184.75, which is
    /// 175.25 W); -180 to 180 when it goes all the way round.
    double west = 0, south = 0, east = 0, north = 0;
};
/// One group from the file's strings; false when the reference isn't one in full or a coordinate isn't a number in range. The
/// file's "min" and "max" are not always in that order (AF-001's latitude_max is the smaller), so each pair is sorted; a box
/// then wider than 180 degrees of longitude crosses the 180th meridian (no group is that wide), unless it is all but the
/// whole way round (AN-016, -180 to 180).
bool iotaGroup(std::string_view ref, std::string_view name, std::string_view dxcc, std::string_view latMin, std::string_view latMax,
               std::string_view lonMin, std::string_view lonMax, IotaGroup *out);
/// An IOTA reference in the list's form, from how a log writes it: "eu-5", "EU005" and "EU-005" are "EU-005"; "" when it
/// isn't one (a continent's two letters, then 1 to 3 digits).
std::string iotaRef(std::string_view s);
/// A group's box as one or two boxes within -180..180 (two when it crosses the 180th meridian): west, south, east, north
/// each.
std::vector<std::array<double, 4>> iotaBoxes(const IotaGroup &g);

// MARK: - Grid squares

/// A grid's 4-character square's corners: west, south, east, north (degrees); false when not a grid of 4 or more
/// characters.
bool squareBounds(std::string_view grid, double *west, double *south, double *east, double *north);
/// The 4-character square at a point ("FN31"); "" off the map.
std::string squareAt(double lon, double lat);

}  // namespace adif
