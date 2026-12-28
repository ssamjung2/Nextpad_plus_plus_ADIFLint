// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's panels (src/plugin/Panels/LogTable/LogbookPanels.mm) in the Log Table's own window: the column at the table's right,
// the Map over Details in it as it comes, their buttons lit; Details following the chosen row, every field to edit (one undo step
// each) and Add Field…; the Map, Summary and Awards one at a time, by their buttons, the Panels menu and the tabs, counting the QSOs
// shown (the filters followed) or chosen; under Details and back; the column hidden with every panel off.
//
// Needs:    nothing; it leaves the log, the panels and the window as it found them.

#import "Harness.h"
#import "Parts.h"

#include <cmath>

// A block's right-click menu, as the plugin's ADIFBlock declares it (UI/Blocks.h).
@interface ADIFBlockLike : NSView
- (NSMenu *)menuAt:(const void *)at;
@end

namespace logtable {

void panels() {
    auto rec = [](std::vector<std::pair<const char *, std::string>> fields) {
        std::string s;
        for (const auto &[name, value] : fields) s += "<" + std::string(name) + ":" + std::to_string(value.size()) + ">" + value + " ";
        return s + "<EOR>\n";
    };
    const std::string was = H.doc;
    const std::string log = "panels\n<ADIF_VER:5>3.1.7\n<EOH>\n" +
                            rec({{"CALL", "K1AAA"}, {"QSO_DATE", "20260101"}, {"TIME_ON", "1200"}, {"BAND", "20m"}, {"MODE", "CW"},
                                 {"LOTW_QSL_RCVD", "Y"}, {"GRIDSQUARE", "FN42"}, {"NAME", "AL"}, {"STATE", "MA"}, {"POTA_REF", "US-0001"},
                                 {"DXCC", "291"}, {"CQZ", "5"}}) +
                            rec({{"CALL", "DL1BBB"}, {"QSO_DATE", "20251010"}, {"TIME_ON", "1300"}, {"BAND", "40m"}, {"MODE", "SSB"},
                                 {"GRIDSQUARE", "JO62"}, {"DXCC", "230"}, {"CQZ", "14"}}) +
                            rec({{"CALL", "JA1CCC"}, {"QSO_DATE", "20260301"}, {"TIME_ON", "0000"}, {"BAND", "15m"}, {"MODE", "FT8"},
                                 {"QSL_RCVD", "Y"}, {"DXCC", "339"}, {"CQZ", "25"}}) +
                            rec({{"CALL", "VK2DDD"}, {"QSO_DATE", "20240505"}, {"TIME_ON", "0100"}, {"BAND", "20m"}, {"MODE", "FT8"},
                                 {"EQSL_QSL_RCVD", "Y"}, {"EQSL_AG", "Y"}, {"DXCC", "150"}, {"CQZ", "30"}});
    openPanel(@"logtable");
    pump(0.3);
    NSWindow *lw = windowTitled(@"Log Table");
    NSView *pane = lw ? panelView(lw) : nil;
    NSTableView *gt = pane ? findTable(pane) : nil;
    CHECK(gt, "the Log Table on its own, for its panels");
    if (!gt) return;
    auto follow = [&]() {  // the log changed, with Scintilla's notice: the table follows a moment later
        int checked = gDocChecks;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    H.doc = log;
    follow();
    auto view = [&](NSString *ident) { return viewWithIdentifier(pane, ident); };
    auto text = [&](NSString *ident) {
        NSTextField *t = (NSTextField *)view(ident);
        return std::string(t ? t.stringValue.UTF8String : "(none)");
    };
    auto shown = [&](NSString *ident) {  // in the window and not hidden, nor in a hidden view
        NSView *v = view(ident);
        for (NSView *u = v; u && u != pane; u = u.superview)
            if (u.hidden) return false;
        return v != nil;
    };
    auto rowOf = [&](NSString *call) {
        NSString *column = nil;
        for (NSTableColumn *c in gt.tableColumns)
            if ([c.title isEqualToString:@"CALL"]) column = c.identifier;
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            if ([cell(gt, r, column) isEqualToString:call]) return r;
        return (NSInteger)-1;
    };
    auto choose = [&](NSString *call) {
        NSInteger r = call ? rowOf(call) : -1;
        if (r >= 0) [gt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
        else [gt deselectAll:nil];
        pump(0.3);
    };
    NSToolbarItemGroup *buttons = (NSToolbarItemGroup *)toolbarItem(lw, @"log.toolbar.panels");
    auto lit = [&]() {
        std::string out;
        for (NSInteger k = 0; k < (NSInteger)buttons.subitems.count; ++k) out += [buttons isSelectedAtIndex:k] ? "1" : "0";
        return out;
    };
    auto sections = [&]() {
        std::string out;
        for (NSString *k in @[ @"details", @"map", @"summary", @"awards" ])
            if (shown([@"table.panel." stringByAppendingString:k])) out += (out.empty() ? "" : " ") + std::string(k.UTF8String);
        return out;
    };
    auto click = [&](NSString *ident) {
        bool done = clickToolbarItem(lw, ident);
        pump(0.3);
        return done;
    };

    // As it comes: the Map over Details, their buttons lit; with none chosen, the hint to choose a row.
    std::string labels;
    for (NSToolbarItem *b in buttons.subitems) labels += (labels.empty() ? "" : ", ") + std::string(b.label.UTF8String);
    choose(@"DL1BBB");  // a row chosen and let go: nothing chosen, whatever a part before left chosen
    choose(nil);
    CHECK(buttons && labels == "Details, Map, Summary, Awards" && lit() == "1100" && shown(@"table.panels") && sections() == "details map",
          "Logbook panels: the buttons %s, lit %s; the column shown (%d) with %s", labels.c_str(), lit().c_str(), shown(@"table.panels"),
          sections().c_str());
    NSView *hint = view(@"qsodetails.hint");
    CHECK(shown(@"qsodetails.hint") && !shown(@"table.fields") && NSHeight(hint.frame) + 1 >= hint.intrinsicContentSize.height,
          "Logbook panels: none chosen, Details says to choose a row (%d; %.0f high of the %.0f it needs), no fields",
          shown(@"qsodetails.hint"), NSHeight(hint.frame), hint.intrinsicContentSize.height);
    const NSRect side = view(@"table.panels").frame, rows = gt.enclosingScrollView.frame;
    CHECK(std::fabs(NSWidth(side) - 300) < 1 && NSMinX(side) >= NSMaxX(rows),
          "Logbook panels: the column at the table's right, 300 wide as it comes (%s, %s)", NSStringFromRect(side).UTF8String,
          NSStringFromRect(rows).UTF8String);
    {  // The window no narrower than the table's least and the column; the column's edge dragged narrower lets it narrow further.
        const NSRect was = lw.frame;
        [lw setFrame:NSMakeRect(NSMinX(was), NSMinY(was), 500, NSHeight(was)) display:YES];
        pump(0.2);
        const CGFloat least = NSWidth(lw.frame), column = NSWidth(view(@"table.panels").frame), table = NSWidth(gt.enclosingScrollView.frame);
        [lw setFrame:was display:YES];
        pump(0.2);
        CHECK(std::fabs(column - 300) < 1 && table >= 320 && least >= 300 + 320 && std::fabs(NSWidth(view(@"table.panels").frame) - 300) < 1,
              "Logbook panels: narrowed to 500, the window keeps %.0f (the column %.0f, the table %.0f); wide again, the column 300",
              least, column, table);
    }

    // Details follows the chosen row: its fields, each to edit, one undo step each; Add Field….
    choose(@"K1AAA");
    CHECK(!shown(@"qsodetails.hint") && shown(@"table.fields") && text(@"table.field.name") == "AL" && text(@"table.field.call") == "K1AAA",
          "Logbook panels: K1AAA chosen, All Fields shows its NAME (%s) and CALL (%s)", text(@"table.field.name").c_str(),
          text(@"table.field.call").c_str());
    NSTextField *name = (NSTextField *)view(@"table.field.name");
    int undo = H.undoActions;
    name.stringValue = @"ALAN";
    [name sendAction:name.action to:name.target];
    follow();
    pump(0.3);
    CHECK(H.doc.find("<NAME:4>ALAN") != std::string::npos && H.undoActions == undo + 1 && text(@"table.field.name") == "ALAN",
          "Logbook panels: NAME typed as ALAN is written in one undo step (%d), shown again (%s)", H.undoActions - undo,
          text(@"table.field.name").c_str());
    NSButton *add = (NSButton *)view(@"table.fields.add");
    [add sendAction:add.action to:add.target];
    pump(0.3);
    NSComboBox *field = nil;
    NSTextField *value = nil;
    NSButton *ok = nil;
    for (NSWindow *w in NSApp.windows) {
        if (!field) field = (NSComboBox *)viewWithIdentifier(w.contentView, @"table.fields.add.name");
        if (!value) value = (NSTextField *)viewWithIdentifier(w.contentView, @"table.fields.add.value");
        if (!ok) ok = (NSButton *)viewWithIdentifier(w.contentView, @"table.fields.add.ok");
    }
    bool offersName = false;
    for (NSInteger i = 0; field && i < field.numberOfItems; ++i) offersName |= [[field itemObjectValueAtIndex:i] isEqual:@"NAME"];
    field.stringValue = @"rst_sent";
    value.stringValue = @"599";
    undo = H.undoActions;
    [ok sendAction:ok.action to:ok.target];
    follow();
    pump(0.3);
    CHECK(field && value && ok && !offersName && H.doc.find("<RST_SENT:3>599") != std::string::npos && H.undoActions == undo + 1 &&
              text(@"table.field.rst_sent") == "599",
          "Logbook panels: Add Field… (its popover found: %d %d %d) offers the fields it hasn't (NAME offered: %d) and adds RST_SENT "
          "599 (in the log: %d) in one undo step (%d): %s",
          field != nil, value != nil, ok != nil, offersName, H.doc.find("<RST_SENT:3>599") != std::string::npos, H.undoActions - undo,
          text(@"table.field.rst_sent").c_str());

    // The Map, Summary and Awards: by their buttons, and the Panels menu.
    click(@"log.toolbar.map");
    const bool mapOff = sections() == "details" && lit() == "1000" && iniValue("tablePanels") == "details";
    click(@"log.toolbar.map");
    NSString *caption = view(@"table.map").accessibilityLabel;
    // One over the other, neither over the other's room: the Map above, then under Details, then above again.
    auto top = [&](NSString *ident) {  // how far down the column it starts, and its height
        NSView *v = view(ident), *column = view(@"table.panels");
        const NSRect r = [v convertRect:v.bounds toView:column];
        return NSMakePoint(NSMinY(r), NSHeight(r));
    };
    const NSPoint map1 = top(@"table.panel.map"), details1 = top(@"table.panel.details");
    snapshot(lw, "logbook-map-above");
    NSButton *place = (NSButton *)view(@"table.side.place");
    [place sendAction:place.action to:place.target];
    pump(0.3);
    const NSPoint map2 = top(@"table.panel.map"), details2 = top(@"table.panel.details");
    const std::string under = iniValue("tableSidePlace");
    [place sendAction:place.action to:place.target];
    pump(0.3);
    CHECK(mapOff && map1.x + map1.y <= details1.x && details2.x + details2.y <= map2.x && map1.y > 60 && details1.y > 60 && under == "below" &&
              top(@"table.panel.map").x == map1.x,
          "Logbook panels: the Map above Details (%.0f+%.0f, %.0f), under it (%.0f+%.0f, %.0f; %s), above again", map1.x, map1.y, details1.x,
          details2.x, details2.y, map2.x, under.c_str());
    CHECK(sections() == "details map" && lit() == "1100" && iniValue("tablePanels") == "details,map" &&
              [caption isEqualToString:@"1 QSO chosen"],
          "Logbook panels: the Map's button shows it (%s; lit %s; %s), its caption %s", sections().c_str(), lit().c_str(),
          iniValue("tablePanels").c_str(), caption.UTF8String);
    NSMenu *menu = buttons.menuFormRepresentation.submenu;
    auto tab = [&](NSInteger i) {  // the tabs over the panel: Map, Summary, Awards
        NSSegmentedControl *tabs = (NSSegmentedControl *)view(@"table.side.tabs");
        tabs.selectedSegment = i;
        [tabs sendAction:tabs.action to:tabs.target];
        pump(0.3);
    };
    choose(nil);
    caption = view(@"table.map").accessibilityLabel;
    for (NSInteger i = 0; i < menu.numberOfItems; ++i)
        if ([[menu itemAtIndex:i].identifier isEqualToString:@"log.toolbar.panels.summary"]) [menu performActionForItemAtIndex:i];
    pump(0.3);
    CHECK(sections() == "details summary" && lit() == "1010" && [caption hasPrefix:@"4 QSOs shown"],
          "Logbook panels: the Panels menu puts Summary in the Map's place (%s; lit %s); none chosen, the Map counted the QSOs shown (%s)",
          sections().c_str(), lit().c_str(), caption.UTF8String);
    // The Summary's blocks, as VoiceOver reads them; a bar pressed as VoiceOver presses it (what a click does); the menu's items.
    auto block = [&](const char *what) { return view([@"table.summary." stringByAppendingString:@(what)]); };
    auto read = [&](const char *what) {
        std::string out;
        for (NSAccessibilityElement *e in block(what).accessibilityChildren) out += (out.empty() ? "" : "; ") + std::string(e.accessibilityLabel.UTF8String);
        return out;
    };
    auto order = [&]() {
        std::string out;
        NSArray *blocks = [view(@"table.summary").subviews sortedArrayUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
            return [@(NSMinY(a.frame)) compare:@(NSMinY(b.frame))];
        }];
        for (NSView *b in blocks) out += (out.empty() ? "" : " ") + std::string([b.identifier hasPrefix:@"table.summary."] ? [b.identifier substringFromIndex:14].UTF8String : "hint");
        return out;
    };
    auto press = [&](const char *what, NSString *starts) {
        for (NSAccessibilityElement *e in [block(what).accessibilityChildren copy])
            if ([e.accessibilityLabel hasPrefix:starts]) {
                const bool done = [e accessibilityPerformPress];
                pump(0.3);
                return done;
            }
        return false;
    };
    auto pick = [&](const char *what, NSString *ident) {  // an item of the block's right-click menu, in it or a submenu
        NSMenu *m = [block(what) menuForEvent:[NSEvent new]];
        for (NSMenuItem *mi in m.itemArray)
            for (NSMenu *in in mi.submenu ? @[ m, mi.submenu ] : @[ m ])
                for (NSInteger i = 0; i < in.numberOfItems; ++i)
                    if ([[in itemAtIndex:i].identifier isEqualToString:[@"table.summary." stringByAppendingString:ident]]) {
                        if (![in itemAtIndex:i].enabled) return false;
                        [in performActionForItemAtIndex:i];
                        pump(0.3);
                        return true;
                    }
        return false;
    };
    CHECK(order() == "glance confirmed overtime bands entities hint" && read("glance") == "4 QSOs; 4 calls; 4 entities; 75% confirmed" &&
              read("confirmed") == "LoTW: 1 QSO (25%); eQSL: 1 QSO (25%); Card: 1 QSO (25%); QRZ.com: 0 QSOs (0%)" &&
              read("bands") == "40m: 1 QSO (25%); 20m: 2 QSOs (50%); 15m: 1 QSO (25%)",
          "Logbook panels: the Summary comes with five blocks (%s): %s | %s | %s", order().c_str(), read("glance").c_str(),
          read("confirmed").c_str(), read("bands").c_str());
    CHECK(read("overtime") == "Choose a year; 2024: 1 QSO (25%); 2025: 1 QSO (25%); 2026: 2 QSOs (50%)",
          "Logbook panels: QSOs over time by year (%s)", read("overtime").c_str());
    snapshot(lw, "logbook-summary");
    // A bar filters the table to it, by the bar's own control when it has one; the block keeps its other bars; again undoes it.
    auto rowsShown = [&]() { return (int)[gt.dataSource numberOfRowsInTableView:gt]; };
    NSPopUpButton *bandFilter = (NSPopUpButton *)view(@"table.filter.band");
    const bool pressed = press("bands", @"20m");
    const int on20 = rowsShown();
    const std::string kept = read("bands"), tiles = read("glance"), popUp = bandFilter.titleOfSelectedItem.UTF8String;
    press("bands", @"40m");
    const int on40 = rowsShown();
    press("bands", @"40m");
    CHECK(pressed && on20 == 2 && popUp == "20m" && kept.find("40m: 1 QSO (25%)") != std::string::npos && tiles.rfind("2 QSOs", 0) == 0 &&
              on40 == 1 && rowsShown() == 4,
          "Logbook panels: 20m clicked shows %d rows (Band: %s; the other bars kept: %s; %s), 40m %d, again all %d", on20, popUp.c_str(),
          kept.c_str(), tiles.c_str(), on40, rowsShown());
    press("overtime", @"2026");
    const int in2026 = rowsShown();
    press("overtime", @"2026");
    CHECK(in2026 == 2 && rowsShown() == 4, "Logbook panels: 2026 clicked shows %d rows, again %d", in2026, rowsShown());
    // The menu: add (under the block clicked), a form, a sort, move, remove, copy; kept in the setting.
    const bool added = pick("bands", @"add.modes") && pick("bands", @"form.table") && pick("bands", @"sort.most") && pick("modes", @"up");
    const std::string arranged = iniValue("tableSummary"), sorted = read("bands"), modes = read("modes");
    press("modes", @"FT8");
    const int ft8 = rowsShown();
    [(NSButton *)view(@"table.filter.clear") performClick:nil];
    pump(0.3);
    CHECK(added && arranged == "glance,confirmed,overtime,modes,bands:table:most,entities" && sorted.rfind("20m", 0) == 0 &&
              modes.rfind("FT8: 2 QSOs", 0) == 0 && ft8 == 2 && rowsShown() == 4,
          "Logbook panels: Modes added and moved up, Bands a table, most first (%s; %s; %s); FT8 clicked %d rows, Clear %d", arranged.c_str(),
          sorted.c_str(), modes.c_str(), ft8, rowsShown());
    pick("modes", @"add.hours"), pick("modes", @"add.new"), pick("modes", @"add.distance"), pick("modes", @"add.activations");
    CHECK(read("hours").find("Thursday 12:00") != std::string::npos && read("new").find("2026: 2 Entities, 1 States") != std::string::npos &&
              read("activations").empty(),
          "Logbook panels: Hours of the Day (%s), New Ones (%s), Activations none (%s)", read("hours").c_str(), read("new").c_str(),
          read("activations").c_str());
    [view(@"table.panel.summary") layoutSubtreeIfNeeded];
    snapshot(view(@"table.summary").window, "logbook-summary-more");
    auto whole = [&](const char *name) {  // the panel with the column to itself, in a tall window
        const NSRect was = lw.frame;
        click(@"log.toolbar.details");
        [lw setFrame:NSMakeRect(NSMinX(was), NSMinY(was), NSWidth(was), 1000) display:YES];
        pump(0.3);
        snapshot(lw, name);
        [lw setFrame:was display:YES];
        click(@"log.toolbar.details");
    };
    whole("logbook-summary-whole");
    const bool copied = pick("bands", @"text");
    const std::string pasted = [gClipboard stringForType:NSPasteboardTypeString].UTF8String ?: "";
    const bool drawn = pick("bands", @"picture") && [gClipboard dataForType:NSPasteboardTypePNG].length > 500;
    CHECK(copied && pasted == "Bands\n20m\t2\t50%\n40m\t1\t25%\n15m\t1\t25%\n" && drawn, "Logbook panels: Bands copied as text (%s) and a picture (%d)",
          pasted.c_str(), drawn);
    const bool removed = pick("distance", @"remove") && !block("distance");
    pick("glance", @"standard");
    CHECK(removed && order() == "glance confirmed overtime bands entities hint", "Logbook panels: Distance removed (%d); Standard Summary (%s)",
          removed, order().c_str());
    NSTextField *said = (NSTextField *)view(@"qsodetails.hint");
    const CGFloat needs = [said.cell cellSizeForBounds:NSMakeRect(0, 0, NSWidth(said.frame), 1000)].height;
    CHECK(NSHeight(said.frame) + 0.5 >= needs, "Logbook panels: the hint whole, %.0f high of the %.0f its text takes", NSHeight(said.frame), needs);
    tab(2);
    CHECK(sections() == "details awards" && lit() == "1001", "Logbook panels: the Awards tab (%s; lit %s)", sections().c_str(), lit().c_str());
    // DXCC and WAS take LoTW and cards, not eQSL; WAZ takes eQSL's Authenticity Guaranteed too. What each site answers is its own.
    auto award = [&](NSString *starts) {  // a line of this log's, as VoiceOver reads it, its rule left out
        for (NSAccessibilityElement *e in view(@"table.awards.log").accessibilityChildren)
            if ([e.accessibilityLabel hasPrefix:starts]) return std::string([e.accessibilityLabel componentsSeparatedByString:@". "].firstObject.UTF8String);
        return std::string("(none)");
    };
    auto pickAward = [&](NSString *section, NSString *ident) {
        NSMenu *m = [(ADIFBlockLike *)view([@"table.awards." stringByAppendingString:section]) menuAt:nullptr];
        for (NSMenuItem *mi in m.itemArray)
            for (NSMenu *in in mi.submenu ? @[ m, mi.submenu ] : @[ m ])
                for (NSInteger k = 0; k < in.numberOfItems; ++k)
                    if ([[in itemAtIndex:k].identifier isEqualToString:[@"table.awards." stringByAppendingString:ident]]) {
                        [in performActionForItemAtIndex:k];
                        pump(0.4);
                        return true;
                    }
        return false;
    };
    CHECK(award(@"DXCC") == "DXCC: 2 confirmed \u00b7 4 worked \u00b7 of 100" && award(@"WAS") == "WAS: 1 confirmed \u00b7 1 worked \u00b7 of 50" &&
              award(@"WAZ") == "WAZ: 3 confirmed \u00b7 4 worked \u00b7 of 40" && award(@"POTA parks") == "POTA parks: 1 worked" &&
              award(@"WAS, Missing") == "WAS, Missing: 49",
          "Logbook panels: Awards from this log: %s | %s | %s | %s | %s", award(@"DXCC").c_str(), award(@"WAS").c_str(), award(@"WAZ").c_str(),
          award(@"POTA parks").c_str(), award(@"WAS, Missing").c_str());
    pickAward(@"log", @"missing");
    const std::string missing = award(@"WAS, Missing");
    pickAward(@"log", @"bands.dxcc");
    const std::string onBand = award(@"DXCC 20m");
    pickAward(@"log", @"bands.dxcc");
    pickAward(@"log", @"shown.waz");
    CHECK(missing.rfind("WAS, Missing: AK, AL, AR", 0) == 0 && missing.find("MA,") == std::string::npos &&
              onBand == "DXCC 20m: 1 confirmed \u00b7 2 worked \u00b7 of 100" && award(@"WAZ") == "(none)" &&
              iniValue("tableAwardsShown") == "dxcc,was,vucc,pota",
          "Logbook panels: what is missing (%s), DXCC on 20m (%s), WAZ left out (%s)", missing.c_str(), onBand.c_str(), award(@"WAZ").c_str());
    pickAward(@"log", @"shown.waz");
    auto pressAward = [&](NSString *starts) {
        for (NSAccessibilityElement *e in [view(@"table.awards.log").accessibilityChildren copy])
            if ([e.accessibilityLabel hasPrefix:starts]) {
                [e accessibilityPerformPress];
                break;
            }
        pump(0.3);
    };
    pressAward(@"POTA parks:");
    const int hunted = rowsShown();
    const std::string others = award(@"DXCC");
    pressAward(@"POTA parks:");
    CHECK(hunted == 1 && others.rfind("DXCC: 2 confirmed", 0) == 0 && rowsShown() == 4,
          "Logbook panels: POTA parks clicked shows %d row, the other awards as they were (%s), again %d", hunted, others.c_str(), rowsShown());
    // A site added: asked, its own awards under its own name; removed again.
    const bool had = view(@"table.awards.clubsota") != nil;
    if (!had) pickAward(@"log", @"source.clubsota");
    pump(0.5);
    NSView *club = view(@"table.awards.clubsota");
    const size_t clubRows = club.accessibilityChildren.count;
    whole("logbook-awards-whole");
    pickAward(@"clubsota", @"remove");
    CHECK(club && clubRows > 3 && !view(@"table.awards.clubsota"), "Logbook panels: ClubsOTA added with %zu marks, then removed (%d)", clubRows,
          view(@"table.awards.clubsota") == nil);

    snapshot(lw, "logbook-panels");

    // The filters followed: Band 20m, two QSOs.
    NSPopUpButton *band = (NSPopUpButton *)view(@"table.filter.band");
    [band.menu.delegate menuNeedsUpdate:band.menu];
    NSInteger at = [band indexOfItemWithRepresentedObject:@"20m"];
    if (at >= 0) [band selectItemAtIndex:at], [band sendAction:band.action to:band.target];
    pump(0.3);
    const std::string dxcc = award(@"DXCC");
    tab(1);
    const std::string qsos = read("glance");
    tab(0);
    caption = view(@"table.map").accessibilityLabel;
    CHECK(at >= 0 && qsos.rfind("2 QSOs", 0) == 0 && dxcc.find("2 worked") != std::string::npos && [caption hasPrefix:@"2 QSOs shown"],
          "Logbook panels: Band 20m: Summary %s, DXCC %s, the Map %s", qsos.c_str(), dxcc.c_str(), caption.UTF8String);
    NSButton *clear = (NSButton *)view(@"table.filter.clear");
    [clear sendAction:clear.action to:clear.target];
    pump(0.3);

    // Every panel off: the column hides; Details and the Map back on, as it came.
    for (NSString *k in @[ @"details", @"map" ]) click([@"log.toolbar." stringByAppendingString:k]);
    const bool hidden = !shown(@"table.panels") && lit() == "0000" && iniValue("tablePanels") == "none";
    click(@"log.toolbar.details");
    click(@"log.toolbar.map");
    CHECK(hidden && shown(@"table.panels") && sections() == "details map" && iniValue("tablePanels") == "details,map",
          "Logbook panels: every panel off hides the column (%d); Details and the Map back on show it again (%s, %s)", hidden, sections().c_str(),
          iniValue("tablePanels").c_str());

    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
