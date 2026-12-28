// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Spots' checks: POTA's and WWFF's spots listed together, the selection kept through a refresh, a site that doesn't answer, a
// spot used in New QSO (its fields, its lookup line, its program's reference); the hunt (its ticks, Needed, kept in the settings),
// the band strip, the mode, the Needed column; the header naming the active log; the filters and buttons hidden, the ⓘ, the
// columns menu, Submode, the zone ticks.
//
// Never:    the network: the lookup fixtures answer (ADIFLINT_FAKE_LOOKUP_DIR; one check points it at a copy in the run's folder,
//           then back).

#import "Harness.h"
#import "Parts.h"

namespace activationsspots {

static NSInteger rowsOf(NSTableView *t) { return t ? [t.dataSource numberOfRowsInTableView:t] : -1; }

static NSInteger rowOf(NSTableView *t, NSString *call) {
    for (NSInteger r = 0; r < rowsOf(t); ++r)
        if ([cell(t, r, @"1") isEqualToString:call]) return r;
    return -1;
}

static std::string neededOf(NSTableView *t, NSString *call) {  // its Needed column ("NEW park", "today")
    NSInteger r = rowOf(t, call);
    return r < 0 ? "" : cell(t, r, @"5").UTF8String;
}

static void tick(NSButton *box, bool on) {
    if (!box) return;
    box.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [box sendAction:box.action to:box.target];
    pump(0.1);
}

static void segment(NSSegmentedControl *c, NSInteger i) {
    if (!c) return;
    c.selectedSegment = i;
    [c sendAction:c.action to:c.target];
    pump(0.1);
}

#pragma mark - The table's parts

static NSMenuItem *menuItemWith(NSMenu *menu, NSString *ident) {
    for (NSMenuItem *mi in menu.itemArray)
        if ([mi.identifier isEqualToString:ident]) return mi;
    return nil;
}

static void choose(NSMenuItem *mi) {
    if (mi.menu) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    pump(0.2);
}

static NSMenu *headerMenu(NSTableView *t) {  // as it opens
    NSMenu *m = t.headerView.menu;
    [m.delegate menuNeedsUpdate:m];
    return m;
}

static NSMenu *rowMenu(NSTableView *t) {  // as it opens from the keyboard, on the selection (VoiceOver's Show Menu)
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                windowNumber:t.window.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@""
                                   isARepeat:NO keyCode:0];
    [t willOpenMenu:t.menu withEvent:key];
    return t.menu;
}

static NSString *columnTitled(NSTableView *t, NSString *title) {  // its identifier; nil while it isn't shown
    for (NSTableColumn *c in t.tableColumns)
        if ([c.title isEqualToString:title]) return c.identifier;
    return nil;
}

static bool seen(NSView *v) { return v && !v.isHiddenOrHasHiddenAncestor; }

