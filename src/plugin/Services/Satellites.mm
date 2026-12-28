// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The amateur satellites' data: see Satellites.h. Its parts: the copies kept, the satellites made from them, the two requests and
// when each is due, and the functions Satellites.h declares.
#import "Services/Satellites.h"

#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Foundation/Timers.h"

#include <sys/stat.h>

#include <ctime>
#include <map>
#include <memory>

NSString *const ADIFSatellitesChangedNotification = @"ADIFSatellitesChanged";
NSString *const ADIFSatelliteInHandChangedNotification = @"ADIFSatelliteInHandChangedNotification";

namespace satellites {

namespace {

using adif::sat::Source;
using Transmitters = std::vector<adif::sat::Transmitter>;

constexpr double kLookEvery = 600;            // what is due is looked for this often while wanted
constexpr long long kLongestWait = 24 * 3600;  // no wait is longer: one that is was kept while the clock was wrong
constexpr size_t kMostMore = 20;              // satellites asked for one by one, a day
constexpr double kReportsLast = 24 * 3600;    // AMSAT's reports older than this no longer say how things are
constexpr double kStaleAfter = 24 * 3600;     // elements older than this say why they are

NSString *const kElementsUrl = @"https://celestrak.org/NORAD/elements/gp.php?GROUP=amateur&FORMAT=csv";
NSString *const kCatalogUrl = @"https://celestrak.org/satcat/records.php?GROUP=amateur&FORMAT=csv";
NSString *const kReportsUrl = @"https://status.amsat.org/api/v1/summary.php?hours=72";
NSString *const kReportNamesUrl = @"https://status.amsat.org/api/v1/catalog.php";
NSString *const kTransmittersUrl = @"https://db.satnogs.org/api/transmitters/?format=json&alive=true";

struct {
    bool wanted = false, loaded = false;
    bool client[2] = {false, false};  // who wants them, by Client
    std::string inHand;
    bool askingElements = false, askingTransmitters = false, askingCatalog = false, askingReports = false, askingReportNames = false, askingMore = false;
    std::vector<Satellite> list;
    std::map<long long, Transmitters> transmitters;  // by catalog number
    std::map<long long, adif::sat::CatalogEntry> catalog;  // by catalog number
    NSData *group = nil, *more = nil;                 // CelesTrak's elements: its amateur group's, and those it lacks
    NSData *reports = nil, *reportNames = nil;        // AMSAT's answers: the first is read with the second's numbers
    double reportsAt = 0;                             // when the first came
    std::string problem;                              // why CelesTrak's last request brought nothing
    NSTimer *timer = nil;
    id observer = nil;
} s;

void changed() { [[NSNotificationCenter defaultCenter] postNotificationName:ADIFSatellitesChangedNotification object:nil]; }

// MARK: The copies kept

std::string pathOf(Source source) {
    const std::string dir = adifhost::configDir();
    if (dir.empty()) return "";
    return dir + (source == Source::Elements  ? "/ADIFLint-satellites.csv"
                  : source == Source::Catalog ? "/ADIFLint-satellite-launches.csv"
                  : source == Source::Reports ? "/ADIFLint-amsat-reports.json"
                  : source == Source::ReportNames ? "/ADIFLint-amsat-satellites.json"
                  : source == Source::More ? "/ADIFLint-satellites-more.csv"
                                              : "/ADIFLint-satnogs.json");
}

// When a source's answer was downloaded (its copy's date), 0 with none.
long long downloadedAt(Source source = Source::Elements) {
    struct stat st{};
    const std::string path = pathOf(source);
    return path.empty() || stat(path.c_str(), &st) != 0 ? 0 : (long long)st.st_mtime;
}

void keep(Source source, NSData *body) {
    const std::string path = pathOf(source);
    if (!path.empty()) [body writeToFile:ADIFString(path) options:NSDataWritingAtomic error:nil];
}

// MARK: The satellites made from them

void giveTransmitters() {
    for (Satellite &one : s.list) {
        auto it = s.transmitters.find(one.elements.catalog);
        one.transmitters = it == s.transmitters.end() ? Transmitters() : it->second;
    }
}

// AMSAT's reports given to the satellites, by catalog number, else by name.
void giveReports() {
    std::vector<adif::sat::Heard> all;
    if (s.reports && std::fabs(difftime(time(nullptr), (time_t)s.reportsAt)) < kReportsLast)
        all = adif::sat::parseAmsat(std::string_view((const char *)s.reports.bytes, s.reports.length),
                                    std::string_view((const char *)s.reportNames.bytes, s.reportNames.length));
    for (Satellite &one : s.list) {
        one.reports.clear();
        for (const adif::sat::Heard &r : all)
            if (r.catalog ? r.catalog == one.elements.catalog : adif::sat::nameKey(r.name) == adif::sat::nameKey(one.name)) one.reports.push_back(r);
    }
}

std::string_view textOf(NSData *body) { return std::string_view((const char *)body.bytes, body.length); }

// The satellites from CelesTrak's CSV: the amateur group's, or (`more`) those it lacks. Each goes by AMSAT's name where it lists it; false, the ones there
// kept, when the group's holds none.
bool useElements(NSData *body, bool more = false) {
    std::vector<Satellite> fresh;
    const std::map<long long, std::string> names = adif::sat::parseAmsatSatellites(textOf(s.reportNames));
    auto add = [&](NSData *csv, bool extra) {
        for (adif::sat::Elements &e : adif::sat::parseOmmCsv(textOf(csv))) {
            if (extra && std::any_of(fresh.begin(), fresh.end(), [&](const Satellite &one) { return one.elements.catalog == e.catalog; })) continue;
            adif::sat::Orbit orbit(e);
            if (!orbit.ok()) continue;
            auto known = names.find(e.catalog);
            std::string name = known != names.end() ? known->second : adif::sat::shortName(e.name);
            fresh.push_back({std::move(e), std::move(name), std::move(orbit), {}, {}});
        }
    };
    add(more ? s.group : body, false);
    if (fresh.empty()) return false;
    (more ? s.more : s.group) = body;
    add(s.more, true);
    s.list = std::move(fresh);
    giveTransmitters();
    giveReports();
    return true;
}

// The launch dates and states from CelesTrak's catalog; false, the ones there kept, when it holds none.
bool useCatalog(NSData *body) {
    auto fresh = adif::sat::parseCatalog(std::string_view((const char *)body.bytes, body.length));
    if (fresh.empty()) return false;
    s.catalog = std::move(fresh);
    return true;
}

// SatNOGS's answer read on a background queue, then used on the main one; `done` is told whether it held any that are still heard.
void useTransmitters(NSData *body, void (^done)(bool any)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        auto byCatalog = std::make_shared<std::map<long long, Transmitters>>();
        for (adif::sat::Transmitter &t : adif::sat::parseSatnogsTransmitters(std::string_view((const char *)body.bytes, body.length)))
            if (t.alive) (*byCatalog)[t.catalog].push_back(std::move(t));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!byCatalog->empty()) {
                s.transmitters = std::move(*byCatalog);
                giveTransmitters();
            }
            done(!s.transmitters.empty());
        });
    });
}

