// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Reference tables an operator keeps beside the radio, for Operating Aids: the Q-codes in use on the air, and the IARU's band plan
// for the station's region, 160 to 10 metres.
//
// Sources:  each table's is in the table (Source), with its own date and the day it was read; each row is in its source, none from
//           memory. Where a source prints nothing for a thing, there is no row (the tables' comments say what was left out).
// Meaning:  a band plan is the IARU's recommendation of what goes where. It is not the limit of a licence, which comes first.
// Text:     English for tr(), so the plugin shows it in its language.
#pragma once

#include "adif_country.h"

#include <string_view>
#include <vector>

namespace adif::reference {

/// Where a table comes from: the document, its own date, where it is, and when it was read.
struct Source {
    const char *title, *dated, *url, *read;
};

// MARK: - Q-codes

/// A Q-code as a statement; sent with a question mark, it asks the same.
struct QCode {
    const char *code;
    const char *text;  ///< English, for tr()
};
/// In the alphabet's order. The codes the IARU's handbook lists as the ones in use on the air, in words of our own.
const std::vector<QCode> &qCodes();
const Source &qCodesSource();         ///< which codes are in use: the IARU
const Source &qCodesMeaningSource();  ///< what each means: the ITU

// MARK: - The band plans

/// The ITU Region an entity is in (1 Europe, Africa, the Middle East and northern Asia; 2 the Americas; 3 the rest of Asia and
/// Oceania), worked out from where the country file puts it and the Regions' boundaries; 0 when it can't be told (Antarctica).
int ituRegion(const CountryInfo &entity);

/// What a segment is for.
enum class Use {
    Cw,
    Narrow,       ///< CW and digital modes, up to 500 Hz wide
    Digital,      ///< CW and digital modes, up to 2.7 kHz
    AllDigital,   ///< all modes, digital modes preferred
    Voice,        ///< CW and voice
    All,
    WeakSignal,   ///< weak-signal modes, up to 20 Hz
    Beacons,
    Satellites,
    FmRepeaters,
    Fm,
    Guard,        ///< nothing sent
};
const char *useText(Use use);  ///< English, for tr()

/// A segment's flags.
enum : unsigned {
    kDx = 1,           ///< priority for contacts between continents
    kUnattended = 2,   ///< automatically controlled data stations
    kWithBeacons = 4,  ///< beacons there too
};

/// A segment of a band plan: its edges, what it is for and its flags (kDx...).
struct Segment {
    double lo, hi;  ///< kHz
    Use use;
    unsigned flags = 0;
};

/// What gathers at a frequency (the plans' "centres of activity" and calling frequencies).
enum class Activity { QrpCw, SlowCw, QrpVoice, Qrp, DigitalVoice, Images, Emergency, DxVoice, Dx, Dxpeditions, Am, FmCalling, RttyDx, Ft8, Wspr };
const char *activityText(Activity a);  ///< English, for tr()

/// A centre of activity: its frequency (kHz) and what gathers there.
struct Centre {
    double khz;
    Activity activity;
};

/// A band in a region's plan, as the plan prints it.
struct BandPlan {
    int region;
    const char *band;  ///< ADIF's name ("20m")
    std::vector<Segment> segments;
    std::vector<Centre> centres;
};
/// The plan for an ADIF band in a region (1 to 3); nullptr for a band the tables don't have.
const BandPlan *bandPlan(int region, std::string_view band);
/// Every band plan the tables have, region by region, each band in its order from 160 to 10 metres.
const std::vector<BandPlan> &bandPlans();
/// A region's plan's source; a region outside 1 to 3 is taken as the nearest of them.
const Source &bandPlanSource(int region);

/// A plan's segments as lines to read, without gaps in their order: neighbours for the same use in one, and where two overlap in
/// print the second from the first's end. `brief`: whatever the flags; else a segment for DX or unattended data has its own line.
std::vector<Segment> planLines(const BandPlan &plan, bool brief);

}  // namespace adif::reference
