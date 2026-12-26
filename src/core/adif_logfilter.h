// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's filter bar, without its controls: what each QSO of a log is as the filters ask (its band, mode, date,
// confirmations, programs, entity, grid, zones, distance, power and problems), and whether it passes the filters chosen. The
// plugin's Log Table shows the rows that pass, with its search.
#pragma once

#include "adif_lint.h"
#include "adif_world.h"

#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace adif::logfilter {

/// What a QSO is, for the filters.
struct Facts {
    int group = -1;                      ///< its DocModel group
    std::string band, mode, submode;     ///< BAND (lower case), MODE and SUBMODE (upper case)
    int modeGroup = 2;                   ///< 0 CW, 1 phone, 2 data (as adif_enrich's modeGroup)
    std::string date;                    ///< QSO_DATE as written (YYYYMMDD)
    bool byLotw = false, byEqsl = false, byCard = false;  ///< confirmed by each (Y or V)
    bool uploaded = false;               ///< sent or uploaded anywhere: LoTW, eQSL, Club Log, QRZ.com, HRDLog.net
    std::set<std::string> programs;      ///< the other station's: POTA, SOTA, WWFF, IOTA
    int dxcc = 0;                        ///< DXCC, else the country data's; 0 not known
    std::string grid;                    ///< GRIDSQUARE, upper case
    int cq = 0, itu = 0;                 ///< the zones, as the Map resolves them; 0 not known
    double km = -1;                      ///< how far: DISTANCE, else from MY_GRIDSQUARE (or `homeGrid`) to its place; -1 not known
    double watts = -1;                   ///< TX_PWR; -1 not written
    bool problem = false;                ///< Check Log has an error or a warning in it
    bool incomplete = false;             ///< no NAME, QTH or GRIDSQUARE: the rows worth enriching
    // For the Logbook's panels (adif_logcounts.h, its map):
    std::string call;                    ///< CALL, upper case
    bool eqslAg = false;                 ///< EQSL_AG Y: eQSL's Authenticity Guaranteed (ADIF 3.1.6)
    bool satellite = false;              ///< PROP_MODE SAT
    std::string state;                   ///< the US state, as the Map resolves it (US QSOs only)
    std::vector<std::string> parks;      ///< the POTA parks hunted (theirParks, as POTA's list writes them)
    bool placed = false;                 ///< where it was is known, as closely as the Map knows it (a place, a square, an entity)
    double lat = 0, lon = 0;             ///< that place, in degrees
    bool confirmed() const { return byLotw || byEqsl || byCard; }
};

enum class Confirmation { any, confirmed, notConfirmed, lotw, eqsl, card, notUploaded };
enum class Power { any, qrp, upTo100, over100, notRecorded };
enum class Problems { any, checkLog, incomplete };

/// The filters chosen: each left empty (or any) passes every QSO; those set must all pass.
struct Filter {
    std::string band;                ///< a band, any case
    int modeGroup = -1;              ///< 0 CW, 1 phone, 2 data; -1 any
    std::string mode;                ///< a MODE or SUBMODE, any case
    std::string from, to;            ///< QSO_DATE from and to (YYYYMMDD), both included; either may be empty
    Confirmation confirmation = Confirmation::any;
    std::string program;             ///< POTA, SOTA, WWFF or IOTA
    int dxcc = 0;                    ///< an entity
    std::string grid;                ///< a field or square ("EN", "EN52"), any case: GRIDSQUARE begins with it
    int cq = 0, itu = 0;             ///< a CQ zone or an ITU zone
    bool distanceUnknown = false;    ///< only the QSOs whose distance isn't known
    double kmFrom = -1, kmTo = -1;   ///< a distance range in km, both included; -1 open
    Power power = Power::any;
    Problems problems = Problems::any;
    /// How many filters are set: the mode's group and its mode count as one, the dates as one, the distance as one.
    int count() const;
};

/// Whether a QSO passes every filter set.
bool matches(const Filter &f, const Facts &q);
/// Each record's facts, in document order: from the record, the Map's view of it (mapData: zones, entity, place) and Check
/// Log's problems in `lint`. `homeGrid` is where you were when a record has no MY_GRIDSQUARE ("" for none).
std::vector<Facts> facts(std::string_view text, const LintResult &lint, const MapContext &context, std::string_view homeGrid);

}  // namespace adif::logfilter
