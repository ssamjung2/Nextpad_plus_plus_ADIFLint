// The Map's window, made once: its header and toolbar, the sidebar, the list, the selected panel, the map and the footer.
#import "Panels/Map/MapInternal.h"
#import "Map.h"
#import "Accordion.h"
#import "Night.h"
#import "ParkOutlines.h"
#import "L10n.h"
#import "MapView.h"
#import "Network.h"
#import "PluginHost.h"
#import "Solar.h"
#import "Panels.h"
#import "Spots.h"
#import "Uploads.h"
#import "ToolWindow.h"
#import "Workspace.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#include "adif_styles.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <set>

using namespace adifhost;

using namespace mapkit;

// A filter's popup that names what it filters while it filters ("Band: 20m"; "All bands" as it is).
@interface ADIFPrefixPopUpCell : NSPopUpButtonCell
@property(nonatomic, copy) NSString *prefix;
@end

@implementation ADIFPrefixPopUpCell
- (NSAttributedString *)shown:(NSAttributedString *)title {
    if (!self.prefix.length || self.indexOfSelectedItem <= 0 || !title.length) return title;
    NSMutableAttributedString *t = [title mutableCopy];
    [t insertAttributedString:[[NSAttributedString alloc] initWithString:[self.prefix stringByAppendingString:@" "]
                                                              attributes:[title attributesAtIndex:0 effectiveRange:nil]]
                      atIndex:0];
    return t;
}
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)view {
    // The frame is the item's own title's width: the prefix needs the room the popup has (less its arrows).
    if (self.prefix.length && self.indexOfSelectedItem > 0) frame.size.width = std::max(frame.size.width, NSWidth(view.bounds) - frame.origin.x - 18);
    return [super drawTitle:[self shown:title] withFrame:frame inView:view];
}
- (NSSize)cellSize {
    NSSize size = [super cellSize];
    if (self.prefix.length && self.indexOfSelectedItem > 0)
        size.width += std::ceil([[self.prefix stringByAppendingString:@" "] sizeWithAttributes:@{NSFontAttributeName : self.font ?: [NSFont systemFontOfSize:0]}].width);
    return size;
}
@end

// A view whose content starts at its top: the Map's sidebars scroll down from there.
@interface ADIFMapColumnView : NSView
@end

@implementation ADIFMapColumnView
- (BOOL)isFlipped {
    return YES;
}
@end

