// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The log tools' checks: the Log Table's filter and sort, Log Summary and its charts, Activation Tracker, Sort and Organize, Remove
// Duplicates, Bulk Edit, Shift QSO Times, Export CSV, Export Activation Logs, Compare and Merge, Worked Before (and New QSO saying
// it); Bulk Edit's DISTANCE from both grids, and Sort and Organize from the Log Table, on the features log; a list made before the
// log changed writing nothing (Bulk Edit, Remove Duplicates, Compare and Merge); every task window the run opened a normal window,
// its labelled option rows in an aligned form, and the panels' own windows shown with a full-screen window.
//
// Needs:    the features log as the parts of it before leave it (New QSO's lookups; the CSV import); for the windows, the task
//           windows the uploads, the imports and the exports opened.
// Shares:   the log tools' log, their sort for the Log Table and their exports' folder (the POTA file) with the parts after them.

#import "Harness.h"
#import "Parts.h"

namespace logtools {

#pragma mark - Log tools

void tools() {
    NSString *outDir = [tmp stringByAppendingPathComponent:@"out"];
    [[NSFileManager defaultManager] createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
    setenv("ADIFLINT_TEST_SAVE_DIR", outDir.UTF8String, 1);
    setenv("ADIFLINT_TEST_FOLDER", outDir.UTF8String, 1);
    auto spec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
    auto rec = [&](const char *call, const char *time) {
        return spec("CALL", call) + spec("QSO_DATE", "20261006") + spec("TIME_ON", time) + spec("BAND", "20m") +
               spec("MODE", "SSB") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_SIG", "POTA") +
               spec("MY_SIG_INFO", "US-7929") + "<EOR>\n";
    };
    // An activation logged out of order, with K1AC twice.
    H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n" + rec("K1AA", "2210") + rec("K1AB", "2200") + rec("K1AC", "2205") +
            rec("K1AC", "2206") + rec("K1AD", "2215") + rec("K1AE", "2220") + rec("K1AF", "2225") + rec("K1AG", "2230") +
            rec("K1AH", "2235") + rec("K1AI", "2238") + rec("K1AJ", "2240");
    H.path = "/tmp/US-7929.adi";
    H.pos = 0;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    auto tableRows = [](NSTableView *t) { return t ? [t.dataSource numberOfRowsInTableView:t] : -1; };
    auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };

    // Log Table: every record, filter, sort, click to show it in the editor.
    openPanel(@"logtable");
    NSWindow *tw = windowTitled(@"Log Table");
    NSTableView *t = tw ? findTable(tw.contentView) : nil;
    CHECK(t && tableRows(t) == 11, "Log Table lists 11 records (%ld)", (long)tableRows(t));
    if (t) {
        CHECK([t.tableColumns[0].title isEqualToString:@"#"] && [t.tableColumns[1].title isEqualToString:@"QSO_DATE"] &&
                  [t.tableColumns[3].title isEqualToString:@"CALL"],
              "columns: #, QSO_DATE, TIME_ON, CALL...");
        NSMutableArray *searches = [NSMutableArray array];
        collect(tw.contentView, NSSearchField.class, searches);
        NSSearchField *sf = searches.firstObject;
        sf.stringValue = @"k1ac";
        [sf sendAction:sf.action to:sf.target];
        CHECK(tableRows(t) == 2, "filter K1AC: 2 rows (%ld)", (long)tableRows(t));
        sf.stringValue = @"";
        [sf sendAction:sf.action to:sf.target];
        t.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"2" ascending:YES] ];
        CHECK([cell(t, 0, @"2") isEqualToString:@"22:00"] && [cell(t, 0, @"3") isEqualToString:@"K1AB"],
              "sorted by TIME_ON: %s", cell(t, 0, @"3").UTF8String);
        [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        CHECK(H.pos == (intptr_t)H.doc.find("<CALL:4>K1AB"), "selecting a row moves the caret to its record");
        pump(0.3);  // the Logbook's panels follow the row chosen, a moment later
        [tw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(tw.contentView) == 0, "Log Table controls do not overlap (%d)", overlaps(tw.contentView));
        snapshot(tw, "log-table");
        // Typing elsewhere must not pull the caret to the selected row, and the selection stays on its record when another record
        // is added above it.
        std::string savedDoc = H.doc;
        H.pos = 3;
        H.doc += "\n";
        notify(SCN_MODIFIED, 0, (intptr_t)H.doc.size() - 1, SC_MOD_INSERTTEXT);
        pump(1.2);
        CHECK(H.pos == 3, "a re-check leaves the caret where you typed (%ld)", (long)H.pos);
        size_t firstRec = H.doc.find("<EOH>\n") + 6;
        H.doc.insert(firstRec, "<CALL:4>W0NE <QSO_DATE:8>20261005 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n");
        notify(SCN_MODIFIED, 0, (intptr_t)firstRec, SC_MOD_INSERTTEXT);
        pump(1.2);
        CHECK([cell(t, t.selectedRow, @"3") isEqualToString:@"K1AB"] && H.pos == 3,
              "the selection stays on K1AB (%s), caret unmoved", cell(t, t.selectedRow, @"3").UTF8String);
        H.doc = savedDoc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        pump(1.0);
    }

    // Log Summary: its report, then its charts (Export PNG saves them), then its report again.
    run("Log Summary...");
    NSWindow *sw2 = windowTitled(@"Log Summary");
    NSMutableArray *tvs = [NSMutableArray array];
    if (sw2) collect(sw2.contentView, NSTextView.class, tvs);
    NSString *report = ((NSTextView *)tvs.firstObject).string;
    CHECK([report containsString:@"Records               11"] && [report containsString:@"Parks on the Air"] &&
              [report containsString:@"US-7929"],
          "summary report:\n%s", report.UTF8String);
    if (sw2) {
        CHECK(overlaps(sw2.contentView) == 0, "Summary controls do not overlap");
        snapshot(sw2, "summary");
        // Charts: the same numbers drawn; Export PNG saves them; Text shows the report again.
        NSSegmentedControl *viewSwitch = (NSSegmentedControl *)viewWithIdentifier(sw2.contentView, @"summary.view");
        viewSwitch.selectedSegment = 1;
        [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
        pump(0.2);
        [sw2.contentView layoutSubtreeIfNeeded];
        NSView *charts = viewWithIdentifier(sw2.contentView, @"summary.charts");
        NSString *spoken = charts.accessibilityLabel;
        NSButton *exportPng = findButton(sw2.contentView, @"Export PNG…");
        CHECK(charts && charts.window == sw2 && NSHeight(charts.frame) > 600 && [spoken hasPrefix:@"Charts of 11 QSOs"] &&
                  [spoken containsString:@"Most on "] && exportPng && !exportPng.hidden,
              "Log Summary's charts: %.0f points tall; \"%s\"", NSHeight(charts.frame), spoken.UTF8String);
        snapshot(sw2, "summary-charts");
        [exportPng performClick:nil];
        NSString *png = @"";
        for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:outDir error:nil])
            if ([f hasSuffix:@" summary.png"]) png = [outDir stringByAppendingPathComponent:f];
        NSImage *saved = [[NSImage alloc] initWithContentsOfFile:png];
        CHECK(saved && saved.size.height > 600, "Export PNG saves the charts (%s, %.0f high)", png.lastPathComponent.UTF8String, saved.size.height);
        viewSwitch.selectedSegment = 0;
        [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
        CHECK(exportPng.hidden && [tvs.firstObject window] == sw2, "Text again: the report, no Export PNG");
    }