void load() {
    if (s.loaded) return;
    s.loaded = true;
    s.reports = [NSData dataWithContentsOfFile:ADIFString(pathOf(Source::Reports))];
    s.reportNames = [NSData dataWithContentsOfFile:ADIFString(pathOf(Source::ReportNames))];
    s.reportsAt = (double)downloadedAt(Source::Reports);
    s.more = [NSData dataWithContentsOfFile:ADIFString(pathOf(Source::More))];
    if (NSData *elements = [NSData dataWithContentsOfFile:ADIFString(pathOf(Source::Elements))]) useElements(elements);
    if (NSData *catalog = [NSData dataWithContentsOfFile:ADIFString(pathOf(Source::Catalog))]) useCatalog(catalog);
    NSData *transmitters = [NSData dataWithContentsOfFile:ADIFString(pathOf(Source::Transmitters))];
    if (transmitters.length && s.transmitters.empty())
        useTransmitters(transmitters, ^(bool any) {
            if (any) changed();
        });
    if (!s.list.empty()) changed();
}

// MARK: The requests

const settings::Number &nextAt(Source source) {
    return source == Source::Elements  ? settings::satelliteElementsNextAt
           : source == Source::Catalog ? settings::satelliteCatalogNextAt
           : source == Source::Reports ? settings::satelliteReportsNextAt
           : source == Source::ReportNames ? settings::satelliteReportNamesNextAt
           : source == Source::More ? settings::satelliteMoreNextAt
                                       : settings::satelliteTransmittersNextAt;
}

