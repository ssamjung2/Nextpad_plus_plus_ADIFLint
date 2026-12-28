// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Spots panel: see ActivationsSpots.h. Its parts: the state of the panel, POTA's and WWFF's spots read, the hunt's controls
// kept in step, the band strip and the Submode, the columns, the table and its summary, fetching, a spot used or chosen, the menus,
// and the calls ActivationsSpots.h declares, open() making the panel.
#import "Panels/Spots/ActivationsSpots.h"
#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Foundation/Timers.h"
#import "Services/Hunt.h"
#import "Services/Lookup.h"
#import "Services/Spots.h"
#import "UI/Controls.h"
#import "UI/Pills.h"
#import "UI/RecordsTable.h"
#import "Windowing/Console.h"
#import "UI/ToolPane.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_enrich.h"
#include "adif_geo.h"
#include "adif_hunt.h"
#include "adif_layout.h"
#include "adif_needs.h"
#include "adif_parks.h"
#include "adif_spots.h"

#include <algorithm>
#include <cmath>
#include <ctime>
#include <iterator>
#include <map>

using namespace adifhost;

namespace activationsspots::internal {

using adif::Spot;

#pragma mark - The state of the panel

// One of the programs' own sites, which the panel asks itself (the feeds bring the rest).
struct Site {
    std::vector<Spot> spots;
    bool loading = false;
    unsigned asked = 0;  // the latest request's number: an answer to an earlier one is dropped
    std::string error;   // why the last request failed; "" when it didn't
};

// The feeds' spots listed: the last 30 minutes (they keep a day's); the sites list only who is on the air now.
constexpr long long kFeedAge = 1800;

struct Spots {
    ADIFToolPane *w = nil;      // the panel's content: the hunt's controls, the table, buttons and status line
    ADIFPanelHost *host = nil;  // w in a panel host, shown through it (in its own window or a console frame), which has the window
    NSSearchField *search = nil;
    NSPopUpButton *mode = nil, *submode = nil, *bandMenu = nil;  // bandMenu: the strip as a menu, in a panel too narrow for it
    NSSegmentedControl *needed = nil, *bands = nil;
    std::string submodeChosen;          // the Submode chosen, upper case ("" Any), in the mode group it was chosen in
    int submodeGroup = -1;
    std::vector<std::string> submodes;  // the Submode pop-up's modes, in its order ("" the first: Any)
    std::vector<std::string> columns;   // the columns as given to the table (its model's order), by id
    NSMenu *headerMenu = nil, *rowMenu = nil;
    std::vector<std::pair<unsigned, NSButton *>> ticks;  // each hunt tick's box
    NSButton *use = nil;
    Site pota, wwff;
    std::string fetched;            // UTC time of the last good fetch
    std::string brief;              // the summary's short line as last set: when it changes, what was said before goes
    std::vector<Spot> rows;         // the spots shown, a row each
    std::vector<std::string> strip; // the band strip's bands, in its order ("" the first: every band)
    NSTimer *timer = nil;
    bool choosing = false;  // a row chosen by chooseStation: not sent to the choose handler
    void (^handler)(const std::vector<std::pair<std::string, std::string>> &) = nil;
    void (^chooser)(const std::string &, const std::string &) = nil;
};
Spots spots;

void spotsShow();

static std::string jsonString(NSDictionary *d, NSString *key, size_t limit = 120) {
    id v = d[key];
    NSString *s = [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSNumber.class] ? [v stringValue] : nil;
    std::string out = s ? ADIFStd(s) : std::string();
    std::string clean;
    for (char c : out)
        if (c >= 32 && c < 127) clean.push_back(c);  // printable ASCII only, as ADI needs
    if (clean.size() > limit) clean.resize(limit);
    return clean;
}

static std::string upper(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

#pragma mark - POTA's and WWFF's spots

// Where the site says the park is (latitude and longitude, numbers or text): the station's place for Distance and Bearing.
static void placeFrom(NSDictionary *d, Spot &sp) {
    auto number = [&](NSString *key, double *out) {
        id v = d[key];
        if (![v isKindOfClass:NSNumber.class] && !([v isKindOfClass:NSString.class] && [v length])) return false;
        *out = [v doubleValue];
        return std::isfinite(*out);
    };
    double lat = 0, lon = 0;
    if (number(@"latitude", &lat) && number(@"longitude", &lon) && std::fabs(lat) <= 90 && std::fabs(lon) <= 180 && (lat || lon))
        sp.lat = lat, sp.lon = lon, sp.placeGiven = sp.placeExact = true;
}

// api.pota.app/spot/activator: activator, frequency (kHz), mode, reference, name, locationDesc ("US-WI"), grid6 and grid4, latitude
// and longitude (the park's), spotter, comments, spotTime ("2026-10-07T21:11:57", UTC), spotId.
static std::vector<Spot> potaSpots(NSArray<NSDictionary *> *list) {
    std::vector<Spot> all;
    for (NSDictionary *d in list) {
        Spot sp;
        sp.source = adif::SpotSource::Pota;
        sp.program = "POTA";
        sp.activator = upper(jsonString(d, @"activator", 20));
        sp.key = jsonString(d, @"spotId", 20);
        sp.khz = jsonString(d, @"frequency", 12);
        if (sp.activator.empty() || adif::khzToMHz(sp.khz).empty()) continue;
        std::string t = jsonString(d, @"spotTime", 30);
        sp.time = t.size() >= 16 ? t.substr(11, 5) : t;
        sp.epoch = adif::spotEpoch(t);
        sp.mode = upper(jsonString(d, @"mode", 12));
        sp.reference = upper(jsonString(d, @"reference", 20));
        if (!sp.reference.empty()) sp.refs = {sp.reference};
        sp.park = jsonString(d, @"name");
        sp.location = jsonString(d, @"locationDesc", 40);
        sp.grid = jsonString(d, @"grid6", 8);  // the park's: the Grids tick, and where it is
        if (sp.grid.empty()) sp.grid = jsonString(d, @"grid4", 4);
        placeFrom(d, sp);
        sp.spotter = jsonString(d, @"spotter", 20);
        sp.comments = jsonString(d, @"comments");
        sp.band = adif::bandForFrequency(adif::khzToMHz(sp.khz));
        if (sp.key.empty()) sp.key = sp.activator + "|" + sp.reference + "|" + sp.khz + "|" + sp.mode;
        all.push_back(std::move(sp));
    }
    return all;
}

// spots.wwff.co/static/spots.json: activator, frequency_khz, mode, reference, reference_name, latitude and longitude (the
// reference's), remarks, spotter, spot_time_formatted ("2026-10-08 00:30:18", UTC), id.
static std::vector<Spot> wwffSpots(NSArray<NSDictionary *> *list) {
    std::vector<Spot> all;
    for (NSDictionary *d in list) {
        Spot sp;
        sp.source = adif::SpotSource::Wwff;
        sp.program = "WWFF";
        sp.activator = upper(jsonString(d, @"activator", 20));
        sp.key = jsonString(d, @"id", 20);
        sp.khz = jsonString(d, @"frequency_khz", 12);
        if (sp.activator.empty() || adif::khzToMHz(sp.khz).empty()) continue;
        std::string t = jsonString(d, @"spot_time_formatted", 30);
        sp.time = t.size() >= 16 ? t.substr(11, 5) : t;
        sp.epoch = adif::spotEpoch(t);
        sp.mode = upper(jsonString(d, @"mode", 12));
        sp.reference = upper(jsonString(d, @"reference", 20));
        if (!sp.reference.empty()) sp.refs = {sp.reference};
        sp.park = jsonString(d, @"reference_name");
        placeFrom(d, sp);
        sp.spotter = jsonString(d, @"spotter", 20);
        sp.comments = jsonString(d, @"remarks");
        sp.band = adif::bandForFrequency(adif::khzToMHz(sp.khz));
        if (sp.key.empty()) sp.key = sp.activator + "|" + sp.reference + "|" + sp.khz + "|" + sp.mode;
        all.push_back(std::move(sp));
    }
    return all;
}

#pragma mark - The hunt's controls, kept in step

// How many filters are on, for the Filters button while they are hidden: each tick in force, Needed, the mode, the Submode, the band.
static NSInteger filtersOn() {
    adif::hunt::Hunt h = hunt::current();
    unsigned ticks = adif::hunt::ticksInForce(h, hunt::context());
    NSInteger n = 0;
    for (unsigned t : adif::hunt::kTicks) n += (ticks & t) ? 1 : 0;
    n += h.needed != adif::hunt::Needed::All;
    n += hunt::modeGroup() >= 0;
    n += !spots.submodeChosen.empty();
    n += !hunt::band().empty();
    return n;
}

// The controls as the hunt is (it changes here, on the Map, or from the Activation view's toolbar): the ticks, Park-to-Park only
// while an activation runs, Needed and the mode.
static void syncControls() {
    if (!spots.w) return;
    adif::hunt::Hunt h = hunt::current();
    bool activating = hunt::context().activating;
    for (auto &[tick, box] : spots.ticks) {
        box.state = (h.ticks & tick) ? NSControlStateValueOn : NSControlStateValueOff;
        if (tick == adif::hunt::kParkToPark) box.enabled = activating;
    }
    spots.needed.selectedSegment = (NSInteger)h.needed;
    [spots.mode selectItemAtIndex:hunt::modeGroup() + 1];
    spots.w.filtersOn = filtersOn();
}

static void ticked() {
    unsigned ticks = 0;
    for (auto &[tick, box] : spots.ticks)
        if (box.state == NSControlStateValueOn) ticks |= tick;
    hunt::setTicks(ticks);
}

#pragma mark - The band strip

// The strip where the panel is wide enough for every band on one line, else the same bands as a menu. The strip never widens the
// panel (its compression resistance, in open()): in a frame of the console, that would put the panel's right side past the screen.
static void fitBands() {
    const CGFloat room = NSWidth(spots.bands.superview.bounds);
    if (room < 1) return;
    const BOOL narrow = spots.bands.fittingSize.width > room;
    if (spots.bands.hidden != narrow) spots.bands.hidden = narrow;
    if (spots.bandMenu.hidden == narrow) spots.bandMenu.hidden = !narrow;
}

// Every band the hunt has spots on, with how many in brackets ("40m (2)"), after "All" and its count; the band chosen kept there
// with none.
static void fillBands(const std::vector<std::pair<std::string, size_t>> &counts, size_t total) {
    std::string chosen = hunt::band();
    std::vector<std::string> bands = {""}, labels = {trf("All ({n})", {{"n", std::to_string(total)}})};
    bool has = chosen.empty();
    for (const auto &[band, n] : counts) {
        bands.push_back(band);
        labels.push_back(band + " (" + std::to_string(n) + ")");
        has = has || adif::equalsNoCase(band, chosen);
    }
    if (!has) bands.push_back(chosen), labels.push_back(chosen + " (0)");
    NSSegmentedControl *g = spots.bands;
    if (g.segmentCount != (NSInteger)labels.size()) g.segmentCount = (NSInteger)labels.size();
    for (size_t i = 0; i < labels.size(); ++i) {
        [g setLabel:ADIFString(labels[i]) forSegment:(NSInteger)i];
        [g setWidth:0 forSegment:(NSInteger)i];
        if (adif::equalsNoCase(bands[i], chosen)) g.selectedSegment = (NSInteger)i;
    }
    spots.strip = bands;
    [spots.bandMenu removeAllItems];
    for (const std::string &l : labels) [spots.bandMenu.menu addItemWithTitle:ADIFString(l) action:nil keyEquivalent:@""];
    [spots.bandMenu selectItemAtIndex:g.selectedSegment];
    fitBands();
}

// The Submode: "Any", then each mode the group's spots on the band carry, with how many ("FT8 (12)"); the one chosen kept there with
// none. Dimmed under All modes, where it isn't applied.
static void fillSubmodes(const std::map<std::string, size_t> &counts, bool group) {
    std::vector<std::string> modes = {""};
    NSMutableArray<NSString *> *titles = [NSMutableArray arrayWithObject:T(@"Any##submode")];
    bool has = spots.submodeChosen.empty();
    for (const auto &[mode, n] : counts) {
        modes.push_back(mode);
        [titles addObject:ADIFString(mode + " (" + std::to_string(n) + ")")];
        has = has || mode == spots.submodeChosen;
    }
    if (!has) modes.push_back(spots.submodeChosen), [titles addObject:ADIFString(spots.submodeChosen + " (0)")];
    NSPopUpButton *p = spots.submode;
    if (modes != spots.submodes || p.numberOfItems != (NSInteger)titles.count) {
        [p removeAllItems];
        for (NSString *t in titles) [p.menu addItemWithTitle:t action:nil keyEquivalent:@""];
    } else {
        for (NSInteger i = 0; i < (NSInteger)titles.count; ++i) [p itemAtIndex:i].title = titles[(NSUInteger)i];
    }
    spots.submodes = modes;
    auto at = std::find(modes.begin(), modes.end(), spots.submodeChosen);
    [p selectItemAtIndex:at == modes.end() ? 0 : (NSInteger)(at - modes.begin())];
    p.enabled = group;
}

#pragma mark - The columns

// Every column the panel has, in the columns menu's order.
static const std::vector<ADIFRecordsColumn> &allColumns() {
    static const std::vector<ADIFRecordsColumn> all = {
        {"age", "Age", 60},         {"call", "Call", 90},          {"khz", "kHz", 70},       {"mode", "Mode", 50},
        {"submode", "Submode", 64}, {"what", "What", 240},         {"needed", "Needed", 84}, {"dist", "Distance", 76},
        {"brg", "Bearing", 56},     {"country", "Country", 130},   {"grid", "Grid", 60},     {"cq", "CQ Zone", 60},
        {"itu", "ITU Zone", 60},    {"spotter", "Spotter", 90},    {"source", "Source", 86}, {"comments", "Comments", 200}};
    return all;
}
// The columns shown until you choose others (Reset Columns brings them back).
static const std::vector<std::string> kFirstColumns = {"age", "call", "khz", "mode", "what", "needed", "dist", "brg", "source", "comments"};

// The columns shown, by id, in their order as you left them (spotsColumns; an id this version lacks skipped), else the first ones.
static std::vector<std::string> shownColumns() {
    std::vector<std::string> out;
    const std::string list = settings::spotsColumns.get();
    for (size_t i = 0; i < list.size();) {
        size_t comma = list.find(',', i);
        std::string id = list.substr(i, comma == std::string::npos ? std::string::npos : comma - i);
        bool known = std::any_of(allColumns().begin(), allColumns().end(), [&](const ADIFRecordsColumn &c) { return c.ident == id; });
        if (known && std::find(out.begin(), out.end(), id) == out.end()) out.push_back(id);
        if (comma == std::string::npos) break;
        i = comma + 1;
    }
    return out.empty() ? kFirstColumns : out;
}

// The columns kept, in order: nothing kept while they are the first ones.
static void keepColumns(const std::vector<std::string> &ids) {
    std::string list;
    for (const std::string &id : ids) list += (list.empty() ? "" : ",") + id;
    settings::spotsColumns.set(ids == kFirstColumns ? "" : list);
}

// The table's columns as kept; its rows come with the next spotsShow.
static void applyColumns() {
    spots.columns = shownColumns();
    std::vector<ADIFRecordsColumn> cols;
    for (const std::string &id : spots.columns)
        for (const ADIFRecordsColumn &c : allColumns())
            if (c.ident == id) cols.push_back(c);
    [spots.w.table setColumns:cols checkboxes:NO sortable:YES];
}

#pragma mark - The table and its summary

// What a spot is: its reference and the reference's name, else its station's DXCC entity.
static std::string whatOf(const Spot &sp, const adif::SpotStatus &st) {
    if (!sp.reference.empty()) return sp.reference + (sp.park.empty() ? "" : " " + sp.park);
    return st.entity;
}

// The SUBMODE Use in New QSO would write (USB or LSB for SSB, FT4 under MFSK); "" for a mode with none.
static std::string submodeOf(const Spot &sp) {
    for (const auto &[field, value] : adif::spotQsoFields(sp))
        if (field == "SUBMODE") return value;
    return "";
}

// A zone as its column says it: "≈ 5" for the country data's guess (an entity that spans several zones); "" unknown.
static std::string zoneText(int zone, bool sure) { return zone ? std::string(sure ? "" : "\u2248 ") + std::to_string(zone) : ""; }

void spotsShow() {
    if (!spots.w) return;
    const adif::hunt::Hunt h = hunt::current();
    const adif::hunt::Context &c = hunt::context();
    const long long now = (long long)std::time(nullptr);
    // The sites' spots and the feeds', one each station and band.
    std::vector<Spot> all = spots.pota.spots;
    all.insert(all.end(), spots.wwff.spots.begin(), spots.wwff.spots.end());
    for (const Spot &sp : spotfeeds::spots().spots())
        if (!sp.heardMe && !sp.hearer && sp.epoch >= now - kFeedAge) all.push_back(sp);
    all = adif::hunt::merged(all);
    // What the hunt keeps, then the band and the mode chosen.
    std::vector<std::string> watch = adif::watchList(settings::mapWatch.get());
    std::vector<Spot> hunted;
    std::vector<adif::SpotStatus> status;
    for (Spot &sp : all) {
        adif::SpotStatus st = adif::spotStatus(*c.worked, sp, c.countries);
        bool watched = !adif::watchedFor(watch, sp, st.entity).empty();
        if (!adif::hunt::keeps(h, sp, st, c, watched)) continue;
        hunted.push_back(std::move(sp));
        status.push_back(std::move(st));
    }
    fillBands(adif::hunt::bandCounts(hunted), hunted.size());
    const std::string band = hunt::band();
    const int group = hunt::modeGroup();
    if (group != spots.submodeGroup) spots.submodeChosen.clear(), spots.submodeGroup = group;  // another group: Any again
    std::map<std::string, size_t> submodes;  // the modes the group's spots on the band carry
    std::vector<Spot> shown;
    std::vector<adif::SpotStatus> shownStatus;
    std::vector<adif::hunt::Mark> marks;
    for (size_t i = 0; i < hunted.size(); ++i) {
        const Spot &sp = hunted[i];
        if (!band.empty() && !adif::equalsNoCase(sp.band, band)) continue;
        if (group >= 0 && (sp.mode.empty() || adif::modeGroup(sp.mode) != group)) continue;
        const std::string mode = upper(sp.mode);
        if (group >= 0 && !mode.empty()) ++submodes[mode];
        if (group >= 0 && !spots.submodeChosen.empty() && mode != spots.submodeChosen) continue;
        marks.push_back(adif::hunt::mark(sp, status[i], c));
        shown.push_back(sp);
        shownStatus.push_back(status[i]);
    }
    // A row each, in the hunt's order.
    double hlat = 0, hlon = 0;
    std::string home = hunt::homeGrid();
    bool hasHome = !home.empty() && adif::gridToLatLon(home, &hlat, &hlon);
    bool miles = settings::mapListUnits.get() == "mi";
    fillSubmodes(submodes, group >= 0);
    std::vector<std::vector<std::string>> rows;
    std::vector<int> sev;
    std::vector<std::string> keys, calls;
    std::vector<hunt::Placed> placed;  // where each row's station is, for the Static Map
    spots.rows.clear();
    const bool zones =
        std::any_of(spots.columns.begin(), spots.columns.end(), [](const std::string &id) { return id == "cq" || id == "itu"; });
    for (size_t i : adif::hunt::order(h, c, shown, marks)) {
        const Spot &sp = shown[i];
        const adif::hunt::Mark &m = marks[i];
        std::string dist, brg;
        const adif::SpotPlace at = adif::spotPlace(sp, c.countries);
        if (at.ok) placed.push_back({sp.activator, at.lat, at.lon, m.needed()});
        if (hasHome && at.ok) {
            const double km = adif::greatCircleKm(hlat, hlon, at.lat, at.lon);
            dist = std::string(at.exact || !sp.grid.empty() ? "" : "\u2248 ") + adif::distanceText(km, miles);
            char b[16];
            std::snprintf(b, sizeof b, "%.0f\u00B0", adif::initialBearing(hlat, hlon, at.lat, at.lon));
            brg = b;
        }
        std::string age = sp.epoch > 0 && now - sp.epoch < 3600 ? adif::spotAge(sp.epoch, now) : sp.time;
        const adif::hunt::Zones z = zones ? adif::hunt::zonesOf(sp, c.countries) : adif::hunt::Zones();
        std::vector<std::string> row;
        for (const std::string &id : spots.columns)
            row.push_back(id == "age"       ? age
                          : id == "call"    ? sp.activator
                          : id == "khz"     ? sp.khz
                          : id == "mode"    ? sp.mode
                          : id == "submode" ? submodeOf(sp)
                          : id == "what"    ? whatOf(sp, shownStatus[i])
                          : id == "needed"  ? adif::hunt::markText(m, sp)
                          : id == "dist"    ? dist
                          : id == "brg"     ? brg
                          : id == "country" ? shownStatus[i].entity
                          : id == "grid"    ? sp.grid
                          : id == "cq"      ? zoneText(z.cq, z.cqSure)
                          : id == "itu"     ? zoneText(z.itu, z.ituSure)
                          : id == "spotter" ? sp.spotter
                          : id == "source"  ? tr(adif::spotSourceName(sp.source))
                          : id == "comments" ? sp.comments
                                             : "");
        rows.push_back(std::move(row));
        sev.push_back(m.needed() ? 3 : m.kind == adif::hunt::Mark::Today ? 0 : -1);
        keys.push_back(adif::lookupCall(sp.activator) + "|" + sp.band);
        calls.push_back(sp.activator);
        spots.rows.push_back(sp);
    }
    spots.choosing = true;  // the selection kept by key: not a choice of yours
    [spots.w.table setRows:rows severities:sev keys:keys ticks:ui::kNoTicks keepTicks:NO];
    spots.choosing = false;
    spots.use.enabled = [spots.w.table selectedRows].size() == 1;
    hunt::setShown("spots", calls, std::move(placed));
    spots.w.filtersOn = filtersOn();
    // The summary: how many, from when; then what failed. In the one window's status bar, condensed, the whole on pointing at it or
    // clicking it; in its own window, its status line.
    std::string brief, full;
    bool loading = spots.pota.loading || spots.wwff.loading;
    if (spots.fetched.empty() && loading) brief = tr("Spots: fetching…"), full = tr("Fetching spots…");
    else if (!spots.fetched.empty()) {
        std::string count = rows.size() == all.size() ? plural(rows.size(), "spot")
                                                      : trf("{spots} of {all}", {{"spots", plural(rows.size(), "spot")},
                                                                                {"all", std::to_string(all.size())}});
        brief = rows.size() == all.size()
                    ? trf("Spots: {n} · {time} UTC", {{"n", std::to_string(rows.size())}, {"time", spots.fetched}})
                    : trf("Spots: {shown} of {all} · {time} UTC",
                          {{"shown", std::to_string(rows.size())}, {"all", std::to_string(all.size())}, {"time", spots.fetched}});
        full = trf("{count} at {time} UTC, from pota.app, spots.wwff.co and the spot sources turned on in Settings (refreshed every "
                   "minute).",
                   {{"count", count}, {"time", spots.fetched}});
    }
    int severity = -1;
    for (const auto &[site, s] : {std::make_pair("pota.app", &spots.pota), std::make_pair("spots.wwff.co", &spots.wwff)})
        if (!s->error.empty()) {
            full += (full.empty() ? "" : " ") + trf("{site} did not answer: {why}", {{"site", site}, {"why", s->error}});
            if (severity < 2) brief += (brief.empty() ? "" : " · ") + trf("{site} did not answer", {{"site", site}});
            severity = 2;
        }
    // Newer news than what the status line says (a spot copied, a site not answering): the summary in its place, as before.
    if (brief != spots.brief) [spots.w setStatus:@"" severity:-1];
    spots.brief = brief;
    [spots.w setSummary:ADIFString(brief) full:ADIFString(full) severity:severity];
}

#pragma mark - Fetching

// POTA's and WWFF's own sites, each one request at a time: an answer to an earlier request is dropped.
static void siteFetch(bool wwff) {
    Site &site = wwff ? spots.wwff : spots.pota;
    if (site.loading) return;
    site.loading = true;
    unsigned mine = ++site.asked;
    auto received = ^(NSArray<NSDictionary *> *list, NSString *error) {
        Site &s = wwff ? spots.wwff : spots.pota;
        if (mine != s.asked) return;
        s.loading = false;
        if (error) s.error = ADIFStd(error);
        else {
            s.error.clear();
            s.spots = wwff ? wwffSpots(list) : potaSpots(list);
            spots.fetched = utcNow("%H:%M");
        }
        spotsShow();
    };
    if (wwff) ADIFFetchWwffSpots(received);
    else ADIFFetchPotaSpots(received);
}

static void spotsFetch() {
    siteFetch(false);
    siteFetch(true);
    if (spots.fetched.empty()) spotsShow();
}

#pragma mark - A spot used or chosen

// The status line, said to VoiceOver too: a spot gone to New QSO happens where VoiceOver isn't.
static void spotsSay(NSString *text, int severity) {
    [spots.w setStatus:text severity:severity];
    [spots.w announce:T(text)];
}

static void spotsUse(NSInteger row) {
    if (row < 0 || (size_t)row >= spots.rows.size() || !spots.handler) return;
    const Spot &sp = spots.rows[(size_t)row];
    spots.handler(adif::spotQsoFields(sp));
    std::string at = sp.reference.empty() ? "" : " " + trf("at {ref}", {{"ref", sp.reference}});
    spotsSay(ADIFString(trf("Copied {call}{at} ({khz} kHz {mode}) to New QSO.",
                            {{"call", sp.activator}, {"at", at}, {"khz", sp.khz}, {"mode", sp.mode}})),
             -1);
}

static void chosen() {
    std::vector<NSInteger> sel = [spots.w.table selectedRows];
    spots.use.enabled = sel.size() == 1;
    hunt::setChosen(sel.size() == 1 && (size_t)sel[0] < spots.rows.size() ? spots.rows[(size_t)sel[0]].activator : "");
    if (spots.choosing || sel.size() != 1 || (size_t)sel[0] >= spots.rows.size() || !spots.chooser) return;
    const Spot &sp = spots.rows[(size_t)sel[0]];
    spots.chooser(sp.activator, sp.band);
}

// Its "Log:" line: in its own window only, as the one window's status bar names the log.
static void showTarget() { [spots.w setTarget:spots.host.place == ADIFPanelPlaceConsole ? @"" : logLine()]; }

// Shown or hidden: the feeds wanted while it shows, and the stations it shows told while it does.
static void shownChanged() {
    bool on = spots.host.shown;
    spotfeeds::setPanelWanted(on);
    if (!on) hunt::setShown("spots", {}), hunt::setChosen("");
    showTarget();
}

#pragma mark - The menus

// The headings' menu, as it opens: a tick for each column (at least one stays), Reset Columns, and the filters and buttons shown.
static void fillHeaderMenu() {
    NSMenu *menu = spots.headerMenu;
    [menu removeAllItems];
    const std::vector<std::string> shown = shownColumns();
    for (const ADIFRecordsColumn &c : allColumns()) {
        NSMenuItem *item = [menu addItemWithTitle:T(ADIFString(c.title)) action:nil keyEquivalent:@""];
        item.identifier = [@"spots.columns." stringByAppendingString:ADIFString(c.ident)];
        item.state = std::find(shown.begin(), shown.end(), c.ident) != shown.end() ? NSControlStateValueOn : NSControlStateValueOff;
        const std::string id = c.ident;
        ADIFBlockMenuItem(item, ^{
            std::vector<std::string> now = shownColumns();
            auto it = std::find(now.begin(), now.end(), id);
            if (it != now.end()) {
                if (now.size() > 1) now.erase(it);
            } else {
                // After the nearest column shown that comes before it in the menu, else first.
                size_t at = 0;
                for (const ADIFRecordsColumn &before : allColumns()) {
                    if (before.ident == id) break;
                    auto b = std::find(now.begin(), now.end(), before.ident);
                    if (b != now.end()) at = (size_t)(b - now.begin()) + 1;
                }
                now.insert(now.begin() + (std::ptrdiff_t)at, id);
            }
            keepColumns(now);
            applyColumns();
            spotsShow();
        });
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *reset = [menu addItemWithTitle:T(@"Reset Columns") action:nil keyEquivalent:@""];
    reset.identifier = @"spots.columns.reset";
    ADIFBlockMenuItem(reset, ^{
        settings::spotsColumns.set("");
        [spots.w.table setColumns:{} checkboxes:NO sortable:YES];  // the order dragged forgotten too, and the widths
        applyColumns();
        spotsShow();
    });
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[spots.w filtersMenuItem]];
    [menu addItem:[spots.w buttonsMenuItem]];
}

// The rows' menu, as it opens: Use in New QSO for the row chosen, Refresh, and the filters and buttons shown (the buttons' commands
// stay here while they are hidden).
static void fillRowMenu() {
    NSMenu *menu = spots.rowMenu;
    [menu removeAllItems];
    std::vector<NSInteger> sel = [spots.w.table selectedRows];
    NSMenuItem *use = [menu addItemWithTitle:T(@"Use in New QSO") action:nil keyEquivalent:@""];
    use.identifier = @"spots.row.use";
    ADIFBlockMenuItem(use, ^{
        std::vector<NSInteger> now = [spots.w.table selectedRows];
        if (now.size() == 1) spotsUse(now[0]);
    });
    use.enabled = sel.size() == 1;
    NSMenuItem *refresh = [menu addItemWithTitle:T(@"Refresh") action:nil keyEquivalent:@""];
    refresh.identifier = @"spots.row.refresh";
    ADIFBlockMenuItem(refresh, ^{ spotsFetch(); });
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[spots.w filtersMenuItem]];
    [menu addItem:[spots.w buttonsMenuItem]];
}

}  // namespace activationsspots::internal

