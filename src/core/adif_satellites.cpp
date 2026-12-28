// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The amateur satellites (adif_satellites.h): OMM rows read, SGP4 set up and run through Vallado's code (only sgp4init and sgp4:
// twoline2rv, which prompts on the console, is never called), the Earth-fixed and topocentric frames after Kelso, the passes found
// by stepping and refining, SatNOGS's transmitters read.
#include "adif_satellites.h"

#include "adif_json.h"

#include "SGP4.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <map>

namespace adif::sat {

namespace {

constexpr double kPi = 3.14159265358979323846, kDeg = kPi / 180.0, kTwoPi = 2 * kPi;
constexpr double kA = 6378.135, kF = 1.0 / 298.26;       // WGS-72's equatorial radius (km) and flattening: SGP4's Earth
constexpr double kE2 = kF * (2 - kF);                     // its eccentricity squared
constexpr double kOmega = 7.29211510e-5;                  // the Earth's rotation, rad/s (Kelso Part II)
constexpr double kMeanRadius = 6371.0;                    // a sphere's, for the footprint
constexpr double kMinutesPerRadian = 1440.0 / kTwoPi;     // SGP4's xpdotp: revolutions a day to radians a minute
constexpr double kJd1950 = 2433281.5;                     // SGP4's epoch counts days from 0 January 1950

// The fields of one CSV line, quoted fields as RFC 4180 has them.
std::vector<std::string> csvFields(std::string_view line) {
    std::vector<std::string> out(1);
    bool quoted = false;
    for (size_t i = 0; i < line.size(); ++i) {
        const char c = line[i];
        if (quoted) {
            if (c == '"' && i + 1 < line.size() && line[i + 1] == '"') out.back() += '"', ++i;
            else if (c == '"') quoted = false;
            else out.back() += c;
        } else if (c == '"') {
            quoted = true;
        } else if (c == ',') {
            out.emplace_back();
        } else if (c != '\r') {
            out.back() += c;
        }
    }
    return out;
}

bool number(const std::string &text, double *out) {
    if (text.empty()) return false;
    char *end = nullptr;
    *out = std::strtod(text.c_str(), &end);
    return end && *end == '\0' && std::isfinite(*out);
}

// A designator: letters, a hyphen or not, digits, then letters and digits ("AO-7", "RS22", "RS92S7", "FOX-1B", "CAS-9").
bool designator(std::string_view s) {
    size_t i = 0, letters = 0;
    while (i < s.size() && std::isupper((unsigned char)s[i])) ++i, ++letters;
    if (letters == 0 || letters > 4) return false;
    if (i < s.size() && s[i] == '-') ++i;
    if (i >= s.size() || !std::isdigit((unsigned char)s[i])) return false;
    for (; i < s.size(); ++i)
        if (!std::isalnum((unsigned char)s[i])) return false;
    return true;
}

std::string trimmed(std::string_view s) {
    while (!s.empty() && std::isspace((unsigned char)s.front())) s.remove_prefix(1);
    while (!s.empty() && std::isspace((unsigned char)s.back())) s.remove_suffix(1);
    return std::string(s);
}

double dot3(const double a[3], const double b[3]) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }

}  // namespace

// MARK: - Elements

