// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The hunt: see adif_hunt.h. Its parts: the stored ticks and Needed, a spot's mark, the ticks it answers and whether the hunt
// keeps it, the order, and the sources' spots made one list.
#include "adif_hunt.h"

#include "adif_chase.h"
#include "adif_enrich.h"
#include "adif_i18n.h"
#include "adif_palette.h"
#include "adif_parks.h"

#include <algorithm>
#include <cctype>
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

Mark mark(const Spot &s, const SpotStatus &st, const Context &c) {
    Mark m;
    auto is = [&](Mark::Kind k, int rank) {
        m.kind = k, m.rank = rank;
        return m;
    };
    if (c.workedToday.count(chase::todayKey(s.activator, s.band, s.mode))) return is(Mark::Today, 4);
    if (st.need == SpotNeed::NewDxcc) return is(Mark::NewDxcc, 0);
    if (newReference(s, c)) return is(Mark::NewPark, 0);
    if (newGrid(s, c)) return is(Mark::NewGrid, 0);
    if (st.need == SpotNeed::NewBand) return is(Mark::NewBand, 1);
    if (st.need == SpotNeed::NewMode) return is(Mark::NewMode, 2);
    if (st.need == SpotNeed::Confirmed) return is(Mark::Confirmed, 3);
    if (st.need == SpotNeed::Worked) return is(Mark::Worked, 3);
    return m;
}

std::string markText(const Mark &m, const Spot &s) {
    switch (m.kind) {
        case Mark::NewDxcc: return i18n::tr("NEW DXCC");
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

unsigned ticksOf(const Spot &s, const SpotStatus &st, const Context &c, bool watched) {
    if (s.heardMe || s.hearer) return 0;
    unsigned out = 0;
    if (s.program.empty() && (c.home == 0 || st.dxcc == 0 || st.dxcc != c.home)) out |= kDx;
    if (s.program == "POTA") out |= kPota;
    if (s.program == "WWFF") out |= kWwff;
    if (newGrid(s, c)) out |= kGrids;
    if (c.activating && parkSpot(s)) out |= kParkToPark;
    if (watched) out |= kWatch;
    return out;
}

unsigned ticksInForce(const Hunt &h, const Context &c) { return c.activating ? h.ticks : h.ticks & ~unsigned(kParkToPark); }

bool keeps(const Hunt &h, const Spot &s, const SpotStatus &st, const Context &c, bool watched) {
    unsigned ticks = ticksInForce(h, c);
    if (s.heardMe) return !ticks && h.needed != Needed::Only;
    if (ticks && !(ticksOf(s, st, c, watched) & ticks)) return false;
    return h.needed != Needed::Only || mark(s, st, c).needed();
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
