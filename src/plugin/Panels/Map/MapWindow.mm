// The Map's window, made once: its header and toolbar, the sidebar, the list, the selected panel, the map and the footer.
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/Map.h"
#import "UI/Cards.h"
#import "UI/Night.h"
#import "Services/ParkOutlines.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Services/Solar.h"
#import "Windowing/Panels.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "Windowing/WindowHost.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#import "Foundation/Observe.h"
#import "Foundation/Timers.h"
#import "Foundation/SettingChanged.h"
#include "adif_layout.h"
#include "adif_styles.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <set>

using namespace adifhost;

using namespace mapview;

// A view whose content starts at its top: the Map's sidebars scroll down from there.
@interface ADIFMapColumnView : NSView
@end

@implementation ADIFMapColumnView
- (BOOL)isFlipped {
    return YES;
}
@end

namespace map {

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
        mw.window = windowing::makeHost(adif::layout::kMap, windowing::HostKind::Window, NSMakeRect(0, 0, 1460, 900),
                                        NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                            NSWindowStyleMaskMiniaturizable,
                                        T(@"Interactive Map"), @"map.window" /* its title names the log */, NO);
        mw.window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
        mw.window.contentMinSize = NSMakeSize(1100, 700);
        // In this window or a console frame (PanelHost.h): a view of its own, which the window has while it shows.
        NSView *root = [[NSView alloc] initWithFrame:mw.window.contentView.frame];
        mw.host = windowing::hostContent(mw.window, root);
        // The layers: a row each, in sections (areas, programs, places), with its Show, Overlay and
        // Labels boxes under their titles.
        ADIFMapLook saved = savedLook();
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
        auto subCard = [&](NSString *name, NSString *title, NSString *symbol, NSView *body) -> ADIFCard * {
            ADIFCard *card = [[ADIFCard alloc] initWithIdentifier:[@"map.layergroup." stringByAppendingString:name] title:title symbol:symbol body:body level:2];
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
            mw.show[l.id] = l.showSetting ? box(saved[l.id].show, @"show", l, l.showTip, l.id == kLayerSpots ? N(@"Show %@") : N(@"Show worked %@")) : nil;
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
        mw.colorBy = ADIFPopup(@[ @"Colour by confirmation", @"Colour by band", @"Colour by mode", @"Colour by QSO count",
                                  @"Colour by year first worked" ]);
        [mw.colorBy selectItemAtIndex:settings::mapColorBy.get()];
        mw.colorBy.toolTip = T(@"How the map colours what you worked (squares, countries, areas, parks), the contacts and the spots");
        // Zoom, projection, style.
        mw.projection = ADIFPopup(@[ @"Equirectangular", @"Mercator", @"Equal Earth", @"Globe" ]);
        mw.projection.autoenablesItems = NO;
        mw.projection.toolTip = T(@"Equirectangular: the grid as rectangles. Mercator: familiar shapes. Equal Earth: true sizes. Globe: the Earth "
                                @"as seen from space, centred on your grid; drag (or the arrow keys) to turn it any way, zoom in for detail, "
                                @"World to come home. Bearings from the centre are true (beam headings)");
        mw.mapPreset = pullDown(@"Map Presets", @"Quickly switch to a world, globe or regional view. World and regional presets use Equal Earth; Home returns to your saved view. Map colours and filters are unchanged.");
        mw.mapPreset.identifier = @"map.preset";
        mw.mapPreset.accessibilityLabel = T(@"Map Presets");
        NSMenuItem *worldPreset = [mw.mapPreset.menu addItemWithTitle:T(@"World overview") action:nil keyEquivalent:@""];
        worldPreset.toolTip = T(@"Show the whole world in the Equal Earth projection.");
        ADIFBlockMenuItem(worldPreset, ^{
            settings::mapProjection.set(2);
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
            settings::mapProjection.set(3);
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
                settings::mapProjection.set(2);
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
        ADIFOnAction(mw.contacts, ^{ qsoFilterChanged(mw.contacts); });
        for (NSButton *b in @[ mw.lines, mw.mine ]) ADIFOnAction(b, ^{
            settings::mapPaths.set(mw.lines.state == NSControlStateValueOn);
            settings::mapMine.set(mw.mine.state == NSControlStateValueOn);
            applyLook();
            fillLook();
        });
        ADIFOnAction(mw.colorBy, ^{
            settings::mapColorBy.set(mw.colorBy.indexOfSelectedItem);
            applyLook();
        });
        ADIFOnAction(mw.projection, ^{
            settings::mapProjection.set(mw.projection.indexOfSelectedItem);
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
        makeList();
        mw.homeMenu.delegate = mw.listRows;  // the list's delegate fills it as it opens
        for (NSMenu *m in mw.layerMenus) m.delegate = mw.listRows;
        mw.view = [[ADIFMapView alloc] initWithFrame:NSZeroRect];
        mw.view.onHover = ^(const ADIFMapHit &h) {  // what's under the pointer, in the footer; else how to use the map
            std::string d = describe(h);
            showHover(d.empty() ? idleStatus() : d);
        };
        mw.view.onSelect = ^(const ADIFMapHit &h) { selected(h); };
        mw.window.keyEquivalent = ^BOOL(NSEvent *e) { return mapShortcut(e); };
        mw.view.onStep = ^(int by) { stepList(by); };
        mw.view.onReturn = ^{  // a spot: New QSO; one QSO: its record
            ADIFMapHit h = mw.view.selectedHit;
            if (h.kind == ADIFMapHit::Spot) useSelectedSpot();
            else if (mw.listed.size() == 1) goToQso(mw.listed[0]);
        };
        ui::observeOnMain(NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification, nil, nil,
                          ^(NSNotification *) {  // Increase contrast: the faint text again
                              labelsFollow();
                              refresh();
                          },
                          NSWorkspace.sharedWorkspace.notificationCenter);
        // A legend entry clicked: another program's references (as Other programs' menu), or a kind
        // or band of spots, off or on.
        mw.view.onLegendToggle = ^(const std::string &id) {
            if (id.rfind("program.", 0) == 0) {
                std::set<std::string> h = hiddenPrograms();
                if (!h.erase(id.substr(8))) h.insert(id.substr(8));
                saveHidden(h);
                applyLook();
                fillPrograms();
                return;
            }
            std::vector<std::string> off = settings::mapLegendHidden.items();
            auto at = std::find(off.begin(), off.end(), id);
            if (at != off.end()) off.erase(at);
            else off.push_back(id);
            std::string v;
            for (const std::string &o : off) v += (v.empty() ? "" : ",") + o;
            settings::mapLegendHidden.set(v);
            applyLook();
            refreshSpots();
        };
        mw.view.onLegendPlaced = ^(int position) {
            settings::mapLegend.set(position);
            applyLook();
            fillLook();
        };
        mw.view.onViewChanged = ^{
            updateZoomLabel();
            queueViewList();
        };
        mw.view.onViewSettled = ^{  // a gesture ended: the list it waited for
            if (!mw.listAfterGesture) return;
            mw.listAfterGesture = false;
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

        // ── The window: a header (History or Live, the log, Map Display and Export, the panes'
        // buttons); the sidebar (Quick Views, Spots, Layers, Map, Filters); the map over its list;
        // the panel of what was chosen; a footer for what is under the pointer ──
        MapHeader header = makeHeader();
        // What the map shows (in the status bar, under the map): History's QSOs and their dates; Live's
        // stations, a dot of the feeds' health, and a click for Sources and Filters.
        mw.scopeLabel = [NSTextField labelWithString:@""];
        mw.scopeLabel.font = theme::small(NSFontWeightMedium);
        mw.scopeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        mw.scopeLabel.identifier = @"map.scope";
        ADIFOnClick(mw.scopeLabel, ^{
            if (live()) showSpotsPopover();
        });

        // The sidebar: sections, each a card whose header opens and closes it (remembered).
        mw.sections = [NSMutableDictionary dictionary];
        mw.sectionCards = [NSMutableDictionary dictionary];
        std::set<std::string> closedSections, openedSections;
        for (const std::string &n : settings::mapSectionsClosed.items()) closedSections.insert(n);
        for (const std::string &n : settings::mapSectionsOpen.items()) openedSections.insert(n);
        auto section = [&](NSString *name, NSString *title, NSString *symbol, NSView *body) -> NSView * {
            ADIFCard *card = [[ADIFCard alloc] initWithIdentifier:[@"map.group." stringByAppendingString:name] title:title symbol:symbol body:body level:0];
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
        NSStackView *viewsBody = controlRows(@[ quickScroll, saveView ], 4);
        [quickScroll.widthAnchor constraintEqualToAnchor:viewsBody.widthAnchor].active = YES;
        // Spots (Live's): the layer's boxes, their sources and filters, one station's spots.
        NSStackView *spotsLine = controlLine(@[ mw.spotsButton, mw.refreshSpotsButton ]);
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
        mw.paletteBar.selectedSegment = settings::mapPalette.get();
        mw.paletteBar.enabled = !ADIFNightMode();  // Night Mode sets it
        ADIFOnAction(mw.paletteBar, ^{
            settings::mapPalette.set(mw.paletteBar.selectedSegment);
            applyLook();
            fillLook();
        });
        NSStackView *paletteRow = controlRows(@[ ADIFLabel(@"Map palette"), mw.paletteBar ], 4);
        NSStackView *mapRows = controlRows(@[ mw.mapPreset, paletteRow, mw.colorBy, mw.projection, mw.region ], 6);
        fullWidth(mapRows, @[ mw.mapPreset, paletteRow, mw.colorBy, mw.projection, mw.region ]);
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
        mw.greyLineBox = sunBox(@"Grey line", &settings::mapGreyLine, N(@"The band of dawn and dusk round the Earth, where low-band paths open (Settings, Map Display: when)"));
        mw.greyLineBox.identifier = @"map.greyline";
        mw.dayNightBox = sunBox(@"Day and night", &settings::mapDayNight, N(@"Night shaded on the map (Settings, Map Display: now or at the QSO chosen)"));
        mw.dayNightBox.identifier = @"map.daynight";
        auto layerBox = [](NSString *title, const settings::Flag *setting, NSString *tip, NSString *ident) {
            NSButton *b = ADIFCheckbox(title, setting->get());
            b.toolTip = T(tip);
            b.identifier = ident;
            __weak NSButton *weak = b;
            ADIFOnAction(b, ^{
                setting->set(weak.state == NSControlStateValueOn);
                applyLook();
            });
            return b;
        };
        mw.auroraBox = layerBox(N(@"Aurora"), &settings::mapAurora,
                                N(@"The aurora now, from NOAA SWPC's OVATION forecast (30 to 90 minutes ahead; fetched every 15 minutes while it shows): "
                                  @"green where there is a chance of seeing it overhead, red where it is likely"),
                                @"map.aurora");
        mw.beaconsBox = layerBox(N(@"NCDXF beacons"), &settings::mapBeacons,
                                 N(@"The 18 NCDXF/IARU beacons, taking turns on 14.100, 18.110, 21.150, 24.930 and 28.200 MHz: the ones sending now are "
                                   @"ringed in their band's colour (only the band filter's band, when it is one of them)"),
                                 @"map.beacons");
        mw.heatBox = layerBox(N(@"Heat map"), &settings::mapSpotHeat,
                              N(@"The spots shown as a heat map: warmer where more stations are spotted now (the band, mode and Quick View apply)"),
                              @"map.spotheat");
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
        [layerCards addObject:subCard(@"contacts", N(@"Contacts"), @"person.2", stackBody(@[ mw.contacts, mw.lines, mw.mine ]))];
        [layerCards addObject:subCard(@"sun", N(@"Sun and propagation"), @"sun.max",
                                      stackBody(@[ mw.greyLineBox, mw.dayNightBox, mw.auroraBox, mw.beaconsBox ]))];
        [layerCards addObject:subCard(@"base", N(@"Base map"), @"map", stackBody(@[ terrainLine ]))];
        NSStackView *layerSection = controlRows(layerCards, 8);
        for (NSView *v in layerCards) [v.widthAnchor constraintEqualToAnchor:layerSection.widthAnchor].active = YES;
        for (const std::string &n : settings::mapLayerGroupsClosed.items())
            if (mw.layerGroupCards[ADIFString(n)]) setLayerGroupOpen(ADIFString(n), false);
        NSArray<NSView *> *sectionViews = @[
            section(@"views", N(@"Quick Views"), @"bookmark", viewsBody),
            mw.spotsSection = section(@"spots", N(@"Spots"), @"antenna.radiowaves.left.and.right", controlRows(@[ mw.heatBox, mw.overlay[kLayerSpots], spotsLine, mw.watchEdit ], 8)),
            section(@"layers", N(@"Layers"), @"square.3.stack.3d", layerSection), section(@"map", N(@"Map"), @"map", mapRows)
        ];
        mw.spotsSection.hidden = !live();
        mw.sectionCards[@"layers"].bodyInset = 10;  // its cards have the padding of their own: 10 between their edges and its
        // A column of cards that can be rearranged: in the order saved under the key (the cards'
        // names, comma-separated; nothing saved while it is the order they came in). The cards
        // keep the width of the column less its margins.
        auto cardColumn = [](NSArray<NSView *> *cards, const settings::Text *kept) {
            ADIFCardColumn *column = [ADIFCardColumn columnWithCards:(NSArray<ADIFCard *> *)cards spacing:8];
            column.edgeInsets = NSEdgeInsetsMake(10, 8, 16, 8);
            for (NSView *v in cards) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor constant:-16].active = YES;
            NSString *prefix = @"map.group.";
            NSMutableArray<NSString *> *saved = [NSMutableArray array];
            for (const std::string &n : kept->items()) [saved addObject:[prefix stringByAppendingString:ADIFString(n)]];
            [column arrangeInOrder:saved];
            NSArray<NSString *> *original = column.defaultOrder;
            column.onReorder = ^(NSArray<NSString *> *order) {
                std::string names;
                if (![order isEqualToArray:original])
                    for (NSString *ident in order) names += (names.empty() ? "" : ",") + ADIFStd([ident substringFromIndex:prefix.length]);
                kept->set(names);
            };
            return column;
        };
        NSStackView *sideColumn = cardColumn(sectionViews, &settings::mapSidebarOrder);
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
        NSStackView *titleRow = controlLine(@[ mw.contactTitle, mw.chosenBadge ]);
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
        mw.whyList = controlRows(@[], 5);
        NSTextField *whyCaption = [NSTextField labelWithString:T(@"Why it's interesting")];  // sentence style, as the cards' groups
        whyCaption.font = theme::small(NSFontWeightSemibold);
        NSStackView *whyStack = controlRows(@[ whyCaption, mw.whyList ], 6);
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
        ADIFCard *detailsSection = [[ADIFCard alloc] initWithIdentifier:@"map.details.section" title:N(@"Details") symbol:nil body:mw.detailsText level:1];
        detailsSection.header.identifier = @"map.details.toggle";
        detailsSection.hidden = YES;
        detailsSection.open = settings::mapDetailsOpen.get();
        detailsSection.onToggle = ^(BOOL open) { settings::mapDetailsOpen.set(open); };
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
            settings::mapListKind.set(kListSpots);
            if (mw.listPanel.hidden) showPane(1, true);
            fillViewList();
        });
        allSpots.bordered = NO;
        allSpots.font = theme::small();
        allSpots.contentTintColor = NSColor.linkColor;
        allSpots.identifier = @"map.recent.all";
        mw.recentHost = [[NSView alloc] initWithFrame:NSZeroRect];
        ADIFCard *recentSection = [[ADIFCard alloc] initWithIdentifier:@"map.recent.section" title:N(@"Recent spots") symbol:nil body:mw.recentHost level:1];
        recentSection.header.identifier = @"map.recent.toggle";
        [recentSection.header addAccessory:allSpots];
        recentSection.hidden = YES;
        recentSection.open = !settings::mapRecentClosed.get();
        recentSection.onToggle = ^(BOOL open) { settings::mapRecentClosed.set(!open); };
        mw.recentSection = recentSection;
        // Live's Band conditions, a group in Situation (remembered).
        mw.bandLine = [NSTextField wrappingLabelWithString:@""];
        mw.bandLine.font = theme::small();
        mw.bandLine.identifier = @"map.bands.line";
        mw.bandHost = [[NSView alloc] initWithFrame:NSZeroRect];
        NSStackView *bandBody = controlRows(@[ mw.bandLine, mw.bandHost ], 6);
        mw.bandBody = bandBody;
        bandBody.identifier = @"map.bands.body";
        [mw.bandLine.widthAnchor constraintEqualToAnchor:bandBody.widthAnchor].active = YES;
        [mw.bandHost.widthAnchor constraintEqualToAnchor:bandBody.widthAnchor].active = YES;
        ADIFCard *bandSection = [[ADIFCard alloc] initWithIdentifier:@"map.bands.section" title:N(@"Band conditions") symbol:nil body:bandBody level:1];
        bandSection.header.identifier = @"map.bands.toggle";
        mw.bandCaption = bandSection.header.titleField;
        mw.bandCaption.identifier = @"map.bands.caption";
        bandSection.hidden = YES;
        bandSection.toolTip = T(@"How the bands are doing, from the spots: the stations spotted on each, those heard by spotters within 1,500 km of "
                                @"your station, and the best report they gave");
        bandSection.open = !settings::mapBandsClosed.get();
        bandSection.onToggle = ^(BOOL open) { settings::mapBandsClosed.set(!open); };
        mw.bandSection = bandSection;
        // History's award-by-award progress, in its own card.
        mw.awardsHost = [[NSView alloc] initWithFrame:NSZeroRect];
        // The panel's cards: Selected (what was chosen), Situation (the log's or the air's), Style
        // Options, Settings, and History's Awards. Each is remembered open or closed.
        NSStackView *chosenBody = controlRows(@[ titleRow, mw.chosenSubtitle, mw.chosenFacts, mw.whyBox, detailsSection, mw.useSpot, actions, mw.status, mw.slots ], 6);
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
        NSStackView *situationBody = controlRows(@[ mw.statHost, mw.situation, mw.today, mw.wanted, mw.air, bandSection, recentSection ], 6);
        for (NSView *v in @[ mw.statHost, mw.situation, mw.today, mw.wanted, mw.air, bandSection, recentSection ])
            [v.widthAnchor constraintEqualToAnchor:situationBody.widthAnchor].active = YES;
        [situationBody setCustomSpacing:10 afterView:mw.air];
        NSView *chosenCard = section(@"selected", N(@"Selected"), @"scope", chosenBody);
        [mw.sectionCards[@"selected"].header addAccessory:closeChosen];
        NSView *situationCard = section(@"situation", N(@"Situation"), @"chart.bar", situationBody);
        ADIFCard *awardsCard = (ADIFCard *)section(@"awards", N(@"Awards"), @"rosette", mw.awardsHost);
        awardsCard.header.identifier = @"map.awards.toggle";
        awardsCard.hidden = YES;
        awardsCard.open = !settings::mapAwardsClosed.get();
        awardsCard.onToggle = ^(BOOL open) { settings::mapAwardsClosed.set(!open); };
        mw.awardsSection = awardsCard;
        NSMutableArray<NSView *> *cards = [NSMutableArray arrayWithArray:@[ chosenCard, situationCard, awardsCard ]];
        NSStackView *selectedColumn = cardColumn(cards, &settings::mapPanelOrder);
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
        NSStackView *navStack = controlRows(@[ in, mw.zoomLabel, out, navRule, home, fit, world ], 6);  // the buttons' frames reach 3 points past their faces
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
        NSStackView *footer = controlLine(@[ mw.scopeLabel, mw.hover ]);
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
            if (sv == mw.bodySplit && !mw.sidebar.hidden) settings::mapSidebarWidth.setRounded(mw.sidebar.frame.size.width);
            if (sv == mw.bodySplit && !mw.selectedPanel.hidden) settings::mapSelectedWidth.setRounded(mw.selectedPanel.frame.size.width);
            if (sv == mw.middleSplit && !mw.listPanel.hidden) settings::mapListHeight.setRounded(mw.listPanel.frame.size.height);
        };
        NSLayoutYAxisAnchor *underHeader = placeHeader(root, header);  // its rows, a rule under each
        NSBox *overFooter = [[NSBox alloc] initWithFrame:NSZeroRect];
        overFooter.boxType = NSBoxSeparator;
        for (NSView *v in @[ mw.bodySplit, overFooter, footer ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [root addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [mw.bodySplit.topAnchor constraintEqualToAnchor:underHeader],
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
        // Outlines downloaded or removed, or shown or not (Settings → POTA): drawn again.
        void (^outlines)(NSNotification *) = ^(NSNotification *) {
            [mw.view markChanges:mapview::kChangeParks];
            fillLook();  // outline only needs outlines
            queueViewList();
        };
        ui::observe(ADIFParkOutlinesChangedNotification, nil, nil, outlines);
        settings::observe({&settings::parkOutlinesOn.spec}, nil, outlines);
        settings::observe({&settings::nightMode.spec}, nil, ^(NSNotification *) {
            applyLook();
            fillLook();
            fillPrograms();
        });
        // Settings' Map Display page changed the look (a change named as another's, settings::From): drawn at once, as its control did
        // beside the Map, a popup's (a number) and Reset's with the programs' swatches. The Map's own changes are drawn where it makes
        // them.
        ui::observe(ADIFSettingChangedNotification, nil, nil, ^(NSNotification *note) {
            if (!note.object || note.object == mw.view || !settings::changedOf(note, settings::Owner::mapDisplay)) return;
            bool reset = [note.userInfo[ADIFSettingMadeByKey] unsignedIntValue] & settings::kResets, popup = false;
            for (const settings::Spec *s : settings::changes(note)) popup |= s->type == settings::Type::number;
            applyLook();
            if (reset) fillPrograms();
            fillLook();
            if (popup && !reset) fillPrograms();  // program swatches follow the palette
        });
        mw.spotsObserver = ui::observe(ADIFSpotsChangedNotification, nil, nil, ^(NSNotification *) { refreshSpots(); });
        void (^closed)(NSNotification *) = ^(NSNotification *) {
            [mw.view putAwayGesture];
            spotfeeds::setWanted(false);
            solar::setWanted(false, false);
            [mw.beaconTimer invalidate];
            mw.beaconTimer = nil;
        };
        mw.closeObserver = ui::observe(NSWindowWillCloseNotification, mw.window, nil, closed);
        ui::observe(ADIFPanelClosedInConsoleNotification, mw.host, nil, closed);  // its frame closed by the console: as its window's closing
        mw.solarObserver = ui::observeOnMain(ADIFSolarChangedNotification, nil, nil, ^(NSNotification *) {
            fillSolarTile();
            fillBandConditions();
            if (mw.solarPopover.shown) showSolarPopover();
            [mw.view markChanges:mapview::kChangeClock];  // the aurora, its legend
        });
    }
    if (!mw.sunTimer)
        mw.sunTimer = ui::every(60, nil, ^(NSTimer *) {
            ADIFMapLook st = mw.view.look;
            if (mapShown() && (st.dayNight || st.greyLine) && st.sunTime == 0)
                [mw.view markChanges:mapview::kChangeClock];  // the sun's place: the sky's layer and the legend's time
            // Spots age: their filter, fading and labels follow.
            if (mapShown() && st[kLayerSpots].show) refreshSpots();
            else if (mapShown()) showSituation();  // the sun moves on
        });
    refresh();
    [mw.host show];
    if (!mw.splitsRestored) {  // the dividers where they were left: the sidebar's and the selected panel's widths, the list's height
        [mw.window layoutIfNeeded];  // its own window's: in the console none of its content, which the console lays out after
        for (int i = 0; i < 3; ++i)
            if (paneWanted(i)) restorePane(i);
        mw.splitsRestored = true;
    }
    makeFirstResponder(mw.view);
    refreshSpots();  // the feeds start once the window shows
    updatePropagation();
}

}  // namespace map
