// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What a log has worked, and what a spot or a contact means for it: the Map colours spots by it and its status bar sums the
// log up, and QSO Details says why the contact being logged is worth having. Each QSO's DXCC entity is the record's DXCC,
// else the country data's for its call; bands are compared in lower case, modes by group (CW, phone, data: modeGroup in
// adif_enrich.h), calls without their portable parts (lookupCall).
#pragma once

#include "adif_country.h"
#include "adif_spots.h"
#include "adif_world.h"

#include <cstddef>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace adif {

/// What a log has worked: by DXCC entity, by call, and the parks, squares and IOTA groups.
struct WorkedIndex {
    /// One DXCC entity's QSOs.
    struct Entity {
        std::set<std::string> bands, confirmedBands;  ///< Lower case.
        std::set<int> modes, confirmedModes;          ///< Mode groups.
        std::set<std::pair<std::string, int>> slots;  ///< Band and mode group.
        size_t qsos = 0;
        bool confirmed = false;  ///< Any of its QSOs is.
    };
    /// One call's QSOs.
    struct Call {
        size_t qsos = 0;
        int firstYear = 0;  ///< The year of the earliest; 0 when no date says.
        bool confirmed = false;
        std::set<std::string> bands;
        std::set<int> modes;
    };
    std::map<int, Entity> entities;     ///< By DXCC entity code.
    std::map<std::string, Call> calls;  ///< By lookupCall().
    std::set<std::string> parks;        ///< POTA parks hunted, as POTA's list writes them.
    std::set<std::string> grids;        ///< 4-character squares, upper case.
    std::set<std::string> iota;         ///< IOTA groups worked ("EU-005").
    std::set<int> cqZones, ituZones;    ///< The zones worked, as the Map's zone layers count them (MapQso::areas).
};
/// The index of what these QSOs worked; the country data places the calls whose records give no DXCC.
WorkedIndex workedIndex(const std::vector<MapQso> &qsos, const CountryTable *countries);

/// What a spot's DXCC entity needs, on its band and in its mode group: never worked (a new one), not on this band, not in this
/// mode on this band, worked, confirmed (on this band); Unknown when the country data can't place the call.
enum class SpotNeed { NewDxcc, NewBand, NewMode, Worked, Confirmed, Unknown };
/// What a spot means for the log.
struct SpotStatus {
    SpotNeed need = SpotNeed::Unknown;
    int dxcc = 0;
    std::string entity;  ///< The entity's name.
    bool newPark = false;  ///< A POTA spot of a park you haven't hunted.
    size_t callQsos = 0;   ///< Your QSOs with the call.
    int callFirstYear = 0;      ///< The year of the first of them; 0 when none says.
    bool callConfirmed = false;  ///< Any of them is confirmed.
    std::set<std::string> callBands;  ///< The bands you worked the call on.
};
/// What a spot means for the log.
SpotStatus spotStatus(const WorkedIndex &w, const Spot &s, const CountryTable *countries);
/// "new DXCC", "new band", "new mode", "worked", "confirmed" (translated); "" when Unknown.
std::string spotNeedText(SpotNeed n);
/// Wanted: a new DXCC, band or mode, or a new park.
bool spotWanted(const SpotStatus &st);
/// How wanted, for ordering: 0 a new DXCC, 1 a new band, 2 a new mode, 3 a new park, 4 not.
int spotPriority(const SpotStatus &st);

/// A watch list: calls (matched without their portable parts), program references (a POTA park, an IOTA group...) and DXCC
/// entities by name. Read from text split at commas and line breaks, each trimmed and in upper case, in order, without repeats.
std::vector<std::string> watchList(std::string_view text);
/// A watch list as text, comma-separated.
std::string watchListText(const std::vector<std::string> &list);
/// What on the list a spot is for: its call, one of its references, else its entity (`entity`, spotStatus's name); "" when
/// nothing.
std::string watchedFor(const std::vector<std::string> &list, const Spot &s, const std::string &entity);

/// A band slot's state for a DXCC entity.
enum class SlotState { None, Worked, Confirmed };
/// A DXCC entity's band slots, 160m to 6m and any other band worked there, in band order: each band, and whether it is
/// confirmed, worked or not yet.
std::vector<std::pair<std::string, SlotState>> bandSlots(const WorkedIndex &w, int dxcc);

/// A reason a contact is worth having (contactInterest).
enum class InterestKind { Watched, Duplicate, NewForActivation, NewDxcc, NewBand, NewMode, Worked, Confirmed, ParkToPark, NewPark, Before, FirstQso };
/// One reason, and how QSO Details says it.
struct Interest {
    InterestKind kind;
    std::string text;  ///< Translated.
};
/// The contact being logged, as contactInterest needs it.
struct ContactSubject {
    std::string call, band, mode;
    std::string date8;              ///< The QSO's UTC day, YYYYMMDD.
    std::vector<std::string> refs;  ///< The other station's references (POTA_REF, else SIG_INFO).
    std::string program;            ///< Theirs: "POTA" when those are POTA parks, "WWFF", "SOTA"...; "".
    bool activating = false;        ///< You are in the middle of an activation.
};
/// Why a contact is worth having, for the QSO being logged (QSO Details), as the Map's selected panel says it for a spot: on
/// your watch list; in the middle of an activation, a duplicate (this call on this band and mode group already today, UTC,
/// which a program counts once) or new for it, otherwise what it means for the log (a new DXCC entity, band or mode, or worked
/// or confirmed there already); park to park (the other station's references) and a park you haven't hunted; and your QSOs
/// with the call before. An activation's log starts empty, so what it means for the log is left out then: everything in it
/// would be new.
std::vector<Interest> contactInterest(const WorkedIndex &w, const std::vector<MapQso> &qsos, const ContactSubject &c,
                                      const CountryTable *countries, const std::vector<std::string> &watch);

/// The log at a glance, for the Map's status bar.
struct LogGlance {
    size_t qsos = 0, dxcc = 0, dxccConfirmed = 0, states = 0, grids = 0;  ///< US states; 4-character squares.
    size_t today = 0;                     ///< Today's QSOs.
    size_t todayModes[3] = {0, 0, 0};     ///< Today's, by mode group: CW, phone, data.
    std::vector<std::string> todayBands;  ///< Today's bands, in band order.
    std::string lastCall, lastTime;       ///< The last QSO today (latest TIME_ON).
};
/// The log at a glance: its QSOs, DXCC entities (and how many confirmed), US states and 4-character squares; and today's (the
/// UTC day `today`, "YYYYMMDD") QSOs, by mode group and band, and the last of them.
LogGlance logGlance(const std::vector<MapQso> &qsos, const WorkedIndex &w, const std::string &today);

}  // namespace adif
