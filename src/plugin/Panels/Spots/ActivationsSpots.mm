// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Activations & Spots panel: see ActivationsSpots.h. Its parts: the references worked and the state of the panel, what the spots are
// marked against, the table and its status line, Spothole's spots, ClubsOTA's board, fetching (POTA's and WWFF's spots read
// there), a spot used in New QSO, and the calls ActivationsSpots.h declares, open() making the panel.
#import "Panels/Spots/ActivationsSpots.h"
#import "Foundation/L10n.h"
#import "Services/LogsFolder.h"
#import "Services/Lookup.h"
#import "Services/LotwUsers.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/ToolPane.h"
#import "UI/Controls.h"
#import "Windowing/Panels.h"
#import "UI/RecordsTable.h"
#import "Windowing/Console.h"
#import "Windowing/PanelHost.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#import "Foundation/Timers.h"
#include "adif_enrich.h"
#include "adif_layout.h"
#include "adif_programs.h"
#include "adif_services.h"
#include "adif_spots.h"
#include "adif_tools.h"

#include <algorithm>
#include <set>

using namespace adifhost;

namespace activationsspots::internal {

#pragma mark - The references worked, and the state of the panel

// References worked in this log or the Worked Before folder (without @location), upper case.
static std::set<std::string> workedReferences() {
    std::set<std::string> out;
    auto add = [&](const adif::Contact &c) {
        for (const std::string &r : c.theirRefs) out.insert(r.substr(0, r.find('@')));
    };
    try {
        NppHandle h = scintilla();
        for (const adif::Contact &c : adif::contacts(adifhost::text(h), lint(h).model)) add(c);
    } catch (...) {
    }
    for (const auto &log : logsfolder::indexedLogs())
        for (const adif::Contact &c : log->contacts) add(c);
    return out;
}

using adif::Spot;

enum { kSpotsPota, kSpotsWwff, kSpotsSpothole, kSpotsClubsota };

struct Spots {
    ADIFToolPane *w = nil;      // the panel's content: its filters, table, buttons and status line
    ADIFPanelHost *host = nil;  // w in a panel host, shown through it (in its own window or a console frame), which has the window
    NSSearchField *search = nil;
    NSPopUpButton *band = nil, *mode = nil, *program = nil, *activity = nil;
    NSButton *use = nil;
    adif::Program shown = adif::Program::POTA;  // the program of `all`
    bool spothole = false;                      // `all` came from Spothole
    bool clubsota = false;                      // `all` came from ClubsOTA's board
    std::vector<std::string> programs;          // Spothole's programs ADIF Lint asks for
    double lastSpothole = 0;                    // when Spothole was last asked
    std::vector<adif::Spot> all;
    std::vector<size_t> rowSpot;  // model row -> index into all
    NSTimer *timer = nil;
    bool loading = false;
    unsigned asked = 0;   // the latest request's number: an answer to an earlier one (another program's) is dropped
    std::string fetched;  // UTC time of the last good fetch
    void (^handler)(const std::vector<std::pair<std::string, std::string>> &) = nil;
};
Spots spots;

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

const char *const kSpotBands[] = {"160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m", "6m", "2m", "70cm"};

#pragma mark - What the spots are marked against

// What the spots are marked against: this log's CALLs today (UTC) on a band, and the references worked in it or in the Worked Before
// folder. Read from the whole log, so again only when the log, the day or the folder's index changes, not at each filter or fetch.
struct Marks {
    adifhost::Version read;
    std::string date, folder;
    double indexed = -1;
    size_t logs = 0;
    std::set<std::string> today, refs;
};
static const Marks &marks() {
    static Marks m;
    const std::string date = utcNow("%Y%m%d");
    NppHandle h = scintilla();
    if (adifhost::current(h, m.read) && m.date == date && m.folder == logsfolder::idx.folder && m.indexed == logsfolder::idx.builtAt &&
        m.logs == logsfolder::idx.logs.size())
        return m;
    m.today.clear();
    m.read = {};
    try {
        const adif::LintResult &r = lint(h);
        for (const adif::Record &rec : adif::records(adifhost::text(h), r.model))
            if (rec.get("QSO_DATE") == date) m.today.insert(adif::lookupCall(rec.get("CALL")) + "|" + adif::effectiveBand(rec));
        m.read = adifhost::version(h);
    } catch (...) {  // read again next time
    }
    m.refs = workedReferences();
    m.date = date, m.folder = logsfolder::idx.folder, m.indexed = logsfolder::idx.builtAt, m.logs = logsfolder::idx.logs.size();
    return m;
}

#pragma mark - The table and its status line

void spotsShow() {
    if (!spots.w) return;
    std::string band = spots.band.indexOfSelectedItem > 0 ? ADIFStd(spots.band.titleOfSelectedItem) : "";
    NSInteger modeIdx = spots.mode.indexOfSelectedItem;
    const Marks &marked = marks();
    const std::set<std::string> &today = marked.today, &refs = marked.refs;
    std::string program = spots.spothole && spots.activity.indexOfSelectedItem > 0 ? ADIFStd(spots.activity.titleOfSelectedItem) : "";
    std::vector<std::vector<std::string>> rows;
    std::vector<int> sev;
    std::vector<std::string> keys;
    spots.rowSpot.clear();
    for (size_t i = 0; i < spots.all.size(); ++i) {
        const Spot &sp = spots.all[i];
        if (!band.empty() && sp.band != band) continue;
        if (!program.empty() && sp.program != program) continue;
        std::string m = sp.mode;
        bool other = m != "SSB" && m != "CW" && m != "FT8" && m != "FT4";
        if ((modeIdx == 1 && m != "SSB") || (modeIdx == 2 && m != "CW") || (modeIdx == 3 && m != "FT8") ||
            (modeIdx == 4 && m != "FT4") || (modeIdx == 5 && !other))
            continue;
        bool workedToday = today.count(adif::lookupCall(sp.activator) + "|" + sp.band) > 0;
        bool workedRef = refs.count(sp.reference) > 0;
        for (const std::string &r : sp.refs) workedRef = workedRef || refs.count(r) > 0;
        std::string lotw = ADIFLotwLastUpload(sp.activator);
        rows.push_back({sp.time, sp.activator, sp.khz, sp.mode, sp.reference, sp.park, sp.location,
                        workedToday ? tr("today") : workedRef ? tr("worked") : tr("NEW"), lotw, sp.comments});
        sev.push_back(workedToday ? 0 : workedRef ? -1 : 3);
        keys.push_back(sp.key);
        spots.rowSpot.push_back(i);
    }
    [spots.w.table setRows:rows severities:sev keys:keys ticks:ui::kNoTicks keepTicks:NO];
    spots.use.enabled = [spots.w.table selectedRows].size() == 1;
    NSInteger source = spots.program.indexOfSelectedItem;
    bool wwff = spots.shown == adif::Program::WWFF || spots.spothole;
    std::string status;
    if (spots.loading) {
        status = trf("Fetching spots from {site}…", {{"site", source == kSpotsSpothole   ? "spothole.app"
                                                                : source == kSpotsWwff     ? "spots.wwff.co"
                                                                : source == kSpotsClubsota ? "clubsota.app"
                                                                                           : "pota.app"}});
    } else if (!spots.fetched.empty()) {
        std::string count = rows.size() == spots.all.size()
                                ? plural(rows.size(), "spot")
                                : trf("{spots} of {all}", {{"spots", plural(rows.size(), "spot")}, {"all", std::to_string(spots.all.size())}});
        status = trf(spots.spothole   ? "{count} at {time} UTC from Spothole (spothole.app; refreshed every 2 minutes; SOTA left out)."
                     : spots.clubsota ? "{count} at {time} UTC from ClubsOTA's board (clubsota.app: its own spots, the RBN's and POTA's; "
                                        "refreshed every minute). Park data is provided by Parks on the Air®; ClubsOTA is not affiliated with it."
                                      : "{count} at {time} UTC (refreshed every minute).",
                     {{"count", count}, {"time", spots.fetched}}) +
                 " " +
                 tr(wwff ? "Double-click one, or select it and Use in New QSO. Green NEW: a reference not in your logs; blue: that station "
                           "worked today on that band."
                         : "Double-click one, or select it and Use in New QSO. Green NEW: a park not in your logs; blue: that station worked "
                           "today on that band.");
    }
    if (!status.empty()) [spots.w setStatus:ADIFString(status) severity:-1];
}

#pragma mark - Spothole

// Spothole's spots, in Spot form: dx_call, freq (Hz), mode, time_iso (UTC), activities (the first is the
// program), activity_refs (id, name, grid), dx_grid with dx_location_good, de_call, comment, id.
static std::vector<Spot> spotholeSpots(NSArray<NSDictionary *> *list) {
    std::vector<Spot> all;
    for (NSDictionary *d in list) {
        Spot sp;
        sp.source = adif::SpotSource::Spothole;
        sp.activator = jsonString(d, @"dx_call", 20);
        for (char &c : sp.activator) c = (char)std::toupper((unsigned char)c);
        id freq = d[@"freq"];
        double hz = [freq isKindOfClass:NSNumber.class] ? [freq doubleValue] : 0;
        if (sp.activator.empty() || hz <= 0) continue;
        char khz[32];
        std::snprintf(khz, sizeof khz, "%.3f", hz / 1000);
        sp.khz = khz;
        while (!sp.khz.empty() && sp.khz.back() == '0') sp.khz.pop_back();
        if (!sp.khz.empty() && sp.khz.back() == '.') sp.khz.pop_back();
        if (adif::khzToMHz(sp.khz).empty()) continue;
        std::string t = jsonString(d, @"time_iso", 40);  // "2026-10-10T16:27:47+00:00"
        sp.time = t.size() >= 16 ? t.substr(11, 5) : t;
        sp.epoch = adif::spotEpoch(t);
        sp.mode = jsonString(d, @"mode", 12);
        for (char &c : sp.mode) c = (char)std::toupper((unsigned char)c);
        NSArray *acts = [d[@"activities"] isKindOfClass:NSArray.class] ? d[@"activities"] : @[];
        if (acts.count && [acts[0] isKindOfClass:NSString.class]) sp.program = ADIFStd(acts[0]);
        NSArray *refs = [d[@"activity_refs"] isKindOfClass:NSArray.class] ? d[@"activity_refs"] : @[];
        for (id r in refs) {
            if (![r isKindOfClass:NSDictionary.class]) continue;
            std::string ref = jsonString(r, @"id", 30);
            for (char &c : ref) c = (char)std::toupper((unsigned char)c);
            if (ref.empty()) continue;
            sp.refs.push_back(ref);
            if (sp.park.empty()) sp.park = jsonString(r, @"name");
            if (sp.grid.empty()) sp.grid = jsonString(r, @"grid", 10);
        }
        if (sp.grid.empty() && [d[@"dx_location_good"] isEqual:@YES]) sp.grid = jsonString(d, @"dx_grid", 10);
        sp.reference = sp.refs.empty() ? "" : sp.refs[0] + (sp.refs.size() > 1 ? " +" + std::to_string(sp.refs.size() - 1) : "");
        sp.location = sp.program;
        sp.spotter = jsonString(d, @"de_call", 20);
        sp.comments = jsonString(d, @"comment");
        sp.band = adif::bandForFrequency(adif::khzToMHz(sp.khz));
        sp.key = jsonString(d, @"id", 80);
        if (sp.key.empty()) sp.key = sp.activator + "|" + sp.reference + "|" + sp.khz + "|" + sp.mode;
        all.push_back(std::move(sp));
    }
    std::stable_sort(all.begin(), all.end(), [](const Spot &a, const Spot &b) { return a.time > b.time; });
    return all;
}

// The status line, said to VoiceOver too: a spot gone to New QSO, or a fetch that failed, happens where VoiceOver isn't.
static void spotsSay(NSString *text, int severity) {
    [spots.w setStatus:text severity:severity];
    [spots.w announce:T(text)];
}

// Spothole: its programs once (outdoor ones with references; never SOTA, and not POTA or WWFF, read from
// their own sites), then one request for all of them, filtered here, as Spothole asks of clients.
static void spotholeFetch(unsigned mine) {
    spots.lastSpothole = CFAbsoluteTimeGetCurrent();
    void (^fetchSpots)(void) = ^{
        std::string csv;
        for (const std::string &p : spots.programs) csv += (csv.empty() ? "" : ",") + p;
        ADIFFetchSpotholeSpots(ADIFString(csv), ^(NSArray<NSDictionary *> *list, NSString *error) {
            if (mine != spots.asked) return;  // you moved on meanwhile
            spots.loading = false;
            if (error) {
                spotsSay(TF(@"Could not fetch spots from Spothole: {why}", @{@"why" : error}), 2);
                return;
            }
            spots.all = spotholeSpots(list);
            spots.spothole = true;
            spots.clubsota = false;
            spots.fetched = utcNow("%H:%M");
            spotsShow();
        });
    };
    if (!spots.programs.empty()) return fetchSpots();
    ADIFFetchSpotholePrograms(^(NSArray<NSDictionary *> *programs, NSString *error) {
        if (mine != spots.asked) return;
        if (error) {
            spots.loading = false;
            spotsSay(TF(@"Could not reach Spothole: {why}", @{@"why" : error}), 2);
            return;
        }
        for (NSDictionary *a in programs) {
            std::string name = jsonString(a, @"name", 40), type = jsonString(a, @"activity_type", 20);
            if (adif::spotholeProgramWanted(name, type, [a[@"has_refs"] isEqual:@YES])) spots.programs.push_back(name);
        }
        NSString *keep = spots.activity.indexOfSelectedItem > 0 ? spots.activity.titleOfSelectedItem
                                                                : ADIFString(settings::spotsSpotholeProgram.get());
        [spots.activity removeAllItems];
        [spots.activity addItemWithTitle:T(@"All programs")];
        for (const std::string &p : spots.programs) [spots.activity addItemWithTitle:ADIFString(p)];
        if (keep.length && [spots.activity itemWithTitle:keep]) [spots.activity selectItemWithTitle:keep];
        if (spots.programs.empty()) {
            spots.loading = false;
            spotsSay(N(@"Spothole lists no programs to show."), 2);
            return;
        }
        fetchSpots();
    });
}

#pragma mark - ClubsOTA

// ClubsOTA's board (GET /api/v1/spots/board, read 2026-11-07): {"ok": true, "data": {"spots": [...], "count",
// "native_count", "pota_count"}}, each spot with id, external_id, activator_callsign, park_reference, park_name,
// location_desc ("US-NC"), frequency (MHz, "14.074"), band, mode, comments, spotter_callsign, source, source_label
// ("POTA"), is_qrt, first_spotted_at and last_spotted_at ("2026-11-07 16:48:23": UTC, as its age_seconds against
// meta.updated_at shows), club_name... Its park references are POTA's.
static std::vector<Spot> clubsotaSpots(NSString *body) {
    std::vector<Spot> all;
    std::string why;
    adif::parseClubsotaSpots(ADIFStd(body), &all, &why);  // the Map's ClubsOTA feed reads them the same way
    return all;
}

// ClubsOTA's board, which needs no token; its POTA spots are cached for a minute there (meta.cache_ttl_seconds 60 on
// /spots/pota), so the window's minute is often enough.
static void clubsotaFetch(unsigned mine) {
    ADIFClubsotaGet(@"/spots/board", NO, ^(NSInteger status, NSString *body, NSString *error) {
        if (mine != spots.asked) return;  // you moved on meanwhile
        spots.loading = false;
        if (error || status != 200) {
            adif::services::ClubsotaReply r = adif::services::parseClubsotaReply(ADIFStd(body));
            std::string why = error ? ADIFStd(error)
                                    : !r.error.empty() && r.error != "not a ClubsOTA reply" ? r.error : "HTTP " + std::to_string(status);
            spotsSay(ADIFString(trf("Could not fetch spots from ClubsOTA: {why}", {{"why", why}})), 2);
            return;
        }
        spots.all = clubsotaSpots(body);
        spots.shown = adif::Program::POTA;  // its references are POTA parks
        spots.spothole = false;
        spots.clubsota = true;
        spots.fetched = utcNow("%H:%M");
        spotsShow();
    });
}

#pragma mark - Fetching

// One request at a time, numbered: a change of program drops the one in flight before it asks again.
static void spotsFetch() {
    if (spots.loading) return;
    spots.loading = true;
    unsigned mine = ++spots.asked;
    if (spots.all.empty()) spotsShow();
    if (spots.program.indexOfSelectedItem == kSpotsSpothole) return spotholeFetch(mine);
    if (spots.program.indexOfSelectedItem == kSpotsClubsota) return clubsotaFetch(mine);
    adif::Program program = spots.program.indexOfSelectedItem == kSpotsWwff ? adif::Program::WWFF : adif::Program::POTA;
    auto received = ^(NSArray<NSDictionary *> *list, NSString *error) {
        if (mine != spots.asked) return;  // you moved on meanwhile
        spots.loading = false;
        if (error) {
            spotsSay(TF(@"Could not fetch spots: {why}", @{@"why" : error}), 2);
            return;
        }
        if (program == adif::Program::WWFF) {
            // spots.wwff.co/static/spots.json: activator, frequency_khz, mode, reference, reference_name, remarks,
            // spotter, spot_time_formatted ("2026-10-08 00:30:18", UTC), id.
            std::vector<Spot> all;
            for (NSDictionary *d in list) {
                Spot sp;
                sp.source = adif::SpotSource::Wwff;
                sp.program = "WWFF";
                sp.activator = jsonString(d, @"activator", 20);
                sp.key = jsonString(d, @"id", 20);
                sp.khz = jsonString(d, @"frequency_khz", 12);
                if (sp.activator.empty() || adif::khzToMHz(sp.khz).empty()) continue;
                std::string t = jsonString(d, @"spot_time_formatted", 30);
                sp.time = t.size() >= 16 ? t.substr(11, 5) : t;
                sp.epoch = adif::spotEpoch(t);
                sp.mode = jsonString(d, @"mode", 12);
                for (char &c : sp.mode) c = (char)std::toupper((unsigned char)c);
                sp.reference = jsonString(d, @"reference", 20);
                for (char &c : sp.reference) c = (char)std::toupper((unsigned char)c);
                sp.park = jsonString(d, @"reference_name");
                sp.spotter = jsonString(d, @"spotter", 20);
                sp.comments = jsonString(d, @"remarks");
                sp.band = adif::bandForFrequency(adif::khzToMHz(sp.khz));
                if (sp.key.empty()) sp.key = sp.activator + "|" + sp.reference + "|" + sp.khz + "|" + sp.mode;
                for (char &c : sp.activator) c = (char)std::toupper((unsigned char)c);
                all.push_back(std::move(sp));
            }
            std::stable_sort(all.begin(), all.end(), [](const Spot &a, const Spot &b) { return a.time > b.time; });
            spots.all = std::move(all);
            spots.shown = program;
            spots.spothole = spots.clubsota = false;
            spots.fetched = utcNow("%H:%M");
            spotsShow();
            return;
        }
        std::vector<Spot> all;
        for (NSDictionary *d in list) {
            Spot sp;
            sp.source = adif::SpotSource::Pota;
            sp.program = "POTA";
            sp.activator = jsonString(d, @"activator", 20);
            sp.key = jsonString(d, @"spotId", 20);
            sp.khz = jsonString(d, @"frequency", 12);
            if (sp.activator.empty() || adif::khzToMHz(sp.khz).empty()) continue;
            std::string t = jsonString(d, @"spotTime", 30);  // "2026-10-07T21:11:57" (UTC)
            sp.time = t.size() >= 16 ? t.substr(11, 5) : t;
            sp.epoch = adif::spotEpoch(t);
            sp.mode = jsonString(d, @"mode", 12);
            for (char &c : sp.mode) c = (char)std::toupper((unsigned char)c);
            sp.reference = jsonString(d, @"reference", 20);
            sp.park = jsonString(d, @"name");
            sp.location = jsonString(d, @"locationDesc", 40);
            sp.spotter = jsonString(d, @"spotter", 20);
            sp.comments = jsonString(d, @"comments");
            sp.band = adif::bandForFrequency(adif::khzToMHz(sp.khz));
            if (sp.key.empty()) sp.key = sp.activator + "|" + sp.reference + "|" + sp.khz + "|" + sp.mode;
            for (char &c : sp.activator) c = (char)std::toupper((unsigned char)c);
            all.push_back(std::move(sp));
        }
        std::stable_sort(all.begin(), all.end(), [](const Spot &a, const Spot &b) { return a.time > b.time; });
        spots.all = std::move(all);
        spots.shown = program;
        spots.spothole = spots.clubsota = false;
        spots.fetched = utcNow("%H:%M");
        spotsShow();
    };
    if (program == adif::Program::WWFF) ADIFFetchWwffSpots(received);
    else ADIFFetchPotaSpots(received);
}

#pragma mark - A spot used in New QSO

static void spotsUse(NSInteger row) {
    if (row < 0 || (size_t)row >= spots.rowSpot.size() || !spots.handler) return;
    const Spot &sp = spots.all[spots.rowSpot[(size_t)row]];
    spots.handler(spots.spothole ? adif::spotholeSpotFields(sp.program, sp.activator, sp.khz, sp.mode, sp.refs, sp.grid)
                                 : adif::programSpotFields(spots.shown, sp.activator, sp.khz, sp.mode, sp.reference));
    spotsSay(ADIFString(trf("Copied {call} at {ref} ({khz} kHz {mode}) to New QSO.",
                            {{"call", sp.activator}, {"ref", sp.reference}, {"khz", sp.khz}, {"mode", sp.mode}})), -1);
}

}  // namespace activationsspots::internal