using namespace activationsspots::internal;

#pragma mark - The calls ActivationsSpots.h declares

namespace activationsspots {

void open() {
    if (!spots.w) {
        // A normal window, not a floating panel: its filters are typed in.
        const NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                        NSWindowStyleMaskMiniaturizable;
        NSWindow<ADIFWindowHost> *window =
            windowing::makeHost(adif::layout::kSpots, windowing::HostKind::Window, NSMakeRect(0, 0, 1060, 560), style, nil, nil);
        window.tabbingMode = NSWindowTabbingModeDisallowed;
        ADIFToolPane *w = [[ADIFToolPane alloc] initWithSize:NSMakeSize(1060, 560) headline:NO];
        spots.host = windowing::hostContent(window, w);  // titled by its entry
        w.onClosePressed = ^{ [spots.host hide]; };  // in the console, its frame closes
        spots.host.closeButton = w.closeButton;
        spots.w = w;
        // The search first, which always shows; the Filters button beside it hides or shows the rows under it; the ⓘ holds the help.
        spots.search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        spots.search.placeholderString = T(@"Filter: call, park, country…");
        spots.search.sendsSearchStringImmediately = YES;
        [spots.search.widthAnchor constraintEqualToConstant:200].active = YES;
        ADIFOnAction(spots.search, ^{ [spots.w.table setFilter:spots.search.stringValue]; });
        w.filtersButton.identifier = @"spots.filters";
        w.helpButton.identifier = @"spots.help";
        ((ADIFInfoButton *)w.helpButton).about = T(@"the Spots panel");
        [w setHelp:T(@"Double-click one, or select it and Use in New QSO; choosing one shows it on the Map. Green: something you need (a "
                     @"new DXCC entity, zone, park, grid, band or mode); blue: worked today on its band.")];
        [w addOptionRow:@[ spots.search, w.filtersButton, w.helpButton ]];
        // The hunt: a box each tick.
        NSTextField *huntLabel = [NSTextField labelWithString:T(@"Hunt:")];
        NSMutableArray<NSView *> *huntRow = [NSMutableArray arrayWithObject:huntLabel];
        NSDictionary<NSNumber *, NSString *> *tips = @{
            @(adif::hunt::kDx) : T(@"DX cluster spots of stations outside your DXCC entity (Settings, Your Station)"),
            @(adif::hunt::kPota) : T(@"Parks on the Air activators"),
            @(adif::hunt::kWwff) : T(@"World Wide Flora & Fauna activators"),
            @(adif::hunt::kGrids) : T(@"Stations in a grid square you haven't worked, where the spot says the grid"),
            @(adif::hunt::kCqZones) : T(@"Stations in a CQ zone you haven't worked: from the spot's grid, else its DXCC entity's zone "
                                        @"(an entity that spans several zones counts only with a grid)"),
            @(adif::hunt::kItuZones) : T(@"Stations in an ITU zone you haven't worked: from the spot's grid, else its DXCC entity's zone "
                                         @"(an entity that spans several zones counts only with a grid)"),
            @(adif::hunt::kParkToPark) :
                T(@"Other parks' activators, the parks you haven't hunted first: while your activation runs (Start Activation…)"),
            @(adif::hunt::kWatch) : T(@"The calls, references and DXCC entities on your watch list (Watch List… in the Map's Spots)"),
        };
        static NSString *const kIds[] = {@"spots.hunt.dx",       @"spots.hunt.pota",     @"spots.hunt.wwff", @"spots.hunt.grids",
                                         @"spots.hunt.cqzones",  @"spots.hunt.ituzones", @"spots.hunt.p2p",  @"spots.hunt.watch"};
        static_assert(std::size(kIds) == std::size(adif::hunt::kTicks), "an id for each tick");
        size_t k = 0;
        for (unsigned tick : adif::hunt::kTicks) {
            NSButton *box = ADIFCheckbox(@(adif::hunt::tickName(tick)), NO);
            box.identifier = kIds[k++];
            box.toolTip = tips[@(tick)];
            ADIFOnAction(box, ^{ ticked(); });
            spots.ticks.emplace_back(tick, box);
            [huntRow addObject:box];
        }
        huntLabel.toolTip = T(@"What you are looking for: any number ticked, a spot shows if it matches one; none ticked, every spot. "
                              @"The Map's On the Air shows the same");
        NSView *huntFilters = [w addOptionRow:huntRow];
        // Needed, the mode and the Submode.
        spots.needed = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"All"), T(@"Needed first"), T(@"Needed only") ]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:nil
                                                               action:nil];
        spots.needed.identifier = @"spots.hunt.needed";
        spots.needed.toolTip = T(@"Every spot the hunt keeps; the ones you need first (a new DXCC entity, zone, park or grid, then a new "
                                 @"band, then a new mode); or only those");
        ADIFOnAction(spots.needed, ^{ hunt::setNeeded((adif::hunt::Needed)std::clamp<NSInteger>(spots.needed.selectedSegment, 0, 2)); });
        spots.mode = ADIFPopup(@[ @"All modes", @"CW", @"Phone", @"Data" ]);
        spots.mode.identifier = @"spots.mode";
        spots.mode.toolTip = T(@"The spots in one mode group; the Activation view's CW, Phone and Data set it too");
        ADIFOnAction(spots.mode, ^{ hunt::setModeGroup((int)spots.mode.indexOfSelectedItem - 1); });
        spots.submode = ADIFPopup(@[ @"Any##submode" ]);
        spots.submode.identifier = @"spots.submode";
        spots.submode.toolTip = T(@"One mode of the group: the modes its spots carry now, with how many (dimmed under All modes)");
        spots.submode.enabled = NO;
        ADIFOnAction(spots.submode, ^{
            NSInteger i = spots.submode.indexOfSelectedItem;
            spots.submodeChosen = i > 0 && (size_t)i < spots.submodes.size() ? spots.submodes[(size_t)i] : "";
            spotsShow();
        });
        NSView *modeFilters = [w addOptionRow:@[ spots.needed, spots.mode, spots.submode ]];
        // The band strip.
        spots.bands = [NSSegmentedControl segmentedControlWithLabels:@[ @"" ]
                                                        trackingMode:NSSegmentSwitchTrackingSelectOne
                                                              target:nil
                                                              action:nil];
        spots.bands.identifier = @"spots.bands";
        spots.bands.toolTip = T(@"How many spots the hunt has on each band: click one to show only it, All for every band (the Map's band "
                                @"filter follows)");
        ADIFOnAction(spots.bands, ^{
            NSInteger i = spots.bands.selectedSegment;
            if (i >= 0 && (size_t)i < spots.strip.size()) hunt::setBand(spots.strip[(size_t)i]);
        });
        [spots.bands setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];  // fitBands
        spots.bandMenu = ADIFPopup(@[]);
        spots.bandMenu.identifier = @"spots.bandmenu";
        spots.bandMenu.toolTip = spots.bands.toolTip;
        spots.bandMenu.accessibilityLabel = T(@"Band");
        spots.bandMenu.hidden = YES;
        ADIFOnAction(spots.bandMenu, ^{
            NSInteger i = spots.bandMenu.indexOfSelectedItem;
            if (i >= 0 && (size_t)i < spots.strip.size()) hunt::setBand(spots.strip[(size_t)i]);
        });
        NSView *bandFilters = [w addOptionRow:@[ spots.bands, spots.bandMenu ]];
        bandFilters.postsFrameChangedNotifications = YES;
        ui::observe(NSViewFrameDidChangeNotification, bandFilters, nil, ^(NSNotification *) { fitBands(); });
        w.filterRows = @[ huntFilters, modeFilters, bandFilters ];
        w.filtersShown = !settings::spotsFiltersHidden.get();
        w.onFiltersShown = ^(BOOL on) { settings::spotsFiltersHidden.set(!on); };
        applyColumns();
        // A heading dragged: the order kept as it shows (the rows keep the order the table was given, until the next applyColumns).
        w.table.onColumnsMoved = ^{
            std::vector<std::string> now;
            for (size_t i : [spots.w.table columnOrder])
                if (i < spots.columns.size()) now.push_back(spots.columns[i]);
            keepColumns(now);
        };
        spots.headerMenu = [[NSMenu alloc] initWithTitle:T(@"Columns")];
        spots.headerMenu.autoenablesItems = NO;
        [w.table setHeaderMenu:spots.headerMenu];
        w.table.onHeaderMenuOpen = ^(NSInteger) { fillHeaderMenu(); };
        spots.rowMenu = [[NSMenu alloc] initWithTitle:T(@"Spots")];
        spots.rowMenu.autoenablesItems = NO;
        [w.table setRowMenu:spots.rowMenu];
        w.table.onRowMenuOpen = ^(NSInteger) { fillRowMenu(); };
        w.table.onActivateRow = ^(NSInteger row) { spotsUse(row); };
        w.table.onSelectionChanged = ^{ chosen(); };
        [w addButton:@"Refresh" trailing:NO action:^{ spotsFetch(); }];
        spots.use = [w addButton:@"Use in New QSO" trailing:YES action:^{
            std::vector<NSInteger> sel = [spots.w.table selectedRows];
            if (sel.size() == 1) spotsUse(sel[0]);
        }];
        spots.use.enabled = NO;
        [w setDefaultButton:spots.use];
        w.buttonsShown = !settings::spotsButtonsHidden.get();
        w.onButtonsShown = ^(BOOL on) { settings::spotsButtonsHidden.set(!on); };
        spots.timer = ui::every(60, nil, ^(NSTimer *t) {
            if (shown()) spotsFetch();  // in the console too: asked through its host
        }, ui::TimerModes::Common);
        ui::observe(ADIFHuntChangedNotification, nil, nil, ^(NSNotification *) {
            syncControls();
            if (shown()) spotsShow();
        });
        ui::observe(ADIFSpotsChangedNotification, nil, nil, ^(NSNotification *) {
            if (shown()) spotsShow();
        });
        ui::observe(ADIFPanelShownNotification, nil, nil, ^(NSNotification *) { shownChanged(); });
        // An activation started or finished (Park-to-Park), the watch list, your station, the units: marked again.
        settings::observe({&settings::activationActive.spec, &settings::mapWatch.spec, &settings::stationCall.spec,
                           &settings::stationGrid.spec, &settings::mapListUnits.spec},
                          nil, ^(NSNotification *) {
                              syncControls();
                              if (shown()) spotsShow();
                          });
    }
    [spots.host show];
    syncControls();
    shownChanged();
    spotsFetch();
    ADIFPanelShownChanged();
}

