// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table's checks: readable dates and times, edits written back, columns chosen, the sort remembered; a spreadsheet's copy,
// paste and fill; an edit going into the record edited, or into none, and New Log... and Open Log... as sheets (editChecks); the
// row actions and Remove FIELD just after a change, into the records chosen or into none; the summary in the status line, the
// info button, Hide Buttons.
//
// Shares:   editChecks (PanelHosts.mm runs it in a console frame in the containment mode, ADIFLINT_TEST_CONTAINMENT).
// Needs:    the sort the log tools saved and the imports' features log; for the spreadsheet, the table as Sort and Organize leaves it
//           (its sort cleared).
// Never:    the general pasteboard's contents (copy and paste use the run's own, gClipboard).

#import "Harness.h"
#import "Parts.h"

namespace logtable {

// The Log Table writes an edit into the record that was edited, or into none. Rows that arrive while a cell is edited wait for
// the edit to end, and the edit follows its record to them by the record's key (adif::rowFollowed, through UI/RecordsTable);
// written, it is found again in the log as it is then (LogTableEditing.mm's recordNow). A record that went, or that can't be
// told from another the same by its key, gets nothing, and the status line says so with the value typed. Run with the table in
// its own window in the full run, and in a console frame in the containment mode; `closeFrame`, in a frame, closes the frame
// and shows it again (nullptr in its own window).
void editChecks(const char *where, std::function<NSView *()> paneOf, std::function<void()> closeFrame) {
    auto rec = [](const char *call, const char *time, const char *extra = "") {
        return "<QSO_DATE:8>20261006 <TIME_ON:4>" + std::string(time) + " <CALL:" + std::to_string(std::strlen(call)) + ">" + call +
               " <BAND:3>20m <MODE:2>CW " + extra + "<EOR>\n";
    };
    const std::string was = H.doc, head = "edits\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    const std::string base = head + rec("K7TDX", "1000") + rec("K7AFS", "1010") + rec("K7BKV", "1020") + rec("K7CCC", "1030");
    NSView *pane = nil;
    NSTableView *gt = nil;
    auto find = [&]() {
        pane = paneOf();
        gt = pane ? findTable(pane) : nil;
    };
    auto follow = [&](intptr_t at, int how) {  // the log changed (Scintilla's notice): the table follows it a moment later
        int checked = gDocChecks;
        notify(SCN_MODIFIED, 0, at, how);
        pump(1.0);
        documentFollowed(checked);
        find();
    };
    auto callColumn = [&]() -> NSString * {
        for (NSTableColumn *c in gt.tableColumns)
            if ([c.title isEqualToString:@"CALL"]) return c.identifier;
        return @"";
    };
    auto calls = [&]() {  // the table's rows as shown, by CALL
        std::string out;
        for (NSInteger r = 0; gt && r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            out += std::string(out.empty() ? "" : " ") + cell(gt, r, callColumn()).UTF8String;
        return out;
    };
    auto editing = [&]() -> NSTextField * {  // the cell being edited: its window's field editor's delegate
        id fr = gt.window.firstResponder;
        id f = [fr isKindOfClass:NSTextView.class] ? ((NSTextView *)fr).delegate : nil;
        return [f isKindOfClass:NSTextField.class] && [(NSView *)f isDescendantOf:gt] ? (NSTextField *)f : nil;
    };
    auto editedCall = [&]() -> std::string { return editing() ? cell(gt, [gt rowForView:editing()], callColumn()).UTF8String : "(none)"; };
    auto press = [&](SEL key) {  // Return, Tab or Escape in the cell being edited, as AppKit sends it
        if (editing()) [(NSTextView *)gt.window.firstResponder doCommandBySelector:key];
        pump(0.3);
        find();
    };
    auto status = [&]() { return std::string(pane ? labelWithLines(pane, 4).UTF8String : ""); };
    const std::string notWritten = "Not written: the table changed while you typed “W7EDT”. Find its record and type it again.";
    // The log `doc`, shown; then `call`'s CALL edited (its row chosen, Return), W7EDT typed. False if no edit started.
    auto edit = [&](const std::string &doc, const char *call, int which = 0) {
        [gt.window makeFirstResponder:nil];
        H.doc = doc;
        follow(0, SC_MOD_INSERTTEXT);
        NSInteger row = -1;
        for (NSInteger r = 0; gt && r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            if ([cell(gt, r, callColumn()) isEqualToString:@(call)] && which-- == 0) {
                row = r;
                break;
            }
        if (row < 0) return false;
        [gt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
        [(id)gt.delegate setValue:@(callColumn().integerValue) forKey:@"activeColumn"];
        [gt.window makeFirstResponder:gt];
        [gt keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:gt.window.windowNumber
                                      context:nil characters:@"\r" charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36]];
        NSTextView *editor = editing() ? (NSTextView *)gt.window.firstResponder : nil;
        [editor selectAll:nil];
        [editor insertText:@"W7EDT" replacementRange:NSMakeRange(NSNotFound, 0)];
        return editing() != nil && [editor.string isEqualToString:@"W7EDT"];
    };
    auto arrive = [&](const std::string &record, size_t at) {  // a record added to the log at `at` while the cell is edited
        H.doc.insert(at, record);
        follow((intptr_t)at, SC_MOD_INSERTTEXT);
        return H.doc;
    };
    // `doc` with the edit in record `call` (its `which`th): the whole log as it should be.
    auto edited = [](std::string doc, const char *call, int which = 0) {
        std::string tag = "<CALL:5>" + std::string(call) + " ";
        size_t at = doc.find(tag);
        while (at != std::string::npos && which-- > 0) at = doc.find(tag, at + 1);
        if (at != std::string::npos) doc.replace(at, tag.size(), "<CALL:5>W7EDT ");
        return doc;
    };
    const size_t top = head.size();

    // New Log... and Open Log...: a save and an open panel, each a sheet on the window the table is in (its own; in a console frame,
    // the console's), not app-modal (HIG Sheets: a sheet for "a scoped task", such as "choosing a location to save it"); each
    // cancelled, nothing made or opened. The tests' answers put away while each is pressed; a panel run app-modal is ended by a
    // timer that runs in its loop too.
    {
        find();
        NSWindow *window = pane.window;
        bool modal = false, *ranModal = &modal;  // the timer's block sets it through the pointer (the waits' lambdas read it)
        NSTimer *watch = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *) {
            if (NSApp.modalWindow) *ranModal = true, [NSApp abortModal];
        }];
        [NSRunLoop.currentRunLoop addTimer:watch forMode:NSRunLoopCommonModes];
        std::string said;
        int sheets = 0;
        const std::string doc = H.doc;
        for (NSString *ident in @[ @"log.log.new", @"log.log.openfile" ]) {
            const char *answer = [ident isEqualToString:@"log.log.new"] ? "ADIFLINT_TEST_SAVE_DIR" : "ADIFLINT_TEST_OPEN_FILE";
            std::string kept = getenv(answer) ?: "";
            unsetenv(answer);
            logbookCommand(pane, @"log", ident);
            waitUntil([&] { return window.attachedSheet != nil || modal; }, 10);
            NSWindow *sheet = window.attachedSheet;
            bool ok = [sheet isKindOfClass:[ident isEqualToString:@"log.log.new"] ? NSSavePanel.class : NSOpenPanel.class] &&
                      sheet.sheetParent == window;
            sheets += ok;
            said += std::string(said.empty() ? "" : "; ") + ident.UTF8String + ": " +
                    (sheet ? NSStringFromClass(sheet.class).UTF8String : "no sheet") + " on " +
                    (window.identifier ?: window.title ?: @"?").UTF8String;
            if ([sheet isKindOfClass:NSSavePanel.class]) [(NSSavePanel *)sheet cancel:nil];
            waitUntil([&] { return window.attachedSheet == nil; }, 10);
            if (!kept.empty()) setenv(answer, kept.c_str(), 1);
        }
        [watch invalidate];
        CHECK(sheets == 2 && !modal && !window.attachedSheet && H.doc == doc,
              "Log Table %s: New Log... and Open Log... each a sheet on its window, cancelled with nothing made (%s)%s", where,
              said.c_str(), modal ? "; app-modal" : "");
    }
    const size_t belowIt = top + 2 * rec("K7TDX", "1000").size();  // just after K7AFS

    // A record arriving above the edited one, below it, and at the end; Return: the edit in its record, the log otherwise as
    // it was; then the rows shown, Return gone on to the row below the edited record.
    find();
    for (int place = 0; place < 3; ++place) {
        bool started = edit(base, "K7AFS");
        std::string arrived = arrive(rec("K9NEW", place == 0 ? "0900" : place == 1 ? "1015" : "1100"),
                                     place == 0 ? top : place == 1 ? belowIt : H.doc.size());
        bool waited = editing() && editedCall() == "K7AFS" && [gt.dataSource numberOfRowsInTableView:gt] == 4;
        press(@selector(insertNewline:));
        std::string below = gt.selectedRow >= 0 ? cell(gt, gt.selectedRow, callColumn()).UTF8String : "(none)";
        CHECK(started && waited && H.doc == edited(arrived, "K7AFS") && !editing() && below == (place == 1 ? "K9NEW" : "K7BKV"),
              "Log Table %s: a record arriving %s the edited one waits; Return writes the edit into its record (K7AFS), and nothing "
              "else (%s), then on to the row below (%s): %s",
              where, place == 0 ? "above" : place == 1 ? "below" : "at the end", H.doc == edited(arrived, "K7AFS") ? "so" : "not so",
              below.c_str(), calls().c_str());
    }

    // Tab and a click on another row, a record arriving above: as Return. Tab then edits the same record's next cell.
    {
        bool started = edit(base, "K7AFS");
        std::string arrived = arrive(rec("K9NEW", "0900"), top);
        press(@selector(insertTab:));
        std::string next = editedCall();
        bool band = editing() && [[gt.tableColumns[(NSUInteger)[gt columnForView:editing()]] title] isEqualToString:@"BAND"];
        press(@selector(cancelOperation:));
        CHECK(started && H.doc == edited(arrived, "K7AFS") && next == "W7EDT" && band,
              "Log Table %s: Tab, a record having arrived above: the edit in its record and nothing else (%s); its BAND edited next "
              "(in %s)", where, H.doc == edited(arrived, "K7AFS") ? "so" : "not so", next.c_str());
    }
    {
        bool started = edit(base, "K7AFS");
        std::string arrived = arrive(rec("K9NEW", "0900"), top);
        NSWindow *w = gt.window;
        NSInteger other = -1;
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            if ([cell(gt, r, callColumn()) isEqualToString:@"K7CCC"]) other = r;
        NSRect r = [gt frameOfCellAtColumn:[gt columnWithIdentifier:@"0"] row:other];  // its # cell, which isn't edited
        NSPoint p = [gt convertPoint:NSMakePoint(NSMidX(r), NSMidY(r)) toView:nil];
        auto mouse = [&](NSEventType type) {
            return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                  windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
        };
        [NSApp postEvent:mouse(NSEventTypeLeftMouseUp) atStart:NO];  // the table's click waits for it
        [w sendEvent:mouse(NSEventTypeLeftMouseDown)];
        pump(0.3);
        find();
        CHECK(started && other >= 0 && !editing() && H.doc == edited(arrived, "K7AFS") && [gt.dataSource numberOfRowsInTableView:gt] == 5,
              "Log Table %s: a click on another row, a record having arrived above: the edit in its record and nothing else (%s); "
              "the rows shown: %s", where, H.doc == edited(arrived, "K7AFS") ? "so" : "not so", calls().c_str());
    }

    // Its row's other actions while it is edited, a record having arrived above: they take the rows shown, which they find
    // among the rows given last as the edit does. Log Tools' Bulk Edit 1 Row... sets BAND in K7AFS only; Delete 1 QSO…, answered,
    // deletes it.
    {
        bool started = edit(base, "K7AFS");
        std::string arrived = arrive(rec("K9NEW", "0900"), top);
        logbookCommand(pane, @"tools", @"log.tools.bulk");
        pump(0.2);
        NSWindow *bw = windowTitled(@"Bulk Edit");
        NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array], *pops = [NSMutableArray array],
                       *boxes = [NSMutableArray array];
        collect(bw.contentView, NSComboBox.class, combos);
        collect(bw.contentView, NSTextField.class, fields);
        collect(bw.contentView, NSPopUpButton.class, pops);
        collect(bw.contentView, NSButton.class, boxes);
        for (NSPopUpButton *pb in pops)
            if ([pb indexOfItemWithTitle:@"Set a field"] >= 0) {
                [pb selectItemWithTitle:@"Set a field"];
                [pb sendAction:pb.action to:pb.target];
            }
        for (NSButton *b in boxes)
            if (([b.title isEqualToString:@"Only where"] || [b.title hasPrefix:@"Only where it is missing"]) && b.state == NSControlStateValueOn)
                [b performClick:nil];
        for (NSComboBox *c in combos)
            if ([c.placeholderString hasPrefix:@"e.g. MY_GRIDSQUARE"]) c.stringValue = @"BAND";
        for (NSTextField *f in fields)
            if ([f.placeholderString isEqualToString:@"new value"]) f.stringValue = @"17m";
        [findButton(bw.contentView, @"Preview") performClick:nil];
        [findButton(bw.contentView, @"Apply 1 Change") performClick:nil];
        pump(0.2);
        [bw orderOut:nil];
        std::string banded = arrived, line = rec("K7AFS", "1010");
        banded.replace(banded.find(line), line.size(), "<QSO_DATE:8>20261006 <TIME_ON:4>1010 <CALL:5>K7AFS <BAND:3>17m <MODE:2>CW <EOR>\n");
        follow(0, SC_MOD_INSERTTEXT);
        CHECK(started && H.doc == banded && editing() && editedCall() == "K7AFS",
              "Log Table %s: Log Tools' Bulk Edit 1 Row... while a cell is edited, a record having arrived above: BAND set in the edited "
              "record and nothing else (%s); the edit still open (%s)",
              where, H.doc == banded ? "so" : "not so", editedCall().c_str());
        H.doc = arrived;
        follow(0, SC_MOD_DELETETEXT);
        NSInteger del = [gt.menu indexOfItemWithTitle:@"Delete 1 QSO…"];
        if (del >= 0) [gt.menu performActionForItemAtIndex:del];
        const SheetQuestion asked = answerSheet(pane.window, @"Delete", @"Delete");
        pump(0.2);
        std::string gone = arrived;
        gone.erase(gone.find(rec("K7AFS", "1010")), rec("K7AFS", "1010").size());
        bool deleted = H.doc == gone;
        press(@selector(cancelOperation:));
        CHECK(started && del >= 0 && asked.ok && deleted && !editing() && calls() == "K9NEW K7TDX K7BKV K7CCC",
              "Log Table %s: Delete 1 QSO… while a cell is edited, a record having arrived above, asked (%s): the edited record "
              "deleted, no other (%s); Escape, then the rows: %s", where, asked.said.c_str(), deleted ? "so" : "not so", calls().c_str());
    }

