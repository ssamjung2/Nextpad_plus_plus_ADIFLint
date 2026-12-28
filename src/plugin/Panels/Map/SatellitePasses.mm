// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the Map does with its satellites besides drawing them: which are shown (the filter bar's satellite), their passes over your
// station, what the selected panel and the legend say of one, Use in New QSO, Show Its Passes, and Follow, which keeps one in the middle.
//
// Settings:  mapFilterSatellite, mapFilterSatelliteState (their values: adif_settings.h), mapSatellites (a satellite chosen in the filter shows the layer).
// Threading: the main thread; the passes are worked out on a background queue (about 100 satellites, a day each).
// See:       MapSatellites.mm (the layer and its timer); src/core/adif_satellites.h (passes, kinds).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Strings.h"
#import "Services/CurrentQso.h"
#import "Services/Satellites.h"
#import "UI/Presenting.h"
#import "UI/Theme.h"

#include "adif_geo.h"
#include "adif_satcoach.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>
#include <string>

namespace map {

namespace {

constexpr double kHours = 24;           // how far ahead the passes go
constexpr double kAgain = 6.0 / 24;     // worked out again this often (days), though none has ended
constexpr CGFloat kFollowStep = 4;      // Follow moves the map once the satellite is this far (points) from where it was put

// One satellite's passes, and what they were worked out from.
struct Known {
    double at = 0, epoch = 0;  // Julian dates: when, and its elements'
    std::vector<adif::sat::Pass> next;
};
std::map<long long, Known> known;
std::string knownFor;  // the grid they are for
bool working = false;

// Follow: which (0 none), where the map's middle was left and at what zoom, where in the view the satellite then was.
struct Following {
    long long catalog = 0;
    double lon = 0, lat = 0, zoom = 0;
    NSPoint at = NSZeroPoint;
} following;

long long marked = 0;  // whose passes Show Its Passes marks on the map, 0 none

bool elementsOpen = false;  // the legend's six elements, until ADIF Lint starts again

double nowJd() { return adif::sat::julianOfUnix([[NSDate date] timeIntervalSince1970]); }

std::string clockOf(double jd) { return utcAt((long long)std::llround((jd - 2440587.5) * 86400), "%H:%M"); }
std::string degrees(double d) { return std::to_string(std::lround(d)) + "\u00B0"; }
std::string bearing(double d) { return std::to_string(std::lround(d) % 360) + "\u00B0"; }

// How old a satellite's elements are: "12 hours old".
std::string elementsAge(const adif::sat::Elements &e) {
    const long long hours = std::max(0LL, (long long)std::floor((nowJd() - e.epochJd) * 24));
    return hours < 48 ? trp("{n} hour old", "{n} hours old", hours) : trp("{n} day old", "{n} days old", hours / 24);
}

struct Choice {
    const char *id, *title;
    unsigned kind;
};
constexpr Choice kChoices[] = {{"above", N_("Above my horizon now"), 0},
                               {"fm", N_("FM satellites"), adif::sat::kFm},
                               {"linear", N_("Linear satellites"), adif::sat::kLinear},
                               {"aprs", N_("APRS satellites"), adif::sat::kAprs},
                               {"digital", N_("Digital satellites"), adif::sat::kDigital}};

const Choice *choiceOf(const std::string &id) {
    for (const Choice &c : kChoices)
        if (id == c.id) return &c;
    return nullptr;
}

const ADIFMapSatellite *shownSatellite(long long catalog) {
    for (const ADIFMapSatellite &s : mw.view.satellites)
        if (s.catalog == catalog) return &s;
    return nullptr;
}

bool middle(double *lon, double *lat) {
    const NSRect b = mw.view.bounds;
    return [mw.view lonLatAt:NSMakePoint(NSMidX(b), NSMidY(b)) lon:lon lat:lat];
}

void putInMiddle(const ADIFMapSatellite &s) {
    [mw.view centerOnLon:s.lon lat:s.lat];
    following.zoom = mw.view.zoom;
    following.at = [mw.view viewPointForLon:s.lon lat:s.lat];
    middle(&following.lon, &following.lat);
}

}  // namespace

#pragma mark - The filter

// The kinds and the horizon are On the Air's; "any satellite" is the log's: the other workflow leaves them alone.
std::string satelliteFilter() {
    const std::string v = settings::mapFilterSatellite.get();
    if (v == "*") return onAir() ? "" : v;
    if (choiceOf(v)) return onAir() ? v : "";
    return v;
}

std::string satelliteFilterName() {
    const std::string v = satelliteFilter();
    if (v == "*") return tr("Satellite QSOs");
    if (const Choice *c = choiceOf(v)) return tr(c->title);
    return v;
}

bool satellitePasses(const satellites::Satellite &s, double elevation, bool home) {
    const std::string v = satelliteFilter();
    if (v.empty() || v == "*") return true;
    if (v == "above") return home && elevation > 0;
    if (const Choice *c = choiceOf(v)) return adif::sat::kindsOf(s.transmitters) & c->kind;
    const satellites::Satellite *one = satellites::named(v);
    return one && one->elements.catalog == s.elements.catalog;
}

// The states to keep; the first, without the silent ones, is as the Map opens.
struct StateChoice {
    const char *id, *title;
};
static constexpr StateChoice kStateChoices[] = {{"", N_("Working satellites")}, {"active", N_("Active")}, {"partial", N_("Partly working")},
                                                {"telemetry", N_("Telemetry only")}, {"notheard", N_("Not heard lately")},
                                                {"inactive", N_("Not active")}, {"all", N_("Any status")}};

bool satelliteStatePasses(const satellites::Satellite &s) {
    const std::string v = settings::mapFilterSatelliteState.get();
    const adif::sat::State state = satellites::stateOf(s);
    if (v == "all") return true;
    if (v == "active") return state == adif::sat::State::Active;
    if (v == "partial") return state == adif::sat::State::Partial;
    if (v == "telemetry") return state == adif::sat::State::Telemetry;
    if (v == "notheard") return state == adif::sat::State::NotHeard;
    if (v == "inactive") return state == adif::sat::State::Inactive;
    return state != adif::sat::State::Inactive;
}

std::string satelliteStateFilterName() {
    if (!settings::mapSatellites.get()) return "";  // it filters nothing shown
    const std::string v = settings::mapFilterSatelliteState.get();
    for (const StateChoice &c : kStateChoices)
        if (!v.empty() && v == c.id) return trf("Satellites: {status}", {{"status", tr(c.title)}});
    return "";
}

static void fillSatelliteStatePopup() {
    NSPopUpButton *p = mw.satelliteStatePopup;
    if (!p) return;
    [p removeAllItems];
    for (const StateChoice &c : kStateChoices) {
        [p.menu addItemWithTitle:ADIFString(tr(c.title)) action:nil keyEquivalent:@""].representedObject = @(c.id);
        if (!*c.id) [p.menu addItem:NSMenuItem.separatorItem];
    }
    [p selectItemAtIndex:std::max<NSInteger>(0, [p indexOfItemWithRepresentedObject:ADIFString(settings::mapFilterSatelliteState.get())])];
    p.hidden = !settings::mapSatellites.get();
}

void satelliteStateChosen() {
    NSString *value = mw.satelliteStatePopup.selectedItem.representedObject;
    settings::mapFilterSatelliteState.set(ADIFStd(value ?: @""));
    // One satellite kept by name that this leaves out: the name gives way, or the map would show none.
    const std::string one = satelliteFilter();
    if (onAir() && !one.empty() && !choiceOf(one))
        if (const satellites::Satellite *s = satellites::named(one); s && !satelliteStatePasses(*s)) settings::mapFilterSatellite.set("");
    refresh();
}

void fillSatellitePopup() {
    fillSatelliteStatePopup();
    NSPopUpButton *p = mw.satellitePopup;
    if (!p) return;
    const std::string kept = satelliteFilter();
    [p removeAllItems];
    auto add = [&](const std::string &title, const std::string &value) {
        [p.menu addItemWithTitle:ADIFString(title) action:nil keyEquivalent:@""].representedObject = ADIFString(value);
    };
    add(tr("All satellites"), "");
    if (onAir())
        for (const Choice &c : kChoices) add(tr(c.title), c.id);
    else add(tr("Satellite QSOs"), "*");
    std::vector<std::string> names;
    if (onAir()) {
        for (const satellites::Satellite &s : satellites::all())
            if (satelliteStatePasses(s)) names.push_back(s.name);
    } else {
        names.assign(mw.data.satellites.begin(), mw.data.satellites.end());
    }
    std::string now = kept;
    if (const satellites::Satellite *one = onAir() && !kept.empty() && !choiceOf(kept) ? satellites::named(kept) : nullptr)
        now = one->name;  // kept by CelesTrak's name
    const bool named = !now.empty() && now != "*" && !choiceOf(now);
    if (named && std::find(names.begin(), names.end(), now) == names.end()) names.push_back(now);  // kept from elsewhere: said, not dropped
    std::sort(names.begin(), names.end(), [](const std::string &a, const std::string &b) { return ADIFNaturalCompare(a, b) < 0; });
    if (!names.empty()) [p.menu addItem:NSMenuItem.separatorItem];
    for (const std::string &n : names) add(n, n);
    const NSInteger at = [p indexOfItemWithRepresentedObject:ADIFString(now)];
    [p selectItemAtIndex:std::max<NSInteger>(0, at)];
}

void satelliteFilterChosen() {
    NSString *value = mw.satellitePopup.selectedItem.representedObject;
    settings::mapFilterSatellite.set(ADIFStd(value ?: @""));
    if (value.length && onAir() && !settings::mapSatellites.get()) {  // nothing would show it
        settings::mapSatellites.set(true);
        syncControls();
        return;
    }
    refresh();
}

#pragma mark - The passes

const std::vector<adif::sat::Pass> *passesOf(long long catalog) {
    auto it = known.find(catalog);
    return it == known.end() || mw.home != knownFor ? nullptr : &it->second.next;
}

const satellites::Satellite *satelliteOf(long long catalog) {
    for (const satellites::Satellite &s : satellites::all())
        if (s.elements.catalog == catalog) return &s;
    return nullptr;
}

// Those not known, or whose first pass has ended (the next three are then others), for the satellites with a transmitter.
void workOutPasses() {
    ADIF_ASSERT_MAIN("the satellites' passes");
    adif::sat::Geo station;
    if (mw.home.empty() || !adif::gridToLatLon(mw.home, &station.lat, &station.lon)) return known.clear(), knownFor.clear(), void();
    if (working) return;
    if (knownFor != mw.home) known.clear(), knownFor = mw.home;
    const double now = nowJd();
    std::vector<std::pair<long long, adif::sat::Orbit>> todo;
    std::map<long long, double> epochs;
    for (const satellites::Satellite &s : satellites::all()) {
        if (satellites::transmittersKnown() && s.transmitters.empty()) continue;
        auto it = known.find(s.elements.catalog);
        if (it != known.end() && it->second.epoch == s.elements.epochJd && now - it->second.at < kAgain &&
            !(!it->second.next.empty() && it->second.next.front().set > 0 && it->second.next.front().set < now))
            continue;
        todo.emplace_back(s.elements.catalog, s.orbit);
        epochs[s.elements.catalog] = s.elements.epochJd;
    }
    if (todo.empty()) return;
    working = true;
    const std::string grid = mw.home;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        std::map<long long, Known> found;
        for (const auto &[catalog, orbit] : todo)
            found[catalog] = {now, epochs.at(catalog), adif::sat::passes(orbit, station, now, kHours, 40)};
        dispatch_async(dispatch_get_main_queue(), ^{
            working = false;
            if (grid != knownFor) return;  // your grid changed meanwhile: the next tick asks again
            for (const auto &[catalog, k] : found) known[catalog] = k;
            queueViewList();
            satelliteFactsChanged();
            schedulePassAlerts();
            showPassesLine();
        });
    });
}