void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields)) { spots.handler = handler; }

void setChooseHandler(void (^handler)(const std::string &call, const std::string &band)) { spots.chooser = handler; }

void chooseStation(const std::string &call, const std::string &band) {
    if (!shown()) return;
    std::string key = adif::lookupCall(call);
    for (size_t i = 0; i < spots.rows.size(); ++i)
        if (adif::lookupCall(spots.rows[i].activator) == key && (band.empty() || adif::equalsNoCase(spots.rows[i].band, band))) {
            spots.choosing = true;
            [spots.w.table selectRow:(NSInteger)i];
            spots.choosing = false;
            spots.use.enabled = YES;
            return;
        }
}

bool shown() { return spots.host.shown; }

void toggle() {
    if (!shown()) return open();
    [spots.host hide];  // in the console, its frame closes
    shownChanged();
    ADIFPanelShownChanged();
}

void documentChanged() {
    if (!shown()) return;  // in the console too: asked through its host
    showTarget();  // the log the marks are worked out from
    spotsShow();
}

void addCommands(NSMenu *menu, bool inFrame) {
    if (!spots.w || !inFrame) return;
    if (NSMenuItem *filters = [spots.w filtersMenuItem]) [menu addItem:filters];
    [menu addItem:[spots.w buttonsMenuItem]];
}

}  // namespace activationsspots