    // Sort and Organize moves it while it is edited (by CALL, descending: K7AFS last).
    {
        bool started = edit(base, "K7AFS");
        run("Sort & Organize...");
        NSWindow *ow = windowTitled(@"Sort and Organize");
        NSMutableArray *combos = [NSMutableArray array], *pops = [NSMutableArray array], *boxes = [NSMutableArray array];
        collect(ow.contentView, NSComboBox.class, combos);
        collect(ow.contentView, NSPopUpButton.class, pops);
        collect(ow.contentView, NSButton.class, boxes);
        if (combos.count == 3 && pops.count == 3) {
            ((NSComboBox *)combos[0]).stringValue = @"CALL";
            ((NSComboBox *)combos[1]).stringValue = @"";
            ((NSComboBox *)combos[2]).stringValue = @"";
            [(NSPopUpButton *)pops[0] selectItemWithTitle:@"Descending"];
        }
        for (NSButton *b in boxes)
            if ([b.title hasPrefix:@"Put the fields"] && b.state == NSControlStateValueOn) [b performClick:nil];
        [findButton(ow.contentView, @"Apply") performClick:nil];
        pump(0.2);
        [ow orderOut:nil];
        follow(0, SC_MOD_INSERTTEXT);
        std::string sorted = H.doc;
        bool moved = sorted.find("K7AFS") > sorted.find("K7BKV") && editing() && editedCall() == "K7AFS";
        press(@selector(insertNewline:));
        CHECK(started && moved && H.doc == edited(sorted, "K7AFS") && !editing(),
              "Log Table %s: Sort and Organize moves the edited record (%s); Return writes the edit into it and nothing else (%s): %s",
              where, moved ? "K7AFS last" : "not moved", H.doc == edited(sorted, "K7AFS") ? "so" : "not so", calls().c_str());
    }