std::string satelliteNow(long long catalog) {
    const ADIFMapSatellite *s = shownSatellite(catalog);
    if (!s || !s->fromStation) return "";
    if (s->look.elevation <= 0) return tr("down");
    const std::vector<adif::sat::Pass> *next = passesOf(catalog);
    if (!next || next->empty() || next->front().rise > nowJd()) return tr("up");  // its pass not worked out yet
    return next->front().set > 0 ? trf("up, sets {time}", {{"time", clockOf(next->front().set)}}) : tr("always up");
}

// "09:23–09:32 (16°)", its rise "now" once up: short, as the panel's facts have about 20 characters.
std::string passLine(const adif::sat::Pass &p) {
    if (p.set <= 0) return tr("always up");
    return (p.rise <= nowJd() ? tr("now") : clockOf(p.rise)) + "\u2013" + clockOf(p.set) + " (" + degrees(p.maxElevation) + ")";
}

std::string passClock(const adif::sat::Pass &p) { return p.rise <= nowJd() ? tr("now") : clockOf(p.rise); }

// How long a pass lasts: "9 min".
std::string passLength(const adif::sat::Pass &p) {
    return trf("{minutes} min", {{"minutes", std::to_string(std::max(1L, std::lround((p.set - p.rise) * 1440)))}});
}

