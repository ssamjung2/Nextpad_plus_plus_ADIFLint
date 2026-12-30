// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's park filter (POTA parks in): where the POTA parks you haven't worked show, on the map and in the list under it, by
// POTA location and US county; the parks you worked always show. Its parts: the places chosen and their name, the filter applied,
// its popover from More Filters' button (interface in MapInternal.h).
//
// Settings:     mapParkPlaces, mapParkCounties (stored keys: never renamed).
// Identifiers:  map.parkplaces (the popover's content), map.parkplaces.locations, .counties, .home, .all.
// See:          docs/reference/map.md, "POTA parks in: fewer parks".
#import "Panels/Map/MapInternal.h"
#import "Services/ParkOutlines.h"
#import "Foundation/L10n.h"
#import "Services/PotaParks.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_world.h"

#include <set>

using namespace adifhost;

namespace map {

#pragma mark - The park filter

// The park filter's popover and its fields, made the first time it is shown.
static struct {
    NSPopover *popover = nil;
    NSTokenField *locations = nil, *counties = nil;
    NSButton *home = nil;
    ADIFTokenCompleter *countyCompleter = nil;
} parkFilter;

// The location of your station (home), for the filter to start at: its US state, else the nearest park's location; "" without home
// or the park list.
static std::string homeParkLocation() {
    double lat, lon;
    if (mw.home.empty() || !adif::gridToLatLon(mw.home, &lat, &lon) || !ADIFPotaParks().size()) return "";
    return adif::parkLocationAt(ADIFPotaParks(), lat, lon);
}

// mapParkPlaces: unset, your station's location; "*" everywhere; else the locations. mapParkCounties: their US counties.
adif::ParkPlaces parkPlaces() {
    adif::ParkPlaces places;
    std::string chosen = settings::mapParkPlaces.get();
    if (chosen.empty()) {
        if (std::string home = homeParkLocation(); !home.empty()) places.locations.insert(home);
    } else if (chosen != "*") {
        for (const std::string &l : settings::mapParkPlaces.items()) places.locations.insert(l);
    }
    for (const std::string &c : settings::mapParkCounties.items())
        if (std::string key = adif::countyKey(c); !key.empty()) places.counties.insert(key);
    return places;
}

std::string parkPlacesName(const adif::ParkPlaces &places) {
    std::string name;
    if (places.locations.size() > 2) name = plural(places.locations.size(), "location");
    else
        for (const std::string &l : places.locations) name += (name.empty() ? "" : ", ") + l;
    if (!places.counties.empty()) {
        std::string counties = trp("{n} county", "{n} counties", (long long)places.counties.size());
        name = name.empty() ? counties : name + ", " + counties;
    }
    return name.empty() ? tr("everywhere") : name;
}

void queueViewList();

void applyParkPlaces() {
    if (!mw.view) return;
    adif::ParkPlaces places = parkPlaces();
    std::string name = parkPlacesName(places);
    [mw.view setParkPlaces:places named:places.any() ? name : ""];
    mw.parkPlacesButton.title = [ADIFString(name) stringByAppendingString:@"…"];
    queueViewList();
}

// The popover's fields from the settings; the counties offered are those of the US states chosen (all of them when none is).
static void fillParkPlaces() {
    adif::ParkPlaces places = parkPlaces();
    NSMutableArray *locs = [NSMutableArray array], *counties = [NSMutableArray array];
    for (const std::string &l : places.locations) [locs addObject:ADIFString(l)];
    for (const std::string &c : settings::mapParkCounties.items()) [counties addObject:ADIFString(c)];
    parkFilter.locations.objectValue = locs;
    parkFilter.counties.objectValue = counties;
    std::set<std::string> states;
    for (const std::string &l : places.locations)
        if (l.size() == 5 && l.compare(0, 3, "US-") == 0) states.insert(l.substr(3) + ",");
    NSMutableArray *offer = [NSMutableArray array];
    const adif::AreaIndex &co = adif::areaIndex(adif::Overlay::UsCounties);
    for (size_t i = 0; i < co.size(); ++i) {
        const std::string &n = co.area(i).name;
        if (states.empty() || states.count(n.substr(0, n.find(',') + 1))) [offer addObject:ADIFString(n)];
    }
    parkFilter.countyCompleter.candidates = offer;
    std::string home = homeParkLocation();
    parkFilter.home.title = home.empty() ? T(@"Your Station's") : TF(@"Your Station's ({location})", @{@"location" : ADIFString(home)});
    parkFilter.home.enabled = !home.empty();
}

// The fields changed: kept (no locations: everywhere), and applied.
static void parkPlacesChanged() {
    std::vector<std::string> locs;
    for (std::string l : tokens(parkFilter.locations)) {
        for (char &c : l) c = (char)toupper((unsigned char)c);
        locs.push_back(l);
    }
    if (locs.empty()) settings::mapParkPlaces.set("*");
    else settings::mapParkPlaces.setItems(locs);
    settings::mapParkCounties.setItems(tokens(parkFilter.counties));
    fillParkPlaces();
    applyParkPlaces();
}

void showParkPlaces() {
    if (!parkFilter.popover) {
        NSMutableArray *locations = [NSMutableArray array];
        for (const std::string &l : parkoutlines::locations()) [locations addObject:ADIFString(l)];
        auto field = [](NSString *ident, NSString *placeholder, NSString *separators, ADIFTokenCompleter *c) {
            NSTokenField *t = [[NSTokenField alloc] initWithFrame:NSMakeRect(0, 0, 340, 24)];
            t.identifier = ident;
            t.placeholderString = T(placeholder);
            t.tokenizingCharacterSet = [NSCharacterSet characterSetWithCharactersInString:separators];
            t.delegate = c;
            [t.widthAnchor constraintEqualToConstant:340].active = YES;
            ADIFOnAction(t, ^{ parkPlacesChanged(); });
            return t;
        };
        ADIFTokenCompleter *locs = [[ADIFTokenCompleter alloc] init];
        locs.candidates = locations;
        parkFilter.countyCompleter = [[ADIFTokenCompleter alloc] init];
        if (!mw.completers) mw.completers = [NSMutableArray array];
        [mw.completers addObjectsFromArray:@[ locs, parkFilter.countyCompleter ]];
        parkFilter.locations = field(@"map.parkplaces.locations", N(@"POTA locations, e.g. US-IL, CA-ON, VK-NSW"), @", ", locs);
        parkFilter.counties = field(@"map.parkplaces.counties", N(@"US counties, e.g. IL,Cook; IL,DuPage"), @";", parkFilter.countyCompleter);
        parkFilter.home = [NSButton buttonWithTitle:T(@"Your Station's") target:nil action:nil];
        parkFilter.home.identifier = @"map.parkplaces.home";
        parkFilter.home.toolTip = T(@"Your station's location (Settings, Your Station's grid), and no counties; it follows your grid if it changes");
        ADIFOnAction(parkFilter.home, ^{
            settings::mapParkPlaces.clear();
            settings::mapParkCounties.clear();
            fillParkPlaces();
            applyParkPlaces();
        });
        NSButton *all = [NSButton buttonWithTitle:T(@"Everywhere") target:nil action:nil];
        all.identifier = @"map.parkplaces.all";
        ADIFOnAction(all, ^{
            settings::mapParkPlaces.set("*");
            settings::mapParkCounties.clear();
            fillParkPlaces();
            applyParkPlaces();
        });
        NSStackView *buttons = [NSStackView stackViewWithViews:@[ parkFilter.home, all ]];
        buttons.spacing = 8;
        NSGridView *grid = [NSGridView gridViewWithViews:@[
            @[ ADIFLabel(@"Locations:"), parkFilter.locations ], @[ ADIFLabel(@"US counties:"), parkFilter.counties ],
            @[ [NSGridCell emptyContentView], buttons ]
        ]];
        grid.rowSpacing = 8;
        grid.columnSpacing = 10;
        [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
        grid.translatesAutoresizingMaskIntoConstraints = NO;
        NSTextField *help = [NSTextField
            wrappingLabelWithString:T(@"Fewer POTA parks you haven't worked, on the map and in the list beside it: only those in these POTA "
                                      @"locations (US states, Canadian provinces, other countries' regions, as POTA names them) and, in a US "
                                      @"state, these counties. It starts at your station's location; the parks you worked always show.")];
        help.font = theme::small();
        help.textColor = theme::faint();
        help.translatesAutoresizingMaskIntoConstraints = NO;
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        content.identifier = @"map.parkplaces";
        [content addSubview:help];
        [content addSubview:grid];
        [NSLayoutConstraint activateConstraints:@[
            [help.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
            [help.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [help.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            [help.widthAnchor constraintEqualToAnchor:grid.widthAnchor],
            [grid.topAnchor constraintEqualToAnchor:help.bottomAnchor constant:10],
            [grid.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [grid.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            [grid.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
        ]];
        parkFilter.popover = ui::popover(NSPopoverBehaviorTransient, content);
    }
    fillParkPlaces();
    [parkFilter.popover showRelativeToRect:mw.parkPlacesButton.bounds ofView:mw.parkPlacesButton preferredEdge:NSRectEdgeMaxX];
}

}  // namespace map