namespace worldmap {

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

void cmdMap() {
    if (!mw.window) {
        mw.window = [[ADIFMapWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1460, 900)
                                               styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                         NSWindowStyleMaskMiniaturizable
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
        ((ADIFMapWindow *)mw.window).dockItem = kDockMap;
        mw.window.title = T(@"Interactive Map");
        mw.window.identifier = @"map.window";  // its title names the log
        mw.window.releasedWhenClosed = NO;
        mw.window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
        mw.window.contentMinSize = NSMakeSize(1100, 700);
        NSView *root = mw.window.contentView;
        // The layers: a row each, in sections (areas, programs, places), with its Show, Overlay and
        // Labels boxes under their titles.
        ADIFMapStyle saved = savedStyle();
        auto box = [](bool on, NSString *kind, const LayerUi &l, NSString *tip, NSString *spoken) {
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
        // A sub-card of the Layers section: an outlined card in the card, its header opening and closing it (remembered).
        mw.layerGroupCards = [NSMutableDictionary dictionary];
        mw.layerMenus = [NSMutableArray array];
        auto subCard = [&](NSString *name, NSString *title, NSString *symbol, NSView *body) -> ADIFAccordion * {
            ADIFAccordion *card = [[ADIFAccordion alloc] initWithIdentifier:[@"map.layergroup." stringByAppendingString:name] title:title symbol:symbol body:body level:2];
            card.onToggle = ^(BOOL open) { setLayerGroupOpen(name, open); };
            mw.layerGroupCards[name] = card;
            return card;
        };
        // Other programs (WWFF, SOTA, IOTA's references in the log...): a box for them all, the name a
        // menu of which. Its title is the short "Others": the row sits in the Programs card, in the
        // column of the layers' names, and the card is no wider than the others' for it.
        mw.programs = pullDown(@"Others", @"Other programs' references, a colour each: WWFF parks, SOTA summits, IOTA islands, GMA, "
                                          @"bunkers, castles... (IOTA starts hidden: callbooks fill it in for every island station)");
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
        mw.otherBox.toolTip = T(@"The references of other programs you worked (WWFF, SOTA, IOTA...), a colour each; the name chooses which");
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
                                               {@"places", N(@"Places"), @"mappin.and.ellipse", [NSMutableArray array]}};
        size_t group = 0;
        for (const LayerUi &l : kLayerUi) {
            mw.show[l.id] = l.showKey ? box(saved[l.id].show, @"show", l, l.showTip, l.id == kLayerSpots ? N(@"Show %@") : N(@"Show worked %@")) : nil;
            mw.overlay[l.id] = box(saved[l.id].overlay, @"overlay", l, l.overlayTip, N(@"Overlay %@"));
            mw.labels[l.id] = box(saved[l.id].labels, @"labels", l, l.labelsTip, N(@"Labels for %@"));
            if (l.id == kLayerPota || l.id == kLayerCities) {
                if (l.id == kLayerCities)  // the programs' last row: the others
                    [layerGroups[group].rows addObject:@[ mw.programs, mw.otherBox, [NSGridCell emptyContentView], [NSGridCell emptyContentView] ]];
                group = l.id == kLayerPota ? 1 : 2;
            }
            NSTextField *name = ADIFLabel(l.title);
            name.menu = [[NSMenu alloc] initWithTitle:[@"layer:" stringByAppendingString:l.ident]];  // filled by the list's menu delegate
            name.toolTip = T(@"Right-click for this layer's menu: its boxes, this layer only, the shading");
            name.identifier = [@"map.layername." stringByAppendingString:l.ident];
            [mw.layerMenus addObject:name.menu];
            if (l.id == kLayerSpots) {  // spots are never "worked": All shows them, Labels their calls; the lines from the spotters are in Spots
                mw.show[l.id].toolTip = T(@"All: the stations spotted now, from the sources chosen in Spots (Spothole, a DX cluster, PSKReporter), "
                                          @"coloured as Colour by says");
                [layerGroups[group].rows addObject:@[ name, [NSGridCell emptyContentView], mw.show[l.id], mw.labels[l.id] ]];
                mw.overlay[l.id].title = T(@"Lines from the spotters");
                mw.overlay[l.id].accessibilityLabel = nil;  // its title says it now
                continue;
            }
            [layerGroups[group].rows addObject:@[ name, mw.show[l.id] ?: [NSGridCell emptyContentView], mw.overlay[l.id], mw.labels[l.id] ]];
        }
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
            [layerCards addObject:subCard(g.name, g.title, g.symbol, grid)];
        }
        labelsFollow();
        for (const LayerUi &l : kLayerUi) {
            MapLayerId id = l.id;
            if (mw.show[id]) ADIFOnAction(mw.show[id], ^{ layerChanged(id, 0); });
            ADIFOnAction(mw.overlay[id], ^{ layerChanged(id, 1); });
            ADIFOnAction(mw.labels[id], ^{ layerChanged(id, 2); });
        }
        // Markers, and how to colour them.
        mw.contacts = ADIFCheckbox(@"QSO markers", flag("mapContacts", false));
        mw.contacts.identifier = @"map.contacts";
        mw.contacts.toolTip = T(@"A marker at each contact's own place: its LAT and LON, else a GRIDSQUARE of 6 or 8 characters (a 4-character "
                              @"square is 100 km or more across: Show grid squares shows those). Map Appearance chooses pins, dots or crosshairs");
        mw.lines = ADIFCheckbox(@"Contact paths", flag("mapPaths", false));
        mw.lines.identifier = @"map.lines";
        mw.lines.toolTip = T(@"A great-circle line from your station to each contact, in its marker's colour; Map Appearance chooses their look");
        mw.mine = ADIFCheckbox(@"Home station", flag("mapMine", true));
        mw.mine.identifier = @"map.mine";
        mw.mine.toolTip = T(@"A star at each MY_GRIDSQUARE in the log");
        mw.colorBy = ADIFPopup(@[ @"Colour by confirmation", @"Colour by band", @"Colour by mode", @"Colour by QSO count",
                                  @"Colour by year first worked" ]);
        [mw.colorBy selectItemAtIndex:number("mapColorBy", 0, 4)];
        mw.colorBy.toolTip = T(@"How the map colours what you worked (squares, countries, areas, parks), the contacts and the spots");
        // Filters: which QSOs.
        mw.band = ADIFPopup(@[ @"All bands" ]);
        mw.mode = ADIFPopup(@[ @"All modes" ]);
        for (NSPopUpButton *p in @[ mw.band, mw.mode ]) {  // "Band: 20m" while it filters
            NSMenu *items = p.menu;
            ADIFPrefixPopUpCell *c = [[ADIFPrefixPopUpCell alloc] initTextCell:@"" pullsDown:NO];
            p.cell = c;
            c.menu = items;
            c.prefix = p == mw.band ? T(@"Band:") : T(@"Mode:");
            [c selectItemAtIndex:0];
        }
        // Live's spot filters, in the toolbar too: how new, from which source.
        NSMutableArray *ageBarTitles = [NSMutableArray array];
        for (const char *t : kSpotAgeBarTitles) [ageBarTitles addObject:@(t)];
        mw.spotAgeBar = ADIFPopup(ageBarTitles);
        mw.spotAgeBar.identifier = @"map.filter.age";
        mw.spotAgeBar.toolTip = T(@"How new the spots are (as in Sources and Filters)");
        ADIFOnAction(mw.spotAgeBar, ^{
            setSetting("mapSpotsAgeAt", std::to_string(mw.spotAgeBar.indexOfSelectedItem));
            if (mw.spotAge) [mw.spotAge selectItemAtIndex:mw.spotAgeBar.indexOfSelectedItem];
            refreshSpots();
        });
        mw.dxccBar = ADIFPopup(@[ @"Any DXCC", @"Needed on its band", @"New DXCC", @"New band", @"New mode", @"Worked before" ]);
        mw.potaBar = ADIFPopup(@[ @"Any program", @"POTA only", @"New POTA parks", @"Plain DX only" ]);
        for (NSPopUpButton *p in @[ mw.dxccBar, mw.potaBar ]) {  // "DXCC: New band", "Spots: POTA only" while they filter (before
                                                                  // their actions: a control's action is its cell's)
            NSMenu *items = p.menu;
            ADIFPrefixPopUpCell *c = [[ADIFPrefixPopUpCell alloc] initTextCell:@"" pullsDown:NO];
            p.cell = c;
            c.menu = items;
            c.prefix = p == mw.dxccBar ? T(@"DXCC:") : T(@"Spots:");
            [c selectItemAtIndex:0];
        }
        mw.dxccBar.identifier = @"map.filter.dxccNeed";
        mw.dxccBar.toolTip = T(@"The spots by what they mean for your DXCC (the Quick Views have them too)");
        ADIFOnAction(mw.dxccBar, ^{
            static const int kLens[] = {0, 1, 2, 3, 4, 8};
            NSInteger i = std::clamp<NSInteger>(mw.dxccBar.indexOfSelectedItem, 0, 5);
            chooseQuickView(kLens[i]);
        });
        mw.potaBar.identifier = @"map.filter.pota";
        mw.potaBar.toolTip = T(@"POTA's spots: all of them with the rest, only POTA's, only parks you haven't worked, or none (plain DX spots, "
                               @"no program); as Sources and Filters' program");
        ADIFOnAction(mw.potaBar, ^{
            NSInteger i = mw.potaBar.indexOfSelectedItem;
            setSetting("mapSpotsProgram", i == 1 || i == 2 ? "POTA" : i == 3 ? "-" : "");
            fillSpotsPopover();
            if (i == 2) chooseQuickView(5);  // New POTA parks
            else if (mw.spotLens == 5 || mw.spotLens == 6) chooseQuickView(0);
            else refreshSpots();
        });
        mw.spotSourceBar = ADIFPopup(@[ @"All sources" ]);
        for (adif::SpotSource src : kSpotSources) [mw.spotSourceBar addItemWithTitle:ADIFString(tr(adif::spotSourceName(src)))];
        mw.spotSourceBar.identifier = @"map.filter.source";
        mw.spotSourceBar.toolTip = T(@"Which source's spots show: all, or one of them (Sources and Filters can choose two)");
        ADIFOnAction(mw.spotSourceBar, ^{
            NSInteger i = mw.spotSourceBar.indexOfSelectedItem;
            if (i < 0 || i > (NSInteger)kSpotSourceCount) return;  // "2 sources": as Sources and Filters left them
            std::string hidden;
            for (size_t k = 0; k < kSpotSourceCount && i > 0; ++k)
                if ((NSInteger)k != i - 1) hidden += std::string(hidden.empty() ? "" : ",") + adif::spotSourceName(kSpotSources[k]);
            setSetting("mapSpotsHidden", hidden);
            fillSpotsPopover();
            refreshSpots();
        });
        mw.dates = ADIFPopup(@[ @"All dates", @"Last 30 days", @"Last 12 months", @"This year" ]);
        mw.confirmed = ADIFPopup(@[ @"All QSOs", @"Confirmed", @"Not confirmed", @"Confirmed on LoTW", @"Confirmed by eQSL", @"Confirmed by card",
                                    @"Not confirmed on LoTW" ]);
        mw.confirmed.toolTip = T(@"Confirmed by any of card (QSL_RCVD), LoTW or eQSL, or by one of them; or not");
        mw.confirmed.identifier = @"map.filter.confirmed";
        // Zoom, projection, style.
        mw.projection = ADIFPopup(@[ @"Equirectangular", @"Mercator", @"Equal Earth", @"Globe" ]);
        mw.projection.autoenablesItems = NO;
        mw.projection.toolTip = T(@"Equirectangular: the grid as rectangles. Mercator: familiar shapes. Equal Earth: true sizes. Globe: the Earth "
                                @"as seen from space, centred on your grid; drag (or the arrow keys) to turn it any way, zoom in for detail, "
                                @"World to come home. Bearings from the centre are true (beam headings)");
        NSButton *styleButton = smallButton(@"Map Appearance...", @"Map Appearance: colours, markers, how worked areas are shaded, lines to contacts, the legend, "
                                                             @"distance rings, day and night, the grey line",
                                            ^{ showStyleOptions(); });
        styleButton.identifier = @"map.style.open";
        mw.mapPreset = pullDown(@"Map Presets", @"Quickly switch to a world, globe or regional view. World and regional presets use Equal Earth; Home returns to your saved view. Map colours and filters are unchanged.");
        mw.mapPreset.identifier = @"map.preset";
        mw.mapPreset.accessibilityLabel = T(@"Map Presets");
        NSMenuItem *worldPreset = [mw.mapPreset.menu addItemWithTitle:T(@"World overview") action:nil keyEquivalent:@""];
        worldPreset.toolTip = T(@"Show the whole world in the Equal Earth projection.");
        ADIFBlockMenuItem(worldPreset, ^{
            setSetting("mapProjection", "2");
            [mw.projection selectItemAtIndex:2];
            applyProjection();
            [mw.view showWorld];
        });
        NSMenuItem *homePreset = [mw.mapPreset.menu addItemWithTitle:T(@"Home view") action:nil keyEquivalent:@""];
        homePreset.toolTip = T(@"Return to your saved Home View, or center the map on your station.");
        ADIFBlockMenuItem(homePreset, ^{ goHomeView(); });
        NSMenuItem *globePreset = [mw.mapPreset.menu addItemWithTitle:T(@"Globe from Home") action:nil keyEquivalent:@""];
        globePreset.toolTip = T(@"Show the Earth as a globe, centered on your station when available.");
        ADIFBlockMenuItem(globePreset, ^{
            setSetting("mapProjection", "3");
            [mw.projection selectItemAtIndex:3];
            applyProjection();
            goHomeView();
        });
        [mw.mapPreset.menu addItem:NSMenuItem.separatorItem];
        for (const MapRegion &preset : kMapRegions) {
            NSMenuItem *item = [mw.mapPreset.menu addItemWithTitle:T(preset.name) action:nil keyEquivalent:@""];
            item.toolTip = [NSString stringWithFormat:T(@"Show %@ in the Equal Earth projection."), T(preset.name)];
            MapRegion chosen = preset;
            ADIFBlockMenuItem(item, ^{
                setSetting("mapProjection", "2");
                [mw.projection selectItemAtIndex:2];
                applyProjection();
                [mw.view showWest:chosen.west south:chosen.south east:chosen.east north:chosen.north];
            });
        }
        mw.region = pullDown(@"Region", @"Zoom to a continent (on the globe, turn to face it)");
        mw.region.identifier = @"map.region";
        for (const MapRegion &r : kMapRegions) {
            NSMenuItem *item = [mw.region.menu addItemWithTitle:T(r.name) action:nil keyEquivalent:@""];
            MapRegion chosen = r;
            ADIFBlockMenuItem(item, ^{ [mw.view showWest:chosen.west south:chosen.south east:chosen.east north:chosen.north]; });
        }
        for (NSControl *c in @[ mw.contacts, mw.band, mw.mode, mw.dates, mw.confirmed ]) ADIFOnAction(c, ^{
            saveFlag("mapContacts", mw.contacts.state == NSControlStateValueOn);
            if (c == mw.dates && mw.dates.indexOfSelectedItem == 4) showDateRange();
            if (c == mw.confirmed && mw.viewSetConfirmed) {  // your own choice now, not Needs confirmation's
                mw.viewSetConfirmed = false;
                setSetting("mapQuickView", "-1");
            }
            refresh();
        });
        for (NSButton *b in @[ mw.lines, mw.mine ]) ADIFOnAction(b, ^{
            saveFlag("mapPaths", mw.lines.state == NSControlStateValueOn);
            saveFlag("mapMine", mw.mine.state == NSControlStateValueOn);
            applyStyle();
            fillStyle();
        });
        ADIFOnAction(mw.colorBy, ^{
            setSetting("mapColorBy", std::to_string(mw.colorBy.indexOfSelectedItem));
            applyStyle();
        });
        ADIFOnAction(mw.projection, ^{
            setSetting("mapProjection", std::to_string(mw.projection.indexOfSelectedItem));
            applyProjection();
        });
        mw.zoomLabel = ADIFLabel(@"1.0×");
        [mw.zoomLabel.widthAnchor constraintEqualToConstant:42].active = YES;  // up to "16384×" (Map Detail)
        NSButton *out = smallButton(@"−", @"Zoom out (−)", ^{ [mw.view zoomBy:1 / 1.5]; });
        NSButton *in = smallButton(@"+", @"Zoom in (+, or double-click the map)", ^{ [mw.view zoomBy:1.5]; });
        NSButton *fit = smallButton(@"Fit Log", @"Zoom to the log's QSOs (in Live, to the spots shown)", ^{
            if (live()) [mw.view fitSpots];
            else [mw.view fitLog];
        });
        NSButton *home = smallButton(@"Home", @"Your station in the middle of the map, at the zoom it has (Settings, Your Station's grid); or "
                                              @"the Home view you set (right-click: Set Home View)",
                                     ^{ goHomeView(); });
        home.identifier = @"map.home";
        mw.homeMenu = [[NSMenu alloc] init];  // filled by the list's menu delegate, made below
        home.menu = mw.homeMenu;
        NSButton *world = smallButton(@"World", @"The whole world (0)", ^{ [mw.view showWorld]; });
        NSButton *save = smallButton(@"Export PNG...", @"Save the map as it is shown now, with its legend", ^{ exportPng(); });
        mw.spotsButton = smallButton(@"Sources and Filters...", @"The spots the Spots layer shows: how new, from which sources, which program; and what the "
                                                  @"sources are doing", ^{ showSpotsPopover(); });
        mw.spotsButton.identifier = @"map.spots.open";
        // Refresh: the feeds asked again now, within their limits; what each did goes to the status line.
        mw.refreshSpotsButton = smallButton(@"Refresh Spots", @"Refresh the spots now: Spothole is asked again (at most once a minute), PSKReporter once its "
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
        mw.watchEdit = smallButton(@"Watch List...", @"The calls, references and DXCC entities you watch for: when one is spotted, it shows in My "
                                                     @"watch list, first among the spots, and under the bell",
                                   ^{ showWatchList(mw.watchEdit); });
        mw.watchEdit.image = [NSImage imageWithSystemSymbolName:@"star" accessibilityDescription:nil];
        mw.watchEdit.imagePosition = NSImageLeading;
        mw.watchEdit.identifier = @"map.watch.edit";
        // Who hears a station (More Filters' Spots): its spots turned around, as on PSKReporter's map.
        mw.spotsOnly = ADIFCheckbox(@"Show who hears", flag("mapSpotsOnly", false));
        mw.spotsOnly.toolTip = T(@"Turn the spots around: the stations that heard this one (you, when the callsign is empty), each where it is with "
                                 @"a line to it, as on PSKReporter's map. PSKReporter is asked about this callsign while it is on");
        mw.spotsOnly.identifier = @"map.spots.only";
        mw.spotsOnlyCall = [NSTextField textFieldWithString:ADIFString(setting("mapSpotsOnlyCall"))];
        mw.spotsOnlyCall.placeholderString = setting("stationCall").empty() ? T(@"callsign") : ADIFString(setting("stationCall"));
        mw.spotsOnlyCall.toolTip = T(@"The station whose listeners to show; empty: your callsign (Your Station)");
        mw.spotsOnlyCall.identifier = @"map.spots.onlyCall";
        ((NSTextFieldCell *)mw.spotsOnlyCall.cell).sendsActionOnEndEditing = YES;
        [mw.spotsOnlyCall.widthAnchor constraintEqualToConstant:110].active = YES;
        ADIFOnAction(mw.spotsOnly, ^{
            saveFlag("mapSpotsOnly", mw.spotsOnly.state == NSControlStateValueOn);
            refreshSpots();
        });
        ADIFOnAction(mw.spotsOnlyCall, ^{
            NSString *call = [[mw.spotsOnlyCall.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
            mw.spotsOnlyCall.stringValue = call;
            setSetting("mapSpotsOnlyCall", ADIFStd(call));
            if (call.length && mw.spotsOnly.state != NSControlStateValueOn) {  // a callsign typed: ticked too
                mw.spotsOnly.state = NSControlStateValueOn;
                saveFlag("mapSpotsOnly", true);
            }
            refreshSpots();
        });
        // POTA parks in: the park filter (which parks you haven't worked show), beside the spots.
        mw.parkPlacesButton = smallButton(@"everywhere", @"Which POTA parks you haven't worked show, on the map and in the list beside it: "
                                                         @"those in the POTA locations and US counties you choose (at first, your station's)",
                                          ^{ showParkPlaces(); });
        mw.parkPlacesButton.identifier = @"map.parkplaces.open";
        mw.moreFilters = smallButton(@"More Filters...", @"Keep the QSOs in chosen places: continents, countries, zones, US states, counties and "
                                                          @"regions, POTA locations; choose where unworked POTA parks show", ^{ showMoreFilters(); });
        mw.moreFilters.identifier = @"map.filter.more";
        mw.clearFilters = smallButton(@"Clear", @"Show every QSO again: all bands, modes, dates and places (and in Live, every spot)", ^{
            for (NSPopUpButton *p in @[ mw.band, mw.mode, mw.dates, mw.confirmed ]) [p selectItemAtIndex:0];
            if (live()) {  // every spot again: any program (POTA's own in POTA), source and country too
                setSetting("mapSpotsProgram", workflow() == 3 ? "POTA" : "");
                setSetting("mapSpotsHidden", "");
                setSetting("mapSpotsDxOnly", "0");
                setSetting("mapSpotsStations", "");
                setSetting("mapSpotsSpotters", "");
                saveFlag("mapSpotsOnly", false);
                if (mw.filterPopover) fillPlaceControls();
                fillSpotsPopover();
                if (mw.spotLens > 0) chooseQuickView(0);
                else refreshSpots();
            }
            if (mw.viewSetConfirmed) {  // Needs confirmation's filter gone: All QSOs
                mw.viewSetConfirmed = false;
                setSetting("mapQuickView", "0");
            }
            for (const char *key : {"mapFilterContinents", "mapFilterDxcc", "mapFilterCq", "mapFilterItu", "mapFilterStates", "mapFilterCounties",
                                    "mapFilterRegions", "mapFilterPota", "mapFilterWithinKm", "mapFilterRecords"})
                setSetting(key, "");
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
        mw.clearFilters.identifier = @"map.filter.clear";
        // The list under the map: the QSOs of what you click, or the contacts, parks or spots in view.
        mw.listPanel = [[NSView alloc] initWithFrame:NSZeroRect];
        mw.listPanel.identifier = @"map.list";
        mw.listKind = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"Selected"), T(@"Contacts"), T(@"Parks"), T(@"Spots"), T(@"Recent"), T(@"Issues"), T(@"DXCC") ]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:nil
                                                               action:nil];
        mw.listKind.selectedSegment = number("mapListKind", 0, kListKinds - 1);
        mw.listKind.toolTip = T(@"What the list shows: the QSOs of what you clicked on the map; the contacts (QSOs with a grid or a place), the POTA "
                                @"parks or the spots in view; the log's QSOs, the newest first; Check Log's problems in them; or the DXCC "
                                @"entities worked, by band and mode");
        mw.listKind.identifier = @"map.list.kind";
        ADIFOnAction(mw.listKind, ^{
            mw.markedDxcc = 0;
            mw.listBackKind = -1;
            setSetting("mapListKind", std::to_string(mw.listKind.selectedSegment));
            fillViewList();
        });
        mw.listTitle = ADIFLabel(@"Parks in View");
        mw.listTitle.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
        mw.listTitle.lineBreakMode = NSLineBreakByTruncatingTail;
        mw.listTitle.identifier = @"map.list.title";
        mw.listTitle.hidden = YES;  // the tabs say what they list, and how many
        [mw.listTitle setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        mw.listUnits = [NSSegmentedControl segmentedControlWithLabels:@[ @"mi", @"km" ] trackingMode:NSSegmentSwitchTrackingSelectOne target:nil
                                                               action:nil];
        mw.listUnits.controlSize = NSControlSizeSmall;
        mw.listUnits.selectedSegment = setting("mapListUnits") == "mi" ? 0 : 1;
        mw.listUnits.toolTip = T(@"Distances in miles or kilometres");
        mw.listUnits.identifier = @"map.list.units";
        ADIFOnAction(mw.listUnits, ^{
            setSetting("mapListUnits", mw.listUnits.selectedSegment == 0 ? "mi" : "km");
            mw.view.scaleInMiles = mw.listUnits.selectedSegment == 0;  // the map's distance scale too
            mw.view.needsDisplay = YES;
            fillViewList();
        });
        mw.listFrom = ADIFPopup(@[ @"Your station", @"Map centre", @"Grid square:" ]);
        mw.listFrom.controlSize = NSControlSizeSmall;
        mw.listFrom.font = theme::small();
        mw.listFrom.autoenablesItems = NO;
        [mw.listFrom selectItemAtIndex:number("mapListFrom", 0, 2)];
        mw.listFrom.toolTip = T(@"Where the distances and bearings are from, and so what comes first: your station's grid (Settings, Your "
                                @"Station), the middle of the map, or a grid square you type");
        mw.listFrom.identifier = @"map.list.from";
        mw.listGrid = [NSTextField textFieldWithString:ADIFString(setting("mapListGrid"))];
        mw.listGrid.placeholderString = @"EN50";
        mw.listGrid.toolTip = T(@"A grid square of 4, 6 or 8 characters");
        mw.listGrid.identifier = @"map.list.grid";
        ((NSTextFieldCell *)mw.listGrid.cell).sendsActionOnEndEditing = YES;
        [mw.listGrid.widthAnchor constraintEqualToConstant:76].active = YES;
        ADIFOnAction(mw.listFrom, ^{
            setSetting("mapListFrom", std::to_string(mw.listFrom.indexOfSelectedItem));
            fillViewList();
            if (mw.listFrom.indexOfSelectedItem == 2 && !mw.listGrid.stringValue.length) [mw.window makeFirstResponder:mw.listGrid];
        });
        ADIFOnAction(mw.listGrid, ^{
            mw.listGrid.stringValue = [mw.listGrid.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            setSetting("mapListGrid", ADIFStd(mw.listGrid.stringValue));
            fillViewList();
        });
        mw.listRows = [[ADIFViewList alloc] init];
        mw.listRows.onChoose = ^(const ADIFViewRow &r) {
            if (r.hit.kind == ADIFMapHit::None) return;  // a QSO chosen: double-click goes to it
            mw.choosingFromList = true;
            [mw.view selectHit:r.hit];
            mw.choosingFromList = false;
        };
        mw.listRows.text = ^NSString *(const ADIFViewRow &r, const std::string &column) {
            int kind = (int)mw.listKind.selectedSegment;
            std::string text = cellText(kind, r, column);
            if (column == "country" || column == "entity") text = flagged(cellDxcc(kind, r), text);  // shown, not sorted or searched by
            return ADIFString(text);
        };
        mw.listRows.onSort = ^{
            NSSortDescriptor *d = mw.listTable.sortDescriptors.firstObject;
            if (!d) return;
            int kind = (int)mw.listKind.selectedSegment;
            setSetting(listKey("mapListSort", kind).c_str(), std::string(d.ascending ? "" : "-") + ADIFStd(d.key));
            mw.listPage[kind] = 0;
            fillViewList();
        };
        mw.listRows.onColumnsChanged = ^{ saveListColumns(); };
        mw.listRows.onOpen = ^(const ADIFViewRow &r) { openRow(r); };
        mw.listTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
        mw.listTable.columnAutoresizingStyle = NSTableViewNoColumnAutoresizing;  // each column as wide as it was left; scroll for more
        mw.listTable.style = NSTableViewStylePlain;
        mw.listTable.allowsColumnReordering = YES;
        mw.listTable.headerView.menu = [[NSMenu alloc] init];  // right-click a title: which columns show
        mw.listTable.headerView.menu.delegate = mw.listRows;
        mw.listTable.intercellSpacing = NSMakeSize(4, 2);
        mw.listTable.dataSource = mw.listRows;
        mw.listTable.delegate = mw.listRows;
        mw.listTable.target = mw.listRows;
        mw.listTable.doubleAction = @selector(opened:);
        mw.listTable.usesAlternatingRowBackgroundColors = YES;
        mw.listTable.allowsEmptySelection = YES;
        mw.listTable.identifier = @"map.list.table";
        mw.listTable.accessibilityLabel = T(@"List");
        NSScrollView *listScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
        listScroll.documentView = mw.listTable;
        listScroll.hasVerticalScroller = YES;
        listScroll.hasHorizontalScroller = YES;
        listScroll.autohidesScrollers = YES;
        listScroll.borderType = NSBezelBorder;
        mw.listHint = [NSTextField labelWithString:@""];  // one line in the list's footer; all of it as its tooltip
        mw.listHint.font = theme::small();
        mw.listHint.textColor = theme::faint();
        mw.listHint.lineBreakMode = NSLineBreakByTruncatingTail;
        [mw.listHint setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        mw.listHint.identifier = @"map.list.hint";
        mw.view = [[ADIFMapView alloc] initWithFrame:NSZeroRect];
        mw.view.onHover = ^(const ADIFMapHit &h) {  // what's under the pointer, in the footer; else how to use the map
            std::string d = describe(h);
            showHover(d.empty() ? idleStatus() : d);
        };
        mw.view.onSelect = ^(const ADIFMapHit &h) { selected(h); };
        ((ADIFMapWindow *)mw.window).shortcut = ^BOOL(NSEvent *e) { return mapShortcut(e); };
        mw.view.onStep = ^(int by) { stepList(by); };
        mw.view.onReturn = ^{  // a spot: New QSO; one QSO: its record
            ADIFMapHit h = mw.view.selectedHit;
            if (h.kind == ADIFMapHit::Spot) useSelectedSpot();
            else if (mw.listed.size() == 1) goToQso(mw.listed[0]);
        };
        [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
                                                                    object:nil
                                                                     queue:NSOperationQueue.mainQueue
                                                                usingBlock:^(NSNotification *) {  // Increase contrast: the faint text again
                                                                    labelsFollow();
                                                                    refresh();
                                                                }];
        // A legend entry clicked: another program's references (as Other programs' menu), or a kind
        // or band of spots, off or on.
        mw.view.onLegendToggle = ^(const std::string &id) {
            if (id.rfind("program.", 0) == 0) {
                std::set<std::string> h = hiddenPrograms();
                if (!h.erase(id.substr(8))) h.insert(id.substr(8));
                saveHidden(h);
                applyStyle();
                fillPrograms();
                return;
            }
            std::vector<std::string> off = splitSetting("mapLegendHidden", ',');
            auto at = std::find(off.begin(), off.end(), id);
            if (at != off.end()) off.erase(at);
            else off.push_back(id);
            std::string v;
            for (const std::string &o : off) v += (v.empty() ? "" : ",") + o;
            setSetting("mapLegendHidden", v);
            applyStyle();
            refreshSpots();
        };
        mw.view.onLegendPlaced = ^(int position) {
            setSetting("mapLegend", std::to_string(position));
            applyStyle();
            fillStyle();
        };
        mw.view.onViewChanged = ^{
            updateZoomLabel();
            queueViewList();
        };
        mw.status = [NSTextField wrappingLabelWithString:@""];
        mw.status.identifier = @"map.status";
        mw.status.maximumNumberOfLines = 16;
        mw.status.font = theme::small();
        mw.useSpot = smallButton(@"New QSO", @"Fill New QSO with the spot chosen on the map: its call, frequency, band, mode and reference",
                                 ^{ useSelectedSpot(); });
        mw.useSpot.image = [NSImage imageWithSystemSymbolName:@"plus.circle" accessibilityDescription:nil];
        mw.useSpot.imagePosition = NSImageLeading;
        mw.useSpot.bezelColor = NSColor.systemGreenColor;
        mw.useSpot.keyEquivalent = @"";
        mw.useSpot.identifier = @"map.spots.use";
        mw.useSpot.toolTip = [mw.useSpot.toolTip stringByAppendingString:@"  (\u2318\u21A9)"];
        mw.useSpot.hidden = YES;
        // The list's footer: the page (with the previous and next), how many a page, the columns.
        mw.listPrev = smallButton(@"", @"The previous page", ^{
            int kind = (int)mw.listKind.selectedSegment;
            if (mw.listPage[kind] > 0) --mw.listPage[kind];
            fillViewList();
        });
        mw.listPrev.image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:T(@"Previous Page")];
        mw.listPrev.imagePosition = NSImageOnly;
        mw.listPrev.identifier = @"map.list.prev";
        mw.listNext = smallButton(@"", @"The next page", ^{
            ++mw.listPage[mw.listKind.selectedSegment];
            fillViewList();
        });
        mw.listNext.image = [NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:T(@"Next Page")];
        mw.listNext.imagePosition = NSImageOnly;
        mw.listNext.identifier = @"map.list.next";
        mw.listPageLabel = ADIFLabel(@"");
        mw.listPageLabel.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
        mw.listPageLabel.identifier = @"map.list.page";
        mw.listPageSize = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        for (int n : {25, 50, 100, 250, 500}) [mw.listPageSize.menu addItemWithTitle:TF(@"{n} a page", @{@"n" : @(n)}) action:nil keyEquivalent:@""].tag = n;
        if (![mw.listPageSize selectItemWithTag:std::atoi(setting("mapListPageSize").c_str())]) [mw.listPageSize selectItemWithTag:50];
        mw.listPageSize.controlSize = NSControlSizeSmall;
        mw.listPageSize.toolTip = T(@"How many rows a page shows");
        mw.listPageSize.identifier = @"map.list.pagesize";
        ADIFOnAction(mw.listPageSize, ^{
            setSetting("mapListPageSize", std::to_string(mw.listPageSize.selectedTag));
            for (size_t &page : mw.listPage) page = 0;
            fillViewList();
        });
        mw.listColumnsMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
        [mw.listColumnsMenu addItemWithTitle:T(@"Columns")];
        mw.listColumnsMenu.controlSize = NSControlSizeSmall;
        mw.listColumnsMenu.toolTip = T(@"Which columns show (also: right-click a column's title); drag a title to move its column, its edge to size it");
        mw.listColumnsMenu.identifier = @"map.list.columns";
        mw.listColumnsMenu.menu.delegate = mw.listRows;
        {
            // Both menus fill themselves as they open: the Columns button's under its own title.
            NSMenu *columnsMenu = mw.listColumnsMenu.menu;
            mw.listRowMenu = [[NSMenu alloc] init];
            mw.listRowMenu.delegate = mw.listRows;
            mw.listTable.menu = mw.listRowMenu;
            mw.listRows.fillMenu = ^(NSMenu *menu) {
                if (menu == mw.listRowMenu) fillRowMenu(menu);
                else if (menu == mw.bellMenu) fillBellMenu(menu);
                else if (menu == mw.homeMenu) fillHomeMenu(menu);
                else if (menu == mw.findMenu) fillFindMenu(menu);
                else if (menu == mw.viewsMenu) fillViewsMenu(menu);
                else if (menu == mw.operatingStyleMenu.menu) fillOperatingStyleBar();
                else if ([menu.title hasPrefix:@"layer:"]) fillLayerMenu(menu);
                else fillColumnsMenu(menu, menu == columnsMenu);
            };
            mw.homeMenu.delegate = mw.listRows;
            for (NSMenu *m in mw.layerMenus) m.delegate = mw.listRows;
        }
        mw.listSearch = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        mw.listSearch.placeholderString = T(@"Search: a call, reference, name...");
        mw.listSearch.toolTip = T(@"Keep the rows with this in any column shown (or in the call, reference, name, park, country or grid)");
        mw.listSearch.identifier = @"map.list.search";
        mw.listSearch.controlSize = NSControlSizeSmall;
        mw.listSearch.font = theme::small();
        [mw.listSearch setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        ADIFOnAction(mw.listSearch, ^{
            mw.listPage[mw.listKind.selectedSegment] = 0;
            fillViewList();
        });
        mw.listWithin = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [mw.listWithin addItemWithTitle:T(@"Any distance")];
        for (int n : {10, 25, 50, 100, 250, 500, 1000}) [mw.listWithin.menu addItemWithTitle:@"" action:nil keyEquivalent:@""].tag = n;
        if (![mw.listWithin selectItemWithTag:std::atoi(setting("mapListWithin").c_str())]) [mw.listWithin selectItemAtIndex:0];
        mw.listWithin.controlSize = NSControlSizeSmall;
        mw.listWithin.font = theme::small();
        mw.listWithin.toolTip = T(@"Keep the rows within this distance of where the list measures from (Nearest to)");
        mw.listWithin.identifier = @"map.list.within";
        for (NSMenuItem *item in mw.listWithin.itemArray)  // titled now; again by the list, as the units change
            if (item.tag > 0) item.title = TF(setting("mapListUnits") == "mi" ? @"Within {n} mi" : @"Within {n} km", @{@"n" : @(item.tag)});
        ADIFOnAction(mw.listWithin, ^{
            setSetting("mapListWithin", std::to_string(mw.listWithin.selectedTag));
            for (size_t &page : mw.listPage) page = 0;
            fillViewList();
        });
        // Across its top: what it lists and its title, then the search and the distance; under the
        // table: the pages, where it measures from, the hint, how many a page and the columns.
        NSStackView *listTop = [[NSStackView alloc] initWithFrame:NSZeroRect];
        listTop.spacing = 8;
        listTop.identifier = @"map.list.top";
        for (NSView *v in @[ mw.listKind, mw.listTitle ]) [listTop addView:v inGravity:NSStackViewGravityLeading];
        mw.listSortMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        mw.listSortMenu.controlSize = NSControlSizeSmall;
        mw.listSortMenu.font = theme::small();
        mw.listSortMenu.toolTip = T(@"How the list is sorted (click a column's title to sort by it)");
        mw.listSortMenu.identifier = @"map.list.sort";
        ADIFOnAction(mw.listSortMenu, ^{
            int kind = (int)mw.listKind.selectedSegment;
            NSInteger i = mw.listSortMenu.indexOfSelectedItem;
            const std::vector<SortChoice> &choices = sortChoices(kind);
            if (i < 0 || (size_t)i >= choices.size()) return;
            setSetting(listKey("mapListSort", kind).c_str(), std::string(choices[(size_t)i].ascending ? "" : "-") + choices[(size_t)i].id);
            mw.listRows.building = YES;  // the column titles show it too; not a click on one
            mw.listTable.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:ADIFString(choices[(size_t)i].id) ascending:choices[(size_t)i].ascending] ];
            mw.listRows.building = NO;
            mw.listPage[kind] = 0;
            fillViewList();
        });
        [mw.listSortMenu setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        for (NSView *v in @[ mw.listSortMenu, mw.listSearch ]) [listTop addView:v inGravity:NSStackViewGravityTrailing];
        mw.listTop = listTop;
        listTop.detachesHiddenViews = YES;
        mw.listBack = [NSButton buttonWithTitle:@"" target:nil action:nil];
        mw.listBack.bordered = NO;
        mw.listBack.font = theme::small();
        mw.listBack.contentTintColor = NSColor.linkColor;
        mw.listBack.toolTip = T(@"A click on the map showed its QSOs here; back to what the list showed");
        mw.listBack.identifier = @"map.list.back";
        mw.listBack.hidden = YES;
        ADIFOnAction(mw.listBack, ^{
            int kind = mw.listBackKind;
            mw.listBackKind = -1;
            if (kind > 0 && kind < kListKinds) showListKind(kind);
        });
        [listTop insertView:mw.listBack atIndex:1 inGravity:NSStackViewGravityLeading];
        mw.listKind.controlSize = NSControlSizeSmall;
        mw.listKind.font = theme::small();
        [mw.listKind setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSLayoutConstraint *searchWidth = [mw.listSearch.widthAnchor constraintEqualToConstant:220];
        searchWidth.priority = NSLayoutPriorityDefaultLow - 1;  // the tabs whole first
        searchWidth.active = YES;
        [mw.listSearch.widthAnchor constraintGreaterThanOrEqualToConstant:120].active = YES;
        [mw.listWithin setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSStackView *listFooter = [[NSStackView alloc] initWithFrame:NSZeroRect];
        listFooter.spacing = 6;
        listFooter.identifier = @"map.list.footer";
        NSTextField *nearestTo = ADIFLabel(@"Nearest to:");
        nearestTo.font = theme::small();
        for (NSView *v in @[ mw.listPrev, mw.listPageLabel, mw.listNext, nearestTo, mw.listFrom, mw.listGrid, mw.listUnits, mw.listWithin, mw.listHint ])
            [listFooter addView:v inGravity:NSStackViewGravityLeading];  // how far: beside where from and the units
        [listFooter setCustomSpacing:14 afterView:mw.listNext];
        // In a narrow window "Nearest to" gives way before the page size and the columns.
        [mw.listFrom setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        for (NSView *v in @[ mw.listPageSize, mw.listColumnsMenu ])
            [v setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [listFooter setCustomSpacing:14 afterView:mw.listUnits];
        for (NSView *v in @[ mw.listPageSize, mw.listColumnsMenu ]) [listFooter addView:v inGravity:NSStackViewGravityTrailing];
        mw.listFooter = listFooter;
        mw.nearestTo = nearestTo;
        listFooter.detachesHiddenViews = YES;
        for (NSView *v in @[ listTop, listScroll, listFooter ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [mw.listPanel addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [listTop.topAnchor constraintEqualToAnchor:mw.listPanel.topAnchor constant:8],
            [listTop.leadingAnchor constraintEqualToAnchor:mw.listPanel.leadingAnchor constant:10],
            [listTop.trailingAnchor constraintEqualToAnchor:mw.listPanel.trailingAnchor constant:-10],
            [listScroll.topAnchor constraintEqualToAnchor:listTop.bottomAnchor constant:6],
            [listScroll.leadingAnchor constraintEqualToAnchor:mw.listPanel.leadingAnchor constant:10],
            [listScroll.trailingAnchor constraintEqualToAnchor:mw.listPanel.trailingAnchor constant:-10],
            [listFooter.topAnchor constraintEqualToAnchor:listScroll.bottomAnchor constant:6],
            [listFooter.leadingAnchor constraintEqualToAnchor:mw.listPanel.leadingAnchor constant:10],
            [listFooter.trailingAnchor constraintEqualToAnchor:mw.listPanel.trailingAnchor constant:-10],
            [listFooter.bottomAnchor constraintEqualToAnchor:mw.listPanel.bottomAnchor constant:-6],
        ]];

        // ── The window: a header (History or Live, the log, Style Options and Export, the panes'
        // buttons); the sidebar (Quick Views, Spots, Layers, Map, Filters); the map over its list;
        // the panel of what was chosen; a footer for what is under the pointer ──
        auto line = [](NSArray<NSView *> *views) {
            NSStackView *r = [NSStackView stackViewWithViews:views];
            r.spacing = 8;
            return r;
        };
        auto rows = [](NSArray<NSView *> *views, CGFloat spacing) {  // one under another, at their own widths
            NSStackView *c = [NSStackView stackViewWithViews:views];
            c.orientation = NSUserInterfaceLayoutOrientationVertical;
            c.alignment = NSLayoutAttributeLeading;
            c.spacing = spacing;
            return c;
        };
        auto iconOnly = [](NSButton *b, NSString *symbol) {  // the title stays, for VoiceOver (and the tests)
            b.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
            if (b.image) b.imagePosition = NSImageOnly;
        };
        auto toolbarIcon = [&](NSButton *b, NSString *symbol) {
            iconOnly(b, symbol);
            b.controlSize = NSControlSizeRegular;
            b.bezelStyle = NSBezelStyleRounded;
            if (b.image)
                b.image = [b.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:16
                                                                                                                 weight:NSFontWeightMedium]];
            [b.widthAnchor constraintEqualToConstant:36].active = YES;
            [b.heightAnchor constraintEqualToConstant:30].active = YES;
        };
        // The workflows: History, the log; Live, the spots.
        mw.workflow = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"History"), T(@"Live"), T(@"DX Chase"), T(@"POTA") ]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:nil
                                                               action:nil];
        [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"clock.arrow.circlepath" accessibilityDescription:nil] forSegment:0];
        [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"antenna.radiowaves.left.and.right" accessibilityDescription:nil] forSegment:1];
        [mw.workflow setToolTip:T(@"History: your log on the map, and what it reached on each layer (squares, countries, states, zones, parks), "
                                  @"to look back and plan")
                     forSegment:0];
        [mw.workflow setToolTip:T(@"Live: the stations spotted now, and which of them your log needs (a new DXCC, band, mode or park)")
                     forSegment:1];
        [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"scope" accessibilityDescription:nil] forSegment:2];
        [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"leaf" accessibilityDescription:nil] forSegment:3];
        [mw.workflow setToolTip:T(@"DX Chase: Live for the DXCC entities and bands you need: their spots first (Needed on its band), plain DX "
                                  @"spots, none from your own country, the grey line. It keeps its own settings")
                     forSegment:2];
        [mw.workflow setToolTip:T(@"POTA: Live for the parks: the POTA activators spotted, every park with those you worked, no DXCC shading. "
                                  @"It keeps its own settings")
                     forSegment:3];
        mw.workflow.selectedSegment = workflow();
        mw.workflow.identifier = @"map.workflow";
        ADIFOnAction(mw.workflow, ^{ switchWorkflow((int)mw.workflow.selectedSegment); });
        // The operating style: what the Map shows for a way of operating, a segment each, like the
        // workflows'; the chosen one clicked again is no style. Its menu beside: Reset, Restore, What Changed.
        mw.operatingStyleBar = [NSSegmentedControl segmentedControlWithLabels:@[ @"", @"", @"", @"" ]
                                                                 trackingMode:NSSegmentSwitchTrackingSelectAny
                                                                       target:nil
                                                                       action:nil];
        {
            static NSString *const kStyleSymbols[styles::kStyleCount] = {@"person.2", @"binoculars", @"trophy", @"backpack"};
            for (int i = 0; i < styles::kStyleCount; ++i)
                [mw.operatingStyleBar setImage:[NSImage imageWithSystemSymbolName:kStyleSymbols[i] accessibilityDescription:nil] forSegment:i];
        }
        mw.operatingStyleBar.identifier = @"map.operatingStyle";
        mw.operatingStyleBar.accessibilityLabel = T(@"Operating style");
        ADIFOnAction(mw.operatingStyleBar, ^{
            // The segment whose state now differs from the style chosen is the one clicked: on, that style; off, none.
            std::optional<styles::OperatingStyle> now = operatingStyle();
            for (int i = 0; i < styles::kStyleCount; ++i) {
                bool on = [mw.operatingStyleBar isSelectedForSegment:i], was = now == (styles::OperatingStyle)i;
                if (on == was) continue;
                chooseOperatingStyle(on ? std::optional<styles::OperatingStyle>((styles::OperatingStyle)i) : std::nullopt);
                break;
            }
            fillOperatingStyleBar();
        });
        mw.operatingStyleMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
        mw.operatingStyleMenu.bordered = NO;
        mw.operatingStyleMenu.identifier = @"map.operatingStyle.menu";
        mw.operatingStyleMenu.accessibilityLabel = T(@"Operating style options");
        mw.operatingStyleMenu.toolTip = T(@"No Style; Reset, Save and Info for the style chosen");
        mw.operatingStyleMenu.menu.delegate = mw.listRows;
        fillOperatingStyleBar();
        mw.summaryLabel = [NSTextField labelWithString:@""];
        mw.summaryLabel.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
        mw.summaryLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [mw.summaryLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        mw.summaryLabel.identifier = @"map.summary";
        // The panes' buttons: the sidebar, the list, the selected panel.
        NSString *const paneTitles[3] = {N(@"Sidebar"), N(@"List"), N(@"Selected")};
        NSString *const paneSymbols[3] = {@"sidebar.left", @"rectangle.bottomthird.inset.fill", @"sidebar.right"};
        NSString *const paneIds[3] = {@"map.sidebar.toggle", @"map.list.toggle", @"map.selected.toggle"};
        NSString *const paneTips[3] = {
            N(@"Show or hide the sidebar: the Quick Views, the spots, the layers, the map's colours and the filters"),
            N(@"Show or hide the list under the map: the QSOs of what you click, or the contacts, POTA parks or spots in view, with their "
              @"distance and bearing from your station, the map's centre or a grid square"),
            N(@"Show or hide the panel of what you chose on the map (its QSOs, what it means for your log, New QSO), and the situation")};
        for (int i = 0; i < 3; ++i) {
            NSButton *b = [NSButton buttonWithTitle:T(paneTitles[i]) target:nil action:nil];
            [b setButtonType:NSButtonTypePushOnPushOff];
            toolbarIcon(b, paneSymbols[i]);
            b.toolTip = T(paneTips[i]);
            b.identifier = paneIds[i];
            int pane = i;
            ADIFOnAction(b, ^{ showPane(pane, mw.paneToggle[pane].state == NSControlStateValueOn); });
            mw.paneToggle[i] = b;
        }
        toolbarIcon(styleButton, @"paintpalette");
        toolbarIcon(save, @"square.and.arrow.up");
        NSStackView *header = [[NSStackView alloc] initWithFrame:NSZeroRect];
        header.spacing = 12;
        header.edgeInsets = NSEdgeInsetsMake(8, 12, 8, 12);
        header.identifier = @"map.header";
        [header addView:mw.summaryLabel inGravity:NSStackViewGravityLeading];
        // The panels, beside the panes in the toolbar: on (blue) while each shows, as a window or a frame of
        // the Operating Console; a click opens or closes it.
        mw.panelButtons = [NSMutableArray array];
        for (const panels::Spec *p : toolbarPanels()) {
            std::string id = p->id;
            __block NSButton *me = nil;
            NSButton *b = smallButton(p->title, p->tip, ^{
                bool want = me.state == NSControlStateValueOn;  // what the click asks for: on shows it, off closes it
                if (want != panels::shown(id)) panels::setShown(id, want);
                syncPanelButtons();
            });
            me = b;
            [b setButtonType:NSButtonTypePushOnPushOff];
            toolbarIcon(b, p->symbol);
            b.identifier = p->identifier;
            [mw.panelButtons addObject:b];
        }
        // Any window closed, shown or hidden, or made key: one of them, perhaps (a window hidden doesn't close).
        for (NSNotificationName name in @[ ADIFPanelShownNotification, NSWindowWillCloseNotification, NSWindowDidChangeOcclusionStateNotification,
                                           NSWindowDidBecomeKeyNotification ])
            [[NSNotificationCenter defaultCenter] addObserverForName:name
                                                              object:nil
                                                               queue:nil
                                                          usingBlock:^(NSNotification *) { dispatch_async(dispatch_get_main_queue(), ^{ syncPanelButtons(); }); }];
        NSButton *settings = smallButton(@"Settings", @"ADIF Lint's Settings: your station, the spot sources, park and map data", ^{ openSettings(-1); });
        toolbarIcon(settings, @"gearshape");
        settings.identifier = @"map.settings";
        NSButton *help = smallButton(@"Help", @"The user guide's Map section, in your browser", ^{
            ADIFOpenURL(@"https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/main/docs/USER_GUIDE.md#interactive-map");
        });
        toolbarIcon(help, @"questionmark.circle");
        help.identifier = @"map.help";
        // The bell: the stations on your watch list spotted now, in a menu.
        mw.bell = [NSButton buttonWithTitle:@"" target:nil action:nil];
        mw.bell.controlSize = NSControlSizeRegular;
        mw.bell.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
        mw.bell.bezelStyle = NSBezelStyleRounded;
        mw.bell.identifier = @"map.bell";
        mw.bell.accessibilityLabel = T(@"Watch list alerts");
        mw.bellMenu = [[NSMenu alloc] init];
        mw.bellMenu.delegate = mw.listRows;
        mw.bell.menu = mw.bellMenu;  // right-click too
        ADIFOnAction(mw.bell, ^{ [mw.bellMenu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(mw.bell.bounds) + 4) inView:mw.bell]; });
        fillBell();
        mw.synced = [NSButton buttonWithTitle:@"" target:nil action:nil];
        mw.synced.bordered = NO;
        mw.synced.font = theme::small();
        mw.synced.contentTintColor = theme::faint();
        mw.synced.image = [NSImage imageWithSystemSymbolName:@"arrow.triangle.2.circlepath" accessibilityDescription:nil];
        mw.synced.imagePosition = NSImageLeading;
        mw.synced.identifier = @"map.synced";
        ADIFOnAction(mw.synced, ^{ uploads::cmdQslSync(); });
        [mw.synced setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        mw.findField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        mw.findField.placeholderString = T(@"Find a call, grid, DXCC entity or park");
        mw.findField.toolTip = T(@"Find on the map: a call (your QSOs with it, or its spot), a grid square, a DXCC entity you worked, a POTA park "
                                 @"(by reference or name). Return chooses it; more than one, a menu of them");
        mw.findField.identifier = @"map.find";
        mw.findField.toolTip = [mw.findField.toolTip stringByAppendingString:@"  (\u2318F)"];
        mw.findField.sendsWholeSearchString = YES;
        mw.findField.controlSize = NSControlSizeSmall;
        NSLayoutConstraint *findWidth = [mw.findField.widthAnchor constraintEqualToConstant:230];
        findWidth.priority = NSLayoutPriorityDefaultLow;
        findWidth.active = YES;
        [mw.findField.widthAnchor constraintGreaterThanOrEqualToConstant:140].active = YES;
        mw.findMenu = [[NSMenu alloc] init];
        mw.findMenu.delegate = mw.listRows;
        mw.findField.menu = mw.findMenu;  // right-click: the results too
        ADIFOnAction(mw.findField, ^{ findTyped(); });
        // Space weather: the indices from NOAA SWPC, once turned on in its popover.
        mw.solarTile = [NSButton buttonWithTitle:@"" target:nil action:nil];
        mw.solarTile.bordered = NO;
        mw.solarTile.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightMedium);
        mw.solarTile.image = [NSImage imageWithSystemSymbolName:@"sun.max" accessibilityDescription:nil];
        mw.solarTile.imagePosition = NSImageLeading;
        mw.solarTile.identifier = @"map.solar";
        mw.solarTile.accessibilityLabel = T(@"Space weather");
        ADIFOnAction(mw.solarTile, ^{ showSolarPopover(); });
        [mw.solarTile setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        fillSolarTile();
        for (NSView *v in @[ mw.solarTile, mw.synced, mw.findField, mw.bell, styleButton, save, settings, help ])
            [header addView:v inGravity:NSStackViewGravityTrailing];
        [header setVisibilityPriority:NSStackViewVisibilityPriorityDetachOnlyIfNecessary forView:mw.synced];  // the first to go when narrow
        [header setVisibilityPriority:NSStackViewVisibilityPriorityDetachOnlyIfNecessary - 1 forView:mw.solarTile];
        [header setCustomSpacing:14 afterView:mw.solarTile];
        fillSynced();
        [header setCustomSpacing:14 afterView:mw.findField];
        [header setCustomSpacing:20 afterView:mw.bell];
        [header setCustomSpacing:6 afterView:styleButton];
        [header setCustomSpacing:20 afterView:save];
        [header setCustomSpacing:6 afterView:settings];

        // The toolbar under the header: History or Live; what the map shows now (the QSOs and their
        // dates, or the stations spotted); the filters, the ones it can't show as tags; Clear.
        // What the map shows (in the status bar, under the map): History's QSOs and their dates; Live's
        // stations, a dot of the feeds' health, and a click for Sources and Filters.
        mw.scopeLabel = [NSTextField labelWithString:@""];
        mw.scopeLabel.font = theme::small(NSFontWeightMedium);
        mw.scopeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        mw.scopeLabel.identifier = @"map.scope";
        ADIFOnClick(mw.scopeLabel, ^{
            if (live()) showSpotsPopover();
        });
        mw.continentPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        mw.continentPopup.toolTip = T(@"Keep the QSOs and spots on one continent (More Filters can choose several)");
        mw.continentPopup.identifier = @"map.filter.continent";
        ADIFOnAction(mw.continentPopup, ^{
            NSString *code = mw.continentPopup.selectedItem.representedObject;
            if (mw.continentPopup.indexOfSelectedItem == 0) setSetting("mapFilterContinents", "");
            else if (code) setSetting("mapFilterContinents", ADIFStd(code));
            else return;  // "2 continents": as More Filters left them
            if (mw.filterPopover) fillPlaceControls();
            refresh();
        });
        mw.chips = [[NSStackView alloc] initWithFrame:NSZeroRect];
        mw.chips.spacing = 4;
        mw.chips.identifier = @"map.chips";
        for (NSControl *c in @[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.dxccBar, mw.potaBar, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup, mw.moreFilters,
                                mw.clearFilters ]) {
            c.controlSize = NSControlSizeSmall;
            c.font = theme::small();
        }
        auto cluster = [](NSArray<NSView *> *views) {
            NSStackView *c = [NSStackView stackViewWithViews:views];
            c.spacing = 6;
            c.detachesHiddenViews = YES;
            return c;
        };
        workflowBars(workflow());
        ADIFWrapRow *toolbar = [[ADIFWrapRow alloc] initWithFrame:NSZeroRect];  // wraps in a narrow window
        toolbar.spacing = toolbar.lineSpacing = 15;
        toolbar.rules = YES;
        toolbar.identifier = @"map.toolbar";
        // Its own actions, at its end: the view kept as a Quick View, the map copied, the map alone.
        NSButton *keepView = smallButton(@"Save View...", @"Keep the layers, colours and filters as they are now as a Quick View of your own, in "
                                                          @"this workflow (right-click one of yours to remove it)",
                                         ^{});
        __weak NSButton *weakKeep = keepView;
        ADIFOnAction(keepView, ^{ showSaveView(weakKeep); });
        toolbarIcon(keepView, @"bookmark");
        keepView.identifier = @"map.toolbar.saveview";
        NSButton *copyButton = smallButton(@"Copy Map", @"Copy the map as it is shown now, with its legend, to paste into a message or document "
                                                        @"(Export PNG... saves it)",
                                           ^{ copyMap(); });
        toolbarIcon(copyButton, @"doc.on.doc");
        copyButton.identifier = @"map.toolbar.copy";
        mw.focusButton = smallButton(@"Focus Map", @"The map alone: hide the sidebar, the list and the selected panel (again to bring them back)",
                                     ^{ focusMap(); });
        [mw.focusButton setButtonType:NSButtonTypePushOnPushOff];
        toolbarIcon(mw.focusButton, @"arrow.up.left.and.arrow.down.right");
        mw.focusButton.identifier = @"map.toolbar.focus";
        // New QSO, the Log Table and the panes: a group of their own at the right of the styles and workflows.
        // Apple's order (HIG Toolbars): the sidebar button at the leading edge, beside the sidebar; the
        // panels; the list and the selected panel (the inspector) at the trailing edge, beside it.
        NSStackView *windowsAndPanes = cluster([mw.panelButtons arrayByAddingObjectsFromArray:@[ mw.paneToggle[1], mw.paneToggle[2] ]]);
        windowsAndPanes.identifier = @"map.toolbar.panes";
        [windowsAndPanes setCustomSpacing:14 afterView:mw.panelButtons.lastObject];  // the panels, then the Map's own panes
        toolbar.pinnedRight = windowsAndPanes;
        syncPanelButtons();
        NSStackView *leading = cluster(@[ mw.paneToggle[0], mw.operatingStyleBar, mw.operatingStyleMenu ]);
        [leading setCustomSpacing:12 afterView:mw.paneToggle[0]];
        leading.identifier = @"map.toolbar.leading";
        for (NSView *v in @[ leading, mw.workflow, windowsAndPanes, cluster(@[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.dxccBar, mw.potaBar, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup, mw.moreFilters ]),
                             cluster(@[ mw.chips, mw.clearFilters ]), cluster(@[ keepView, copyButton, mw.focusButton ]) ])
            [toolbar addSubview:v];

        // The sidebar: sections, each a card whose header opens and closes it (remembered).
        mw.sections = [NSMutableDictionary dictionary];
        mw.sectionCards = [NSMutableDictionary dictionary];
        std::set<std::string> closedSections, openedSections;
        for (const std::string &n : splitSetting("mapSectionsClosed", ',')) closedSections.insert(n);
        for (const std::string &n : splitSetting("mapSectionsOpen", ',')) openedSections.insert(n);
        auto section = [&](NSString *name, NSString *title, NSString *symbol, NSView *body) -> NSView * {
            ADIFAccordion *card = [[ADIFAccordion alloc] initWithIdentifier:[@"map.group." stringByAppendingString:name] title:title symbol:symbol body:body level:0];
            card.header.identifier = [@"map.section." stringByAppendingString:name];
            mw.sections[name] = body, mw.sectionCards[name] = card;
            card.open = closedAtFirst(name) ? openedSections.count(ADIFStd(name)) > 0 : !closedSections.count(ADIFStd(name));
            card.onToggle = ^(BOOL open) { setSectionOpen(name, open); };
            return card;
        };
        auto fullWidth = [](NSStackView *stack, NSArray<NSView *> *views) {  // these as wide as the stack
            for (NSView *v in views) [v.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
        };
        // Quick Views: History's layers, Live's kinds of spots, with their counts.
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
        NSButton *saveView = smallButton(@"Save View...", @"Keep the layers, colours and filters as they are now as a Quick View of your own, in "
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
        NSStackView *viewsBody = rows(@[ quickScroll, saveView ], 4);
        [quickScroll.widthAnchor constraintEqualToAnchor:viewsBody.widthAnchor].active = YES;
        // Spots (Live's): the layer's boxes, their sources and filters, one station's spots.
        NSStackView *spotsLine = line(@[ mw.spotsButton, mw.refreshSpotsButton ]);
        [spotsLine setCustomSpacing:4 afterView:mw.spotsButton];
        // Map: palette, quick views, colours and projection.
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
        mw.paletteBar.selectedSegment = number("mapPalette", 0, 4);
        mw.paletteBar.enabled = !ADIFNightMode();  // Night Mode sets it
        ADIFOnAction(mw.paletteBar, ^{
            setSetting("mapPalette", std::to_string(mw.paletteBar.selectedSegment));
            applyStyle();
            fillStyle();
        });
        NSStackView *paletteRow = rows(@[ ADIFLabel(@"Map palette"), mw.paletteBar ], 4);
        NSStackView *mapRows = rows(@[ mw.mapPreset, paletteRow, mw.colorBy, mw.projection, mw.region ], 6);
        fullWidth(mapRows, @[ mw.mapPreset, paletteRow, mw.colorBy, mw.projection, mw.region ]);
        // The sun: the grey line and day and night (Style Options says how, and when).
        auto sunBox = [](NSString *title, const char *setting, NSString *tip) {
            NSButton *b = ADIFCheckbox(title, flag(setting, false));
            b.toolTip = T(tip);
            std::string which = setting;
            __weak NSButton *weak = b;
            ADIFOnAction(b, ^{
                saveFlag(which.c_str(), weak.state == NSControlStateValueOn);
                applyStyle();
                fillStyle();
            });
            return b;
        };
        mw.greyLineBox = sunBox(@"Grey line", "mapGreyLine", N(@"The band of dawn and dusk round the Earth, where low-band paths open (Map Appearance: when)"));
        mw.greyLineBox.identifier = @"map.greyline";
        mw.dayNightBox = sunBox(@"Day and night", "mapDayNight", N(@"Night shaded on the map (Map Appearance: now or at the QSO chosen)"));
        mw.dayNightBox.identifier = @"map.daynight";
        auto layerBox = [](NSString *title, const char *setting, NSString *tip, NSString *ident) {
            NSButton *b = ADIFCheckbox(title, flag(setting, false));
            b.toolTip = T(tip);
            b.identifier = ident;
            std::string which = setting;
            __weak NSButton *weak = b;
            ADIFOnAction(b, ^{
                saveFlag(which.c_str(), weak.state == NSControlStateValueOn);
                applyStyle();
            });
            return b;
        };
        mw.auroraBox = layerBox(N(@"Aurora"), "mapAurora",
                                N(@"The aurora now, from NOAA SWPC's OVATION forecast (30 to 90 minutes ahead; fetched every 15 minutes while it shows): "
                                  @"green where there is a chance of seeing it overhead, red where it is likely"),
                                @"map.aurora");
        mw.beaconsBox = layerBox(N(@"NCDXF beacons"), "mapBeacons",
                                 N(@"The 18 NCDXF/IARU beacons, taking turns on 14.100, 18.110, 21.150, 24.930 and 28.200 MHz: the ones sending now are "
                                   @"ringed in their band's colour (only the band filter's band, when it is one of them)"),
                                 @"map.beacons");
        mw.heatBox = layerBox(N(@"Heat map"), "mapSpotHeat",
                              N(@"The spots shown as a heat map: warmer where more stations are spotted now (the band, mode and Quick View apply)"),
                              @"map.spotheat");
        // Base map: the land's terrain (shaded relief), subtle or strong.
        int terrain = number("mapTerrain", 0, 2);
        mw.terrainBox = ADIFCheckbox(@"Terrain", terrain > 0);
        mw.terrainBox.identifier = @"map.terrain";
        mw.terrainBox.toolTip = T(@"Mountains and valleys shaded on the land (Natural Earth's shaded relief), fading out as you zoom in past its detail");
        mw.terrainStrength = ADIFPopup(@[ @"Subtle##terrain", @"Strong##terrain" ]);
        mw.terrainStrength.identifier = @"map.terrain.strength";
        mw.terrainStrength.controlSize = NSControlSizeSmall;
        mw.terrainStrength.font = theme::small();
        mw.terrainStrength.toolTip = T(@"How strongly the terrain is shaded");
        mw.terrainStrength.accessibilityLabel = T(@"Terrain strength");
        [mw.terrainStrength selectItemAtIndex:std::clamp(number("mapTerrainStrength", terrain ? terrain - 1 : 0, 1), 0, 1)];
        mw.terrainStrength.enabled = terrain > 0;
        auto terrainChanged = ^{
            bool on = mw.terrainBox.state == NSControlStateValueOn;
            setSetting("mapTerrainStrength", std::to_string(mw.terrainStrength.indexOfSelectedItem));
            setSetting("mapTerrain", std::to_string(on ? mw.terrainStrength.indexOfSelectedItem + 1 : 0));
            mw.terrainStrength.enabled = on;
            applyStyle();
        };
        ADIFOnAction(mw.terrainBox, terrainChanged);
        ADIFOnAction(mw.terrainStrength, terrainChanged);
        NSStackView *terrainLine = line(@[ mw.terrainBox, mw.terrainStrength ]);
        auto stackBody = [&](NSArray<NSView *> *views) {
            NSStackView *body = rows(views, 6);
            for (NSView *v in views) [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
            return body;
        };
        [layerCards addObject:subCard(@"contacts", N(@"Contacts"), @"person.2", stackBody(@[ mw.contacts, mw.lines, mw.mine ]))];
        [layerCards addObject:subCard(@"sun", N(@"Sun and propagation"), @"sun.max",
                                      stackBody(@[ mw.greyLineBox, mw.dayNightBox, mw.auroraBox, mw.beaconsBox ]))];
        [layerCards addObject:subCard(@"base", N(@"Base map"), @"map", stackBody(@[ terrainLine ]))];
        NSStackView *layerSection = rows(layerCards, 8);
        for (NSView *v in layerCards) [v.widthAnchor constraintEqualToAnchor:layerSection.widthAnchor].active = YES;
        for (const std::string &n : splitSetting("mapLayerGroupsClosed", ','))
            if (mw.layerGroupCards[ADIFString(n)]) setLayerGroupOpen(ADIFString(n), false);
        NSArray<NSView *> *sectionViews = @[
            section(@"views", N(@"Quick Views"), @"bookmark", viewsBody),
            mw.spotsSection = section(@"spots", N(@"Spots"), @"antenna.radiowaves.left.and.right", rows(@[ mw.heatBox, mw.overlay[kLayerSpots], spotsLine, mw.watchEdit ], 8)),
            section(@"layers", N(@"Layers"), @"square.3.stack.3d", layerSection), section(@"map", N(@"Map"), @"map", mapRows)
        ];
        mw.spotsSection.hidden = !live();
        mw.sectionCards[@"layers"].bodyInset = 10;  // its cards have the padding of their own: 10 between their edges and its
        // A column of cards that can be rearranged: in the order saved under the key (the cards'
        // names, comma-separated; nothing saved while it is the order they came in). The cards
        // keep the width of the column less its margins.
        auto cardColumn = [](NSArray<NSView *> *cards, const char *key) {
            ADIFCardColumn *column = [ADIFCardColumn columnWithCards:(NSArray<ADIFAccordion *> *)cards spacing:8];
            column.edgeInsets = NSEdgeInsetsMake(10, 8, 16, 8);
            for (NSView *v in cards) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor constant:-16].active = YES;
            NSString *prefix = @"map.group.";
            NSMutableArray<NSString *> *saved = [NSMutableArray array];
            for (const std::string &n : splitSetting(key, ',')) [saved addObject:[prefix stringByAppendingString:ADIFString(n)]];
            [column arrangeInOrder:saved];
            NSArray<NSString *> *original = column.defaultOrder;
            column.onReorder = ^(NSArray<NSString *> *order) {
                std::string names;
                if (![order isEqualToArray:original])
                    for (NSString *ident in order) names += (names.empty() ? "" : ",") + ADIFStd([ident substringFromIndex:prefix.length]);
                setSetting(key, names);
            };
            return column;
        };
        NSStackView *sideColumn = cardColumn(sectionViews, "mapSidebarOrder");
        // A view that scrolls, in the window's sidebar material; its content from the top.
        auto scrolling = [](NSView *content, NSString *ident, BOOL sidebar) {
            ADIFMapColumnView *doc = [[ADIFMapColumnView alloc] initWithFrame:NSZeroRect];
            content.translatesAutoresizingMaskIntoConstraints = NO;
            [doc addSubview:content];
            NSScrollView *scroll = [[ADIFCardScrollView alloc] initWithFrame:NSZeroRect];
            if ([content isKindOfClass:ADIFCardColumn.class]) ((ADIFCardScrollView *)scroll).column = (ADIFCardColumn *)content;  // a card dropped below the cards is dropped on them
            scroll.drawsBackground = NO;
            scroll.borderType = NSNoBorder;
            scroll.hasVerticalScroller = YES;
            scroll.autohidesScrollers = YES;
            scroll.documentView = doc;
            doc.translatesAutoresizingMaskIntoConstraints = NO;
            NSVisualEffectView *pane = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, 280, 400)];
            pane.material = sidebar ? NSVisualEffectMaterialSidebar : NSVisualEffectMaterialContentBackground;
            pane.blendingMode = NSVisualEffectBlendingModeBehindWindow;
            pane.identifier = ident;
            scroll.translatesAutoresizingMaskIntoConstraints = NO;
            [pane addSubview:scroll];
            [NSLayoutConstraint activateConstraints:@[
                [content.topAnchor constraintEqualToAnchor:doc.topAnchor],
                [content.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
                [content.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
                [content.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
                [doc.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
                [doc.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
                [doc.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
                [scroll.topAnchor constraintEqualToAnchor:pane.topAnchor],
                [scroll.bottomAnchor constraintEqualToAnchor:pane.bottomAnchor],
                [scroll.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor],
                [scroll.trailingAnchor constraintEqualToAnchor:pane.trailingAnchor],
            ]];
            return pane;
        };
        mw.sidebar = scrolling(sideColumn, @"map.sidebar", YES);

        // The panel of what was chosen: its name, what it is, its entity's bands and modes, New QSO
        // and Center; then the situation.
        mw.slots = [NSTextField wrappingLabelWithString:@""];
        mw.slots.identifier = @"map.contact.slots";
        mw.slots.maximumNumberOfLines = 4;
        mw.slots.toolTip = T(@"This station's DXCC entity in your log: its bands and modes, green confirmed, orange worked, grey not yet; and "
                             @"your QSOs with the call");
        auto small = [](NSString *ident, NSInteger lines) {
            NSTextField *f = [NSTextField wrappingLabelWithString:@""];
            f.identifier = ident;
            f.maximumNumberOfLines = lines;
            f.font = theme::small();
            return f;
        };
        mw.situation = small(@"map.situation", 8);
        mw.situation.hidden = YES;  // the rows say it (and it is their tooltip)
        mw.today = small(@"map.today", 4);
        mw.today.hidden = YES;      // a row says it
        mw.statHost = [[NSView alloc] initWithFrame:NSZeroRect];
        mw.air = small(@"map.air", 4);
        mw.wantedLabel = [NSTextField wrappingLabelWithString:@""];
        mw.wantedLabel.font = theme::small();
        mw.wanted = [NSStackView stackViewWithViews:@[ mw.wantedLabel ]];
        mw.wanted.orientation = NSUserInterfaceLayoutOrientationVertical;
        mw.wanted.alignment = NSLayoutAttributeLeading;
        mw.wanted.spacing = 2;
        mw.wanted.identifier = @"map.wanted";
        mw.wanted.detachesHiddenViews = YES;
        [mw.wantedLabel.widthAnchor constraintEqualToAnchor:mw.wanted.widthAnchor].active = YES;
        mw.contactTitle = [NSTextField labelWithString:@""];
        mw.contactTitle.identifier = @"map.contact.title";
        mw.contactTitle.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 3 weight:NSFontWeightSemibold];
        mw.contactTitle.lineBreakMode = NSLineBreakByTruncatingTail;
        mw.contactTitle.allowsDefaultTighteningForTruncation = YES;
        mw.centerButton = smallButton(@"Center", @"Centre the map on what you chose, at the zoom it has", ^{ centerChosen(); });
        mw.centerButton.image = [NSImage imageWithSystemSymbolName:@"scope" accessibilityDescription:nil];
        mw.centerButton.imagePosition = NSImageLeading;
        mw.centerButton.identifier = @"map.center";
        mw.centerButton.toolTip = [mw.centerButton.toolTip stringByAppendingString:@"  (\u2318L)"];
        mw.centerButton.enabled = NO;
        mw.centerButton.hidden = YES;
        mw.viewQso = smallButton(@"View QSO", @"This QSO's record in the log", ^{
            if (mw.listed.size() == 1) goToQso(mw.listed[0]);
        });
        mw.viewQso.image = [NSImage imageWithSystemSymbolName:@"doc.text.magnifyingglass" accessibilityDescription:nil];
        mw.viewQso.imagePosition = NSImageLeading;
        mw.viewQso.identifier = @"map.viewqso";
        mw.viewQso.hidden = YES;
        mw.watchButton = smallButton(@"Watch", @"Watch this station", ^{ toggleWatch(watchTokenFor(mw.view.selectedHit)); });
        mw.watchButton.image = [NSImage imageWithSystemSymbolName:@"star" accessibilityDescription:nil];
        mw.watchButton.imagePosition = NSImageLeading;
        mw.watchButton.identifier = @"map.watch";
        mw.watchButton.hidden = YES;
        ADIFWrapRow *actions = [[ADIFWrapRow alloc] initWithFrame:NSZeroRect];  // a second line when the panel is narrow
        actions.spacing = actions.lineSpacing = 8;
        actions.identifier = @"map.actions";
        mw.nextButton = smallButton(@"Next Opportunity", @"The next spot in Chasing's order: what each brings your log, weighed (\u2318G; \u21E7\u2318G the one before)",
                                    ^{ stepOpportunity(1); });
        mw.nextButton.image = [NSImage imageWithSystemSymbolName:@"arrow.forward.circle" accessibilityDescription:nil];
        mw.nextButton.imagePosition = NSImageLeading;
        mw.nextButton.identifier = @"map.next";
        mw.nextButton.hidden = YES;
        for (NSView *v in @[ mw.centerButton, mw.viewQso, mw.watchButton, mw.nextButton ]) [actions addSubview:v];
        mw.actions = actions;
        mw.useSpot.controlSize = NSControlSizeLarge;  // the panel's one main action: a system push button, tinted green
        mw.useSpot.bezelStyle = NSBezelStyleRounded;
        // What kind of thing is chosen, beside its name; a line under it; its facts; why it's worth working.
        mw.chosenBadge = [NSTextField labelWithString:@""];
        mw.chosenBadge.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize - 1 weight:NSFontWeightBold];
        mw.chosenBadge.textColor = NSColor.whiteColor;
        mw.chosenBadge.wantsLayer = YES;
        mw.chosenBadge.layer.cornerRadius = 4;
        mw.chosenBadge.identifier = @"map.chosen.kind";
        mw.chosenBadge.hidden = YES;
        [mw.chosenBadge setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSStackView *titleRow = line(@[ mw.contactTitle, mw.chosenBadge ]);
        titleRow.detachesHiddenViews = YES;
        mw.chosenSubtitle = [NSTextField labelWithString:@""];
        mw.chosenSubtitle.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1];
        mw.chosenSubtitle.textColor = theme::faint();
        mw.chosenSubtitle.lineBreakMode = NSLineBreakByTruncatingTail;
        mw.chosenSubtitle.identifier = @"map.chosen.subtitle";
        mw.chosenFacts = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
        mw.chosenFacts.rowSpacing = 6;
        mw.chosenFacts.columnSpacing = 12;
        mw.chosenFacts.identifier = @"map.chosen.facts";
        mw.chosenFacts.hidden = YES;
        mw.whyList = rows(@[], 5);
        NSTextField *whyCaption = [NSTextField labelWithString:T(@"Why it's interesting")];  // sentence style, as the cards' groups
        whyCaption.font = theme::small(NSFontWeightSemibold);
        NSStackView *whyStack = rows(@[ whyCaption, mw.whyList ], 6);
        [mw.whyList.widthAnchor constraintEqualToAnchor:whyStack.widthAnchor].active = YES;
        mw.whyBox = [[ADIFInsetBox alloc] initWithTint:NSColor.systemGreenColor];  // set apart by a green tint, not a border
        mw.whyBox.identifier = @"map.chosen.why";
        mw.whyBox.hidden = YES;
        whyStack.translatesAutoresizingMaskIntoConstraints = NO;
        [mw.whyBox addSubview:whyStack];
        [NSLayoutConstraint activateConstraints:@[
            [whyStack.topAnchor constraintEqualToAnchor:mw.whyBox.topAnchor constant:10],
            [whyStack.bottomAnchor constraintEqualToAnchor:mw.whyBox.bottomAnchor constant:-10],
            [whyStack.leadingAnchor constraintEqualToAnchor:mw.whyBox.leadingAnchor constant:12],
            [whyStack.trailingAnchor constraintEqualToAnchor:mw.whyBox.trailingAnchor constant:-12],
        ]];
        // A spot's Details: a group in Selected, closed at first (remembered).
        mw.detailsText = [NSTextField wrappingLabelWithString:@""];
        mw.detailsText.selectable = YES;
        mw.detailsText.identifier = @"map.details";
        mw.detailsBody = mw.detailsText;
        ADIFAccordion *detailsSection = [[ADIFAccordion alloc] initWithIdentifier:@"map.details.section" title:N(@"Details") symbol:nil body:mw.detailsText level:1];
        detailsSection.header.identifier = @"map.details.toggle";
        detailsSection.hidden = YES;
        detailsSection.open = flag("mapDetailsOpen", false);
        detailsSection.onToggle = ^(BOOL open) { saveFlag("mapDetailsOpen", open); };
        mw.detailsSection = detailsSection;
        mw.status.textColor = theme::faint();  // the description, under the facts
        NSButton *closeChosen = smallButton(@"Hide", @"Hide this panel (the button at the right of the header shows it again)", ^{ showPane(2, false); });
        iconOnly(closeChosen, @"xmark");
        closeChosen.bordered = NO;
        closeChosen.accessibilityLabel = T(@"Hide the selected panel");
        closeChosen.identifier = @"map.selected.close";
        // Live's newest spots, and View all spots.
        NSButton *allSpots = smallButton(@"View all spots →", @"The list's Spots: every station spotted in view", ^{
            mw.listKind.selectedSegment = kListSpots;
            setSetting("mapListKind", std::to_string(kListSpots));
            if (mw.listPanel.hidden) showPane(1, true);
            fillViewList();
        });
        allSpots.bordered = NO;
        allSpots.font = theme::small();
        allSpots.contentTintColor = NSColor.linkColor;
        allSpots.identifier = @"map.recent.all";
        mw.recentHost = [[NSView alloc] initWithFrame:NSZeroRect];
        ADIFAccordion *recentSection = [[ADIFAccordion alloc] initWithIdentifier:@"map.recent.section" title:N(@"Recent spots") symbol:nil body:mw.recentHost level:1];
        recentSection.header.identifier = @"map.recent.toggle";
        [recentSection.header addAccessory:allSpots];
        recentSection.hidden = YES;
        recentSection.open = !flag("mapRecentClosed", false);
        recentSection.onToggle = ^(BOOL open) { saveFlag("mapRecentClosed", !open); };
        mw.recentSection = recentSection;
        // Live's Band conditions, a group in Situation (remembered).
        mw.bandLine = [NSTextField wrappingLabelWithString:@""];
        mw.bandLine.font = theme::small();
        mw.bandLine.identifier = @"map.bands.line";
        mw.bandHost = [[NSView alloc] initWithFrame:NSZeroRect];
        NSStackView *bandBody = rows(@[ mw.bandLine, mw.bandHost ], 6);
        mw.bandBody = bandBody;
        bandBody.identifier = @"map.bands.body";
        [mw.bandLine.widthAnchor constraintEqualToAnchor:bandBody.widthAnchor].active = YES;
        [mw.bandHost.widthAnchor constraintEqualToAnchor:bandBody.widthAnchor].active = YES;
        ADIFAccordion *bandSection = [[ADIFAccordion alloc] initWithIdentifier:@"map.bands.section" title:N(@"Band conditions") symbol:nil body:bandBody level:1];
        bandSection.header.identifier = @"map.bands.toggle";
        mw.bandCaption = bandSection.header.titleField;
        mw.bandCaption.identifier = @"map.bands.caption";
        bandSection.hidden = YES;
        bandSection.toolTip = T(@"How the bands are doing, from the spots: the stations spotted on each, those heard by spotters within 1,500 km of "
                                @"your station, and the best report they gave");
        bandSection.open = !flag("mapBandsClosed", false);
        bandSection.onToggle = ^(BOOL open) { saveFlag("mapBandsClosed", !open); };
        mw.bandSection = bandSection;
        // History's award-by-award progress, in its own card.
        mw.awardsHost = [[NSView alloc] initWithFrame:NSZeroRect];
        // The panel's cards: Selected (what was chosen), Situation (the log's or the air's), Style
        // Options, Settings, and History's Awards. Each is remembered open or closed.
        NSStackView *chosenBody = rows(@[ titleRow, mw.chosenSubtitle, mw.chosenFacts, mw.whyBox, detailsSection, mw.useSpot, actions, mw.status, mw.slots ], 6);
        for (NSView *v in @[ titleRow, mw.chosenSubtitle, mw.chosenFacts, mw.whyBox, detailsSection, mw.useSpot, actions, mw.status, mw.slots ])
            [v.widthAnchor constraintEqualToAnchor:chosenBody.widthAnchor].active = YES;
        // On a 4-point rhythm: the name with its line, then each part 12 apart, a part's own pieces 8.
        [chosenBody setCustomSpacing:2 afterView:titleRow];
        [chosenBody setCustomSpacing:12 afterView:mw.chosenSubtitle];
        [chosenBody setCustomSpacing:12 afterView:mw.chosenFacts];
        [chosenBody setCustomSpacing:8 afterView:mw.whyBox];
        [chosenBody setCustomSpacing:12 afterView:detailsSection];
        [chosenBody setCustomSpacing:8 afterView:mw.useSpot];
        [chosenBody setCustomSpacing:12 afterView:actions];
        [chosenBody setCustomSpacing:8 afterView:mw.status];
        NSStackView *situationBody = rows(@[ mw.statHost, mw.situation, mw.today, mw.wanted, mw.air, bandSection, recentSection ], 6);
        for (NSView *v in @[ mw.statHost, mw.situation, mw.today, mw.wanted, mw.air, bandSection, recentSection ])
            [v.widthAnchor constraintEqualToAnchor:situationBody.widthAnchor].active = YES;
        [situationBody setCustomSpacing:10 afterView:mw.air];
        NSView *chosenCard = section(@"selected", N(@"Selected"), @"scope", chosenBody);
        [mw.sectionCards[@"selected"].header addAccessory:closeChosen];
        NSView *situationCard = section(@"situation", N(@"Situation"), @"chart.bar", situationBody);
        ADIFAccordion *awardsCard = (ADIFAccordion *)section(@"awards", N(@"Awards"), @"rosette", mw.awardsHost);
        awardsCard.header.identifier = @"map.awards.toggle";
        awardsCard.hidden = YES;
        awardsCard.open = !flag("mapAwardsClosed", false);
        awardsCard.onToggle = ^(BOOL open) { saveFlag("mapAwardsClosed", !open); };
        mw.awardsSection = awardsCard;
        // Map Style: how the map looks, a panel of its own (docs/WINDOWING_ARCHITECTURE.md, decision 4;
        // it was the Style Options card here): an inspector beside the Map, or a tab in the console.
        {
            NSView *options = buildStyleOptions();
            NSStackView *page = [NSStackView stackViewWithViews:@[ options ]];
            page.orientation = NSUserInterfaceLayoutOrientationVertical;
            page.edgeInsets = NSEdgeInsetsMake(12, 12, 12, 12);
            [options.widthAnchor constraintEqualToAnchor:page.widthAnchor constant:-24].active = YES;
            ADIFDockPanel *w = [[ADIFDockPanel alloc] initWithContentRect:NSMakeRect(0, 0, 340, 640)
                                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                                  backing:NSBackingStoreBuffered
                                                                    defer:YES];
            w.dockItem = kDockMapStyle;
            w.title = T(@"Map Appearance");
            w.identifier = @"map.style.window";
            w.releasedWhenClosed = NO;
            w.floatingPanel = YES;
            w.hidesOnDeactivate = YES;
            w.contentMinSize = NSMakeSize(300, 240);
            w.contentView = scrolling(page, @"map.style.pane", NO);
            [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): its button follows
                                                              object:w
                                                               queue:nil
                                                          usingBlock:^(NSNotification *) { ADIFPanelShownChanged(); }];
            mw.styleWindow = w;
        }
        NSMutableArray<NSView *> *cards = [NSMutableArray arrayWithArray:@[ chosenCard, situationCard, awardsCard ]];
        NSStackView *selectedColumn = cardColumn(cards, "mapPanelOrder");
        mw.selectedPanel = scrolling(selectedColumn, @"map.selected", NO);

        // The zoom buttons on the map, as on other maps: in, the zoom, out; then the log and the world.
        auto mapButton = [&](NSButton *b, NSString *symbol, NSString *spoken) {
            iconOnly(b, symbol);
            b.bordered = NO;
            b.accessibilityLabel = T(spoken);
            [b.widthAnchor constraintEqualToConstant:30].active = YES;
            [b.heightAnchor constraintEqualToConstant:22].active = YES;
        };
        mapButton(in, @"plus", N(@"Zoom In"));
        mapButton(out, @"minus", N(@"Zoom Out"));
        mapButton(fit, @"viewfinder", N(@"Fit Log"));
        mapButton(world, @"globe", N(@"World"));
        mapButton(home, @"house", N(@"Home"));
        mw.zoomLabel.font = theme::digits(10, NSFontWeightMedium);
        mw.zoomLabel.alignment = NSTextAlignmentCenter;
        mw.zoomLabel.textColor = theme::faint();
        NSBox *navRule = [[NSBox alloc] initWithFrame:NSZeroRect];
        navRule.boxType = NSBoxSeparator;
        [navRule.widthAnchor constraintEqualToConstant:24].active = YES;
        NSStackView *navStack = rows(@[ in, mw.zoomLabel, out, navRule, home, fit, world ], 6);  // the buttons' frames reach 3 points past their faces
        navStack.alignment = NSLayoutAttributeCenterX;
        mw.nav = [[ADIFMapPanel alloc] initWithFrame:NSZeroRect];
        mw.nav.identifier = @"map.nav";
        navStack.translatesAutoresizingMaskIntoConstraints = NO;
        [mw.nav addSubview:navStack];
        NSView *mapHost = [[NSView alloc] initWithFrame:NSZeroRect];  // the map, the zoom buttons on it
        mapHost.identifier = @"map.host";
        for (NSView *v in @[ mw.view, mw.nav ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [mapHost addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [navStack.topAnchor constraintEqualToAnchor:mw.nav.topAnchor constant:5],
            [navStack.bottomAnchor constraintEqualToAnchor:mw.nav.bottomAnchor constant:-5],
            [navStack.leadingAnchor constraintEqualToAnchor:mw.nav.leadingAnchor constant:4],
            [navStack.trailingAnchor constraintEqualToAnchor:mw.nav.trailingAnchor constant:-4],
            [mw.view.topAnchor constraintEqualToAnchor:mapHost.topAnchor],
            [mw.view.bottomAnchor constraintEqualToAnchor:mapHost.bottomAnchor],
            [mw.view.leadingAnchor constraintEqualToAnchor:mapHost.leadingAnchor],
            [mw.view.trailingAnchor constraintEqualToAnchor:mapHost.trailingAnchor],
            [mw.nav.topAnchor constraintEqualToAnchor:mapHost.topAnchor constant:10],
            [mw.nav.leadingAnchor constraintEqualToAnchor:mapHost.leadingAnchor constant:10],
        ]];
        mw.view.clearInsets = NSEdgeInsetsMake(0, mw.nav.fittingSize.width + 20, 0, 0);  // Fit Log and the rest keep clear of the buttons

        // The status bar: what the map shows (the feeds' health in Live), then what is under the pointer.
        mw.hover = [NSTextField labelWithString:@""];
        mw.hover.font = theme::small();
        mw.hover.textColor = theme::faint();
        mw.hover.lineBreakMode = NSLineBreakByTruncatingTail;
        [mw.hover setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        mw.hover.identifier = @"map.hover";
        NSStackView *footer = line(@[ mw.scopeLabel, mw.hover ]);
        footer.spacing = 18;
        footer.edgeInsets = NSEdgeInsetsMake(4, 12, 5, 12);
        footer.identifier = @"map.footer";
        showHover(idleStatus());

        // The panes: the sidebar | the map over its list | the selected panel; dividers to drag.
        mw.splitKeeper = [[ADIFSplitKeeper alloc] init];
        {  // the sidebar's least width: its layers' cards and its menus whole, in this language
            // What the sidebar has round a card: the column's margins, the card's own and a scroller.
            const CGFloat column = 16, scroller = 14;
            CGFloat least = 280;
            for (NSView *v in layerCards) least = std::max(least, std::ceil(v.fittingSize.width) + 2 * mw.sectionCards[@"layers"].bodyInset + column + scroller);
            for (NSView *v in @[ mw.mapPreset, mw.paletteBar, mw.colorBy, mw.projection, mw.region ])
                least = std::max(least, std::ceil(v.fittingSize.width) + 2 * mw.sectionCards[@"map"].bodyInset + column + scroller);
            mw.splitKeeper.leastSidebar = least;
        }
        auto split = [](NSString *ident, BOOL vertical, NSArray<NSView *> *views) {
            NSSplitView *sv = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 1200, 700)];
            sv.identifier = ident;
            sv.vertical = vertical;
            sv.dividerStyle = NSSplitViewDividerStyleThin;
            sv.arrangesAllSubviews = YES;
            for (NSView *v in views) [sv addArrangedSubview:v];
            sv.delegate = mw.splitKeeper;
            return sv;
        };
        mw.middleSplit = split(@"map.middle.split", NO, @[ mapHost, mw.listPanel ]);
        [mw.middleSplit setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:0];  // the map takes a window's growth
        [mw.middleSplit setHoldingPriority:NSLayoutPriorityDefaultLow + 10 forSubviewAtIndex:1];
        mw.bodySplit = split(@"map.body.split", YES, @[ mw.sidebar, mw.middleSplit, mw.selectedPanel ]);
        [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow + 20 forSubviewAtIndex:0];
        [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:1];
        [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow + 20 forSubviewAtIndex:2];
        mw.splitKeeper.onMoved = ^(NSSplitView *sv) {
            fitListBars();
            if (!mw.splitsRestored) return;
            if (sv == mw.bodySplit && !mw.sidebar.hidden) setSetting("mapSidebarWidth", std::to_string(std::lround(mw.sidebar.frame.size.width)));
            if (sv == mw.bodySplit && !mw.selectedPanel.hidden) setSetting("mapSelectedWidth", std::to_string(std::lround(mw.selectedPanel.frame.size.width)));
            if (sv == mw.middleSplit && !mw.listPanel.hidden) setSetting("mapListHeight", std::to_string(std::lround(mw.listPanel.frame.size.height)));
        };
        NSBox *underHeader = [[NSBox alloc] initWithFrame:NSZeroRect], *overFooter = [[NSBox alloc] initWithFrame:NSZeroRect];
        NSBox *underToolbar = [[NSBox alloc] initWithFrame:NSZeroRect];
        underHeader.boxType = overFooter.boxType = underToolbar.boxType = NSBoxSeparator;
        for (NSView *v in @[ header, underHeader, toolbar, underToolbar, mw.bodySplit, overFooter, footer ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [root addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [header.topAnchor constraintEqualToAnchor:root.topAnchor],
            [header.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [header.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [underHeader.topAnchor constraintEqualToAnchor:header.bottomAnchor],
            [underHeader.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [underHeader.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [toolbar.topAnchor constraintEqualToAnchor:underHeader.bottomAnchor constant:6],
            [toolbar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:12],
            [toolbar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-12],
            [underToolbar.topAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:6],
            [underToolbar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [underToolbar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [mw.bodySplit.topAnchor constraintEqualToAnchor:underToolbar.bottomAnchor],
            [mw.bodySplit.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [mw.bodySplit.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [overFooter.topAnchor constraintEqualToAnchor:mw.bodySplit.bottomAnchor],
            [overFooter.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [overFooter.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [footer.topAnchor constraintEqualToAnchor:overFooter.bottomAnchor],
            [footer.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [footer.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [footer.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
            [mw.view.widthAnchor constraintGreaterThanOrEqualToConstant:420],
            [mw.view.heightAnchor constraintGreaterThanOrEqualToConstant:240],
            [mw.listPanel.heightAnchor constraintGreaterThanOrEqualToConstant:110],
            [mw.sidebar.widthAnchor constraintGreaterThanOrEqualToConstant:mw.splitKeeper.leastSidebar],
            [mw.selectedPanel.widthAnchor constraintGreaterThanOrEqualToConstant:240],
        ]];
        for (int i = 0; i < 3; ++i) showPane(i, paneWanted(i));
        mw.spotLens = live() ? lensOfView(quickView()) : 0;
        [mw.window center];
        // New spots redraw the layer; closing the window stops the feeds.
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFParkOutlinesChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) {
                                                          mw.view.needsDisplay = YES;
                                                          fillStyle();  // outline only needs outlines
                                                          queueViewList();
                                                      }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFNightModeChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) {
                                                          applyStyle();
                                                          fillStyle();
                                                          fillPrograms();
                                                      }];
        mw.spotsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSpotsChangedNotification
                                                                             object:nil
                                                                              queue:nil
                                                                         usingBlock:^(NSNotification *) { refreshSpots(); }];
        mw.closeObserver = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification
                                                                             object:mw.window
                                                                              queue:nil
                                                                         usingBlock:^(NSNotification *) {
                                                                             spotfeeds::setWanted(false);
                                                                             solar::setWanted(false, false);
                                                                             [mw.beaconTimer invalidate];
                                                                             mw.beaconTimer = nil;
                                                                         }];
        mw.solarObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSolarChangedNotification
                                                                             object:nil
                                                                              queue:NSOperationQueue.mainQueue
                                                                         usingBlock:^(NSNotification *) {
                                                                             fillSolarTile();
                                                                             fillBandConditions();
                                                                             if (mw.solarPopover.shown) showSolarPopover();
                                                                             mw.view.needsDisplay = YES;  // the aurora, its legend
                                                                         }];
    }
    if (!mw.sunTimer)
        mw.sunTimer = [NSTimer scheduledTimerWithTimeInterval:60
                                                      repeats:YES
                                                        block:^(NSTimer *) {
                                                            ADIFMapStyle st = mw.view.style;
                                                            if (mw.window.visible && (st.dayNight || st.greyLine) && st.sunTime == 0)
                                                                mw.view.needsDisplay = YES;
                                                            // Spots age: their filter, fading and labels follow.
                                                            if (mw.window.visible && st[kLayerSpots].show) refreshSpots();
                                                            else if (mw.window.visible) showSituation();  // the sun moves on
                                                        }];
    refresh();
    [mw.window makeKeyAndOrderFront:nil];
    if (!mw.splitsRestored) {  // the dividers where they were left: the sidebar's and the selected panel's widths, the list's height
        [mw.window layoutIfNeeded];
        for (int i = 0; i < 3; ++i)
            if (paneWanted(i)) restorePane(i);
        mw.splitsRestored = true;
    }
    [mw.window makeFirstResponder:mw.view];
    refreshSpots();  // the feeds start once the window shows
    updatePropagation();
}

}  // namespace worldmap
