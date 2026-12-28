// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's filter bar, without its controls: see adif_logfilter.h.
#include "adif_logfilter.h"

#include "adif_enrich.h"
#include "adif_geo.h"
#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <map>

namespace adif::logfilter {

namespace {

std::string upper(std::string_view s) {
    std::string out(s);
    for (char &c : out) c = (char)std::toupper((unsigned char)c);
    return out;
}

std::string lower(std::string_view s) {
    std::string out(s);
    for (char &c : out) c = (char)std::tolower((unsigned char)c);
    return out;
}

bool yes(const std::string &v) { return v == "Y" || v == "y" || v == "V" || v == "v"; }

// A number written in a field ("5", "5.0", "100 W" read as 100); -1 when it doesn't start with one.
double number(const std::string &v) {
    if (v.empty()) return -1;
    char *end = nullptr;
    double d = std::strtod(v.c_str(), &end);
    return end == v.c_str() || d < 0 ? -1 : d;
}

}  // namespace

int Filter::count() const {
    int n = 0;
    n += !band.empty();
    n += modeGroup >= 0 || !mode.empty();
    n += !from.empty() || !to.empty();
    n += confirmation != Confirmation::any;
    n += !program.empty();
    n += dxcc != 0;
    n += !grid.empty();
    n += cq != 0 || itu != 0;
    n += distanceUnknown || kmFrom >= 0 || kmTo >= 0;
    n += power != Power::any;
    n += problems != Problems::any;
    n += !pick.empty();
    return n;
}

std::string wasState(const Facts &q) {
    static const std::set<std::string> fifty = {"AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL",
                                                "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT",
                                                "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI",
                                                "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY"};
    if (q.state == "DC") return "MD";
    return fifty.count(q.state) ? q.state : "";
}

std::string vuccBand(const Facts &q) {
    if (q.grid.size() < 4) return "";
    if (q.satellite) return "SAT";
    const BandDef *b = findBand(q.band);
    return b && b->lowerMHz >= 50 ? q.band : "";
}

std::vector<std::string> keysOf(std::string_view what, const Facts &q) {
    using Keys = std::vector<std::string>;
    auto one = [](const std::string &name) { return name.empty() ? Keys() : Keys{name}; };
    auto numbered = [](int n) { return n > 0 ? Keys{std::to_string(n)} : Keys(); };
    if (what == "bands") return one(q.band);
    if (what == "modes") return one(q.submode.empty() ? q.mode : q.submode);
    if (what == "entities") return numbered(q.dxcc);
    if (what == "continents") return one(q.cont);
    if (what == "states") return one(q.state);
    if (what == "cqzones") return numbered(q.cq);
    if (what == "ituzones") return numbered(q.itu);
    if (what == "grids") return one(q.grid.size() >= 4 ? q.grid.substr(0, 4) : "");
    if (what == "years") return one(q.date.size() == 8 ? q.date.substr(0, 4) : "");
    if (what == "months") return one(q.date.size() == 8 ? q.date.substr(0, 6) : "");
    if (what == "contests") return one(q.contest);
    if (what == "satellites") return one(q.sat);
    if (what == "calls") return one(q.call);
    if (what == "activations") return q.myParks;
    if (what == "hours") {
        long day = 0, epoch = 0;
        if (q.time.size() < 4 || !std::isdigit((unsigned char)q.time[0]) || !std::isdigit((unsigned char)q.time[1]) ||
            !parseAdifDate(q.date, &day) || !parseAdifDate("19700101", &epoch))
            return {};
        const int hour = (q.time[0] - '0') * 10 + (q.time[1] - '0');
        if (hour > 23) return {};
        const long weekday = (((day - epoch) % 7 + 7) % 7 + 3) % 7;  // 1970-01-01 was a Thursday
        return {std::to_string(weekday) + "-" + std::to_string(hour)};
    }
    if (what == "awards") {
        Keys lines;
        if (q.dxcc > 0) lines.push_back("dxcc");
        if (q.dxcc > 0 && !q.band.empty()) lines.push_back("dxcc." + q.band);
        const bool state = !wasState(q).empty();
        if (state) lines.push_back("was");
        if (state && !q.band.empty()) lines.push_back("was." + q.band);
        if (q.cq >= 1 && q.cq <= 40) lines.push_back("waz");
        if (const std::string band = vuccBand(q); !band.empty()) lines.push_back("vucc." + lower(band));
        if (!q.parks.empty()) lines.push_back("pota");
        return lines;
    }
    if (what == "confirmed") {
        Keys by;
        if (q.byLotw) by.push_back("lotw");
        if (q.byEqsl) by.push_back("eqsl");
        if (q.byCard) by.push_back("card");
        if (q.byQrz) by.push_back("qrz");
        return by;
    }
    return {};
}

bool matches(const Filter &f, const Facts &q) {
    if (!f.pick.empty()) {
        const std::vector<std::string> under = keysOf(f.pickWhat, q);
        if (std::find(under.begin(), under.end(), f.pick) == under.end()) return false;
    }
    if (!f.band.empty() && lower(f.band) != q.band) return false;
    if (f.modeGroup >= 0 && q.modeGroup != f.modeGroup) return false;
    if (!f.mode.empty() && upper(f.mode) != q.mode && upper(f.mode) != q.submode) return false;
    if (!f.from.empty() && (q.date.empty() || q.date < f.from)) return false;
    if (!f.to.empty() && (q.date.empty() || q.date > f.to)) return false;
    const bool confirmed = q.byLotw || q.byEqsl || q.byCard;
    switch (f.confirmation) {
        case Confirmation::any: break;
        case Confirmation::confirmed: if (!confirmed) return false; break;
        case Confirmation::notConfirmed: if (confirmed) return false; break;
        case Confirmation::lotw: if (!q.byLotw) return false; break;
        case Confirmation::eqsl: if (!q.byEqsl) return false; break;
        case Confirmation::card: if (!q.byCard) return false; break;
        case Confirmation::notUploaded: if (q.uploaded) return false; break;
    }
    if (!f.program.empty() && !q.programs.count(upper(f.program))) return false;
    if (f.dxcc && q.dxcc != f.dxcc) return false;
    if (!f.grid.empty() && q.grid.compare(0, f.grid.size(), upper(f.grid)) != 0) return false;
    if (f.cq && q.cq != f.cq) return false;
    if (f.itu && q.itu != f.itu) return false;
    if (f.distanceUnknown && q.km >= 0) return false;
    if ((f.kmFrom >= 0 || f.kmTo >= 0) && (q.km < 0 || (f.kmFrom >= 0 && q.km < f.kmFrom) || (f.kmTo >= 0 && q.km > f.kmTo)))
        return false;
    switch (f.power) {
        case Power::any: break;
        case Power::qrp: if (q.watts < 0 || q.watts > 5) return false; break;
        case Power::upTo100: if (q.watts < 0 || q.watts > 100) return false; break;
        case Power::over100: if (q.watts <= 100) return false; break;
        case Power::notRecorded: if (q.watts >= 0) return false; break;
    }
    if (f.problems == Problems::checkLog && !q.problem) return false;
    if (f.problems == Problems::incomplete && !q.incomplete) return false;
    return true;
}

std::vector<Facts> facts(std::string_view text, const LintResult &lint, const MapContext &context, std::string_view homeGrid) {
    std::vector<Facts> out;
    const std::vector<Record> recs = records(text, lint.model);
    MapData map = mapData(text, lint.model, MapFilter{}, context);
    std::map<int, const MapQso *> byGroup;
    for (const MapQso &q : map.qsos) byGroup[q.group] = &q;
    const std::set<int> problems = problemGroups(lint);
    double homeLat = 0, homeLon = 0;
    const bool home = !homeGrid.empty() && gridToLatLon(homeGrid, &homeLat, &homeLon);
    out.reserve(recs.size());
    for (const Record &r : recs) {
        Facts f;
        f.group = r.group;
        f.band = lower(r.get("BAND"));
        f.mode = upper(r.get("MODE"));
        f.submode = upper(r.get("SUBMODE"));
        f.modeGroup = modeGroup(f.mode);
        f.date = r.get("QSO_DATE");
        f.byLotw = yes(r.get("LOTW_QSL_RCVD"));
        f.byEqsl = yes(r.get("EQSL_QSL_RCVD"));
        f.byCard = yes(r.get("QSL_RCVD"));
        for (const char *sent : {"LOTW_QSL_SENT", "EQSL_QSL_SENT", "CLUBLOG_QSO_UPLOAD_STATUS", "QRZCOM_QSO_UPLOAD_STATUS",
                                 "HRDLOG_QSO_UPLOAD_STATUS"})
            f.uploaded |= upper(r.get(sent)) == "Y";
        if (!theirParks(r).empty()) f.programs.insert("POTA");
        if (!programRefs(r, Program::SOTA, false).empty()) f.programs.insert("SOTA");
        if (!programRefs(r, Program::WWFF, false).empty()) f.programs.insert("WWFF");
        f.grid = upper(r.get("GRIDSQUARE"));
        f.watts = number(r.get("TX_PWR"));
        f.problem = problems.count(r.group) > 0;
        f.incomplete = r.get("NAME").empty() || r.get("QTH").empty() || r.get("GRIDSQUARE").empty();
        f.km = number(r.get("DISTANCE"));
        f.call = upper(r.get("CALL"));
        f.eqslAg = upper(r.get("EQSL_AG")) == "Y";
        f.satellite = upper(r.get("PROP_MODE")) == "SAT";
        f.time = r.get("TIME_ON");
        f.contest = upper(r.get("CONTEST_ID"));
        f.sat = upper(r.get("SAT_NAME"));
        f.byQrz = upper(r.get("APP_QRZLOG_STATUS")) == "C";
        if (auto it = byGroup.find(r.group); it != byGroup.end()) {
            const MapQso &q = *it->second;
            if (!q.iota.empty()) f.programs.insert("IOTA");
            f.dxcc = q.areas.dxcc;
            f.cq = q.areas.cq;
            f.itu = q.areas.itu;
            f.state = q.areas.state;
            f.parks = q.potaHunted;
            f.myParks = q.potaActivated;
            f.cont = q.areas.cont;
            f.placed = q.areas.placed, f.lat = q.areas.lat, f.lon = q.areas.lon;
            if (f.km < 0) {
                // Where it was: its exact place, else its grid square's centre (a country's middle is too far out to say).
                double lat = q.lat, lon = q.lon, myLat = 0, myLon = 0;
                bool there = q.located || (f.grid.size() >= 4 && gridToLatLon(f.grid, &lat, &lon));
                bool here = q.myGrid.size() >= 4 && gridToLatLon(q.myGrid, &myLat, &myLon);
                if (!here && home) myLat = homeLat, myLon = homeLon, here = true;  // MY_GRIDSQUARE, else the station's
                if (there && here) f.km = greatCircleKm(myLat, myLon, lat, lon);
            }
        }
        out.push_back(std::move(f));
    }
    return out;
}

}  // namespace adif::logfilter