    // Activation Tracker: 10 unique QSOs (the repeat doesn't count).
    run("Activation Tracker...");
    NSWindow *aw = windowTitled(@"Activation Tracker");
    NSTableView *at = aw ? findTable(aw.contentView) : nil;
    CHECK(at && tableRows(at) == 1, "one park-day");
    if (at) {
        CHECK([cell(at, 0, @"3") isEqualToString:@"10"] && [cell(at, 0, @"4") isEqualToString:@"done"] &&
                  [cell(at, 0, @"6") isEqualToString:@"1"],
              "10 QSOs, activated, 1 duplicate: %s %s %s", cell(at, 0, @"3").UTF8String, cell(at, 0, @"4").UTF8String,
              cell(at, 0, @"6").UTF8String);
        CHECK([labelWithLines(aw.contentView, 2) containsString:@"US-7929 on 2026-10-06: 10 QSOs, activated"],
              "headline: %s", labelWithLines(aw.contentView, 2).UTF8String);
        [aw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(aw.contentView) == 0, "Tracker controls do not overlap (%d)", overlaps(aw.contentView));
        snapshot(aw, "activation-tracker");
    }

    // Sort by date and time: one undo step.
    int undo = H.undoActions;
    run("Sort & Organize...");
    NSWindow *sow = windowTitled(@"Sort and Organize");
    NSButton *fieldsBox = sow ? findButton(sow.contentView, @"Put the fields of every record in this order:") : nil;
    if (fieldsBox.state == NSControlStateValueOn) [fieldsBox performClick:nil];
    [findButton(sow.contentView, @"Date and Time") performClick:nil];
    [findButton(sow.contentView, @"Apply") performClick:nil];  // told to the plugin as Scintilla tells it: the log's length is the same after
    pump(0.3);
    CHECK(sow && H.doc.find("K1AB") < H.doc.find("K1AC") && H.doc.find("K1AC") < H.doc.find("K1AA") && H.undoActions == undo + 1,
          "sorted by the Date and Time preset:\n%s", H.doc.c_str());
    [sow orderOut:nil];
    pump(0.4);
    CHECK(tableRows(t) == 11 && [cell(t, 0, @"0") isEqualToString:@"1"], "Log Table followed the edit");

    // Remove Duplicates.
    run("Remove Duplicates...");
    NSWindow *dw = windowTitled(@"Remove Duplicates");
    NSTableView *dt = dw ? findTable(dw.contentView) : nil;
    CHECK(dt && tableRows(dt) == 1, "one duplicate set");
    NSButton *removeButton = dw ? findButton(dw.contentView, @"Remove 1 Record") : nil;
    CHECK(removeButton != nil, "Remove 1 Record button");
    if (dw) {
        [dw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(dw.contentView) == 0, "Duplicates controls do not overlap (%d)", overlaps(dw.contentView));
        snapshot(dw, "duplicates");
    }
    [removeButton performClick:nil];
    size_t first = H.doc.find("<CALL:4>K1AC");
    CHECK(first != std::string::npos && H.doc.find("<CALL:4>K1AC", first + 1) == std::string::npos &&
              H.doc.find("<TIME_ON:4>2206") == std::string::npos,
          "the later K1AC is gone");
    CHECK(status(dw).find("Removed 1 duplicate record") == 0, "status: %s", status(dw).c_str());

    // Bulk Edit: add MY_STATE to every record.
    run("Bulk Edit...");
    NSWindow *bw = windowTitled(@"Bulk Edit");
    CHECK(bw != nil, "Bulk Edit window");
    if (bw) {
        NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array];
        collect(bw.contentView, NSComboBox.class, combos);
        collect(bw.contentView, NSTextField.class, fields);
        NSTextField *value = nil;
        NSMutableArray<NSTextField *> *shiftFields = [NSMutableArray array];
        for (NSTextField *f in fields) {
            if ([f.placeholderString isEqualToString:@"new value"]) value = f;
            if ([f.placeholderString isEqualToString:@"0"]) [shiftFields addObject:f];
        }
        ((NSComboBox *)combos[0]).stringValue = @"my_state";
        value.stringValue = @"KS";
        [findButton(bw.contentView, @"Preview") performClick:nil];
        NSTableView *bt = findTable(bw.contentView);
        CHECK(tableRows(bt) == 10, "10 changes previewed (%ld): %s", (long)tableRows(bt), status(bw).c_str());
        CHECK(status(bw).find("10 changes in 10 records. No new problems") == 0, "preview status: %s", status(bw).c_str());
        [bw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(bw.contentView) == 0, "Bulk Edit controls do not overlap (%d)", overlaps(bw.contentView));
        snapshot(bw, "bulk-edit");
        undo = H.undoActions;
        [findButton(bw.contentView, @"Apply 10 Changes") performClick:nil];
        size_t n = 0;
        for (size_t p = H.doc.find("<MY_STATE:2>KS <EOR>"); p != std::string::npos; p = H.doc.find("<MY_STATE:2>KS <EOR>", p + 1)) ++n;
        CHECK(n == 10 && H.undoActions == undo + 1, "MY_STATE added to 10 records in one undo step (%zu)", n);
        CHECK(status(bw).find("Applied 10 changes to 10 records") == 0, "applied: %s", status(bw).c_str());