bool due(Source source) {
    const long long now = (long long)time(nullptr), next = nextAt(source).get64();
    return now >= next || next > now + kLongestWait;
}

// The satellites AMSAT lists that CelesTrak's amateur group lacks, one after another (it has no one request for them): `left` still to
// ask for, `csv` what came. Any error ends it, the ones there kept, as CelesTrak asks.
void askMoreNext(std::vector<long long> left, std::string csv) {
    if (left.empty()) {
        s.askingMore = false;
        nextAt(Source::More).set(adif::sat::askAgainAt(Source::More, 200, (long long)time(nullptr)));
        if (csv.empty()) return;
        NSData *body = [NSData dataWithBytes:csv.data() length:csv.size()];
        keep(Source::More, body);
        if (useElements(body, true)) changed();
        return;
    }
    const long long number = left.back();
    left.pop_back();
    NSString *url = [NSString stringWithFormat:@"https://celestrak.org/NORAD/elements/gp.php?CATNR=%lld&FORMAT=csv", number];
    ADIFFetchDataStatus([NSURL URLWithString:url], [NSString stringWithFormat:@"satellites/%lld", number], ^(NSData *body, NSInteger status, NSString *error) {
        if (error) {
            s.askingMore = false;
            nextAt(Source::More).set(adif::sat::askAgainAt(Source::More, (int)status, (long long)time(nullptr)));
            return;
        }
        std::string all = csv;
        const std::string_view text = textOf(body);
        if (!adif::sat::parseOmmCsv(text).empty()) {  // "No GP data found" isn't one
            if (all.empty()) all = text;
            else all += text.substr(text.find('\n') + 1);
            if (all.back() != '\n') all += '\n';
        }
        askMoreNext(left, all);
    });
}

void askMore() {
    if (s.askingMore || !s.group || !s.reportNames || !s.wanted || !due(Source::More)) return;
    std::vector<long long> missing;
    const std::vector<adif::sat::Elements> group = adif::sat::parseOmmCsv(textOf(s.group));
    for (const auto &[number, name] : adif::sat::parseAmsatSatellites(textOf(s.reportNames)))
        if (missing.size() < kMostMore && std::none_of(group.begin(), group.end(), [&](const adif::sat::Elements &e) { return e.catalog == number; }))
            missing.push_back(number);
    if (missing.empty()) return;
    s.askingMore = true;
    askMoreNext(std::move(missing), "");
}

void askElements() {
    s.askingElements = true;
    ADIFFetchDataStatus([NSURL URLWithString:kElementsUrl], @"satellites", ^(NSData *body, NSInteger status, NSString *error) {
        s.askingElements = false;
        nextAt(Source::Elements).set(adif::sat::askAgainAt(Source::Elements, (int)status, (long long)time(nullptr)));
        s.problem.clear();
        if (error) s.problem = ADIFStd(error);
        else if (!useElements(body)) s.problem = tr("the answer held no satellites");
        else keep(Source::Elements, body);
        changed();
        askMore();
    });
}

void askTransmitters() {
    s.askingTransmitters = true;
    ADIFFetchDataStatus([NSURL URLWithString:kTransmittersUrl], @"satellites", ^(NSData *body, NSInteger status, NSString *error) {
        nextAt(Source::Transmitters).set(adif::sat::askAgainAt(Source::Transmitters, (int)status, (long long)time(nullptr)));
        if (error) {  // the ones there stay in use; the next look asks when due
            s.askingTransmitters = false;
            return;
        }
        useTransmitters(body, ^(bool any) {
            s.askingTransmitters = false;
            if (!any) return;
            keep(Source::Transmitters, body);
            changed();
        });
    });
}

void askCatalog() {
    s.askingCatalog = true;
    ADIFFetchDataStatus([NSURL URLWithString:kCatalogUrl], @"satellites", ^(NSData *body, NSInteger status, NSString *error) {
        s.askingCatalog = false;
        nextAt(Source::Catalog).set(adif::sat::askAgainAt(Source::Catalog, (int)status, (long long)time(nullptr)));
        if (error || !useCatalog(body)) return;  // the ones there stay in use; the next look asks when due
        keep(Source::Catalog, body);
        changed();
    });
}

