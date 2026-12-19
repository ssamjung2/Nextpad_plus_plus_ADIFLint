// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks on parks and the list: POTA's park list downloaded in Settings (its counts as the Mac's region writes
// them), Start Activation finding a park by name, the parks hunted and activated, the parks in your location; the list under the map
// (DXCC Progress and flags, Issues, the toolbar's Find, the parks nearest a grid with a search and a distance limit, contacts, spots);
// Map Display's spotlight; park outlines from a stand-in Overpass and PAD-US; many parks as dots.
//
// Never:    the network: the park list and the outlines come from the lookup fixtures and folders of the run's own
//           (ADIFLINT_FAKE_LOOKUP_DIR, put back after each).

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

void showBox(double w, double s, double e, double n) {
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

NSString *hoverText() { return ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.hover")).stringValue; }

#pragma mark - POTA

void pota() {
    // POTA: the overlay needs POTA's park list, which Settings downloads when asked; then a pin
    // at each park hunted (W2CD's US-1234) or activated, at the park itself, and a ring at each other.
    NSButton *potaBox = mapBox(@"overlay", @"pota"), *potaShow = mapBox(@"show", @"pota");
    NSButton *potaLabels = mapBox(@"labels", @"pota");
    CHECK(potaBox && potaLabels && potaShow && potaBox != potaLabels && potaBox.state == NSControlStateValueOff &&
              potaShow.state == NSControlStateValueOn && potaLabels.enabled,
          "POTA: Show (the parks you worked) starts on, Overlay (the rest) off");
    setBox(potaBox, true);
    CHECK(potaLabels.enabled && [labelContaining(mapw.contentView, @"POTA:") hasPrefix:@"POTA: download POTA's park list first"],
          "POTA without the park list says where to get it: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
    run("Settings...");
    NSWindow *psw = settingsWindow();
    openSettingsGroup(psw, @"settings.pota");
    NSView *potaSection = psw ? viewWithIdentifier(psw.contentView, @"settings.pota") : nil;
    CHECK(potaSection && [labelContaining(potaSection, @"Not installed") length] && infoButtonIn(potaSection) != nil,
          "Settings: POTA Parks, not installed, explained with an i");
    auto downloadParks = [&](NSString *expect) {
        [(findButton(potaSection, @"Download") ?: findButton(potaSection, @"Update")) performClick:nil];
        waitUntil([&] { return [labelContaining(potaSection, expect) length] > 0; });
        NSString *status = labelContaining(potaSection, @"active)");
        return std::string(status ? status.UTF8String : "");
    };
    std::string potaStatus = downloadParks(@"7 parks");
    CHECK(potaStatus.find("7 parks (6 active), downloaded") == 0 &&
              [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-pota-parks.csv"]],
          "POTA's park list downloaded (the test file's 7 parks) into the config folder: %s", potaStatus.c_str());
    doneWithSettings();
    {  // Start Activation finds a park by name as you type; choosing one puts its reference after those before it
        run("Start Activation...");
        NSWindow *aw = windowTitled(@"Start Activation");
        NSComboBox *refs = aw ? (NSComboBox *)viewWithIdentifier(aw.contentView, @"activation.refs") : nil;
        NSString *was = refs.stringValue;
        auto type = [&](NSString *text) {
            refs.stringValue = text;
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:refs];
            pump(0.05);
            return [refs.dataSource numberOfItemsInComboBox:refs];
        };
        auto item = [&](NSInteger i) { return (NSString *)[refs.dataSource comboBox:refs objectValueForItemAtIndex:i]; };
        NSInteger all = type(@"test park");
        NSString *last = all ? item(all - 1) : @"";
        NSString *completed = [refs.dataSource comboBox:refs completedString:@"us-200"];
        NSInteger north = type(@"US-7929, north");
        NSString *first = north ? item(0) : @"";
        [refs selectItemAtIndex:0];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSComboBoxSelectionDidChangeNotification object:refs];
        pump(0.1);
        CHECK(refs && all == 7 && [last hasPrefix:@"US-2003  Test Park Closed"] && [last hasSuffix:@"(inactive)"] && north == 1 &&
                  [first isEqualToString:@"US-2001  Test Park North (US-NJ)"] && [refs.stringValue isEqualToString:@"US-7929,US-2001"] &&
                  [completed isEqualToString:@"US-2001"],
              "a park by name as you type: %ld for \"test park\" (the closed one last: %s), %s chosen: %s; \"us-200\" completes to %s",
              (long)all, last.UTF8String, first.UTF8String, refs.stringValue.UTF8String, completed.UTF8String);
        type(was);
        [aw orderOut:nil];
    }
    std::string mapDoc = H.doc;  // and an activation of US-2004
    H.doc += "<CALL:5>W9ACT <QSO_DATE:8>20261010 <TIME_ON:4>1300 <BAND:3>40m <MODE:2>CW <MY_POTA_REF:7>US-2004 <EOR>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("Map & Explorer...");
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-pota-world");
    showBox(-75.6, 40.2, -73.8, 41.5);
    NSPoint hunted = pointFor(-74.40, 40.70);  // its badge, at the park
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, hunted, 0)];
    CHECK([labelContaining(mapw.contentView, @"US-1234") hasPrefix:@"POTA US-1234 Test Park Hunted (US-NJ): hunted, 1 QSO (W2CD)."],
          "hovering a hunted park's badge: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, hunted, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, hunted, 1)];
    CHECK([qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"W2CD"],
          "a click on the park's badge lists its QSO");
    // POTA parks in: the parks you haven't worked show only in your station's location at first
    // (EN52wa: US-IL), so New Jersey's are hidden; then a location and one of its counties, then everywhere.
    NSString *(^mapStatusText)(void) = ^NSString * { return ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.status")).stringValue; };
    auto anyWindowView = [&](NSString *ident) -> NSView * {
        for (NSWindow *w in NSApp.windows)
            if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
        return nil;
    };
    {
        NSButton *placesButton = (NSButton *)anyWindowView(@"map.parkplaces.open");  // a row of More Filters
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.60, 41.05), 0)];
        CHECK([placesButton.title isEqualToString:@"US-IL\u2026"] && ![hoverText() containsString:@"US-2001"],
              "POTA parks in: your station's location at first (%s); a New Jersey park not worked is hidden: %s", placesButton.title.UTF8String,
              hoverText().UTF8String);
        [placesButton.window orderFront:nil];  // its popover opens from the button, in the window that has it
        [placesButton performClick:nil];
        pump(0.2);
        NSTokenField *locations = (NSTokenField *)anyWindowView(@"map.parkplaces.locations");
        NSTokenField *counties = (NSTokenField *)anyWindowView(@"map.parkplaces.counties");
        NSButton *homeButton = (NSButton *)anyWindowView(@"map.parkplaces.home");
        CHECK(locations && counties && [locations.objectValue isEqual:@[ @"US-IL" ]] && [homeButton.title isEqualToString:@"Your Station's (US-IL)"],
              "the popover: the locations and the home button (%s)", homeButton.title.UTF8String);
        locations.objectValue = @[ @"us-nj" ];
        [locations sendAction:locations.action to:locations.target];
        counties.objectValue = @[ @"NJ,Sussex" ];
        [counties sendAction:counties.action to:counties.target];
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.60, 41.05), 0)];
        NSString *inSussex = hoverText();
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-75.20, 40.45), 0)];
        CHECK([placesButton.title isEqualToString:@"US-NJ, 1 county\u2026"] && [inSussex hasPrefix:@"POTA US-2001 Test Park North (US-NJ)"] &&
                  ![hoverText() containsString:@"US-2002"],
              "US-NJ, Sussex County: its park shows, Pennsylvania's doesn't (%s; %s)", placesButton.title.UTF8String, inSussex.UTF8String);
        [(NSButton *)anyWindowView(@"map.parkplaces.all") performClick:nil];
        CHECK([placesButton.title isEqualToString:@"everywhere\u2026"] && [locations.objectValue count] == 0 && [counties.objectValue count] == 0,
              "Everywhere: every park again (%s)", placesButton.title.UTF8String);
        [anyWindowView(@"map.parkplaces").window orderOut:nil];
        [placesButton.window orderOut:nil];
    }
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.60, 41.05), 0)];
    CHECK([labelContaining(mapw.contentView, @"US-2001") hasPrefix:@"POTA US-2001 Test Park North (US-NJ): not worked."],
          "hovering a park not worked: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.90, 40.80), 0)];
    CHECK(![labelContaining(mapw.contentView, @"US-2003") length], "an inactive park isn't drawn");
    {  // the guide's picture with the list's Parks: those in view, nearest first
        NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        kind.selectedSegment = 2;
        [kind sendAction:kind.action to:kind.target];
    }
    pump(0.3);  // the list of parks in view follows the view
    snapshot(mapw, "map-pota");
    showBox(-88.8, 41.7, -87.6, 42.5);
    NSPoint activated = pointFor(-88.20, 42.10);
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, activated, 0)];
    CHECK([labelContaining(mapw.contentView, @"US-2004") hasPrefix:@"POTA US-2004 Test Park Activated (US-IL): activated by you, 1 QSO."],
          "hovering a park you activated: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
    // The list under the map: the parks it marks, nearest first to the place chosen (here a grid square
    // typed); a click on a row chooses the park on the map, one on the map its row; a double-click zooms in.
    // Then the contacts in view, and the spots (none until the Spots layer shows).
    {
        NSView *panel = viewWithIdentifier(mapw.contentView, @"map.list");
        NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
        NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        NSPopUpButton *from = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.list.from");
        NSTextField *grid = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.grid");
        NSSegmentedControl *units = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.units");
        NSButton *toggle = (NSButton *)mapControl(@"map.list.toggle");
        NSTextField *title = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.title");
        NSTextField *hint = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.hint");
        kind.selectedSegment = 2;  // Parks
        [kind sendAction:kind.action to:kind.target];
        CHECK(panel && !panel.hidden && toggle.state == NSControlStateValueOn && rowsTable && kind.segmentCount == 7 && from && grid && units &&
                  [[kind labelForSegment:4] hasPrefix:@"Recent ("] && [[kind labelForSegment:5] hasPrefix:@"Issues ("] &&
                  [[kind labelForSegment:6] hasPrefix:@"DXCC ("],
              "the list under the map shows: Selected, Contacts, Parks, Spots, Recent, Issues, DXCC (%s, %s)", [kind labelForSegment:5].UTF8String,
              [kind labelForSegment:6].UTF8String);
        {  // DXCC Progress: the entities worked, by band and mode (● confirmed, ○ worked); Issues: Check Log's problems in
           // the QSOs shown, a double-click on one going to it in the log.
            auto showKind = [&](NSInteger k) {
                kind.selectedSegment = k;
                [kind sendAction:kind.action to:kind.target];
                pump(0.3);
            };
            {  // flags: before a QSO's country (the UN's for 4U1UN, added for this; none for the Order of Malta) and in the
               // selected panel's title; off in Map Display
                std::string savedDoc = H.doc;
                H.doc += "<CALL:5>4U1UN <QSO_DATE:8>20261010 <TIME_ON:4>1300 <BAND:3>20m <MODE:2>CW <DXCC:3>289 <EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.5);
                showKind(4);
                NSString *un = @"\U0001F1FA\U0001F1F3 ";
                NSInteger unRow = -1, maltaRow = -1;
                for (NSInteger row = 0; row < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++row) {
                    if ([cell(rowsTable, row, @"call") isEqualToString:@"4U1UN"]) unRow = row;
                    if ([cell(rowsTable, row, @"call") isEqualToString:@"1A0C"]) maltaRow = row;
                }
                NSString *unCountry = unRow >= 0 ? cell(rowsTable, unRow, @"country") : @"";
                bool malta = maltaRow >= 0 && [cell(rowsTable, maltaRow, @"country") isEqualToString:@"Sov Mil Order of Malta"];
                showKind(6);  // DXCC: the entity's row, chosen, names it with its flag over the selected panel
                NSInteger entityRow = -1;
                for (NSInteger row = 0; row < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++row)
                    if ([cell(rowsTable, row, @"entity") hasPrefix:[un stringByAppendingString:@"United Nations"]]) entityRow = row;
                [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)std::max<NSInteger>(entityRow, 0)] byExtendingSelection:NO];
                [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                                object:rowsTable]];
                NSString *titled = entityRow >= 0 ? ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue : @"";
                bool off = mapDisplaySet(@"flags", false);
                closeMapDisplay();
                showKind(4);
                NSString *plain = unRow >= 0 ? cell(rowsTable, unRow, @"country") : @"";
                mapDisplaySet(@"flags", true);
                closeMapDisplay();
                CHECK([unCountry hasPrefix:un] && malta && [titled hasPrefix:un] && off && plain.length && ![plain hasPrefix:un],
                      "flags: the UN's before 4U1UN's country (%s), none for SMOM (%d), in the title (%s); off in Style Options (%s)",
                      unCountry.UTF8String, malta, titled.UTF8String, plain.UTF8String);
                H.doc = savedDoc;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                pump(0.5);
            }
            showKind(6);
            NSInteger entities = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
            bool slots = entities == 1 && [cell(rowsTable, 0, @"entity") isEqualToString:@"Sov Mil Order of Malta"] &&
                         [cell(rowsTable, 0, @"b20m") isEqualToString:@"\u25CF"] && [cell(rowsTable, 0, @"cw") isEqualToString:@"\u25CF"] &&
                         cell(rowsTable, 0, @"b40m").length == 0 && [[kind labelForSegment:6] isEqualToString:@"DXCC (1)"];
            [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                            object:rowsTable]];
            NSString *chosenTitle = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
            CHECK(slots && [chosenTitle hasPrefix:@"Sov Mil Order of Malta"] && kind.selectedSegment == 6,
                  "DXCC Progress: %ld entity, 20m and CW confirmed, chosen on the map (%s)", (long)entities, chosenTitle.UTF8String);
            {  // The toolbar's Find: a call found chooses its QSOs (1A0C, without a grid: its entity on the map); a grid square
               // and the rest in its menu.
                NSSearchField *find = (NSSearchField *)mapControl(@"map.find");
                find.stringValue = @"1a0c";
                [find sendAction:find.action to:find.target];
                pump(0.3);
                bool callFound = kind.selectedSegment == 0 && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1 &&
                                 [cell(rowsTable, 0, @"call") isEqualToString:@"1A0C"] &&
                                 [((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue hasPrefix:@"Sov Mil Order"];
                NSButton *backButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.list.back");
                bool backShown = !backButton.hidden && [backButton.title isEqualToString:@"\u2190 Back to DXCC"];
                [backButton performClick:nil];
                pump(0.2);
                CHECK(backShown && kind.selectedSegment == 6 && backButton.hidden, "a click choosing QSOs switched the list: Back to DXCC (%s)",
                      backButton.title.UTF8String);
                find.stringValue = @"EN52";
                [find.menu.delegate menuNeedsUpdate:find.menu];
                NSString *first = find.menu.numberOfItems ? [find.menu itemAtIndex:0].title : @"";
                find.stringValue = @"";
                CHECK(find && callFound && [first isEqualToString:@"Grid square EN52"], "the search: 1A0C's QSO chosen (%d); EN52 offers %s",
                      callFound, first.UTF8String);
                showKind(5);
            }
            std::string was = H.doc;
            H.doc += "<CALL:5>K1BAD<QSO_DATE:8>20261341<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            showKind(5);
            NSInteger bad = -1;
            for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                if ([cell(rowsTable, k, @"call") isEqualToString:@"K1BAD"] && [cell(rowsTable, k, @"field") isEqualToString:@"QSO_DATE"]) bad = k;
            NSString *problem = bad >= 0 ? cell(rowsTable, bad, @"problem") : @"";
            if (bad >= 0) {
                [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)bad] byExtendingSelection:NO];
                H.pos = 0;
                [NSApp sendAction:rowsTable.doubleAction to:rowsTable.target from:rowsTable];
                pump(0.2);
            }
            size_t record = H.doc.find("<CALL:5>K1BAD");
            CHECK(bad >= 0 && problem.length > 0 && [[kind labelForSegment:5] hasPrefix:@"Issues ("] && H.pos >= (intptr_t)record,
                  "Issues: K1BAD's QSO_DATE (%s); a double-click goes to it (%ld, the record at %zu)", problem.UTF8String, (long)H.pos, record);
            H.doc = was;
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            showKind(2);  // Parks again
        }
        showBox(-75.6, 40.2, -73.8, 41.5);
        [from selectItemAtIndex:2];
        [from sendAction:from.action to:from.target];
        grid.stringValue = @"FN20sq";
        [grid sendAction:grid.action to:grid.target];
        units.selectedSegment = 1;
        [units sendAction:units.action to:units.target];
        pump(0.3);
        auto column = [&](NSString *ident) {
            std::string out;
            for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r)
                out += (out.empty() ? "" : " ") + std::string(cell(rowsTable, r, ident).UTF8String);
            return out;
        };
        CHECK(column(@"ref") == "US-1234 US-2001 US-2002 US-2006" && [title.stringValue isEqualToString:@"Parks in View (4)"] && !grid.hidden &&
                  [cell(rowsTable, 0, @"name") isEqualToString:@"Test Park Hunted"] && [cell(rowsTable, 1, @"distance") isEqualToString:@"42 km"] &&
                  [cell(rowsTable, 1, @"bearing") hasSuffix:@"°"],
              "the parks in view, nearest FN20sq first (not the inactive one): %s; %s, %s %s", column(@"ref").c_str(), title.stringValue.UTF8String,
              cell(rowsTable, 1, @"distance").UTF8String, cell(rowsTable, 1, @"bearing").UTF8String);
        units.selectedSegment = 0;
        [units sendAction:units.action to:units.target];
        CHECK([cell(rowsTable, 1, @"distance") isEqualToString:@"26 mi"], "in miles: %s", cell(rowsTable, 1, @"distance").UTF8String);
        // The search and the distance limit narrow the list (and say so); cleared, every park again.
        NSSearchField *search = (NSSearchField *)viewWithIdentifier(mapw.contentView, @"map.list.search");
        NSPopUpButton *within = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.list.within");
        search.stringValue = @"north";
        [search sendAction:search.action to:search.target];
        CHECK(column(@"ref") == "US-2001" && [hint.stringValue hasPrefix:@"1 of 4 matches the search and distance."],
              "the search keeps the parks it finds: %s (%s)", column(@"ref").c_str(), hint.stringValue.UTF8String);
        search.stringValue = @"";
        [search sendAction:search.action to:search.target];
        [within selectItemWithTag:50];  // in miles here: 50 mi, about 80 km
        [within sendAction:within.action to:within.target];
        std::string near50mi = column(@"ref");
        units.selectedSegment = 1;
        [units sendAction:units.action to:units.target];
        CHECK(near50mi == "US-1234 US-2001 US-2002 US-2006" && column(@"ref") == "US-1234 US-2001" &&
                  [within.titleOfSelectedItem isEqualToString:@"Within 50 km"],
              "the distance limit, in the units chosen: within 50 mi %s; within 50 km %s", near50mi.c_str(), column(@"ref").c_str());
        [within selectItemAtIndex:0];
        [within sendAction:within.action to:within.target];
        units.selectedSegment = 0;
        units.selectedSegment = 1;
        [units sendAction:units.action to:units.target];
        [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        CHECK([mapStatusText() hasPrefix:@"POTA US-2001 Test Park North (US-NJ): not worked."] &&
                  [((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue
                      isEqualToString:@"US-2001  Test Park North"],
              "a row chosen: the park chosen on the map, titled in the contact panel: %s", mapStatusText().UTF8String);
        // Its halo, and Map Display's spotlight: away from the park the map dims.
        NSPoint farAway = pointFor(-75.8, 40.1);  // in FN20, a worked square, its colour away from the park
        NSColor *unlit = colourAt(mapImage(), farAway);
        CHECK(mapDisplaySet(@"spotlight", true), "Style Options: Spotlight what's chosen");
        NSColor *dimmed = colourAt(mapImage(), farAway);
        double faded = std::fabs(dimmed.redComponent - unlit.redComponent) + std::fabs(dimmed.greenComponent - unlit.greenComponent) +
                       std::fabs(dimmed.blueComponent - unlit.blueComponent);
        CHECK(faded > 0.2, "the spotlight fades the rest of the map toward its background (%.2f apart)", faded);
        snapshot(mapw, "map-spotlight");
        mapDisplaySet(@"spotlight", false);
        closeMapDisplay();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(-74.40, 40.70), 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(-74.40, 40.70), 1)];
        CHECK(rowsTable.selectedRow == 0, "a park clicked on the map: its row chosen (%ld)", (long)rowsTable.selectedRow);
        // Contacts in view: W2CD (FN20) and K1AB (FN31pr), nearest FN20sq first; K1AB's row chooses its square.
        kind.selectedSegment = 1;
        [kind sendAction:kind.action to:kind.target];
        CHECK([title.stringValue isEqualToString:@"Contacts in View (2)"] && column(@"call") == "W2CD K1AB" &&
                  [cell(rowsTable, 0, @"band") isEqualToString:@"20m"] && [rowsTable.tableColumns[1].title isEqualToString:@"Call"],
              "Contacts: the QSOs in view, nearest first (%s: %s)", title.stringValue.UTF8String, column(@"call").c_str());
        snapshot(mapw, "map-list-contacts");
        [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        NSInteger stays = kind.selectedSegment;
        kind.selectedSegment = 0;  // Selected: the square's QSOs
        [kind sendAction:kind.action to:kind.target];
        CHECK(stays == 1 && [mapStatusText() hasPrefix:@"FN31: 1 QSO, confirmed (K1AB)"] &&
                  [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1 && [cell(rowsTable, 0, @"call") isEqualToString:@"K1AB"] &&
                  [title.stringValue isEqualToString:@"Selected (1)"],
              "a contact chosen (the list staying on Contacts): its square on the map, its QSO under Selected (%s)", mapStatusText().UTF8String);
        kind.selectedSegment = 3;
        [kind sendAction:kind.action to:kind.target];
        CHECK([title.stringValue isEqualToString:@"Spots in View (0)"] && [hint.stringValue hasPrefix:@"Tick the Spots layer's Show"],
              "Spots: none until the Spots layer shows (%s)", hint.stringValue.UTF8String);
        snapshot(mapw, "map-list-spots-off");
        kind.selectedSegment = 2;
        [kind sendAction:kind.action to:kind.target];
        [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        double before = std::atof(zoomShown().c_str());
        [NSApp sendAction:rowsTable.doubleAction to:rowsTable.target from:rowsTable];
        pump(0.3);
        CHECK(std::atof(zoomShown().c_str()) >= 300 && before < 100 && [mapStatusText() hasPrefix:@"POTA US-2001"] && rowsTable.selectedRow == 0 &&
                  [title.stringValue isEqualToString:@"Parks in View (1)"],
              "a double-click zooms to the park (%s, was %.0f): %s; %s", zoomShown().c_str(), before, title.stringValue.UTF8String,
              mapStatusText().UTF8String);
        snapshot(mapw, "map-pota-park");
        CGFloat low = mapView.frame.size.height;
        [toggle performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(panel.hidden && mapView.frame.size.height > low + 100, "List hides the list and the map takes the room (%.0f to %.0f)", low,
              mapView.frame.size.height);
        [toggle performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(!panel.hidden && overlaps(mapw.contentView) == 0, "and shows it again; nothing overlaps (%d)", overlaps(mapw.contentView));
        [from selectItemAtIndex:0];
        [from sendAction:from.action to:from.target];
    }
    // Park outlines (Settings → Reference Data): US-NJ from a stand-in Overpass (US-2001's area) and PAD-US
    // ("Test Park Hunted", matched to US-1234 by name and place); US-2006 gets none.
    {
        NSString *outDir = [tmp stringByAppendingPathComponent:@"outline-fixtures"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[outDir stringByAppendingPathComponent:@"outlines"] withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        NSString *overpass = @"{\"version\":0.6,\"elements\":[{\"type\":\"way\",\"id\":1,\"geometry\":[{\"lat\":41.03,\"lon\":-74.63},"
                             @"{\"lat\":41.03,\"lon\":-74.57},{\"lat\":41.08,\"lon\":-74.57},{\"lat\":41.08,\"lon\":-74.63},{\"lat\":41.03,\"lon\":-74.63}],"
                             @"\"tags\":{\"communication:amateur_radio:pota\":\"US-2001\",\"name\":\"North Woods\"}}]}";
        NSString *padus = @"{\"features\":[{\"attributes\":{\"Unit_Nm\":\"Test Park Hunted\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":"
                          @"[[[-74.43,40.68],[-74.37,40.68],[-74.37,40.73],[-74.43,40.73],[-74.43,40.68]]]}},"
                          @"{\"attributes\":{\"Unit_Nm\":\"Test Park Hunted\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":"
                          @"[[[-80.0,30.0],[-79.9,30.0],[-79.9,30.1],[-80.0,30.0]]]}}]}";
        [overpass writeToFile:[outDir stringByAppendingPathComponent:@"outlines/interpreter"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [padus writeToFile:[outDir stringByAppendingPathComponent:@"outlines/query"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        std::string fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", outDir.UTF8String, 1);
        run("Settings...");
        openSettingsGroup(psw, @"settings.outlines");  // its parts shown, as Manage... shows them
        NSComboBox *where = (NSComboBox *)viewWithIdentifier(psw.contentView, @"settings.outlines.location");
        NSTextField *outlinesStatus = (NSTextField *)viewWithIdentifier(psw.contentView, @"settings.outlines.status");
        NSTextField *outlinesSummary = (NSTextField *)viewWithIdentifier(psw.contentView, @"settings.outlines.summary");
        CHECK(where && [where indexOfItemWithObjectValue:@"US-NJ"] != NSNotFound && [where indexOfItemWithObjectValue:@"US-IL"] != NSNotFound &&
                  [outlinesSummary.stringValue isEqualToString:@"None downloaded."] &&
                  labelContaining(psw.contentView, @"No park outlines downloaded yet") != nil,
              "Settings: Park Outlines offers the park list's locations; none downloaded (%s)", outlinesSummary.stringValue.UTF8String);
        where.stringValue = @"US-IL";
        [where sendAction:where.action to:where.target];
        CHECK([outlinesStatus.stringValue isEqualToString:@"US-IL: 1 park; not downloaded."], "a location chosen: its parks, not downloaded (%s)",
              outlinesStatus.stringValue.UTF8String);
        where.stringValue = @"us-nj";
        [(NSButton *)viewWithIdentifier(psw.contentView, @"settings.outlines.download") performClick:nil];
        waitUntil([&] { return [outlinesStatus.stringValue containsString:@"have an outline"]; });
        NSString *log = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:@"uploads.log"] encoding:NSUTF8StringEncoding
                                                     error:nil] ?: @"";
        CHECK([outlinesStatus.stringValue isEqualToString:@"US-NJ: 2 of 3 parks have an outline (OSM 1, PAD-US 1)."] &&
                  [log containsString:@"OUTLINES POST https://overpass-api.de/api/interpreter data=%5Bout%3Ajson%5D"] &&
                  [log containsString:@"OUTLINES POST https://edits.nationalmap.gov/arcgis/rest/services/PAD-US/PAD_US_4_1/MapServer/0/query "] &&
                  [log containsString:@"where=State_Nm%3D%27NJ%27%20AND%20%28UPPER%28Unit_Nm%29%20LIKE%20%27%25TEST%25HUNTED%25%27"] &&
                  [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"parks/US-NJ.outlines"]],
              "US-NJ's outlines: OSM's for US-2001, PAD-US's matched for US-1234, saved (%s)", outlinesStatus.stringValue.UTF8String);
        CHECK([labelContaining(psw.contentView, @"2 of 3 parks have an outline") length] > 0 &&
                  viewWithIdentifier(psw.contentView, @"settings.outlines.remove") != nil &&
                  [outlinesSummary.stringValue hasPrefix:@"1 location, "] &&
                  [outlinesSummary.stringValue hasSuffix:@": 2 of 3 parks have an outline (67%)."],
              "a card for the location, summed up: %s", outlinesSummary.stringValue.UTF8String);
        [where sendAction:where.action to:where.target];
        CHECK([outlinesStatus.stringValue hasPrefix:@"US-NJ: 2 of 3 parks have an outline (OSM 1, PAD-US 1), downloaded 20"] &&
                  [where.stringValue isEqualToString:@"US-NJ"] &&
                  [outlinesStatus.stringValue hasSuffix:@". Download again to update."],
              "the location chosen again: what it has, and when (%s)", outlinesStatus.stringValue.UTF8String);
        [potaSection scrollRectToVisible:potaSection.bounds];
        [psw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(potaSection) == 0, "Settings: POTA Parks with outlines downloaded does not overlap (%d)", overlaps(potaSection));
        snapshot(psw, "settings-pota-outlines");
        doneWithSettings();
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
        showBox(-75.6, 40.2, -73.8, 41.5);
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.585, 41.072), 0)];  // in US-2001's area, away from its ring
        CHECK([hoverText() hasPrefix:@"POTA US-2001"] && [hoverText() containsString:@"not worked. Outline: OSM."],
              "inside a park's outline: the park, and where its outline is from (%s)", hoverText().UTF8String);
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.375, 40.684), 0)];  // in US-1234's matched outline
        CHECK([hoverText() hasPrefix:@"POTA US-1234"] && [hoverText() containsString:@"Outline: PAD-US, matched by name: Test Park Hunted."],
              "inside a matched outline: said so (%s)", hoverText().UTF8String);
        snapshot(mapw, "map-pota-outlines");
        showBox(-74.72, 40.62, -74.28, 41.12);  // a region's fit stops at about 8 degrees: zoom in from there
        for (int k = 0; k < 5; ++k) [findButton(mapw.contentView, @"+") performClick:nil];
        snapshot(mapw, "map-pota-outlines-near");
        // Map Display: outline only. US-2001's outline, big enough at this zoom, is drawn without its badge (the
        // badge's pale disc beside its tree gone); the pointer still finds the park in it.
        {
            NSPoint parkAt = pointFor(-74.60, 41.05);
            NSPoint onDisc = NSMakePoint(parkAt.x + 0.5 * 9, parkAt.y + 0.5 * 9);  // on the disc, off the tree and the ring
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(-74.70, 40.75), 1)];  // a square chosen: no halo near the park
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(-74.70, 40.75), 1)];
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.70, 40.75), 0)];  // the pointer away: no hover ring
            auto pale = [&]() {
                NSColor *c = colourAt(mapImage(), onDisc);
                return c.redComponent > 0.8 && c.redComponent - c.blueComponent > 0.06;
            };
            bool badge = pale();
            CHECK(mapDisplayPick(@"parkoutlines", @"Outline only"), "Style Options: Parks with an outline: Outline only");
            bool gone = !pale();
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, parkAt, 0)];
            CHECK(badge && gone && [hoverText() hasPrefix:@"POTA US-2001 Test Park North (US-NJ): not worked."],
                  "outline only: the badge gone (it was %s), the park found in its outline: %s", badge ? "there" : "missing",
                  hoverText().UTF8String);
            snapshot(mapw, "map-pota-outline-only");
            CHECK(mapDisplayPick(@"parkoutlines", @"Badge and outline"), "and back to a badge on the outline");
            closeMapDisplay();
        }
        NSString *credit = [mapView performSelector:@selector(creditLine)];
        CHECK([credit isEqualToString:@"© OpenStreetMap contributors · PAD-US 4.1 (USGS)"], "the outlines' sources credited: %s",
              credit.UTF8String);
        run("Settings...");
        [(NSButton *)viewWithIdentifier(psw.contentView, @"settings.outlines.remove") performClick:nil];
        CHECK(![[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"parks/US-NJ.outlines"]] &&
                  [outlinesSummary.stringValue isEqualToString:@"None downloaded."],
              "Remove: the location's card is gone");
        doneWithSettings();
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.585, 41.072), 0)];
        CHECK(![labelContaining(mapw.contentView, @"Outline: OSM") length], "no outline once removed");
    }
    // Many parks: dots instead of rings, no counts, and each still found by the pointer.
    {
        NSString *many = [tmp stringByAppendingPathComponent:@"many-parks"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[many stringByAppendingPathComponent:@"pota"] withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        std::string csv = "\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\r\n";
        for (int i = 0; i < 3000; ++i) {
            char row[160];
            snprintf(row, sizeof row, "\"US-%04d\",\"Test Park %d\",\"1\",\"291\",\"US-WI\",\"%.3f\",\"%.3f\",\"\"\r\n", 5000 + i, i,
                     44.2 + (i % 60) * 0.01, -89.8 + (i / 60) * 0.01);
            csv += row;
        }
        [@(csv.c_str()) writeToFile:[many stringByAppendingPathComponent:@"pota/all_parks_ext.csv"] atomically:YES encoding:NSUTF8StringEncoding
                              error:nil];
        std::string fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", many.UTF8String, 1);
        run("Settings...");
        std::string manyStatus = downloadParks(@"3,000 parks");
        setenv("ADIFLINT_TEST_REGION", "de_DE", 1);  // as a Mac set to Germany's region
        std::string regionStatus = downloadParks(@"3.000 parks");
        setenv("ADIFLINT_TEST_REGION", "en_US", 1);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
        doneWithSettings();
        CHECK(manyStatus.find("3,000 parks (3,000 active)") == 0, "a list of 3,000 parks: %s", manyStatus.c_str());
        CHECK(regionStatus.find("3.000 parks (3.000 active)") == 0, "its counts as the Mac's region writes them (Germany's): %s",
              regionStatus.c_str());
        [findButton(mapw.contentView, @"World") performClick:nil];
        showBox(-89.9, 44.1, -89.2, 44.9);
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-89.8, 44.2), 0)];  // US-5000, the first test park
        CHECK([labelContaining(mapw.contentView, @"US-5000") hasPrefix:@"POTA US-5000 Test Park 0 (US-WI): not worked."] &&
                  ![labelContaining(mapw.contentView, @"not worked here") length],
              "3,000 parks in view: dots, no counts, each found by the pointer: %s", labelWithLines(mapw.contentView, 3).UTF8String);
        [findButton(mapw.contentView, @"World") performClick:nil];
        snapshot(mapw, "map-pota-dots");
        run("Settings...");
        downloadParks(@"7 parks");  // back to the test file's parks
        doneWithSettings();
    }
    setBox(potaBox, false);
    H.doc = mapDoc;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
}

}  // namespace interactivemap
