// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's sidebar: its cards and their wiring. Quick Views; Spots (On the Air's: its sources and filters, Refresh, the
// heat map, the spotters' lines, the watch list); Layers (each layer's boxes, in sub-cards); Map (presets, palette, Colour by,
// projection, region). Its parts: a function a card, fillRegionMenu, makeSidebar (interface in MapInternal.h).
//
// Hosting:      the panes' first (MapPanes.mm), a column of cards the person rearranges, scrolling.
// Settings:     mapSidebarOrder (the cards' order), mapLayerGroupsClosed; each box's and popup's own (stored keys: never renamed).
// Identifiers:  map.sidebar, map.group.<card>, map.section.<card>, map.layergroup.<group>, map.layers.<group>, map.layername.<layer>,
//               map.show|overlay|labels.<layer>, map.show.others, map.programs, map.views(.save), map.spots.open, map.spots.refresh,
//               map.spotheat, map.watch.edit, map.contacts, map.lines, map.mine, map.greyline, map.daynight, map.aurora, map.beacons,
//               map.terrain(.strength), map.preset, map.palette, map.region.

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#import "Panels/Map/MapView.h"
#import "Services/Spots.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Night.h"
#include "adif_palette.h"

#include <algorithm>
#include <cmath>
#include <iterator>
#include <set>

using namespace adifhost;

using namespace mapview;

