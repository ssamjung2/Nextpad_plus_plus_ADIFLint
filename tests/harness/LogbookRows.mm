// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's rows' menu (src/plugin/Panels/LogTable/LogbookRows.mm) in the Log Table's own window: its items in the sheet's
// order, then the spreadsheet's; each enabled for the rows it opens over, Delete named for how many; Look Up opening QRZ.com's page;
// QSL ▸ Sent, Received and Requested as ADIF has them (one undo step, QSOs already so left and said); Copy as ADIF and as CSV;
// Duplicate without the upload and QSL statuses; Delete… asked first, as a sheet, its action destructive; Show in Details, Log
// Summary and Awards turning their panels on. Log Tools' Renumber Serials…, asked, then each contest from 1 in time order. And the
// status line's numbers for the whole log.
//
// Needs:    nothing; it leaves the log, the panels and the window as it found them.

#import "Harness.h"
#import "Parts.h"

namespace logtable {

void managing() {
    auto rec = [](std::vector<std::pair<const char *, std::string>> fields) {
        std::string s;
        for (const auto &[name, value] : fields) s += "<" + std::string(name) + ":" + std::to_string(value.size()) + ">" + value + " ";
        return s + "<EOR>\n";
    };
    const std::string was = H.doc, wasPanels = iniValue("tablePanels");
    const std::string head = "managing\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    const std::string log = head +
                            rec({{"CALL", "K1AAA"}, {"QSO_DATE", "20260101"}, {"TIME_ON", "1200"}, {"BAND", "20m"}, {"MODE", "CW"},
                                 {"STATE", "MA"}, {"DXCC", "291"}, {"CQZ", "5"}}) +
                            rec({{"CALL", "DL1BBB"}, {"QSO_DATE", "20251010"}, {"TIME_ON", "1300"}, {"BAND", "40m"}, {"MODE", "SSB"},
                                 {"DXCC", "230"}, {"CQZ", "14"}}) +
                            rec({{"CALL", "JA1CCC"}, {"QSO_DATE", "20260301"}, {"TIME_ON", "0000"}, {"BAND", "15m"}, {"MODE", "FT8"},
                                 {"QSL_RCVD", "Y"}, {"DXCC", "339"}, {"CQZ", "25"}}) +
                            rec({{"CALL", "VK2DDD"}, {"QSO_DATE", "20240505"}, {"TIME_ON", "0100"}, {"BAND", "20m"}, {"MODE", "FT8"},
                                 {"EQSL_QSL_RCVD", "Y"}, {"DXCC", "150"}, {"CQZ", "30"}});
    openPanel(@"logtable");
    pump(0.3);
    NSWindow *lw = windowTitled(@"Log Table");
    NSView *pane = lw ? panelView(lw) : nil;
    NSTableView *gt = pane ? findTable(pane) : nil;
    CHECK(gt, "the Log Table on its own, for its rows' menu");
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
    auto rowsMenu = [&]() {  // as it opens from the keyboard, on the selection (VoiceOver's Show Menu)
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:gt.window.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@""
                                       isARepeat:NO keyCode:0];
        [gt willOpenMenu:gt.menu withEvent:key];
        return gt.menu;
    };
    auto item = [](NSMenu *menu, NSString *ident) -> NSMenuItem * {
        for (NSMenuItem *mi in menu.itemArray) {
            if ([mi.identifier isEqualToString:ident]) return mi;
            for (NSMenuItem *sub in mi.submenu.itemArray)
                if ([sub.identifier isEqualToString:ident]) return sub;
        }
        return nil;
    };
    auto perform = [](NSMenuItem *mi) {
        if (mi.menu) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
        pump(0.3);
    };
    // The pane's summary (its view's controller is the tool pane), the status line's numbers.
    auto summary = [&]() -> std::string {
        NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObject:lw.contentView];
        while (views.count) {
            NSView *v = views.lastObject;
            [views removeLastObject];
            if ([v.nextResponder respondsToSelector:NSSelectorFromString(@"summaryFull")])
                return std::string([[v.nextResponder valueForKey:@"summaryFull"] UTF8String] ?: "");
            [views addObjectsFromArray:v.subviews];
        }
        return "(no pane)";
    };
    auto status = [&]() { return std::string(labelWithLines(pane, 4).UTF8String ?: ""); };
    auto has = [](const std::string &s, const char *part) { return s.find(part) != std::string::npos; };

    // The status line: the QSOs, then the log's numbers; a row chosen, said.
    choose(@[]);
    std::string line = summary();
    CHECK(line.rfind("4 QSOs \u00b7 4 entities \u00b7 1 state \u00b7 4 zones \u00b7 3 modes \u00b7 3 bands \u00b7 2024\u20132026 \u00b7 ", 0) == 0,
          "Logbook rows: the status line's numbers for the whole log: %s", line.c_str());
    choose(@[ @"K1AAA" ]);
    line = summary();
    CHECK(line.rfind("4 QSOs \u00b7 1 chosen \u00b7 4 entities", 0) == 0, "Logbook rows: a row chosen, said: %s", line.c_str());

    // The menu: managing QSOs in the sheet's order, then the spreadsheet's cells, then rows and fields.
    NSMenu *menu = rowsMenu();
    std::string titles;
    for (NSMenuItem *mi in menu.itemArray)
        if (!mi.separatorItem && !mi.hidden) titles += (titles.empty() ? "" : ", ") + std::string(mi.title.UTF8String);
    CHECK(titles.rfind("Edit in QSO Panel, Show in Details, Show on World Map, Look Up (QRZ.com), Enrich, Send Through Pipeline, QSL, "
                       "Upload, Copy as ADIF, Copy as CSV, Duplicate 1 QSO, Delete 1 QSO…, Log Summary, Awards, World Map of These "
                       "QSOs, Go to Record in the Editor, Copy, Paste, Fill Down, Clear Cells, Add Row, Add Field…, Remove ",
                       0) == 0,
          "Logbook rows: the rows' menu: %s", titles.c_str());
    std::string qslItems;
    for (NSMenuItem *mi in item(menu, @"table.row.qsl").submenu.itemArray) qslItems += " " + std::string(mi.title.UTF8String);
    CHECK(qslItems == " Sent Received Requested", "Logbook rows: QSL ▸%s", qslItems.c_str());
    choose(@[ @"K1AAA", @"DL1BBB" ]);
    menu = rowsMenu();
    CHECK(!item(menu, @"table.row.edit").enabled && !item(menu, @"table.row.worldmap").enabled && !item(menu, @"table.row.lookup").enabled &&
              item(menu, @"table.row.qsl").enabled && item(menu, @"table.row.copyadif").enabled &&
              [item(menu, @"table.row.delete").title isEqualToString:@"Delete 2 QSOs…"],
          "Logbook rows: two rows chosen: Edit, the World Map and Look Up off, QSL and Copy on, %s",
          item(menu, @"table.row.delete").title.UTF8String);

    // Look Up: QRZ.com's page for the call.
    choose(@[ @"K1AAA" ]);
    NSString *urlLog = [NSTemporaryDirectory() stringByAppendingPathComponent:@"adiflint-logbook-rows-urls.txt"];
    [NSFileManager.defaultManager removeItemAtPath:urlLog error:nil];
    setenv("ADIFLINT_TEST_URL_LOG", urlLog.UTF8String, 1);
    perform(item(rowsMenu(), @"table.row.lookup"));
    unsetenv("ADIFLINT_TEST_URL_LOG");
    NSString *opened = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil] ?: @"";
    CHECK([opened isEqualToString:@"opened https://www.qrz.com/db/K1AAA\n"], "Logbook rows: Look Up opens %s", opened.UTF8String);

    // Copy as ADIF and as CSV.
    perform(item(rowsMenu(), @"table.row.copyadif"));
    NSString *copied = [gClipboard stringForType:NSPasteboardTypeString] ?: @"";
    CHECK([copied hasPrefix:@"<CALL:5>K1AAA <QSO_DATE:8>20260101 "] && [copied hasSuffix:@"<EOR>\n"] &&
              [copied componentsSeparatedByString:@"<EOR>"].count == 2,
          "Logbook rows: Copy as ADIF: %s", copied.UTF8String);
    choose(@[ @"K1AAA", @"DL1BBB" ]);
    perform(item(rowsMenu(), @"table.row.copycsv"));
    copied = [gClipboard stringForType:NSPasteboardTypeString] ?: @"";
    NSArray<NSString *> *csvLines = [copied componentsSeparatedByString:@"\r\n"];
    CHECK(csvLines.count == 4 && [csvLines[0] containsString:@"CALL"] && [copied containsString:@"K1AAA"] && [copied containsString:@"DL1BBB"],
          "Logbook rows: Copy as CSV: a heading row and two QSOs: %s", copied.UTF8String);

    // QSL ▸: Sent on two (dated today), again (already, nothing written); Requested on a QSO received (left) and on one not.
    const std::string today = [&] {
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"yyyyMMdd";
        f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        return std::string([f stringFromDate:NSDate.date].UTF8String);
    }();
    int undo = H.undoActions;
    perform(item(rowsMenu(), @"table.row.qsl.sent"));
    const std::string sentTag = "<QSL_SENT:1>Y", dateTag = "<QSLSDATE:8>" + today;
    auto count = [](const std::string &s, const std::string &part) {
        size_t n = 0;
        for (size_t at = s.find(part); at != std::string::npos; at = s.find(part, at + 1)) ++n;
        return n;
    };
    CHECK(count(H.doc, sentTag) == 2 && count(H.doc, dateTag) == 2 && H.undoActions == undo + 1 && has(status(), "Marked 2 QSOs sent"),
          "Logbook rows: QSL ▸ Sent on two: QSL_SENT Y and QSLSDATE today in each (%zu, %zu), one undo step (%d): %s",
          count(H.doc, sentTag), count(H.doc, dateTag), H.undoActions - undo, status().c_str());
    std::string before = H.doc;
    perform(item(rowsMenu(), @"table.row.qsl.sent"));
    CHECK(H.doc == before && has(status(), "already marked sent"), "Logbook rows: QSL ▸ Sent again: nothing written: %s",
          status().c_str());
    choose(@[ @"JA1CCC", @"VK2DDD" ]);
    perform(item(rowsMenu(), @"table.row.qsl.requested"));
    CHECK(count(H.doc, "<QSL_RCVD:1>R") == 1 && count(H.doc, "<QSL_RCVD:1>Y") == 1 && !has(H.doc, "QSLRDATE") &&
              has(status(), "1 was already so"),
          "Logbook rows: QSL ▸ Requested: VK2DDD's QSL_RCVD R, no date; JA1CCC's card already received, left: %s", status().c_str());

    // Duplicate: a copy at the end without its upload and QSL statuses, chosen; Delete 1 QSO… asked, Cancel then Delete.
    choose(@[ @"VK2DDD" ]);
    before = H.doc;
    undo = H.undoActions;
    perform(item(rowsMenu(), @"table.row.duplicate"));
    const std::string copy = "<CALL:6>VK2DDD <QSO_DATE:8>20240505 <TIME_ON:4>0100 <BAND:3>20m <MODE:3>FT8 <DXCC:3>150 <CQZ:2>30 <EOR>";
    const NSInteger rows = [gt.dataSource numberOfRowsInTableView:gt];
    CHECK(H.doc.size() > before.size() && H.doc.find(copy) != std::string::npos && count(H.doc, "<CALL:6>VK2DDD") == 2 &&
              H.undoActions == undo + 1 && rows == 5 && gt.selectedRow == rows - 1,
          "Logbook rows: Duplicate: VK2DDD again at the end, without EQSL_QSL_RCVD or QSL_RCVD (%s), one undo step, %ld rows, the "
          "copy chosen (%ld):\n%s",
          H.doc.find(copy) != std::string::npos ? "so" : "not so", (long)rows, (long)gt.selectedRow, H.doc.c_str());
    const std::string duplicated = H.doc;
    perform(item(rowsMenu(), @"table.row.delete"));
    SheetQuestion asked = answerSheet(lw, @"Delete", @"Cancel");
    pump(0.2);
    CHECK(asked.shown && H.doc == duplicated && asked.message == "Delete 1 QSO?", "Logbook rows: Delete 1 QSO… asks (%s: %s); Cancel deletes nothing",
          asked.said.c_str(), asked.message.c_str());
    perform(item(rowsMenu(), @"table.row.delete"));
    asked = answerSheet(lw, @"Delete", @"Delete");
    pump(0.2);
    CHECK(asked.ok && H.doc == before, "Logbook rows: Delete 1 QSO…, Delete (%s): the copy gone, the log as before", asked.said.c_str());

    // Show in Details, Log Summary and Awards: their panels on.
    clickToolbarItem(lw, @"log.toolbar.details");  // Details off
    pump(0.3);
    const bool detailsOff = iniValue("tablePanels") == "none";
    choose(@[ @"K1AAA" ]);
    perform(item(rowsMenu(), @"table.row.details"));
    perform(item(rowsMenu(), @"table.row.summary"));
    perform(item(rowsMenu(), @"table.row.awards"));
    CHECK(detailsOff && iniValue("tablePanels") == "details,summary,awards",
          "Logbook rows: Show in Details, Log Summary and Awards turn their panels on: %s", iniValue("tablePanels").c_str());

    // Renumber Serials…: asked, then each contest from 1 in time order (the rows shown, none chosen), one undo step.
    const std::string contest = head +
                                rec({{"CALL", "W1A"}, {"QSO_DATE", "20260328"}, {"TIME_ON", "0010"}, {"CONTEST_ID", "CQ-WPX-CW"}, {"STX", "5"}}) +
                                rec({{"CALL", "W2B"}, {"QSO_DATE", "20260328"}, {"TIME_ON", "0005"}, {"CONTEST_ID", "CQ-WPX-CW"}, {"STX", "1"}}) +
                                rec({{"CALL", "W3C"}, {"QSO_DATE", "20261107"}, {"TIME_ON", "2100"}, {"CONTEST_ID", "ARRL-SS-CW"}});
    H.doc = contest;
    follow();
    choose(@[]);
    undo = H.undoActions;
    logbookCommand(pane, @"tools", @"log.tools.renumber");
    asked = answerSheet(lw, @"Renumber", @"Renumber");
    pump(0.2);
    auto lineOf = [&](const char *call) {
        const size_t at = H.doc.find("<CALL:3>" + std::string(call));
        return at == std::string::npos ? std::string() : H.doc.substr(at, H.doc.find('\n', at) - at);
    };
    CHECK(asked.shown && asked.message == "Renumber the serials of 3 QSOs?" && has(asked.details, "Each of the 2 contests") &&
              has(lineOf("W1A"), "<STX:1>2") && has(lineOf("W2B"), "<STX:1>1") && has(lineOf("W3C"), "<STX:1>1") &&
              H.undoActions == undo + 1,
          "Logbook rows: Renumber Serials… asks (%s: %s / %s), then W1A 2 (after W2B), W2B 1, W3C 1; one undo step (%d):\n%s",
          asked.said.c_str(), asked.message.c_str(), asked.details.c_str(), H.undoActions - undo, H.doc.c_str());

    // The panels as they came (Details alone, as the panels' part leaves them).
    clickToolbarItem(lw, @"log.toolbar.summary");
    clickToolbarItem(lw, @"log.toolbar.awards");
    pump(0.3);
    CHECK(iniValue("tablePanels") == "details" || iniValue("tablePanels") == wasPanels, "Logbook rows: the panels back as they came: %s",
          iniValue("tablePanels").c_str());
    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