    // The edited record deleted (in the editor, or by an undo) while it is edited: Return writes nothing, and says so.
    {
        bool started = edit(base, "K7AFS");
        size_t at = H.doc.find(rec("K7AFS", "1010"));
        H.doc.erase(at, rec("K7AFS", "1010").size());
        follow((intptr_t)at, SC_MOD_DELETETEXT);
        std::string deleted = H.doc;
        press(@selector(insertNewline:));
        CHECK(started && H.doc == deleted && !editing() && status() == notWritten,
              "Log Table %s: the edited record deleted meanwhile: Return writes nothing (%s), and the status line says so: %s", where,
              H.doc == deleted ? "so" : "written", status().c_str());
    }

    // Two records the same by the key (CALL, date, time, band, mode): told apart only by their order, which the log changing
    // meanwhile may change, so the edit is written into neither. Unchanged, the one edited takes it.
    {
        const std::string twins = base + rec("K7AFS", "1010", "<NAME:3>BOB ");
        bool started = edit(twins, "K7AFS", 1);
        press(@selector(insertNewline:));
        bool second = H.doc == edited(twins, "K7AFS", 1);
        started &= edit(twins, "K7AFS", 1);
        std::string arrived = arrive(rec("K7AFS", "1010", "<NAME:3>SUE "), top);
        press(@selector(insertNewline:));
        CHECK(started && second && H.doc == arrived && status() == notWritten,
              "Log Table %s: a record the same as another by its key: edited, it takes the edit (%s); with a third arriving above "
              "meanwhile, neither does (%s), and the status line says so: %s",
              where, second ? "the second" : "not so", H.doc == arrived ? "nothing written" : "written", status().c_str());
    }

    // The log's fields change while it is edited (a record with a field the log hadn't): its columns are made again, which ends
    // the edit, written nowhere; the status line says so.
    {
        bool started = edit(base, "K7AFS");
        std::string arrived = arrive(rec("K9NEW", "0900", "<RST_RCVD:3>579 "), top);
        pump(0.1);
        bool columns = false;
        for (NSTableColumn *c in gt.tableColumns) columns |= [c.title isEqualToString:@"RST_RCVD"];
        CHECK(started && H.doc == arrived && !editing() && columns && calls() == "K9NEW K7TDX K7AFS K7BKV K7CCC" && status() == notWritten,
              "Log Table %s: the log's fields changed while a cell is edited: its columns made again (%s), the edit written "
              "nowhere (%s), and the status line says so: %s",
              where, columns ? "with RST_RCVD" : "not", H.doc == arrived ? "so" : "written", status().c_str());
    }

    // The log changed a moment before Return, the table not following it yet: the edit finds its record in the log as it is.
    {
        bool started = edit(base, "K7AFS");
        H.doc.insert(top, rec("K9NEW", "0900"));  // no notice yet: the table shows the log as it was
        std::string changed = H.doc;
        bool before = calls() == "K7TDX K7AFS K7BKV K7CCC";
        press(@selector(insertNewline:));
        std::string below = gt.selectedRow >= 0 ? cell(gt, gt.selectedRow, callColumn()).UTF8String : "(none)";
        CHECK(started && before && H.doc == edited(changed, "K7AFS") && below == "K7BKV",
              "Log Table %s: the log changed just before Return (the table not yet following): the edit in its record and nothing "
              "else (%s), then on to the row below it (%s)", where, H.doc == edited(changed, "K7AFS") ? "so" : "not so", below.c_str());
        follow(0, SC_MOD_INSERTTEXT);
    }

    // In a console frame: the frame closed while a cell is edited, a record having arrived above: the edit written into its record.
    if (closeFrame) {
        bool started = edit(base, "K7AFS");
        std::string arrived = arrive(rec("K9NEW", "0900"), top);
        closeFrame();
        find();
        CHECK(started && H.doc == edited(arrived, "K7AFS"), "Log Table %s: its frame closed while a cell is edited, a record having arrived "
              "above: the edit in its record and nothing else (%s)", where, H.doc == edited(arrived, "K7AFS") ? "so" : "not so");
    }

    [gt.window makeFirstResponder:nil];
    H.doc = was;
    follow(0, SC_MOD_DELETETEXT);
}

#pragma mark - The features log in the Log Table