namespace map {

namespace {

struct MapRegion {
    NSString *name;
    double west, south, east, north;
};
const MapRegion kMapRegions[] = {
    {N(@"Africa"), -20, -36, 53, 38},          {N(@"Antarctica"), -180, -90, 180, -60},
    {N(@"Asia"), 25, -11, 180, 78},            {N(@"Europe"), -25, 34, 45, 72},
    {N(@"North America"), -170, 5, -50, 75},   {N(@"Oceania"), 110, -48, 180, 0},
    {N(@"South America"), -82, -56, -34, 13},
};

// A sub-card of the Layers card: an outlined card in the card, its header opening and closing it (remembered).
ADIFCard *layerGroupCard(NSString *name, NSString *title, NSString *symbol, NSView *body) {
    ADIFCard *card = [[ADIFCard alloc] initWithIdentifier:[@"map.layergroup." stringByAppendingString:name]
                                                    title:title
                                                   symbol:symbol
                                                     body:body
                                                    level:2];
    card.onToggle = ^(BOOL open) { setLayerGroupOpen(name, open); };
    mw.layerGroupCards[name] = card;
    return card;
}

// A box of its own beside the layers' (the aurora, the beacons, the heat map): its setting, and the look drawn again.
NSButton *layerBox(NSString *title, const settings::Flag *setting, NSString *tip, NSString *ident) {
    NSButton *b = ADIFCheckbox(title, setting->get());
    b.toolTip = T(tip);
    b.identifier = ident;
    __weak NSButton *weak = b;
    ADIFOnAction(b, ^{
        setting->set(weak.state == NSControlStateValueOn);
        applyLook();
    });
    return b;
}

#pragma mark - The Quick Views card

NSView *quickViewsCardBody() {
    // Quick Views: History's layers, On the Air's kinds of spots, with their counts.
    mw.quickRows = [[ADIFQuickViews alloc] init];
    mw.quickRows.onChoose = ^(NSInteger row) { chooseQuickView(row); };
    mw.quickTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *quickColumn = [[NSTableColumn alloc] initWithIdentifier:@"quick"];
    quickColumn.resizingMask = NSTableColumnAutoresizingMask;
    [mw.quickTable addTableColumn:quickColumn];
    mw.quickTable.headerView = nil;
    mw.quickTable.style = NSTableViewStyleSourceList;
    mw.quickTable.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    mw.quickTable.rowHeight = 22;
    mw.quickTable.intercellSpacing = NSMakeSize(0, 2);
    mw.quickTable.backgroundColor = NSColor.clearColor;
    mw.quickTable.dataSource = mw.quickRows;
    mw.quickTable.delegate = mw.quickRows;
    mw.quickTable.identifier = @"map.views";
    mw.quickTable.accessibilityLabel = T(@"Quick Views");
    NSScrollView *quickScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    quickScroll.documentView = mw.quickTable;
    quickScroll.drawsBackground = NO;
    quickScroll.borderType = NSNoBorder;
    quickScroll.hasVerticalScroller = NO;
    mw.quickHeight = [quickScroll.heightAnchor constraintEqualToConstant:240];
    mw.quickHeight.active = YES;
    NSButton *saveView = smallButton(@"Save View…", @"Keep the layers, colours and filters as they are now as a Quick View of your own, in "
                                                      @"this workflow (right-click one of yours to remove it)",
                                     ^{});
    __weak NSButton *weakSave = saveView;
    ADIFOnAction(saveView, ^{ showSaveView(weakSave); });
    saveView.image = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:nil];
    saveView.imagePosition = NSImageLeading;
    saveView.bordered = NO;
    saveView.contentTintColor = NSColor.linkColor;
    saveView.font = theme::small();
    saveView.identifier = @"map.views.save";
    mw.viewsMenu = [[NSMenu alloc] init];
    mw.viewsMenu.delegate = mw.listRows;  // which fills it (fillViewsMenu)
    mw.quickTable.menu = mw.viewsMenu;
    // On the Air, the hunt first: the Spots panel's ticks and Needed, one hunt everywhere (Services/Hunt.h).
    NSMutableArray<NSView *> *huntRows = [NSMutableArray array];
    static NSString *const kHuntIds[] = {@"map.hunt.dx",      @"map.hunt.pota",     @"map.hunt.wwff", @"map.hunt.grids",
                                         @"map.hunt.cqzones", @"map.hunt.ituzones", @"map.hunt.p2p",  @"map.hunt.watch"};
    static_assert(std::size(kHuntIds) == std::size(adif::hunt::kTicks), "an id for each tick");
    NSDictionary<NSNumber *, NSString *> *tips = @{  // as the Spots panel's
        @(adif::hunt::kDx) : T(@"DX cluster spots of stations outside your DXCC entity (Settings, Your Station)"),
        @(adif::hunt::kPota) : T(@"Parks on the Air activators"),
        @(adif::hunt::kWwff) : T(@"World Wide Flora & Fauna activators"),
        @(adif::hunt::kGrids) : T(@"Stations in a grid square you haven't worked, where the spot says the grid"),
        @(adif::hunt::kCqZones) : T(@"Stations in a CQ zone you haven't worked: from the spot's grid, else its DXCC entity's zone (an "
                                    @"entity that spans several zones counts only with a grid)"),
        @(adif::hunt::kItuZones) : T(@"Stations in an ITU zone you haven't worked: from the spot's grid, else its DXCC entity's zone (an "
                                     @"entity that spans several zones counts only with a grid)"),
        @(adif::hunt::kParkToPark) : T(@"Other parks' activators, the parks you haven't hunted first: while your activation runs (Start "
                                       @"Activation…)"),
        @(adif::hunt::kWatch) : T(@"The calls, references and DXCC entities on your watch list (Watch List… in the Map's Spots)"),
    };
    size_t k = 0;
    for (unsigned tick : adif::hunt::kTicks) {
        NSButton *box = ADIFCheckbox(@(adif::hunt::tickName(tick)), NO);
        box.identifier = kHuntIds[k++];
        box.toolTip = tips[@(tick)];
        ADIFOnAction(box, ^{
            unsigned ticks = 0;
            for (auto &[t, b] : mw.huntTicks)
                if (b.state == NSControlStateValueOn) ticks |= t;
            hunt::setTicks(ticks);
        });
        mw.huntTicks.emplace_back(tick, box);
        [huntRows addObject:box];
    }
    mw.huntNeeded = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"All"), T(@"Needed first"), T(@"Needed only") ]
                                                      trackingMode:NSSegmentSwitchTrackingSelectOne
                                                            target:nil
                                                            action:nil];
    mw.huntNeeded.identifier = @"map.hunt.needed";
    mw.huntNeeded.controlSize = NSControlSizeSmall;
    mw.huntNeeded.font = theme::small();
    mw.huntNeeded.toolTip = T(@"Every spot the hunt keeps; the ones you need first (a new DXCC entity, zone, park or grid, then a new "
                              @"band, then a new mode); or only those");
    ADIFOnAction(mw.huntNeeded, ^{ hunt::setNeeded((adif::hunt::Needed)std::clamp<NSInteger>(mw.huntNeeded.selectedSegment, 0, 2)); });
    [huntRows addObject:mw.huntNeeded];
    mw.huntBox = controlRows(huntRows, 2);
    mw.huntBox.identifier = @"map.hunt";
    NSStackView *viewsBody = controlRows(@[ mw.huntBox, quickScroll, saveView ], 4);
    [quickScroll.widthAnchor constraintEqualToAnchor:viewsBody.widthAnchor].active = YES;
    fillHunt();
    return viewsBody;
}

#pragma mark - The Spots card

