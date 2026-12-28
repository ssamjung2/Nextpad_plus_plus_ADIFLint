// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's layer checks: Region with the zones and states, Countries, worked states shaded, More Filters' places, US
// counties and cities to city level, IOTA (its groups downloaded in Settings); then the Map's texts naming Settings' pages, the other
// programs' box, the Layers section's groups, and the layer table (each layer's entry, its row, its boxes' settings, its legend row
// and its hit test).
//
// Never:    the network: IOTA's group list comes from the lookup fixtures.

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

#pragma mark - Overlays, filters, counties and IOTA

void overlays() {
    pick(proj, @"Equirectangular");
    CHECK(menuAction(regionMenu, @"Europe") && regionMiddle(10, 53) < 3 && std::atof(zoomShown().c_str()) > 2,
          "Region → Europe on a flat map (%.1f px off, %s)", regionMiddle(10, 53), zoomShown().c_str());
    snapshot(mapw, "map-europe");
    for (NSButton *bx in @[ cqBox, ituBox ]) {
        bx.state = NSControlStateValueOff;
        [bx sendAction:bx.action to:bx.target];
    }
    statesBox.state = NSControlStateValueOn;
    [statesBox sendAction:statesBox.action to:statesBox.target];
    CHECK(menuAction(regionMenu, @"North America"), "Region → North America");
    snapshot(mapw, "map-us-states");
    statesBox.state = NSControlStateValueOff;
    [statesBox sendAction:statesBox.action to:statesBox.target];
    NSButton *countriesBox = mapBox(@"overlay", @"countries");
    CHECK(countriesBox && countriesBox.state == NSControlStateValueOff, "the Countries box, off at first");
    countriesBox.state = NSControlStateValueOn;
    [countriesBox sendAction:countriesBox.action to:countriesBox.target];
    CHECK(menuAction(regionMenu, @"Europe"), "Region → Europe with countries");
    snapshot(mapw, "map-countries");
    countriesBox.state = NSControlStateValueOff;
    [countriesBox sendAction:countriesBox.action to:countriesBox.target];
    // Show: the worked US states shaded. Ticking Show turns that layer's Overlay and Labels on.
    NSButton *statesShow = mapBox(@"show", @"states"), *statesLabels = mapBox(@"labels", @"states");
    CHECK(statesShow && statesShow.state == NSControlStateValueOff && statesBox.state == NSControlStateValueOff, "Show US states starts off");
    setBox(statesShow, true);
    CHECK(statesBox.state == NSControlStateValueOn && statesLabels.state == NSControlStateValueOn && statesLabels.enabled,
          "Show US states turns its Overlay and Labels on");
    CHECK(menuAction(regionMenu, @"North America"), "Region → North America for states");
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-71.9, 41.6), 0)];  // eastern Connecticut, outside K1AB's FN31
    CHECK([labelContaining(mapw.contentView, @"CT:") hasPrefix:@"CT: 1 QSO, confirmed (K1AB); 1 by where the QSO was."],
          "a worked state, from where its QSO was (FN31pr): %s", labelWithLines(mapw.contentView, 3).UTF8String);
    snapshot(mapw, "map-worked-states");
    setBox(statesShow, false), setBox(statesBox, false);
    // More Filters: places. A continent keeps only its QSOs; a state, only that state's.
    NSButton *moreFilters = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.more");
    [moreFilters performClick:nil];
    pump(0.2);
    NSView *filtersView = nil;
    for (NSWindow *w in NSApp.windows)
        if ((filtersView = viewWithIdentifier(w.contentView, @"map.filters"))) break;
    NSButton *eu = filtersView ? (NSButton *)viewWithIdentifier(filtersView, @"map.filter.continent.EU") : nil;
    CHECK(moreFilters && filtersView && eu, "More Filters opens its places");
    if (filtersView) snapshot(filtersView.window, "map-filters");
    setBox(eu, true);
    CHECK([mapSummary() hasPrefix:@"0 grid squares (0 confirmed), 1 DXCC (1 confirmed)"] &&
              [moreFilters.title isEqualToString:@"More Filters (1)…"],
          "a continent filter keeps Europe's QSOs (1A0C, the only call the test country file places): %s, %s",
          mapSummary().UTF8String, moreFilters.title.UTF8String);
    setBox(eu, false);
    NSTokenField *stateTokens = (NSTokenField *)viewWithIdentifier(filtersView, @"map.filter.states");
    stateTokens.objectValue = @[ @"CT" ];
    [stateTokens sendAction:stateTokens.action to:stateTokens.target];
    CHECK([mapSummary() hasPrefix:@"1 grid square (1 confirmed"], "a state filter keeps Connecticut's QSO: %s",
          mapSummary().UTF8String);
    {  // the state, which the toolbar doesn't show, is a tag there; clicked, it goes
        NSView *chips = viewWithIdentifier(mapw.contentView, @"map.chips");
        NSButton *tag = chips.subviews.count ? (NSButton *)chips.subviews.firstObject : nil;
        CHECK(tag && [tag.title hasPrefix:@"CT"], "a state from More Filters: its tag in the toolbar (%s)", tag.title.UTF8String);
        [tag performClick:nil];
        CHECK([mapSummary() hasPrefix:@"4 grid squares"] && chips.subviews.count == 0,
              "the tag clicked: the state filter gone");
    }
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear") performClick:nil];
    CHECK([mapSummary() hasPrefix:@"4 grid squares"] && [moreFilters.title isEqualToString:@"More Filters…"],
          "Clear shows every QSO again");
    CHECK(viewWithIdentifier(filtersView, @"map.parkplaces.open") && !viewWithIdentifier(mapw.contentView, @"map.group.filters"),
          "POTA parks in is a row of More Filters, and the sidebar has no Filters card");
    [filtersView.window orderOut:nil];

    // US counties and cities, down to city level (the 1:10m detail): Madison, Wisconsin.
    NSButton *countiesBox = mapBox(@"overlay", @"counties"), *citiesBox = mapBox(@"overlay", @"cities");
    NSButton *countyLabels = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.labels.counties");
    NSButton *cityLabels = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.labels.cities");
    CHECK(countiesBox && citiesBox && countyLabels && cityLabels && countiesBox != countyLabels && citiesBox != cityLabels &&
              countiesBox.state == NSControlStateValueOff && citiesBox.state == NSControlStateValueOff && !countyLabels.enabled &&
              !cityLabels.enabled,
          "US counties and Cities start off, and their Labels boxes with them");
    setBox(countiesBox, true), setBox(citiesBox, true);
    CHECK(countyLabels.enabled && cityLabels.enabled, "US counties and Cities on: their Labels boxes work");
    CHECK(menuAction(regionMenu, @"North America"), "Region → North America for counties");
    snapshot(mapw, "map-counties-cities");
    for (int i = 0; i < 8 && std::atof(zoomShown().c_str()) < 30; ++i) {
        NSPoint at = pointFor(-89.40, 43.07);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
    }
    CHECK(std::atof(zoomShown().c_str()) >= 12, "zoomed in to city level, where the 1:10m detail draws: %s", zoomShown().c_str());
    snapshot(mapw, "map-city-detail");
    CHECK(!findButton(mapw.contentView, @"Apple Maps"), "no Apple Maps button");
    setBox(countiesBox, false), setBox(citiesBox, false);

    // IOTA: the overlay needs IOTA's group list, which Settings downloads when asked.
    NSButton *iotaBox = mapBox(@"overlay", @"iota"), *iotaShow = mapBox(@"show", @"iota");
    NSButton *iotaLabels = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.labels.iota");
    CHECK(iotaBox && iotaLabels && iotaBox != iotaLabels && iotaBox.state == NSControlStateValueOff && !iotaLabels.enabled,
          "the IOTA overlay starts off, its Labels box with it");
    setBox(iotaBox, true);
    CHECK(iotaLabels.enabled && [labelContaining(mapw.contentView, @"IOTA:") hasPrefix:@"IOTA: download IOTA's group list first"],
          "IOTA without the group list says where to get it: %s", labelContaining(mapw.contentView, @"IOTA").UTF8String);
    run("Settings...");
    NSWindow *isw = settingsWindow();
    openSettingsGroup(isw, @"settings.iota");
    NSView *iotaSection = isw ? viewWithIdentifier(isw.contentView, @"settings.iota") : nil;
    CHECK(iotaSection && [labelContaining(iotaSection, @"Not installed") length] && infoButtonIn(iotaSection) != nil,
          "Settings: IOTA Groups, not installed, explained with an i");
    [findButton(iotaSection, @"Download") performClick:nil];
    waitUntil([&] { return [labelContaining(iotaSection, @"groups,") length] > 0; });
    CHECK([labelContaining(iotaSection, @"4 groups, downloaded") length] > 0 &&
              [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-iota-groups.json"]],
          "IOTA's group list downloaded (the 4 good groups of the test file) into the config folder: %s",
          labelContaining(iotaSection, @"group").UTF8String);
    doneWithSettings();
    setBox(iotaShow, true);  // the groups worked, filled
    [findButton(mapw.contentView, @"World") performClick:nil];
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(1.5, 58.0), 0)];  // the North Sea, in EU-005's box
    CHECK([labelContaining(mapw.contentView, @"EU-005") hasPrefix:@"IOTA EU-005 Test Group Atlantic: 1 QSO (G4ABC)."],
          "hovering a worked IOTA group: %s", labelContaining(mapw.contentView, @"IOTA").UTF8String);
    NSPoint northSea = pointFor(1.5, 58.0);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, northSea, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, northSea, 1)];
    CHECK([qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"G4ABC"],
          "a click on the IOTA group lists its QSO");
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-84.0, 20.5), 0)];  // the sea south of Cuba, in NA-046's box
    CHECK([labelContaining(mapw.contentView, @"NA-046") hasPrefix:@"IOTA NA-046 Test Group Caribbean: not worked."],
          "hovering an IOTA group not worked: %s", labelContaining(mapw.contentView, @"IOTA").UTF8String);
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(179.0, -17.0), 0)];  // OC-016, across the 180th meridian
    NSString *west = labelContaining(mapw.contentView, @"OC-016");
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-179.9, -17.0), 0)];
    CHECK([west hasPrefix:@"IOTA OC-016"] && [labelContaining(mapw.contentView, @"OC-016") hasPrefix:@"IOTA OC-016"],
          "an IOTA group across the 180th meridian, on both sides");
    snapshot(mapw, "map-iota");
    pick(proj, [proj itemAtIndex:3].title);
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-iota-globe");
    pick(proj, @"Equirectangular");
    setBox(iotaBox, false), setBox(iotaShow, false);
}