void features() {
    CHECK(ini().find("tableSort=TIME_ON:a") != std::string::npos, "the Log Table sort is saved:\n%s", ini().c_str());
    openPanel(@"logtable");
    NSWindow *tw = windowTitled(@"Log Table");
    NSTableView *t = tw ? findTable(tw.contentView) : nil;
    if (NEED(t, "the Log Table opens, with its table")) {
        NSSortDescriptor *sd = t.sortDescriptors.firstObject;
        CHECK(sd && [sd.key isEqualToString:@"2"] && sd.ascending, "the saved sort is applied (%s)", sd.key.UTF8String);
        CHECK([cell(t, 0, @"1") isEqualToString:@"2026-10-06"] && [cell(t, 0, @"2") isEqualToString:@"22:50"],
              "dates and times readable: %s %s", cell(t, 0, @"1").UTF8String, cell(t, 0, @"2").UTF8String);
        NSTextField *f = [t viewAtColumn:[t columnWithIdentifier:@"2"] row:0 makeIfNecessary:YES];
        CHECK(f.editable, "value cells are editable");
        int undo = H.undoActions;
        f.stringValue = @"22:51";
        [f sendAction:f.action to:f.target];
        pump(0.5);
        CHECK(has("<CALL:4>K1AD <QSO_DATE:8>20261006 <TIME_ON:4>2251 ") && H.undoActions == undo + 1,
              "TIME_ON edited as 2251 in one undo step");
        CHECK(has("<QRZCOM_QSO_UPLOAD_STATUS:1>M"), "the edited, uploaded QSO stays marked modified (M)");
        NSMenu *menu = t.headerView.menu;
        NSInteger gi = [menu indexOfItemWithTitle:@"GRIDSQUARE"];
        CHECK(menu && gi >= 0 && menu.itemArray[(NSUInteger)gi].state == NSControlStateValueOn, "heading menu lists GRIDSQUARE, ticked");
        if (gi >= 0) {
            [menu performActionForItemAtIndex:gi];
            pump(0.1);
            bool shown = false;
            for (NSTableColumn *c in t.tableColumns) shown |= [c.title isEqualToString:@"GRIDSQUARE"];
            CHECK(!shown && ini().find("tableHidden=GRIDSQUARE") != std::string::npos, "GRIDSQUARE hidden and remembered");
            gi = [menu indexOfItemWithTitle:@"GRIDSQUARE"];
            if (gi >= 0) [menu performActionForItemAtIndex:gi];
            pump(0.1);
            shown = false;
            for (NSTableColumn *c in t.tableColumns) shown |= [c.title isEqualToString:@"GRIDSQUARE"];
            CHECK(shown, "and shown again");
        }
        // The summary in the status line while nothing else is said (its own window, the log's numbers after its QSOs; the status
        // bar's in a console), the help behind the info button; Hide Buttons in the headings' menu, kept (Add Row, still in the
        // rows' menu).
        {
            NSView *help = viewWithIdentifier(tw.contentView, @"table.help");
            NSString *helpText = [help respondsToSelector:NSSelectorFromString(@"details")] ? [help valueForKey:@"details"] : @"";
            const std::string line = status(tw);
            CHECK(!viewWithIdentifier(tw.contentView, @"table.count") && helpText.length && line.find(" QSOs \u00b7 ") != std::string::npos,
                  "the Log Table: no summary above it; its status line says %s; the info button: %s", line.c_str(), helpText.UTF8String);
            NSButton *exportButton = findButton(tw.contentView, @"Add Row");
            [menu.delegate menuNeedsUpdate:menu];  // as it opens
            NSMenuItem *hide = nil;
            for (NSMenuItem *mi in menu.itemArray)
                if ([mi.identifier isEqualToString:@"pane.buttons"]) hide = mi;
            CHECK(exportButton && !exportButton.isHiddenOrHasHiddenAncestor && [hide.title isEqualToString:@"Hide Buttons"],
                  "the headings' menu offers Hide Buttons (%s)", hide.title.UTF8String);
            if (hide) [menu performActionForItemAtIndex:[menu indexOfItem:hide]];
            pump(0.2);
            CHECK(exportButton.isHiddenOrHasHiddenAncestor && iniValue("tableButtonsHidden") == "1", "Hide Buttons: hidden and kept (%s)",
                  iniValue("tableButtonsHidden").c_str());
            [menu.delegate menuNeedsUpdate:menu];
            hide = nil;
            for (NSMenuItem *mi in menu.itemArray)
                if ([mi.identifier isEqualToString:@"pane.buttons"]) hide = mi;
            CHECK([hide.title isEqualToString:@"Show Buttons"], "then Show Buttons (%s)", hide.title.UTF8String);
            if (hide) [menu performActionForItemAtIndex:[menu indexOfItem:hide]];
            pump(0.2);
            CHECK(!exportButton.isHiddenOrHasHiddenAncestor && iniValue("tableButtonsHidden") != "1", "Show Buttons: shown again");
        }
        // Export's QSOs Shown as CSV…: the rows shown saved as a CSV file named after the log (the save dialog replaced by
        // ADIFLINT_TEST_SAVE_DIR), what came of it in the table's own status line.
        NSString *outDir = [tmp stringByAppendingPathComponent:@"table-csv"];
        [NSFileManager.defaultManager createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
        const char *saveDir = getenv("ADIFLINT_TEST_SAVE_DIR");
        const std::string saveDirWas = saveDir ? saveDir : "";  // the earlier parts' answer, put back for the parts after
        setenv("ADIFLINT_TEST_SAVE_DIR", outDir.UTF8String, 1);
        const bool exportCsv = logbookCommand(tw.contentView, @"export", @"log.export.shown.csv");
        if (saveDir) setenv("ADIFLINT_TEST_SAVE_DIR", saveDirWas.c_str(), 1);
        else unsetenv("ADIFLINT_TEST_SAVE_DIR");
        NSString *name = [[@(H.path.c_str()) lastPathComponent].stringByDeletingPathExtension stringByAppendingPathExtension:@"csv"];
        NSString *saved = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding
                                                       error:nil];
        std::string said = status(tw);
        CHECK(exportCsv && [saved containsString:@"K1AD"] && said.find("Saved ") == 0 && said.find(name.UTF8String) != std::string::npos,
              "Export's QSOs Shown as CSV…: %s saved (%s), said in its status line: %s", name.UTF8String, saved.length ? "yes" : "no",
              said.c_str());
        // On an empty log # is alone, the last column, which takes up the frame's width when the table is sized (here set as a
        // narrower frame's resizing left it); the log's fields back again bring # at its own width, not that stretch, so they show.
        {
            const std::string log = H.doc;
            auto swap = [&](const std::string &doc) {
                int checked = gDocChecks;
                H.doc = doc;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                documentFollowed(checked);
                [tw.contentView layoutSubtreeIfNeeded];
            };
            swap("empty\n<ADIF_VER:5>3.1.7\n<EOH>\n");
            const bool alone = t.numberOfColumns == 1;
            [t tableColumnWithIdentifier:@"0"].width = NSWidth(t.enclosingScrollView.contentView.bounds) - 150;
            swap(log);
            const CGFloat back = [t tableColumnWithIdentifier:@"0"].width;
            CHECK(alone && t.tableColumns.count > 1 && back < 100, "after an empty log (# %s), # at its own width with the fields (%.0f, %ld columns)",
                  alone ? "alone" : "not alone", back, (long)t.tableColumns.count);
        }
        [tw.contentView layoutSubtreeIfNeeded];
        snapshot(tw, "log-table-edit");
        [tw orderOut:nil];
    }
}

#pragma mark - A spreadsheet