NSView *spotsCardBody() {
    // Spots (On the Air's): the layer's boxes, their sources and filters, one station's spots.
    mw.spotsButton = smallButton(@"Sources and Filters…",
                                 @"The spots the Spots layer shows: how new, from which sources, which program; and what the "
                                 @"sources are doing", ^{ showSpotsPopover(); });
    mw.spotsButton.identifier = @"map.spots.open";
    // Refresh: the feeds asked again now, within their limits; what each did goes to the status line.
    mw.refreshSpotsButton = smallButton(@"Refresh Spots",
                                        @"Refresh the spots now: Spothole is asked again (at most once a minute), PSKReporter once its "
                                        @"5 minutes have passed, and a DX cluster waiting to reconnect connects",
                                        ^{
                                            setStatus(spotfeeds::refreshNow());
                                            refreshSpots();
                                        });
    mw.refreshSpotsButton.image = [NSImage imageWithSystemSymbolName:@"arrow.clockwise" accessibilityDescription:T(@"Refresh Spots")];
    mw.refreshSpotsButton.title = @"";  // the icon only; its name for VoiceOver below
    mw.refreshSpotsButton.imagePosition = NSImageOnly;
    mw.refreshSpotsButton.accessibilityLabel = T(@"Refresh Spots");
    mw.refreshSpotsButton.identifier = @"map.spots.refresh";
    mw.refreshSpotsButton.enabled = NO;
    mw.watchEdit = smallButton(@"Watch List…", @"The calls, references and DXCC entities you watch for: when one is spotted, it shows in My "
                                                 @"watch list, first among the spots, and under the bell",
                               ^{ showWatchList(mw.watchEdit); });
    mw.watchEdit.image = [NSImage imageWithSystemSymbolName:@"star" accessibilityDescription:nil];
    mw.watchEdit.imagePosition = NSImageLeading;
    mw.watchEdit.identifier = @"map.watch.edit";
    NSStackView *spotsLine = controlLine(@[ mw.spotsButton, mw.refreshSpotsButton ]);
    [spotsLine setCustomSpacing:4 afterView:mw.spotsButton];
    mw.heatBox = layerBox(N(@"Heat map"), &settings::mapSpotHeat,
                          N(@"The spots shown as a heat map: warmer where more stations are spotted now (the band, mode and Quick View apply)"),
                          @"map.spotheat");
    return controlRows(@[ mw.heatBox, mw.overlay[kLayerSpots], spotsLine, mw.watchEdit ], 8);
}

#pragma mark - The Layers card