        // Shift QSO Times...: the same window, titled Time Shift; local time to UTC and back, then 30 minutes later.
        run("Shift QSO Times...");
        CHECK([bw.title isEqualToString:@"Time Shift"], "titled Time Shift");
        NSPopUpButton *convert = nil;
        NSMutableArray *pops = [NSMutableArray array];
        collect(bw.contentView, NSPopUpButton.class, pops);
        for (NSPopUpButton *pb in pops)
            if ([pb indexOfItemWithTitle:@"By a fixed amount"] >= 0) convert = pb;
        NSComboBox *zone = nil;
        for (NSComboBox *c in combos)
            if ([c.placeholderString isEqualToString:@"e.g. America/Chicago"]) zone = c;
        CHECK(convert && zone && [convert.titleOfSelectedItem isEqualToString:@"From local time to UTC"] &&
                  zone.stringValue.length > 0,
              "Time Shift opens on local time to UTC, with a zone filled in");
        auto choose = [&](NSString *title) {
            [convert selectItemWithTitle:title];
            [convert sendAction:convert.action to:convert.target];
        };
        auto shiftOnce = [&](NSString *mode) {
            choose(mode);
            [findButton(bw.contentView, @"Preview") performClick:nil];
            NSButton *ap = findButton(bw.contentView, @"Apply 10 Changes");
            if (!ap) ap = findButton(bw.contentView, @"Apply 20 Changes");
            [ap performClick:nil];
        };
        // Local (Central) time to UTC and back: CDT is UTC-5 in October.
        zone.stringValue = @"America/Chicago";
        [zone sendAction:zone.action to:zone.target];
        choose(@"From local time to UTC");
        [bw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(bw.contentView) == 0, "Time Shift (zone) controls do not overlap (%d)", overlaps(bw.contentView));
        snapshot(bw, "time-shift-zone");
        shiftOnce(@"From local time to UTC");
        CHECK(H.doc.find("<CALL:4>K1AB <QSO_DATE:8>20261007 <TIME_ON:4>0300") != std::string::npos,
              "22:00 CDT on 6 Oct is 03:00 UTC on 7 Oct:\n%s", H.doc.c_str());
        shiftOnce(@"From UTC to local time");
        CHECK(H.doc.find("<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2200") != std::string::npos, "and back to local time");
        // A time the clocks skipped and one they repeated are listed and left alone.
        std::string saved = H.doc;
        H.doc += "<CALL:4>GAPP <QSO_DATE:8>20260308 <TIME_ON:4>0230 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                 "<CALL:4>REPT <QSO_DATE:8>20261101 <TIME_ON:4>0130 <BAND:3>20m <MODE:3>SSB <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.5);
        choose(@"From local time to UTC");
        [findButton(bw.contentView, @"Preview") performClick:nil];
        CHECK(status(bw).find("(GAPP): 2026-03-08 02:30 didn't happen in America/Chicago (the clocks went forward)") !=
                      std::string::npos &&
                  status(bw).find("(REPT): 2026-11-01 01:30 happened twice in America/Chicago") != std::string::npos &&
                  status(bw).find("2 records skipped") != std::string::npos,
              "DST gaps and repeats: %s", status(bw).c_str());
        H.doc = saved;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        pump(0.5);
        choose(@"By a fixed amount");
        if (shiftFields.count == 3) shiftFields[2].stringValue = @"30";
        [findButton(bw.contentView, @"Preview") performClick:nil];
        CHECK(tableRows(bt) == 10, "10 TIME_ON changes (%ld): %s", (long)tableRows(bt), status(bw).c_str());
        snapshot(bw, "time-shift");
        int checked = gDocChecks;
        [findButton(bw.contentView, @"Apply 10 Changes") performClick:nil];
        documentFollowed(checked);  // the log tools follow the change before the next Preview, or it is cleared ("The log changed")
        CHECK(H.doc.find("<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2230") != std::string::npos &&
                  H.doc.find("<TIME_ON:4>2310") != std::string::npos,
              "times moved 30 minutes:\n%s", H.doc.c_str());

        // Change case over a list of fields, the action chosen by its title.
        run("Bulk Edit...");
        NSPopUpButton *act = nil, *caseMenu = nil;
        for (NSPopUpButton *pb in pops) {
            if ([pb indexOfItemWithTitle:@"Change case"] >= 0) act = pb;
            if ([pb indexOfItemWithTitle:@"lower case"] >= 0) caseMenu = pb;
        }
        CHECK(act && caseMenu, "Change case and its Case popup exist");
        [act selectItemWithTitle:@"Change case"];
        [act sendAction:act.action to:act.target];
        [caseMenu selectItemWithTitle:@"lower case"];
        [caseMenu sendAction:caseMenu.action to:caseMenu.target];
        ((NSComboBox *)combos[0]).stringValue = @"my_state, CALL";
        [findButton(bw.contentView, @"Preview") performClick:nil];
        CHECK(tableRows(bt) == 20 && status(bw).find("20 changes in 10 records") == 0, "lower case for MY_STATE and CALL: %s",
              status(bw).c_str());
        // Only where CALL is not one of K1AB, K1AC: 8 records.
        NSButton *useFilter = findButton(bw.contentView, @"Only where"), *notBox = findButton(bw.contentView, @"not");
        NSComboBox *filterField = nil;
        for (NSComboBox *c in combos)
            if ([c.placeholderString isEqualToString:@"field"]) filterField = c;
        NSPopUpButton *op = nil;
        for (NSPopUpButton *pb in pops)
            if ([pb indexOfItemWithTitle:@"is one of"] >= 0) op = pb;
        CHECK(useFilter && notBox && filterField && op && op.numberOfItems == 12, "Only where: not, and 12 operators");
        useFilter.state = NSControlStateValueOn;
        [useFilter sendAction:useFilter.action to:useFilter.target];
        notBox.state = NSControlStateValueOn;
        [notBox sendAction:notBox.action to:notBox.target];
        [op selectItemWithTitle:@"is one of"];
        [op sendAction:op.action to:op.target];
        filterField.stringValue = @"CALL";
        NSTextField *filterValue = nil;
        for (NSTextField *f in fields)
            if ([f.placeholderString isEqualToString:@"A, B, C"]) filterValue = f;
        filterValue.stringValue = @"k1ab, K1AC";
        [findButton(bw.contentView, @"Preview") performClick:nil];
        CHECK(filterValue && tableRows(bt) == 16 && status(bw).find("16 changes in 8 records") == 0,
              "not is one of: %s", status(bw).c_str());
        [bw.contentView layoutSubtreeIfNeeded];
        CHECK(!caseMenu.superview.hidden && overlaps(bw.contentView) == 0, "Change case controls show and do not overlap (%d)",
              overlaps(bw.contentView));
        snapshot(bw, "bulk-case");
        [bw orderOut:nil];
    }

    // CSV export (the save dialog is replaced by ADIFLINT_TEST_SAVE_DIR).
    run("Export CSV...");
    NSString *csv = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:@"US-7929.csv"]
                                              encoding:NSUTF8StringEncoding
                                                 error:nil];
    std::string csvSaid = status(windowTitled(@"Export CSV"));  // what came of it, in its own status line
    CHECK([csv hasPrefix:@"QSO_DATE,TIME_ON,CALL,BAND,MODE"] && [csv containsString:@"\r\n20261006,2230,K1AB,20m,SSB"] &&
              csvSaid.find("Saved ") == 0 && csvSaid.find(" to US-7929.csv.") != std::string::npos,
          "CSV saved: %s; said: %s", csv.UTF8String, csvSaid.c_str());

    // Export Activation Logs (POTA): one file named callsign@park-date.
    run("Export Activation Logs...");
    NSWindow *pw = windowTitled(@"Export Activation Logs");
    NSTableView *pt = pw ? findTable(pw.contentView) : nil;
    CHECK(pt && tableRows(pt) == 1 && [cell(pt, 0, @"0") isEqualToString:@"KW9D@US-7929-20261006.adi"], "POTA file: %s",
          pt ? cell(pt, 0, @"0").UTF8String : "");
    if (pw) {
        [pw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(pw.contentView) == 0, "POTA export controls do not overlap (%d)", overlaps(pw.contentView));
        snapshot(pw, "pota-export");
        NSButton *save = findButton(pw.contentView, @"Save 1 File");
        [save performClick:nil];
        NSString *potaPath = [outDir stringByAppendingPathComponent:@"KW9D@US-7929-20261006.adi"];
        NSString *pf = [NSString stringWithContentsOfFile:potaPath encoding:NSUTF8StringEncoding error:nil];
        CHECK([pf containsString:@"<CALL:4>K1AB"] && [pf containsString:@"<MY_SIG_INFO:7>US-7929"], "POTA file written");
        CHECK(status(pw).find("Saved 1 file") == 0, "saved: %s", status(pw).c_str());
        [save performClick:nil];
        CHECK(status(pw).find("Already in the folder: KW9D@US-7929-20261006.adi") == 0, "asks before replacing: %s",
              status(pw).c_str());
        [save performClick:nil];
        CHECK(status(pw).find("Saved 1 file") == 0, "replaced on the second press: %s", status(pw).c_str());
        [pw orderOut:nil];
    }

    // Compare and Merge Logs: one QSO in both (the other has a field this one lacks), one new.
    NSString *other = [tmp stringByAppendingPathComponent:@"other.adi"];
    std::string otherText = "other\n<ADIF_VER:5>3.1.7\n<EOH>\n" + spec("CALL", "K1AB") + spec("QSO_DATE", "20261006") +
                            spec("TIME_ON", "223030") + spec("BAND", "20m") + spec("MODE", "SSB") +
                            spec("APP_HARNESS_NOTE", "from the other log") + "<EOR>\n" + spec("CALL", "W2XY") +
                            spec("QSO_DATE", "20261006") + spec("TIME_ON", "2233") + spec("BAND", "20m") + spec("MODE", "SSB") +
                            "<EOR>\n";
    [@(otherText.c_str()) writeToFile:other atomically:YES encoding:NSUTF8StringEncoding error:nil];
    setenv("ADIFLINT_TEST_OPEN_FILE", other.UTF8String, 1);
    run("Compare and Merge Logs...");
    NSWindow *mw = windowTitled(@"Compare and Merge Logs");
    CHECK(mw != nil, "Compare and Merge Logs opens");
    if (mw) {
        [findButton(mw.contentView, @"Choose…") performClick:nil];
        NSTableView *mt = findTable(mw.contentView);
        NSInteger k1ab = -1, w2xy = -1;
        for (NSInteger row = 0; row < tableRows(mt); ++row) {
            if ([cell(mt, row, @"2") isEqualToString:@"K1AB"]) k1ab = row;
            if ([cell(mt, row, @"2") isEqualToString:@"W2XY"]) w2xy = row;
        }
        CHECK(k1ab >= 0 && w2xy >= 0 && [cell(mt, w2xy, @"7") isEqualToString:@"only in that log"] &&
                  [cell(mt, k1ab, @"7") containsString:@"APP_HARNESS_NOTE — | from the other log"],
              "compare: K1AB differs (%s), W2XY only there", k1ab >= 0 ? cell(mt, k1ab, @"7").UTF8String : "");
        CHECK(status(mw).find("1 QSO only there") != std::string::npos && findButton(mw.contentView, @"Apply 2") != nil,
              "compare status: %s", status(mw).c_str());
        [mw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(mw.contentView) == 0, "Compare controls do not overlap (%d)", overlaps(mw.contentView));
        snapshot(mw, "compare");
        int undoBefore = H.undoActions;
        [findButton(mw.contentView, @"Apply 2") performClick:nil];
        size_t w2 = H.doc.find("<CALL:4>W2XY");
        CHECK(w2 != std::string::npos && w2 > H.doc.find("<TIME_ON:4>2230") && w2 < H.doc.find("<TIME_ON:4>2235") &&
                  H.doc.find("<APP_HARNESS_NOTE:18>from the other log") != std::string::npos && H.undoActions == undoBefore + 1,
              "W2XY added and sorted into place, K1AB's field copied, one undo step:\n%s", H.doc.c_str());
        CHECK(status(mw).find("From other.adi: added 1 QSO, updated 1 record, sorted by date and time") == 0, "compare status: %s",
              status(mw).c_str());
        [mw orderOut:nil];
    }

    // Worked Before: index the output folder (it holds the POTA file).
    run("Worked Before...");
    NSWindow *ww = windowTitled(@"Worked Before");
    if (NEED(ww, "Worked Before opens")) {
        [findButton(ww.contentView, @"Choose…") performClick:nil];
        NSMutableArray *searches = [NSMutableArray array];
        collect(ww.contentView, NSSearchField.class, searches);
        NSSearchField *callField = searches.firstObject;
        // The folder indexed: the window says so only when asked again (its search, still empty), not when the index is done.
        waitUntil([&] {
            [callField sendAction:callField.action to:callField.target];
            return status(ww).find("Searched") != std::string::npos && status(ww).find("Updating…") == std::string::npos;
        });
        callField.stringValue = @"VE3/K1AD/P";
        [callField sendAction:callField.action to:callField.target];
        NSTableView *wt = findTable(ww.contentView);
        CHECK(tableRows(wt) == 1 && [cell(wt, 0, @"0") isEqualToString:@"KW9D@US-7929-20261006.adi"],
              "K1AD found in the exported log (%ld): %s", (long)tableRows(wt), status(ww).c_str());
        CHECK(status(ww).find("K1AD: 1 QSO in 1 other log; last 2026-10-06 22:45 on 20m SSB") == 0, "worked status: %s",
              status(ww).c_str());
        [ww.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(ww.contentView) == 0, "Worked Before controls do not overlap (%d)", overlaps(ww.contentView));
        snapshot(ww, "worked-before");
        [ww orderOut:nil];
    }
    // ...and New QSO mentions it.
    run("New QSO...");
    NSWindow *qw2 = qsoWindow();
    if (NEED(qw2, "New QSO opens")) {
        NSTextField *callField = qsoControl(qw2, @"CALL");
        callField.stringValue = @"K1AE";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:callField];
        pump(0.4);
        std::string facts = detailsFacts();
        CHECK(facts.find("Worked before: ") != std::string::npos && facts.find("1 QSO in 1 other log") != std::string::npos &&
                  ![summaryLabel(qw2.contentView).stringValue containsString:@"other log"],
              "worked before among the lookup's facts (QSO Details), not in New QSO's summary: %s", facts.c_str());
        [qw2 orderOut:nil];
    }
    for (NSWindow *w in @[ tw ?: NSNull.null, sw2 ?: NSNull.null, aw ?: NSNull.null, dw ?: NSNull.null ])
        if ([w isKindOfClass:NSWindow.class]) [w orderOut:nil];
    unsetenv("ADIFLINT_TEST_SAVE_DIR");
    unsetenv("ADIFLINT_TEST_FOLDER");
    unsetenv("ADIFLINT_TEST_OPEN_FILE");
}

