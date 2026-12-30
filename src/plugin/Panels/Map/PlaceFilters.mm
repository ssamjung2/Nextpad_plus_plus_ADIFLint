// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's More Filters: the places, the distance and the kinds of record the Map shows, and On the Air the stations spotted and who
// heard them, in a popover; the filter bar's continent menu, its tags for the filters on, and More Filters' and Clear's counts; the
// dates menu's Custom Range. Its parts: the places kept, the filters on (tags and counts), the popover, Custom Range (interface in
// MapInternal.h).
//
// Settings:     mapFilterContinents, mapFilterDxcc, mapFilterCq, mapFilterItu, mapFilterStates, mapFilterCounties, mapFilterRegions,
//               mapFilterPota, mapFilterWithinKm, mapFilterRecords, mapFilterParks, mapSpotsStations, mapSpotsSpotters, mapDateFrom,
//               mapDateTo (stored keys: never renamed).
// Identifiers:  map.filters (the popover's content), map.filter.<field>, map.filter.continent.<XX>, map.chip, map.dates(.from, .to).
// See:          docs/reference/map.md, "Filters".
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Services/Country.h"
#import "Services/PotaParks.h"
#import "Foundation/PluginHost.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_regions.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <set>

using namespace adifhost;

namespace map {

#pragma mark - The places kept

const char *const kContinents[7] = {"AF", "AN", "AS", "EU", "NA", "OC", "SA"};

// The DXCC entities are kept by name or by number (mapFilterDxcc).
adif::MapFilter savedPlaceFilter() {
    adif::MapFilter f;
    for (const std::string &c : settings::mapFilterContinents.items()) f.continents.insert(c);
    for (const std::string &d : settings::mapFilterDxcc.items()) {
        if (std::all_of(d.begin(), d.end(), [](char c) { return c >= '0' && c <= '9'; })) {
            f.dxcc.insert(std::atoi(d.c_str()));
            continue;
        }
        for (const adif::CountryInfo &c : ADIFCountries().all())
            if (strcasecmp(c.name.c_str(), d.c_str()) == 0) f.dxcc.insert(c.dxcc);
        if (f.dxcc.empty()) f.dxcc.insert(-1);  // a name the country data doesn't know matches nothing
    }
    for (const std::string &z : settings::mapFilterCq.items()) f.cq.insert(std::atoi(z.c_str()));
    for (const std::string &z : settings::mapFilterItu.items()) f.itu.insert(std::atoi(z.c_str()));
    for (const std::string &st : settings::mapFilterStates.items()) f.states.insert(st);
    for (const std::string &c : settings::mapFilterCounties.items()) {
        const adif::AreaIndex &counties = adif::areaIndex(adif::Overlay::UsCounties);
        size_t i = counties.byCounty(c);
        f.counties.insert(i == adif::AreaIndex::npos ? c : counties.area(i).name);
    }
    for (const std::string &r : settings::mapFilterRegions.items()) f.regions.insert(r);
    for (const std::string &l : settings::mapFilterPota.items()) f.potaLocations.insert(l);
    double km = settings::mapFilterWithinKm.get(), lat, lon;  // only with a home to measure from
    if (km > 0 && !mw.home.empty() && adif::gridToLatLon(mw.home, &lat, &lon)) f.withinKm = km, f.homeLat = lat, f.homeLon = lon;
    f.records = settings::mapFilterRecords.get();
    return f;
}

static size_t placeKinds(const adif::MapFilter &f) {
    return !f.continents.empty() + !f.dxcc.empty() + !f.cq.empty() + !f.itu.empty() + !f.states.empty() + !f.counties.empty() + !f.regions.empty() +
           !f.potaLocations.empty() + (f.withinKm > 0) + (f.records > 0);
}

// More Filters' kinds of record.
const char *const kRecordKinds[4] = {N_("All records"), N_("Without a grid square"), N_("Possible duplicates"), N_("With problems (Check Log)")};

// "Within 1,500 km" (or miles, as the list measures).
static std::string withinText(double km) {
    bool miles = settings::mapListUnits.get() == "mi";
    return ADIFStd(TF(miles ? @"Within {n} mi" : @"Within {n} km", @{@"n" : @(std::lround(miles ? km / 1.609344 : km))}));
}

#pragma mark - The filters on: tags and counts

const char *const kContinentNames[7] = {N_("Africa"), N_("Antarctica"), N_("Asia"), N_("Europe"), N_("North America"), N_("Oceania"),
                                        N_("South America")};

// The filter bar's continent: All, one of them, or "2 continents" when More Filters chose more.
static void fillContinentPopup() {
    NSPopUpButton *p = mw.continentPopup;
    if (!p) return;
    std::vector<std::string> chosen = settings::mapFilterContinents.items();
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

// The filters on that the filter bar doesn't show (More Filters' places; On the Air, the dates and confirmation, which the spots don't
// follow, and the Quick View), each a tag: click it to remove it.
static void fillFilterChips() {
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
        const settings::Text *setting;
        const char *label;  // "" for none
    };
    static const Place kPlaces[] = {{&settings::mapFilterDxcc, N_("DXCC")}, {&settings::mapFilterCq, N_("CQ")}, {&settings::mapFilterItu, N_("ITU")},
                                    {&settings::mapFilterStates, ""},       {&settings::mapFilterCounties, ""}, {&settings::mapFilterRegions, ""},
                                    {&settings::mapFilterPota, N_("POTA")}};
    for (const Place &pl : kPlaces) {
        std::vector<std::string> items = pl.setting->items();
        if (items.empty()) continue;
        if (pl.setting == &settings::mapFilterDxcc)
            for (std::string &d : items)
                if (std::all_of(d.begin(), d.end(), [](char c) { return c >= '0' && c <= '9'; })) d = entityName(std::atoi(d.c_str()), "");
        const settings::Text *which = pl.setting;
        chip((*pl.label ? tr(pl.label) + " " : "") + list(items), ^{
            which->clear();
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
    }
    if (double km = settings::mapFilterWithinKm.get(); km > 0 && !mw.home.empty())
        chip(withinText(km), ^{
            settings::mapFilterWithinKm.clear();
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
    if (!mw.only.empty() && !onAir())
        chip(trf("These {qsos}", {{"qsos", plural(mw.only.size(), "QSO")}}), ^{
            mw.only.clear();
            refresh();
        });
    if (int kind = settings::mapFilterRecords.get(); kind > 0)
        chip(tr(kRecordKinds[kind]), ^{
            settings::mapFilterRecords.set(0);
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
    if (onAir()) {
        for (NSPopUpButton *p : {mw.dates, mw.confirmed})
            if (p.indexOfSelectedItem > 0) {
                NSPopUpButton *popup = p;
                chip(ADIFStd(p.titleOfSelectedItem), ^{
                    [popup selectItemAtIndex:0];
                    refresh();
                });
            }
        for (auto [kept, label] :
             {std::pair{&settings::mapSpotsStations, N_("Spotted: {calls}")}, std::pair{&settings::mapSpotsSpotters, N_("Heard by: {calls}")}})
            if (std::vector<std::string> calls = kept->items(); !calls.empty()) {
                const settings::Text *k = kept;
                chip(trf(label, {{"calls", list(calls)}}), ^{
                    k->clear();
                    if (mw.filterPopover) fillPlaceControls();
                    refreshSpots();
                });
            }
        if (settings::mapSpotsOnly.get())
            chip(trf("Who hears {call}", {{"call", settings::mapSpotsOnlyCall.get().empty() ? settings::stationCall.get()
                                                                                            : settings::mapSpotsOnlyCall.get()}}), ^{
                settings::mapSpotsOnly.set(false);
                if (mw.filterPopover) fillPlaceControls();
                refreshSpots();
            });
        if (dxOnlyEntity())  // short: the filter bar wraps less (Sources and Filters names the country)
            chip(tr("Only DX"), ^{
                settings::mapSpotsDxOnly.set(false);
                fillSpotsPopover();
                refreshSpots();
            });
    }
    mw.chips.hidden = mw.chips.arrangedSubviews.count == 0;
}

void updateFilterButton() {
    size_t n = placeKinds(savedPlaceFilter()), spotKinds = 0;
    mw.moreFilters.title = n ? [NSString stringWithFormat:T(@"More Filters (%zu)…"), n] : T(@"More Filters…");
    // Clear says how many filters are on, and its tooltip which, in a line ("20m · FT8 · New band").
    std::vector<std::string> active;
    for (NSPopUpButton *p : {mw.band, mw.mode})
        if (p.indexOfSelectedItem > 0) active.push_back(ADIFStd(p.titleOfSelectedItem));
    static const char *const kModeGroups[] = {N_("CW"), N_("Phone"), N_("Data")};  // the toolbar's Mode
    if (const int group = modeGroupNow(); group >= 0 && group < 3) active.push_back(tr(kModeGroups[group]));
    if (const std::string satellite = satelliteFilterName(); !satellite.empty()) active.push_back(satellite);
    if (const std::string state = satelliteStateFilterName(); !state.empty()) active.push_back(state);
    if (!onAir()) {
        for (NSPopUpButton *p : {mw.dates, mw.confirmed})
            if (p.indexOfSelectedItem > 0) active.push_back(ADIFStd(p.titleOfSelectedItem));
    } else {
        if (!settings::mapSpotsHidden.get().empty() && mw.spotSourceBar.indexOfSelectedItem > 0)
            active.push_back(ADIFStd(mw.spotSourceBar.titleOfSelectedItem));
        if (int home = dxOnlyEntity()) active.push_back(trf("Only DX: not {country}", {{"country", entityName(home, "")}}));
        for (auto [kept, label] :
             {std::pair{&settings::mapSpotsStations, N_("Spotted: {calls}")}, std::pair{&settings::mapSpotsSpotters, N_("Heard by: {calls}")}})
            if (std::vector<std::string> calls = kept->items(); !calls.empty()) {
                std::string all;
                for (const std::string &c : calls) all += (all.empty() ? "" : ", ") + c;
                active.push_back(trf(label, {{"calls", all}}));
                ++spotKinds;
            }
        if (settings::mapSpotsOnly.get()) {
            active.push_back(trf("Who hears {call}", {{"call", settings::mapSpotsOnlyCall.get().empty() ? settings::stationCall.get()
                                                                                                        : settings::mapSpotsOnlyCall.get()}}));
            ++spotKinds;
        }
        if (spotKinds) mw.moreFilters.title = [NSString stringWithFormat:T(@"More Filters (%zu)…"), n + spotKinds];  // its Spots too
    }
    if (!mw.only.empty() && !onAir()) active.push_back(trf("These {qsos}", {{"qsos", plural(mw.only.size(), "QSO")}}));
    if (n) active.push_back(trp("{n} more filter", "{n} more filters", (long long)n));
    std::string list;
    for (const std::string &a : active) list += (list.empty() ? "" : "  \u00B7  ") + a;
    mw.clearFilters.enabled = !active.empty();
    mw.clearFilters.title = active.empty() ? T(@"Clear") : TF(@"Clear ({n})", @{@"n" : @(active.size())});
    mw.clearFilters.toolTip = active.empty() ? T(@"Show every QSO again: all bands, modes, dates and places (and On the Air, every spot)")
                                             : ADIFString(trf("Clear: {filters}", {{"filters", list}}));
    showFilterCount(active.size(), ADIFString(list));  // the frame's row: Filters (n)
    fillContinentPopup();
    fillSatellitePopup();
    fillFilterChips();
}

std::vector<std::string> tokens(NSTokenField *t) {
    std::vector<std::string> out;
    for (id o in [t.objectValue isKindOfClass:NSArray.class] ? (NSArray *)t.objectValue : @[])
        if ([o isKindOfClass:NSString.class] && [(NSString *)o length]) out.push_back(ADIFStd(o));
    return out;
}

#pragma mark - The popover

void refresh();

// The popover's controls changed: save them, filter again.
static void placeFiltersChanged() {
    std::vector<std::string> conts;
    for (int i = 0; i < 7; ++i)
        if (mw.continent[i].state == NSControlStateValueOn) conts.push_back(kContinents[i]);
    settings::mapFilterContinents.setItems(conts);
    settings::mapFilterDxcc.setItems(tokens(mw.dxccTokens));
    auto numbers = [](NSTextField *f, int max) {
        std::vector<std::string> out;
        for (NSString *part in [f.stringValue componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@", "]]) {
            int n = part.intValue;
            if (n >= 1 && n <= max) out.push_back(std::to_string(n));
        }
        return out;
    };
    settings::mapFilterCq.setItems(numbers(mw.cqField, 40));
    settings::mapFilterItu.setItems(numbers(mw.ituField, 90));
    std::vector<std::string> states;
    for (std::string st : tokens(mw.stateTokens)) {
        for (char &c : st) c = (char)toupper((unsigned char)c);
        states.push_back(st);
    }
    settings::mapFilterStates.setItems(states);
    settings::mapFilterCounties.setItems(tokens(mw.countyTokens));
    std::vector<std::string> pota;
    for (std::string l : tokens(mw.potaTokens)) {
        for (char &c : l) c = (char)toupper((unsigned char)c);
        pota.push_back(l);
    }
    settings::mapFilterPota.setItems(pota);
    settings::mapFilterParks.set(mw.parksToo.state == NSControlStateValueOn);
    double within = mw.withinField.doubleValue;
    if (settings::mapListUnits.get() == "mi") within *= 1.609344;
    within > 0 ? settings::mapFilterWithinKm.setRounded(within) : settings::mapFilterWithinKm.clear();
    settings::mapFilterRecords.set(std::max<NSInteger>(0, mw.recordsPopup.indexOfSelectedItem));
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
    set(mw.dxccTokens, settings::mapFilterDxcc.items());
    set(mw.stateTokens, settings::mapFilterStates.items());
    set(mw.countyTokens, settings::mapFilterCounties.items());
    set(mw.potaTokens, settings::mapFilterPota.items());
    set(mw.spottedTokens, settings::mapSpotsStations.items());
    mw.spottedTokens.enabled = !settings::mapSpotsOnly.get();  // Who hears names the station itself
    fillSourceBoxes(mw.moreSource);
    set(mw.heardByTokens, settings::mapSpotsSpotters.items());
    mw.spotsOnly.state = settings::mapSpotsOnly.get() ? NSControlStateValueOn : NSControlStateValueOff;
    mw.spotsOnlyCall.stringValue = ADIFString(settings::mapSpotsOnlyCall.get());
    auto join = [](const std::vector<std::string> &v) {
        std::string out;
        for (const std::string &s : v) out += (out.empty() ? "" : ", ") + s;
        return ADIFString(out);
    };
    mw.cqField.stringValue = join(settings::mapFilterCq.items());
    mw.ituField.stringValue = join(settings::mapFilterItu.items());
    mw.parksToo.state = settings::mapFilterParks.get() ? NSControlStateValueOn : NSControlStateValueOff;
    bool miles = settings::mapListUnits.get() == "mi";
    double km = settings::mapFilterWithinKm.get();
    mw.withinField.stringValue = km > 0 ? [NSString stringWithFormat:@"%ld", std::lround(miles ? km / 1.609344 : km)] : @"";
    mw.withinField.enabled = !mw.home.empty();
    mw.withinField.placeholderString = mw.home.empty() ? T(@"your grid first (Settings)") : T(@"anywhere");
    mw.withinUnits.stringValue = miles ? T(@"mi of your station") : T(@"km of your station");
    [mw.recordsPopup selectItemAtIndex:settings::mapFilterRecords.get()];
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
            std::vector<std::string> ids = settings::mapFilterRegions.items();
            auto it = std::find(ids.begin(), ids.end(), id);
            if (it == ids.end()) ids.push_back(id);
            else ids.erase(it);
            settings::mapFilterRegions.setItems(ids);
            fillPlaceControls();
            refresh();
        });
    }
}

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
        // Spots (On the Air): the stations on the air and those that heard them, from the calls in the spots now.
        NSMutableOrderedSet<NSString *> *onAir = [NSMutableOrderedSet orderedSet], *listening = [NSMutableOrderedSet orderedSet];
        for (const adif::Spot &sp : spotfeeds::spots().spots()) {
            if (!sp.activator.empty()) [onAir addObject:ADIFString(sp.activator)];
            if (!sp.spotter.empty()) [listening addObject:ADIFString(adif::spotterCall(sp.spotter))];
        }
        auto callsChanged = [](NSTokenField *t, const settings::Text &kept) {
            std::string v;
            for (const std::string &c : tokens(t)) v += (v.empty() ? "" : ",") + ADIFStd([ADIFString(c) uppercaseString]);
            kept.set(v);
            refreshSpots();
            updateFilterButton();
        };
        mw.spottedTokens = tokenField(@"map.filter.spotted", N(@"calls, e.g. 1A0KM, K9ABC"), onAir.array, @", ");
        mw.spottedTokens.toolTip = T(@"Only the spots of these stations: the stations on the air (a portable call is the same station). "
                                     @"Not with Who hears, which names its station");
        ADIFOnAction(mw.spottedTokens, ^{ callsChanged(mw.spottedTokens, settings::mapSpotsStations); });
        mw.heardByTokens = tokenField(@"map.filter.heardby", N(@"spotters' calls, e.g. W3LPL, KM4IYW"), listening.array, @", ");
        mw.heardByTokens.toolTip = T(@"Only what these stations heard: the spots they made (a DX cluster spotter, a Reverse Beacon skimmer, a "
                                     @"PSKReporter receiver). With Stations spotted too: those stations, as these heard them");
        ADIFOnAction(mw.heardByTokens, ^{ callsChanged(mw.heardByTokens, settings::mapSpotsSpotters); });
        NSStackView *whoHears = [NSStackView stackViewWithViews:@[ mw.spotsOnly, mw.spotsOnlyCall ]];
        whoHears.spacing = 6;
        NSStackView *sources = sourceBoxes(mw.moreSource, @"map.filter.sources");  // none ticked: every source
        sources.toolTip = T(@"Which sources' spots show: those ticked, or every source when none is (Settings, Spot Sources, turns them "
                            @"on)");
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
        mw.parksToo.toolTip =
            T(@"The POTA layer's Overlay shows only the parks in these places (their location, state, region, country and continent)");
        ADIFOnAction(mw.parksToo, ^{ placeFiltersChanged(); });
        NSButton *clear = [NSButton buttonWithTitle:T(@"Clear These Filters") target:nil action:nil];
        ADIFOnAction(clear, ^{
            settings::Batch cleared;  // told once
            settings::reset(settings::kResetByMoreFilters);  // the place filters and the stations and spotters named (adif_settings.h)
            settings::mapSpotsOnly.set(false);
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
            @[ ADIFLabel(@"Stations spotted:"), mw.spottedTokens ], @[ ADIFLabel(@"Heard by:"), mw.heardByTokens ],
            @[ ADIFLabel(@"Who hears:"), whoHears ], @[ ADIFLabel(@"Sources:"), sources ],
            @[ group(N(@"Which records")), [NSGridCell emptyContentView] ],
            @[ ADIFLabel(@"Records:"), mw.recordsPopup ], @[ [NSGridCell emptyContentView], clear ]
        ];
        NSGridView *grid = [NSGridView gridViewWithViews:rowsOfGrid];
        grid.rowSpacing = 8;
        grid.columnSpacing = 10;
        [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
        for (NSInteger r : {0, 7, 9, 13, 18}) {  // the headings, across both columns, at the left
            [grid mergeCellsInHorizontalRange:NSMakeRange(0, 2) verticalRange:NSMakeRange(r, 1)];
            [grid cellAtColumnIndex:0 rowIndex:r].xPlacement = NSGridCellPlacementLeading;
            [grid rowAtIndex:r].topPadding = r ? 6 : 0;
        }
        grid.translatesAutoresizingMaskIntoConstraints = NO;
        NSTextField *help = [NSTextField wrappingLabelWithString:T(@"Keep only the QSOs in these places, this close to your station, and of "
                                                                 @"this kind: within a line any of its values, and every line that has "
                                                                 @"values. Changes apply as you make them. Band, mode, dates and "
                                                                 @"confirmation are in the toolbar (On the Air, the spots' age and "
                                                                 @"source too).")];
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
        mw.filterPopover = ui::popover(NSPopoverBehaviorTransient, content);
    }
    fillPlaceControls();
    [mw.filterPopover showRelativeToRect:mw.moreFilters.bounds ofView:mw.moreFilters preferredEdge:NSRectEdgeMaxY];
}

#pragma mark - Custom Range

// The dates menu's Custom Range: QSO_DATE from one day to another (UTC, both included), each change applied at once; remembered
// (mapDateFrom, mapDateTo).
static NSDateFormatter *dayStamp() {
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

static void dateRangeChanged() {
    if ([mw.dateTo.dateValue compare:mw.dateFrom.dateValue] == NSOrderedAscending) mw.dateTo.dateValue = mw.dateFrom.dateValue;
    settings::mapDateFrom.set(ADIFStd([dayStamp() stringFromDate:mw.dateFrom.dateValue]));
    settings::mapDateTo.set(ADIFStd([dayStamp() stringFromDate:mw.dateTo.dateValue]));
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
        NSTextField *help = [NSTextField
            wrappingLabelWithString:T(@"The QSOs from the first day to the last, both included (UTC, as QSO_DATE has them).")];
        help.font = theme::small();
        help.textColor = theme::faint();
        NSStackView *stack = [NSStackView stackViewWithViews:@[ help, row ]];
        stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        stack.alignment = NSLayoutAttributeLeading;
        stack.spacing = 10;
        stack.edgeInsets = NSEdgeInsetsMake(14, 14, 14, 14);
        stack.identifier = @"map.dates";
        [help.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
        mw.datesPopover = ui::popover(NSPopoverBehaviorTransient, stack);
    }
    // As last chosen; the first time, this year so far.
    NSDate *from = [dayStamp() dateFromString:ADIFString(settings::mapDateFrom.get())],
           *to = [dayStamp() dateFromString:ADIFString(settings::mapDateTo.get())];
    mw.dateFrom.dateValue = from ?: [dayStamp() dateFromString:ADIFString(utcNow("%Y") + "0101")];
    mw.dateTo.dateValue = to ?: [dayStamp() dateFromString:ADIFString(utcNow("%Y%m%d"))];
    if (!from || !to) {
        settings::mapDateFrom.set(ADIFStd([dayStamp() stringFromDate:mw.dateFrom.dateValue]));
        settings::mapDateTo.set(ADIFStd([dayStamp() stringFromDate:mw.dateTo.dateValue]));
    }
    [mw.datesPopover showRelativeToRect:mw.dates.bounds ofView:mw.dates preferredEdge:NSRectEdgeMaxY];
}

}  // namespace map
