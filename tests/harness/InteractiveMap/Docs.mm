// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's part that takes the documentation's screenshots (ADIFLINT_DOCS=1 with ADIFLINT_SNAPSHOT_DIR): the Map in each
// look the guide shows, the Log Table, Log Summary's charts and the Operating view, on the sample log. Two checks only (a click
// selects a square, terrain shows).
//
// Modes:    the full run, only with ADIFLINT_DOCS (nothing otherwise); ADIFLINT_DOCS_MAPDETAIL, a downloaded region for Map Detail's.
// See:      tools/docs-screenshots.sh.

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

#pragma mark - Screenshots

void docs() {
    if (getenv("ADIFLINT_DOCS")) {
        H.doc = demoLog();
        H.path = std::string(tmp.UTF8String) + "/sample.adi";
        notify(NPPN_BUFFERACTIVATED);
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        openPanel(@"map");
        if (NSSegmentedControl *wf = (NSSegmentedControl *)mapControl(@"map.workflow")) {  // History: the log
            wf.selectedSegment = 0;
            [wf sendAction:wf.action to:wf.target];
        }
        [mapView mouseExited:(NSEvent *_Nonnull)nil];  // the footer's hint, not the tests' last message
        if (NSTextField *spotsOf = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.spots.onlycall")) {  // the tests' station
            spotsOf.stringValue = @"";
            [spotsOf sendAction:spotsOf.action to:spotsOf.target];
        }
        auto box = [&](NSString *title, bool on) {
            // The layer boxes by their identifiers, named here by a title; any other box by its own title.
            NSDictionary *ids = @{@"Worked squares" : @"show.grid", @"DXCC" : @"show.countries", @"Parks" : @"show.pota",
                                  @"Worked states" : @"show.states",
                                  @"Grid squares" : @"overlay.grid", @"Countries" : @"overlay.countries", @"US states" : @"overlay.states",
                                  @"CQ zones" : @"overlay.cq", @"ITU zones" : @"overlay.itu", @"US counties" : @"overlay.counties",
                                  @"Cities" : @"overlay.cities", @"Contacts" : @"contacts", @"My station" : @"mine"};
            NSButton *b = ids[title] ? (NSButton *)viewWithIdentifier(mapw.contentView, [@"map." stringByAppendingString:ids[title]])
                                     : findButton(mapw.contentView, title);
            if (!b || (b.state == NSControlStateValueOn) == on) return;
            b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
            [b sendAction:b.action to:b.target];
        };
        auto lines = [&](bool on) { setBox(linesBox, on); };
        for (NSString *t in @[ @"Worked squares", @"DXCC", @"Parks", @"Grid squares", @"Countries", @"US states", @"CQ zones", @"ITU zones" ])
            box(t, false);
        box(@"Contacts", true), box(@"My station", true);
        pick(colour, @"Colour by band");
        pick(proj, [proj itemAtIndex:3].title);
        lines(true);
        mapDisplayPick(@"width", @"Thin");
        [findButton(mapw.contentView, @"World") performClick:nil];
        snapshot(mapw, "docs-map-globe");
        lines(false);
        box(@"Contacts", false), box(@"Worked squares", true), box(@"CQ zones", true);
        pick(proj, @"Equal Earth");
        [findButton(mapw.contentView, @"World") performClick:nil];
        snapshot(mapw, "docs-map-zones");
        box(@"CQ zones", false), box(@"Worked squares", false), box(@"Countries", true), box(@"Contacts", true);
        pick(proj, @"Mercator");
        menuAction(regionMenu, @"Europe");
        snapshot(mapw, "docs-map-europe");
        box(@"Countries", false), box(@"Contacts", false), box(@"Worked states", true);
        pick(colour, @"Colour by confirmation");
        pick(proj, @"Equirectangular");
        menuAction(regionMenu, @"North America");
        snapshot(mapw, "docs-map-states");
        {  // History's Quick View of US states, for the window's picture
            NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
            [views selectRowIndexes:[NSIndexSet indexSetWithIndex:4] byExtendingSelection:NO];
            menuAction(regionMenu, @"North America");
            NSScrollView *side = views.enclosingScrollView;  // the sidebar at its top: the Quick Views
            while (side && ![side.superview.identifier isEqualToString:@"map.sidebar"]) side = side.superview.enclosingScrollView;
            if (side) {
                [side.contentView scrollToPoint:NSZeroPoint];
                [side reflectScrolledClipView:side.contentView];
            }
            snapshot(mapw, "docs-map-history");
            [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            box(@"Worked states", true);
        }
        box(@"Worked states", false), box(@"US states", false), box(@"DXCC", true);
        [findButton(mapw.contentView, @"World") performClick:nil];
        snapshot(mapw, "docs-map-dxcc");
        pick(proj, [proj itemAtIndex:3].title);
        snapshot(mapw, "docs-map-dxcc-globe");
        // City level, Madison to Chicago: the 1:10m detail, counties and cities, a pin at each contact.
        box(@"DXCC", false), box(@"Contacts", true), box(@"US counties", true), box(@"Cities", true);
        pick(colour, @"Colour by band");
        pick(proj, @"Equirectangular");
        {
            double w = -90.6, s = 42.3, e = -87.4, n = 43.9;
            SEL sel = NSSelectorFromString(@"showWest:south:east:north:");
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
            inv.target = mapView;
            inv.selector = sel;
            [inv setArgument:&w atIndex:2];
            [inv setArgument:&s atIndex:3];
            [inv setArgument:&e atIndex:4];
            [inv setArgument:&n atIndex:5];
            [inv invoke];
        }
        snapshot(mapw, "docs-map-city");
        // Map Detail on real OpenStreetMap data, when given a downloaded region (it isn't in the repository): downtown Springfield,
        // Illinois, with the contacts there.
        if (const char *real = getenv("ADIFLINT_DOCS_MAPDETAIL")) {
            NSString *maps = [tmp stringByAppendingPathComponent:@"maps"],
                     *copy = [maps stringByAppendingPathComponent:@"Illinois z15 20261020.pmtiles"];
            [[NSFileManager defaultManager] createDirectoryAtPath:maps withIntermediateDirectories:YES attributes:nil error:nil];
            [[NSFileManager defaultManager] copyItemAtPath:@(real) toPath:copy error:nil];
            pump(0.2);
            box(@"US counties", false), box(@"Cities", false), box(@"Contacts", true);
            showBox(-89.68, 39.78, -89.62, 39.82);  // downtown Springfield, Illinois
            zoomMap(8);
            pump(0.2);
            snapshot(mapw, "docs-map-detail-town");
            zoomMap(4);
            snapshot(mapw, "docs-map-detail");
            showBox(-89.6600, 39.7950, -89.6480, 39.8020);  // the State Capitol, at street level
            zoomMap(16), zoomMap(16);
            snapshot(mapw, "docs-map-detail-streets");
            mapDisplayPick(@"palette", @"Light (for printing)");
            snapshot(mapw, "docs-map-detail-light");
            mapDisplayPick(@"palette", @"Night (red)");
            snapshot(mapw, "docs-map-detail-night");
            mapDisplayPick(@"palette", @"Standard");
            closeMapDisplay();
            [[NSFileManager defaultManager] removeItemAtPath:copy error:nil];
            pump(0.2);
        }
        box(@"US counties", false), box(@"Cities", false);
        mapDisplayPick(@"palette", @"Colour-blind safe");
        pick(proj, @"Equal Earth");
        [findButton(mapw.contentView, @"World") performClick:nil];
        snapshot(mapw, "docs-map-colour-blind");
        // Day and night with the grey line, at the time of a QSO in Tokyo's square (PM95). The spots hidden: a fixture's spot (JA1XYZ)
        // is in Tokyo, drawn over the square.
        mapDisplayPick(@"palette", @"Standard");
        box(@"Contacts", false), box(@"Worked squares", true);
        NSButton *spotsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
        bool spotsWereOn = spotsBox.state == NSControlStateValueOn;
        if (spotsWereOn) {
            spotsBox.state = NSControlStateValueOff;
            [spotsBox sendAction:spotsBox.action to:spotsBox.target];
        }
        [findButton(mapw.contentView, @"World") performClick:nil];
        {
            NSPoint at = pointFor(139.69, 35.68);
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
        }
        CHECK(labelContaining(mapw.contentView, @"PM95:") != nil, "docs: a click on PM95 selects it");
        mapDisplaySet(@"daynight", true), mapDisplaySet(@"greyline", true), mapDisplayPick(@"suntime", @"The selected QSO's time");
        snapshot(mapw, "docs-map-day-night");
        mapDisplayPick(@"suntime", @"Now"), mapDisplaySet(@"daynight", false), mapDisplaySet(@"greyline", false);
        box(@"Worked squares", false);
        if (spotsWereOn) {
            spotsBox.state = NSControlStateValueOn;
            [spotsBox sendAction:spotsBox.action to:spotsBox.target];
        }
        // Propagation: the beacons on the world map, space weather in the header (the fixtures' NOAA SWPC files).
        {
            NSButton *beaconsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.beacons");
            setBox(beaconsBox, true);
            [(NSButton *)mapControl(@"map.solar") performClick:nil];
            pump(0.2);
            for (NSWindow *w in NSApp.windows)
                if (NSButton *on = (NSButton *)viewWithIdentifier(w.contentView, @"map.solar.on")) setBox(on, true);
            pump(0.6);
            for (NSWindow *w in [NSApp.windows copy])
                if (viewWithIdentifier(w.contentView, @"map.solar.on")) [w orderOut:nil];
            pick(proj, @"Equirectangular");
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "docs-map-propagation");
            setBox(beaconsBox, false);
            [(NSButton *)mapControl(@"map.solar") performClick:nil];
            pump(0.2);
            for (NSWindow *w in NSApp.windows)
                if (NSButton *on = (NSButton *)viewWithIdentifier(w.contentView, @"map.solar.on")) setBox(on, false);
            for (NSWindow *w in [NSApp.windows copy])
                if (viewWithIdentifier(w.contentView, @"map.solar.on")) [w orderOut:nil];
        }
        // Terrain over the Alps.
        NSButton *terrainOn = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.terrain");
        NSPopUpButton *terrainHow = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.terrain.strength");
        [terrainHow selectItemWithTitle:@"Strong"];
        [terrainHow sendAction:terrainHow.action to:terrainHow.target];
        setBox(terrainOn, true);
        CHECK(terrainOn && terrainOn.state == NSControlStateValueOn, "docs: terrain");
        showBox(3, 42.5, 17, 49);
        snapshot(mapw, "docs-map-terrain");
        setBox(terrainOn, false);
        // Back to the defaults.
        mapDisplayPick(@"palette", @"Standard");
        mapDisplayPick(@"width", @"Medium");
        closeMapDisplay();
        pick(colour, @"Colour by confirmation");
        pick(proj, @"Equirectangular");
        box(@"Contacts", false);
        for (NSString *t in @[ @"Worked squares", @"DXCC", @"Parks", @"Grid squares" ]) box(t, true);
        [mapw orderOut:nil];
        openPanel(@"logtable");
        if (NSWindow *ltw = windowTitled(@"Log Table")) {
            // A row chosen, so the Details panel beside the table shows its fields (the filter bar over it, as it comes).
            if (NSTableView *lt = findTable(panelView(ltw))) [lt selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
            pump(0.4);
            [ltw.contentView layoutSubtreeIfNeeded];
            snapshot(ltw, "docs-log-table");
            [ltw orderOut:nil];
        }
        run("Log Summary...");  // its charts, on the sample log
        if (NSWindow *sumw = windowTitled(@"Log Summary")) {
            NSSegmentedControl *viewSwitch = (NSSegmentedControl *)viewWithIdentifier(sumw.contentView, @"summary.view");
            viewSwitch.selectedSegment = 1;
            [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
            pump(0.2);
            if (NSView *charts = viewWithIdentifier(sumw.contentView, @"summary.charts")) snapshotView(charts, "docs-summary-charts");
            viewSwitch.selectedSegment = 0;
            [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
            [sumw orderOut:nil];
        }
        // The Operating view on the sample log: Start Logging's layout (the Map over the log, New QSO beside), QSO Details split in
        // under New QSO and the Clocks under it, a call typed: the guide's and the README's picture.
        run("Start Logging");
        pump(0.5);
        if (NSWindow *console = windowIdentified(@"console.window")) {
            NSMenuItem *resetItem = nil;
            std::function<void(NSMenu *)> seekReset = [&](NSMenu *m) {
                for (NSMenuItem *mi in m.itemArray) {
                    if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"]) resetItem = mi;
                    if (mi.submenu) seekReset(mi.submenu);
                }
            };
            auto resetLayout = [&]() {
                resetItem = nil;
                seekReset(NSApp.mainMenu);
                if (resetItem) {
                    [resetItem.menu.delegate menuNeedsUpdate:resetItem.menu];
                    if (resetItem.enabled) [resetItem.menu performActionForItemAtIndex:[resetItem.menu indexOfItem:resetItem]];
                }
                pump(0.4);
            };
            resetLayout();  // as it comes
            [console setContentSize:NSMakeSize(1600, 1000)];
            auto frameOf = [&](NSWindow *w) -> NSView * {
                NSView *found = nil;
                std::function<void(NSView *)> seek = [&](NSView *v) {
                    if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"] && [panelView(w) isDescendantOf:v]) found = v;
                    for (NSView *k in v.subviews) seek(k);
                };
                seek(console.contentView);
                return found;
            };
            auto splitDown = [&](NSWindow *w, NSString *panel) {
                NSView *f = frameOf(w);
                NSPopUpButton *more = f ? (NSPopUpButton *)viewWithIdentifier(f, @"frame.actions") : nil;
                [more.menu.delegate menuNeedsUpdate:more.menu];
                for (NSMenuItem *mi in more.menu.itemArray)
                    if ([mi.identifier isEqualToString:@"frame.actions.splitdown"]) {
                        NSInteger at = [mi.submenu indexOfItemWithTitle:panel];
                        if (at >= 0) [mi.submenu performActionForItemAtIndex:at];
                    }
                pump(0.4);
            };
            NSWindow *qsoW = qsoWindow();
            splitDown(qsoW, @"QSO Details");
            NSWindow *detailsW = nil;
            for (NSWindow *w in NSApp.windows)
                if ([w.title isEqualToString:@"QSO Details"]) detailsW = w;
            if (detailsW) splitDown(detailsW, @"Clocks");
            qsoControl(qsoW, @"CALL").stringValue = @"DL2XYZ";
            qsoControl(qsoW, @"GRIDSQUARE").stringValue = @"JO62qm";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qsoW, @"CALL")];
            pump(1.2);
            [console.contentView layoutSubtreeIfNeeded];
            snapshot(console, "docs-operating-console");
            qsoControl(qsoW, @"CALL").stringValue = @"";
            qsoControl(qsoW, @"GRIDSQUARE").stringValue = @"";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qsoW, @"CALL")];
            resetLayout();
            [console performClose:nil];
            pump(0.3);
        }
    }
}

}  // namespace interactivemap