// AMSAT's reports, or its list of satellites: one request for every satellite, as its guidelines ask.
void askAmsat(Source source) {
    const bool names = source == Source::ReportNames;
    (names ? s.askingReportNames : s.askingReports) = true;
    ADIFFetchDataStatus([NSURL URLWithString:names ? kReportNamesUrl : kReportsUrl], @"satellites", ^(NSData *body, NSInteger status, NSString *error) {
        (names ? s.askingReportNames : s.askingReports) = false;
        nextAt(source).set(adif::sat::askAgainAt(source, (int)status, (long long)time(nullptr)));
        if (error || !body.length) return;  // the ones there stay in use for a day; the next look asks when due
        if (names) s.reportNames = body;
        else s.reports = body, s.reportsAt = (double)time(nullptr);
        keep(source, body);
        if (!names || !s.group || !useElements(s.group)) giveReports();  // the names are the satellites' own
        changed();
        askMore();
    });
}

void askWhatIsDue() {
    if (!s.wanted) return;
    if (s.reports && difftime(time(nullptr), (time_t)s.reportsAt) >= kReportsLast) {  // too old to go by, Offline Mode or not
        s.reports = nil;
        giveReports();
        changed();
    }
    if (ADIFOffline() || ADIFSlowNetwork()) return;
    if (!s.askingReportNames && due(Source::ReportNames)) askAmsat(Source::ReportNames);
    if (!s.askingReports && due(Source::Reports)) askAmsat(Source::Reports);
    askMore();
    if (!s.askingElements && due(Source::Elements)) askElements();
    if (!s.askingCatalog && due(Source::Catalog)) askCatalog();
    if (!s.askingTransmitters && due(Source::Transmitters)) askTransmitters();
}

std::string utc(long long at, const char *format) {
    char text[32];
    const time_t t = (time_t)at;
    struct tm tm{};
    gmtime_r(&t, &tm);
    strftime(text, sizeof text, format, &tm);
    return text;
}

}  // namespace

// MARK: - What Satellites.h declares

void setWanted(Client client, bool on) {
    s.client[(int)client] = on;
    const bool wanted = s.client[0] || s.client[1];
    if (wanted == s.wanted) return;
    s.wanted = wanted;
    if (!wanted) {
        [s.timer invalidate];
        s.timer = nil;
        return;
    }
    if (!s.observer)
        s.observer = settings::observeOnMain({&settings::offline.spec, &settings::slowNetwork.spec}, nil, ^(NSNotification *) {
            if (!s.wanted) return;
            askWhatIsDue();
            changed();
        });
    load();
    s.timer = ui::every(kLookEvery, nil, ^(NSTimer *) { askWhatIsDue(); });
    askWhatIsDue();
}

const std::vector<Satellite> &all() { return s.list; }

void readKept() { load(); }

const Satellite *named(const std::string &name) {
    const std::string key = adif::sat::nameKey(name);
    if (key.empty()) return nullptr;
    for (const Satellite &one : s.list)
        if (adif::sat::nameKey(one.name) == key) return &one;
    // CelesTrak's name, which it went by before AMSAT's list came, or either part of it: "RADFXSAT (FOX-1B)".
    for (const Satellite &one : s.list) {
        const std::string &full = one.elements.name;
        const size_t open = full.find('(');
        if (adif::sat::nameKey(adif::sat::shortName(full)) == key || adif::sat::nameKey(full.substr(0, open)) == key ||
            (open != std::string::npos && adif::sat::nameKey(full.substr(open)) == key))
            return &one;
    }
    return nullptr;
}

const std::string &inHand() { return s.inHand; }

void setInHand(const std::string &name) {
    if (name == s.inHand) return;
    s.inHand = name;
    [[NSNotificationCenter defaultCenter] postNotificationName:ADIFSatelliteInHandChangedNotification object:nil];
}

std::string launched(const Satellite &one) {
    if (adif::sat::releasedFromIss(one.elements.objectId)) return tr("released from the ISS");
    auto it = s.catalog.find(one.elements.catalog);
    return it == s.catalog.end() || it->second.launched.empty() ? adif::sat::launchYear(one.elements.objectId) : it->second.launched;
}

static char catalogStatus(const Satellite &one) {
    auto it = s.catalog.find(one.elements.catalog);
    return it == s.catalog.end() ? '?' : it->second.status;
}

adif::sat::State stateOf(const Satellite &one) { return adif::sat::stateOf(catalogStatus(one), transmittersKnown(), !one.transmitters.empty(), one.reports); }