void spreadsheet() {
    H.doc = "grid\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
            "<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
            "<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>40m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>\n";
    H.path = "/tmp/grid.adi";
    H.pos = 0;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    openPanel(@"logtable");
    NSWindow *gw = windowTitled(@"Log Table");
    NSTableView *gt = gw ? findTable(gw.contentView) : nil;
    id tw = gt.delegate;
    auto has = [](const std::string &x) { return H.doc.find(x) != std::string::npos; };
    auto colOf = [&](NSString *title) -> NSInteger {
        for (NSTableColumn *c in gt.tableColumns)
            if ([c.title isEqualToString:title]) return c.identifier.integerValue;
        return -1;
    };
    auto shownCol = [&](NSString *title) { return [gt columnWithIdentifier:[NSString stringWithFormat:@"%ld", (long)colOf(title)]]; };
    auto key = [&](unsigned short code, NSString *chars, NSEventModifierFlags mods) {
        NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
                                  windowNumber:gw.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars
                                     isARepeat:NO keyCode:code];
        [gt keyDown:e];
    };
    // The cell being edited: the field editor's delegate (a view-based table has no editedRow).
    auto editing = [&]() -> NSTextField * {
        id fr = gw.firstResponder;
        if (![fr isKindOfClass:NSTextView.class]) return nil;
        id f = ((NSTextView *)fr).delegate;
        return [f isKindOfClass:NSTextField.class] && [(NSView *)f isDescendantOf:gt] ? (NSTextField *)f : nil;
    };
    auto editedRow = [&]() { return editing() ? [gt rowForView:editing()] : (NSInteger)-1; };
    auto editedCol = [&]() { return editing() ? [gt columnForView:editing()] : (NSInteger)-1; };
    auto editor = [&]() { return editing() ? (NSTextView *)gw.firstResponder : (NSTextView *)nil; };
    auto command = [&](SEL sel) {  // a key pressed while a cell is edited
        NSTextField *field = editing();
        return field ? (BOOL)[tw control:field textView:editor() doCommandBySelector:sel] : NO;
    };
    auto menuItem = [&](NSMenu *menu, NSString *title) {
        NSInteger i = [menu indexOfItemWithTitle:title];
        CHECK(i >= 0, "menu item %s", title.UTF8String);
        if (i >= 0) [menu performActionForItemAtIndex:i];
        pump(0.1);
    };
    auto select = [&](std::vector<NSInteger> rows) {
        NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
        for (NSInteger r : rows) [set addIndex:(NSUInteger)r];
        [gt selectRowIndexes:set byExtendingSelection:NO];
    };
    CHECK(gt && [tw valueForKey:@"spreadsheet"] && [[tw valueForKey:@"spreadsheet"] boolValue], "the Log Table is a spreadsheet");
    if (gt) {
        // Return edits the active cell; Tab saves and edits the next cell; Return saves and moves down.
        select({0});
        [tw setValue:@(colOf(@"CALL")) forKey:@"activeColumn"];
        int undo = H.undoActions;
        key(36, @"\r", 0);
        CHECK(editedRow() == 0 && editedCol() == shownCol(@"CALL"), "Return edits CALL (%ld, %ld)", (long)editedRow(),
              (long)editedCol());
        editor().string = @"k1ax";
        CHECK(command(@selector(insertTab:)) && has("<CALL:4>k1ax <QSO_DATE") && editedCol() == shownCol(@"BAND"),
              "Tab saved CALL and edits BAND:\n%s", H.doc.c_str());
        editor().string = @"17m";
        CHECK(command(@selector(insertNewline:)) && has("<BAND:3>17m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n<CALL:4>K1BB") &&
                  editedRow() == -1 && gt.selectedRow == 1 && H.undoActions == undo + 2,
              "Return saved BAND and moved down; one undo step per cell");
        // Typing starts editing the active cell with the character; Esc puts the value back.
        key(18, @"1", 0);
        CHECK(editedRow() == 1 && [editor().string isEqualToString:@"1"], "typing starts editing");
        CHECK(command(@selector(cancelOperation:)) && editedRow() == -1 &&
                  has("<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m"),
              "Esc leaves BAND as it was");
        snapshot(gw, "log-table-grid");

        // Fill Down: the first selected row's MODE to the others.
        select({0, 1, 2});
        [tw setValue:@(colOf(@"MODE")) forKey:@"activeColumn"];
        menuItem(gt.menu, @"Fill Down");
        CHECK(has("<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>40m <MODE:2>CW"), "MODE filled down:\n%s", H.doc.c_str());

        // Copy: the selected rows with a heading row, tab-separated, dates and times readable.
        select({0, 1});
        [gClipboard clearContents];
        menuItem(gt.menu, @"Copy");
        NSString *copied = [gClipboard stringForType:NSPasteboardTypeString];
        CHECK([copied hasPrefix:@"QSO_DATE\tTIME_ON\tCALL\tBAND\tMODE\tSTATION_CALLSIGN\r\n2026-10-06\t22:00\tk1ax\t17m\tCW\tKW9D\r\n"],
              "copied:\n%s", copied.UTF8String);

        // Paste with a heading row and nothing selected: new QSOs at the end.
        [gClipboard clearContents];
        [gClipboard setString:@"CALL\tQSO_DATE\tTIME_ON\tBAND\tMODE\r\nN0NEW\t2026-10-07\t01:15\t40m\tSSB\r\n" forType:NSPasteboardTypeString];
        [gt deselectAll:nil];
        undo = H.undoActions;
        menuItem(gt.menu, @"Paste");
        CHECK(has("<CALL:5>N0NEW <QSO_DATE:8>20261007 <TIME_ON:4>0115 <BAND:3>40m <MODE:3>SSB <EOR>") && H.undoActions == undo + 1,
              "pasted rows become new QSOs:\n%s", H.doc.c_str());
        // Paste a block of cells from the active cell down.
        [gClipboard clearContents];
        [gClipboard setString:@"15m\tFT8\r\n10m\tSSB\r\n" forType:NSPasteboardTypeString];
        select({1});
        [tw setValue:@(colOf(@"BAND")) forKey:@"activeColumn"];
        menuItem(gt.menu, @"Paste");
        CHECK(has("<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>15m <MODE:3>FT8") &&
                  has("<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>10m <MODE:3>SSB"),
              "a block pasted into BAND and MODE of two rows:\n%s", H.doc.c_str());

        // Delete clears the active cell; Command-Delete deletes the rows.
        select({2});
        [tw setValue:@(colOf(@"STATION_CALLSIGN")) forKey:@"activeColumn"];
        key(51, @"\x7f", 0);
        CHECK(has("<BAND:3>10m <MODE:3>SSB <EOR>"), "Delete removed STATION_CALLSIGN from K1CC:\n%s", H.doc.c_str());
        NSInteger newRow = -1;
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            if ([cell(gt, r, [NSString stringWithFormat:@"%ld", (long)colOf(@"CALL")]) isEqualToString:@"N0NEW"]) newRow = r;
        select({newRow});
        key(51, @"\x7f", NSEventModifierFlagCommand);
        CHECK(!has("N0NEW") && has("K1CC"), "Command-Delete deleted N0NEW only");

        // Add Row: today's date and time, the station's fields, and CALL being edited.
        [findButton(gw.contentView, @"Add Row") performClick:nil];
        pump(0.1);
        CHECK(editedCol() == shownCol(@"CALL") && has("<QSO_DATE:8>" + utcDate()), "Add Row: a new QSO, CALL edited (%ld)",
              (long)editedCol());
        if (editedRow() >= 0) {
            editor().string = @"W9NEW";
            command(@selector(insertNewline:));
        }
        // The last record had STATION_CALLSIGN cleared above, so BAND and MODE are what carry over.
        size_t w9 = H.doc.find("<CALL:5>W9NEW");
        size_t w9b = w9 == std::string::npos ? 0 : H.doc.rfind("\n", w9) + 1;
        CHECK(w9 != std::string::npos &&
                  H.doc.compare(w9b, std::string("<QSO_DATE:8>" + utcDate()).size(), "<QSO_DATE:8>" + utcDate()) == 0 &&
                  H.doc.find("<BAND:3>10m <MODE:3>SSB", w9b) < w9,
              "the new QSO: today's date, BAND and MODE carried from the last record, CALL typed:\n%s", H.doc.c_str());

        // Add a field as a column, fill one cell, then remove the field from every record.
        menuItem(gt.headerView.menu, @"Add Field…");
        NSMutableArray *combos = [NSMutableArray array];
        collect(gw.contentView, NSComboBox.class, combos);
        NSComboBox *addName = nil;
        for (NSComboBox *c in combos)
            if ([c.placeholderString isEqualToString:@"e.g. RST_SENT"]) addName = c;
        CHECK(addName && !addName.superview.hidden, "Add field row shown");
        addName.stringValue = @"rst_sent";
        [findButton(gw.contentView, @"Add Column") performClick:nil];
        pump(0.1);
        CHECK(colOf(@"RST_SENT") > 0 && [[tw valueForKey:@"activeColumn"] integerValue] == colOf(@"RST_SENT"),
              "RST_SENT column added and active");
        select({0});
        key(36, @"\r", 0);
        editor().string = @"599";
        command(@selector(insertNewline:));
        CHECK(has("<CALL:4>k1ax") && has("<RST_SENT:3>599 <EOR>"), "RST_SENT typed into the new column:\n%s", H.doc.c_str());
        void (^menuOpen)(NSInteger) = [tw valueForKey:@"onHeaderMenuOpen"];
        menuOpen(colOf(@"RST_SENT"));
        menuItem(gt.headerView.menu, @"Remove RST_SENT from Every Record");
        CHECK(!has("RST_SENT") && colOf(@"RST_SENT") < 0, "RST_SENT removed from every record");
        [gw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(gw.contentView) == 0, "Log Table controls do not overlap (%d)", overlaps(gw.contentView));
        {
            std::string hl;
            CHECK(noErrors(&hl), "the log is clean after all that: %s", hl.c_str());
        }
        [gw orderOut:nil];
    }
}

#pragma mark - An edit goes into the record edited

void edits() {
    openPanel(@"logtable");
    pump(0.3);
    auto pane = []() -> NSView * {
        NSWindow *lw = windowTitled(@"Log Table");
        return lw ? panelView(lw) : nil;
    };
    CHECK(pane() && findTable(pane()) && panelShown(windowTitled(@"Log Table")), "the Log Table on its own, for its edits");
    editChecks("on its own", pane, nullptr);
    [findButton(pane(), @"Close") performClick:nil];
    pump(0.2);
}

#pragma mark - Just after a change, and across a column rebuild

