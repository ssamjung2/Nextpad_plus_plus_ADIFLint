// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Spots panel: see ActivationsSpots.h. Its parts: the state of the panel, POTA's and WWFF's spots read, the hunt's controls
// kept in step, the band strip, the table and its status line, fetching, a spot used or chosen, and the calls ActivationsSpots.h
// declares, open() making the panel.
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
#import "UI/RecordsTable.h"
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
    NSPopUpButton *mode = nil;
    NSSegmentedControl *needed = nil, *bands = nil;
    std::vector<std::pair<unsigned, NSButton *>> ticks;  // each hunt tick's box
    NSButton *use = nil;
    Site pota, wwff;
    std::string fetched;            // UTC time of the last good fetch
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
}

static void ticked() {
    unsigned ticks = 0;
    for (auto &[tick, box] : spots.ticks)
        if (box.state == NSControlStateValueOn) ticks |= tick;
    hunt::setTicks(ticks);
}

#pragma mark - The band strip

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
}

#pragma mark - The table and its status line

// What a spot is: its reference and the reference's name, else its station's DXCC entity.
static std::string whatOf(const Spot &sp, const adif::SpotStatus &st) {
    if (!sp.reference.empty()) return sp.reference + (sp.park.empty() ? "" : " " + sp.park);
    return st.entity;
}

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
    std::vector<Spot> shown;
    std::vector<adif::SpotStatus> shownStatus;
    std::vector<adif::hunt::Mark> marks;
    for (size_t i = 0; i < hunted.size(); ++i) {
        const Spot &sp = hunted[i];
        if (!band.empty() && !adif::equalsNoCase(sp.band, band)) continue;
        if (group >= 0 && (sp.mode.empty() || adif::modeGroup(sp.mode) != group)) continue;
        marks.push_back(adif::hunt::mark(sp, status[i], c));
        shown.push_back(sp);
        shownStatus.push_back(status[i]);
    }
    // A row each, in the hunt's order.
    double hlat = 0, hlon = 0;
    std::string home = hunt::homeGrid();
    bool hasHome = !home.empty() && adif::gridToLatLon(home, &hlat, &hlon);
    bool miles = settings::mapListUnits.get() == "mi";
    std::vector<std::vector<std::string>> rows;
    std::vector<int> sev;
    std::vector<std::string> keys, calls;
    spots.rows.clear();
    for (size_t i : adif::hunt::order(h, c, shown, marks)) {
        const Spot &sp = shown[i];
        const adif::hunt::Mark &m = marks[i];
        std::string dist, brg;
        if (adif::SpotPlace at = adif::spotPlace(sp, c.countries); hasHome && at.ok) {
            const double km = adif::greatCircleKm(hlat, hlon, at.lat, at.lon);
            dist = std::string(at.exact || !sp.grid.empty() ? "" : "\u2248 ") + adif::distanceText(km, miles);
            char b[16];
            std::snprintf(b, sizeof b, "%.0f\u00B0", adif::initialBearing(hlat, hlon, at.lat, at.lon));
            brg = b;
        }
        std::string age = sp.epoch > 0 && now - sp.epoch < 3600 ? adif::spotAge(sp.epoch, now) : sp.time;
        rows.push_back({age, sp.activator, sp.khz, sp.mode, whatOf(sp, shownStatus[i]), adif::hunt::markText(m, sp), dist, brg,
                        tr(adif::spotSourceName(sp.source)), sp.comments});
        sev.push_back(m.needed() ? 3 : m.kind == adif::hunt::Mark::Today ? 0 : -1);
        keys.push_back(adif::lookupCall(sp.activator) + "|" + sp.band);
        calls.push_back(sp.activator);
        spots.rows.push_back(sp);
    }
    spots.choosing = true;  // the selection kept by key: not a choice of yours
    [spots.w.table setRows:rows severities:sev keys:keys ticks:ui::kNoTicks keepTicks:NO];
    spots.choosing = false;
    spots.use.enabled = [spots.w.table selectedRows].size() == 1;
    hunt::setShown("spots", calls);
    // The status line: how many, from when; then what failed.
    std::string text;
    bool loading = spots.pota.loading || spots.wwff.loading;
    if (spots.fetched.empty() && loading) text = tr("Fetching spots…");
    else if (!spots.fetched.empty()) {
        std::string count = rows.size() == all.size() ? plural(rows.size(), "spot")
                                                      : trf("{spots} of {all}", {{"spots", plural(rows.size(), "spot")},
                                                                                {"all", std::to_string(all.size())}});
        text = trf("{count} at {time} UTC, from pota.app, spots.wwff.co and the spot sources turned on in Settings (refreshed every "
                   "minute).",
                   {{"count", count}, {"time", spots.fetched}}) +
               " " +
               tr("Double-click one, or select it and Use in New QSO; choosing one shows it on the Map. Green: something you need (a new "
                  "DXCC entity, park, grid, band or mode); blue: worked today on its band.");
    }
    int severity = -1;
    for (const auto &[site, s] : {std::make_pair("pota.app", &spots.pota), std::make_pair("spots.wwff.co", &spots.wwff)})
        if (!s->error.empty()) {
            text += (text.empty() ? "" : " ") + trf("{site} did not answer: {why}", {{"site", site}, {"why", s->error}});
            severity = 2;
        }
    if (!text.empty()) [spots.w setStatus:ADIFString(text) severity:severity];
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
    if (spots.choosing || sel.size() != 1 || (size_t)sel[0] >= spots.rows.size() || !spots.chooser) return;
    const Spot &sp = spots.rows[(size_t)sel[0]];
    spots.chooser(sp.activator, sp.band);
}

