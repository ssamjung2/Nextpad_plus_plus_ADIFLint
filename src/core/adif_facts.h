// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What New QSO's lookup says about the station being logged, a fact a row: its operator and place, country and zones,
// grid, distance and bearings from your grid, and its local time. The plugin adds the facts it keeps itself (LoTW, worked
// before, parks).
#pragma once

#include "adif_country.h"

#include <string>
#include <vector>

namespace adif {

/// A row of the lookup's facts.
struct LookupFact {
    std::string label, value;  ///< Translated.
    std::string tip;           ///< More about it, for its tooltip; "" none.
};

/// What is known of the station being logged, from New QSO's fields and the callbook.
struct LookupSubject {
    std::string call;
    std::string name, qth, state;  ///< New QSO's, else the callbook's.
    std::string grid;              ///< New QSO's GRIDSQUARE, else the callbook's.
    bool gridFromCallbook = false;  ///< The grid is the callbook's (the row says so).
    bool away = false;             ///< A portable or park station: the callbook's place is its home.
    std::string country;           ///< The ADIF COUNTRY name ("" none).
    const CountryInfo *entity = nullptr;  ///< Its DXCC entity from the country file; null none.
    std::string myGrid;            ///< Your station's locator ("" none).
    bool miles = false;            ///< Distances in miles, else kilometres.
    long long now = 0;             ///< Unix seconds, for their local time.
};

/// The facts that can be said, in order: Operator, Country, Grid, Distance (and the bearings), Local time. A fact missing
/// its data is left out.
std::vector<LookupFact> lookupFacts(const LookupSubject &s);

/// "14:05 (UTC+1)" at `now` for a UTC offset in hours, half and quarter hours too; "" when `now` isn't positive.
std::string localTimeText(long long now, double utcOffsetHours);

}  // namespace adif