#pragma mark - The layer table

// The sidebar's layers as the stored keys have them (never changed): identifier, name, sub-card, then Show's key ("-": none), All's
// and Labels'.
static const char *const kLayersKept[][6] = {
    {"grid", "Grid squares", "areas", "mapSquares", "mapGrid", "mapLabels"},
    {"countries", "Countries", "areas", "mapDxcc", "mapCountries", "mapCountryLabels"},
    {"states", "US states", "areas", "mapShowStates", "mapUsStates", "mapStateLabels"},
    {"counties", "US counties", "areas", "mapShowCounties", "mapCounties", "mapCountyLabels"},
    {"cq", "CQ zones", "areas", "mapShowCq", "mapCqZones", "mapCqLabels"},
    {"itu", "ITU zones", "areas", "mapShowItu", "mapItuZones", "mapItuLabels"},
    {"pota", "POTA", "programs", "mapShowPota", "mapPota", "mapPotaLabels"},
    {"iota", "IOTA", "programs", "mapShowIota", "mapIota", "mapIotaLabels"},
    {"cities", "Cities", "places", "-", "mapCities", "mapCityLabels"},
    {"spots", "Spots", "places", "mapShowSpots", "mapSpotLines", "mapSpotLabels"},
    {"newqso", "New QSO", "places", "mapShowNewQso", "-", "-"},
    {"satellites", "Satellites", "satellites", "mapSatellites", "-", "mapSatelliteLabels"},
};