std::string stateName(adif::sat::State state) {
    switch (state) {
        case adif::sat::State::Active: return tr("Active");
        case adif::sat::State::Partial: return tr("Partly working");
        case adif::sat::State::Telemetry: return tr("Telemetry only");
        case adif::sat::State::NotHeard: return tr("Not heard lately");
        case adif::sat::State::Inactive: return tr("Not active");
        case adif::sat::State::Unknown: break;
    }
    return tr("Not known yet");
}

std::string lastHeard(const Satellite &one) {
    std::string last;
    for (const adif::sat::Heard &r : one.reports) last = std::max(last, r.last);
    return last.size() < 16 ? "" : last.substr(0, 10) + " " + last.substr(11, 5) + " UTC";
}

static std::string countsText(int heard, int telemetry, int notHeard) {
    std::string out;
    auto add = [&](const char *text, int n) {
        if (n) out += (out.empty() ? "" : ", ") + trf(text, {{"n", std::to_string(n)}});
    };
    add(N_("heard {n}"), heard), add(N_("telemetry only {n}"), telemetry), add(N_("not heard {n}"), notHeard);
    return out;
}

std::vector<std::string> reportLines(const Satellite &one) {
    std::vector<std::string> out;
    for (const adif::sat::Heard &r : one.reports)
        out.push_back((r.mode.empty() ? r.name : r.mode) + ": " + countsText(r.heard, r.telemetry, r.notHeard));
    return out;
}

std::string stateReason(const Satellite &one) {
    int heard = 0, telemetry = 0, notHeard = 0;
    for (const adif::sat::Heard &r : one.reports) heard += r.heard, telemetry += r.telemetry, notHeard += r.notHeard;
    const adif::sat::State state = stateOf(one);
    // Operators' reports, where the state is by them (adif::sat::stateOf).
    if (state == adif::sat::State::NotHeard || (state != adif::sat::State::Inactive && heard + telemetry))
        return trf("Reports to AMSAT, last 3 days: {counts}.", {{"counts", countsText(heard, telemetry, notHeard)}});
    switch (state) {
        case adif::sat::State::Active: return tr("SatNOGS DB lists a working transmitter.");
        case adif::sat::State::Partial: return tr("CelesTrak lists it as partly working; SatNOGS DB lists a working transmitter.");
        case adif::sat::State::Inactive:
            if (catalogStatus(one) == 'D') return tr("CelesTrak lists it as no longer in orbit.");
            return catalogStatus(one) == '-' ? tr("CelesTrak lists it as not working.") : tr("SatNOGS DB lists no working transmitter.");
        default: break;
    }
    return tr("SatNOGS DB's list of working transmitters hasn't come yet.");
}

bool transmittersKnown() { return !s.transmitters.empty(); }

std::string status() {
    const long long at = downloadedAt();
    if (s.list.empty()) {
        if (ADIFOffline()) return ADIFStd(ADIFOfflineReason());
        if (ADIFSlowNetwork()) return ADIFStd(ADIFSlowNetworkReason());
        if (s.askingElements) return tr("Asking CelesTrak for the satellites…");
        if (!s.problem.empty()) return trf("CelesTrak: {why}", {{"why", s.problem}});
        return tr("No satellites yet: their orbits come from CelesTrak.");
    }
    std::string line = trf("{n} satellites; orbits from CelesTrak, downloaded {date} UTC.",
                           {{"n", std::to_string(s.list.size())}, {"date", utc(at, "%Y-%m-%d %H:%M")}});
    // Why old elements are old; a refusal while they are fresh is only CelesTrak with nothing newer to give.
    if (!s.problem.empty() && difftime(time(nullptr), (time_t)at) > kStaleAfter)
        line += " " + trf("CelesTrak: {why}", {{"why", s.problem}});
    return line;
}

std::string refreshNow() {
    if (ADIFOffline()) return ADIFStd(ADIFOfflineReason());
    if (ADIFSlowNetwork()) return ADIFStd(ADIFSlowNetworkReason());
    askWhatIsDue();
    if (s.askingElements) return tr("Asking CelesTrak for the satellites…");
    return trf("CelesTrak is asked every 2 hours at most; next at {time} UTC.",
               {{"time", utc(nextAt(Source::Elements).get64(), "%H:%M")}});
}

}  // namespace satellites