bool passesMarked(long long catalog) { return marked && marked == catalog; }

#pragma mark - The next passes, and the satellites watched

namespace {
double unixOf(double jd) { return (jd - 2440587.5) * 86400; }
}  // namespace

std::string nextPassesLine() {
    if (!settings::mapSatellites.get() || !mw.satelliteTimer) return "";
    if (mw.home.empty()) return tr("Satellite passes: set your grid first (Settings, Your Station).");
    std::vector<std::pair<const ADIFMapSatellite *, adif::sat::Pass>> all;
    for (const ADIFMapSatellite &s : mw.view.satellites)
        if (const std::vector<adif::sat::Pass> *next = passesOf(s.catalog); next && !s.inactive)
            for (const adif::sat::Pass &p : *next)
                if (p.set > nowJd() && p.maxElevation >= passalerts::kLeastElevation) {
                    all.emplace_back(&s, p);
                    break;
                }
    if (all.empty()) return "";
    std::sort(all.begin(), all.end(), [](const auto &a, const auto &b) { return a.second.rise < b.second.rise; });
    std::string out = tr("Next satellite passes (UTC)") + ":";
    for (size_t i = 0; i < all.size() && i < 5; ++i)
        out += "\n" + passClock(all[i].second) + "  " + all[i].first->name + ", " + passLength(all[i].second) + ", " + degrees(all[i].second.maxElevation);
    return out;
}

