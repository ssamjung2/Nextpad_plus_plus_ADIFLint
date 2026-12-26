// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The hunt: see adif_hunt.h. Its parts: the stored ticks and Needed, a spot's zones, its mark, the ticks it answers and whether
// the hunt keeps it, the order, and the sources' spots made one list.
#include "adif_hunt.h"

#include "adif_chase.h"
#include "adif_enrich.h"
#include "adif_geo.h"
#include "adif_i18n.h"
#include "adif_palette.h"
#include "adif_parks.h"
#include "adif_worked.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <map>

namespace adif::hunt {
namespace {

std::string upper(std::string_view s) {
    std::string out(s);
    for (char &c : out) c = (char)std::toupper((unsigned char)c);
    return out;
}

struct Word {
    unsigned tick;
    const char *stored, *shown;
};
constexpr Word kWords[] = {{kDx, "DX", N_("DX")},
                           {kPota, "POTA", N_("POTA")},
                           {kWwff, "WWFF", N_("WWFF")},
                           {kGrids, "GRIDS", N_("Grids")},
                           {kCqZones, "CQZONES", N_("CQ zones")},
                           {kItuZones, "ITUZONES", N_("ITU zones")},
                           {kParkToPark, "P2P", N_("Park-to-Park")},
                           {kWatch, "WATCH", N_("Watch List")}};

// A spot's references: every one it gives, else the one shown (without Spothole's " +n").
std::vector<std::string> refsOf(const Spot &s) {
    if (!s.refs.empty()) return s.refs;
    std::string r = s.reference.substr(0, s.reference.find(' '));
    return r.empty() ? std::vector<std::string>{} : std::vector<std::string>{upper(r)};
}

bool parkSpot(const Spot &s) { return s.program == "POTA" || s.program == "WWFF"; }

// A reference you haven't worked: a POTA park not hunted (the log's index, by POTA's list), and any program's not among the
// references worked.
bool newReference(const Spot &s, const Context &c) {
    if (s.program.empty()) return false;
    for (const std::string &r : refsOf(s)) {
        std::string ref = upper(r.substr(0, r.find('@')));
        bool worked = c.refsWorked && c.refsWorked->count(ref);
        if (!worked && s.program == "POTA" && c.worked) {
            std::string listed = potaListRef(ref);
            worked = !listed.empty() && c.worked->parks.count(listed);
        }
        if (!worked) return true;
    }
    return false;
}

bool newGrid(const Spot &s, const Context &c) {
    if (s.grid.size() < 4 || !std::isalpha((unsigned char)s.grid[0]) || !std::isdigit((unsigned char)s.grid[2])) return false;
    return !c.worked || !c.worked->grids.count(upper(s.grid.substr(0, 4)));
}

// A zone outline's number ("25"); 0 for any other name.
int zoneNumber(const std::string &name) {
    if (name.empty() || name.size() > 2 || !std::all_of(name.begin(), name.end(), [](char ch) { return ch >= '0' && ch <= '9'; }))
        return 0;
    return std::stoi(name);
}

// The new zones a spot brings, of those hunted (kCqZones, kItuZones bits): a zone known for sure and not among those worked.
unsigned newZones(const Spot &s, const Context &c, unsigned hunted, Zones *out = nullptr) {
    if (!(hunted & (kCqZones | kItuZones))) return 0;
    Zones z = zonesOf(s, c.countries);
    if (out) *out = z;
    unsigned ticks = 0;
    if ((hunted & kCqZones) && z.cq && z.cqSure && (!c.worked || !c.worked->cqZones.count(z.cq))) ticks |= kCqZones;
    if ((hunted & kItuZones) && z.itu && z.ituSure && (!c.worked || !c.worked->ituZones.count(z.itu))) ticks |= kItuZones;
    return ticks;
}

// The mark, the zones as `hunted` says (Context::hunted, or the ticks in force as keeps() asks).
Mark markOf(const Spot &s, const SpotStatus &st, const Context &c, unsigned hunted) {
    Mark m;
    auto is = [&](Mark::Kind k, int rank) {
        m.kind = k, m.rank = rank;
        return m;
    };
    if (c.workedToday.count(chase::todayKey(s.activator, s.band, s.mode))) return is(Mark::Today, 4);
    if (st.need == SpotNeed::NewDxcc) return is(Mark::NewDxcc, 0);
    Zones z;
    if (unsigned zones = newZones(s, c, hunted, &z)) {
        m.zone = (zones & kCqZones) ? z.cq : z.itu;
        return is((zones & kCqZones) ? Mark::NewCqZone : Mark::NewItuZone, 0);
    }
    if (newReference(s, c)) return is(Mark::NewPark, 0);
    if (newGrid(s, c)) return is(Mark::NewGrid, 0);
    if (st.need == SpotNeed::NewBand) return is(Mark::NewBand, 1);
    if (st.need == SpotNeed::NewMode) return is(Mark::NewMode, 2);
    if (st.need == SpotNeed::Confirmed) return is(Mark::Confirmed, 3);
    if (st.need == SpotNeed::Worked) return is(Mark::Worked, 3);
    return m;
}

// The ticks a spot answers, the zones as `hunted` says.
unsigned ticksWith(const Spot &s, const SpotStatus &st, const Context &c, bool watched, unsigned hunted) {
    if (s.heardMe || s.hearer) return 0;
    unsigned out = 0;
    if (s.program.empty() && (c.home == 0 || st.dxcc == 0 || st.dxcc != c.home)) out |= kDx;
    if (s.program == "POTA") out |= kPota;
    if (s.program == "WWFF") out |= kWwff;
    if (newGrid(s, c)) out |= kGrids;
    out |= newZones(s, c, hunted);
    if (c.activating && parkSpot(s)) out |= kParkToPark;
    if (watched) out |= kWatch;
    return out;
}

}  // namespace

unsigned readTicks(std::string_view text) {
    unsigned out = 0;
    size_t i = 0;
    while (i <= text.size()) {
        size_t comma = text.find(',', i);
        std::string word = upper(text.substr(i, comma == std::string_view::npos ? std::string_view::npos : comma - i));
        word.erase(0, word.find_first_not_of(' '));
        word.erase(word.find_last_not_of(' ') + 1);
        for (const Word &w : kWords)
            if (word == w.stored) out |= w.tick;
        if (comma == std::string_view::npos) break;
        i = comma + 1;
    }
    return out;
}

std::string ticksText(unsigned ticks) {
    std::string out;
    for (const Word &w : kWords)
        if (ticks & w.tick) out += (out.empty() ? "" : ",") + std::string(w.stored);
    return out;
}

Needed readNeeded(std::string_view text) {
    std::string t = upper(text);
    return t == "FIRST" ? Needed::First : t == "ONLY" ? Needed::Only : Needed::All;
}

const char *neededText(Needed n) { return n == Needed::First ? "first" : n == Needed::Only ? "only" : "all"; }

const char *tickName(unsigned tick) {
    for (const Word &w : kWords)
        if (w.tick == tick) return w.shown;
    return "";
}

Zones zonesOf(const Spot &s, const CountryTable *countries) {
    Zones z;
    double lat = 0, lon = 0;
    std::string grid = upper(s.grid);
    bool placed = s.placeGiven && s.placeExact && std::fabs(s.lat) <= 90 && std::fabs(s.lon) <= 180 && !isPlaceholderPlace(s.lat, s.lon);
    if (placed) lat = s.lat, lon = s.lon;
    else placed = grid.size() >= 4 && !isPlaceholderGrid(grid) && gridToLatLon(grid, &lat, &lon);
    if (placed) {
        auto at = [&](Overlay o) {
            const AreaIndex &zones = areaIndex(o);
            size_t i = zones.at(lon, lat);
            return i == AreaIndex::npos ? 0 : zoneNumber(zones.area(i).name);
        };
        if ((z.cq = at(Overlay::CqZones))) z.cqSure = true;
        if ((z.itu = at(Overlay::ItuZones))) z.ituSure = true;
    }
    CountryInfo e;
    if ((!z.cq || !z.itu) && countries && countries->lookup(s.activator, &e)) {
        if (!z.cq && e.cq > 0 && e.cq <= 40) z.cq = e.cq, z.cqSure = !e.cqGuess;
        if (!z.itu && e.itu > 0 && e.itu <= 90) z.itu = e.itu, z.ituSure = !e.ituGuess;
    }
    return z;
}

Mark mark(const Spot &s, const SpotStatus &st, const Context &c) { return markOf(s, st, c, c.hunted); }

std::string markText(const Mark &m, const Spot &s) {
    switch (m.kind) {
        case Mark::NewDxcc: return i18n::tr("NEW DXCC");
        case Mark::NewCqZone: return i18n::trf("NEW CQ {zone}", {{"zone", std::to_string(m.zone)}});
        case Mark::NewItuZone: return i18n::trf("NEW ITU {zone}", {{"zone", std::to_string(m.zone)}});
        case Mark::NewPark: return parkSpot(s) ? i18n::tr("NEW park") : i18n::tr("NEW reference");
        case Mark::NewGrid: return i18n::tr("NEW grid");
        case Mark::NewBand: return i18n::tr("new band");
        case Mark::NewMode: return i18n::tr("new mode");
        case Mark::Today: return i18n::tr("today");
        case Mark::Confirmed: return i18n::tr("confirmed");
        case Mark::Worked: return i18n::tr("worked");
        default: return "";
    }
}

unsigned ticksOf(const Spot &s, const SpotStatus &st, const Context &c, bool watched) { return ticksWith(s, st, c, watched, c.hunted); }

unsigned ticksInForce(const Hunt &h, const Context &c) { return c.activating ? h.ticks : h.ticks & ~unsigned(kParkToPark); }

bool keeps(const Hunt &h, const Spot &s, const SpotStatus &st, const Context &c, bool watched) {
    unsigned ticks = ticksInForce(h, c);
    if (s.heardMe) return !ticks && h.needed != Needed::Only;
    if (ticks && !(ticksWith(s, st, c, watched, ticks) & ticks)) return false;
    return h.needed != Needed::Only || markOf(s, st, c, ticks).needed();
}

std::vector<size_t> order(const Hunt &h, const Context &c, const std::vector<Spot> &spots, const std::vector<Mark> &marks) {
    std::vector<size_t> out(spots.size());
    for (size_t i = 0; i < out.size(); ++i) out[i] = i;
    bool byRank = h.needed == Needed::First;
    bool parksFirst = !byRank && (ticksInForce(h, c) & kParkToPark);
    auto rankOf = [&](size_t i) {
        int rank = i < marks.size() ? marks[i].rank : 3;
        if (byRank) return rank;
        if (parksFirst) return parkSpot(spots[i]) && i < marks.size() && marks[i].kind == Mark::NewPark ? 0 : 1;
        return 0;
    };
    std::stable_sort(out.begin(), out.end(), [&](size_t a, size_t b) {
        int ra = rankOf(a), rb = rankOf(b);
        if (ra != rb) return ra < rb;
        return spots[a].epoch > spots[b].epoch;
    });
    return out;
}

std::vector<Spot> merged(const std::vector<Spot> &spots) {
    std::vector<Spot> out;
    std::map<std::string, size_t> at;  // station and band -> its place in out
    for (const Spot &s : spots) {
        if (s.activator.empty()) continue;
        std::string key = lookupCall(s.activator) + "|" + s.band;
        auto it = at.find(key);
        if (it == at.end()) {
            at.emplace(key, out.size());
            out.push_back(s);
            continue;
        }
        Spot &kept = out[it->second];
        bool better = kept.program.empty() != s.program.empty() ? !s.program.empty() : s.epoch > kept.epoch;
        if (better) kept = s;
    }
    return out;
}

std::vector<std::pair<std::string, size_t>> bandCounts(const std::vector<Spot> &spots) {
    std::map<std::string, size_t> n;
    for (const Spot &s : spots)
        if (!s.band.empty()) ++n[s.band];
    std::vector<std::pair<std::string, size_t>> out(n.begin(), n.end());
    std::stable_sort(out.begin(), out.end(), [](const auto &a, const auto &b) { return bandOrder(a.first) < bandOrder(b.first); });
    return out;
}

}  // namespace adif::hunt
