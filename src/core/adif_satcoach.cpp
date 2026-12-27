// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Working an amateur satellite: see adif_satcoach.h. Its parts: Doppler, the bands and fields, the orbit in words, the coaching.
#include "adif_satcoach.h"

#include "adif_edit.h"
#include "adif_i18n.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <ctime>

namespace adif::sat {

namespace {

using i18n::tr;
using i18n::trf;
using i18n::trp;

constexpr double kLightKmS = 299792.458;
constexpr double kStepHz = 5000;       // an FM radio's steps on a pass
constexpr double kNoStepHz = 5000;     // Doppler under this all through a pass: an FM receiver needs no step
constexpr double kMinute = 1.0 / 1440;

std::string clockOf(double jd) {
    const time_t t = (time_t)std::llround((jd - 2440587.5) * 86400);
    struct tm tm{};
    gmtime_r(&t, &tm);
    char text[8];
    std::strftime(text, sizeof text, "%H:%M", &tm);
    return text;
}

std::string degrees(double d) { return std::to_string(std::lround(d)) + "\u00B0"; }

// "4 min", "3 h 20 min": at least a minute.
std::string lasting(double days) {
    const long minutes = std::max(1L, std::lround(days / kMinute));
    if (minutes < 60) return trf("{n} min", {{"n", std::to_string(minutes)}});
    return trf("{h} h {m} min", {{"h", std::to_string(minutes / 60)}, {"m", std::to_string(minutes % 60)}});
}

// "+6.2 kHz", "−0.4 kHz".
std::string shiftText(double hz) {
    const double khz = std::round(std::fabs(hz) / 100) / 10;
    char text[32];
    std::snprintf(text, sizeof text, "%.1f kHz", khz);
    return (khz == 0 ? "" : hz < 0 ? "\u2212" : "+") + std::string(text);
}

std::string bandOf(long long hz) {
    char mhz[32];
    std::snprintf(mhz, sizeof mhz, "%.6f", (double)hz / 1e6);
    return hz > 0 ? bandForFrequency(mhz) : "";
}

// ADIF's FREQ, MHz.
std::string freqOf(long long hz) { return mhzText(hz); }

// The range rate from the station at a time, 0 when SGP4 can't say.
double rateAt(const InHand &s, double jd) {
    Look look;
    return s.orbit && s.home && s.orbit->look(jd, s.station, &look) ? look.rangeRateKmS : 0;
}

// The frequencies to step through on a pass, 5 kHz apart: `sign` 1 for a downlink (it is heard high, then lower), -1 for an uplink.
std::vector<long long> stepsOf(long long hz, double atRise, double atSet, int sign) {
    std::vector<long long> out;
    const long first = std::lround(sign * atRise / kStepHz), last = std::lround(sign * atSet / kStepHz);
    for (long k = first;; k += last < first ? -1 : 1) {
        out.push_back(hz + (long long)(k * kStepHz));
        if (k == last) break;
    }
    return out;
}

std::string joined(const std::vector<long long> &hz) {
    std::string out;
    for (const long long f : hz) out += (out.empty() ? "" : " \u2192 ") + mhzText(f);
    return out;
}

struct Rates {
    double rise = 0, now = 0, set = 0, soon = 0;  // km/s at the pass's rise, now, at its set, and half a minute from now
    bool pass = false, up = false;
};

// An FM repeater or a digipeater: both ends one frequency each, the higher band's stepped.
void channelSteps(const Transmitter &t, const Rates &r, std::vector<std::string> &out) {
    const std::string upMode = t.uplinkMode.empty() ? t.mode : t.uplinkMode, tone = toneOf(t);
    const bool downHigher = t.downlinkLow >= t.uplinkLow;
    const long long moved = downHigher ? t.downlinkLow : t.uplinkLow;
    const double atRise = dopplerHz((double)moved, r.rise), atSet = dopplerHz((double)moved, r.set);
    const bool steps = r.pass && moved > 0 && std::max(std::fabs(atRise), std::fabs(atSet)) >= kNoStepHz;
    const std::vector<long long> at = steps ? stepsOf(moved, atRise, atSet, downHigher ? 1 : -1) : std::vector<long long>();
    const long long up = steps && !downHigher ? at.front() : t.uplinkLow, down = steps && downHigher ? at.front() : t.downlinkLow;
    std::string first = tone.empty() ? trf("Set up: uplink {up} {mode}", {{"up", mhzText(up)}, {"mode", upMode}})
                                     : trf("Set up: uplink {up} {mode}, tone {tone} Hz", {{"up", mhzText(up)}, {"mode", upMode}, {"tone", tone}});
    if (down > 0) first += "; " + trf("downlink {down} {mode}", {{"down", mhzText(down)}, {"mode", t.mode}});
    if (steps)
        first += downHigher ? " " + tr("(it starts high: the satellite comes towards you)")
                            : " " + tr("(you start low: the satellite comes towards you)");
    out.push_back(first);
    out.push_back(kindOf(t) == kFm ? tr("Listen for the downlink before you call, and for your own voice coming back")
                                   : tr("Listen for the downlink before you send"));
    if (!steps) {
        out.push_back(r.pass ? tr("Leave both frequencies: Doppler stays under 5 kHz this pass, and FM allows for it")
                             : tr("On 435 MHz, step 5 kHz at a time as Doppler moves the signal: high at first, lower as it passes"));
    } else {
        const std::string list = joined(at);
        std::string text = downHigher ? trf("Step the downlink down as it passes: {steps}", {{"steps", list}})
                                      : trf("Step the uplink up as it passes: {steps}", {{"steps", list}});
        if (r.up) {
            const double shift = (downHigher ? 1 : -1) * dopplerHz((double)moved, r.now);
            const long long now = moved + (long long)(std::lround(shift / kStepHz) * kStepHz);
            text = (downHigher ? trf("Downlink {now} now", {{"now", mhzText(now)}}) : trf("Uplink {now} now", {{"now", mhzText(now)}})) + ". " + text;
        }
        out.push_back(text);
    }
    if (kindOf(t) == kFm) out.push_back(tr("Keep it short, one QSO at a time through it: your call and grid, theirs, then clear"));
}

// A linear transponder: a band of frequencies each way.
void linearSteps(const Transmitter &t, const Rates &r, std::vector<std::string> &out) {
    const i18n::Args bands = {{"up", bandOf(t.uplinkLow)}, {"down", bandOf(t.downlinkLow)}};
    out.push_back((t.invert ? trf("Inverting transponder: LSB up on {up}, USB down on {down} (CW is CW both ways)", bands)
                            : trf("Transponder that doesn't invert: USB up on {up}, USB down on {down} (CW is CW both ways)", bands)) +
                  ". " + trf("Uplink {up}, downlink {down}", {{"up", mhzText(t.uplinkLow, t.uplinkHigh)}, {"down", mhzText(t.downlinkLow, t.downlinkHigh)}}));
    out.push_back(tr("Find your own signal on the downlink first, with no more power than you need to hear it"));
    const bool downHigher = t.downlinkLow >= t.uplinkLow;
    out.push_back(downHigher ? trf("Tune only the higher band, the {down} downlink, as Doppler moves the signals; leave the {up} uplink where it is", bands)
                             : trf("Tune only the higher band, the {up} uplink, so that your own signal stays put; leave the {down} downlink where it is", bands));
    const double up = (double)(t.uplinkLow + std::max(t.uplinkLow, t.uplinkHigh)) / 2, down = (double)(t.downlinkLow + t.downlinkHigh) / 2;
    const double most = std::max(std::fabs(dopplerHz(down, r.rise)), std::fabs(dopplerHz(down, r.set)));
    const double mostUp = std::max(std::fabs(dopplerHz(up, r.rise)), std::fabs(dopplerHz(up, r.set)));
    auto swing = [](double hz) { return shiftText(hz).substr(hz >= 50 ? 1 : 0); };  // no sign: it goes both ways
    if (r.up) {
        const double now = dopplerHz(down, r.now), soon = dopplerHz(down, r.soon);
        out.push_back(std::fabs(soon - now) < 5 ? trf("Doppler now: downlink {shift}, steady", {{"shift", shiftText(now)}})
                                                : trf("Doppler now: downlink {shift} and falling; it goes from +{most} to \u2212{most} at most this pass",
                                                      {{"shift", shiftText(now)}, {"most", swing(most)}}));
    } else if (r.pass) {
        out.push_back(trf("Doppler this pass: up to \u00B1{down} on the downlink, \u00B1{up} on the uplink", {{"down", swing(most)}, {"up", swing(mostUp)}}));
    }
}

}  // namespace

// MARK: - Doppler, bands and fields

double dopplerHz(double hz, double rangeRateKmS) { return -hz * rangeRateKmS / kLightKmS; }

std::string bandLetter(long long hz) {
    const std::string band = bandOf(hz);
    static const std::pair<const char *, const char *> kLetters[] = {{"2m", "V"},  {"70cm", "U"}, {"23cm", "L"},   {"13cm", "S"},
                                                                     {"6cm", "C"}, {"3cm", "X"},  {"1.25cm", "K"}, {"6mm", "R"}};
    for (const auto &[name, letter] : kLetters)
        if (band == name) return letter;
    return "";
}

std::string satMode(const Transmitter &t) {
    const std::string up = bandLetter(t.uplinkLow), down = bandLetter(t.downlinkLow);
    return up.empty() || down.empty() ? "" : up + "/" + down;
}

std::string toneOf(const Transmitter &t) {
    for (const char *word : {"CTCSS", "PL "}) {
        size_t at = t.description.find(word);
        if (at == std::string::npos) continue;
        at += std::string_view(word).size();
        while (at < t.description.size() && (t.description[at] == ' ' || t.description[at] == ':')) ++at;
        size_t end = at;
        while (end < t.description.size() && (std::isdigit((unsigned char)t.description[end]) || t.description[end] == '.')) ++end;
        while (end > at && t.description[end - 1] == '.') --end;
        const double hz = std::atof(t.description.substr(at, end - at).c_str());
        if (hz >= 60 && hz <= 260) return t.description.substr(at, end - at);  // the CTCSS tones' range
    }
    return "";
}

const Transmitter *transmitterFor(const std::vector<Transmitter> &transmitters, std::string_view mode) {
    const std::string m = nameKey(mode);
    const unsigned kind = m == "FM" ? kFm : m == "SSB" || m == "CW" || m == "USB" || m == "LSB" ? kLinear : 0;
    for (const Transmitter &t : transmitters)
        if (kind && kindOf(t) == kind) return &t;
    return mainTransmitter(transmitters);
}

std::vector<std::pair<std::string, std::string>> qsoFields(std::string_view name, const Transmitter *t, std::string_view mode) {
    std::vector<std::pair<std::string, std::string>> out = {{"PROP_MODE", "SAT"},
                                                            {"SAT_NAME", nameKey(name) == "ISS" ? "ARISS" : std::string(name)}};
    const unsigned kind = t ? kindOf(*t) : 0;
    if (!kind) return out;  // nothing to work it by that is known: the rest is yours
    out.emplace_back("SAT_MODE", satMode(*t));
    const bool linear = kind == kLinear;
    out.emplace_back("BAND", bandOf(t->uplinkLow));
    out.emplace_back("FREQ", linear ? "" : freqOf(t->uplinkLow));
    out.emplace_back("BAND_RX", bandOf(t->downlinkLow));
    out.emplace_back("FREQ_RX", linear ? "" : freqOf(t->downlinkLow));
    const std::string m = nameKey(mode);
    if (kind == kFm) out.emplace_back("MODE", "FM");
    else if (linear && m != "CW" && m != "SSB") out.emplace_back("MODE", "SSB");
    return out;
}

// MARK: - The orbit in words

Heights heightsOf(const Elements &e) {
    constexpr double kMu = 398600.8, kEarth = 6378.135;  // WGS-72: km³/s², km
    const double n = e.meanMotion * 2 * M_PI / 86400;
    if (!(n > 0)) return {};
    const double a = std::cbrt(kMu / (n * n));
    return {a * (1 - e.eccentricity) - kEarth, a * (1 + e.eccentricity) - kEarth};
}

std::string direction(double azimuth) {
    static const char *const kNames[] = {N_("N##compass"), N_("NE##compass"), N_("E##compass"), N_("SE##compass"),
                                         N_("S##compass"), N_("SW##compass"), N_("W##compass"), N_("NW##compass")};
    const double turned = std::fmod(std::fmod(azimuth, 360) + 360, 360);
    return tr(kNames[(size_t)std::lround(turned / 45) % 8]);
}

// MARK: - The coaching

bool passAt(const Orbit &orbit, const Geo &station, double now, Pass *pass) {
    const double from = now - 2.0 / 24;
    for (const Pass &p : passes(orbit, station, from, 26, 16)) {
        if (p.set > 0 && p.set <= now) continue;
        *pass = p;
        return true;
    }
    return false;
}

Coaching coach(const InHand &s, const Pass *pass) {
    Coaching out;
    Rates rates;
    Look look;
    const bool placed = s.orbit && s.home && s.orbit->look(s.now, s.station, &look);
    if (!s.orbit) out.facts.push_back(trf("{name}: its orbit isn't known here", {{"name", s.name}}));
    else if (!s.home) out.facts.push_back(trf("{name}: its passes need your grid (Settings, Your Station)", {{"name", s.name}}));
    else if (!placed) out.facts.push_back(trf("{name}: its orbit is too old to place it", {{"name", s.name}}));
    else if (!pass) out.facts.push_back(trf("{name}: no pass over your station in the next 24 hours", {{"name", s.name}}));
    else if (pass->set <= 0) {
        rates.pass = rates.up = true;
        rates.rise = rates.set = rates.now = look.rangeRateKmS, rates.soon = rateAt(s, s.now + kMinute / 2);
        out.facts.push_back(trf("{name} is always up here: {elevation} in the {direction}",
                                {{"name", s.name}, {"elevation", degrees(look.elevation)}, {"direction", direction(look.azimuth)}}));
    } else {
        rates.pass = true, rates.up = pass->rise <= s.now;
        rates.rise = rateAt(s, pass->rise), rates.set = rateAt(s, pass->set), rates.now = look.rangeRateKmS;
        rates.soon = rateAt(s, s.now + kMinute / 2);
        const std::string most = degrees(pass->maxElevation), highest = clockOf(pass->highest), sets = clockOf(pass->set);
        if (rates.up) {
            const i18n::Args args = {{"name", s.name},   {"elevation", degrees(std::max(0.0, look.elevation))}, {"direction", direction(look.azimuth)},
                                     {"highest", most}, {"left", lasting(pass->set - s.now)}};
            out.facts.push_back(s.now < pass->highest ? trf("{name} is up: {elevation} in the {direction}, rising to {highest}; {left} left", args)
                                                      : trf("{name} is up: {elevation} in the {direction}, going down; {left} left", args));
            out.facts.push_back(trf("Sets at {time} UTC in the {direction}", {{"time", sets}, {"direction", direction(pass->setAzimuth)}}));
        } else {
            out.facts.push_back(trf("{name} rises in {in}, in the {direction}",
                                    {{"name", s.name}, {"in", lasting(pass->rise - s.now)}, {"direction", direction(pass->riseAzimuth)}}));
            out.facts.push_back(trf("Highest {highest} at {time} UTC; sets at {sets} in the {direction}: a pass of {length}",
                                    {{"highest", most}, {"time", highest}, {"sets", sets}, {"direction", direction(pass->setAzimuth)},
                                     {"length", lasting(pass->set - pass->rise)}}));
        }
    }
    if (!s.transmitters) {
        out.steps.push_back(tr("Its frequencies aren't known here yet"));
        return out;
    }
    const Transmitter *t = transmitterFor(*s.transmitters, s.mode);
    const unsigned kind = t ? kindOf(*t) : 0;
    if (kind == kLinear) linearSteps(*t, rates, out.steps);
    else if (kind) channelSteps(*t, rates, out.steps);
    else if (t) out.steps.push_back(trf("Nothing to work it by is listed as heard now: listen to its downlink, {down} {mode}",
                                        {{"down", mhzText(t->downlinkLow, t->downlinkHigh)}, {"mode", t->mode}}));
    else out.steps.push_back(tr("No transmitter of it is listed as heard now"));
    // During a pass the step for now is Doppler's: the numbers of a transponder, the steps of a repeater.
    if (rates.up && kind) out.next = kind == kLinear ? out.steps.size() - 1 : 2;
    return out;
}

}  // namespace adif::sat