void showPassesLine() {
    if (!mw.passesLine) return;
    NSString *line = ADIFString(nextPassesLine());
    if (![mw.passesLine.stringValue isEqualToString:line]) mw.passesLine.stringValue = line;
    if (mw.passesLine.hidden != !line.length) mw.passesLine.hidden = !line.length;
}

static std::vector<passalerts::Pass> watchedPasses() {
    std::vector<passalerts::Pass> out;
    for (const long long catalog : passalerts::watched()) {
        const satellites::Satellite *s = satelliteOf(catalog);
        const std::vector<adif::sat::Pass> *next = passesOf(catalog);
        if (!s || !next) continue;
        for (const adif::sat::Pass &p : *next)
            if (p.set > nowJd()) out.push_back({catalog, s->name, unixOf(p.rise), unixOf(p.set), p.maxElevation});
    }
    std::sort(out.begin(), out.end(), [](const auto &a, const auto &b) { return a.rise < b.rise; });
    return out;
}

void schedulePassAlerts() { passalerts::schedule(watchedPasses()); }

std::vector<passalerts::Pass> passesSoon() {
    std::vector<passalerts::Pass> out;
    const double now = unixOf(nowJd());
    for (const passalerts::Pass &p : watchedPasses())
        if (p.highest >= passalerts::kLeastElevation && p.rise < now + 3600) out.push_back(p);
    return out;
}

#pragma mark - What the selected panel says

