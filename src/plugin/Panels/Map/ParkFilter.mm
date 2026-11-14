// POTA parks in: the park filter, where the parks you haven't worked show.
#import "Panels/Map/MapInternal.h"
#import "ParkOutlines.h"
#import "L10n.h"
#import "PotaParks.h"
#import "PluginHost.h"
#import "ToolWindow.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_world.h"

#include <set>

using namespace adifhost;

namespace worldmap {

// ── POTA parks in: the park filter ──

// The location of your station (home), for the filter to start at: its US state, else the
// nearest park's location; "" without home or the park list.
std::string homeParkLocation() {
    double lat, lon;
    if (mw.home.empty() || !adif::gridToLatLon(mw.home, &lat, &lon) || !ADIFPotaParks().size()) return "";
    return adif::parkLocationAt(ADIFPotaParks(), lat, lon);
}

// The places chosen (mapParkPlaces: unset, your station's location; "*" everywhere; else the
// locations) and their US counties (mapParkCounties).
adif::ParkPlaces parkPlaces() {
    adif::ParkPlaces places;
    std::string chosen = setting("mapParkPlaces");
    if (chosen.empty()) {
        if (std::string home = homeParkLocation(); !home.empty()) places.locations.insert(home);
    } else if (chosen != "*") {
        for (const std::string &l : splitSetting("mapParkPlaces", ',')) places.locations.insert(l);
    }
    for (const std::string &c : splitSetting("mapParkCounties", ';'))
        if (std::string key = adif::countyKey(c); !key.empty()) places.counties.insert(key);
    return places;
}

// "US-IL", "US-IL, US-WI", "4 locations", with "2 counties"; "everywhere".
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

// The filter applied: the map, its button, the list.
void applyParkPlaces() {
    if (!mw.view) return;
    adif::ParkPlaces places = parkPlaces();
    std::string name = parkPlacesName(places);
    [mw.view setParkPlaces:places named:places.any() ? name : ""];
    mw.parkPlacesButton.title = [ADIFString(name) stringByAppendingString:@"…"];
    queueViewList();
}

// The popover's fields from the settings; the counties offered are those of the US states chosen
// (all of them when none is).
void fillParkPlaces() {
    adif::ParkPlaces places = parkPlaces();
    NSMutableArray *locs = [NSMutableArray array], *counties = [NSMutableArray array];
    for (const std::string &l : places.locations) [locs addObject:ADIFString(l)];
    for (const std::string &c : splitSetting("mapParkCounties", ';')) [counties addObject:ADIFString(c)];
    mw.parkLocations.objectValue = locs;
    mw.parkCounties.objectValue = counties;
    std::set<std::string> states;
    for (const std::string &l : places.locations)
        if (l.size() == 5 && l.compare(0, 3, "US-") == 0) states.insert(l.substr(3) + ",");
    NSMutableArray *offer = [NSMutableArray array];
    const adif::AreaIndex &co = adif::areaIndex(adif::Overlay::UsCounties);
    for (size_t i = 0; i < co.size(); ++i) {
        const std::string &n = co.area(i).name;
        if (states.empty() || states.count(n.substr(0, n.find(',') + 1))) [offer addObject:ADIFString(n)];
    }
    mw.countyCompleter.candidates = offer;
    std::string home = homeParkLocation();
    mw.parkHome.title = home.empty() ? T(@"Your Station's") : TF(@"Your Station's ({location})", @{@"location" : ADIFString(home)});
    mw.parkHome.enabled = !home.empty();
}

// The fields changed: kept (no locations: everywhere), and applied.
void parkPlacesChanged() {
    std::vector<std::string> locs;
    for (std::string l : tokens(mw.parkLocations)) {
        for (char &c : l) c = (char)toupper((unsigned char)c);
        locs.push_back(l);
    }
    if (locs.empty()) setSetting("mapParkPlaces", "*");
    else saveSetting("mapParkPlaces", locs, ',');
    saveSetting("mapParkCounties", tokens(mw.parkCounties), ';');
    fillParkPlaces();
    applyParkPlaces();
}

void showParkPlaces() {
    if (!mw.parkPlacesPopover) {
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
        mw.countyCompleter = [[ADIFTokenCompleter alloc] init];
        if (!mw.completers) mw.completers = [NSMutableArray array];
        [mw.completers addObjectsFromArray:@[ locs, mw.countyCompleter ]];
        mw.parkLocations = field(@"map.parkplaces.locations", N(@"POTA locations, e.g. US-IL, CA-ON, VK-NSW"), @", ", locs);
        mw.parkCounties = field(@"map.parkplaces.counties", N(@"US counties, e.g. IL,Cook; IL,DuPage"), @";", mw.countyCompleter);
        mw.parkHome = [NSButton buttonWithTitle:T(@"Your Station's") target:nil action:nil];
        mw.parkHome.identifier = @"map.parkplaces.home";
        mw.parkHome.toolTip = T(@"Your station's location (Settings, Your Station's grid), and no counties; it follows your grid if it changes");
        ADIFOnAction(mw.parkHome, ^{
            setSetting("mapParkPlaces", "");
            setSetting("mapParkCounties", "");
            fillParkPlaces();
            applyParkPlaces();
        });
        NSButton *all = [NSButton buttonWithTitle:T(@"Everywhere") target:nil action:nil];
        all.identifier = @"map.parkplaces.all";
        ADIFOnAction(all, ^{
            setSetting("mapParkPlaces", "*");
            setSetting("mapParkCounties", "");
            fillParkPlaces();
            applyParkPlaces();
        });
        NSStackView *buttons = [NSStackView stackViewWithViews:@[ mw.parkHome, all ]];
        buttons.spacing = 8;
        NSGridView *grid = [NSGridView gridViewWithViews:@[
            @[ ADIFLabel(@"Locations:"), mw.parkLocations ], @[ ADIFLabel(@"US counties:"), mw.parkCounties ],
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
        NSViewController *vc = [[NSViewController alloc] init];
        vc.view = content;
        mw.parkPlacesPopover = [[NSPopover alloc] init];
        mw.parkPlacesPopover.contentViewController = vc;
        theme::hostPopover(mw.parkPlacesPopover);
        mw.parkPlacesPopover.behavior = NSPopoverBehaviorTransient;
    }
    fillParkPlaces();
    [mw.parkPlacesPopover showRelativeToRect:mw.parkPlacesButton.bounds ofView:mw.parkPlacesButton preferredEdge:NSRectEdgeMaxX];
}

}  // namespace worldmap