// The layers' boxes, a row a layer in the Layers card's first three sub-cards (worked areas, programs, places), with their
// Worked, All and Labels boxes under their headings: each layer's from its entry (mapLayers), in the table's order.
NSMutableArray<NSView *> *layerGroupCards() {
    ADIFMapLook saved = savedLook();
    auto box = [](bool on, NSString *kind, const MapLayerSpec &l, NSString *tip, NSString *spoken) {
        NSButton *b = ADIFCheckbox(@"", on);
        b.identifier = [NSString stringWithFormat:@"map.%@.%@", kind, l.ident];
        b.toolTip = T(tip);
        b.accessibilityLabel = [NSString stringWithFormat:T(spoken), T(l.title)];
        return b;
    };
    auto heading = [](NSString *text, NSFontWeight weight) {  // a column's or a section's title
        NSTextField *t = ADIFLabel(text);
        t.font = theme::small(weight);
        t.textColor = theme::faint();
        return t;
    };
    mw.layerGroupCards = [NSMutableDictionary dictionary];
    // Other programs (WWFF, SOTA, IOTA's references in the log...): a box for them all, the name a
    // menu of which. Its title is the short "Others": the row sits in the Programs card, in the
    // column of the layers' names, and the card is no wider than the others' for it.
    mw.programs = pullDown(@"Others", @"Other programs' references, a colour each: WWFF parks, SOTA summits, IOTA islands, GMA, "
                                      @"bunkers, castles… (IOTA starts hidden: callbooks fill it in for every island station)");
    mw.programs.bordered = NO;
    ((NSPopUpButtonCell *)mw.programs.cell).arrowPosition = NSPopUpArrowAtBottom;
    mw.programs.identifier = @"map.programs";
    mw.programs.accessibilityLabel = T(@"Other programs");
    {  // as wide as its title, not its longest item (which would widen the sidebar's least width)
        CGFloat w = std::ceil([T(@"Others") sizeWithAttributes:@{NSFontAttributeName : mw.programs.font}].width) + 24;
        [mw.programs.widthAnchor constraintEqualToConstant:w].active = YES;
    }
    mw.otherBox = ADIFCheckbox(@"", true);
    mw.otherBox.identifier = @"map.show.others";
    mw.otherBox.toolTip = T(@"The references of other programs you worked (WWFF, SOTA, IOTA…), a colour each; the name chooses which");
    mw.otherBox.accessibilityLabel = T(@"Show other programs");
    ADIFOnAction(mw.otherBox, ^{ otherProgramsChanged(); });
    // The three columns, each said in full on its heading.
    NSTextField *workedHead = heading(N(@"Worked"), NSFontWeightMedium), *allHead = heading(N(@"All"), NSFontWeightMedium),
                *labelsHead = heading(N(@"Labels"), NSFontWeightMedium);
    workedHead.toolTip = T(@"Worked: mark what you worked on the layer: squares, countries, states, counties and zones shaded in the map's "
                           @"colours, parks badged, IOTA groups filled in");
    allHead.toolTip = T(@"All: draw the whole layer, every square, country, state, county, zone, park or group, worked or not");
    labelsHead.toolTip = T(@"Labels: write their names or numbers (while the layer shows)");
    auto columnHeads = [&]() {  // each card says its columns: a set of headings of its own
        NSArray<NSTextField *> *h = @[ heading(N(@"Worked"), NSFontWeightMedium), heading(N(@"All"), NSFontWeightMedium),
                                       heading(N(@"Labels"), NSFontWeightMedium) ];
        h[0].toolTip = workedHead.toolTip, h[1].toolTip = allHead.toolTip, h[2].toolTip = labelsHead.toolTip;
        return h;
    };
    struct LayerGroup {
        NSString *name, *title, *symbol;
        NSMutableArray *rows;
    };
    std::vector<LayerGroup> layerGroups = {{@"areas", N(@"Worked areas"), @"square.grid.3x3.fill", [NSMutableArray array]},
                                           {@"programs", N(@"Programs"), @"leaf", [NSMutableArray array]},
                                           {@"places", N(@"Places"), @"mappin.and.ellipse", [NSMutableArray array]},
                                           {@"satellites", N(@"Satellites"), @"dot.radiowaves.up.forward", [NSMutableArray array]}};
    for (const MapLayerSpec &l : mapLayers()) {
        bool spots = l.boxes == LayerBoxes::AllLabelsLines;  // spots are never "worked": All shows them, Labels their calls
        bool worked = l.boxes == LayerBoxes::WorkedAllLabels;
        mw.show[l.id] = l.showSetting ? box(saved[l.id].show, @"show", l, l.showTip, worked ? N(@"Show worked %@") : N(@"Show %@")) : nil;
        mw.overlay[l.id] = l.overlaySetting ? box(saved[l.id].overlay, @"overlay", l, l.overlayTip, N(@"Overlay %@")) : nil;
        mw.labels[l.id] = l.labelsSetting ? box(saved[l.id].labels, @"labels", l, l.labelsTip, N(@"Labels for %@")) : nil;
        NSMutableArray *rows = layerGroups[(size_t)l.card].rows;
        NSTextField *name = ADIFLabel(l.title);
        name.menu = [[NSMenu alloc] initWithTitle:[@"layer:" stringByAppendingString:l.ident]];  // filled by the list's menu delegate
        name.toolTip = T(@"Right-click for this layer's menu: its boxes, this layer only, the shading");
        name.identifier = [@"map.layername." stringByAppendingString:l.ident];
        name.menu.delegate = mw.listRows;  // which fills it as it opens
        if (spots) {  // All and Labels in the row; the lines from the spotters a box of the Spots card's
            [rows addObject:@[ name, [NSGridCell emptyContentView], mw.show[l.id], mw.labels[l.id] ]];
            mw.overlay[l.id].title = T(@"Lines from the spotters");
            mw.overlay[l.id].accessibilityLabel = nil;  // its title says it now
            continue;
        }
        if (l.boxes == LayerBoxes::AllLabels) {  // the satellites
            [rows addObject:@[ name, [NSGridCell emptyContentView], mw.show[l.id], mw.labels[l.id] ]];
            continue;
        }
        if (!worked) {  // the contact in hand: All alone
            [rows addObject:@[ name, [NSGridCell emptyContentView], mw.show[l.id], [NSGridCell emptyContentView] ]];
            continue;
        }
        [rows addObject:@[ name, mw.show[l.id] ?: [NSGridCell emptyContentView], mw.overlay[l.id], mw.labels[l.id] ]];
    }
    // The programs' last row: the others.
    [layerGroups[(size_t)LayerCard::Programs].rows
        addObject:@[ mw.programs, mw.otherBox, [NSGridCell emptyContentView], [NSGridCell emptyContentView] ]];
    NSMutableArray<NSView *> *layerCards = [NSMutableArray array];
    // The boxes' columns: each as wide as its heading or its box in this language, and the same in
    // every card, so the boxes line up under the headings from one card to the next.
    CGFloat boxColumn[3];
    {
        NSArray<NSTextField *> *sample = @[ workedHead, allHead, labelsHead ];
        CGFloat boxWidth = std::ceil(mw.overlay[kLayerSquares].fittingSize.width);
        for (int c = 0; c < 3; ++c) boxColumn[c] = std::max(boxWidth, std::ceil(sample[c].fittingSize.width));
    }
    for (const LayerGroup &g : layerGroups) {
        NSArray<NSTextField *> *h = columnHeads();
        NSMutableArray *gridRows = [NSMutableArray arrayWithObject:@[ [NSGridCell emptyContentView], h[0], h[1], h[2] ]];
        [gridRows addObjectsFromArray:g.rows];
        NSGridView *grid = [NSGridView gridViewWithViews:gridRows];
        grid.rowSpacing = 4;
        grid.columnSpacing = 8;
        for (NSInteger c = 1; c < grid.numberOfColumns; ++c) {
            [grid columnAtIndex:c].xPlacement = NSGridCellPlacementCenter;
            [grid columnAtIndex:c].width = boxColumn[c - 1];
        }
        for (NSInteger r = 0; r < grid.numberOfRows; ++r) [grid rowAtIndex:r].yPlacement = NSGridCellPlacementCenter;
        grid.identifier = [@"map.layers." stringByAppendingString:g.name];
        NSView *body = grid;
        if ([g.name isEqualToString:@"satellites"]) {  // boxes of their own under the row
            NSStackView *both = controlRows(@[ grid, satelliteBoxes() ], 4);
            body = both;
        }
        [layerCards addObject:layerGroupCard(g.name, g.title, g.symbol, body)];
    }
    labelsFollow();
    for (const MapLayerSpec &l : mapLayers()) {
        MapLayerId id = l.id;
        if (mw.show[id]) ADIFOnAction(mw.show[id], ^{ layerChanged(id, 0); });
        if (mw.overlay[id]) ADIFOnAction(mw.overlay[id], ^{ layerChanged(id, 1); });
        if (mw.labels[id]) ADIFOnAction(mw.labels[id], ^{ layerChanged(id, 2); });
    }
    return layerCards;
}