#pragma mark - Bulk Edit: DISTANCE from both grids

void distance() {
    run("Bulk Edit...");
    NSWindow *bw = windowTitled(@"Bulk Edit");
    if (NEED(bw, "Bulk Edit opens")) {
        NSMutableArray *pops = [NSMutableArray array], *buttons = [NSMutableArray array];
        collect(bw.contentView, NSPopUpButton.class, pops);
        collect(bw.contentView, NSButton.class, buttons);
        for (NSPopUpButton *p in pops) {
            if ([p indexOfItemWithTitle:@"Fill DISTANCE from grid squares"] >= 0) {
                [p selectItemWithTitle:@"Fill DISTANCE from grid squares"];
                [p sendAction:p.action to:p.target];
            }
            if ([p indexOfItemWithTitle:@"All records"] >= 0) {
                [p selectItemWithTitle:@"All records"];
                [p sendAction:p.action to:p.target];
            }
        }
        for (NSButton *b in buttons)
            if ([b.title isEqualToString:@"Only where"] && b.state == NSControlStateValueOn) [b performClick:nil];
        [findButton(bw.contentView, @"Preview") performClick:nil];
        CHECK(status(bw).find("4 changes in 4 records") == 0, "distance preview: %s", status(bw).c_str());
        [bw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(bw.contentView) == 0, "Bulk Edit distance does not overlap (%d)", overlaps(bw.contentView));
        [findButton(bw.contentView, @"Apply 4 Changes") performClick:nil];
        size_t n = 0;
        for (size_t p = H.doc.find("<DISTANCE:"); p != std::string::npos; p = H.doc.find("<DISTANCE:", p + 1)) ++n;
        CHECK(n == 4, "DISTANCE on 4 records (%zu)", n);
        [bw orderOut:nil];
    }
}