// The layer table's lines (+[ADIFMapView layerTableForTests]), each split at its tabs.
static std::vector<std::vector<std::string>> layerTable() {
    Class view = NSClassFromString(@"ADIFMapView");
    SEL sel = NSSelectorFromString(@"layerTableForTests");
    std::vector<std::vector<std::string>> out;
    if (![view respondsToSelector:sel]) return out;
    NSString *table = ((NSString * (*)(id, SEL)) objc_msgSend)(view, sel);
    for (NSString *line in [table componentsSeparatedByString:@"\n"]) {
        std::vector<std::string> fields;
        for (NSString *f in [line componentsSeparatedByString:@"\t"]) fields.push_back(f.UTF8String);
        out.push_back(fields);
    }
    return out;
}

// The sidebar's layers come from their table: each layer's entry has its identifier, name, sub-card and stored keys (kLayersKept) and
// words for VoiceOver; the sidebar shows them in the table's order, each in its sub-card; each box keeps its own layer's setting, no
// other.
static void layerTableBoxes() {
    std::vector<std::vector<std::string>> table = layerTable();
    std::string wrong;
    for (size_t i = 0; i < std::size(kLayersKept); ++i) {
        const char *const *k = kLayersKept[i];
        if (i >= table.size() || table[i].size() < 9) {
            wrong += std::string(" ") + k[1] + ": no entry;";
            continue;
        }
        const std::vector<std::string> &t = table[i];
        static const char *const kWhat[] = {"identifier", "name", "sub-card", "Show's key", "All's key", "Labels' key"};
        const size_t kField[] = {1, 2, 3, 5, 6, 7};
        if (t[0] != std::to_string(i)) wrong += std::string(" ") + k[1] + ": not at its place;";
        for (size_t f = 0; f < 6; ++f)
            if (t[kField[f]] != k[f]) wrong += std::string(" ") + k[1] + ": its " + kWhat[f] + " " + t[kField[f]] + " (not " + k[f] + ");";
        if (t[8] != "1") wrong += std::string(" ") + k[1] + ": no words for VoiceOver;";
    }
    if (table.size() != std::size(kLayersKept)) wrong += " " + std::to_string(table.size()) + " entries;";
    CHECK(wrong.empty(),
          "the layer table: its %zu layers in order, each with its identifier, name, sub-card, settings and words for VoiceOver (%s)",
          std::size(kLayersKept), wrong.empty() ? "all" : wrong.c_str());

    // The sidebar's rows: the layers' names in the table's order, each in its sub-card (the programs' Others row after them).
    std::string order, expected;
    for (NSString *card in @[ @"areas", @"programs", @"places", @"satellites" ]) {
        NSGridView *grid = (NSGridView *)viewWithIdentifier(mapw.contentView, [@"map.layers." stringByAppendingString:card]);
        order += std::string(order.empty() ? "" : "; ") + card.UTF8String + ":";
        expected += std::string(expected.empty() ? "" : "; ") + card.UTF8String + ":";
        for (NSInteger r = 0; [grid isKindOfClass:NSGridView.class] && r < grid.numberOfRows; ++r) {
            NSString *ident = [grid cellAtColumnIndex:0 rowIndex:r].contentView.identifier;
            if ([ident hasPrefix:@"map.layername."]) order += std::string(" ") + [ident substringFromIndex:14].UTF8String;
        }
        for (const std::vector<std::string> &t : table)
            if (t.size() > 3 && t[3] == card.UTF8String) expected += " " + t[1];
    }
    CHECK(order == expected && table.size() == std::size(kLayersKept),
          "the sidebar shows the table's layers in its order, each in its sub-card (%s)", order.c_str());

    // Each box keeps its own layer's setting: ticked or not, its key follows and no other layer's key changes. (Not the spots' All,
    // which starts their feeds: the table's line above holds its key.)
    std::vector<std::string> keys;
    for (const auto &k : kLayersKept)
        for (int f = 3; f < 6; ++f)
            if (std::strcmp(k[f], "-")) keys.push_back(k[f]);
    auto values = [&] {
        std::map<std::string, std::string> v;
        for (const std::string &key : keys) v[key] = iniValue(key);
        return v;
    };
    std::map<std::string, std::string> before = values();
    std::string quickView = iniValue("mapQuickView"), strays;
    size_t flipped = 0;
    for (size_t i = 0; i < std::size(kLayersKept); ++i) {
        const char *const *k = kLayersKept[i];
        NSString *ident = @(k[0]);
        NSArray<NSString *> *kinds = @[ @"show", @"overlay", @"labels" ];
        NSButton *boxes[3];
        NSControlStateValue was[3];
        for (int b = 0; b < 3; ++b) boxes[b] = mapBox(kinds[b], ident), was[b] = boxes[b].state;
        for (int b = 0; b < 3; ++b) {
            const char *key = k[3 + b];
            if (!std::strcmp(key, "-") || (b == 0 && !std::strcmp(k[0], "spots"))) continue;
            if (!boxes[b]) {
                strays += std::string(" ") + k[1] + ": no " + kinds[b].UTF8String + " box;";
                continue;
            }
            for (int pass = 0; pass < 2; ++pass) {
                std::map<std::string, std::string> then = values();
                bool on = boxes[b].state != NSControlStateValueOn;
                setBox(boxes[b], on);
                std::map<std::string, std::string> now = values();
                if (now[key] != (on ? "1" : "0"))
                    strays += std::string(" ") + k[1] + "'s " + kinds[b].UTF8String + " box: " + key + " is " + now[key] + ";";
                for (const std::string &other : keys)
                    if (now[other] != then[other] && other != k[3] && other != k[4] && other != k[5])
                        strays += std::string(" ") + k[1] + "'s " + kinds[b].UTF8String + " box changed " + other + ";";
                ++flipped;
            }
        }
        for (int b = 0; b < 3; ++b)
            if (boxes[b] && boxes[b].state != was[b]) setBox(boxes[b], was[b] == NSControlStateValueOn);
    }
    std::map<std::string, std::string> after = values();
    for (const std::string &key : keys)
        if (!before[key].empty() && after[key] != before[key]) strays += " " + key + " not as it was;";  // empty: never set yet
    if (iniValue("mapQuickView") != quickView) strays += " the Quick View not as it was;";
    CHECK(strays.empty() && flipped >= 50, "each layer's boxes keep that layer's settings and no other's, %zu ticks (%s)", flipped,
          strays.empty() ? "each its own" : strays.c_str());
}