// The Layers card's body: the layers' sub-cards, then the contacts', the sun's and the base map's.
NSView *layersCardBody(NSMutableArray<NSView *> *layerCards) {
    // The contacts: their markers and paths, and the home station.
    mw.contacts = ADIFCheckbox(@"QSO markers", settings::mapContacts.get());
    mw.contacts.identifier = @"map.contacts";
    mw.contacts.toolTip = T(@"A marker at each contact's own place: its LAT and LON, else a GRIDSQUARE of 6 or 8 characters (a 4-character "
                          @"square is 100 km or more across: Show grid squares shows those). Map Display (Settings) chooses pins, dots or crosshairs");
    mw.lines = ADIFCheckbox(@"Contact paths", settings::mapPaths.get());
    mw.lines.identifier = @"map.lines";
    mw.lines.toolTip = T(@"A great-circle line from your station to each contact, in its marker's colour; Map Display (Settings) chooses their look");
    mw.mine = ADIFCheckbox(@"Home station", settings::mapMine.get());
    mw.mine.identifier = @"map.mine";
    mw.mine.toolTip = T(@"A star at each MY_GRIDSQUARE in the log");
    ADIFOnAction(mw.contacts, ^{ qsoFilterChanged(mw.contacts); });
    for (NSButton *b in @[ mw.lines, mw.mine ]) ADIFOnAction(b, ^{
        settings::mapPaths.set(mw.lines.state == NSControlStateValueOn);
        settings::mapMine.set(mw.mine.state == NSControlStateValueOn);
        applyLook();
        fillLook();
    });
    // The sun: the grey line and day and night (Map Display says how, and when).
    auto sunBox = [](NSString *title, const settings::Flag *setting, NSString *tip) {
        NSButton *b = ADIFCheckbox(title, setting->get());
        b.toolTip = T(tip);
        __weak NSButton *weak = b;
        ADIFOnAction(b, ^{
            setting->set(weak.state == NSControlStateValueOn);
            applyLook();
            fillLook();
        });
        return b;
    };
    mw.greyLineBox = sunBox(@"Grey line", &settings::mapGreyLine,
                            N(@"The band of dawn and dusk round the Earth, where low-band paths open (Settings, Map Display: when)"));
    mw.greyLineBox.identifier = @"map.greyline";
    mw.dayNightBox = sunBox(@"Day and night", &settings::mapDayNight,
                            N(@"Night shaded on the map (Settings, Map Display: now or at the QSO chosen)"));
    mw.dayNightBox.identifier = @"map.daynight";
    mw.auroraBox = layerBox(N(@"Aurora"), &settings::mapAurora,
                            N(@"The aurora now, from NOAA SWPC's OVATION forecast (30 to 90 minutes ahead; fetched every 15 minutes while it shows): "
                              @"green where there is a chance of seeing it overhead, red where it is likely"),
                            @"map.aurora");
    mw.beaconsBox = layerBox(N(@"NCDXF beacons"), &settings::mapBeacons,
                             N(@"The 18 NCDXF/IARU beacons, taking turns on 14.100, 18.110, 21.150, 24.930 and 28.200 MHz: the ones sending now are "
                               @"ringed in their band's colour (only the band filter's band, when it is one of them)"),
                             @"map.beacons");
    // Base map: the land's terrain (shaded relief), subtle or strong.
    int terrain = settings::mapTerrain.get();
    mw.terrainBox = ADIFCheckbox(@"Terrain", terrain > 0);
    mw.terrainBox.identifier = @"map.terrain";
    mw.terrainBox.toolTip = T(@"Mountains and valleys shaded on the land (Natural Earth's shaded relief), fading out as you zoom in past its detail");
    mw.terrainStrength = ADIFPopup(@[ @"Subtle##terrain", @"Strong##terrain" ]);
    mw.terrainStrength.identifier = @"map.terrain.strength";
    mw.terrainStrength.controlSize = NSControlSizeSmall;
    mw.terrainStrength.font = theme::small();
    mw.terrainStrength.toolTip = T(@"How strongly the terrain is shaded");
    mw.terrainStrength.accessibilityLabel = T(@"Terrain strength");
    // Never chosen: the terrain's own.
    [mw.terrainStrength selectItemAtIndex:std::clamp(settings::mapTerrainStrength.get(terrain ? terrain - 1 : 0), 0, 1)];
    mw.terrainStrength.enabled = terrain > 0;
    auto terrainChanged = ^{
        bool on = mw.terrainBox.state == NSControlStateValueOn;
        settings::mapTerrainStrength.set(mw.terrainStrength.indexOfSelectedItem);
        settings::mapTerrain.set(on ? mw.terrainStrength.indexOfSelectedItem + 1 : 0);
        mw.terrainStrength.enabled = on;
        applyLook();
    };
    ADIFOnAction(mw.terrainBox, terrainChanged);
    ADIFOnAction(mw.terrainStrength, terrainChanged);
    NSStackView *terrainLine = controlLine(@[ mw.terrainBox, mw.terrainStrength ]);
    auto stackBody = [&](NSArray<NSView *> *views) {
        NSStackView *body = controlRows(views, 6);
        for (NSView *v in views) [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
        return body;
    };
    [layerCards addObject:layerGroupCard(@"contacts", N(@"Contacts"), @"person.2", stackBody(@[ mw.contacts, mw.lines, mw.mine ]))];
    [layerCards addObject:layerGroupCard(@"sun", N(@"Sun and propagation"), @"sun.max",
                                         stackBody(@[ mw.greyLineBox, mw.dayNightBox, mw.auroraBox, mw.beaconsBox ]))];
    [layerCards addObject:layerGroupCard(@"base", N(@"Base map"), @"map", stackBody(@[ terrainLine ]))];
    // The legend, over them all: it says what every one of them shows.
    mw.legendBox = ADIFCheckbox(@"Legend", settings::mapLegend.get() > 0);
    mw.legendBox.identifier = @"map.legend";
    mw.legendBox.toolTip = T(@"What the colours and markers mean, a section for each layer shown, with the chosen satellite's frequencies and orbit. "
                             @"Drag it to another corner; Settings, Map Display, has its corner and layout");
    ADIFOnAction(mw.legendBox, ^{ toggleLegend(); });
    [layerCards insertObject:mw.legendBox atIndex:0];
    NSStackView *layerSection = controlRows(layerCards, 8);
    for (NSView *v in layerCards) [v.widthAnchor constraintEqualToAnchor:layerSection.widthAnchor].active = YES;
    for (const std::string &n : settings::mapLayerGroupsClosed.items())
        if (mw.layerGroupCards[ADIFString(n)]) setLayerGroupOpen(ADIFString(n), false);
    return layerSection;
}

#pragma mark - The Map card

// The Map card's body: the presets, the palette, Colour by, the projection and the region. `measured`: the controls the
// sidebar's least width is measured by.
NSView *mapCardBody(NSArray<NSView *> *__autoreleasing *measured) {
    mw.colorBy = ADIFPopup(@[ @"Colour by confirmation", @"Colour by band", @"Colour by mode", @"Colour by QSO count",
                              @"Colour by year first worked" ]);
    [mw.colorBy selectItemAtIndex:settings::mapColorBy.get()];
    mw.colorBy.toolTip = T(@"How the map colours what you worked (squares, countries, areas, parks), the contacts and the spots");
    // The projection.
    mw.projection = ADIFPopup(@[ @"Equirectangular", @"Mercator", @"Equal Earth", @"Globe" ]);
    mw.projection.autoenablesItems = NO;
    mw.projection.toolTip = T(@"Equirectangular: the grid as rectangles. Mercator: familiar shapes. Equal Earth: true sizes. Globe: the Earth "
                            @"as seen from space, centred on your grid; drag (or the arrow keys) to turn it any way, zoom in for detail, "
                            @"World to come home. Bearings from the centre are true (beam headings)");
    NSPopUpButton *mapPreset = pullDown(@"Map Presets", @"Quickly switch to a world, globe or regional view. World and regional presets use Equal Earth; Home returns to your saved view. Map colours and filters are unchanged.");
    mapPreset.identifier = @"map.preset";
    mapPreset.accessibilityLabel = T(@"Map Presets");
    NSMenuItem *worldPreset = [mapPreset.menu addItemWithTitle:T(@"World overview") action:nil keyEquivalent:@""];
    worldPreset.toolTip = T(@"Show the whole world in the Equal Earth projection.");
    ADIFBlockMenuItem(worldPreset, ^{
        settings::mapProjection.set(2);
        [mw.projection selectItemAtIndex:2];
        applyProjection();
        [mw.view showWorld];
    });
    NSMenuItem *homePreset = [mapPreset.menu addItemWithTitle:T(@"Home view") action:nil keyEquivalent:@""];
    homePreset.toolTip = T(@"Return to your saved Home View, or centre the map on your station.");
    ADIFBlockMenuItem(homePreset, ^{ goHomeView(); });
    NSMenuItem *globePreset = [mapPreset.menu addItemWithTitle:T(@"Globe from Home") action:nil keyEquivalent:@""];
    globePreset.toolTip = T(@"Show the Earth as a globe, centred on your station when available.");
    ADIFBlockMenuItem(globePreset, ^{
        settings::mapProjection.set(3);
        [mw.projection selectItemAtIndex:3];
        applyProjection();
        goHomeView();
    });
    [mapPreset.menu addItem:NSMenuItem.separatorItem];
    for (const MapRegion &preset : kMapRegions) {
        NSMenuItem *item = [mapPreset.menu addItemWithTitle:T(preset.name) action:nil keyEquivalent:@""];
        item.toolTip = [NSString stringWithFormat:T(@"Show %@ in the Equal Earth projection."), T(preset.name)];
        MapRegion chosen = preset;
        ADIFBlockMenuItem(item, ^{
            settings::mapProjection.set(2);
            [mw.projection selectItemAtIndex:2];
            applyProjection();
            [mw.view showWest:chosen.west south:chosen.south east:chosen.east north:chosen.north];
        });
    }
    NSPopUpButton *region = pullDown(@"Region", @"Zoom to a continent (on the globe, turn to face it)");
    region.identifier = @"map.region";
    for (const MapRegion &r : kMapRegions) {
        NSMenuItem *item = [region.menu addItemWithTitle:T(r.name) action:nil keyEquivalent:@""];
        MapRegion chosen = r;
        ADIFBlockMenuItem(item, ^{ [mw.view showWest:chosen.west south:chosen.south east:chosen.east north:chosen.north]; });
    }
    ADIFOnAction(mw.colorBy, ^{
        settings::mapColorBy.set(mw.colorBy.indexOfSelectedItem);
        applyLook();
    });
    ADIFOnAction(mw.projection, ^{
        settings::mapProjection.set(mw.projection.indexOfSelectedItem);
        applyProjection();
    });
    auto fullWidth = [](NSStackView *stack, NSArray<NSView *> *views) {  // these as wide as the stack
        for (NSView *v in views) [v.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    };
    // The palettes, a swatch each: the map's colours in small.
    NSMutableArray *swatches = [NSMutableArray array];
    NSArray<NSString *> *paletteTips = @[
        N(@"Standard palette: familiar map colours, with worked and confirmed places easy to distinguish."),
        N(@"Colour-blind safe palette: uses distinguishable colours for bands, modes and map markers."),
        N(@"High contrast palette: stronger contrast between the map background, land and markers."),
        N(@"Light palette: a bright map designed for printing and light backgrounds."),
        N(@"Night palette: red-only map colours to help preserve night vision."),
    ];
    for (NSUInteger i = 0; i < kPaletteTitles.count; ++i) {
        const MapPalette &pal = paletteAt((int)i);
        bool night = pal.night;
        unsigned ocean = pal.ocean, land = pal.land, confirmed = pal.confirmed, worked = pal.worked;
        auto ink = [night](unsigned c) {  // the night palette as it shows: reds of each colour's brightness
            if (!night) return rgb(c);
            double l = (0.2126 * ((c >> 16) & 255) + 0.7152 * ((c >> 8) & 255) + 0.0722 * (c & 255)) / 255;
            return [NSColor colorWithSRGBRed:l green:0 blue:0 alpha:1];
        };
        NSImage *img = [NSImage imageWithSize:NSMakeSize(48, 26)
                                      flipped:NO
                               drawingHandler:^BOOL(NSRect r) {
                                   NSBezierPath *frame = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0.75, 0.75) xRadius:4 yRadius:4];
                                   [ink(ocean) setFill];
                                   [frame fill];
                                   [NSGraphicsContext saveGraphicsState];
                                   [frame addClip];
                                   CGFloat sx = NSWidth(r) / 30.0, sy = NSHeight(r) / 16.0;
                                   NSAffineTransform *scale = [NSAffineTransform transform];
                                   [scale translateXBy:NSMinX(r) yBy:NSMinY(r)];
                                   [scale scaleXBy:sx yBy:sy];
                                   [scale concat];
                                   [ink(land) setFill];
                                   [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(-6, -8, 26, 20)] fill];
                                   [ink(confirmed) setFill];
                                   [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(7, 5, 6, 6)] fill];
                                   [ink(worked) setFill];
                                   [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(19, 6, 6, 6)] fill];
                                   [NSGraphicsContext restoreGraphicsState];
                                   [[NSColor colorWithWhite:0.5 alpha:0.6] setStroke];
                                   [frame stroke];
                                   return YES;
                               }];
        img.accessibilityDescription = T(paletteTips[i]);
        [swatches addObject:img];
    }
    mw.paletteBar = [NSSegmentedControl segmentedControlWithImages:swatches trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:nil];
    mw.paletteBar.controlSize = NSControlSizeRegular;
    for (NSUInteger i = 0; i < kPaletteTitles.count; ++i) {
        [mw.paletteBar setWidth:54 forSegment:(NSInteger)i];
        [mw.paletteBar setToolTip:T(paletteTips[i]) forSegment:(NSInteger)i];
    }
    mw.paletteBar.segmentDistribution = NSSegmentDistributionFillEqually;
    mw.paletteBar.identifier = @"map.palette";
    mw.paletteBar.accessibilityLabel = T(@"Palette");
    mw.paletteBar.selectedSegment = settings::mapPalette.get();
    mw.paletteBar.enabled = !ADIFNightMode();  // Night Mode sets it
    ADIFOnAction(mw.paletteBar, ^{
        settings::mapPalette.set(mw.paletteBar.selectedSegment);
        applyLook();
        fillLook();
    });
    NSStackView *paletteRow = controlRows(@[ ADIFLabel(@"Map palette"), mw.paletteBar ], 4);
    NSStackView *mapRows = controlRows(@[ mapPreset, paletteRow, mw.colorBy, mw.projection, region ], 6);
    fullWidth(mapRows, @[ mapPreset, paletteRow, mw.colorBy, mw.projection, region ]);
    *measured = @[ mapPreset, mw.paletteBar, mw.colorBy, mw.projection, region ];
    return mapRows;
}

}  // namespace