std::vector<Elements> parseOmmCsv(std::string_view csv, std::vector<std::string> *problems) {
    std::vector<Elements> out;
    std::map<std::string, size_t> column;
    size_t lineNo = 0;
    while (!csv.empty()) {
        const size_t end = csv.find('\n');
        std::string_view line = csv.substr(0, end);
        csv.remove_prefix(end == std::string_view::npos ? csv.size() : end + 1);
        ++lineNo;
        if (trimmed(line).empty()) continue;
        std::vector<std::string> f = csvFields(line);
        if (column.empty()) {
            for (size_t i = 0; i < f.size(); ++i) column[trimmed(f[i])] = i;
            if (!column.count("NORAD_CAT_ID") || !column.count("EPOCH") || !column.count("MEAN_MOTION")) {
                if (problems) problems->push_back("not CelesTrak's OMM CSV: no NORAD_CAT_ID, EPOCH or MEAN_MOTION in its first line");
                return out;
            }
            continue;
        }
        auto field = [&](const char *name) -> std::string {
            auto it = column.find(name);
            return it == column.end() || it->second >= f.size() ? std::string() : trimmed(f[it->second]);
        };
        Elements e;
        e.name = field("OBJECT_NAME");
        e.objectId = field("OBJECT_ID");
        double catalog = 0, type = 0;
        bool ok = number(field("NORAD_CAT_ID"), &catalog) && catalog >= 1 && parseIsoTime(field("EPOCH"), &e.epochJd) &&
                  number(field("MEAN_MOTION"), &e.meanMotion) && e.meanMotion > 0 && number(field("ECCENTRICITY"), &e.eccentricity) &&
                  e.eccentricity >= 0 && e.eccentricity < 1 && number(field("INCLINATION"), &e.inclination) &&
                  number(field("RA_OF_ASC_NODE"), &e.raan) && number(field("ARG_OF_PERICENTER"), &e.argPerigee) &&
                  number(field("MEAN_ANOMALY"), &e.meanAnomaly);
        if (ok) {
            e.catalog = (long long)catalog;
            if (!number(field("BSTAR"), &e.bstar)) e.bstar = 0;
            if (!number(field("MEAN_MOTION_DOT"), &e.meanMotionDot)) e.meanMotionDot = 0;
            if (!number(field("MEAN_MOTION_DDOT"), &e.meanMotionDdot)) e.meanMotionDdot = 0;
            e.ephemerisType = number(field("EPHEMERIS_TYPE"), &type) ? (int)type : 0;
            out.push_back(std::move(e));
        } else if (problems) {
            problems->push_back("line " + std::to_string(lineNo) + " (" + field("OBJECT_NAME") + "): its elements can't be read");
        }
    }
    return out;
}

std::map<long long, CatalogEntry> parseCatalog(std::string_view csv) {
    std::map<long long, CatalogEntry> out;
    size_t catalogAt = 0, dateAt = 0, statusAt = 0;
    bool header = false;
    while (!csv.empty()) {
        const size_t end = csv.find('\n');
        const std::vector<std::string> f = csvFields(csv.substr(0, end));
        csv.remove_prefix(end == std::string_view::npos ? csv.size() : end + 1);
        if (!header) {
            auto at = [&](const char *name) { return (size_t)(std::find(f.begin(), f.end(), name) - f.begin()); };
            catalogAt = at("NORAD_CAT_ID"), dateAt = at("LAUNCH_DATE"), statusAt = at("OPS_STATUS_CODE"), header = true;
            if (std::max({catalogAt, dateAt, statusAt}) >= f.size()) return out;
            continue;
        }
        double catalog = 0, jd = 0;
        if (f.size() <= std::max({catalogAt, dateAt, statusAt}) || !number(f[catalogAt], &catalog) || !(catalog >= 1 && catalog < 1e9)) continue;
        CatalogEntry one;
        const std::string date = trimmed(f[dateAt]), status = trimmed(f[statusAt]);
        if (date.size() == 10 && parseIsoTime(date + "T00:00:00", &jd)) one.launched = date;
        if (status.size() == 1) one.status = status[0];
        out[(long long)catalog] = one;
    }
    return out;
}

State stateOf(char catalogStatus, bool known, bool transmits, const std::vector<Heard> &reports) {
    if (catalogStatus == 'D') return State::Inactive;
    int heard = 0, telemetry = 0, notHeard = 0;
    size_t works = 0;
    for (const Heard &r : reports) {
        heard += r.heard, telemetry += r.telemetry, notHeard += r.notHeard;
        works += r.heard > 0 && r.heard >= r.notHeard;
    }
    if (heard) return works == reports.size() ? State::Active : State::Partial;
    if (telemetry) return State::Telemetry;
    if (catalogStatus == '-' || (known && !transmits)) return State::Inactive;
    if (notHeard >= 2) return State::NotHeard;
    if (!known) return State::Unknown;
    return catalogStatus == 'P' ? State::Partial : State::Active;
}