#pragma mark - Sort and Organize

void sort() {
    // Sort and Organize: records by CALL (descending), CALL first in every record.
    run("Sort & Organize...");
    NSWindow *ow = windowTitled(@"Sort and Organize");
    NSTableView *ot = ow ? findTable(ow.contentView) : nil;
    if (NEED(ow && ot, "Sort and Organize opens, with its table")) {
        NSMutableArray *combos = [NSMutableArray array], *pops = [NSMutableArray array], *boxes = [NSMutableArray array];
        collect(ow.contentView, NSComboBox.class, combos);
        collect(ow.contentView, NSPopUpButton.class, pops);
        collect(ow.contentView, NSButton.class, boxes);
        CHECK(combos.count == 3 && pops.count == 3 && [((NSComboBox *)combos[0]).stringValue isEqualToString:@"QSO_DATE"] &&
                  [((NSComboBox *)combos[1]).stringValue isEqualToString:@"TIME_ON"],
              "three sort keys, date and time by default");
        ((NSComboBox *)combos[0]).stringValue = @"call";
        ((NSComboBox *)combos[1]).stringValue = @"";
        [(NSPopUpButton *)pops[0] selectItemWithTitle:@"Descending"];
        for (NSButton *b in boxes)
            if ([b.title hasPrefix:@"Put the fields"] && b.state != NSControlStateValueOn) [b performClick:nil];
        NSInteger callRow = -1;
        for (NSInteger r = 0; r < [ot.dataSource numberOfRowsInTableView:ot]; ++r)
            if ([cell(ot, r, @"1") isEqualToString:@"CALL"]) callRow = r;
        CHECK(callRow == 2, "the fields in the Log Table's order: CALL third (%ld)", (long)callRow);
        [ot selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)callRow] byExtendingSelection:NO];
        [findButton(ow.contentView, @"Move Up") performClick:nil];
        [findButton(ow.contentView, @"Move Up") performClick:nil];
        CHECK([cell(ot, 0, @"1") isEqualToString:@"CALL"] && ot.selectedRow == 0, "CALL moved to the top, still selected");
        [ow.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(ow.contentView) == 0, "Sort and Organize controls do not overlap (%d)", overlaps(ow.contentView));
        snapshot(ow, "sort-organize");
        int undo = H.undoActions;
        [findButton(ow.contentView, @"Apply") performClick:nil];
        pump(0.2);
        std::vector<std::string> order;
        bool callFirst = true;
        for (size_t p = H.doc.find("<EOH>"); (p = H.doc.find('\n', p)) != std::string::npos;) {
            ++p;
            if (H.doc.compare(p, 1, "<") != 0) continue;
            callFirst &= H.doc.compare(p, 6, "<CALL:") == 0;
            size_t v = H.doc.find('>', p) + 1;
            order.push_back(H.doc.substr(v, H.doc.find(' ', v) - v));
        }
        CHECK(order == std::vector<std::string>({"W8NEW", "W1AW", "K1AE", "K1AD", "DL1AB"}) && callFirst && H.undoActions == undo + 1,
              "sorted by CALL descending, CALL first, one undo step:\n%s", H.doc.c_str());
        CHECK(status(ow).find("Sorted 5 records by CALL (descending). Put the fields of 4 records in order.") == 0,
              "organize status: %s", status(ow).c_str());
        CHECK(ini().find("organizeSort=CALL:d\n") != std::string::npos && ini().find("organizeFields=CALL,QSO_DATE,TIME_ON,") != std::string::npos,
              "the choices are remembered");
        {
            std::string hl;
            CHECK(noErrors(&hl), "still clean after organizing: %s", hl.c_str());
        }
        [ow orderOut:nil];
    }
    // From the Log Table: its sort fills in the window.
    openPanel(@"logtable");
    NSWindow *tw2 = windowTitled(@"Log Table");
    NSTableView *tt = tw2 ? findTable(tw2.contentView) : nil;
    if (NEED(tt, "the Log Table opens, with its table")) {
        NSInteger timeCol = -1;
        for (NSTableColumn *c in tt.tableColumns)
            if ([c.title isEqualToString:@"TIME_ON"]) timeCol = c.identifier.integerValue;
        tt.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:[NSString stringWithFormat:@"%ld", (long)timeCol] ascending:NO] ];
        logbookCommand(tw2.contentView, @"tools", @"log.tools.organize");
        NSWindow *ow2 = windowTitled(@"Sort and Organize");
        NSMutableArray *combos = [NSMutableArray array], *pops = [NSMutableArray array];
        if (ow2) {
            collect(ow2.contentView, NSComboBox.class, combos);
            collect(ow2.contentView, NSPopUpButton.class, pops);
        }
        CHECK(combos.count == 3 && [((NSComboBox *)combos[0]).stringValue isEqualToString:@"TIME_ON"] &&
                  ((NSPopUpButton *)pops[0]).indexOfSelectedItem == 1 && ((NSComboBox *)combos[1]).stringValue.length == 0,
              "Organize Log... takes the table's sort (TIME_ON descending)");
        [ow2 orderOut:nil];
        tt.sortDescriptors = @[];
        [tw2 orderOut:nil];
    }
}

