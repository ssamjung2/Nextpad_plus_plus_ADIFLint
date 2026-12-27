// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's Enrich and Upload on rows (src/plugin/Panels/LogTable/LogbookRows.mm, LogbookToolbar.mm) in the Log Table's own
// window: the toolbar's Enrich named for the rows it takes (the chosen ones, else those shown, else the whole log); Enrich Log opened
// for the chosen rows alone, Find Data looking up only theirs, and Enrich Whole Log… letting them go; the rows' Enrich ▸ and
// Upload ▸, an Upload window listing only the QSO chosen until it is opened from the menu bar; Send Through Pipeline, asked first,
// writing the chosen QSOs into a pipeline's log; the menu bar's Chosen QSOs. World Map of These QSOs is checked in the one window
// (WindowViews.chosen).
//
// Needs:    nothing; it leaves the log, the windows and the pipelines as it found them (Enrich Log's source used last is Country
//           Data after).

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

    // Enrich Log for the two chosen rows: said so, and Find Data looks up only theirs ("of 2 calls": how many of them have a
    // known prefix depends on the country data, which Settings.countryFile swaps for a short test file earlier in a full run).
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
        bool theirs = true;
        std::string listed;
        for (const std::string &r : rows) {
            listed += "\n  " + r;
            if (r.find("K1AAA") == std::string::npos && r.find("DL1BBB") == std::string::npos) theirs = false;
        }
        const std::string said = str(labelWithLines(ew.contentView, 3));
        CHECK(theirs && said.find(" of 2 calls have a known prefix") != std::string::npos,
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

    // Send Through Pipeline: a pipeline made in Settings → Sync for the run (Logs), its log a file of its own. The toolbar's Send
    // names its rows; the question says where they go, Cancel sends nothing, Send writes the two chosen QSOs into the pipeline's
    // log (through its steps). The pipeline removed after.
    const std::string wasPath = H.path;
    H.path = std::string(tmp.UTF8String) + "/logbook-actions.adi";
    follow();
    NSString *syncLog = [tmp stringByAppendingPathComponent:@"logbook-send.adi"];
    [@"send\n<ADIF_VER:5>3.1.7\n<EOH>\n" writeToFile:syncLog atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSWindow *aset = settingsWindow();
    showSettingsPage(@"sync");
    pump(0.1);
    auto ids = [](const std::string &list) {
        std::vector<std::string> out;
        for (size_t b = 0; b < list.size();) {
            size_t e = list.find(',', b);
            if (e == std::string::npos) e = list.size();
            if (e > b) out.push_back(list.substr(b, e - b));
            b = e + 1;
        }
        return out;
    };
    const std::vector<std::string> pipesWere = ids(iniValue("syncPipelines"));
    [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.sync.add") performClick:nil];
    pump(0.1);
    std::string pid;
    for (const std::string &id : ids(iniValue("syncPipelines")))
        if (std::find(pipesWere.begin(), pipesWere.end(), id) == pipesWere.end()) pid = id;
    NSString *prefix = [NSString stringWithFormat:@"settings.sync.%s.", pid.c_str()];
    if (NSControl *choose = (NSControl *)viewWithIdentifier(aset.contentView, [prefix stringByAppendingString:@"log.choose"])) {
        setenv("ADIFLINT_TEST_SYNC_LOG", syncLog.UTF8String, 1);
        [choose sendAction:choose.action to:choose.target];
        unsetenv("ADIFLINT_TEST_SYNC_LOG");
        pump(0.1);
    }
    CHECK(!pid.empty() && iniValue("sync." + pid + ".to.0.target") == syncLog.UTF8String,
          "Logbook actions: a pipeline for the run (%s), its log %s", pid.c_str(), iniValue("sync." + pid + ".to.0.target").c_str());
    NSString *sendIdent = [NSString stringWithFormat:@"log.send.%s", pid.c_str()];
    choose(@[ @"K1AAA", @"DL1BBB" ]);
    NSMenuItem *send = logbookItem(pane, @"send", sendIdent);
    const std::string sendHeading = str(logbookItem(pane, @"send", @"log.send.heading").title ?: @"(none)");
    CHECK(send.enabled && [send.title isEqualToString:@"Logs…"] && sendHeading == "Send 2 chosen rows through" &&
              logbookItem(pane, @"send", @"log.send.settings").enabled,
          "Logbook actions: Send: %s, the pipeline %s (%s), Sync Settings…", sendHeading.c_str(), str(send.title).c_str(),
          send.enabled ? "on" : "off");
    auto logText = [&]() { return str([NSString stringWithContentsOfFile:syncLog encoding:NSUTF8StringEncoding error:nil] ?: @""); };
    logbookCommand(pane, @"send", sendIdent);
    SheetQuestion asked = answerSheet(lw, @"Send", @"Cancel");
    pump(0.3);
    CHECK(asked.shown && asked.message == "Send 2 QSOs through Logs?" && asked.details.find("logbook-send.adi") != std::string::npos &&
              logText().find("K1AAA") == std::string::npos,
          "Logbook actions: Send asks first (%s: %s / %s); Cancel sends nothing", asked.said.c_str(), asked.message.c_str(),
          asked.details.c_str());
    logbookCommand(pane, @"send", sendIdent);
    asked = answerSheet(lw, @"Send", @"Send");
    waitUntil([&] { return logText().find("DL1BBB") != std::string::npos; });
    const std::string sent = logText(), line = str(labelWithLines(pane, 4));
    CHECK(asked.message == "Send 2 QSOs through Logs?" && sent.find("K1AAA") != std::string::npos &&
              sent.find("DL1BBB") != std::string::npos && sent.find("JA1CCC") == std::string::npos &&
              line.find("2 QSOs on their way through Logs") != std::string::npos,
          "Logbook actions: Send writes the two chosen QSOs into the pipeline's log (%s):\n%s", line.c_str(), sent.c_str());

    // The rows' menu's Send Through Pipeline ▸ lists it too, and Sync Settings….
    [gt willOpenMenu:gt.menu withEvent:key];
    CHECK(item(gt.menu, @"table.row.send").enabled && item(gt.menu, [@"table.row.send." stringByAppendingString:@(pid.c_str())]) &&
              item(gt.menu, @"table.row.send.settings"),
          "Logbook actions: Send Through Pipeline ▸ lists the pipeline and Sync Settings…");

    // The menu bar's Chosen QSOs: the rows' menu's items for the rows chosen, Copy as ADIF copying them.
    NSMenuItem *chosenQsos = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.logbook"]) chosenQsos = mi;
            if (mi.submenu && !chosenQsos) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    NSMenu *bar = chosenQsos.submenu;
    [bar.delegate menuNeedsUpdate:bar];
    std::string barTitles;
    for (NSMenuItem *mi in bar.itemArray)
        if (!mi.separatorItem) barTitles += (barTitles.empty() ? "" : ", ") + str(mi.title);
    CHECK(chosenQsos &&
              barTitles == "Edit in QSO Panel, Show in Details, Show on World Map, Look Up (QRZ.com), Enrich, Send Through Pipeline, QSL, "
                           "Upload, Copy as ADIF, Copy as CSV, Duplicate 2 QSOs, Delete 2 QSOs…, Log Summary, Awards, World Map of "
                           "These QSOs, Go to Record in the Editor" &&
              !item(bar, @"table.row.edit").enabled && item(bar, @"table.row.copyadif").enabled,
          "Logbook actions: ADIF Lint ▸ Chosen QSOs, for the two rows chosen: %s", barTitles.c_str());
    NSMenuItem *copyAdif = item(bar, @"table.row.copyadif");
    [copyAdif.menu performActionForItemAtIndex:[copyAdif.menu indexOfItem:copyAdif]];
    pump(0.2);
    const std::string copied = str([gClipboard stringForType:NSPasteboardTypeString] ?: @"");
    CHECK(copied.find("K1AAA") != std::string::npos && copied.find("DL1BBB") != std::string::npos &&
              copied.find("JA1CCC") == std::string::npos,
          "Logbook actions: Chosen QSOs ▸ Copy as ADIF copies the two rows chosen:\n%s", copied.c_str());

    showSettingsPage(@"sync");
    pump(0.1);
    NSView *syncPage = viewWithIdentifier(aset.contentView, @"settings.page.sync");
    SheetAsked gone = askInSheet(aset, syncPage, [prefix stringByAppendingString:@"remove"], @"Remove");
    pump(0.1);
    CHECK(gone.ok && ids(iniValue("syncPipelines")) == pipesWere, "Logbook actions: the run's pipeline removed (%s)", gone.said.c_str());
    closeSettings();
    [NSFileManager.defaultManager removeItemAtPath:syncLog error:nil];
    H.path = wasPath;

    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