void satelliteFacts(long long catalog, std::vector<std::array<std::string, 3>> &facts, std::string &details) {
    if (const satellites::Satellite *s = satelliteOf(catalog)) {
        details += "# " + tr("Status") + "\n" + satellites::stateReason(*s) + "\n";
        if (!s->reports.empty()) {
            details += "# " + tr("Reports, last 3 days") + " (AMSAT, status.amsat.org, CC BY 4.0)\n";
            for (std::string line : satellites::reportLines(*s)) {
                if (const size_t colon = line.find(": "); colon != std::string::npos) line.replace(colon, 2, "\t");
                details += line + "\n";
            }
        }
    }
    const std::vector<adif::sat::Pass> *next = passesOf(catalog);
    std::string pass;
    std::vector<std::string> then;
    if (mw.home.empty()) pass = tr("set your grid first");
    else if (!next) pass = tr("working them out");
    else if (next->empty()) pass = tr("none in 24 hours");
    else {
        pass = passLine(next->front());
        for (size_t i = 1; i < next->size() && i < 3; ++i) then.push_back(passLine((*next)[i]));
    }
    facts.push_back({"clock", tr("Pass (UTC)"), pass});
    if (next && !next->empty() && next->front().set > 0) facts.push_back({"timer", tr("Pass lasts"), passLength(next->front())});
    for (const std::string &t : then) facts.push_back({"clock.arrow.circlepath", tr("Then"), t});
    const satellites::Satellite *s = satelliteOf(catalog);
    if (!s) return;
    if (const adif::sat::Transmitter *t = adif::sat::mainTransmitter(s->transmitters)) {
        const std::string up = adif::sat::mhzText(t->uplinkLow, t->uplinkHigh), down = adif::sat::mhzText(t->downlinkLow, t->downlinkHigh);
        if (!up.empty()) facts.push_back({"arrow.up", tr("Uplink"), up + " " + (t->uplinkMode.empty() ? t->mode : t->uplinkMode)});
        if (!down.empty()) facts.push_back({"arrow.down", tr("Downlink"), down + " " + t->mode});
    }
    if (const std::string when = satellites::launched(*s); !when.empty()) facts.push_back({"airplane.departure", tr("Launched"), when});
    facts.push_back({"calendar", tr("Elements"), elementsAge(s->elements)});
    const adif::sat::Heights heights = adif::sat::heightsOf(s->elements);
    const bool miles = settings::mapListUnits.get() == "mi";
    auto row = [&](const std::string &label, const std::string &value) {
        if (!value.empty()) details += label + "\t" + value + "\n";
    };
    if (!s->transmitters.empty()) details += "# " + tr("Transmitters") + " (SatNOGS DB, CC BY-SA 4.0)\n";
    for (const adif::sat::Transmitter &t : s->transmitters) {
        const std::string up = adif::sat::mhzText(t.uplinkLow, t.uplinkHigh), down = adif::sat::mhzText(t.downlinkLow, t.downlinkHigh);
        details += "## " + t.description + "\n";
        row(tr("Uplink"), up.empty() ? "" : up + " MHz");
        row(tr("Downlink"), down.empty() ? "" : down + " MHz");
        row(tr("Mode"), t.uplinkMode.empty() || t.uplinkMode == t.mode ? t.mode : t.uplinkMode + " \u2191, " + t.mode + " \u2193");
        row(tr("Tone"), adif::sat::toneOf(t).empty() ? "" : adif::sat::toneOf(t) + " Hz");
    }
    char text[64];
    details += "# " + tr("Orbit") + " (CelesTrak)\n";
    std::snprintf(text, sizeof text, "%.1f min", s->orbit.periodMinutes());
    row(tr("Period"), text);
    row(tr("Heights"), adif::distanceText(std::round(heights.lowest), miles) + "\u2013" + adif::distanceText(std::round(heights.highest), miles));
    std::snprintf(text, sizeof text, "%.1f\u00B0", s->elements.inclination);
    row(tr("Inclination"), text);
    row(tr("Listed as"), s->elements.name);
    row(tr("Numbers"), std::to_string(s->elements.catalog) + ", " + s->elements.objectId);
    while (!details.empty() && details.back() == '\n') details.pop_back();
}

#pragma mark - The satellite in hand

