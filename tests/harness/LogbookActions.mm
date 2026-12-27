// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's Enrich and Upload on rows (src/plugin/Panels/LogTable/LogbookRows.mm, LogbookToolbar.mm) in the Log Table's own
// window: the toolbar's Enrich named for the rows it takes (the chosen ones, else those shown, else the whole log); Enrich Log opened
// for the chosen rows alone, Find Data looking up only theirs, and Enrich Whole Log… letting them go; the rows' Enrich ▸ and
// Upload ▸, an Upload window listing only the QSO chosen until it is opened from the menu bar. World Map of These QSOs is checked
// in the one window (WindowViews.chosen).
//
// Needs:    nothing; it leaves the log and the windows as it found them (Enrich Log's source used last is Country Data after).

#import "Harness.h"
#import "Parts.h"

namespace logtable {

void actions() {
    auto rec = [](std::vector<std::pair<const char *, std::string>> fields) {
        std::string s;
        for (const auto &[name, value] : fields) s += "<" + std::string(name) + ":" + std::to_string(value.size()) + ">" + value + " ";
        return s + "<EOR>\n";
    };
    const std::string was = H.doc;
    const std::string log = "actions\n<ADIF_VER:5>3.1.7\n<EOH>\n" +
                            rec({{"CALL", "K1AAA"}, {"QSO_DATE", "20260101"}, {"TIME_ON", "1200"}, {"BAND", "20m"}, {"MODE", "CW"}}) +
                            rec({{"CALL", "DL1BBB"}, {"QSO_DATE", "20251010"}, {"TIME_ON", "1300"}, {"BAND", "40m"}, {"MODE", "SSB"}}) +
                            rec({{"CALL", "JA1CCC"}, {"QSO_DATE", "20260301"}, {"TIME_ON", "0000"}, {"BAND", "15m"}, {"MODE", "FT8"}}) +
                            rec({{"CALL", "VK2DDD"}, {"QSO_DATE", "20240505"}, {"TIME_ON", "0100"}, {"BAND", "20m"}, {"MODE", "FT8"}});
    openPanel(@"logtable");
    pump(0.3);
    NSWindow *lw = windowTitled(@"Log Table");
    NSView *pane = lw ? panelView(lw) : nil;
    NSTableView *gt = pane ? findTable(pane) : nil;
    CHECK(gt, "Logbook actions: the Log Table on its own");
    if (!gt) return;
    auto follow = [&]() {  // the log changed, with Scintilla's notice: the table follows a moment later
        int checked = gDocChecks;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    H.doc = log;
    follow();
    auto rowOf = [&](NSString *call) {
        NSString *column = nil;
        for (NSTableColumn *c in gt.tableColumns)
            if ([c.title isEqualToString:@"CALL"]) column = c.identifier;
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            if ([cell(gt, r, column) isEqualToString:call]) return r;
        return (NSInteger)-1;
    };
    auto choose = [&](NSArray<NSString *> *calls) {
        NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
        for (NSString *call in calls)
            if (rowOf(call) >= 0) [set addIndex:(NSUInteger)rowOf(call)];
        [gt selectRowIndexes:set byExtendingSelection:NO];
        pump(0.3);
    };
    NSSearchField *search = nil;
    {
        NSMutableArray *fields = [NSMutableArray array];
        collect(lw.contentView, NSSearchField.class, fields);
        for (NSSearchField *f in fields)
            if ([f.placeholderString hasPrefix:@"Filter"]) search = f;
    }
    auto searchFor = [&](NSString *text) {
        search.stringValue = text;
        [search sendAction:search.action to:search.target];
        pump(0.3);
    };
    auto heading = [&]() { return str(logbookItem(pane, @"enrich", @"log.enrich.heading").title ?: @"(none)"); };

    // The toolbar's Enrich: the whole log, the rows shown, the rows chosen.
    choose(@[]);
    NSMenuItem *country = logbookItem(pane, @"enrich", @"log.enrich.country");
    const std::string whole = heading();
    CHECK(whole == "Enrich the whole log from" && country.enabled && logbookItem(pane, @"enrich", @"log.enrich.qrz").enabled &&
              logbookItem(pane, @"enrich", @"log.enrich.all"),
          "Logbook actions: Enrich, none chosen or hidden: %s, its sources and Enrich Whole Log…", whole.c_str());
    searchFor(@"JA1");
    const std::string shown = heading();
    searchFor(@"");
    choose(@[ @"K1AAA", @"DL1BBB" ]);
    const std::string chosen = heading();
    CHECK(shown == "Enrich 1 row shown from" && chosen == "Enrich 2 chosen rows from", "Logbook actions: Enrich named for its rows: %s; %s",
          shown.c_str(), chosen.c_str());

    // Enrich Log for the two chosen rows: said so, and Find Data looks up only theirs.
    logbookCommand(pane, @"enrich", @"log.enrich.country");
    pump(0.4);
    NSWindow *ew = windowTitled(@"Enrich from Country Data");
    const std::string target = str(ew ? labelContaining(ew.contentView, @"from the Logbook") ?: @"" : @"");
    CHECK(ew && target.find("the 2 QSOs from the Logbook") != std::string::npos, "Logbook actions: Enrich Log for the chosen rows (%s)",
          target.c_str());
    if (ew) {
        [findButton(ew.contentView, @"Find Data") performClick:nil];
        waitForStatus(ew, @"known prefix", 3);
        std::vector<std::string> rows = reviewRows(findTable(ew.contentView));
        bool theirs = !rows.empty();
        std::string listed;
        for (const std::string &r : rows) {
            listed += "\n  " + r;
            if (r.find("K1AAA") == std::string::npos && r.find("DL1BBB") == std::string::npos) theirs = false;
        }
        const std::string said = str(labelWithLines(ew.contentView, 3));
        CHECK(theirs && said.find("2 of 2 calls have a known prefix") != std::string::npos,
              "Logbook actions: Find Data for K1AAA and DL1BBB only (%s):%s", said.c_str(), listed.c_str());
        logbookCommand(pane, @"enrich", @"log.enrich.all");
        pump(0.4);
        CHECK(!labelContaining(ew.contentView, @"from the Logbook"), "Logbook actions: Enrich Whole Log… is for the whole log again");
        [ew orderOut:nil];
    }

    // The rows' menu: Enrich ▸ and Upload ▸ for the row chosen.
    choose(@[ @"JA1CCC" ]);
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                windowNumber:gt.window.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@""
                                   isARepeat:NO keyCode:0];
    [gt willOpenMenu:gt.menu withEvent:key];  // as it opens from the keyboard, on the selection
    NSMenu *menu = gt.menu;
    auto item = [](NSMenu *in, NSString *ident) -> NSMenuItem * {
        for (NSMenuItem *mi in in.itemArray) {
            if ([mi.identifier isEqualToString:ident]) return mi;
            for (NSMenuItem *sub in mi.submenu.itemArray)
                if ([sub.identifier isEqualToString:ident]) return sub;
        }
        return nil;
    };
    std::string enrichItems, uploadItems;
    for (NSMenuItem *mi in item(menu, @"table.row.enrich").submenu.itemArray) enrichItems += " " + str(mi.title);
    for (NSMenuItem *mi in item(menu, @"table.row.upload").submenu.itemArray) uploadItems += " " + str(mi.title);
    CHECK(item(menu, @"table.row.enrich").enabled && item(menu, @"table.row.upload").enabled &&
              enrichItems == " QRZ.com\u2026 HamQTH\u2026 Country Data (offline)\u2026" &&
              uploadItems == " LoTW\u2026 Club Log\u2026 QRZ.com Logbook\u2026 eQSL\u2026",
          "Logbook actions: Enrich ▸%s; Upload ▸%s", enrichItems.c_str(), uploadItems.c_str());
    NSMenuItem *clublog = item(menu, @"table.row.upload.clublog");
    [clublog.menu performActionForItemAtIndex:[clublog.menu indexOfItem:clublog]];
    pump(0.6);
    NSWindow *cl = windowTitled(@"Upload to Club Log");
    NSTableView *ct = cl ? findTable(cl.contentView) : nil;
    auto listed = [&]() { return ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L; };
    const long one = listed();
    const std::string first = one > 0 ? str(cell(ct, 0, @"1")) : "";  // its columns by number: 1 the call
    const std::string uploadTarget = str(cl ? labelContaining(cl.contentView, @"from the Logbook") ?: @"" : @"");
    CHECK(one == 1 && first == "JA1CCC" && uploadTarget.find("the 1 QSO from the Logbook") != std::string::npos,
          "Logbook actions: Upload ▸ Club Log… lists the row chosen alone (%ld: %s; %s)", one, first.c_str(), uploadTarget.c_str());
    run("Upload to Club Log...");
    pump(0.6);
    CHECK(listed() == 4 && cl && !labelContaining(cl.contentView, @"from the Logbook"),
          "Logbook actions: Upload to Club Log… from the menu bar lists the whole log again (%ld)", listed());
    [cl orderOut:nil];

    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