std::vector<Heard> parseAmsat(std::string_view summaryJson, std::string_view catalogJson) {
    std::vector<Heard> out;
    auto rows = [](std::string_view text, json::Value *root) -> const json::Value * {
        std::string why;
        if (!json::parse(text, root, &why, 200'000) || !root->isObject()) return nullptr;
        const json::Value *data = root->get("data");
        return data && data->isArray() ? data : nullptr;
    };
    json::Value summary, catalog;
    const json::Value *reports = rows(summaryJson, &summary), *satellites = rows(catalogJson, &catalog);
    if (!reports) return out;
    std::map<std::string, long long> numbers;
    if (satellites)
        for (const json::Value &o : satellites->items) {
            const json::Value *n = o.isObject() ? o.get("norad_cat_id") : nullptr;
            if (n && n->isNumber() && n->number >= 1 && n->number < 1e9) numbers[o.str("name")] = (long long)n->number;
        }
    std::map<std::string, size_t> at;
    for (const json::Value &o : reports->items) {
        const json::Value *n = o.isObject() ? o.get("report_count") : nullptr;
        const std::string key = o.isObject() ? o.str("name") : "";
        if (key.empty() || !n || !n->isNumber() || !(n->number >= 1 && n->number < 1e6)) continue;
        const auto [row, fresh] = at.emplace(key, out.size());
        if (fresh) {  // "AO-7_[V/a]": the satellite, then its mode
            Heard one;
            const size_t open = key.find("_["), close = key.rfind(']');
            one.name = key.substr(0, open);
            if (open != std::string::npos && close != std::string::npos && close > open) one.mode = key.substr(open + 2, close - open - 2);
            std::replace(one.name.begin(), one.name.end(), '_', ' '), std::replace(one.mode.begin(), one.mode.end(), '_', ' ');
            if (auto number = numbers.find(key); number != numbers.end()) one.catalog = number->second;
            out.push_back(std::move(one));
        }
        Heard &one = out[row->second];
        const std::string report = o.str("report"), when = o.str("latest_observation_time");
        const int count = (int)n->number;
        double jd = 0;
        if (report == "Not Heard") one.notHeard += count;
        else if (report == "Heard" || report == "Crew Active") one.heard += count;
        else if (report == "Telemetry Only") one.telemetry += count;
        else continue;
        if (report != "Not Heard" && when.size() == 20 && parseIsoTime(when, &jd)) one.last = std::max(one.last, when);
    }
    return out;
}

std::string launchYear(std::string_view objectId) {
    if (objectId.size() < 9 || objectId[4] != '-') return "";
    for (size_t i : {0, 1, 2, 3, 5, 6, 7})
        if (!std::isdigit((unsigned char)objectId[i])) return "";
    return std::string(objectId.substr(0, 4));
}

bool releasedFromIss(std::string_view objectId) {
    // 1998-067A is the station (Zarya); B on are what came off it, one or two letters each.
    return objectId.size() > 8 && objectId.substr(0, 8) == "1998-067" && objectId.substr(8) != "A";
}

std::string nameKey(std::string_view name) {
    std::string out;
    for (const char c : name)
        if (std::isalnum((unsigned char)c)) out += (char)std::toupper((unsigned char)c);
    return out == "ARISS" ? "ISS" : out;
}

unsigned kindOf(const Transmitter &t) {
    if (t.uplinkLow <= 0) return 0;
    const std::string mode = nameKey(t.mode);
    if (t.type == "Transponder" && t.downlinkLow > 0 && t.downlinkHigh > t.downlinkLow) return kLinear;
    if (mode == "FM" || mode == "FMN") return kFm;
    const bool voiceOrMorse = mode.empty() || mode == "USB" || mode == "LSB" || mode == "SSB" || mode == "AM" || mode == "CW";
    if (voiceOrMorse) return 0;
    const bool channel = t.uplinkLow == 145825000 && mode.rfind("AFSK", 0) == 0;
    return channel || nameKey(t.description).find("APRS") != std::string::npos ? kAprs : kDigital;
}

unsigned kindsOf(const std::vector<Transmitter> &transmitters) {
    unsigned kinds = 0;
    for (const Transmitter &t : transmitters) kinds |= kindOf(t);
    return kinds;
}

const Transmitter *mainTransmitter(const std::vector<Transmitter> &transmitters) {
    for (const unsigned kind : {(unsigned)kLinear, (unsigned)kFm, (unsigned)kAprs, (unsigned)kDigital})
        for (const Transmitter &t : transmitters)
            if (kindOf(t) == kind) return &t;
    for (const Transmitter &t : transmitters)
        if (t.downlinkLow > 0) return &t;
    return nullptr;
}

std::string mhzText(long long lowHz, long long highHz) {
    if (lowHz <= 0) return "";
    auto one = [](long long hz) {
        char text[32];
        std::snprintf(text, sizeof text, hz % 1000 ? "%.4f" : "%.3f", (double)hz / 1e6);
        return std::string(text);
    };
    return highHz > lowHz ? one(lowHz) + "\u2013" + one(highHz) : one(lowHz);
}

std::string shortName(std::string_view celestrak) {
    const std::string name = trimmed(celestrak);
    if (name == "ES'HAIL 2") return "QO-100";  // the geostationary transponder it carries
    if (name.rfind("RS-44 &", 0) == 0) return "RS-44";  // RS-44 rides on the Breeze-KM upper stage CelesTrak names with it
    const size_t open = name.rfind('('), close = name.rfind(')');
    if (open != std::string::npos && close == name.size() - 1 && close > open) {
        const std::string inside = trimmed(std::string_view(name).substr(open + 1, close - open - 1));
        const std::string before = trimmed(std::string_view(name).substr(0, open));
        if (designator(inside)) return inside;
        if (!before.empty()) return before;
    }
    return name;
}

// MARK: - Time

double julianDate(int year, int month, int day, int hour, int minute, double second) {
    double jd = 0, fraction = 0;
    SGP4Funcs::jday_SGP4(year, month, day, hour, minute, second, jd, fraction);
    return jd + fraction;
}

bool parseIsoTime(std::string_view iso, double *jd) {
    int y = 0, mo = 0, d = 0, h = 0, mi = 0;
    double s = 0;
    std::string text = trimmed(iso);
    if (!text.empty() && (text.back() == 'Z' || text.back() == 'z')) text.pop_back();
    if (text.size() < 19 || text[4] != '-' || text[7] != '-' || (text[10] != 'T' && text[10] != ' ') || text[13] != ':' ||
        text[16] != ':')
        return false;
    auto digits = [&](size_t from, size_t n, int *out) {
        *out = 0;
        for (size_t i = from; i < from + n; ++i) {
            if (!std::isdigit((unsigned char)text[i])) return false;
            *out = *out * 10 + (text[i] - '0');
        }
        return true;
    };
    if (!digits(0, 4, &y) || !digits(5, 2, &mo) || !digits(8, 2, &d) || !digits(11, 2, &h) || !digits(14, 2, &mi)) return false;
    if (!number(text.substr(17), &s)) return false;
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s < 0 || s >= 61) return false;
    *jd = julianDate(y, mo, d, h, mi, s);
    return true;
}

double gmst(double jd) { return SGP4Funcs::gstime_SGP4(jd); }

// MARK: - The orbit

struct Orbit::State {
    elsetrec rec{};
    double epochJd = 0, meanMotion = 0;
    bool ok = false;
};

Orbit::Orbit(const Elements &e) : state_(std::make_unique<State>()) {
    State &s = *state_;
    s.epochJd = e.epochJd;
    s.meanMotion = e.meanMotion;
    if (e.ephemerisType != 0) return;  // SGP4's elements only
    char satn[6] = "00000";  // a label SGP4 keeps; the catalog number may not fit its five places
    const std::string digits = std::to_string(e.catalog % 100000);
    std::copy(digits.begin(), digits.end(), satn + 5 - digits.size());
    s.ok = SGP4Funcs::sgp4init(wgs72, 'i', satn, e.epochJd - kJd1950, e.bstar, e.meanMotionDot / (kMinutesPerRadian * 1440.0),
                               e.meanMotionDdot / (kMinutesPerRadian * 1440.0 * 1440.0), e.eccentricity, e.argPerigee * kDeg,
                               e.inclination * kDeg, e.meanAnomaly * kDeg, e.meanMotion / kMinutesPerRadian, e.raan * kDeg, s.rec) &&
           s.rec.error == 0;
}

Orbit::~Orbit() = default;
Orbit::Orbit(const Orbit &other) : state_(std::make_unique<State>(*other.state_)) {}
Orbit &Orbit::operator=(const Orbit &other) {
    if (this != &other) *state_ = *other.state_;
    return *this;
}

bool Orbit::ok() const { return state_->ok; }

double Orbit::periodMinutes() const { return state_->meanMotion > 0 ? 1440.0 / state_->meanMotion : 0; }

bool Orbit::teme(double jd, double r[3], double v[3]) const {
    if (!state_->ok) return false;
    elsetrec rec = state_->rec;  // sgp4 writes into it: a copy keeps this one as set up
    return SGP4Funcs::sgp4(rec, (jd - state_->epochJd) * 1440.0, r, v) && rec.error == 0;
}

bool Orbit::where(double jd, Geo *out) const {
    double r[3], v[3];
    if (!teme(jd, r, v)) return false;
    *out = subPoint(r, jd);
    return true;
}

bool Orbit::look(double jd, const Geo &station, Look *out) const {
    double r[3], v[3];
    if (!teme(jd, r, v)) return false;
    *out = lookFrom(station, r, v, jd);
    return true;
}

// MARK: - Frames

void earthFixed(const double r[3], double jd, double out[3]) {
    const double t = gmst(jd), x = r[0], y = r[1], z = r[2];
    out[0] = std::cos(t) * x + std::sin(t) * y;
    out[1] = -std::sin(t) * x + std::cos(t) * y;
    out[2] = z;
}

Geo subPoint(const double r[3], double jd) {
    Geo g;
    const double R = std::hypot(r[0], r[1]);
    double lon = std::atan2(r[1], r[0]) - gmst(jd);
    lon = std::remainder(lon, kTwoPi);  // -π to π
    double phi = std::atan2(r[2], R), c = 1;
    for (int i = 0; i < 20; ++i) {  // Kelso Part III: three steps reach a millionth of a degree
        const double s = std::sin(phi);
        c = 1 / std::sqrt(1 - kE2 * s * s);
        const double next = std::atan2(r[2] + kA * c * kE2 * s, R);
        const bool done = std::fabs(next - phi) < 1e-12;
        phi = next;
        if (done) break;
    }
    g.lat = phi / kDeg;
    g.lon = lon / kDeg;
    const double cosPhi = std::cos(phi);
    g.heightKm = std::fabs(cosPhi) > 1e-6 ? R / cosPhi - kA * c : std::fabs(r[2]) - kA * (1 - kF);
    return g;
}

void stationTeme(const Geo &station, double jd, double out[3]) {
    const double phi = station.lat * kDeg, theta = gmst(jd) + station.lon * kDeg;
    const double s = std::sin(phi);
    const double c = 1 / std::sqrt(1 + kF * (kF - 2) * s * s), sq = (1 - kF) * (1 - kF) * c;  // Kelso Part III's C and S
    out[0] = (kA * c + station.heightKm) * std::cos(phi) * std::cos(theta);
    out[1] = (kA * c + station.heightKm) * std::cos(phi) * std::sin(theta);
    out[2] = (kA * sq + station.heightKm) * s;
}

Look lookFrom(const Geo &station, const double r[3], const double v[3], double jd) {
    double o[3];
    stationTeme(station, jd, o);
    const double range[3] = {r[0] - o[0], r[1] - o[1], r[2] - o[2]};
    const double moving[3] = {v[0] + kOmega * o[1], v[1] - kOmega * o[0], v[2]};  // the satellite's velocity less the station's
    const double phi = station.lat * kDeg, theta = gmst(jd) + station.lon * kDeg;
    const double sp = std::sin(phi), cp = std::cos(phi), st = std::sin(theta), ct = std::cos(theta);
    const double south = sp * ct * range[0] + sp * st * range[1] - cp * range[2];  // the topocentric-horizon frame (Kelso Part II)
    const double east = -st * range[0] + ct * range[1];
    const double up = cp * ct * range[0] + cp * st * range[1] + sp * range[2];
    Look l;
    l.rangeKm = std::sqrt(south * south + east * east + up * up);
    if (l.rangeKm <= 0) return l;
    l.elevation = std::asin(std::clamp(up / l.rangeKm, -1.0, 1.0)) / kDeg;
    l.azimuth = std::atan2(east, -south) / kDeg;  // clockwise from north
    if (l.azimuth < 0) l.azimuth += 360;
    l.rangeRateKmS = dot3(range, moving) / l.rangeKm;
    return l;
}

double footprintKm(double heightKm, double minElevation) {
    if (heightKm <= 0) return 0;
    const double e = minElevation * kDeg;
    const double angle = std::acos(std::clamp(kMeanRadius * std::cos(e) / (kMeanRadius + heightKm), -1.0, 1.0)) - e;
    return angle > 0 ? kMeanRadius * angle : 0;
}

// MARK: - Passes

std::vector<Pass> passes(const Orbit &orbit, const Geo &station, double fromJd, double hours, size_t most, double minElevation) {
    std::vector<Pass> out;
    if (!orbit.ok() || most == 0) return out;
    constexpr double kSecond = 1.0 / 86400.0;
    auto elevation = [&](double jd, double *az = nullptr) {
        Look l;
        if (!orbit.look(jd, station, &l)) return -90.0;
        if (az) *az = l.azimuth;
        return l.elevation;
    };
    // A crossing of the horizon between `a` (below when `rising`) and `b`, to a second.
    auto crossing = [&](double a, double b, bool rising) {
        while (b - a > kSecond) {
            const double m = (a + b) / 2;
            ((elevation(m) > 0) == rising ? b : a) = m;
        }
        return rising ? b : a;
    };
    const double end = fromJd + hours / 24.0, giveUp = end + 1.0;  // a pass that rises before `end` is followed to its end
    double t = fromJd, el = elevation(t);
    Pass p;
    bool up = el > 0;
    if (up) p.rise = t, p.upAtStart = true, p.maxElevation = el, p.highest = t, elevation(t, &p.riseAzimuth);
    while (out.size() < most && t < (up ? giveUp : end)) {
        const double step = (el < -15 ? 120.0 : 30.0) * kSecond;  // fewer steps while it is far below
        const double next = std::min(t + step, up ? giveUp : end);
        const double nextEl = elevation(next);
        if (!up && nextEl > 0) {  // it rises
            up = true;
            p = Pass();
            p.rise = crossing(t, next, true);
            elevation(p.rise, &p.riseAzimuth);
            p.maxElevation = nextEl, p.highest = next;
        } else if (up && nextEl <= 0) {  // it sets
            up = false;
            p.set = crossing(t, next, false);
            elevation(p.set, &p.setAzimuth);
            // The highest, refined about the best step (golden section over a step either side).
            double a = std::max(p.rise, p.highest - step), b = std::min(p.set, p.highest + step);
            for (int i = 0; i < 40 && b - a > kSecond; ++i) {
                const double m1 = b - (b - a) * 0.618034, m2 = a + (b - a) * 0.618034;
                if (elevation(m1) < elevation(m2)) a = m1;
                else b = m2;
            }
            const double best = (a + b) / 2, bestEl = elevation(best);
            if (bestEl > p.maxElevation) p.maxElevation = bestEl, p.highest = best;
            if (p.maxElevation >= minElevation) out.push_back(p);
        } else if (up && nextEl > p.maxElevation) {
            p.maxElevation = nextEl, p.highest = next;
        }
        t = next, el = nextEl;
    }
    if (up && out.size() < most && p.maxElevation >= minElevation) {  // still up a day after `end` (a geostationary one): no set
        p.set = 0;
        out.push_back(p);
    }
    return out;
}

// MARK: - SatNOGS

std::vector<Transmitter> parseSatnogsTransmitters(std::string_view text, std::vector<std::string> *problems) {
    std::vector<Transmitter> out;
    json::Value root;
    std::string why;
    if (!json::parse(text, &root, &why, 2'000'000) || !root.isArray()) {
        if (problems) problems->push_back("SatNOGS's transmitters aren't a JSON array" + (why.empty() ? "" : ": " + why));
        return out;
    }
    auto hz = [](const json::Value &o, const char *key) -> long long {
        const json::Value *v = o.get(key);
        return v && v->isNumber() && v->number > 0 ? (long long)std::llround(v->number) : 0;
    };
    for (size_t i = 0; i < root.items.size(); ++i) {
        const json::Value &o = root.items[i];
        const json::Value *catalog = o.isObject() ? o.get("norad_cat_id") : nullptr;
        if (!catalog || !catalog->isNumber() || catalog->number < 1) {
            if (problems) problems->push_back("transmitter " + std::to_string(i + 1) + ": no catalog number");
            continue;
        }
        Transmitter t;
        t.catalog = (long long)catalog->number;
        t.description = o.str("description");
        t.type = o.str("type");
        t.mode = o.str("mode");
        t.uplinkMode = o.str("uplink_mode");
        t.status = o.str("status");
        t.uplinkLow = hz(o, "uplink_low"), t.uplinkHigh = hz(o, "uplink_high");
        t.downlinkLow = hz(o, "downlink_low"), t.downlinkHigh = hz(o, "downlink_high");
        if (const json::Value *b = o.get("baud"); b && b->isNumber()) t.baud = b->number;
        if (const json::Value *a = o.get("alive"); a && a->type == json::Value::Type::Bool) t.alive = a->boolean;
        if (const json::Value *n = o.get("invert"); n && n->type == json::Value::Type::Bool) t.invert = n->boolean;
        out.push_back(std::move(t));
    }
    return out;
}

std::map<long long, std::string> parseAmsatSatellites(std::string_view catalogJson) {
    std::map<long long, std::string> out;
    json::Value root;
    std::string why;
    if (!json::parse(catalogJson, &root, &why, 200'000) || !root.isObject()) return out;
    const json::Value *data = root.get("data");
    if (!data || !data->isArray()) return out;
    for (const json::Value &o : data->items) {
        const json::Value *n = o.isObject() ? o.get("norad_cat_id") : nullptr;
        if (!n || !n->isNumber() || !(n->number >= 1 && n->number < 1e9)) continue;
        std::string name = o.str("name");
        name = name.substr(0, name.find("_["));
        std::replace(name.begin(), name.end(), '_', ' ');
        if (!name.empty()) out.emplace((long long)n->number, name);
    }
    return out;
}

// MARK: - When to ask

long long askAgainAt(Source source, int httpStatus, long long now) {
    constexpr long long kMinute = 60, kHour = 3600;
    if (httpStatus == 0) return now + 10 * kMinute;
    if (httpStatus >= 500) return now + 15 * kMinute;
    if (httpStatus == 200 && source == Source::Transmitters) return now + 24 * kHour;
    if (httpStatus == 200 && (source == Source::Catalog || source == Source::ReportNames || source == Source::More)) return now + 24 * kHour;
    if (httpStatus == 200 && source == Source::Reports) return now + kHour;
    return now + 2 * kHour;  // CelesTrak's own interval, and after any refusal (403, 404, 429)
}

}  // namespace adif::sat