// The filters behind a button that counts those on while they are hidden (the search stays); the buttons behind Hide Buttons, in
// both menus; the ⓘ; the headings' menu choosing the columns, kept, and Reset Columns; Submode; the zone ticks and their columns.
static void tableParts(NSWindow *spw, NSTableView *spt) {
    NSView *v = spw.contentView;
    NSButton *filters = (NSButton *)viewWithIdentifier(v, @"spots.filters");
    NSView *help = viewWithIdentifier(v, @"spots.help");  // an ADIFInfoButton, its text read by key
    NSString *helpText = [help respondsToSelector:NSSelectorFromString(@"details")] ? [help valueForKey:@"details"] : @"";
    NSButton *pota = (NSButton *)viewWithIdentifier(v, @"spots.hunt.pota");
    std::function<NSSearchField *(NSView *)> searchIn = [&](NSView *in) -> NSSearchField * {
        if ([in isKindOfClass:NSSearchField.class]) return (NSSearchField *)in;
        for (NSView *s in in.subviews)
            if (NSSearchField *f = searchIn(s)) return f;
        return nil;
    };
    NSSearchField *search = searchIn(v);
    CHECK(filters && seen(pota) && [filters.title isEqualToString:@"Filters"] &&
              [NSStringFromClass(help.class) isEqualToString:@"ADIFInfoButton"] &&
              [helpText containsString:@"Double-click one"] && [helpText containsString:@"zone"],
          "Spots: the Filters button, the filters shown, and the info button holds the help (%s)", helpText.UTF8String);
    [filters performClick:nil];
    pump(0.2);
    CHECK(!seen(pota) && seen(search) && iniValue("spotsFiltersHidden") == "1", "Filters pressed: the filters hidden, the search kept (%s)",
          iniValue("spotsFiltersHidden").c_str());
    tick(pota, true);
    CHECK([filters.title isEqualToString:@"Filters (1)"], "the filters hidden: the button counts those on (%s)", filters.title.UTF8String);
    tick(pota, false);
    CHECK([filters.title isEqualToString:@"Filters"], "none on: no count (%s)", filters.title.UTF8String);
    NSMenuItem *showFilters = menuItemWith(rowMenu(spt), @"pane.filters.item");
    CHECK(showFilters && [showFilters.title isEqualToString:@"Show Filters"], "the rows' menu offers Show Filters (%s)",
          showFilters.title.UTF8String);
    choose(showFilters);
    CHECK(seen(pota) && iniValue("spotsFiltersHidden") != "1", "Show Filters: shown again");

    // The buttons: Hide Buttons in the headings' menu; their commands stay in the rows' menu.
    NSButton *use = findButton(v, @"Use in New QSO");
    NSMenuItem *hide = menuItemWith(headerMenu(spt), @"pane.buttons");
    CHECK(seen(use) && hide && [hide.title isEqualToString:@"Hide Buttons"], "the headings' menu offers Hide Buttons");
    choose(hide);
    NSMenu *rows = rowMenu(spt);
    CHECK(!seen(use) && iniValue("spotsButtonsHidden") == "1" && menuItemWith(rows, @"spots.row.use") &&
              menuItemWith(rows, @"spots.row.refresh") &&
              [menuItemWith(rows, @"pane.buttons").title isEqualToString:@"Show Buttons"],
          "Hide Buttons: the buttons hidden, Use in New QSO and Refresh in the rows' menu, Show Buttons offered");
    choose(menuItemWith(rows, @"pane.buttons"));
    CHECK(seen(use) && iniValue("spotsButtonsHidden") != "1", "Show Buttons: shown again");

    // The columns: CQ Zone and Submode ticked in the headings' menu, kept in the settings; the Spots' own order dragged; Reset Columns.
    NSMenu *heads = headerMenu(spt);
    NSMenuItem *cq = menuItemWith(heads, @"spots.columns.cq"), *call = menuItemWith(heads, @"spots.columns.call");
    CHECK(cq && cq.state == NSControlStateValueOff && call && call.state == NSControlStateValueOn &&
              menuItemWith(heads, @"spots.columns.reset"),
          "the headings' menu: a tick for each column (Call on, CQ Zone off) and Reset Columns");
    choose(cq);
    choose(menuItemWith(headerMenu(spt), @"spots.columns.submode"));
    NSString *cqCol = columnTitled(spt, @"CQ Zone"), *subCol = columnTitled(spt, @"Submode");
    NSInteger k1 = rowOf(spt, @"K1AE");
    CHECK(cqCol && subCol && iniValue("spotsColumns").find("cq") != std::string::npos &&
              iniValue("spotsColumns").find("submode") != std::string::npos && k1 >= 0 && [cell(spt, k1, cqCol) isEqualToString:@"5"],
          "CQ Zone and Submode shown and kept (%s); K1AE (FN54) in CQ zone %s", iniValue("spotsColumns").c_str(),
          k1 >= 0 && cqCol ? cell(spt, k1, cqCol).UTF8String : "?");
    choose(menuItemWith(headerMenu(spt), @"spots.columns.reset"));
    CHECK(!columnTitled(spt, @"CQ Zone") && !columnTitled(spt, @"Submode") && iniValue("spotsColumns").empty() &&
              rowOf(spt, @"K1AE") >= 0 &&
              [cell(spt, rowOf(spt, @"K1AE"), @"1") isEqualToString:@"K1AE"],
          "Reset Columns: the first columns again (%s)", iniValue("spotsColumns").c_str());

    // Submode: dimmed under All modes; Phone chosen, SSB among its modes, with its count; SSB chosen, the SSB spots only.
    NSPopUpButton *mode = (NSPopUpButton *)viewWithIdentifier(v, @"spots.mode");
    NSPopUpButton *sub = (NSPopUpButton *)viewWithIdentifier(v, @"spots.submode");
    CHECK(sub && !sub.enabled && [sub.titleOfSelectedItem isEqualToString:@"Any"], "Submode: Any, dimmed under All modes");
    [mode selectItemWithTitle:@"Phone"];
    [mode sendAction:mode.action to:mode.target];
    pump(0.1);
    NSInteger ssb = -1;
    for (NSInteger i = 0; sub && i < sub.numberOfItems; ++i)
        if ([[sub itemTitleAtIndex:i] hasPrefix:@"SSB"]) ssb = i;
    CHECK(sub.enabled && ssb > 0 && [[sub itemTitleAtIndex:ssb] isEqualToString:@"SSB (1)"], "Phone: Submode lists its modes (%s)",
          ssb > 0 ? [sub itemTitleAtIndex:ssb].UTF8String : "no SSB");
    if (ssb > 0) {
        [sub selectItemAtIndex:ssb];
        [sub sendAction:sub.action to:sub.target];
        pump(0.1);
    }
    CHECK(rowsOf(spt) == 1 && rowOf(spt, @"K1AE") == 0, "SSB chosen: K1AE only (%ld)", (long)rowsOf(spt));
    [mode selectItemAtIndex:0];
    [mode sendAction:mode.action to:mode.target];
    pump(0.1);
    CHECK(!sub.enabled && [sub.titleOfSelectedItem isEqualToString:@"Any"] && rowsOf(spt) == 5, "All modes: Submode back to Any (%ld rows)",
          (long)rowsOf(spt));

    // The zone ticks: their own, kept; a spot in a zone the log hasn't worked, marked NEW ITU (or NEW DXCC, which comes first).
    NSButton *cqTick = (NSButton *)viewWithIdentifier(v, @"spots.hunt.cqzones");
    NSButton *ituTick = (NSButton *)viewWithIdentifier(v, @"spots.hunt.ituzones");
    CHECK(cqTick.toolTip.length && ituTick.toolTip.length, "the hunt's CQ and ITU zone ticks");
    tick(ituTick, true);
    bool allNew = rowsOf(spt) > 0;
    for (NSInteger r = 0; r < rowsOf(spt); ++r)
        allNew = allNew && ([cell(spt, r, @"5") hasPrefix:@"NEW ITU "] || [cell(spt, r, @"5") isEqualToString:@"NEW DXCC"]);
    CHECK(allNew && iniValue("huntTicks") == "ITUZONES", "ITU zones ticked: the spots in a zone not worked, marked so (%ld rows; %s)",
          (long)rowsOf(spt), rowsOf(spt) > 0 ? cell(spt, 0, @"5").UTF8String : "none");
    tick(ituTick, false);
    CHECK(rowsOf(spt) == 5 && iniValue("huntTicks").empty(), "nothing ticked again (%ld)", (long)rowsOf(spt));
}

