// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The hunt: what you are looking for on the air, chosen in the Spots panel and followed by the Map's On the Air. Ticks, any
// number (DX, POTA, WWFF, Grids, CQ and ITU zones, Park-to-Park while an activation runs, the Watch List; none ticked, every
// spot), and Needed (All, Needed first, Needed only). What each spot means to the hunt (its mark: a new DXCC entity, zone, park or
// grid, a new band or mode, worked today), which spots it keeps and in what order, and the sources' spots made one list. SOTA has no tick:
// its terms keep AI-written software off its data without approval (adif_programs.h), so no source here has its spots.
//
// See:       docs/reference/spots.md, "Spots".
#pragma once

#include "adif_needs.h"
#include "adif_spots.h"

#include <cstddef>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace adif::hunt {

/// What can be ticked, a bit each.
enum Tick : unsigned {
    kDx = 1u << 0,          ///< plain DX spots (no program) of stations outside your DXCC entity
    kPota = 1u << 1,        ///< POTA's activators
    kWwff = 1u << 2,        ///< WWFF's activators
    kGrids = 1u << 3,       ///< stations in a grid square you haven't worked, where the spot says the grid
    kParkToPark = 1u << 4,  ///< other parks' activators (POTA, WWFF), only while your activation runs
    kWatch = 1u << 5,       ///< what your watch list names
    kCqZones = 1u << 6,     ///< stations in a CQ zone you haven't worked, where its zone is known (zonesOf)
    kItuZones = 1u << 7     ///< stations in an ITU zone you haven't worked, where its zone is known
};
/// Every tick, in the order they show.
inline constexpr unsigned kTicks[] = {kDx, kPota, kWwff, kGrids, kCqZones, kItuZones, kParkToPark, kWatch};

/// What the hunt does with what you need: shows everything, puts the needed first, or shows only the needed.
enum class Needed { All, First, Only };

/// The hunt chosen: its ticks (Tick bits; 0 every spot) and Needed.
struct Hunt {
    unsigned ticks = 0;
    Needed needed = Needed::All;
};
/// The ticks as stored (huntTicks): words among DX, POTA, WWFF, GRIDS, CQZONES, ITUZONES, P2P and WATCH, comma-separated, any case
/// and order; any other word skipped.
unsigned readTicks(std::string_view text);
/// The ticks as stored, in kTicks' order: "DX,POTA".
std::string ticksText(unsigned ticks);
/// Needed as stored (huntNeeded): "first" or "only"; anything else is All.
Needed readNeeded(std::string_view text);
/// Needed as stored: "all", "first" or "only".
const char *neededText(Needed n);
/// A tick's name as shown: "DX", "POTA", "WWFF", "Grids", "CQ zones", "ITU zones", "Park-to-Park", "Watch List" (English keys,
/// for tr).
const char *tickName(unsigned tick);

/// What the hunt reads besides the spots.
struct Context {
    const WorkedIndex *worked = nullptr;               ///< what the log has worked (the whole log: not the Map's filters); null as none
    const std::set<std::string> *refsWorked = nullptr; ///< every program's references worked, upper case, without "@location"
    const CountryTable *countries = nullptr;           ///< the country data, for a spot's entity
    int home = 0;                                      ///< your DXCC entity, which DX leaves out; 0 unknown (every plain spot is DX)
    bool activating = false;                           ///< an activation runs: Park-to-Park counts
    std::set<std::string> workedToday;                 ///< chase::todayKey()s of today's QSOs (UTC): a spot of one is worked today
    /// The hunt's ticks in force (ticksInForce): a new CQ or ITU zone is marked, and answers its tick, only while its tick is on, as
    /// finding a spot's zone takes a lookup (zonesOf).
    unsigned hunted = 0;
};

/// A spot's zones: where it is (its exact place, else its grid square's middle) in the Map's zone outlines, else its entity's from
/// the country data. `sure` unless that entity spans several zones and the spot says no place (CountryInfo::cqGuess).
struct Zones {
    int cq = 0, itu = 0;  ///< 0 unknown
    bool cqSure = false, ituSure = false;
};
/// A spot's zones (see Zones). The zone outlines are indexed on first use: the main thread's (adif_worked.h, Threading).
Zones zonesOf(const Spot &s, const CountryTable *countries);

/// What a spot means to the hunt: the most valuable of what it brings, and how it ranks.
struct Mark {
    /// What it brings: a new DXCC entity, CQ or ITU zone (while hunted: Context::hunted), park (or other reference) or 4-character
    /// grid square; a new band or mode for its entity; that station worked today on its band and mode group; its entity worked or
    /// confirmed there; nothing known.
    enum Kind { NewDxcc, NewCqZone, NewItuZone, NewPark, NewGrid, NewBand, NewMode, Today, Confirmed, Worked, Unknown } kind = Unknown;
    /// 0 a new entity, zone, park or grid; 1 a new band; 2 a new mode; 3 the rest; 4 worked today (a duplicate).
    int rank = 3;
    int zone = 0;  ///< the zone a NewCqZone or NewItuZone brings
    /// A new entity, park, grid, band or mode.
    bool needed() const { return rank < 3; }
};
/// What a spot means to the hunt, from its status (spotStatus against the context's index).
Mark mark(const Spot &s, const SpotStatus &st, const Context &c);
/// A mark as the Spots panel's Needed column says it: "NEW DXCC", "NEW CQ 25", "NEW ITU 45", "NEW park", "NEW grid", "new band",
/// "new mode", "today", "confirmed", "worked" (translated); "" Unknown. A reference of another program than POTA or WWFF is "NEW
/// reference".
std::string markText(const Mark &m, const Spot &s);

/// The ticks a spot answers (Tick bits), Park-to-Park only while activating, the zones only while hunted (Context::hunted);
/// `watched`: your watch list names it. Your own signal (Spot::heardMe) and a station heard turned around (Spot::hearer) answer none.
unsigned ticksOf(const Spot &s, const SpotStatus &st, const Context &c, bool watched);
/// Whether the hunt keeps a spot: with no tick in force (Park-to-Park counts only while activating) every spot, else one that answers
/// a tick; and with Needed only, a needed one. A report of your own signal (Spot::heardMe: who heard you) is no station to hunt: kept
/// only while the hunt keeps everything (no tick in force, not Needed only), as the Map shows who hears you.
bool keeps(const Hunt &h, const Spot &s, const SpotStatus &st, const Context &c, bool watched);
/// The ticks in force: Park-to-Park only while activating.
unsigned ticksInForce(const Hunt &h, const Context &c);
/// The order to show kept spots in, as indexes into `spots` (`marks` theirs): with Needed first, by rank; else with Park-to-Park
/// in force, the parks you haven't hunted first; then the newest; then as given.
std::vector<size_t> order(const Hunt &h, const Context &c, const std::vector<Spot> &spots, const std::vector<Mark> &marks);

/// The spots of several sources (a site's own list, the feeds') as one: a spot each station and band (the call without its
/// portable parts, sameStation's), the one with a program first (it says the park), else the newest, else the first given.
std::vector<Spot> merged(const std::vector<Spot> &spots);

/// The spots of each band in band order, with how many stations each has: the band strip.
std::vector<std::pair<std::string, size_t>> bandCounts(const std::vector<Spot> &spots);

}  // namespace adif::hunt
