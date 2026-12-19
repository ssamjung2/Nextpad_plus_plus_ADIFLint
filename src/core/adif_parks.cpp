// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// POTA's park list: see adif_parks.h. Its parts: a reference as the list writes it, loading the list, finding a park (old
// program names too), searching by what was typed, and the parks nearest a place.
#include "adif_parks.h"

#include "adif_formats.h"
#include "adif_geo.h"
#include "adif_lint.h"
#include "adif_tools.h"

#include <algorithm>
#include <cmath>
#include <cstdio>

namespace adif {
namespace {

std::string trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

std::string upper(std::string s) {
    for (char &c : s)
        if (c >= 'a' && c <= 'z') c = (char)(c - 'a' + 'A');
    return s;
}

}  // namespace

std::string potaListRef(std::string_view ref) {
    std::string v = upper(trimmed(ref));
    if (!isPotaRef(v)) return "";
    return v.substr(0, v.find('@'));
}

size_t PotaParks::load(std::string_view csv) {
    parks_.clear(), active_ = 0;
    std::vector<std::vector<std::string>> rows = parseCsv(csv);
    if (rows.empty()) return 0;
    const char *const kColumns[] = {"reference", "name", "active", "entityId", "locationDesc", "latitude", "longitude"};
    size_t col[7];
    for (size_t k = 0; k < 7; ++k) {
        auto it = std::find_if(rows[0].begin(), rows[0].end(), [&](const std::string &h) { return trimmed(h) == kColumns[k]; });
        if (it == rows[0].end()) return 0;
        col[k] = (size_t)(it - rows[0].begin());
    }
    size_t need = *std::max_element(std::begin(col), std::end(col));
    for (size_t i = 1; i < rows.size(); ++i) {
        const std::vector<std::string> &r = rows[i];
        if (r.size() <= need) continue;
        PotaPark p;
        p.ref = upper(trimmed(r[col[0]]));
        if (!isPotaRef(p.ref) || p.ref.find('@') != std::string::npos) continue;
        p.name = trimmed(r[col[1]]);
        p.active = trimmed(r[col[2]]) != "0";
        double n = 0;
        if (parseAdifNumber(trimmed(r[col[3]]), &n) && n >= 0 && n < 10000) p.entity = (int)n;
        p.location = upper(trimmed(r[col[4]]));
        double lat = 0, lon = 0;
        if (parseAdifNumber(trimmed(r[col[5]]), &lat) && parseAdifNumber(trimmed(r[col[6]]), &lon) && std::fabs(lat) <= 90 &&
            std::fabs(lon) <= 180 && (lat != 0 || lon != 0))
            p.lat = lat, p.lon = lon, p.placed = true;
        parks_.push_back(std::move(p));
    }
    std::stable_sort(parks_.begin(), parks_.end(), [](const PotaPark &a, const PotaPark &b) { return a.ref < b.ref; });
    // One row per reference: a repeat (never seen in the list) keeps the first.
    parks_.erase(std::unique(parks_.begin(), parks_.end(), [](const PotaPark &a, const PotaPark &b) { return a.ref == b.ref; }), parks_.end());
    active_ = (size_t)std::count_if(parks_.begin(), parks_.end(), [](const PotaPark &p) { return p.active; });
    return parks_.size();
}

const PotaPark *PotaParks::find(std::string_view ref) const {
    std::string key = potaListRef(ref);
    if (key.empty()) return nullptr;
    auto look = [&](const std::string &k) -> const PotaPark * {
        auto it = std::lower_bound(parks_.begin(), parks_.end(), k, [](const PotaPark &p, const std::string &x) { return p.ref < x; });
        return it != parks_.end() && it->ref == k ? &*it : nullptr;
    };
    if (const PotaPark *p = look(key)) return p;
    // Programs POTA renamed in 2024 to ISO codes, keeping the parks' numbers
    // (docs.pota.app/docs/changes: united-states, modified 2024-03-20; great-britain, 2024-03-24;
    // 2024-03-14; read 2026-10-14). Only these: the US territories and GI, GM and GW were
    // renumbered, and an old Canadian VE- is now Venezuela's prefix.
    static const char *const kRenamed[][2] = {{"K", "US"}, {"G", "GB"}, {"OA", "PE"}, {"TG", "GT"}, {"T7", "SM"}, {"TA", "TR"}};
    std::string program = key.substr(0, key.find('-')), number = key.substr(key.find('-'));
    for (const auto &r : kRenamed)
        if (program == r[0]) return look(r[1] + number);
    return nullptr;
}

namespace {

// Lower case, Latin accents dropped (UTF-8 é, ü, ñ... as e, u, n), for matching what was typed.
std::string folded(std::string_view s) {
    std::string out;
    out.reserve(s.size());
    for (size_t i = 0; i < s.size(); ++i) {
        unsigned char c = (unsigned char)s[i];
        if (c < 0x80) {
            out += (char)std::tolower(c);
            continue;
        }
        if ((c == 0xC3) && i + 1 < s.size()) {  // U+00C0..U+00FF
            unsigned char d = (unsigned char)s[++i];
            static const char kLatin1[] = "aaaaaaaceeeeiiiidnooooo*ouuuuyts"  // C3 80..9F (upper case)
                                          "aaaaaaaceeeeiiiidnooooo/ouuuuyty";  // C3 A0..BF (lower case)
            if (d >= 0x80 && d <= 0xBF) out += kLatin1[d - 0x80];
            continue;
        }
        out += (char)c;  // other scripts as they are
    }
    return out;
}

std::vector<std::string> words(const std::string &s) {
    std::vector<std::string> out;
    std::string w;
    for (char c : s + " ")
        if (c == ' ' || c == ',' || c == '-' || c == '(' || c == ')') {
            if (!w.empty()) out.push_back(w);
            w.clear();
        } else {
            w += c;
        }
    return out;
}

}  // namespace

std::vector<size_t> PotaParks::search(std::string_view text, size_t limit, const double *lat, const double *lon) const {
    std::string q = folded(trimmed(std::string(text)));
    std::vector<size_t> out;
    if (q.empty() || !limit) return out;
    std::vector<std::string> qw = words(q);
    struct Hit {
        size_t index;
        int rank;
        double km;
    };
    std::vector<Hit> hits;
    for (size_t i = 0; i < parks_.size(); ++i) {
        const PotaPark &p = parks_[i];
        std::string ref = folded(p.ref), name = folded(p.name), place = folded(p.location);
        int rank = -1;
        if (ref == q) rank = 0;
        else if (ref.compare(0, q.size(), q) == 0) rank = 1;
        else if (name.compare(0, q.size(), q) == 0) rank = 2;
        else if (!place.empty() && (place == q || place.find(q + ",") == 0 || place.find("," + q) != std::string::npos)) rank = 4;
        else {
            bool all = !qw.empty();
            for (const std::string &w : qw) all = all && name.find(w) != std::string::npos;
            if (all) rank = 3;
        }
        if (rank < 0) continue;
        double km = lat && lon && p.placed ? greatCircleKm(*lat, *lon, p.lat, p.lon) : 1e9;
        hits.push_back({i, rank * 2 + (p.active ? 0 : 1), km});
    }
    std::sort(hits.begin(), hits.end(), [&](const Hit &a, const Hit &b) {
        if (a.rank != b.rank) return a.rank < b.rank;
        if (a.km != b.km) return a.km < b.km;
        return parks_[a.index].ref < parks_[b.index].ref;
    });
    for (size_t i = 0; i < hits.size() && out.size() < limit; ++i) out.push_back(hits[i].index);
    return out;
}

std::vector<ParkDistance> nearestParks(const std::vector<PotaPark> &parks, const std::vector<size_t> &candidates, double lat, double lon,
                                       size_t limit) {
    std::vector<ParkDistance> out;
    out.reserve(candidates.size());
    for (size_t i : candidates)
        if (i < parks.size() && parks[i].placed)
            out.push_back({i, greatCircleKm(lat, lon, parks[i].lat, parks[i].lon), initialBearing(lat, lon, parks[i].lat, parks[i].lon)});
    auto nearer = [&](const ParkDistance &a, const ParkDistance &b) { return a.km != b.km ? a.km < b.km : parks[a.park].ref < parks[b.park].ref; };
    if (out.size() > limit) {
        std::partial_sort(out.begin(), out.begin() + (std::ptrdiff_t)limit, out.end(), nearer);
        out.resize(limit);
    } else {
        std::sort(out.begin(), out.end(), nearer);
    }
    return out;
}

std::string distanceText(double km, bool miles) {
    double v = miles ? km / 1.609344 : km;  // the international mile, 1,609.344 m
    char out[32];
    if (v < 9.95) std::snprintf(out, sizeof out, "%.1f %s", v, miles ? "mi" : "km");
    else std::snprintf(out, sizeof out, "%.0f %s", std::round(v), miles ? "mi" : "km");
    return out;
}

}  // namespace adif