#pragma mark - Spots and the hunt

void spots() {
    // New QSO with an SSB entry, so a CW spot must clear its SUBMODE.
    run("New QSO...");
    NSWindow *qw3 = qsoWindow();
    if (NEED(qw3, "New QSO opens")) {
        qsoControl(qw3, @"MODE").stringValue = @"SSB";
        qsoControl(qw3, @"SUBMODE").stringValue = @"USB";
        [qw3.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(qw3.contentView) == 0, "New QSO does not overlap (%d)", overlaps(qw3.contentView));
    }

    // POTA's and WWFF's spots (fixtures), nothing ticked: every one, the malformed spot dropped; one fills New QSO.
    openPanel(@"spots");
    NSWindow *spw = windowTitled(@"Spots");
    NSTableView *spt = spw ? findTable(spw.contentView) : nil;
    waitUntil([&] { return !spt || rowsOf(spt) >= 5; });
    CHECK(spt && rowsOf(spt) == 5, "5 usable spots, POTA's 3 and WWFF's 2 (%ld)", (long)rowsOf(spt));
    if (spt) {
        NSInteger wg = rowOf(spt, @"WG0Y");
        CHECK(wg >= 0 && [cell(spt, wg, @"4") hasPrefix:@"US-12593"] && [cell(spt, wg, @"2") isEqualToString:@"14059.1"] &&
                  [cell(spt, wg, @"3") isEqualToString:@"CW"] && [cell(spt, wg, @"8") isEqualToString:@"POTA"],
              "WG0Y spot row: %s", wg >= 0 ? cell(spt, wg, @"4").UTF8String : "none");
        {  // Distance from the parks' own places (pota.app's latitude and longitude, spots.wwff.co's), not the country's centre (≈):
           // a home grid for it from a QSO's MY_GRIDSQUARE, the log put back after.
            const std::string was = H.doc;
            H.doc += "<QSO_DATE:8>20200101 <TIME_ON:4>1200 <CALL:4>N0GR <BAND:3>20m <MODE:2>CW <MY_GRIDSQUARE:6>EN52wa <EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            auto km = [&](NSString *call) {
                NSInteger r = rowOf(spt, call);
                return r >= 0 ? cell(spt, r, @"6") : @"";
            };
            waitUntil([&] { return km(@"WG0Y").length > 0; }, 5);
            NSString *wgKm = km(@"WG0Y"), *mtoKm = km(@"K3MTO");
            H.doc = was;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
            waitUntil([&] { return km(@"WG0Y").length == 0; }, 5);
            CHECK(wgKm.length && mtoKm.length && ![wgKm hasPrefix:@"\u2248"] && ![mtoKm hasPrefix:@"\u2248"] &&
                      ![wgKm isEqualToString:mtoKm],
                  "the parks' own places: WG0Y %s, K3MTO %s", wgKm.UTF8String, mtoKm.UTF8String);
        }
        [spw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(spw.contentView) == 0, "Spots controls do not overlap (%d)", overlaps(spw.contentView));
        snapshot(spw, "pota-spots");
        [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)wg] byExtendingSelection:NO];
        // A refresh that brings a newer spot keeps WG0Y selected (the rows move); spots.wwff.co not answering, WWFF's spots stay
        // and the status says so.
        NSString *more = [tmp stringByAppendingPathComponent:@"spots2"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[more stringByAppendingPathComponent:@"pota"]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        NSMutableArray *list = [[NSJSONSerialization
            JSONObjectWithData:[NSData dataWithContentsOfFile:[@(argv[2]) stringByAppendingPathComponent:@"pota/spots.json"]]
                       options:NSJSONReadingMutableContainers
                         error:nil] mutableCopy];
        NSMutableDictionary *newer = [list[0] mutableCopy];
        newer[@"spotId"] = @99;
        newer[@"activator"] = @"N9NEW";
        newer[@"spotTime"] = @"2026-10-07T21:15:00";
        [list insertObject:newer atIndex:0];
        [[NSJSONSerialization dataWithJSONObject:list options:0 error:nil]
            writeToFile:[more stringByAppendingPathComponent:@"pota/spots.json"]
             atomically:YES];
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", more.UTF8String, 1);
        [findButton(spw.contentView, @"Refresh") performClick:nil];
        pump(0.3);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
        CHECK(rowsOf(spt) == 6 && spt.selectedRow >= 0 && [cell(spt, spt.selectedRow, @"1") isEqualToString:@"WG0Y"] &&
                  rowOf(spt, @"N9NEW") >= 0 && rowOf(spt, @"K3MTO") >= 0,
              "refresh keeps WG0Y selected (%ld of %ld)", (long)spt.selectedRow, (long)rowsOf(spt));
        CHECK([labelWithLines(spw.contentView, 4) containsString:@"spots.wwff.co did not answer"],
              "a site that doesn't answer is named: %s", labelWithLines(spw.contentView, 4).UTF8String);
        {   // The Static Map with Spots ticked: the one chosen here is its pink dot, standing out from the others.
            NSWindow *map = showPanel(@"contactmap", @"Static Map");
            NSView *mv = map.contentView;
            auto toggleSpots = [&] {
                NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:NSMakePoint(40, 40) modifierFlags:0 timestamp:0
                                                windowNumber:map.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
                NSMenu *held = [mv menuForEvent:click];
                choose(menuItemWith(held, @"staticmap.show.spots"));
            };
            auto pinks = [&] {
                NSBitmapImageRep *rep = [mv bitmapImageRepForCachingDisplayInRect:mv.bounds];
                [mv cacheDisplayInRect:mv.bounds toBitmapImageRep:rep];
                int n = 0;
                for (NSInteger y = 0; y < rep.pixelsHigh; ++y)
                    for (NSInteger x = 0; x < rep.pixelsWide; ++x) {
                        NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                        n += c.redComponent > 0.9 && c.greenComponent < 0.4 && c.blueComponent > 0.25 && c.blueComponent < 0.65;
                    }
                return n;
            };
            const int before = map ? pinks() : -1;
            if (map) toggleSpots();
            const int marked = map ? pinks() : -1;
            if (map) snapshot(map, "static-map-chosen-spot"), toggleSpots();
            [map performClose:nil];
            CHECK(before == 0 && marked > 40, "the spot chosen: a pink dot on the Static Map (%d pixels, %d without Spots)", marked, before);
        }
        [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
        pump(0.3);
        NSWindow *qw4 = qsoWindow();
        CHECK(qw4 && [qsoControl(qw4, @"CALL").stringValue isEqualToString:@"WG0Y"] &&
                  [qsoControl(qw4, @"FREQ").stringValue isEqualToString:@"14.0591"] &&
                  [qsoControl(qw4, @"MODE").stringValue isEqualToString:@"CW"] &&
                  [qsoControl(qw4, @"SIG").stringValue isEqualToString:@"POTA"] &&
                  [qsoControl(qw4, @"SIG_INFO").stringValue isEqualToString:@"US-12593"],
              "spot copied to New QSO, with SIG and SIG_INFO rows added");
        if (qw4) {
            pump(0.8);
            waitUntil([&] {  // the lookup line (country, the park's history) fills in after a pause
                std::string f = detailsFacts();
                return f.find("Country: UNITED STATES OF AMERICA") == 0 && f.find("Reference: US-12593: a new park!") != std::string::npos;
            });
            std::string spotInfo = detailsFacts();
            CHECK(spotInfo.find("Country: UNITED STATES OF AMERICA") == 0 && spotInfo.find("Reference: US-12593: a new park!") != std::string::npos,
                  "a spot runs the lookup: %s", spotInfo.c_str());
            snapshot(qw4, "new-qso-spot");
        }
        CHECK(qw4 && qsoControl(qw4, @"SUBMODE").stringValue.length == 0, "the spot's CW clears an earlier USB");
        if (qw4) {
            // Park-to-park: the same activator at another park is a new contact, not a repeat.
            [findButton(qw4.contentView, @"Log QSO") performClick:nil];
            pump(0.2);
            if (getenv("ADIFLINT_DEBUG")) {
                std::printf("after Log QSO: %s\n", summaryLabel(qw4.contentView).stringValue.UTF8String);
                NSGridView *grid = findGrid(qw4.contentView);
                for (NSInteger gr = 0; gr < grid.numberOfRows; ++gr)
                    std::printf("  %s = [%s] %s\n", ((NSTextField *)[grid cellAtColumnIndex:0 rowIndex:gr].contentView).stringValue.UTF8String,
                                ((NSTextField *)[grid cellAtColumnIndex:1 rowIndex:gr].contentView).stringValue.UTF8String,
                                ((NSTextField *)[grid cellAtColumnIndex:2 rowIndex:gr].contentView).stringValue.UTF8String);
            }
            auto summaryFor = [&](NSString *park) {
                qsoControl(qw4, @"CALL").stringValue = @"WG0Y";
                qsoControl(qw4, @"SIG_INFO").stringValue = park;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification
                                                                    object:qsoControl(qw4, @"CALL")];
                pump(0.4);
                return str(summaryLabel(qw4.contentView).stringValue);
            };
            std::string other = summaryFor(@"US-99999"), same = summaryFor(@"US-12593");
            CHECK(other.find("already in this log") == std::string::npos, "another park is not a repeat: %s", other.c_str());
            CHECK(same.find("already in this log") != std::string::npos, "the same park is: %s", same.c_str());
            qsoControl(qw4, @"CALL").stringValue = @"";
            qsoControl(qw4, @"SIG_INFO").stringValue = @"";
        }
        // The band strip: a segment each band, with its count; one chosen shows only it.
        NSSegmentedControl *bands = (NSSegmentedControl *)viewWithIdentifier(spw.contentView, @"spots.bands");
        NSInteger forty = -1;
        for (NSInteger i = 0; bands && i < bands.segmentCount; ++i)
            if ([[bands labelForSegment:i] hasPrefix:@"40m "]) forty = i;
        CHECK(bands && [[bands labelForSegment:0] hasPrefix:@"All ("] && forty > 0 &&
                  [[bands labelForSegment:forty] isEqualToString:@"40m (2)"],
              "the band strip: All, then each band with its count (40m: %s)",
              forty > 0 ? [bands labelForSegment:forty].UTF8String : "none");
        // A panel too narrow for the strip: the same bands in a menu, the panel no wider than it is given; wide again, the strip.
        {
            NSPopUpButton *menu = (NSPopUpButton *)viewWithIdentifier(spw.contentView, @"spots.bandmenu");
            const NSRect was = spw.frame;
            const NSSize least = spw.contentMinSize;
            const NSInteger had = bands.segmentCount;
            const bool same = menu.numberOfItems == had;
            bands.segmentCount = 14;  // a busy evening's bands, wider than the panel
            for (NSInteger i = had; i < 14; ++i) [bands setLabel:@"160m (12)" forSegment:i];
            const CGFloat narrow = 420;
            spw.contentMinSize = NSMakeSize(100, 100);
            [spw setContentSize:NSMakeSize(narrow, 400)];
            pump(0.3);
            const CGFloat got = NSWidth(spw.contentView.frame);
            const bool asMenu = bands.hidden && !menu.hidden && same;
            snapshot(spw, "spots-narrow");
            spw.contentMinSize = least;
            bands.segmentCount = had;
            [spw setFrame:was display:YES];
            pump(0.3);
            CHECK(asMenu && got <= narrow + 1 && !bands.hidden && menu.hidden,
                  "narrow: the bands as a menu, %.0f wide of the %.0f given; wide again: the strip", got, narrow);
        }
        if (forty > 0) segment(bands, forty);
        bool fortyOnly = rowsOf(spt) == 2;
        for (NSInteger r = 0; r < rowsOf(spt); ++r)
            fortyOnly = fortyOnly && ([cell(spt, r, @"1") isEqualToString:@"K1AE"] || [cell(spt, r, @"1") isEqualToString:@"VE3XYZ"]);
        CHECK(fortyOnly, "40m chosen: K1AE and VE3XYZ only (%ld)", (long)rowsOf(spt));
        segment(bands, 0);
        // The station just logged shows as worked today; a park not in any log is needed.
        [findButton(spw.contentView, @"Refresh") performClick:nil];
        waitUntil([&] { return rowsOf(spt) == 5; });  // the fixtures' 5, where the 6 before showed
        CHECK(rowsOf(spt) == 5 && neededOf(spt, @"WG0Y") == "today" && neededOf(spt, @"K1AE").rfind("NEW", 0) == 0,
              "Needed column: WG0Y %s, K1AE %s (%ld rows)", neededOf(spt, @"WG0Y").c_str(), neededOf(spt, @"K1AE").c_str(),
              (long)rowsOf(spt));
        // The hunt: WWFF ticked alone, WWFF's activators only, kept in the settings.
        NSButton *wwffTick = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.wwff"),
                 *potaTick = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.pota"),
                 *p2pTick = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.p2p");
        CHECK(wwffTick && potaTick && p2pTick && !p2pTick.enabled, "the hunt's ticks; Park-to-Park only while an activation runs");
        tick(wwffTick, true);
        NSInteger k3 = rowOf(spt, @"K3MTO");
        bool allWwff = rowsOf(spt) == 2;
        for (NSInteger r = 0; r < rowsOf(spt); ++r) allWwff = allWwff && [cell(spt, r, @"8") isEqualToString:@"WWFF"];
        CHECK(allWwff && k3 >= 0 && [cell(spt, k3, @"4") hasPrefix:@"KFF-5255"] && [cell(spt, k3, @"2") isEqualToString:@"14025"] &&
                  [cell(spt, k3, @"5") hasPrefix:@"NEW"] && iniValue("huntTicks") == "WWFF",
              "WWFF ticked: WWFF's spots, %ld rows; huntTicks=%s", (long)rowsOf(spt), iniValue("huntTicks").c_str());
        if (k3 >= 0) {
            [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)k3] byExtendingSelection:NO];
            [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
            const std::string copiedSaid = lastAnnounced();
            CHECK(copiedSaid.rfind("Copied K3MTO at KFF-5255 (14025 kHz", 0) == 0 && copiedSaid.find(") to New QSO.") != std::string::npos,
                  "VoiceOver: the spot copied to New QSO, said: %s", copiedSaid.c_str());
            pump(0.3);
            NSWindow *qw5 = qsoWindow();
            CHECK(qw5 && [qsoControl(qw5, @"CALL").stringValue isEqualToString:@"K3MTO"] &&
                      [qsoControl(qw5, @"FREQ").stringValue isEqualToString:@"14.025"] &&
                      [qsoControl(qw5, @"SIG").stringValue isEqualToString:@"WWFF"] &&
                      [qsoControl(qw5, @"SIG_INFO").stringValue isEqualToString:@"KFF-5255"],
                  "WWFF spot copied to New QSO");
            pump(0.8);
            // The lookup line, after a pause.
            waitUntil([&] { return qw5 && detailsFacts().find("KFF-5255: a new reference!") != std::string::npos; });
            std::string info = qw5 ? detailsFacts() : "";
            CHECK(info.find("KFF-5255: a new reference!") != std::string::npos, "the reference's history: %s", info.c_str());
            if (qw5) {
                qsoControl(qw5, @"CALL").stringValue = @"";
                qsoControl(qw5, @"SIG").stringValue = @"";
                qsoControl(qw5, @"SIG_INFO").stringValue = @"";
                [qw5 orderOut:nil];
            }
        }
        // POTA ticked too: both; Needed only leaves out the station worked today, Needed first puts it last.
        tick(potaTick, true);
        CHECK(rowsOf(spt) == 5 && iniValue("huntTicks") == "POTA,WWFF", "POTA and WWFF ticked: %ld rows; huntTicks=%s", (long)rowsOf(spt),
              iniValue("huntTicks").c_str());
        NSSegmentedControl *needed = (NSSegmentedControl *)viewWithIdentifier(spw.contentView, @"spots.hunt.needed");
        segment(needed, 2);
        CHECK(rowsOf(spt) == 4 && rowOf(spt, @"WG0Y") < 0 && iniValue("huntNeeded") == "only",
              "Needed only: WG0Y (worked today) left out, %ld rows; huntNeeded=%s", (long)rowsOf(spt), iniValue("huntNeeded").c_str());
        segment(needed, 1);
        CHECK(rowsOf(spt) == 5 && rowOf(spt, @"WG0Y") == 4 && iniValue("huntNeeded") == "first",
              "Needed first: WG0Y last (row %ld)", (long)rowOf(spt, @"WG0Y"));
        segment(needed, 0);
        // The mode: CW only.
        NSPopUpButton *mode = (NSPopUpButton *)viewWithIdentifier(spw.contentView, @"spots.mode");
        [mode selectItemWithTitle:@"CW"];
        [mode sendAction:mode.action to:mode.target];
        pump(0.1);
        bool cwOnly = rowsOf(spt) == 3;
        for (NSInteger r = 0; r < rowsOf(spt); ++r) cwOnly = cwOnly && [cell(spt, r, @"3") isEqualToString:@"CW"];
        CHECK(cwOnly, "CW chosen: the CW spots only (%ld)", (long)rowsOf(spt));
        [mode selectItemAtIndex:0];
        [mode sendAction:mode.action to:mode.target];
        // Nothing ticked: every spot again.
        tick(potaTick, false);
        tick(wwffTick, false);
        CHECK(rowsOf(spt) == 5 && iniValue("huntTicks").empty(), "nothing ticked: every spot (%ld)", (long)rowsOf(spt));
        CHECK([labelWithLines(spw.contentView, 4) containsString:@"from pota.app, spots.wwff.co and the spot sources turned on"],
              "the status names the sources: %s", labelWithLines(spw.contentView, 4).UTF8String);
        if (spw) {
            [spw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(spw.contentView) == 0, "Spots with the hunt's controls does not overlap (%d)", overlaps(spw.contentView));
        }
        tableParts(spw, spt);

        // Another log made active: the header names the log the Needed column is worked out from, the one active now.
        const intptr_t wasBuffer = H.bufferId;
        const std::string wasPath = H.path;
        H.bufferId = wasBuffer + 13;
        H.path = "/tmp/other-hunt.adi";
        notify(NPPN_BUFFERACTIVATED);
        bool named = waitUntil([&] { return labelContaining(spw.contentView, @"other-hunt.adi") != nil; }, 5);
        CHECK(named, "Spots: another log active, the header names it (%s)",
              (labelContaining(spw.contentView, @"Log: ") ?: @"no Log line").UTF8String);
        H.bufferId = wasBuffer;
        H.path = wasPath;
        notify(NPPN_BUFFERACTIVATED);
        waitUntil([&] { return labelContaining(spw.contentView, @"other-hunt.adi") == nil; }, 5);
        [spw performClose:nil];  // closed, not only ordered out: the panel stops wanting the spot feeds (its host tells it)
        pump(0.2);
        if (qw4) [qw4 orderOut:nil];
    }
}

}  // namespace activationsspots