// Shown or hidden: the feeds wanted while it shows, and the stations it shows told while it does.
static void shownChanged() {
    bool on = spots.host.shown;
    spotfeeds::setPanelWanted(on);
    if (!on) hunt::setShown("spots", {});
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
        // The hunt: a box each tick.
        NSTextField *huntLabel = [NSTextField labelWithString:T(@"Hunt:")];
        NSMutableArray<NSView *> *huntRow = [NSMutableArray arrayWithObject:huntLabel];
        NSDictionary<NSNumber *, NSString *> *tips = @{
            @(adif::hunt::kDx) : T(@"DX cluster spots of stations outside your DXCC entity (Settings, Your Station)"),
            @(adif::hunt::kPota) : T(@"Parks on the Air activators"),
            @(adif::hunt::kWwff) : T(@"World Wide Flora & Fauna activators"),
            @(adif::hunt::kGrids) : T(@"Stations in a grid square you haven't worked, where the spot says the grid"),
            @(adif::hunt::kParkToPark) :
                T(@"Other parks' activators, the parks you haven't hunted first: while your activation runs (Start Activation…)"),
            @(adif::hunt::kWatch) : T(@"The calls, references and DXCC entities on your watch list (Watch List… in the Map's Spots)"),
        };
        static NSString *const kIds[] = {@"spots.hunt.dx", @"spots.hunt.pota", @"spots.hunt.wwff", @"spots.hunt.grids", @"spots.hunt.p2p",
                                         @"spots.hunt.watch"};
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
        [w addOptionRow:huntRow];
        // Needed, the text filter and the mode.
        spots.needed = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"All"), T(@"Needed first"), T(@"Needed only") ]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:nil
                                                               action:nil];
        spots.needed.identifier = @"spots.hunt.needed";
        spots.needed.toolTip = T(@"Every spot the hunt keeps; the ones you need first (a new DXCC entity, park or grid, then a new band, "
                                 @"then a new mode); or only those");
        ADIFOnAction(spots.needed, ^{ hunt::setNeeded((adif::hunt::Needed)std::clamp<NSInteger>(spots.needed.selectedSegment, 0, 2)); });
        spots.search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        spots.search.placeholderString = T(@"Filter: call, park, country…");
        spots.search.sendsSearchStringImmediately = YES;
        [spots.search.widthAnchor constraintEqualToConstant:200].active = YES;
        ADIFOnAction(spots.search, ^{ [spots.w.table setFilter:spots.search.stringValue]; });
        spots.mode = ADIFPopup(@[ @"All modes", @"CW", @"Phone", @"Data" ]);
        spots.mode.identifier = @"spots.mode";
        spots.mode.toolTip = T(@"The spots in one mode group; the Activation view's CW, Phone and Data set it too");
        ADIFOnAction(spots.mode, ^{ hunt::setModeGroup((int)spots.mode.indexOfSelectedItem - 1); });
        [w addOptionRow:@[ spots.needed, spots.search, spots.mode ]];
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
        [w addOptionRow:@[ spots.bands ]];
        const std::vector<ADIFRecordsColumn> columns = {{"age", "Age", 60},        {"call", "Call", 90},        {"khz", "kHz", 70},
                                                        {"mode", "Mode", 50},      {"what", "What", 240},       {"needed", "Needed", 84},
                                                        {"dist", "Distance", 76},  {"brg", "Bearing", 56},      {"source", "Source", 86},
                                                        {"comments", "Comments", 200}};
        [w.table setColumns:columns checkboxes:NO sortable:YES];
        w.table.onActivateRow = ^(NSInteger row) { spotsUse(row); };
        w.table.onSelectionChanged = ^{ chosen(); };
        [w addButton:@"Refresh" trailing:NO action:^{ spotsFetch(); }];
        spots.use = [w addButton:@"Use in New QSO" trailing:YES action:^{
            std::vector<NSInteger> sel = [spots.w.table selectedRows];
            if (sel.size() == 1) spotsUse(sel[0]);
        }];
        spots.use.enabled = NO;
        [w setDefaultButton:spots.use];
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
    [spots.w setTarget:logLine()];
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
    [spots.w setTarget:logLine()];  // the log the marks are worked out from
    spotsShow();
}

}  // namespace activationsspots