using namespace activationsspots::internal;

#pragma mark - The calls ActivationsSpots.h declares

namespace activationsspots {

void open() {
    if (!spots.w) {
        // A normal window, not a floating panel: its filters are typed in.
        NSWindow<ADIFWindowHost> *window = windowing::makeHost(adif::layout::kSpots, windowing::HostKind::Window, NSMakeRect(0, 0, 1060, 520),
                                                               NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                                   NSWindowStyleMaskMiniaturizable,
                                                               nil, nil);
        window.tabbingMode = NSWindowTabbingModeDisallowed;
        ADIFToolPane *w = [[ADIFToolPane alloc] initWithSize:NSMakeSize(1060, 520) headline:NO];
        spots.host = windowing::hostContent(window, w);  // titled by its entry
        w.onClosePressed = ^{ [spots.host hide]; };  // in the console, its frame closes
        spots.host.closeButton = w.closeButton;
        spots.w = w;
        spots.program = ADIFPopup(@[ @"POTA", @"WWFF", @"More programs (Spothole)", @"ClubsOTA" ]);
        spots.program.toolTip = T(@"Parks on the Air spots from pota.app, World Wide Flora & Fauna spots from spots.wwff.co, "
                                @"other programs' spots (GMA, WWBOTA, ZLOTA, IOTA, castles, lighthouses…) from spothole.app, or "
                                @"ClubsOTA's board from clubsota.app (its own spots, the RBN's and POTA's)");
        if (settings::spotsProgram.get() == "WWFF") [spots.program selectItemAtIndex:kSpotsWwff];
        if (settings::spotsProgram.get() == "SPOTHOLE") [spots.program selectItemAtIndex:kSpotsSpothole];
        if (settings::spotsProgram.get() == "CLUBSOTA") [spots.program selectItemAtIndex:kSpotsClubsota];
        spots.activity = ADIFPopup(@[ @"All programs" ]);
        spots.activity.toolTip = T(@"Show one program's spots");
        spots.activity.hidden = spots.program.indexOfSelectedItem != kSpotsSpothole;
        ADIFOnAction(spots.activity, ^{
            settings::spotsSpotholeProgram.set(spots.activity.indexOfSelectedItem > 0 ? ADIFStd(spots.activity.titleOfSelectedItem) : "");
            spotsShow();
        });
        ADIFOnAction(spots.program, ^{
            NSInteger i = spots.program.indexOfSelectedItem;
            settings::spotsProgram.set(i == kSpotsSpothole ? "SPOTHOLE" : i == kSpotsWwff ? "WWFF" : i == kSpotsClubsota ? "CLUBSOTA" : "POTA");
            spots.activity.hidden = i != kSpotsSpothole;
            ++spots.asked;  // the request in flight, if any, is another program's: its answer is dropped
            spots.loading = false;
            spots.all.clear();
            spots.fetched.clear();
            spots.spothole = spots.clubsota = false;
            spotsShow();
            // Spothole asks clients not to poll it faster than it reads its sources (2 minutes for POTA).
            if (i != kSpotsSpothole || CFAbsoluteTimeGetCurrent() - spots.lastSpothole >= 115) spotsFetch();
            else [spots.w setStatus:@"Spothole was asked less than 2 minutes ago; its spots come with the next refresh." severity:-1];
        });
        spots.search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        spots.search.placeholderString = T(@"Filter: call, park, state…");
        spots.search.sendsSearchStringImmediately = YES;
        [spots.search.widthAnchor constraintEqualToConstant:220].active = YES;
        ADIFOnAction(spots.search, ^{ [spots.w.table setFilter:spots.search.stringValue]; });
        NSMutableArray *bands = [NSMutableArray arrayWithObject:@"All bands"];
        for (const char *b : kSpotBands) [bands addObject:@(b)];
        spots.band = ADIFPopup(bands);
        spots.mode = ADIFPopup(@[ @"All modes", @"SSB", @"CW", @"FT8", @"FT4", @"Other" ]);
        ADIFOnAction(spots.band, ^{ spotsShow(); });
        ADIFOnAction(spots.mode, ^{ spotsShow(); });
        [w addOptionRow:@[ spots.program, spots.activity, spots.search, spots.band, spots.mode ]];
        [w.table setColumns:std::vector<ADIFRecordsColumn>{{"time", "UTC", 50}, {"call", "Activator", 90}, {"khz", "kHz", 70},
                                                           {"mode", "Mode", 50}, {"park", "Reference", 84}, {"name", "Name", 230},
                                                           {"loc", "Area / Program", 96}, {"worked", "Worked", 56}, {"lotw", "LoTW", 84},
                                                           {"comments", "Comments", 200}}
            checkboxes:NO
              sortable:YES];
        w.table.onActivateRow = ^(NSInteger row) { spotsUse(row); };
        w.table.onSelectionChanged = ^{ spots.use.enabled = [spots.w.table selectedRows].size() == 1; };
        [w addButton:@"Refresh" trailing:NO action:^{ spotsFetch(); }];
        spots.use = [w addButton:@"Use in New QSO" trailing:YES action:^{
            std::vector<NSInteger> sel = [spots.w.table selectedRows];
            if (sel.size() == 1) spotsUse(sel[0]);
        }];
        spots.use.enabled = NO;
        [w setDefaultButton:spots.use];
        spots.timer = ui::every(60, nil, ^(NSTimer *t) {
            if (!shown()) return;  // in the console too: asked through its host
            // Spothole every 2 minutes (115 seconds), as it asks; POTA, WWFF and ClubsOTA every minute.
            if (spots.program.indexOfSelectedItem == kSpotsSpothole &&
                CFAbsoluteTimeGetCurrent() - spots.lastSpothole < 115)
                return;
            spotsFetch();
        }, ui::TimerModes::Common);
    }
    [spots.w setTarget:logLine()];
    [spots.host show];
    spotsFetch();
    ADIFPanelShownChanged();
}

void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields)) {
    spots.handler = handler;
}

bool shown() { return spots.host.shown; }

void toggle() {
    if (!shown()) return open();
    [spots.host hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

void documentChanged() {
    if (!shown()) return;  // in the console too: asked through its host
    [spots.w setTarget:logLine()];  // the log the Worked column is worked out from
    if (!spots.all.empty()) spotsShow();
}

}  // namespace activationsspots
