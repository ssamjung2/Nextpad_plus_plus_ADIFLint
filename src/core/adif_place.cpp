// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Where a contact is: see adif_place.h. Its parts: the steps that can place it (degrees, a grid square, a park), then
// contactPlace, which tries them best first.
#include "adif_place.h"

#include "adif_country.h"
#include "adif_geo.h"
#include "adif_parks.h"
#include "adif_spec.h"
#include "adif_world.h"

#include <string_view>

namespace adif {
namespace {

std::string_view trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string_view() : s.substr(b, e - b + 1);
}

// A field's value in the form, trimmed; "" when the form hasn't it.
std::string_view valueOf(const FieldList &fields, std::string_view name) {
    for (const auto &f : fields)
        if (f.first == name) return trimmed(f.second);
    return {};
}

// LAT and LON as ADIF writes them, unless they are a placeholder (0, 0).
bool placeDegrees(std::string_view lat, std::string_view lon, ContactPlace *out) {
    double la = 0, lo = 0;
    if (!locationToDegrees(lat, true, &la) || !locationToDegrees(lon, false, &lo) || isPlaceholderPlace(la, lo)) return false;
    out->lat = la, out->lon = lo, out->name.clear();
    return true;
}

// A grid square's middle, from its whole pairs while it is being typed ("JO62q" is JO62 still). Not a field alone ("JO", 20 by 10
// degrees), which says less than the country does, nor a placeholder.
bool placeGrid(std::string_view grid, ContactPlace *out) {
    grid = grid.substr(0, grid.size() / 2 * 2);
    if (grid.size() < 4 || isPlaceholderGrid(grid) || !gridToLatLon(grid, &out->lat, &out->lon)) return false;
    out->name.assign(grid);
    for (size_t i = 0; i < out->name.size(); ++i) {  // as ADIF's own examples write it: JO62qm
        char &c = out->name[i];
        if (i < 2 && c >= 'a' && c <= 'z') c = (char)(c - 32);
        else if (i >= 4 && c >= 'A' && c <= 'Z') c = (char)(c + 32);
    }
    return true;
}

// The first park of a list ("US-1234@US-WI,US-2001") that POTA's list places.
bool placeReference(std::string_view refs, const PotaParks &parks, ContactPlace *out) {
    while (!refs.empty()) {
        const size_t comma = refs.find(',');
        const PotaPark *park = parks.find(trimmed(refs.substr(0, comma)));
        if (park && park->placed) {
            out->lat = park->lat, out->lon = park->lon, out->name = park->ref;
            return true;
        }
        refs = comma == std::string_view::npos ? std::string_view() : refs.substr(comma + 1);
    }
    return false;
}

}  // namespace

ContactPlace contactPlace(const ContactKnown &known) {
    ContactPlace p;
    const std::string_view call = valueOf(known.fields, "CALL");
    auto found = [&](PlaceFrom from) {
        p.from = from;
        return p;
    };
    auto value = [&](std::string_view name) { return valueOf(known.fields, name); };
    // Whether the lookup put a field's value there, and nobody has changed it.
    auto lookups = [&](const char *name) {
        auto f = known.lookup.filled.find(name);
        return f != known.lookup.filled.end() && trimmed(f->second) == value(name);
    };
    const bool looked = !call.empty() && equalsNoCase(trimmed(known.lookup.call), call);  // what it found is for this call

    const bool latLonLookups = lookups("LAT") && lookups("LON"), gridLookups = lookups("GRIDSQUARE");
    if (!latLonLookups && placeDegrees(value("LAT"), value("LON"), &p)) return found(PlaceFrom::LatLon);
    if (!gridLookups && placeGrid(value("GRIDSQUARE"), &p)) return found(PlaceFrom::Grid);
    if (known.parks) {
        // SIG_INFO names a park only for POTA's own SIG, or while SIG isn't given: another program's number can look like a park's.
        const std::string_view sig = value("SIG");
        for (const char *name : {"POTA_REF", "SIG_INFO", "WWFF_REF", "SOTA_REF"})
            if ((std::string_view(name) != "SIG_INFO" || sig.empty() || equalsNoCase(sig, "POTA")) && placeReference(value(name), *known.parks, &p))
                return found(PlaceFrom::Reference);
    }
    if (looked && ((latLonLookups && placeDegrees(value("LAT"), value("LON"), &p)) || (gridLookups && placeGrid(value("GRIDSQUARE"), &p)) ||
                   placeGrid(trimmed(known.lookup.grid), &p)))
        return found(PlaceFrom::Lookup);
    if (known.spot.placed && !call.empty()) {
        p.lat = known.spot.lat, p.lon = known.spot.lon, p.name = known.spot.grid;
        return found(PlaceFrom::Spot);
    }
    CountryInfo country;
    if (known.countries && known.countries->lookup(call, &country) && !(country.lat == 0 && country.lon == 0)) {
        p.lat = country.lat, p.lon = country.lon, p.name = country.name, p.approximate = true;
        return found(PlaceFrom::Country);
    }
    return ContactPlace();
}

}  // namespace adif