namespace {

// A number to `places`, its unit after it.
std::string figure(double v, int places, const char *unit) {
    char text[48];
    std::snprintf(text, sizeof text, "%.*f%s", places, v, unit);
    return text;
}

constexpr size_t kTransmittersInLegend = 3;

ADIFMapSatelliteNotes notesFor(const satellites::Satellite &s) {
    ADIFMapSatelliteNotes out;
    out.name = s.name, out.open = elementsOpen;
    const ADIFMapSatellite *placed = shownSatellite(s.elements.catalog);
    const bool up = placed && placed->fromStation && placed->look.elevation > 0;
    const adif::sat::State state = satellites::stateOf(s);
    out.lines.push_back(trf("Status: {status}", {{"status", satellites::stateName(state)}}));
    if (state != adif::sat::State::Active || !s.reports.empty()) out.lines.push_back(satellites::stateReason(s));
    if (const std::string when = satellites::lastHeard(s); !when.empty()) out.lines.push_back(trf("Last heard: {time}", {{"time", when}}));
    if (!s.reports.empty()) out.lines.push_back("AMSAT, status.amsat.org, CC BY 4.0");
    // Those it can be worked by; with none, the first heard.
    std::vector<const adif::sat::Transmitter *> list;
    for (const adif::sat::Transmitter &t : s.transmitters)
        if (adif::sat::kindOf(t)) list.push_back(&t);
    if (list.empty())
        if (const adif::sat::Transmitter *t = adif::sat::mainTransmitter(s.transmitters)) list.push_back(t);
    for (size_t i = 0; i < list.size() && i < kTransmittersInLegend; ++i) {
        const adif::sat::Transmitter &t = *list[i];
        const std::string uplink = adif::sat::mhzText(t.uplinkLow, t.uplinkHigh), downlink = adif::sat::mhzText(t.downlinkLow, t.downlinkHigh),
                          tone = adif::sat::toneOf(t);
        if (!uplink.empty())
            out.lines.push_back(trf("Uplink: {frequency}", {{"frequency", uplink + " " + (t.uplinkMode.empty() ? t.mode : t.uplinkMode)}}) +
                                (tone.empty() ? "" : ", " + trf("tone {tone}", {{"tone", tone}})) + (t.invert ? ", " + tr("inverting") : ""));
        if (downlink.empty()) continue;
        std::string line = trf("Downlink: {frequency}", {{"frequency", downlink + " " + t.mode}});
        if (up) {  // where it is heard now; a band of them, how far it moved
            const double shift = adif::sat::dopplerHz((double)t.downlinkLow, placed->look.rangeRateKmS);
            line += ", " + (t.downlinkHigh > t.downlinkLow
                                ? trf("now {shift} kHz", {{"shift", (shift < 0 ? "\u2212" : "+") + figure(std::fabs(shift) / 1000, 1, "")}})
                                : trf("now {frequency}", {{"frequency", figure(((double)t.downlinkLow + shift) / 1e6, 3, "")}}));
        }
        out.lines.push_back(line);
    }
    if (list.size() > kTransmittersInLegend)
        out.lines.push_back(trp("{n} more in the selected panel", "{n} more in the selected panel", (long long)(list.size() - kTransmittersInLegend)));
    if (!list.empty()) out.lines.push_back(tr("Frequencies") + ": SatNOGS DB, CC BY-SA 4.0");
    const adif::sat::Elements &e = s.elements;
    const adif::sat::Heights h = adif::sat::heightsOf(e);
    const bool miles = settings::mapListUnits.get() == "mi";
    auto whole = [&](double km) { return adif::distanceText(std::round(km), miles); };
    out.lines.push_back(trf("Period: {minutes} min", {{"minutes", figure(s.orbit.periodMinutes(), 1, "")}}));
    out.lines.push_back(trf("Height: {lowest} to {highest}", {{"lowest", whole(h.lowest)}, {"highest", whole(h.highest)}}));
    out.lines.push_back(trf("Inclination: {degrees}", {{"degrees", figure(e.inclination, 1, "\u00B0")}}));
    if (const std::string when = satellites::launched(s); !when.empty()) out.lines.push_back(trf("Launched: {date}", {{"date", when}}));
    out.lines.push_back(trf("Elements: {age}", {{"age", elementsAge(e)}}));
    // A TLE's names and units; the epoch and the catalog number go with them.
    out.elements = {trf("Inclination: {degrees}", {{"degrees", figure(e.inclination, 4, "\u00B0")}}),
                    trf("RAAN: {degrees}", {{"degrees", figure(e.raan, 4, "\u00B0")}}),
                    trf("Eccentricity: {value}", {{"value", figure(e.eccentricity, 7, "")}}),
                    trf("Argument of perigee: {degrees}", {{"degrees", figure(e.argPerigee, 4, "\u00B0")}}),
                    trf("Mean anomaly: {degrees}", {{"degrees", figure(e.meanAnomaly, 4, "\u00B0")}}),
                    trf("Mean motion: {value} a day", {{"value", figure(e.meanMotion, 8, "")}}),
                    trf("Epoch: {time} UTC", {{"time", utcAt((long long)std::llround((e.epochJd - 2440587.5) * 86400), "%Y-%m-%d %H:%M:%S")}}),
                    trf("Catalog number: {n}", {{"n", std::to_string(e.catalog)}})};
    return out;
}

}  // namespace

