// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's Summary and Awards counts (adif_logcounts.h): the QSOs counted by band, mode, year and entity, and the units worked
// and confirmed for DXCC, WAS, WAZ, VUCC and POTA, each award taking the confirmations its rules accept.
#include "adif_logcounts.h"

#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>
#include <map>
#include <set>

namespace adif::logcounts {

const Accepts kDxcc{true, false, true, false};
const Accepts kWas{true, false, true, false};
const Accepts kWaz{true, false, true, true};
const Accepts kVucc{true, false, true, false};

namespace {

bool counts(const std::vector<bool> &counted, size_t i) { return counted.empty() || (i < counted.size() && counted[i]); }

bool accepted(const Accepts &a, const logfilter::Facts &q) {
    return (a.lotw && q.byLotw) || (a.card && q.byCard) || (a.eqsl && q.byEqsl) || (a.eqslAg && q.byEqsl && q.eqslAg);
}

// Most first, then by key.
std::vector<Count> mostFirst(const std::map<std::string, size_t> &by) {
    std::vector<Count> out;
    for (const auto &[key, n] : by) out.push_back({key, n});
    std::stable_sort(out.begin(), out.end(), [](const Count &a, const Count &b) { return a.qsos > b.qsos; });
    return out;
}

// A unit worked, and confirmed when one of its QSOs is as the award accepts.
template <typename Key>
Tally tally(const std::map<Key, bool> &units, size_t of) {
    Tally t;
    t.of = of;
    t.worked = units.size();
    for (const auto &[key, confirmed] : units) t.confirmed += confirmed;
    return t;
}

const std::set<std::string> &fiftyStates() {
    static const std::set<std::string> states = {"AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL",
                                                 "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT",
                                                 "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI",
                                                 "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY"};
    return states;
}

// VUCC's bands: 50 MHz and up.
bool vuccBand(const std::string &band) {
    const BandDef *b = findBand(band);
    return b && b->lowerMHz >= 50;
}

}  // namespace

Summary summarize(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted) {
    Summary s;
    std::map<std::string, size_t> bands, modes, years, entities;
    for (size_t i = 0; i < qsos.size(); ++i) {
        if (!counts(counted, i)) continue;
        const logfilter::Facts &q = qsos[i];
        ++s.qsos;
        s.confirmed += q.confirmed();
        s.lotw += q.byLotw, s.eqsl += q.byEqsl, s.card += q.byCard;
        if (!q.band.empty()) ++bands[q.band];
        if (!q.mode.empty()) ++modes[q.submode.empty() ? q.mode : q.submode];
        if (q.date.size() >= 4) ++years[q.date.substr(0, 4)];
        if (q.dxcc > 0) ++entities[std::to_string(q.dxcc)];
    }
    for (const auto &[band, n] : bands) s.bands.push_back({band, n});
    std::sort(s.bands.begin(), s.bands.end(), [](const Count &a, const Count &b) { return compareFieldValues("BAND", a.key, b.key) < 0; });
    s.modes = mostFirst(modes);
    for (auto it = years.rbegin(); it != years.rend(); ++it) s.years.push_back({it->first, it->second});
    s.entities = mostFirst(entities);
    return s;
}

std::vector<Count> countBy(std::string_view what, const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted) {
    std::map<std::string, size_t> by;
    for (size_t i = 0; i < qsos.size(); ++i)
        if (counts(counted, i))
            for (const std::string &under : logfilter::keysOf(what, qsos[i])) ++by[under];
    std::vector<Count> out;
    for (const auto &[name, n] : by) out.push_back({name, n});
    if (what == "bands")
        std::sort(out.begin(), out.end(), [](const Count &a, const Count &b) { return compareFieldValues("BAND", a.key, b.key) < 0; });
    if (what == "cqzones" || what == "ituzones")
        std::sort(out.begin(), out.end(), [](const Count &a, const Count &b) { return std::stoi(a.key) < std::stoi(b.key); });
    return out;
}

std::vector<NewOnes> newOnes(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted) {
    static const char *const kWhat[] = {"entities", "states", "grids"};
    std::map<std::string, std::string> first[3];  // each entity's, state's and square's first year
    std::map<std::string, NewOnes> years;
    for (size_t i = 0; i < qsos.size(); ++i) {
        if (!counts(counted, i)) continue;
        for (const std::string &year : logfilter::keysOf("years", qsos[i])) {
            years[year].year = year;
            for (int w = 0; w < 3; ++w)
                for (const std::string &name : logfilter::keysOf(kWhat[w], qsos[i])) {
                    auto [it, added] = first[w].emplace(name, year);
                    if (!added && year < it->second) it->second = year;
                }
        }
    }
    for (const auto &[name, year] : first[0]) ++years[year].entities;
    for (const auto &[name, year] : first[1]) ++years[year].states;
    for (const auto &[name, year] : first[2]) ++years[year].grids;
    std::vector<NewOnes> out;
    for (const auto &[year, n] : years) out.push_back(n);
    return out;
}

Distances distances(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted) {
    Distances d;
    double sum = 0;
    size_t known = 0;
    for (size_t i = 0; i < qsos.size(); ++i) {
        if (!counts(counted, i)) continue;
        const logfilter::Facts &q = qsos[i];
        if (q.km < 0) {
            ++d.unknown;
            continue;
        }
        sum += q.km, ++known;
        if (q.km > d.longest) d.longest = q.km, d.call = q.call;
    }
    if (known) d.average = sum / (double)known;
    return d;
}

Awards awards(const std::vector<logfilter::Facts> &qsos, const std::vector<bool> &counted) {
    std::map<int, bool> dxcc, waz;
    std::map<std::string, bool> was, pota;
    std::map<std::string, std::map<std::string, bool>> vucc;  // band, square
    for (size_t i = 0; i < qsos.size(); ++i) {
        if (!counts(counted, i)) continue;
        const logfilter::Facts &q = qsos[i];
        if (q.dxcc > 0) dxcc[q.dxcc] |= accepted(kDxcc, q);
        const std::string state = q.state == "DC" ? "MD" : q.state;  // WAS: DC counts for Maryland
        if (fiftyStates().count(state)) was[state] |= accepted(kWas, q);
        if (q.cq >= 1 && q.cq <= 40) waz[q.cq] |= accepted(kWaz, q);
        for (const std::string &park : q.parks) pota[park] |= false;
        if (q.grid.size() >= 4 && (q.satellite || vuccBand(q.band)))
            vucc[q.satellite ? "SAT" : q.band][q.grid.substr(0, 4)] |= accepted(kVucc, q);
    }
    Awards a;
    a.dxcc = tally(dxcc, 0);
    a.was = tally(was, 50);
    a.waz = tally(waz, 40);
    a.pota = tally(pota, 0);
    for (const auto &[band, squares] : vucc) a.vucc.push_back({band, tally(squares, 0)});
    std::sort(a.vucc.begin(), a.vucc.end(), [](const auto &x, const auto &y) {  // the bands, then satellites
        if ((x.first == "SAT") != (y.first == "SAT")) return y.first == "SAT";
        return compareFieldValues("BAND", x.first, y.first) < 0;
    });
    return a;
}

}  // namespace adif::logcounts