// The row actions, Bulk Edit 1 Row... and the headings' Remove FIELD from Every Record, the log having changed a moment before (the
// table follows it a moment late, so its rows and columns may be a refresh behind): each writes into the records chosen, found in the
// log as it is, or into none and says so; Remove FIELD removes the field the menu was opened over, by its name.
void rows() {
    auto rec = [](const char *call, const char *time, const char *comment, const char *extra = "") {
        return "<QSO_DATE:8>20261006 <TIME_ON:4>" + std::string(time) + " <CALL:" + std::to_string(std::strlen(call)) + ">" + call +
               " <BAND:3>20m <MODE:2>CW <COMMENT:" + std::to_string(std::strlen(comment)) + ">" + comment + " " + extra + "<EOR>\n";
    };
    const std::string was = H.doc, head = "rows\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    const std::string base = head + rec("K7TDX", "1000", "one") + rec("K7AFS", "1010", "two") + rec("K7BKV", "1020", "three") +
                             rec("K7CCC", "1030", "four");
    const size_t top = head.size();
    const std::string rowsNotWritten = "Not written: the table changed as you chose these rows. Find their records and choose them again.";
    openPanel(@"logtable");
    NSWindow *lw = windowTitled(@"Log Table");
    NSView *pane = lw ? panelView(lw) : nil;
    NSTableView *gt = pane ? findTable(pane) : nil;
    id tw = gt.delegate;
    CHECK(gt && tw, "the Log Table on its own, for its row actions just after a change");
    if (!gt) return;
    auto follow = [&]() {  // the log changed, with Scintilla's notice: the table follows a moment later
        int checked = gDocChecks;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    auto colOf = [&](NSString *title) -> NSInteger {
        for (NSTableColumn *c in gt.tableColumns)
            if ([c.title isEqualToString:title]) return c.identifier.integerValue;
        return -1;
    };
    auto select = [&](std::vector<std::string> calls, NSString *column) {
        [gt.window makeFirstResponder:nil];
        NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
        NSString *callColumn = [NSString stringWithFormat:@"%ld", (long)colOf(@"CALL")];
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            for (const std::string &c : calls)
                if ([cell(gt, r, callColumn) isEqualToString:@(c.c_str())]) [set addIndex:(NSUInteger)r];
        [gt selectRowIndexes:set byExtendingSelection:NO];
        if (column) [tw setValue:@(colOf(column)) forKey:@"activeColumn"];
        return set.count == calls.size();
    };
    auto shown = [&](const std::string &doc) {  // the log `doc`, the table showing it
        H.doc = doc;
        follow();
    };
    // A record typed above the others in the editor: Scintilla's notice, and the action at once, before the table follows.
    auto arriveAbove = [&]() {
        H.doc.insert(top, rec("K9NEW", "0900", "new"));
        notify(SCN_MODIFIED, 0, (intptr_t)top, SC_MOD_INSERTTEXT);
        return H.doc;
    };
    auto menuItem = [&](NSMenu *menu, NSString *prefix) {
        for (NSInteger i = 0; i < menu.numberOfItems; ++i)
            if ([[menu itemAtIndex:i].title hasPrefix:prefix]) {
                [menu performActionForItemAtIndex:i];
                return true;
            }
        return false;
    };
    auto lineOf = [](const std::string &doc, const char *call) {
        size_t at = doc.find("<CALL:" + std::to_string(std::strlen(call)) + ">" + call + " ");
        if (at == std::string::npos) return std::string();
        size_t b = doc.rfind('\n', at) + 1, e = doc.find('\n', at);
        return doc.substr(b, e - b + 1);
    };
    // `now` is `before` but for `call`'s record, whose line has `has` (and not `hasNot`).
    auto onlyIn = [&](const std::string &now, const std::string &before, const char *call, const std::string &has, const std::string &hasNot) {
        std::string mine = lineOf(now, call), old = lineOf(before, call);
        if (mine.empty() || old.empty()) return false;
        std::string expect = before;
        expect.replace(expect.find(old), old.size(), mine);
        return now == expect && mine.find(has) != std::string::npos && (hasNot.empty() || mine.find(hasNot) == std::string::npos);
    };
    auto status = [&]() { return std::string(labelWithLines(pane, 4).UTF8String); };
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and the table follows

    // Fill Down, Clear Cells, Paste and Delete 1 QSO… (answered), a record having arrived above the rows chosen a moment before.
    shown(base);
    bool chosen = select({"K7AFS", "K7CCC"}, @"COMMENT");
    std::string arrived = arriveAbove();
    bool menu = menuItem(gt.menu, @"Fill Down");
    CHECK(chosen && menu && onlyIn(H.doc, arrived, "K7CCC", "<COMMENT:3>two ", ""),
          "Log Table, just after a change: Fill Down writes K7AFS's COMMENT into K7CCC, the row chosen, and nothing else:\n%s", H.doc.c_str());
    shown(base);
    chosen = select({"K7BKV"}, @"COMMENT");
    arrived = arriveAbove();
    menu = menuItem(gt.menu, @"Clear Cells");
    CHECK(chosen && menu && onlyIn(H.doc, arrived, "K7BKV", "<BAND:3>20m", "<COMMENT"),
          "Log Table, just after a change: Clear Cells clears K7BKV's COMMENT, the row chosen, and nothing else:\n%s", H.doc.c_str());
    shown(base);
    chosen = select({"K7BKV"}, @"COMMENT");
    [gClipboard clearContents];
    [gClipboard setString:@"pasted" forType:NSPasteboardTypeString];
    arrived = arriveAbove();
    menu = menuItem(gt.menu, @"Paste");
    CHECK(chosen && menu && onlyIn(H.doc, arrived, "K7BKV", "<COMMENT:6>pasted ", ""),
          "Log Table, just after a change: Paste writes into K7BKV, the row chosen, and nothing else:\n%s", H.doc.c_str());
    // Delete by its title's start alone: the count in it is the last opening's (another surface may have opened it on two rows).
    shown(base);
    chosen = select({"K7BKV"}, nil);
    arrived = arriveAbove();
    menu = menuItem(gt.menu, @"Delete ") && answerSheet(lw, @"Delete", @"Delete").ok;
    std::string deleted = arrived;
    deleted.erase(deleted.find(lineOf(arrived, "K7BKV")), lineOf(arrived, "K7BKV").size());
    CHECK(chosen && menu && H.doc == deleted,
          "Log Table, just after a change: Delete 1 QSO…, answered, deletes K7BKV, the row chosen, and no other:\n%s", H.doc.c_str());

    // The row chosen gone from the log a moment before (deleted in the editor, or by an undo): nothing written, and said.
    shown(base);
    chosen = select({"K7BKV"}, nil);
    H.doc.erase(H.doc.find(lineOf(base, "K7BKV")), lineOf(base, "K7BKV").size());
    notify(SCN_MODIFIED, 0, (intptr_t)top, SC_MOD_DELETETEXT);
    std::string gone = H.doc;
    menu = menuItem(gt.menu, @"Delete ") && answerSheet(lw, @"Delete", @"Delete").ok;
    CHECK(chosen && menu && H.doc == gone && status() == rowsNotWritten,
          "Log Table, the row chosen gone a moment before: Delete 1 QSO…, answered, writes nothing (%s), and says so: %s",
          H.doc == gone ? "so" : "written", status().c_str());

    // Log Tools' Bulk Edit 1 Row... just after a change: the record chosen, found in the log as it is.
    shown(base);
    chosen = select({"K7BKV"}, nil);
    arrived = arriveAbove();
    logbookCommand(pane, @"tools", @"log.tools.bulk");
    NSWindow *bw = windowTitled(@"Bulk Edit");
    NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array], *pops = [NSMutableArray array],
                   *boxes = [NSMutableArray array];
    collect(bw.contentView, NSComboBox.class, combos);
    collect(bw.contentView, NSTextField.class, fields);
    collect(bw.contentView, NSPopUpButton.class, pops);
    collect(bw.contentView, NSButton.class, boxes);
    for (NSPopUpButton *pb in pops)
        if ([pb indexOfItemWithTitle:@"Set a field"] >= 0) {
            [pb selectItemWithTitle:@"Set a field"];
            [pb sendAction:pb.action to:pb.target];
        }
    for (NSButton *b in boxes)
        if (([b.title isEqualToString:@"Only where"] || [b.title hasPrefix:@"Only where it is missing"]) && b.state == NSControlStateValueOn)
            [b performClick:nil];
    for (NSComboBox *c in combos)
        if ([c.placeholderString hasPrefix:@"e.g. MY_GRIDSQUARE"]) c.stringValue = @"BAND";
    for (NSTextField *f in fields)
        if ([f.placeholderString isEqualToString:@"new value"]) f.stringValue = @"17m";
    press(findButton(bw.contentView, @"Preview"));
    press(findButton(bw.contentView, @"Apply 1 Change"));
    [bw orderOut:nil];
    CHECK(chosen && bw && onlyIn(H.doc, arrived, "K7BKV", "<BAND:3>17m", ""),
          "Log Table, just after a change: Bulk Edit 1 Row... sets BAND in K7BKV, the row chosen, and nothing else:\n%s", H.doc.c_str());

    // Remove FIELD from Every Record, the columns made again while its menu is open: a field arriving before COMMENT (NAME) moves
    // COMMENT's column; the field the menu opened over is removed, and no other. And the field gone meanwhile: removed from none.
    shown(base);
    void (^menuOpen)(NSInteger) = [tw valueForKey:@"onHeaderMenuOpen"];
    menuOpen(colOf(@"COMMENT"));
    H.doc.insert(top, rec("K9NEW", "0900", "new", "<NAME:3>BOB "));
    follow();
    bool moved = colOf(@"NAME") > 0 && colOf(@"NAME") < colOf(@"COMMENT");
    menu = menuItem(gt.headerView.menu, @"Remove ");
    CHECK(moved && menu && H.doc.find("<COMMENT") == std::string::npos && H.doc.find("<NAME:3>BOB ") != std::string::npos,
          "Log Table: Remove COMMENT from Every Record, the columns made again while its menu was open (NAME before it now): COMMENT "
          "removed, NAME kept:\n%s", H.doc.c_str());
    shown(base);
    menuOpen = [tw valueForKey:@"onHeaderMenuOpen"];
    menuOpen(colOf(@"COMMENT"));
    std::string none = base;
    for (size_t at; (at = none.find("<COMMENT:")) != std::string::npos;) none.erase(at, none.find(' ', at) + 1 - at);
    H.doc = none;
    follow();
    menu = menuItem(gt.headerView.menu, @"Remove ");
    CHECK(menu && H.doc == none && status() == "No record has COMMENT.",
          "Log Table: Remove COMMENT from Every Record, COMMENT gone from the log while its menu was open: nothing written (%s), and "
          "said: %s", H.doc == none ? "so" : "written", status().c_str());

    // The rows' menu acts on what was right-clicked, taken as it opens: a right-click outside the selection chooses the row clicked
    // (AppKit's willOpenMenu:withEvent:, "such as making a selection"), and an editable column clicked becomes the active one; Remove
    // names the field of the column clicked. AppKit asks the table for its menu at the click and tells it the menu opens; once an
    // item is chosen it may tell it the menu closed before it sends the item's action, so `choose` does both, in that order.
    auto rightClick = [&](const char *call, NSString *column) {  // column nil: the # column
        NSString *callColumn = [NSString stringWithFormat:@"%ld", (long)colOf(@"CALL")];
        NSInteger row = -1;
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
            if ([cell(gt, r, callColumn) isEqualToString:@(call)]) row = r;
        NSInteger col = [gt columnWithIdentifier:column ? [NSString stringWithFormat:@"%ld", (long)colOf(column)] : @"0"];
        if (row < 0 || col < 0) return false;
        NSRect r = [gt frameOfCellAtColumn:col row:row];
        NSEvent *e = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:[gt convertPoint:NSMakePoint(NSMidX(r), NSMidY(r)) toView:nil]
                                   modifierFlags:0 timestamp:0 windowNumber:gt.window.windowNumber context:nil eventNumber:0 clickCount:1
                                        pressure:1];
        NSMenu *m = [gt menuForEvent:e];
        if (!m) return false;
        [gt willOpenMenu:m withEvent:e];
        if ([m.delegate respondsToSelector:@selector(menuNeedsUpdate:)]) [m.delegate menuNeedsUpdate:m];
        return true;
    };
    auto choose = [&](NSString *prefix) {  // an item of the open rows' menu
        [gt didCloseMenu:gt.menu withEvent:nil];
        return menuItem(gt.menu, prefix);
    };
    auto removeItem = [&]() -> NSMenuItem * {
        for (NSMenuItem *item in gt.menu.itemArray)
            if ([item.title hasPrefix:@"Remove "]) return item;
        return nil;
    };
    auto calls = [&]() {  // the selected rows, by CALL
        std::string out;
        NSString *callColumn = [NSString stringWithFormat:@"%ld", (long)colOf(@"CALL")];
        NSIndexSet *set = gt.selectedRowIndexes;
        for (NSUInteger i = set.firstIndex; i != NSNotFound; i = [set indexGreaterThanIndex:i])
            out += std::string(out.empty() ? "" : " ") + cell(gt, (NSInteger)i, callColumn).UTF8String;
        return out;
    };
    // CALL's cell clicked, then a right-click on K7BKV's COMMENT: Remove names COMMENT and removes it, not CALL.
    shown(base);
    chosen = select({"K7AFS"}, @"CALL");
    bool clicked = rightClick("K7BKV", @"COMMENT");
    NSString *title = removeItem().title;
    bool enabled = removeItem().enabled;
    menu = choose(@"Remove ");
    std::string noComment = base;
    for (size_t at; (at = noComment.find("<COMMENT:")) != std::string::npos;) noComment.erase(at, noComment.find(' ', at) + 1 - at);
    CHECK(chosen && clicked && menu && [title isEqualToString:@"Remove COMMENT from Every Record"] && enabled && H.doc == noComment,
          "Log Table, the rows' menu: CALL's cell clicked, then a right-click on K7BKV's COMMENT: \"%s\" (%s) removes COMMENT, and "
          "nothing else:\n%s", title.UTF8String, enabled ? "enabled" : "disabled", H.doc.c_str());
    // Rows chosen, then a right-click on another: Delete 1 QSO…, answered, deletes the row right-clicked, which becomes the selection.
    shown(base);
    chosen = select({"K7TDX", "K7AFS"}, nil);
    clicked = rightClick("K7CCC", @"COMMENT");
    std::string selected = calls();
    menu = choose(@"Delete 1 QSO") && answerSheet(lw, @"Delete", @"Delete").ok;
    deleted = base;
    deleted.erase(deleted.find(lineOf(base, "K7CCC")), lineOf(base, "K7CCC").size());
    CHECK(chosen && clicked && menu && selected == "K7CCC" && H.doc == deleted,
          "Log Table, the rows' menu: K7TDX and K7AFS chosen, a right-click on K7CCC chooses it (%s), and Delete 1 QSO… deletes it "
          "and no other:\n%s", selected.c_str(), H.doc.c_str());
    // The # column right-clicked: no field to remove, and the item says so.
    shown(base);
    chosen = select({"K7AFS"}, @"CALL");
    clicked = rightClick("K7AFS", nil);
    title = removeItem().title;
    enabled = removeItem().enabled;
    [gt didCloseMenu:gt.menu withEvent:nil];
    CHECK(chosen && clicked && [title isEqualToString:@"Remove Field from Every Record"] && !enabled,
          "Log Table, the rows' menu: a right-click on #: \"%s\", %s", title.UTF8String, enabled ? "enabled" : "disabled");
    // The columns made again while the rows' menu is open (a write elsewhere: NAME arrives before COMMENT, which empties the
    // selection as the columns are made): Fill Down, Clear Cells and Remove act on the rows and the field taken as it opened.
    auto nameArrives = [&]() {
        H.doc.insert(top, rec("K9NEW", "0900", "new", "<NAME:3>BOB "));
        follow();
        return colOf(@"NAME") > 0 && colOf(@"NAME") < colOf(@"COMMENT") ? H.doc : std::string();
    };
    shown(base);
    chosen = select({"K7AFS", "K7BKV", "K7CCC"}, @"CALL");
    clicked = rightClick("K7CCC", @"COMMENT");
    arrived = nameArrives();
    menu = choose(@"Fill Down");
    std::string filled = arrived;
    for (const char *call : {"K7BKV", "K7CCC"}) {
        std::string line = lineOf(filled, call), now = line;
        size_t at = now.find("<COMMENT:");
        if (at != std::string::npos) now.replace(at, now.find(' ', at) - at, "<COMMENT:3>two");
        if (!line.empty()) filled.replace(filled.find(line), line.size(), now);
    }
    CHECK(chosen && clicked && !arrived.empty() && menu && H.doc == filled,
          "Log Table, the rows' menu: K7AFS to K7CCC chosen, COMMENT right-clicked, the columns made again while it is open: Fill "
          "Down writes K7AFS's COMMENT into K7BKV and K7CCC, and nothing else:\n%s", H.doc.c_str());
    shown(base);
    chosen = select({"K7AFS"}, @"CALL");
    clicked = rightClick("K7BKV", @"COMMENT");
    arrived = nameArrives();
    menu = choose(@"Clear Cells");
    CHECK(chosen && clicked && !arrived.empty() && menu && onlyIn(H.doc, arrived, "K7BKV", "<BAND:3>20m", "<COMMENT"),
          "Log Table, the rows' menu: K7BKV's COMMENT right-clicked, the columns made again while it is open: Clear Cells clears "
          "K7BKV's COMMENT, and nothing else:\n%s", H.doc.c_str());
    shown(base);
    chosen = select({"K7AFS"}, @"CALL");
    clicked = rightClick("K7BKV", @"COMMENT");
    arrived = nameArrives();
    menu = choose(@"Remove ");
    CHECK(chosen && clicked && !arrived.empty() && menu && H.doc.find("<COMMENT") == std::string::npos &&
              H.doc.find("<NAME:3>BOB ") != std::string::npos && H.doc.find("<CALL:5>K7AFS") != std::string::npos,
          "Log Table, the rows' menu: K7BKV's COMMENT right-clicked, the columns made again while it is open: Remove removes COMMENT, "
          "NAME and CALL kept:\n%s", H.doc.c_str());

    // The table's own edit, told to the plugin at once as Scintilla does, then the log checked again and followed: the table showed
    // the edit as it wrote it, and isn't made again for it. (Each making remakes the headings' menu.)
    shown(base);
    chosen = select({"K7AFS"}, @"COMMENT");
    int checked = gDocChecks;
    [gt keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:gt.window.windowNumber
                                  context:nil characters:@"\x7f" charactersIgnoringModifiers:@"\x7f" isARepeat:NO keyCode:51]];
    NSMenuItem *heading = gt.headerView.menu.itemArray.firstObject;
    bool cleared = H.doc != base && lineOf(H.doc, "K7AFS").find("<COMMENT") == std::string::npos;
    bool followed = documentFollowed(checked);
    CHECK(chosen && cleared && followed && heading && gt.headerView.menu.itemArray.firstObject == heading,
          "Log Table: its own edit (K7AFS's COMMENT cleared: %d), then the log checked and followed (%d): the table made once, not again",
          cleared, followed);
    // VoiceOver: the row action's result said as the status line says it; the active cell said as the keyboard moves it.
    const std::string clearedSaid = lastAnnounced();
    unichar left = NSLeftArrowFunctionKey;
    NSString *leftKey = [NSString stringWithCharacters:&left length:1];
    [gt keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                            modifierFlags:NSEventModifierFlagNumericPad | NSEventModifierFlagFunction
                                timestamp:0 windowNumber:gt.window.windowNumber context:nil characters:leftKey charactersIgnoringModifiers:leftKey
                                isARepeat:NO keyCode:123]];
    const std::string movedSaid = lastAnnounced();
    CHECK(!status().empty() && clearedSaid == status() && movedSaid == "MODE, CW",
          "VoiceOver: the Log Table says its row action's result (%s, the status line %s) and the active cell moved to (%s)", clearedSaid.c_str(),
          status().c_str(), movedSaid.c_str());

    // Delete with no cell chosen (a row chosen by its # cell, or by Log QSO): nothing cleared, and said, as the Edit menu's Delete.
    shown(base);
    chosen = select({"K7BKV"}, nil);
    [tw setValue:@(-1) forKey:@"activeColumn"];
    [gt keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:gt.window.windowNumber
                                  context:nil characters:@"\x7f" charactersIgnoringModifiers:@"\x7f" isARepeat:NO keyCode:51]];
    CHECK(chosen && H.doc == base && status() == "Click a cell to clear (or select rows and click a column).",
          "Log Table: Delete with a row chosen and no cell: nothing cleared (%s), and said: %s", H.doc == base ? "so" : "cleared",
          status().c_str());

    // The columns made again (NAME arrives, in a record that sorts last): the rows chosen, the active column, a width given, a
    // column moved and the scroll stay as they were.
    std::string many = head;
    for (int i = 0; i < 300; ++i) {
        char call[8];
        std::snprintf(call, sizeof call, "K%04d", i);
        many += rec(call, "1200", "c");
    }
    shown(many);
    auto column = [&](NSString *title) { return [gt tableColumnWithIdentifier:[NSString stringWithFormat:@"%ld", (long)colOf(title)]]; };
    chosen = select({"K0150", "K0151"}, @"COMMENT");
    column(@"COMMENT").width = 211;
    [gt moveColumn:[gt columnWithIdentifier:column(@"CALL").identifier] toColumn:1];
    [gt scrollRowToVisible:(NSInteger)gt.selectedRowIndexes.firstIndex];
    [gt.enclosingScrollView.contentView scrollToPoint:NSMakePoint(0, NSMinY([gt rectOfRow:(NSInteger)gt.selectedRowIndexes.firstIndex]) - 60)];
    [gt.enclosingScrollView reflectScrolledClipView:gt.enclosingScrollView.contentView];
    const CGFloat scrolled = NSMinY(gt.visibleRect);
    H.doc += rec("K9NEW", "2359", "new", "<NAME:3>BOB ");
    follow();
    const NSInteger active = [[tw valueForKey:@"activeColumn"] integerValue];
    NSTableColumn *activeColumn = active < 0 ? nil : [gt tableColumnWithIdentifier:[NSString stringWithFormat:@"%ld", (long)active]];
    CHECK(chosen && colOf(@"NAME") > 0 && calls() == "K0150 K0151" && [activeColumn.title isEqualToString:@"COMMENT"] &&
              column(@"COMMENT").width == 211 && [gt.tableColumns[1].title isEqualToString:@"CALL"] && fabs(NSMinY(gt.visibleRect) - scrolled) < 1,
          "Log Table: its columns made again (NAME arrived): the rows chosen (%s), the active column (%s), COMMENT's width (%g), CALL "
          "moved first (%s first), the scroll (%g, was %g) kept",
          calls().c_str(), activeColumn.title.UTF8String, column(@"COMMENT").width, gt.tableColumns[1].title.UTF8String, NSMinY(gt.visibleRect),
          scrolled);
    [gt moveColumn:[gt columnWithIdentifier:column(@"CALL").identifier] toColumn:colOf(@"CALL")];  // as the log has them again
    column(@"COMMENT").width = 96;

    [gt.window makeFirstResponder:nil];
    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