void satelliteInHand() {
    const satellites::Satellite *s = nullptr;
    if (mw.satelliteTimer) {  // the layer shows
        s = satelliteOf(chosenSatellite());
        const std::string filter = onAir() ? satelliteFilter() : "";
        if (!s && !filter.empty() && !choiceOf(filter)) s = satellites::named(filter);
    }
    [mw.view setSatelliteNotes:s ? notesFor(*s) : ADIFMapSatelliteNotes()];
    satellites::setInHand(s ? s->name : "");
}

void toggleSatelliteElements() {
    elementsOpen = !elementsOpen;
    satelliteInHand();
}

void useSelectedSatellite() {
    const satellites::Satellite *s = satelliteOf(chosenSatellite());
    if (!s || !mw.spotHandler) return;
    std::string mode;
    for (const auto &[name, value] : currentqso::fields())
        if (name == "MODE") mode = value;
    mw.spotHandler(adif::sat::qsoFields(s->name, adif::sat::transmitterFor(s->transmitters, mode), mode));
    setStatus(trf("Copied {name} to New QSO.", {{"name", s->name}}));
}

void showSatelliteButtons(const ADIFMapHit &h) {
    const bool satellite = h.kind == ADIFMapHit::Satellite && h.index < mw.view.satellites.size();
    mw.passesButton.hidden = mw.followButton.hidden = !satellite;
    if (marked && (!satellite || mw.view.satellites[h.index].catalog != marked)) marked = 0;
    if (following.catalog && (!satellite || mw.view.satellites[h.index].catalog != following.catalog)) following = {};
    mw.followButton.state = following.catalog ? NSControlStateValueOn : NSControlStateValueOff;
    mw.actions.needsLayout = YES;
    satelliteInHand();
}

#pragma mark - Show Its Passes