#pragma mark - A list made before the log changed

// Bulk Edit, Remove Duplicates and Compare and Merge apply what their list showed only to the log it was made from: the log edited in
// the editor between the list and Apply, nothing is written (the text byte for byte), the status line says so, and the list is made
// again from the log as it is. (With nothing changed in between, they write: the checks in tools() show it.)
void stale() {
    const std::string was = H.doc, wasPath = H.path;
    const char *openFile = getenv("ADIFLINT_TEST_OPEN_FILE");
    const std::string wasOpenFile = openFile ? openFile : "";
    auto spec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
    auto rec = [&](const char *call, const char *time) {
        return spec("CALL", call) + spec("QSO_DATE", "20261006") + spec("TIME_ON", time) + spec("BAND", "20m") + spec("MODE", "SSB") +
               spec("STATION_CALLSIGN", "KW9D") + "<EOR>\n";
    };
    const std::string base = "stale\n<ADIF_VER:5>3.1.7\n<EOH>\n" + rec("K1AA", "2200") + rec("K1AB", "2205") + rec("K1AB", "2206") +
                             rec("K1AC", "2210");
    const std::string refused = "Not written: the log changed since the list was made. The list now shows the log as it is: check it, then "
                                "apply again.";
    auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and replies with it

    auto tableRows = [](NSTableView *t) { return t ? (long)[t.dataSource numberOfRowsInTableView:t] : -1L; };
    auto shown = [&](const std::string &doc) {
        int checked = gDocChecks;
        H.doc = doc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    // The log edited in the editor (K1AA's band, the same length): Scintilla's notice, and Apply at once.
    auto edited = [&]() {
        size_t at = H.doc.find("<BAND:3>20m");
        H.doc.replace(at, 11, "<BAND:3>40m");
        notify(SCN_MODIFIED, 0, (intptr_t)at, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
        return H.doc;
    };
    H.path = "/tmp/stale.adi";
    shown(base);

    // Bulk Edit: MY_STATE for every record, previewed; the log edited; Apply.
    run("Bulk Edit...");
    NSWindow *bw = windowTitled(@"Bulk Edit");
    if (NEED(bw, "Bulk Edit opens")) {
        NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array], *pops = [NSMutableArray array],
                       *boxes = [NSMutableArray array];
        collect(bw.contentView, NSComboBox.class, combos);
        collect(bw.contentView, NSTextField.class, fields);
        collect(bw.contentView, NSPopUpButton.class, pops);
        collect(bw.contentView, NSButton.class, boxes);
        for (NSPopUpButton *pb in pops) {
            NSString *pick = [pb indexOfItemWithTitle:@"Set a field"] >= 0   ? @"Set a field"
                             : [pb indexOfItemWithTitle:@"All records"] >= 0 ? @"All records"
                                                                              : nil;
            if (pick) {
                [pb selectItemWithTitle:pick];
                [pb sendAction:pb.action to:pb.target];
            }
        }
        for (NSButton *b in boxes)
            if (([b.title isEqualToString:@"Only where"] || [b.title hasPrefix:@"Only where it is missing"]) && b.state == NSControlStateValueOn)
                [b performClick:nil];
        for (NSComboBox *c in combos)
            if ([c.placeholderString hasPrefix:@"e.g. MY_GRIDSQUARE"]) c.stringValue = @"MY_STATE";
        for (NSTextField *f in fields)
            if ([f.placeholderString isEqualToString:@"new value"]) f.stringValue = @"KS";
        [findButton(bw.contentView, @"Preview") performClick:nil];
        NSButton *apply = findButton(bw.contentView, @"Apply 4 Changes");
        std::string then = edited();
        press(apply);
        CHECK(apply && H.doc == then && status(bw) == refused && findButton(bw.contentView, @"Apply 4 Changes") != nil,
              "Bulk Edit, the log edited after the preview: Apply writes nothing (%s), says so (%s), and previews again",
              H.doc == then ? "so" : "written", status(bw).c_str());
        // The second view active at Apply (Nextpad++'s other view): the preview was made through the first, so nothing is written.
        H.view = 1;
        apply = findButton(bw.contentView, @"Apply 4 Changes");
        press(apply);
        H.view = 0;
        CHECK(apply && H.doc == then && status(bw) == refused, "Bulk Edit, the other view active at Apply: nothing written (%s), and said: %s",
              H.doc == then ? "so" : "written", status(bw).c_str());
        // The editor's selection as the records: K1AA previewed, then the caret moved into K1AC (no edit), then Apply. The record
        // previewed is the one written, as the user saw it, not the one the caret is in at Apply.
        shown(base);
        auto pickScope = [&](NSString *title) {
            for (NSPopUpButton *pb in pops)
                if ([pb indexOfItemWithTitle:title] >= 0) {
                    [pb selectItemWithTitle:title];
                    [pb sendAction:pb.action to:pb.target];
                }
        };
        pickScope(@"Records in the editor selection");
        H.selStart = H.selEnd = -1;
        H.pos = (intptr_t)H.doc.find("K1AA") + 2;
        [findButton(bw.contentView, @"Preview") performClick:nil];
        NSButton *one = findButton(bw.contentView, @"Apply 1 Change");
        H.pos = (intptr_t)H.doc.find("K1AC") + 2;
        press(one);
        auto recordOf = [](const char *call) {
            size_t at = H.doc.find(call);
            return at == std::string::npos ? std::string() : H.doc.substr(at, H.doc.find("<EOR>", at) - at);
        };
        CHECK(one && recordOf("K1AA").find("<MY_STATE:2>KS") != std::string::npos && recordOf("K1AC").find("MY_STATE") == std::string::npos,
              "Bulk Edit, the caret moved to another record between Preview and Apply: the record previewed is written (K1AA: %s), "
              "not the one at the caret (K1AC: %s)",
              recordOf("K1AA").c_str(), recordOf("K1AC").c_str());
        pickScope(@"All records");
        H.pos = 0;
        // The log checked again with no edit (Check Log opened, which checks it): the preview stays, the log being the one previewed.
        shown(base);
        [findButton(bw.contentView, @"Preview") performClick:nil];
        bool previewed = findButton(bw.contentView, @"Apply 4 Changes") != nil;
        int checked = gDocChecks;
        run("Check Log...");
        documentFollowed(checked);
        [windowTitled(@"Check Log") orderOut:nil];
        CHECK(previewed && findButton(bw.contentView, @"Apply 4 Changes") != nil,
              "Bulk Edit, the log checked again with no edit: the preview stays (%s)", status(bw).c_str());
        [bw orderOut:nil];
    }

    // Remove Duplicates: K1AB's second record found; the log edited; Remove.
    shown(base);
    run("Remove Duplicates...");
    NSWindow *dw = windowTitled(@"Remove Duplicates");
    if (NEED(dw, "Remove Duplicates opens")) {
        NSButton *remove = findButton(dw.contentView, @"Remove 1 Record");
        std::string then = edited();
        press(remove);
        CHECK(remove && H.doc == then && status(dw) == refused && tableRows(findTable(dw.contentView)) == 1,
              "Remove Duplicates, the log edited after the list was made: Remove writes nothing (%s), says so (%s), and finds them again",
              H.doc == then ? "so" : "written", status(dw).c_str());
        // The log checked again with no edit: the list found stays.
        int checked = gDocChecks;
        run("Check Log...");
        documentFollowed(checked);
        [windowTitled(@"Check Log") orderOut:nil];
        CHECK(findButton(dw.contentView, @"Remove 1 Record") != nil && tableRows(findTable(dw.contentView)) == 1,
              "Remove Duplicates, the log checked again with no edit: the list stays (%s)", status(dw).c_str());
        [dw orderOut:nil];
    }

    // Compare and Merge: a QSO only in the other log, listed; the log edited; Apply.
    shown(base);
    NSString *other = [tmp stringByAppendingPathComponent:@"stale-other.adi"];
    std::string otherText = "other\n<ADIF_VER:5>3.1.7\n<EOH>\n" + rec("W2XY", "2233");
    [@(otherText.c_str()) writeToFile:other atomically:YES encoding:NSUTF8StringEncoding error:nil];
    setenv("ADIFLINT_TEST_OPEN_FILE", other.UTF8String, 1);
    run("Compare and Merge Logs...");
    NSWindow *mw = windowTitled(@"Compare and Merge Logs");
    if (NEED(mw, "Compare and Merge Logs opens")) {
        [findButton(mw.contentView, @"Choose…") performClick:nil];
        NSButton *apply = findButton(mw.contentView, @"Apply 1");
        std::string then = edited();
        press(apply);
        CHECK(apply && H.doc == then && status(mw) == refused && findButton(mw.contentView, @"Apply 1") != nil,
              "Compare and Merge, the log edited after the comparison: Apply writes nothing (%s), says so (%s), and compares again",
              H.doc == then ? "so" : "written", status(mw).c_str());
        // The other log grown on disk after the comparison (another QSO logged in it): Apply adds nothing the list didn't show, says
        // so, and compares again, listing the new QSO.
        apply = findButton(mw.contentView, @"Apply 1");
        std::string grown = otherText + rec("W3AB", "2240");
        [@(grown.c_str()) writeToFile:other atomically:YES encoding:NSUTF8StringEncoding error:nil];
        press(apply);
        CHECK(apply && H.doc == then && status(mw) == refused && findButton(mw.contentView, @"Apply 2") != nil,
              "Compare and Merge, the other log changed on disk after the comparison: Apply writes nothing (%s), says so (%s), and "
              "compares again",
              H.doc == then ? "so" : "written", status(mw).c_str());
        [mw orderOut:nil];
    }
    if (wasOpenFile.empty()) unsetenv("ADIFLINT_TEST_OPEN_FILE");
    else setenv("ADIFLINT_TEST_OPEN_FILE", wasOpenFile.c_str(), 1);
    H.path = wasPath;
    shown(was);
}

#pragma mark - Task windows

// The task windows the run has opened, by their English titles: the log tools' (Check Log among them), Start Activation, Contest,
// Awards, Uploads & Confirmations, Print QSL Labels, the imports', exports' and uploads' (each service's own), Scripts, Enrich Log
// (titled by its source) and New QSO Fields.
static bool taskWindow(NSString *title) {
    static NSSet *titles = [NSSet setWithArray:@[ @"Check Log", @"Bulk Edit", @"Sort and Organize", @"Remove Duplicates", @"Compare and Merge Logs",
                                                 @"Log Summary", @"Worked Before", @"Activation Tracker", @"Start Activation", @"Contest", @"Awards",
                                                 @"Uploads & Confirmations", @"Print QSL Labels", @"Scripts", @"New QSO Fields" ]];
    return [titles containsObject:title] || [title hasPrefix:@"Upload to "] || [title hasPrefix:@"Import from "] ||
           [title isEqualToString:@"Import CSV"] || [title hasPrefix:@"Export "] || [title hasPrefix:@"Enrich "];
}

// A window's labels that end in a colon, and its controls (a plain label is neither), each shown; tables left out.
static void labelsAndControls(NSView *v, std::vector<NSTextField *> &labels, std::vector<NSView *> &controls) {
    if (v.hidden || [v isKindOfClass:NSTableView.class]) return;
    if ([v isKindOfClass:NSTextField.class] && !((NSTextField *)v).editable && !((NSTextField *)v).bezeled) {
        NSString *s = [((NSTextField *)v).stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([s hasSuffix:@":"] || [s hasSuffix:@"\uFF1A"]) labels.push_back((NSTextField *)v);
        return;
    }
    if ([v isKindOfClass:NSControl.class]) {
        controls.push_back(v);
        return;
    }
    for (NSView *sub in v.subviews) labelsAndControls(sub, labels, controls);
}

// A labelled option row's label (one ending in a colon, a control after it on its line) that isn't in its window's aligned form
// (ADIFFormView, "options.form"): HIG Layout, "Align elements to make them easier to scan".
static std::string outsideTheForm(NSWindow *w) {
    std::vector<NSTextField *> labels;
    std::vector<NSView *> controls;
    labelsAndControls(w.contentView, labels, controls);
    NSView *form = viewWithIdentifier(w.contentView, @"options.form");
    std::string out;
    for (NSTextField *l : labels) {
        if (form && [l isDescendantOf:form]) continue;
        NSRect lf = [l convertRect:l.bounds toView:nil];
        for (NSView *c : controls) {
            NSRect cf = [c convertRect:c.bounds toView:nil];
            if (NSMinX(cf) >= NSMaxX(lf) - 1 && NSMinY(cf) < NSMaxY(lf) && NSMaxY(cf) > NSMinY(lf)) {
                out += std::string(" '") + l.stringValue.UTF8String + "'";
                break;
            }
        }
    }
    return out;
}

void windows() {
    // HIG Windows: an auxiliary window "presents a specific task"; HIG Panels: avoid "controls that require typing text" in a panel.
    // So each is a normal window: at the normal level, on screen while another app is in front, minimisable, never a tab, and shown
    // beside a full-screen window.
    std::string bad, seen, loose;
    int count = 0, forms = 0;
    for (NSWindow *w in NSApp.windows) {
        if (!taskWindow(w.title)) continue;
        ++count;
        seen += std::string(seen.empty() ? "" : ", ") + w.title.UTF8String;
        if (viewWithIdentifier(w.contentView, @"options.form")) ++forms;
        std::string outside = outsideTheForm(w);
        if (!outside.empty()) loose += std::string(" ") + w.title.UTF8String + ":" + outside + ";";
        std::string off;
        if ([w isKindOfClass:NSPanel.class]) off += " a panel;";
        if (w.level != NSNormalWindowLevel) off += " level " + std::to_string((long)w.level) + ";";
        if (w.hidesOnDeactivate) off += " hidden while the app is inactive;";
        if (!(w.styleMask & NSWindowStyleMaskMiniaturizable)) off += " no minimise button;";
        if (w.tabbingMode != NSWindowTabbingModeDisallowed) off += " may be a tab;";
        if (!(w.collectionBehavior & NSWindowCollectionBehaviorFullScreenAuxiliary)) off += " not shown with a full-screen window;";
        // NSWindow's canBecomeMainWindow (Apple's documentation): YES for a visible window, not an NSPanel, with a title bar; asked only
        // of a window showing, as a window put away answers NO.
        if (!(w.styleMask & NSWindowStyleMaskTitled) || (w.visible && !w.canBecomeMainWindow)) off += " never the main window;";
        if (!off.empty()) bad += std::string(" ") + w.title.UTF8String + ":" + off;
    }
    CHECK(count >= 20 && bad.empty(), "task windows: each of the %d the run opened a normal window, minimisable, never a tab, shown with a "
          "full-screen window (%s)%s", count, seen.c_str(), bad.c_str());
    // The panels' own windows the run has made, by their hosts: each shown beside a full-screen window as the task windows are
    // (FullScreenAuxiliary), but the Map's own, which goes full screen itself (FullScreenPrimary), and never both (NSWindow.h: "at most
    // one").
    std::string panels, wrong;
    for (NSWindow *w in NSApp.windows) {
        NSString *panel = [w respondsToSelector:NSSelectorFromString(@"panelId")] ? [w valueForKey:@"panelId"] : nil;
        if (!panel) continue;
        NSWindowCollectionBehavior b = w.collectionBehavior;
        bool primary = b & NSWindowCollectionBehaviorFullScreenPrimary, auxiliary = b & NSWindowCollectionBehaviorFullScreenAuxiliary;
        panels += std::string(panels.empty() ? "" : ", ") + panel.UTF8String + (primary ? " (its own full screen)" : "");
        if ([panel isEqualToString:@"map"] ? !primary || auxiliary : primary || !auxiliary) wrong += std::string(" ") + panel.UTF8String;
    }
    CHECK(!panels.empty() && wrong.empty(), "the panels' own windows: each shown with a full-screen window, the Map's going full screen "
          "itself (%s)%s%s", panels.c_str(), wrong.empty() ? "" : "; not so:", wrong.c_str());
    CHECK(count >= 20 && forms >= 20 && loose.empty(), "task windows: each labelled option row in its window's aligned form, its label in "
          "the form's column or a sentence across it (%d of the %d with a form)%s", forms, count, loose.c_str());
}

}  // namespace logtools
