// More Filters: the places, records and dates the Map shows, and the toolbar's tags for the filters on.
#import "Panels/Map/MapInternal.h"
#import "L10n.h"
#import "Country.h"
#import "PotaParks.h"
#import "PluginHost.h"
#import "Spots.h"
#import "ToolWindow.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_regions.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <set>

using namespace adifhost;

namespace worldmap {

// ── More Filters: places ──

const char *const kContinents[7] = {"AF", "AN", "AS", "EU", "NA", "OC", "SA"};

std::vector<std::string> splitSetting(const char *key, char sep) {
    std::string v = setting(key);
    std::vector<std::string> out;
    for (size_t b = 0; b <= v.size();) {
        size_t e = v.find(sep, b);
        if (e == std::string::npos) e = v.size();
        std::string item = v.substr(b, e - b);
        while (!item.empty() && item.front() == ' ') item.erase(item.begin());
        while (!item.empty() && item.back() == ' ') item.pop_back();
        if (!item.empty()) out.push_back(item);
        b = e + 1;
    }
    return out;
}

void saveSetting(const char *key, const std::vector<std::string> &items, char sep) {
    std::string v;
    for (const std::string &i : items) v += (v.empty() ? "" : std::string(1, sep)) + i;
    setSetting(key, v);
}

// The places the Filters keep, as saved: continents, DXCC (names or numbers), zones, states,
// counties, regions and POTA locations.
adif::MapFilter savedPlaceFilter() {
    adif::MapFilter f;
    for (const std::string &c : splitSetting("mapFilterContinents", ',')) f.continents.insert(c);
    for (const std::string &d : splitSetting("mapFilterDxcc", ';')) {
        if (std::all_of(d.begin(), d.end(), [](char c) { return c >= '0' && c <= '9'; })) {
            f.dxcc.insert(std::atoi(d.c_str()));
            continue;
        }
        for (const adif::CountryInfo &c : ADIFCountries().all())
            if (strcasecmp(c.name.c_str(), d.c_str()) == 0) f.dxcc.insert(c.dxcc);
        if (f.dxcc.empty()) f.dxcc.insert(-1);  // a name the country data doesn't know matches nothing
    }
    for (const std::string &z : splitSetting("mapFilterCq", ',')) f.cq.insert(std::atoi(z.c_str()));
    for (const std::string &z : splitSetting("mapFilterItu", ',')) f.itu.insert(std::atoi(z.c_str()));
    for (const std::string &st : splitSetting("mapFilterStates", ',')) f.states.insert(st);
    for (const std::string &c : splitSetting("mapFilterCounties", ';')) {
        const adif::AreaIndex &counties = adif::areaIndex(adif::Overlay::UsCounties);
        size_t i = counties.byCounty(c);
        f.counties.insert(i == adif::AreaIndex::npos ? c : counties.area(i).name);
    }
    for (const std::string &r : splitSetting("mapFilterRegions", ',')) f.regions.insert(r);
    for (const std::string &l : splitSetting("mapFilterPota", ',')) f.potaLocations.insert(l);
    double km = std::atof(setting("mapFilterWithinKm").c_str()), lat, lon;  // only with a home to measure from
    if (km > 0 && !mw.home.empty() && adif::gridToLatLon(mw.home, &lat, &lon)) f.withinKm = km, f.homeLat = lat, f.homeLon = lon;
    f.records = number("mapFilterRecords", 0, 3);
    return f;
}

size_t placeKinds(const adif::MapFilter &f) {
    return !f.continents.empty() + !f.dxcc.empty() + !f.cq.empty() + !f.itu.empty() + !f.states.empty() + !f.counties.empty() + !f.regions.empty() +
           !f.potaLocations.empty() + (f.withinKm > 0) + (f.records > 0);
}

// More Filters' kinds of record.
const char *const kRecordKinds[4] = {N_("All records"), N_("Without a grid square"), N_("Possible duplicates"), N_("With problems (Check Log)")};

// "Within 1,500 km" (or miles, as the list measures).
std::string withinText(double km) {
    bool miles = setting("mapListUnits") == "mi";
    return ADIFStd(TF(miles ? @"Within {n} mi" : @"Within {n} km", @{@"n" : @(std::lround(miles ? km / 1.609344 : km))}));
}

const char *const kContinentNames[7] = {N_("Africa"), N_("Antarctica"), N_("Asia"), N_("Europe"), N_("North America"), N_("Oceania"), N_("South America")};

// The toolbar's continent: All, one of them, or "2 continents" when More Filters chose more.
void fillContinentPopup() {
    NSPopUpButton *p = mw.continentPopup;
    if (!p) return;
    std::vector<std::string> chosen = splitSetting("mapFilterContinents", ',');
    [p removeAllItems];
    [p addItemWithTitle:T(@"All continents")];
    for (int i = 0; i < 7; ++i) {
        [p addItemWithTitle:ADIFString(tr(kContinentNames[i]))];
        p.lastItem.representedObject = @(kContinents[i]);
    }
    if (chosen.size() > 1) {
        [p addItemWithTitle:TF(@"{n} continents", @{@"n" : @(chosen.size())})];
        [p selectItem:p.lastItem];
    } else if (chosen.size() == 1) {
        NSInteger at = [p indexOfItemWithRepresentedObject:ADIFString(chosen[0])];
        [p selectItemAtIndex:at > 0 ? at : 0];
    } else {
        [p selectItemAtIndex:0];
    }
}

void refresh();
void refreshSpots();
void fillPlaceControls();
void fillSpotsPopover();
void chooseQuickView(NSInteger row);
std::string entityName(int dxcc, const std::string &call);

// The filters on that the toolbar doesn't show (More Filters' places; in Live, the dates and
// confirmation, which the spots don't follow, and the Quick View), each a tag: click it to remove it.
void fillFilterChips() {
    if (!mw.chips) return;
    for (NSView *v in [mw.chips.arrangedSubviews copy]) {
        [mw.chips removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    auto chip = [&](const std::string &title, void (^clear)(void)) {
        NSButton *b = [NSButton buttonWithTitle:ADIFString(title + "  \u2715") target:nil action:nil];
        b.bezelStyle = NSBezelStyleInline;
        b.controlSize = NSControlSizeSmall;
        b.font = theme::small();
        b.toolTip = T(@"Remove this filter");
        b.accessibilityLabel = TF(@"Remove the filter {name}", @{@"name" : ADIFString(title)});
        b.identifier = @"map.chip";
        ADIFOnAction(b, clear);
        [mw.chips addArrangedSubview:b];
    };
    auto list = [](const std::vector<std::string> &items) {
        std::string out;
        for (size_t i = 0; i < items.size() && i < 2; ++i) out += (out.empty() ? "" : ", ") + items[i];
        if (items.size() > 2) out += ", +" + std::to_string(items.size() - 2);
        return out;
    };
    struct Place {
        const char *setting;
        char sep;
        const char *label;  // "" for none
    };
    static const Place kPlaces[] = {{"mapFilterDxcc", ';', N_("DXCC")},  {"mapFilterCq", ',', N_("CQ")},       {"mapFilterItu", ',', N_("ITU")},
                                    {"mapFilterStates", ',', ""},       {"mapFilterCounties", ';', ""},       {"mapFilterRegions", ',', ""},
                                    {"mapFilterPota", ',', N_("POTA")}};
    for (const Place &pl : kPlaces) {
        std::vector<std::string> items = splitSetting(pl.setting, pl.sep);
        if (items.empty()) continue;
        if (std::string(pl.setting) == "mapFilterDxcc")
            for (std::string &d : items)
                if (std::all_of(d.begin(), d.end(), [](char c) { return c >= '0' && c <= '9'; })) d = entityName(std::atoi(d.c_str()), "");
        std::string which = pl.setting;
        chip((*pl.label ? tr(pl.label) + " " : "") + list(items), ^{
            setSetting(which.c_str(), "");
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
    }
    if (double km = std::atof(setting("mapFilterWithinKm").c_str()); km > 0 && !mw.home.empty())
        chip(withinText(km), ^{
            setSetting("mapFilterWithinKm", "");
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
    if (int kind = number("mapFilterRecords", 0, 3); kind > 0)
        chip(tr(kRecordKinds[kind]), ^{
            setSetting("mapFilterRecords", "0");
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
    if (live()) {
        for (NSPopUpButton *p : {mw.dates, mw.confirmed})
            if (p.indexOfSelectedItem > 0) {
                NSPopUpButton *popup = p;
                chip(ADIFStd(p.titleOfSelectedItem), ^{
                    [popup selectItemAtIndex:0];
                    refresh();
                });
            }
        if (mw.spotLens > 0 && mw.quickRows && (size_t)mw.spotLens < mw.quickRows.rows.size())
            chip(mw.quickRows.rows[(size_t)mw.spotLens].title, ^{ chooseQuickView(0); });
        for (auto [key, label] : {std::pair{"mapSpotsStations", N_("Spotted: {calls}")}, std::pair{"mapSpotsSpotters", N_("Heard by: {calls}")}})
            if (std::vector<std::string> calls = splitSetting(key, ','); !calls.empty()) {
                std::string k = key;
                chip(trf(label, {{"calls", list(calls)}}), ^{
                    setSetting(k.c_str(), "");
                    if (mw.filterPopover) fillPlaceControls();
                    refreshSpots();
                });
            }
        if (flag("mapSpotsOnly", false))
            chip(trf("Who hears {call}", {{"call", setting("mapSpotsOnlyCall").empty() ? setting("stationCall") : setting("mapSpotsOnlyCall")}}), ^{
                saveFlag("mapSpotsOnly", false);
                if (mw.filterPopover) fillPlaceControls();
                refreshSpots();
            });
        if (dxOnlyEntity())  // short: the toolbar wraps less (Sources and Filters names the country)
            chip(tr("Only DX"), ^{
                setSetting("mapSpotsDxOnly", "0");
                fillSpotsPopover();
                refreshSpots();
            });
    }
    mw.chips.hidden = mw.chips.arrangedSubviews.count == 0;
}

void updateFilterButton() {
    size_t n = placeKinds(savedPlaceFilter()), spotKinds = 0;
    mw.moreFilters.title = n ? [NSString stringWithFormat:T(@"More Filters (%zu)..."), n] : T(@"More Filters...");
    // Clear says how many filters are on, and its tooltip which, in a line ("20m · FT8 · New band").
    std::vector<std::string> active;
    for (NSPopUpButton *p : {mw.band, mw.mode})
        if (p.indexOfSelectedItem > 0) active.push_back(ADIFStd(p.titleOfSelectedItem));
    if (!live()) {
        for (NSPopUpButton *p : {mw.dates, mw.confirmed})
            if (p.indexOfSelectedItem > 0) active.push_back(ADIFStd(p.titleOfSelectedItem));
    } else {
        if (mw.spotLens > 0 && mw.quickRows && (size_t)mw.spotLens < mw.quickRows.rows.size()) active.push_back(mw.quickRows.rows[(size_t)mw.spotLens].title);
        std::string program = setting("mapSpotsProgram");
        if (!program.empty() && workflow() != 3) active.push_back(program == "-" ? tr("Plain DX only") : program);
        if (!setting("mapSpotsHidden").empty() && mw.spotSourceBar.indexOfSelectedItem > 0) active.push_back(ADIFStd(mw.spotSourceBar.titleOfSelectedItem));
        if (int home = dxOnlyEntity()) active.push_back(trf("Only DX: not {country}", {{"country", entityName(home, "")}}));
        for (auto [key, label] : {std::pair{"mapSpotsStations", N_("Spotted: {calls}")}, std::pair{"mapSpotsSpotters", N_("Heard by: {calls}")}})
            if (std::vector<std::string> calls = splitSetting(key, ','); !calls.empty()) {
                std::string all;
                for (const std::string &c : calls) all += (all.empty() ? "" : ", ") + c;
                active.push_back(trf(label, {{"calls", all}}));
                ++spotKinds;
            }
        if (flag("mapSpotsOnly", false)) {
            active.push_back(trf("Who hears {call}", {{"call", setting("mapSpotsOnlyCall").empty() ? setting("stationCall") : setting("mapSpotsOnlyCall")}}));
            ++spotKinds;
        }
        if (spotKinds) mw.moreFilters.title = [NSString stringWithFormat:T(@"More Filters (%zu)..."), n + spotKinds];  // its Spots too
    }
    if (n) active.push_back(trp("{n} more filter", "{n} more filters", (long long)n));
    std::string list;
    for (const std::string &a : active) list += (list.empty() ? "" : "  \u00B7  ") + a;
    mw.clearFilters.enabled = !active.empty();
    mw.clearFilters.title = active.empty() ? T(@"Clear") : TF(@"Clear ({n})", @{@"n" : @(active.size())});
    mw.clearFilters.toolTip = active.empty() ? T(@"Show every QSO again: all bands, modes, dates and places (and in Live, every spot)")
                                             : ADIFString(trf("Clear: {filters}", {{"filters", list}}));
    fillContinentPopup();
    fillFilterChips();
}

std::vector<std::string> tokens(NSTokenField *t) {
    std::vector<std::string> out;
    for (id o in [t.objectValue isKindOfClass:NSArray.class] ? (NSArray *)t.objectValue : @[])
        if ([o isKindOfClass:NSString.class] && [(NSString *)o length]) out.push_back(ADIFStd(o));
    return out;
}

void refresh();

// The popover's controls changed: save them, filter again.
void placeFiltersChanged() {
    std::vector<std::string> conts;
    for (int i = 0; i < 7; ++i)
        if (mw.continent[i].state == NSControlStateValueOn) conts.push_back(kContinents[i]);
    saveSetting("mapFilterContinents", conts, ',');
    saveSetting("mapFilterDxcc", tokens(mw.dxccTokens), ';');
    auto numbers = [](NSTextField *f, int max) {
        std::vector<std::string> out;
        for (NSString *part in [f.stringValue componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@", "]]) {
            int n = part.intValue;
            if (n >= 1 && n <= max) out.push_back(std::to_string(n));
        }
        return out;
    };
    saveSetting("mapFilterCq", numbers(mw.cqField, 40), ',');
    saveSetting("mapFilterItu", numbers(mw.ituField, 90), ',');
    std::vector<std::string> states;
    for (std::string st : tokens(mw.stateTokens)) {
        for (char &c : st) c = (char)toupper((unsigned char)c);
        states.push_back(st);
    }
    saveSetting("mapFilterStates", states, ',');
    saveSetting("mapFilterCounties", tokens(mw.countyTokens), ';');
    std::vector<std::string> pota;
    for (std::string l : tokens(mw.potaTokens)) {
        for (char &c : l) c = (char)toupper((unsigned char)c);
        pota.push_back(l);
    }
    saveSetting("mapFilterPota", pota, ',');
    saveFlag("mapFilterParks", mw.parksToo.state == NSControlStateValueOn);
    double within = mw.withinField.doubleValue;
    if (setting("mapListUnits") == "mi") within *= 1.609344;
    setSetting("mapFilterWithinKm", within > 0 ? std::to_string(std::lround(within)) : "");
    setSetting("mapFilterRecords", std::to_string(std::max<NSInteger>(0, mw.recordsPopup.indexOfSelectedItem)));
    refresh();
}

void fillPlaceControls() {
    adif::MapFilter f = savedPlaceFilter();
    for (int i = 0; i < 7; ++i) mw.continent[i].state = f.continents.count(kContinents[i]) ? NSControlStateValueOn : NSControlStateValueOff;
    auto set = [](NSTokenField *t, const std::vector<std::string> &items) {
        NSMutableArray *a = [NSMutableArray array];
        for (const std::string &i : items) [a addObject:ADIFString(i)];
        t.objectValue = a;
    };
    set(mw.dxccTokens, splitSetting("mapFilterDxcc", ';'));
    set(mw.stateTokens, splitSetting("mapFilterStates", ','));
    set(mw.countyTokens, splitSetting("mapFilterCounties", ';'));
    set(mw.potaTokens, splitSetting("mapFilterPota", ','));
    set(mw.spottedTokens, splitSetting("mapSpotsStations", ','));
    set(mw.heardByTokens, splitSetting("mapSpotsSpotters", ','));
    mw.spotsOnly.state = flag("mapSpotsOnly", false) ? NSControlStateValueOn : NSControlStateValueOff;
    mw.spotsOnlyCall.stringValue = ADIFString(setting("mapSpotsOnlyCall"));
    auto join = [](const std::vector<std::string> &v) {
        std::string out;
        for (const std::string &s : v) out += (out.empty() ? "" : ", ") + s;
        return ADIFString(out);
    };
    mw.cqField.stringValue = join(splitSetting("mapFilterCq", ','));
    mw.ituField.stringValue = join(splitSetting("mapFilterItu", ','));
    mw.parksToo.state = flag("mapFilterParks", false) ? NSControlStateValueOn : NSControlStateValueOff;
    bool miles = setting("mapListUnits") == "mi";
    double km = std::atof(setting("mapFilterWithinKm").c_str());
    mw.withinField.stringValue = km > 0 ? [NSString stringWithFormat:@"%ld", std::lround(miles ? km / 1.609344 : km)] : @"";
    mw.withinField.enabled = !mw.home.empty();
    mw.withinField.placeholderString = mw.home.empty() ? T(@"your grid first (Settings)") : T(@"anywhere");
    mw.withinUnits.stringValue = miles ? T(@"mi of your station") : T(@"km of your station");
    [mw.recordsPopup selectItemAtIndex:number("mapFilterRecords", 0, 3)];
    // Regions: a menu of checkable items, by kind.
    NSMenu *menu = mw.regions.menu;
    [menu removeAllItems];
    std::set<std::string> chosen = f.regions;
    [menu addItemWithTitle:chosen.empty() ? T(@"Any region") : TP(@"{n} region", @"{n} regions", (long long)chosen.size())
                    action:nil
             keyEquivalent:@""];
    std::string kind;
    for (const adif::UsRegion &r : adif::usRegions()) {
        if (r.kind != kind) {
            kind = r.kind;
            [menu addItem:[NSMenuItem separatorItem]];
            NSMenuItem *head = [menu addItemWithTitle:ADIFString(tr(kind)) action:nil keyEquivalent:@""];
            head.enabled = NO;
        }
        NSMenuItem *item = [menu addItemWithTitle:ADIFString(tr(r.name)) action:nil keyEquivalent:@""];
        item.state = chosen.count(r.id) ? NSControlStateValueOn : NSControlStateValueOff;
        item.indentationLevel = 1;
        std::string id = r.id;
        ADIFBlockMenuItem(item, ^{
            std::vector<std::string> ids = splitSetting("mapFilterRegions", ',');
            auto it = std::find(ids.begin(), ids.end(), id);
            if (it == ids.end()) ids.push_back(id);
            else ids.erase(it);
            saveSetting("mapFilterRegions", ids, ',');
            fillPlaceControls();
            refresh();
        });
    }
}

// More Filters: a popover of places to keep. Changes apply as they're made.
void showMoreFilters() {
    if (!mw.filterPopover) {
        mw.completers = [NSMutableArray array];
        auto tokenField = [](NSString *ident, NSString *placeholder, NSArray<NSString *> *candidates, NSString *separators) {
            NSTokenField *t = [[NSTokenField alloc] initWithFrame:NSMakeRect(0, 0, 380, 24)];
            t.identifier = ident;
            t.placeholderString = T(placeholder);
            t.tokenizingCharacterSet = [NSCharacterSet characterSetWithCharactersInString:separators];
            ADIFTokenCompleter *c = [[ADIFTokenCompleter alloc] init];
            c.candidates = candidates;
            t.delegate = c;
            [mw.completers addObject:c];
            [t.widthAnchor constraintEqualToConstant:380].active = YES;
            ADIFOnAction(t, ^{ placeFiltersChanged(); });
            return t;
        };
        NSMutableArray *dxccNames = [NSMutableArray array];
        std::set<std::string> seen;
        for (const adif::CountryInfo &c : ADIFCountries().all())
            if (seen.insert(c.name).second) [dxccNames addObject:ADIFString(c.name)];
        NSMutableArray *states = [NSMutableArray array], *counties = [NSMutableArray array], *locations = [NSMutableArray array];
        const adif::AreaIndex &st = adif::areaIndex(adif::Overlay::UsStates), &co = adif::areaIndex(adif::Overlay::UsCounties);
        for (size_t i = 0; i < st.size(); ++i) [states addObject:ADIFString(st.area(i).name)];
        for (size_t i = 0; i < co.size(); ++i) [counties addObject:ADIFString(co.area(i).name)];
        std::set<std::string> locs;
        for (const adif::PotaPark &p : ADIFPotaParks().parks())
            for (size_t b = 0; b <= p.location.size();) {
                size_t e = p.location.find(',', b);
                if (e == std::string::npos) e = p.location.size();
                if (e > b) locs.insert(p.location.substr(b, e - b));
                b = e + 1;
            }
        for (const std::string &l : locs) [locations addObject:ADIFString(l)];
        mw.dxccTokens = tokenField(@"map.filter.dxcc", N(@"Countries (DXCC), e.g. Italy, Canada"), dxccNames, @";");
        mw.stateTokens = tokenField(@"map.filter.states", N(@"US states, e.g. WI, IL"), states, @", ");
        mw.countyTokens = tokenField(@"map.filter.counties", N(@"US counties, e.g. WI,Dane; WI,Milwaukee"), counties, @";");
        mw.potaTokens = tokenField(@"map.filter.pota", N(@"POTA locations, e.g. US-WI, CA-ON"), locations, @", ");
        // Spots (Live): the stations on the air and those that heard them, from the calls in the spots now.
        NSMutableOrderedSet<NSString *> *onAir = [NSMutableOrderedSet orderedSet], *listening = [NSMutableOrderedSet orderedSet];
        for (const adif::Spot &sp : spotfeeds::spots().spots()) {
            if (!sp.activator.empty()) [onAir addObject:ADIFString(sp.activator)];
            if (!sp.spotter.empty()) [listening addObject:ADIFString(adif::spotterCall(sp.spotter))];
        }
        auto callsChanged = [](NSTokenField *t, const char *key) {
            std::string v;
            for (const std::string &c : tokens(t)) v += (v.empty() ? "" : ",") + ADIFStd([ADIFString(c) uppercaseString]);
            setSetting(key, v);
            refreshSpots();
            updateFilterButton();
        };
        mw.spottedTokens = tokenField(@"map.filter.spotted", N(@"calls, e.g. 1A0KM, K9ABC"), onAir.array, @", ");
        mw.spottedTokens.toolTip = T(@"Only the spots of these stations: the stations on the air (a portable call is the same station)");
        ADIFOnAction(mw.spottedTokens, ^{ callsChanged(mw.spottedTokens, "mapSpotsStations"); });
        mw.heardByTokens = tokenField(@"map.filter.heardBy", N(@"spotters' calls, e.g. W3LPL, KM4IYW"), listening.array, @", ");
        mw.heardByTokens.toolTip = T(@"Only what these stations heard: the spots they made (a DX cluster spotter, a Reverse Beacon skimmer, a "
                                     @"PSKReporter receiver). With Stations spotted too: those stations, as these heard them");
        ADIFOnAction(mw.heardByTokens, ^{ callsChanged(mw.heardByTokens, "mapSpotsSpotters"); });
        NSStackView *whoHears = [NSStackView stackViewWithViews:@[ mw.spotsOnly, mw.spotsOnlyCall ]];
        whoHears.spacing = 6;
        NSMutableArray *conts = [NSMutableArray array];
        for (int i = 0; i < 7; ++i) {
            mw.continent[i] = ADIFCheckbox(@(kContinents[i]), false);
            mw.continent[i].identifier = [NSString stringWithFormat:@"map.filter.continent.%s", kContinents[i]];
            ADIFOnAction(mw.continent[i], ^{ placeFiltersChanged(); });
            [conts addObject:mw.continent[i]];
        }
        NSStackView *contRow = [NSStackView stackViewWithViews:conts];
        contRow.spacing = 8;
        auto zoneField = [](NSString *ident, NSString *placeholder) {
            NSTextField *f = ADIFTextField(placeholder, 140);
            f.identifier = ident;
            ADIFOnAction(f, ^{ placeFiltersChanged(); });
            return f;
        };
        mw.cqField = zoneField(@"map.filter.cq", N(@"e.g. 3, 4, 5"));
        mw.ituField = zoneField(@"map.filter.itu", N(@"e.g. 6, 7, 8"));
        NSStackView *zones = [NSStackView stackViewWithViews:@[ mw.cqField, ADIFLabel(@"ITU zones:"), mw.ituField ]];
        zones.spacing = 8;
        mw.regions = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
        mw.regions.identifier = @"map.filter.regions";
        mw.regions.toolTip = T(@"US call areas, Census regions and divisions, ARRL divisions (California, New York and New Jersey count for an ARRL "
                             @"division by the QSO's ARRL_SECT)");
        mw.withinField = ADIFTextField(@"anywhere", 80);
        mw.withinField.identifier = @"map.filter.within";
        mw.withinField.toolTip = T(@"Keep the QSOs (and spots) this close to your station: where each was, else its grid square, else its "
                                   @"country; measured from Settings' grid");
        ADIFOnAction(mw.withinField, ^{ placeFiltersChanged(); });
        mw.withinUnits = ADIFLabel(@"km of your station");
        NSStackView *within = [NSStackView stackViewWithViews:@[ mw.withinField, mw.withinUnits ]];
        within.spacing = 6;
        mw.recordsPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        for (const char *k : kRecordKinds) [mw.recordsPopup addItemWithTitle:ADIFString(tr(k))];
        mw.recordsPopup.identifier = @"map.filter.records";
        mw.recordsPopup.toolTip = T(@"Which records: those without a grid square (to look up), a contact logged more than once (two minutes "
                                    @"apart, same band and mode), or those Check Log finds an error or warning in");
        ADIFOnAction(mw.recordsPopup, ^{ placeFiltersChanged(); });
        mw.parksToo = ADIFCheckbox(@"Also limit the POTA parks you haven't worked", false);
        mw.parksToo.identifier = @"map.filter.parks";
        mw.parksToo.toolTip = T(@"The POTA layer's Overlay shows only the parks in these places (their location, state, region, country and continent)");
        ADIFOnAction(mw.parksToo, ^{ placeFiltersChanged(); });
        NSButton *clear = [NSButton buttonWithTitle:T(@"Clear These Filters") target:nil action:nil];
        ADIFOnAction(clear, ^{
            for (const char *key : {"mapFilterContinents", "mapFilterDxcc", "mapFilterCq", "mapFilterItu", "mapFilterStates", "mapFilterCounties",
                                    "mapFilterRegions", "mapFilterPota", "mapFilterWithinKm", "mapFilterRecords", "mapSpotsStations", "mapSpotsSpotters"})
                setSetting(key, "");
            saveFlag("mapSpotsOnly", false);
            fillPlaceControls();
            refresh();
            refreshSpots();
        });
        // In groups, each under its heading: where, how far, the programs, which records.
        auto group = [](NSString *title) {
            NSTextField *t = ADIFLabel(title);
            t.font = theme::small(NSFontWeightSemibold);
            t.textColor = theme::faint();
            return t;
        };
        NSArray *rowsOfGrid = @[
            @[ group(N(@"Where")), [NSGridCell emptyContentView] ], @[ ADIFLabel(@"Continents:"), contRow ], @[ ADIFLabel(@"DXCC:"), mw.dxccTokens ],
            @[ ADIFLabel(@"CQ zones:"), zones ], @[ ADIFLabel(@"US states:"), mw.stateTokens ], @[ ADIFLabel(@"US counties:"), mw.countyTokens ],
            @[ ADIFLabel(@"US regions:"), mw.regions ], @[ group(N(@"How far")), [NSGridCell emptyContentView] ], @[ ADIFLabel(@"Within:"), within ],
            @[ group(N(@"Programs")), [NSGridCell emptyContentView] ], @[ ADIFLabel(@"POTA locations:"), mw.potaTokens ],
            @[ ADIFLabel(@"POTA parks in:"), mw.parkPlacesButton ],
            @[ [NSGridCell emptyContentView], mw.parksToo ], @[ group(N(@"Spots")), [NSGridCell emptyContentView] ],
            @[ ADIFLabel(@"Stations spotted:"), mw.spottedTokens ], @[ ADIFLabel(@"Heard by:"), mw.heardByTokens ], @[ ADIFLabel(@"Who hears:"), whoHears ],
            @[ group(N(@"Which records")), [NSGridCell emptyContentView] ],
            @[ ADIFLabel(@"Records:"), mw.recordsPopup ], @[ [NSGridCell emptyContentView], clear ]
        ];
        NSGridView *grid = [NSGridView gridViewWithViews:rowsOfGrid];
        grid.rowSpacing = 8;
        grid.columnSpacing = 10;
        [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
        for (NSInteger r : {0, 7, 9, 13, 17}) {  // the headings, across both columns, at the left
            [grid mergeCellsInHorizontalRange:NSMakeRange(0, 2) verticalRange:NSMakeRange(r, 1)];
            [grid cellAtColumnIndex:0 rowIndex:r].xPlacement = NSGridCellPlacementLeading;
            [grid rowAtIndex:r].topPadding = r ? 6 : 0;
        }
        grid.translatesAutoresizingMaskIntoConstraints = NO;
        NSTextField *help = [NSTextField wrappingLabelWithString:T(@"Keep only the QSOs in these places, this close to your station, and of "
                                                                 @"this kind: within a line any of its values, and every line that has "
                                                                 @"values. Changes apply as you make them. Band, mode, dates and "
                                                                 @"confirmation are in the toolbar (in Live, the spots' age and source too).")];
        help.font = theme::small();
        help.textColor = theme::faint();
        help.translatesAutoresizingMaskIntoConstraints = NO;
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        content.identifier = @"map.filters";
        [content addSubview:help];
        [content addSubview:grid];
        [NSLayoutConstraint activateConstraints:@[
            [help.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
            [help.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [help.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            // The grid sets the width (its labels are longer in some languages); the help wraps to it.
            [help.widthAnchor constraintEqualToAnchor:grid.widthAnchor],
            [grid.widthAnchor constraintGreaterThanOrEqualToConstant:500],
            [grid.topAnchor constraintEqualToAnchor:help.bottomAnchor constant:10],
            [grid.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [grid.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            [grid.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
        ]];
        NSViewController *vc = [[NSViewController alloc] init];
        vc.view = content;
        mw.filterPopover = [[NSPopover alloc] init];
        mw.filterPopover.contentViewController = vc;
        theme::hostPopover(mw.filterPopover);
        mw.filterPopover.behavior = NSPopoverBehaviorTransient;
    }
    fillPlaceControls();
    [mw.filterPopover showRelativeToRect:mw.moreFilters.bounds ofView:mw.moreFilters preferredEdge:NSRectEdgeMaxY];
}

// The dates menu's Custom Range: QSO_DATE from one day to another (UTC, both included), each
// change applied at once; remembered (mapDateFrom, mapDateTo).
NSDateFormatter *dayStamp() {
    static NSDateFormatter *df = [] {
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"yyyyMMdd";
        f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        f.calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        return f;
    }();
    return df;
}

void dateRangeChanged() {
    if ([mw.dateTo.dateValue compare:mw.dateFrom.dateValue] == NSOrderedAscending) mw.dateTo.dateValue = mw.dateFrom.dateValue;
    setSetting("mapDateFrom", ADIFStd([dayStamp() stringFromDate:mw.dateFrom.dateValue]));
    setSetting("mapDateTo", ADIFStd([dayStamp() stringFromDate:mw.dateTo.dateValue]));
    if (mw.dates.indexOfSelectedItem != 4) [mw.dates selectItemAtIndex:4];
    refresh();
}

void showDateRange() {
    if (!mw.datesPopover) {
        auto picker = [](NSString *ident) {
            NSDatePicker *p = [[NSDatePicker alloc] initWithFrame:NSZeroRect];
            p.datePickerStyle = NSDatePickerStyleTextFieldAndStepper;
            p.datePickerElements = NSDatePickerElementFlagYearMonthDay;
            p.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
            p.calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
            p.identifier = ident;
            ADIFOnAction(p, ^{ dateRangeChanged(); });
            return p;
        };
        mw.dateFrom = picker(@"map.dates.from");
        mw.dateTo = picker(@"map.dates.to");
        NSStackView *row = [NSStackView stackViewWithViews:@[ ADIFLabel(@"From:"), mw.dateFrom, ADIFLabel(@"To:"), mw.dateTo ]];
        row.spacing = 8;
        NSTextField *help = [NSTextField wrappingLabelWithString:T(@"The QSOs from the first day to the last, both included (UTC, as QSO_DATE has them).")];
        help.font = theme::small();
        help.textColor = theme::faint();
        NSStackView *stack = [NSStackView stackViewWithViews:@[ help, row ]];
        stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        stack.alignment = NSLayoutAttributeLeading;
        stack.spacing = 10;
        stack.edgeInsets = NSEdgeInsetsMake(14, 14, 14, 14);
        stack.identifier = @"map.dates";
        [help.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
        NSViewController *vc = [[NSViewController alloc] init];
        vc.view = stack;
        mw.datesPopover = [[NSPopover alloc] init];
        mw.datesPopover.contentViewController = vc;
        theme::hostPopover(mw.datesPopover);
        mw.datesPopover.behavior = NSPopoverBehaviorTransient;
    }
    // As last chosen; the first time, this year so far.
    NSDate *from = [dayStamp() dateFromString:ADIFString(setting("mapDateFrom"))], *to = [dayStamp() dateFromString:ADIFString(setting("mapDateTo"))];
    mw.dateFrom.dateValue = from ?: [dayStamp() dateFromString:ADIFString(utcNow("%Y") + "0101")];
    mw.dateTo.dateValue = to ?: [dayStamp() dateFromString:ADIFString(utcNow("%Y%m%d"))];
    if (!from || !to) {
        setSetting("mapDateFrom", ADIFStd([dayStamp() stringFromDate:mw.dateFrom.dateValue]));
        setSetting("mapDateTo", ADIFStd([dayStamp() stringFromDate:mw.dateTo.dateValue]));
    }
    [mw.datesPopover showRelativeToRect:mw.dates.bounds ofView:mw.dates preferredEdge:NSRectEdgeMaxY];
}

}  // namespace worldmap
