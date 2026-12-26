// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The country data: a callsign's country (DXCC entity) from its prefix, offline, using Jim Reisert AD1C's country files
// (cty.csv from Big CTY, www.country-files.com, MIT licence; format checked 2026-10-07 against bigcty-20260915). Each line is
//   prefix,name,DXCC,continent,CQ,ITU,lat,lon(+W),UTC offset,aliases;
// aliases are space-separated prefixes, "=CALL" for an exact callsign, each optionally followed by (CQ) [ITU] <lat/lon>
// {continent} ~offset~ overrides. A leading '*' marks a WAE/CQ-only entity; its DXCC number is the ARRL entity.
#pragma once

#include "adif_enrich.h"

#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace adif {

/// An entity as the country data gives it (or one of its aliases, with their overrides).
struct CountryInfo {
    int dxcc = 0;           ///< ADIF DXCC entity code
    std::string name;       ///< AD1C's name ("United States")
    std::string continent;  ///< AF AN AS EU NA OC SA
    int cq = 0, itu = 0;    ///< its CQ and ITU zones
    double lat = 0, lon = 0;  ///< degrees, north and east positive
    /// Its standard time, hours ahead of UTC (+9 Japan, -5 the US's east), as the file gives it with the sign the other way
    /// (hours west, like its longitudes): no daylight saving time, and one zone for a country that spans several.
    double utcOffset = 0;
    bool hasUtcOffset = false;  ///< the file gives its UTC offset
    /// The zone is a guess for this call: its entity spans several zones (its aliases give others), and no exact "=CALL" entry
    /// gave this one. A prefix's zone (W6's CQ 3) is a guess too: a call moves with its holder.
    bool cqGuess = false, ituGuess = false;
};

/// The country data, read from cty.csv.
class CountryTable {
public:
    /// Parses cty.csv, replacing what was read before; false (with the reason, translated) when nothing usable was found.
    bool load(std::string_view ctyCsv, std::string *error = nullptr);
    /// Whether nothing is loaded.
    bool empty() const { return entities_.empty(); }
    /// How many entities are loaded.
    size_t entities() const { return entities_.size(); }
    /// Every entity in the file, the WAE and CQ-only ones too (Sicily, Shetland... under their ARRL entity's number), each with
    /// where the file puts it.
    const std::vector<CountryInfo> &all() const { return entities_; }
    /// The entity for a callsign: an exact "=CALL" entry first, else the longest matching prefix. In a portable call the
    /// location prefix decides (VE3/K1ABC is Canada; of two parts, the shorter); /P, /M, /QRP, /A, a call-area digit and the like
    /// are ignored; /MM and /AM are no entity. False when none matches.
    bool lookup(std::string_view call, CountryInfo *out) const;

private:
    struct Alias {
        size_t entity = 0;
        int cq = -1, itu = -1;
        std::string continent;
        bool hasLatLon = false;
        double lat = 0, lon = 0;
    };
    bool resolve(const Alias &a, bool exact, CountryInfo *out) const;
    std::vector<CountryInfo> entities_;
    std::vector<char> cqVaries_, ituVaries_;  // by entity: an alias gives another CQ, ITU zone
    std::unordered_map<std::string, Alias> exact_, prefix_;
    size_t longest_ = 0;
};

/// ADIF fields for a contact with `call`: DXCC, COUNTRY (ADIF's own entity name, as LoTW uses), CQZ, ITUZ, CONT. Empty when
/// the call matches no entity.
FieldMap countryFields(const CountryTable &table, std::string_view call);

}  // namespace adif
