// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Where a contact is, from what is known of it while it is being logged: the one answer the Interactive Map and the Static Map
// both show.
//
// Best first: LAT and LON; GRIDSQUARE; the park or summit in POTA_REF, SIG_INFO, WWFF_REF or SOTA_REF; the lookup's own place (a
// callbook's, the station's home); its spot; its country, roughly. A step that can't say where goes on to the next. A field the
// lookup filled, and which still holds what it put there, is the lookup's place, not the operator's: an activator is at the park,
// though the callbook filled GRIDSQUARE with the home's.
//
// Of the programs' lists only POTA's is at hand (adif_parks.h, once downloaded): a WWFF or SOTA reference has no place here unless
// it is a POTA park's.
#pragma once

#include "adif_profiles.h"

#include <cstdint>
#include <map>
#include <string>

namespace adif {

class CountryTable;
class PotaParks;

/// What placed a contact, best first.
enum class PlaceFrom : uint8_t { None, LatLon, Grid, Reference, Lookup, Spot, Country };

/// Where a contact is, and how that is known.
struct ContactPlace {
    PlaceFrom from = PlaceFrom::None;  ///< None when nothing placed it.
    double lat = 0, lon = 0;   ///< Degrees, north and east positive.
    bool approximate = false;  ///< Only its country is known: the place is the country's, not the station's.
    std::string name;          ///< What names the place: "JO62qm", "US-1234", "Germany"; "" when only its degrees do.

    /// Whether anything placed it.
    explicit operator bool() const { return from != PlaceFrom::None; }
    /// Every member alike.
    bool operator==(const ContactPlace &o) const {
        return from == o.from && lat == o.lat && lon == o.lon && approximate == o.approximate && name == o.name;
    }
    bool operator!=(const ContactPlace &o) const { return !(*this == o); }
};

/// What is known of a contact being logged. Whatever isn't known is left as it is here.
struct ContactKnown {
    FieldList fields;  ///< The form's fields, as typed.

    /// What the lookup found, and for which call: it counts only while CALL is still that call.
    struct {
        std::string call;                           ///< The call it looked up.
        std::map<std::string, std::string> filled;  ///< The fields it filled itself, with what it put there.
        std::string grid;                           ///< The callbook's grid square, in a field or not.
    } lookup;

    /// Where a spot of the station places it, when one does.
    struct {
        bool placed = false;      ///< A spot places it: lat and lon say where.
        double lat = 0, lon = 0;
        std::string grid;         ///< The spot's grid square, when it gives one.
    } spot;

    const PotaParks *parks = nullptr;         ///< POTA's list; none, or empty, until it is downloaded.
    const CountryTable *countries = nullptr;  ///< The country file.
};

/// Where the contact is by the best that is known; PlaceFrom::None when nothing says. Without a CALL, only what the form itself says.
ContactPlace contactPlace(const ContactKnown &known);

}  // namespace adif
