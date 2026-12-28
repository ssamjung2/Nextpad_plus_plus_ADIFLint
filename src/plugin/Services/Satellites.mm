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
constexpr double kStaleAfter = 24 * 3600;     // elements older than this say why they are

NSString *const kElementsUrl = @"https://celestrak.org/NORAD/elements/gp.php?GROUP=amateur&FORMAT=csv";
NSString *const kCatalogUrl = @"https://celestrak.org/satcat/records.php?GROUP=amateur&FORMAT=csv";
NSString *const kTransmittersUrl = @"https://db.satnogs.org/api/transmitters/?format=json&alive=true";

struct {
    bool wanted = false, loaded = false;
    bool client[2] = {false, false};  // who wants them, by Client
    std::string inHand;
    bool askingElements = false, askingTransmitters = false, askingCatalog = false;
    std::vector<Satellite> list;
    std::map<long long, Transmitters> transmitters;  // by catalog number
    std::map<long long, adif::sat::CatalogEntry> catalog;  // by catalog number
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
                                              : "/ADIFLint-satnogs.json");
}

// When the elements were downloaded (their copy's date), 0 with none.
long long downloadedAt() {
    struct stat st{};
    const std::string path = pathOf(Source::Elements);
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

// The satellites from CelesTrak's CSV; false, the ones there kept, when it holds none.
bool useElements(NSData *body) {
    std::vector<Satellite> fresh;
    for (adif::sat::Elements &e : adif::sat::parseOmmCsv(std::string_view((const char *)body.bytes, body.length))) {
        adif::sat::Orbit orbit(e);
        if (!orbit.ok()) continue;
        std::string name = adif::sat::shortName(e.name);
        fresh.push_back({std::move(e), std::move(name), std::move(orbit), {}});
    }
    if (fresh.empty()) return false;
    s.list = std::move(fresh);
    giveTransmitters();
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
                                       : settings::satelliteTransmittersNextAt;
}

bool due(Source source) {
    const long long now = (long long)time(nullptr), next = nextAt(source).get64();
    return now >= next || next > now + kLongestWait;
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

void askWhatIsDue() {
    if (!s.wanted || ADIFOffline() || ADIFSlowNetwork()) return;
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

adif::sat::State stateOf(const Satellite &one) { return adif::sat::stateOf(catalogStatus(one), transmittersKnown(), !one.transmitters.empty()); }

std::string stateName(adif::sat::State state) {
    switch (state) {
        case adif::sat::State::Active: return tr("Active");
        case adif::sat::State::Partial: return tr("Partly working");
        case adif::sat::State::Inactive: return tr("Not active");
        case adif::sat::State::Unknown: break;
    }
    return tr("Not known yet");
}

std::string stateReason(const Satellite &one) {
    switch (stateOf(one)) {
        case adif::sat::State::Active: return tr("SatNOGS DB lists a working transmitter.");
        case adif::sat::State::Partial: return tr("CelesTrak lists it as partly working; SatNOGS DB lists a working transmitter.");
        case adif::sat::State::Inactive:
            if (catalogStatus(one) == 'D') return tr("CelesTrak lists it as no longer in orbit.");
            return catalogStatus(one) == '-' ? tr("CelesTrak lists it as not working.") : tr("SatNOGS DB lists no working transmitter.");
        case adif::sat::State::Unknown: break;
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