void showPassesPopover() {
    const ADIFMapHit &h = mw.view.selectedHit;
    if (h.kind != ADIFMapHit::Satellite || h.index >= mw.view.satellites.size()) return;
    const ADIFMapSatellite &s = mw.view.satellites[h.index];
    const std::vector<adif::sat::Pass> *next = passesOf(s.catalog);
    NSTextField *title = [NSTextField labelWithString:ADIFString(trf("{name}: passes in the next 24 hours", {{"name", s.name}}))];
    title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    title.identifier = @"map.passes.title";
    NSMutableArray<NSView *> *parts = [NSMutableArray arrayWithObject:title];
    std::string note;
    if (mw.home.empty()) note = tr("No grid for your station (Settings, Your Station).");
    else if (!next) note = tr("working them out");
    else if (next->empty()) note = trf("No pass over {grid}.", {{"grid", mw.home}});
    else if (next->front().set <= 0) note = trf("Always up from {grid}.", {{"grid", mw.home}});
    else {
        NSGridView *grid = [NSGridView gridViewWithNumberOfColumns:4 rows:0];
        grid.rowSpacing = 4;
        grid.columnSpacing = 18;
        grid.identifier = @"map.passes.list";
        auto row = [&](NSArray<NSString *> *texts, bool head) {
            NSMutableArray<NSView *> *cells = [NSMutableArray array];
            for (NSString *text in texts) {
                NSTextField *f = [NSTextField labelWithString:text];
                f.font = head ? theme::small() : theme::digits(NSFont.systemFontSize, NSFontWeightRegular);
                f.textColor = head ? theme::faint() : NSColor.labelColor;
                [cells addObject:f];
            }
            [grid addRowWithViews:cells];
        };
        row(@[ T(@"Rises"), T(@"Highest"), T(@"Sets"), T(@"Lasts") ], true);
        for (const adif::sat::Pass &p : *next)
            row(@[ ADIFString((p.rise <= nowJd() ? tr("now") : clockOf(p.rise)) + "  " + bearing(p.riseAzimuth)),
                   ADIFString(clockOf(p.highest) + "  " + degrees(p.maxElevation)), ADIFString(clockOf(p.set) + "  " + bearing(p.setAzimuth)), ADIFString(passLength(p)) ],
                false);
        [parts addObject:grid];
        note = trf("Over {grid}, in UTC: where it rises and sets (from north), and how high it goes. The map marks each one's path with the time it rises.", {{"grid", mw.home}});
    }
    NSTextField *under = [NSTextField wrappingLabelWithString:ADIFString(note)];
    under.font = theme::small();
    under.textColor = theme::faint();
    under.identifier = @"map.passes.note";
    under.preferredMaxLayoutWidth = 300;
    [parts addObject:under];
    NSStackView *content = [NSStackView stackViewWithViews:parts];
    content.orientation = NSUserInterfaceLayoutOrientationVertical;
    content.alignment = NSLayoutAttributeLeading;
    content.spacing = 8;
    content.edgeInsets = NSEdgeInsetsMake(12, 14, 12, 14);
    for (NSView *part in parts)  // the widest too keeps the margin
        [part.trailingAnchor constraintLessThanOrEqualToAnchor:content.trailingAnchor constant:-14].active = YES;
    if (mw.passesPopover.shown) [mw.passesPopover close];
    mw.passesPopover = ui::popover(NSPopoverBehaviorTransient, content);
    [content layoutSubtreeIfNeeded];
    mw.passesPopover.contentSize = content.fittingSize;
    marked = s.catalog;  // its passes on the map too
    updateSatellites();
    // The paths are over your station: turned to it when it isn't in view.
    double lat = 0, lon = 0;
    if (next && !next->empty() && adif::gridToLatLon(mw.home, &lat, &lon) &&
        !NSPointInRect([mw.view viewPointForLon:lon lat:lat], NSInsetRect(mw.view.bounds, 60, 60)))
        [mw.view centerOnLon:lon lat:lat];
    [mw.passesPopover showRelativeToRect:mw.passesButton.bounds ofView:mw.passesButton preferredEdge:NSRectEdgeMinX];
}

#pragma mark - Follow

void followChosen(bool on) {
    following = {};
    const ADIFMapHit &h = mw.view.selectedHit;
    if (on && h.kind == ADIFMapHit::Satellite && h.index < mw.view.satellites.size()) {
        following.catalog = mw.view.satellites[h.index].catalog;
        putInMiddle(mw.view.satellites[h.index]);
    }
    mw.followButton.state = following.catalog ? NSControlStateValueOn : NSControlStateValueOff;
}

// Moving the map yourself ends it; a zoom doesn't. The map moves only once the satellite is a few points off: at the whole world that is
// every quarter of a minute, not every second.
void followStep() {
    if (!following.catalog || mw.view.gesturing) return;
    const ADIFMapSatellite *s = shownSatellite(following.catalog);
    double lon = 0, lat = 0;
    const bool placed = middle(&lon, &lat);
    const bool zoomed = std::fabs(mw.view.zoom / following.zoom - 1) > 1e-6;
    const double off = std::hypot(std::remainder(lon - following.lon, 360) * std::cos(lat * M_PI / 180), lat - following.lat);
    if (!s || (!zoomed && (!placed || off > 0.01))) return followChosen(false);
    const NSPoint p = [mw.view viewPointForLon:s->lon lat:s->lat];
    const NSRect b = mw.view.bounds;  // a zoom that also took it well away from the middle (Home, the whole world) is a move
    if (zoomed && !NSPointInRect(p, NSInsetRect(b, NSWidth(b) / 4, NSHeight(b) / 4))) return followChosen(false);
    if (zoomed || std::hypot(p.x - following.at.x, p.y - following.at.y) >= kFollowStep) putInMiddle(*s);
}

}  // namespace map
