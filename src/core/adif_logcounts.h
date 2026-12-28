// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the Logbook's Summary and Awards panels count for the QSOs shown: from each QSO's facts (adif_logfilter.h), the QSOs by
// band, mode, year, entity and confirmation; and for DXCC, WAS, WAZ, VUCC and POTA, how many entities, states, zones, squares
// and parks were worked and how many of them are confirmed as each award accepts confirmations (kDxcc…).
//
// The awards' rules (fetched 2026-12-26): ARRL's DXCC, WAS and VUCC take LoTW and QSL cards, no eQSL (arrl.org/e-qsl-policy);
// WAS counts DC for Maryland (arrl.org/was); VUCC counts 4-character squares per band of 50 MHz and up, Satellite its own
// (arrl.org/vucc); CQ's WAZ takes LoTW, cards and eQSL's Authenticity Guaranteed, by CQ zone 1 to 40 (lotw.arrl.org's WAZ help;
// eqsl.cc 2009-01-13); POTA's hunters get credit from the activators' logs, no confirmation (docs.pota.app rules).
#pragma once

#include "adif_logfilter.h"

#include <cstddef>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif::logcounts {

/// The confirmations an award accepts: LoTW, eQSL (any, or only Authenticity Guaranteed), a card.
struct Accepts {
    bool lotw = false, eqsl = false, card = false, eqslAg = false;
};

/// One award's tally: how many of its units were worked, how many of those are confirmed as it accepts, and how many it has (0
/// open-ended).
struct Tally {
    size_t worked = 0, confirmed = 0, of = 0;
};

/// The awards' tallies. VUCC is per band (each band its own award), of 50 MHz and up, in band order, then "SAT" for satellite
/// QSOs (PROP_MODE SAT, its own award, not their bands'); POTA's parks need no confirmation (an activator's log gives the hunter
/// credit), so its `confirmed` stays 0.
struct Awards {
    Tally dxcc, was, waz, pota;
    std::vector<std::pair<std::string, Tally>> vucc;
};

/// How many QSOs have something: a band, a mode, a year, an entity (its DXCC number).
struct Count {
    std::string key;
    size_t qsos = 0;
};

/// The QSOs counted: how many, how many confirmed (by any) and by each, and by band (in band order), mode (most first), year
/// (newest first) and entity (most first; key the DXCC number).
struct Summary {
    size_t qsos = 0, confirmed = 0, lotw = 0, eqsl = 0, card = 0;
    std::vector<Count> bands, modes, years, entities;
};

/// What each award accepts: DXCC, WAS, WAZ, VUCC.
extern const Accepts kDxcc, kWas, kWaz, kVucc;

/// The summary of the QSOs `counted` lets through (by index into `qsos`; empty counts every one).
Summary summarize(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted);
/// The same QSOs counted under one block's keys (logfilter::keysOf's `what`), in the keys' own order: bands by frequency, zones by
/// number, the rest by name. A QSO at two of your parks counts under each.
std::vector<Count> countBy(std::string_view what, const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted);
/// The entities, US states and grid squares worked for the first time in a year.
struct NewOnes {
    std::string year;
    size_t entities = 0, states = 0, grids = 0;
};
/// What was new in each year, oldest first, among the same QSOs (a QSO without a date counts nowhere).
std::vector<NewOnes> newOnes(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted);
/// How far the same QSOs were: the longest and whose it was, the average, and how many have no distance (longest -1: none has).
struct Distances {
    double longest = -1, average = -1;
    std::string call;
    size_t unknown = 0;
};
Distances distances(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted);
/// The awards' tallies for the same QSOs.
Awards awards(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted);
/// How many squares VUCC takes on a band ("SAT" for satellites): 100 on 50 and 144 MHz and by satellite, 50 on 222 and 432, 25 on
/// 902 and 1296, 10 on 2.3 GHz, 5 above (ARRL's VUCC Rules, March 2023, read 2026-12-28); 0 under 50 MHz.
size_t vuccNeeds(const std::string &band);
/// A line of the Awards panel: an award, or it on one band.
struct AwardLine {
    std::string id, award, band;       ///< "was.20m", "was", "20m"; the band "" for the award itself
    Tally tally;                       ///< `of` what it takes: DXCC 100 (the first award), WAS 50, WAZ 40, VUCC vuccNeeds; POTA 0
    std::vector<std::string> missing;  ///< WAS's states and WAZ's zones not worked yet
};
/// The lines of `awards` (dxcc, was, waz, vucc, pota) in that order, for the same QSOs; those in `byBand` (dxcc, was) with a line
/// for each band worked under them; VUCC only by band.
std::vector<AwardLine> awardLines(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted,
                                  const std::vector<std::string> &awards, const std::vector<std::string> &byBand);

}  // namespace adif::logcounts