// The layers whose rows the legend drew last (-[ADIFMapView legendLayersForTests]), the map drawn first.
static std::string legendLayers() {
    SEL sel = NSSelectorFromString(@"legendLayersForTests");
    if (![mapView respondsToSelector:sel]) return "(none)";
    [mapView display];
    NSString *names = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, sel);
    return names.UTF8String;
}

// Each layer's legend row from its entry: a layer with a Show box has the colour key its Show is drawn in, or a section of its own;
// shown alone, the legend draws its row and no other layer's; all shown, the legend draws them in the table's order (the colour key's
// layers, then the sections by their places).
static void layerTableLegend() {
    std::vector<std::vector<std::string>> table = layerTable();
    std::string none;
    for (const std::vector<std::string> &t : table)
        if (t.size() < 12 || (t[5] != "-" && t[9] == "-" && (t[10] == "0" || t[11] != "1")))
            none += " " + (t.size() > 2 ? t[2] : "?") + ";";
    CHECK(table.size() == std::size(kLayersKept) && none.empty(),
          "each layer with a Show box has its legend row: a colour key or a section of its own (%s)", none.empty() ? "all" : none.c_str());
    {  // The programs' sections before the spots': POTA, IOTA, then Spots, as the sidebar lists the programs before the places
        std::map<std::string, std::string> place;
        for (const std::vector<std::string> &t : table)
            if (t.size() >= 12) place[t[1]] = t[10];
        CHECK(place["pota"] == "1" && place["iota"] == "2" && place["spots"] == "3",
              "the legend's own sections in order: POTA, IOTA, Spots (places %s, %s, %s)", place["pota"].c_str(), place["iota"].c_str(),
              place["spots"].c_str());
    }
    // Every layer off but one, then all; the contacts off (they share the colour key); the spots left (their feeds), none in view here;
    // New QSO's off (its section shows while New QSO is open: ContactOnMap.mm).
    auto ownRun = [](const std::string &ident) { return ident == "spots" || ident == "newqso"; };
    NSArray<NSString *> *kinds = @[ @"show", @"overlay", @"labels" ];
    std::map<std::string, std::vector<NSControlStateValue>> was;
    for (const auto &k : kLayersKept)
        for (NSString *kind in kinds)
            was[k[0]].push_back(mapBox(kind, @(k[0])) ? mapBox(kind, @(k[0])).state : NSControlStateValueOff);
    NSControlStateValue contactsWere = contactsBox.state;
    setBox(contactsBox, false);
    auto allOff = [&] {
        for (const auto &k : kLayersKept) {
            if (!std::strcmp(k[0], "spots")) continue;
            for (NSString *kind in @[ @"show", @"overlay" ])
                if (NSButton *b = mapBox(kind, @(k[0])); b && b.state == NSControlStateValueOn) setBox(b, false);
        }
    };
    std::string alone, sections, keyed;
    std::vector<std::pair<int, std::string>> placed;
    for (const std::vector<std::string> &t : table) {
        if (t.size() < 12 || t[5] == "-" || ownRun(t[1])) continue;
        allOff();
        setBox(mapBox(@"show", @(t[1].c_str())), true);
        std::string drawn = legendLayers();
        if (drawn != t[1]) alone += " " + t[2] + " alone: " + (drawn.empty() ? "nothing" : drawn) + ";";
        if (t[9] != "-") keyed += (keyed.empty() ? "" : " ") + t[1];
        else placed.push_back({std::atoi(t[10].c_str()), t[1]});
    }
    std::stable_sort(placed.begin(), placed.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
    std::string expected = keyed;
    for (const auto &[place, ident] : placed) expected += " " + ident;
    for (const std::vector<std::string> &t : table)
        if (t.size() >= 12 && t[5] != "-" && !ownRun(t[1])) setBox(mapBox(@"show", @(t[1].c_str())), true);
    std::string together = legendLayers();
    CHECK(alone.empty() && together == expected, "each layer shown alone draws its legend row and no other's; all shown, the legend has them in "
          "the table's order (%s; %s)", alone.empty() ? "each its own" : alone.c_str(), together.c_str());
    allOff();
    for (const auto &k : kLayersKept)
        for (NSUInteger b = 0; b < kinds.count; ++b)
            if (NSButton *box = mapBox(kinds[b], @(k[0])); box && box.state != was[k[0]][b])
                setBox(box, was[k[0]][b] == NSControlStateValueOn);
    setBox(contactsBox, contactsWere == NSControlStateValueOn);
}

// Each layer's hit test from its entry: a layer with a Show box has its parts, each a method the view has; shown alone, a point of
// what the log worked on it is found by its own part (K1AB's place, FN31pr: its square, Connecticut, its county, CQ zone 5, ITU zone
// 8; 1A's dot; the North Sea, IOTA's EU-005), and with nothing shown by none.
static void layerTableHits() {
    std::vector<std::vector<std::string>> table = layerTable();
    std::string none;
    for (const std::vector<std::string> &t : table)
        if (t.size() < 14 || (t[5] != "-" && (t[12] == "-" || t[13] != "1"))) none += " " + (t.size() > 2 ? t[2] : "?") + ";";
    CHECK(table.size() == std::size(kLayersKept) && none.empty(),
          "each layer with a Show box has its hit test parts, each a method the view has (%s)", none.empty() ? "all" : none.c_str());
    SEL hitSel = NSSelectorFromString(@"hitForTests:");
    auto hit = [&](double lon, double lat) -> std::string {
        if (![mapView respondsToSelector:hitSel]) return "(none)";
        NSString *found = ((NSString * (*)(id, SEL, NSPoint)) objc_msgSend)(mapView, hitSel, pointFor(lon, lat));
        return found.UTF8String;
    };
    NSArray<NSString *> *kinds = @[ @"show", @"overlay", @"labels" ];
    std::map<std::string, std::vector<NSControlStateValue>> was;
    for (const auto &k : kLayersKept)
        for (NSString *kind in kinds)
            was[k[0]].push_back(mapBox(kind, @(k[0])) ? mapBox(kind, @(k[0])).state : NSControlStateValueOff);
    NSControlStateValue contactsWere = contactsBox.state;
    setBox(contactsBox, false);
    auto allOff = [&] {
        for (const auto &k : kLayersKept) {
            if (!std::strcmp(k[0], "spots")) continue;
            for (NSString *kind in @[ @"show", @"overlay" ])
                if (NSButton *b = mapBox(kind, @(k[0])); b && b.state == NSControlStateValueOn) setBox(b, false);
        }
    };
    struct Place {  // on the world as programs() shows it
        const char *layer, *expected;
        double lon, lat;
    };
    static const Place kPlaces[] = {{"grid", "square grid", -72.7083, 41.7292},      {"countries", "dxcc countries", 12.43, 41.90},
                                    {"states", "area states", -72.7083, 41.7292},    {"counties", "area counties", -72.7083, 41.7292},
                                    {"cq", "area cq", -72.7083, 41.7292},            {"itu", "area itu", -72.7083, 41.7292},
                                    {"iota", "iota iota", 1.5, 58.0}};
    allOff();
    std::string found, nothing = hit(-72.7083, 41.7292);
    for (const Place &pl : kPlaces) {
        allOff();
        setBox(mapBox(@"show", @(pl.layer)), true);
        std::string h = hit(pl.lon, pl.lat);
        if (h != pl.expected) found += std::string(" ") + pl.layer + ": " + h + " (not " + pl.expected + ");";
    }
    allOff();
    for (const auto &k : kLayersKept)
        for (NSUInteger b = 0; b < kinds.count; ++b)
            if (NSButton *box = mapBox(kinds[b], @(k[0])); box && box.state != was[k[0]][b])
                setBox(box, was[k[0]][b] == NSControlStateValueOn);
    setBox(contactsBox, contactsWere == NSControlStateValueOn);
    CHECK(found.empty() && nothing == "empty",
          "each layer shown alone: a click on what it worked is found by its own part (%s; nothing shown: %s)",
          found.empty() ? "each its own" : found.c_str(), nothing.c_str());
}

#pragma mark - Other programs and the Layers section

void programs() {
    openPanel(@"map");
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-light-band");
    CHECK(!menuState(programsMenu, @"IOTA (islands): 1") && menuAction(programsMenu, @"IOTA (islands)") &&
              menuState(programsMenu, @"IOTA (islands): 1") && menuState(programsMenu, @"SOTA (summits): none"),
          "Other programs: IOTA starts hidden and can be shown; the common programs are listed");
    {  // The Map's texts that send people to Settings name its pages (Reference Data and its datasets), none by an earlier version's
       // page or card (POTA Parks, IOTA Groups, Map Detail, QSO Data, Park Outlines): every label, button and tooltip in the Map.
        NSString *potaTip = viewWithIdentifier(mapw.contentView, @"map.show.pota").toolTip ?: @"";
        NSMutableArray *views = [NSMutableArray array];
        collect(mapw.contentView, NSView.class, views);
        NSRegularExpression *before =
            [NSRegularExpression regularExpressionWithPattern:@"Settings[^.]{0,4}(POTA Parks|IOTA Groups|Map Detail|QSO Data|Park Outlines)"
                                                      options:0 error:nil];
        std::string old;
        for (NSView *v in views) {
            NSMutableArray<NSString *> *texts = [NSMutableArray arrayWithObject:v.toolTip ?: @""];
            if ([v isKindOfClass:NSTextField.class]) [texts addObject:((NSTextField *)v).stringValue ?: @""];
            if ([v isKindOfClass:NSButton.class]) [texts addObject:((NSButton *)v).title ?: @""];
            for (NSString *t in texts)
                if ([before firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) old += std::string(" '") + t.UTF8String + "'";
        }
        CHECK([potaTip containsString:@"(Settings, Reference Data, POTA parks)"] && old.empty(),
              "The Map's texts name Settings' pages as they are now: the POTA layer's says (Settings, Reference Data, POTA parks) (not:%s)",
              old.empty() ? " none" : old.c_str());
    }
    auto setting = [&](NSString *key) -> NSString * { return @(iniValue(key.UTF8String).c_str()); };  // as ADIFLint.ini has it
    {  // Other programs' own box: off hides them all, on brings back those shown before (IOTA too, shown above).
        NSButton *others = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.others");
        bool wasOn = others.state == NSControlStateValueOn;
        setBox(others, false);
        bool allHidden = !menuState(programsMenu, @"IOTA (islands): 1") && !menuState(programsMenu, @"WWFF");
        setBox(others, true);
        CHECK(wasOn && allHidden && menuState(programsMenu, @"IOTA (islands): 1") && menuState(programsMenu, @"WWFF") &&
                  others.state == NSControlStateValueOn,
              "Other programs' box: off hides them all, on brings them back as they were");
    }
    {  // The Layers section's groups close on their own (remembered); a Labels box off for a hidden layer is faded; the palettes are a
       // click each, as Map Display has them.
        NSControl *areas = (NSControl *)viewWithIdentifier(mapw.contentView, @"map.layergroup.areas.header");
        NSControl *sun = (NSControl *)viewWithIdentifier(mapw.contentView, @"map.layergroup.sun.header");
        NSButton *gridBox = mapBox(@"show", @"grid");
        auto hiddenIn = [](NSView *v) { return v.isHiddenOrHasHiddenAncestor || v.frame.size.height < 1; };
        bool openFirst = !hiddenIn(gridBox) && !hiddenIn(viewWithIdentifier(mapw.contentView, @"map.greyline"));
        [areas performClick:nil];
        [sun performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        bool closed = hiddenIn(gridBox) && hiddenIn(viewWithIdentifier(mapw.contentView, @"map.greyline")) &&
                      !hiddenIn(mapBox(@"show", @"pota")) && [setting(@"mapLayerGroupsClosed") isEqualToString:@"areas,sun"];
        [areas performClick:nil];
        [sun performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(openFirst && closed && !hiddenIn(gridBox) && setting(@"mapLayerGroupsClosed").length == 0,
              "Worked areas and Sun closed on their own, then open again (%s)", setting(@"mapLayerGroupsClosed").UTF8String);
        NSButton *stateLabels = mapBox(@"labels", @"counties"), *stateShow = mapBox(@"show", @"counties"),
                 *stateAll = mapBox(@"overlay", @"counties");
        CHECK(stateShow.state == NSControlStateValueOff && stateAll.state == NSControlStateValueOff && !stateLabels.enabled &&
                  stateLabels.alphaValue < 0.6 && mapBox(@"labels", @"grid").alphaValue == 1,
              "a Labels box for a hidden layer is faded (%.2f), a working one isn't", stateLabels.alphaValue);
        {  // Spots in Places: never worked, so nothing under Worked; All shows them, Labels their calls; the lines from the spotters a
           // box of their own in the Spots section
            NSGridView *places = (NSGridView *)viewWithIdentifier(mapw.contentView, @"map.layers.places");
            NSInteger spotsRow = -1;
            for (NSInteger r = 0; places && r < places.numberOfRows; ++r)
                if ([[places cellAtColumnIndex:0 rowIndex:r].contentView.identifier isEqualToString:@"map.layername.spots"]) spotsRow = r;
            NSView *worked = spotsRow >= 0 ? [places cellAtColumnIndex:1 rowIndex:spotsRow].contentView : nil;
            NSView *all = spotsRow >= 0 ? [places cellAtColumnIndex:2 rowIndex:spotsRow].contentView : nil;
            NSView *labels = spotsRow >= 0 ? [places cellAtColumnIndex:3 rowIndex:spotsRow].contentView : nil;
            NSButton *lines = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.overlay.spots");
            CHECK(spotsRow >= 0 && ![worked isKindOfClass:NSButton.class] && [all.identifier isEqualToString:@"map.show.spots"] &&
                      [labels.identifier isEqualToString:@"map.labels.spots"] && [lines.title isEqualToString:@"Lines from the spotters"] &&
                      [lines isDescendantOf:viewWithIdentifier(mapw.contentView, @"map.group.spots")],
                  "Spots in Places: All and Labels (nothing under Worked); the lines from the spotters in the Spots section (%s, %s)",
                  all.identifier.UTF8String, labels.identifier.UTF8String);
        }
        NSSegmentedControl *palettes = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
        NSInteger was = palettes.selectedSegment;
        palettes.selectedSegment = 3;
        [palettes sendAction:palettes.action to:palettes.target];
        bool light = [setting(@"mapPalette") isEqualToString:@"3"] && palettes.segmentCount == 5 &&
                     [[palettes toolTipForSegment:3] hasPrefix:@"Light"];
        palettes.selectedSegment = was;
        [palettes sendAction:palettes.action to:palettes.target];
        NSString *wasText = @(std::to_string(was).c_str());
        CHECK(light && [setting(@"mapPalette") isEqualToString:wasText],
              "the sidebar's palettes: Light chosen with a click, then back (%s)", setting(@"mapPalette").UTF8String);
    }
    layerTableBoxes();
    layerTableLegend();
    layerTableHits();
    [mapw.contentView layoutSubtreeIfNeeded];
    CHECK(overlaps(mapw.contentView) == 0, "the map's controls do not overlap (%d)", overlaps(mapw.contentView));
}

}  // namespace interactivemap