void fillRegionMenu(NSMenu *menu) {
    [menu removeAllItems];
    NSMenuItem *world = [menu addItemWithTitle:T(@"Whole World") action:nil keyEquivalent:@""];
    world.identifier = @"map.menu.region.world";
    ADIFBlockMenuItem(world, ^{ [mw.view showWorld]; });
    [menu addItem:NSMenuItem.separatorItem];
    for (const MapRegion &r : kMapRegions) {
        NSMenuItem *item = [menu addItemWithTitle:T(r.name) action:nil keyEquivalent:@""];
        item.identifier = [@"map.menu.region." stringByAppendingString:[r.name.lowercaseString stringByReplacingOccurrencesOfString:@" "
                                                                                                                         withString:@""]];
        MapRegion chosen = r;
        ADIFBlockMenuItem(item, ^{ [mw.view showWest:chosen.west south:chosen.south east:chosen.east north:chosen.north]; });
    }
}

#pragma mark - The sidebar

NSView *makeSidebar(CGFloat *leastWidth) {
    NSMutableArray<NSView *> *layerCards = layerGroupCards();
    NSArray<NSView *> *measured = nil;
    NSView *viewsBody = quickViewsCardBody(), *spotsBody = spotsCardBody(), *layerSection = layersCardBody(layerCards),
           *mapRows = mapCardBody(&measured);
    NSArray<NSView *> *sectionViews = @[
        sectionCard(@"views", N(@"Quick Views"), @"bookmark", viewsBody),
        mw.spotsSection = sectionCard(@"spots", N(@"Spots"), @"antenna.radiowaves.left.and.right", spotsBody),
        sectionCard(@"layers", N(@"Layers"), @"square.3.stack.3d", layerSection), sectionCard(@"map", N(@"Map"), @"map", mapRows)
    ];
    mw.spotsSection.hidden = !onAir();
    mw.sectionCards[@"layers"].bodyInset = 10;  // its cards have the padding of their own: 10 between their edges and its
    NSStackView *sideColumn = cardColumn(sectionViews, &settings::mapSidebarOrder);
    mw.sidebar = scrollingPane(sideColumn, @"map.sidebar", YES);
    {  // its least width: its layers' cards and its menus whole, in this language
        // What the sidebar has round a card: the column's margins, the card's own and a scroller.
        const CGFloat column = 16, scroller = 14;
        CGFloat least = 280;
        for (NSView *v in layerCards)
            least = std::max(least, std::ceil(v.fittingSize.width) + 2 * mw.sectionCards[@"layers"].bodyInset + column + scroller);
        for (NSView *v in measured)
            least = std::max(least, std::ceil(v.fittingSize.width) + 2 * mw.sectionCards[@"map"].bodyInset + column + scroller);
        *leastWidth = least;
    }
    return mw.sidebar;
}

}  // namespace map
