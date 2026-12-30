// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's Home and Find: the Home view and its menu; a call, grid square, DXCC entity, POTA park or satellite found on the map from the
// toolbar's search field; and the status bar's last confirmations download and the filter bar's DXCC and POTA menus (On the Air's). Its
// parts: Home, Find, the last download, On the Air's menus (interface in MapInternal.h).
//
// Settings:  mapHomeView (stored key: never renamed).
// Network:   On the Air, a call typed is looked up in the callbook New QSO uses (QRZ.com or HamQTH, signed in, not in Offline Mode),
//            through Services/Lookup.h's ADIFCallbookClient.
// See:       docs/reference/map.md, "Moving around".
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Services/Country.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/Network.h"
#import "Services/PotaParks.h"
#import "Services/Satellites.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#include "adif_enrich.h"
#include "adif_geo.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>

using namespace adifhost;

namespace map {

#pragma mark - Home

// Your station in the middle, or the view you set as Home (mapHomeView: lon, lat, zoom).

void goHomeView() {
    std::vector<std::string> v = settings::mapHomeView.items();
    if (v.size() == 3) [mw.view showLon:std::atof(v[0].c_str()) lat:std::atof(v[1].c_str()) zoom:std::atof(v[2].c_str())];
    else [mw.view goHome];
}

void fillHomeMenu(NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    NSMenuItem *set = [menu addItemWithTitle:T(@"Set Home View to This") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(set, ^{
        double lon, lat, zoom;
        if (![mw.view viewLon:&lon lat:&lat zoom:&zoom]) return;
        char v[64];
        snprintf(v, sizeof v, "%.5f,%.5f,%.4f", lon, lat, zoom);
        settings::mapHomeView.set(v);
    });
    NSMenuItem *reset = [menu addItemWithTitle:T(@"Forget Home View (Your Station)") action:nil keyEquivalent:@""];
    reset.enabled = !settings::mapHomeView.get().empty();
    ADIFBlockMenuItem(reset, ^{ settings::mapHomeView.clear(); });
}

#pragma mark - Find

// A call (your QSOs, a spot), a grid square, a DXCC entity, a POTA park.

struct ADIFFound {
    std::string title;
    NSString *symbol;
    void (^choose)(void);
};

static std::string findQuery(const std::string &typed) {
    std::string q;
    for (char c : typed)
        if (!isspace((unsigned char)c)) q += (char)toupper((unsigned char)c);
    return q;
}

// Typed text that is a callsign (letters, a digit, maybe a /portable part) and not a grid square.
static bool callLike(const std::string &q) {
    if (q.size() < 3 || q.size() > 14) return false;
    bool digit = false, letter = false;
    for (char c : q) {
        if (isdigit((unsigned char)c)) digit = true;
        else if (isalpha((unsigned char)c)) letter = true;
        else if (c != '/') return false;
    }
    double lat, lon;
    if ((q.size() == 4 || q.size() == 6 || q.size() == 8) && isalpha((unsigned char)q[0]) && adif::gridToLatLon(q, &lat, &lon)) return false;
    return digit && letter;
}

static uint64_t findToken = 0;  // the latest search to place a station: an older answer is dropped

// Where a station is without asking anyone: a spot's place, your latest QSO's grid, then its country's centre. `where` says which.
static bool localPlace(const std::string &call, double *lat, double *lon, std::string *where) {
    std::string key = adif::lookupCall(call);
    for (const ADIFMapSpot &ms : mw.view.spots)
        if (ms.spot.activator == call && (ms.lat || ms.lon)) return *lat = ms.lat, *lon = ms.lon, *where = tr("its spot"), true;
    for (const adif::MapQso &q : mw.data.qsos)
        if (adif::lookupCall(q.call) == key && adif::gridToLatLon(q.grid, lat, lon)) return *where = tr("your log"), true;
    adif::CountryInfo info;
    if (ADIFCountries().lookup(call, &info)) return *lat = info.lat, *lon = info.lon, *where = info.name, true;
    return false;
}

// What the find's card says under the call: lines of text, the distance from you last.
static void placeCall(const std::string &call, double lat, double lon, const std::string &how, std::vector<std::string> lines) {
    if (std::string d = homeDistance(lat, lon); !d.empty()) lines.push_back(trf("{distance} from you", {{"distance", d}}));
    NSMutableArray *card = [NSMutableArray array];
    for (const std::string &s : lines)
        if (!s.empty()) [card addObject:ADIFString(s)];
    [mw.view clearFound];
    [mw.view showLon:lon lat:lat zoom:std::max(mw.view.zoom, 6.0)];
    [mw.view setFoundLon:lon lat:lat label:call lines:card];
    setStatus(how);
}

// Find a station and zoom to it with a distinct marker: the callbook New QSO uses (QRZ.com or HamQTH, signed in, not in Offline
// Mode) gives its address or grid; failing that, what is known locally.
static void locateCall(const std::string &call) {
    uint64_t token = ++findToken;
    std::string lookup = settings::qsoLookup.get();
    NSInteger source = lookup == "qrz" ? ADIFSourceQRZ : lookup == "hamqth" ? ADIFSourceHamQTH : -1;
    std::string service = source < 0 ? std::string() : ADIFStd(ADIFSourceName((ADIFSource)source));
    std::string key = adif::lookupCall(call);
    auto fallback = [call, service]() {
        double lat, lon;
        std::string where;
        if (localPlace(call, &lat, &lon, &where)) {
            adif::CountryInfo info;
            std::vector<std::string> lines;
            if (const adif::MapQso *q = [&]() -> const adif::MapQso * {
                    for (const adif::MapQso &x : mw.data.qsos)
                        if (adif::lookupCall(x.call) == adif::lookupCall(call) && !x.name.empty()) return &x;
                    return nullptr;
                }())
                lines.push_back(q->name);
            if (ADIFCountries().lookup(call, &info))
                lines.push_back(info.name + ", " + info.continent + "  \u00B7  CQ " + std::to_string(info.cq) + "  ITU " + std::to_string(info.itu));
            lines.push_back(trf("Shown at {where}", {{"where", where}}));
            placeCall(call, lat, lon, trf("{call}: not in a callbook; shown at {where}.", {{"call", call}, {"where", where}}), lines);
        }
        else setStatus(trf("Nothing found for {call}.", {{"call", call}}));
    };
    if (key.empty() || source < 0 || ADIFOffline() || !integrations::usableUser(source == ADIFSourceQRZ ? "qrz-xml" : "hamqth"))
        return fallback();
    if (!mw.callbook || mw.callbookSource != source) {
        mw.callbook = [[ADIFCallbookClient alloc] initWithSource:(ADIFSource)source agent:@"ADIFLint-" ADIFLINT_VERSION];
        mw.callbookSource = source;
    }
    setStatus(trf("asking {service} for {call}…", {{"service", service}, {"call", call}}));
    [mw.callbook lookup:ADIFString(key)
             completion:^(BOOL found, const std::map<std::string, std::string> &raw, NSString *, BOOL fatal) {
                 if (fatal) mw.callbook = nil;
                 if (token != findToken) return;
                 if (found) {
                     adif::FieldMap f = source == ADIFSourceQRZ ? adif::mapQrz(raw) : adif::mapHamQth(raw);
                     double lat = 0, lon = 0;
                     bool exact = adif::locationToDegrees(f["LAT"], true, &lat) && adif::locationToDegrees(f["LON"], false, &lon);
                     if (exact || adif::gridToLatLon(f["GRIDSQUARE"], &lat, &lon))
                         return placeCall(call, lat, lon, trf("{call}: located by {service}.", {{"call", call}, {"service", service}}),
                                          {f["NAME"], f["QTH"], (f["STATE"].empty() ? "" : f["STATE"] + ", ") + f["COUNTRY"],
                                           (f["GRIDSQUARE"].empty() ? "" : trf("Grid {grid}", {{"grid", f["GRIDSQUARE"]}})) +
                                               (f["IOTA"].empty() ? "" : "  \u00B7  IOTA " + f["IOTA"])});
                 }
                 fallback();
             }];
}

// What the map has for the search, the most exact first: a grid square typed; the calls in the log, then spotted; the DXCC entities
// worked; POTA's parks (by reference or name). At most 20.
static std::vector<ADIFFound> findOnMap(const std::string &typed) {
    std::string q = findQuery(typed);
    std::vector<ADIFFound> out;
    if (q.empty()) return out;
    auto contains = [&](const std::string &text) {
        std::string t = text;
        for (char &c : t) c = (char)toupper((unsigned char)c);
        return t.find(q) != std::string::npos;
    };
    double lat, lon;
    if ((q.size() == 4 || q.size() == 6 || q.size() == 8) && isalpha((unsigned char)q[0]) && adif::gridToLatLon(q, &lat, &lon)) {
        std::string grid = q.substr(0, 4), full = q;
        out.push_back({trf("Grid square {grid}", {{"grid", q}}), @"square.grid.3x3", ^{
                           double w, s, e, n, clat, clon;
                           if (adif::gridBounds(full, &w, &s, &e, &n) && adif::gridToLatLon(full, &clat, &clon)) {
                               double pw = (e - w) * 1.5, ph = (n - s) * 1.5;  // room round the box
                               [mw.view showPlaceWest:w - pw south:s - ph east:e + pw north:n + ph];
                               char at[64];
                               snprintf(at, sizeof at, "%.4f\u00B0%c  %.4f\u00B0%c", fabs(clat), clat < 0 ? 'S' : 'N',
                                        fabs(clon), clon < 0 ? 'W' : 'E');
                               NSMutableArray *card = [NSMutableArray arrayWithObject:ADIFString(at)];
                               if (std::string d = homeDistance(clat, clon); !d.empty())
                                   [card addObject:ADIFString(trf("{distance} from you", {{"distance", d}}))];
                               [mw.view clearFound];
                               [mw.view setFoundGrid:full lines:card];
                           }
                           ADIFMapHit h;
                           h.kind = ADIFMapHit::Empty, h.square = grid;
                           for (size_t i = 0; i < mw.data.squares.size(); ++i)
                               if (mw.data.squares[i].grid == grid) h.kind = ADIFMapHit::Square, h.index = i;
                           [mw.view selectHit:h];
                       }});
    }
    satellites::readKept();
    const std::string satellite = adif::sat::nameKey(typed);
    const satellites::Satellite *exact = satellites::named(typed);
    int others = 0;
    if (exact) {
        const long long catalog = exact->elements.catalog;
        out.push_back({trf("Satellite {name}", {{"name", exact->name}}), @"dot.radiowaves.up.forward", ^{ showSatellite(catalog); }});
    }
    if (satellite.size() >= 2)
        for (const satellites::Satellite &s : satellites::all()) {
            if (&s == exact || others == 6) continue;
            if (adif::sat::nameKey(s.name).find(satellite) == std::string::npos && adif::sat::nameKey(s.elements.name).find(satellite) == std::string::npos) continue;
            const long long catalog = s.elements.catalog;
            ++others;
            out.push_back({trf("Satellite {name}", {{"name", s.name}}), @"dot.radiowaves.up.forward", ^{ showSatellite(catalog); }});
        }
    if (onAir() && callLike(q)) {
        std::string call = q;
        out.push_back({trf("Locate {call} on the map", {{"call", call}}), @"mappin.and.ellipse", ^{ locateCall(call); }});
    }
    std::map<std::string, std::vector<size_t>> calls;  // the log's, as the filters keep them
    for (size_t i = 0; i < mw.data.qsos.size(); ++i)
        if (contains(mw.data.qsos[i].call)) calls[mw.data.qsos[i].call].push_back(i);
    std::vector<std::pair<std::string, std::vector<size_t>>> byCall(calls.begin(), calls.end());
    // The very call first.
    std::stable_sort(byCall.begin(), byCall.end(), [&](const auto &a, const auto &b) { return (a.first == q) > (b.first == q); });
    for (size_t k = 0; k < byCall.size() && k < 8; ++k) {
        std::vector<size_t> qsos = byCall[k].second;
        out.push_back({trp("{call}: {n} QSO", "{call}: {n} QSOs", (long long)qsos.size(), {{"call", byCall[k].first}}), @"person.crop.circle", ^{
                           // Chosen on the map at its square, else its entity; its QSOs in the list.
                           const adif::MapQso &first = mw.data.qsos[qsos[0]];
                           std::string grid4 = first.grid.substr(0, std::min<size_t>(4, first.grid.size()));
                           for (char &c : grid4) c = (char)toupper((unsigned char)c);
                           ADIFMapHit h;
                           for (size_t i = 0; i < mw.data.squares.size() && h.kind == ADIFMapHit::None; ++i)
                               if (mw.data.squares[i].grid == grid4) h.kind = ADIFMapHit::Square, h.index = i, h.square = grid4;
                           for (size_t i = 0; i < mw.dxcc.size() && h.kind == ADIFMapHit::None; ++i)
                               if (std::find(mw.dxcc[i].qsos.begin(), mw.dxcc[i].qsos.end(), qsos[0]) != mw.dxcc[i].qsos.end())
                                   h.kind = ADIFMapHit::Dxcc, h.index = i, h.square = adif::squareAt(mw.dxcc[i].lon, mw.dxcc[i].lat);
                           if (h.kind != ADIFMapHit::None) {
                               [mw.view selectHit:h];
                               centerChosen();
                           }
                           showList(qsos);
                       }});
    }
    std::set<std::string> spotted;
    for (const ADIFMapSpot &ms : mw.view.spots)
        if (out.size() < 20 && contains(ms.spot.activator) && spotted.insert(ms.spot.activator + "|" + ms.spot.band).second) {
            std::string call = ms.spot.activator, band = ms.spot.band;
            out.push_back({trf("{call}: spotted on {band} {mode}", {{"call", call}, {"band", band}, {"mode", ms.spot.mode}}),
                           @"antenna.radiowaves.left.and.right", ^{ chooseSpot(call, band); }});
        }
    for (size_t i = 0; i < mw.dxcc.size() && out.size() < 20; ++i)
        if (q.size() >= 3 && contains(mw.dxcc[i].name)) {
            size_t at = i;
            out.push_back({trp("{entity}: DXCC entity, {n} QSO", "{entity}: DXCC entity, {n} QSOs", (long long)mw.dxcc[i].qsos.size(),
                               {{"entity", mw.dxcc[i].name}}),
                           @"globe", ^{
                               ADIFMapHit h;
                               h.kind = ADIFMapHit::Dxcc, h.index = at, h.square = adif::squareAt(mw.dxcc[at].lon, mw.dxcc[at].lat);
                               [mw.view selectHit:h];
                               centerChosen();
                           }});
        }
    const adif::PotaParks &parks = ADIFPotaParks();
    for (size_t i = 0; i < parks.size() && out.size() < 20 && q.size() >= 3; ++i) {
        const adif::PotaPark &p = parks.parks()[i];
        if (!p.placed || (!contains(p.ref) && !contains(p.name))) continue;
        size_t at = i;
        out.push_back({p.ref + "  " + p.name, @"leaf", ^{
                           const adif::PotaPark &park = ADIFPotaParks().parks()[at];
                           [mw.view showPlaceWest:park.lon - 0.3 south:park.lat - 0.2 east:park.lon + 0.3 north:park.lat + 0.2];
                           ADIFMapHit h;
                           h.kind = ADIFMapHit::Pota, h.index = at, h.square = adif::squareAt(park.lon, park.lat);
                           [mw.view selectHit:h];
                       }});
    }
    return out;
}

void fillFindMenu(NSMenu *menu) {
    [menu removeAllItems];
    std::vector<ADIFFound> found = findOnMap(ADIFStd(mw.findField.stringValue));
    if (found.empty()) {
        [menu addItemWithTitle:T(@"Nothing on the map matches") action:nil keyEquivalent:@""].enabled = NO;
        return;
    }
    for (const ADIFFound &f : found) {
        NSMenuItem *item = [menu addItemWithTitle:ADIFString(f.title) action:nil keyEquivalent:@""];
        item.image = [NSImage imageWithSystemSymbolName:f.symbol accessibilityDescription:nil];
        void (^choose)(void) = f.choose;
        ADIFBlockMenuItem(item, ^{
            [mw.view clearFound];
            choose();
        });
    }
}

void findTyped() {
    [mw.view clearFound];
    std::string q = findQuery(ADIFStd(mw.findField.stringValue));
    satellites::readKept();
    double lat, lon;  // "AO91" is a grid square too: then the menu has both
    if (const satellites::Satellite *s = satellites::named(q); s && !adif::gridToLatLon(q, &lat, &lon)) return showSatellite(s->elements.catalog);
    if (onAir() && callLike(q)) return locateCall(q);  // On the Air: a call goes to its place, not a menu
    std::vector<ADIFFound> found = findOnMap(ADIFStd(mw.findField.stringValue));
    if (found.empty()) {
        if (mw.findField.stringValue.length) setStatus(trf("Nothing on the map matches “{text}”.", {{"text", ADIFStd(mw.findField.stringValue)}}));
        return;
    }
    if (found.size() == 1) return found[0].choose();
    [mw.findMenu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(anchorFor(mw.findField).bounds) + 4) inView:anchorFor(mw.findField)];
}

#pragma mark - The last download, and the DXCC and POTA menus

void fillSynced() {
    if (!mw.synced) return;
    std::string latest, tip;
    for (const auto &[kept, name] : std::vector<std::pair<const settings::Text *, const char *>>{
             {&settings::lastDownloadLoTW, "LoTW"}, {&settings::lastDownloadQRZ, "QRZ.com"}, {&settings::lastDownloadEQSL, "eQSL"}}) {
        std::string at = kept->get();  // "YYYY-MM-DD HH:MM UTC"
        latest = std::max(latest, at);
        tip += std::string(tip.empty() ? "" : "\n") + name + ": " + (at.empty() ? tr("never") : at);
    }
    mw.synced.title = latest.empty() ? T(@"QSL: never synced") : TF(@"QSL synced {when}", @{@"when" : ADIFString(latest.substr(0, 10))});
    mw.synced.toolTip = ADIFString(tr("Confirmations last downloaded (Uploads & Confirmations); click to open it") + "\n" + tip);
}

}  // namespace map
