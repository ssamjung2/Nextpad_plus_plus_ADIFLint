// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The editor's checks (Editor/): the dwell time, validation and its colouring after READY, hover, Next Problem and Fix Field
// Lengths, Reformat, an ADX file, autocomplete, the Record Panel, Settings' Editor switches; and on Settings' Linting page, Check
// Log when a file opens and the ADIF version the checks follow (with Open Log... and Save Log As...).
//
// Never:    the network (the lookup fixtures' adif.org.uk answers Check Now: ADIFLINT_FAKE_LOOKUP_DIR).

#import "Harness.h"
#import "Parts.h"

namespace editor {

static const int kError = 9, kName = 12, kPunct = 13, kMarker = 14, kComment = 15;

#pragma mark - Dwell

void dwell() {
    CHECK(H.dwell[kSciMain] == 500 && H.dwell[kSciSecond] == 500, "dwell time armed on both views");
}

#pragma mark - Validation and colouring after READY

void colouring() {
    pump(0.4);
    waitUntil([] { return countFills(kError) > 0; });
    CHECK(countFills(kError) == 1, "one error marked, got %zu", countFills(kError));
    if (countFills(kError) == 1) CHECK(H.fills[kError][0].first == callTag, "error marks the <CALL:4> tag");
    CHECK(filledAt(kName, callTag + 1) && filledAt(kName, callTag + 4) && !filledAt(kName, callTag + 5), "field name coloured");
    CHECK(filledAt(kPunct, callTag) && filledAt(kPunct, callTag + 6) && !filledAt(kPunct, callTag + 8), "'<' and ':4>' greyed");
    CHECK(filledAt(kMarker, (intptr_t)H.doc.find("<EOH>")) && filledAt(kMarker, (intptr_t)H.doc.find("<EOR>") + 4), "markers coloured");
    CHECK(filledAt(kComment, 0) && filledAt(kComment, 3) && !filledAt(kComment, 4), "header text coloured");
    CHECK(!filledAt(kName, callTag + 9), "data not coloured");

}

#pragma mark - Hover, Next Problem, Fix Field Lengths

void hover() {
    notify(SCN_DWELLSTART, 0, callTag + 2);
    CHECK(H.tip.find("Error: Length 4 does not match the data 'VE3AAA'") == 0, "hover tip: %s", H.tip.c_str());
    notify(SCN_DWELLEND);
    CHECK(H.tip.empty(), "tip cancelled on dwell end");
    H.pos = 0;
    run("Next Problem");
    CHECK(H.pos == callTag, "caret moved to the problem: %ld", (long)H.pos);
    run("Fix Field Lengths");
    CHECK(H.doc.find("<CALL:6>VE3AAA") != std::string::npos, "length fixed");
    CHECK(H.undoDepth == 0 && H.undoActions == 1, "one balanced undo action");
    CHECK(H.tip.find("Fixed 1 data length") == 0, "fix tip: %s", H.tip.c_str());
    CHECK(countFills(kError) == 0, "no errors after fixing");
    {  // The plugin's own write isn't a hand edit: Scintilla tells the plugin of it as of any (the fixture too), and Fix Field Lengths in
       // an uploaded record leaves its QRZ.com status Y, while a hand edit there makes it M at the next clean read.
        const std::string was = H.doc;
        H.doc = "test\n<ADIF_VER:5>3.1.7\n<EOH>\n<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>VE3AAA <BAND:3>20m <MODE:2>CW "
                "<QRZCOM_QSO_UPLOAD_STATUS:1>Y <QRZCOM_QSO_UPLOAD_DATE:8>20240116 <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);  // as a file opened: no edit of yours
        pump(0.5);
        run("Fix Field Lengths");
        pump(1.0);  // a hand edit is marked by now
        const std::string fixed = H.doc;
        size_t band = H.doc.find("<BAND:3>20m");
        if (band != std::string::npos) {
            H.doc.replace(band, 11, "<BAND:3>40m");
            notify(SCN_MODIFIED, 0, (intptr_t)band + 8, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
        }
        bool marked = waitUntil([] { return H.doc.find("<QRZCOM_QSO_UPLOAD_STATUS:1>M") != std::string::npos; }, 3);
        CHECK(fixed.find("<CALL:6>VE3AAA") != std::string::npos && fixed.find("<QRZCOM_QSO_UPLOAD_STATUS:1>Y") != std::string::npos && marked,
              "the plugin's own write isn't a hand edit: Fix Field Lengths leaves an uploaded QSO's status Y, a hand edit makes it M "
              "(%d):\n%s", marked, fixed.c_str());
        H.doc = was;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.5);
    }
}

#pragma mark - Reformat

void reformat() {
    int undoBefore = H.undoActions;
    H.pos = (intptr_t)H.doc.find("VE3AAA") + 2;  // keep the caret on CALL
    run("Reformat: One Field per Line");
    const std::string fieldLayout = "test\n<ADIF_VER:5>3.1.7\n<EOH>\n\n<QSO_DATE:8>20240115\n<TIME_ON:4>1830\n<CALL:6>VE3AAA\n"
                                    "<BAND:3>20m\n<MODE:2>CW\n<EOR>\n";
    CHECK(H.doc == fieldLayout, "field-per-line layout:\n%s", H.doc.c_str());
    CHECK(H.undoActions == undoBefore + 1 && H.undoDepth == 0, "reformat is one undo step");
    CHECK(H.pos == (intptr_t)H.doc.find("VE3AAA") + 2, "caret stays on the same field");
    run("Reformat: One Record per Line");
    CHECK(H.doc.find("<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:6>VE3AAA <BAND:3>20m <MODE:2>CW <EOR>\n") != std::string::npos,
          "record-per-line layout:\n%s", H.doc.c_str());
    std::string saved = H.doc;
    H.doc.replace(H.doc.find("<CALL:6>"), 8, "<CALL:2>");
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    run("Reformat: One Field per Line");
    CHECK(H.tip.find("Run Fix Field Lengths first") != std::string::npos, "reformat refuses with a wrong length: %s", H.tip.c_str());
    CHECK(H.doc.find("<CALL:2>VE3AAA <BAND") != std::string::npos, "document untouched when refused");
    H.doc = saved;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);

}

#pragma mark - An ADX file

void adx() {
    std::string adiPath = H.path, adiDoc = H.doc;
    H.path = "/tmp/test.adx";
    H.doc = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ADX><HEADER><ADIF_VER>3.1.8</ADIF_VER></HEADER><RECORDS>\n"
            "<RECORD><QSO_DATE>20240115</QSO_DATE><TIME_ON>1830</TIME_ON><CALL>VE3AAA</CALL><BAND>21m</BAND><MODE>CW</MODE></RECORD>\n"
            "</RECORDS></ADX>\n";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    intptr_t band = (intptr_t)H.doc.find("21m");
    CHECK(countFills(kError) == 2 && filledAt(kError, band) && filledAt(kError, band + 2) && !filledAt(kError, band + 3),
          "ADX: the schema's error and ADIF Lint's, both on 21m (%zu marks)", countFills(kError));
    CHECK(countFills(kName) == 0 && countFills(kMarker) == 0, "ADX: no ADI colouring");
    notify(SCN_DWELLSTART, 0, band + 1);
    CHECK(H.tip.find("Schema: BAND '21m' is not allowed. (adx318generic.xsd)") != std::string::npos &&
              H.tip.find("not a valid BAND") != std::string::npos,
          "ADX hover: both findings: %s", H.tip.c_str());
    notify(SCN_DWELLEND);
    run("Record Panel");
    pump(0.2);
    CHECK(labelContaining(H.panelView, @"Schemas: 1 error, 0 warnings") && labelContaining(H.panelView, @"ADIF Lint: 1 error, 0 warnings") &&
              labelContaining(H.panelView, @"checked against the ADIF 3.1.8 schemas"),
          "ADX panel: the two checks apart");
    run("Record Panel");
    std::string before = H.doc;
    int undo = H.undoActions;
    run("Reformat: One Field per Line");
    CHECK(H.doc == before && H.undoActions == undo && H.tip.find("this is an ADX file") != std::string::npos,
          "ADX: Reformat refuses and leaves it as it was: %s", H.tip.c_str());
    run("Fix Field Lengths");
    CHECK(H.doc == before && H.tip.find("this is an ADX file") != std::string::npos, "ADX: Fix Field Lengths refuses: %s", H.tip.c_str());
    H.pos = 0;
    run("Next Problem");
    CHECK(H.pos == band, "ADX: Next Problem goes to 21m (%ld)", (long)H.pos);
    H.path = adiPath;
    H.doc = adiDoc;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    CHECK(countFills(kName) > 0, "back in the ADI log, colouring returns");
}

#pragma mark - Autocomplete

void autocomplete() {
    H.pos = (intptr_t)H.doc.find("<EOR>");
    type('<');
    CHECK(!H.acActive, "list opens only after the host has handled the key");
    pump(0.05);
    CHECK(H.acActive && H.acSeparator == ' ' && listHas("BAND_RX") && listHas("EOR") && !listHas("ADIF_VER"),
          "field name list after '<'");
    const intptr_t nameStart = H.pos;
    type('B');
    H.acActive = false;  // the host's word completion replaces or closes the list here
    pump(0.05);
    CHECK(H.acActive && H.acEntered == 1, "list re-shown after the host handled 'B' (entered %ld)", (long)H.acEntered);
    int cancels = H.acCancels;
    notify(SCN_AUTOCSELECTION, 0, nameStart, 0, 0, "BAND_RX");
    CHECK(H.acCancels == cancels + 1, "selection cancelled so Scintilla does not insert it");
    pump(0.05);
    CHECK(H.doc.find("<BAND_RX:0><EOR>") != std::string::npos, "name written as <BAND_RX:0>:\n%s", H.doc.c_str());
    CHECK(H.acActive && H.acSeparator == '\n' && listHas("20m") && listHas("2m"), "value list for BAND_RX");
    const intptr_t valueStart = H.pos;
    notify(SCN_AUTOCSELECTION, 0, valueStart, 0, 0, "40m");
    pump(0.05);
    CHECK(H.doc.find("<BAND_RX:3>40m<EOR>") != std::string::npos, "value written with its length:\n%s", H.doc.c_str());
    CHECK(H.pos == (intptr_t)H.doc.find("40m<EOR>") + 3, "caret after the value");

    // Free text: the length is filled in when the caret leaves the data.
    type(' ');
    type('<');
    pump(0.05);
    intptr_t s2 = H.pos;
    notify(SCN_AUTOCSELECTION, 0, s2, 0, 0, "NAME");
    pump(0.05);
    CHECK(H.doc.find("<NAME:0>") != std::string::npos, "NAME inserted");
    CHECK(H.tip.find("NAME (String)") == 0, "hint for a free-text field: %s", H.tip.c_str());
    typeString("Bob Smith");
    type('\n');
    pump(0.1);
    CHECK(H.doc.find("<NAME:9>Bob Smith\n") != std::string::npos, "length set on Enter:\n%s", H.doc.c_str());

    // Escape ends the session: typing doesn't show the list again.
    type('<');
    pump(0.05);
    notify(SCN_AUTOCCANCELLED);
    H.acActive = false;
    pump(0.05);
    int shows = H.acShows;
    type('X');
    pump(0.05);
    CHECK(H.acShows == shows, "no list after Escape");
    // Remove the stray "<X" and settle.
    H.doc.erase((size_t)H.pos - 2, 2);
    H.pos -= 2;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
    pump(0.6);
}

#pragma mark - Record panel

void recordPanel() {
    H.pos = (intptr_t)H.doc.find("VE3AAA");
    run("Record Panel");
    CHECK(H.panelView != nil && H.panelView.window != nil, "panel registered and shown");
    CHECK(H.checks[(uintptr_t)byName["Record Panel"]->_cmdID] == 1, "Record Panel checked");
    NSTableView *table = findTable(H.panelView);
    CHECK(table != nil, "panel has a table");
    snapshot(H.panelWindow, "record-panel");
    if (table) {
        NSInteger rows = [table.dataSource numberOfRowsInTableView:table];
        CHECK(rows == 7, "7 fields in the record, got %ld", (long)rows);
        CHECK([cell(table, 2, @"field") isEqualToString:@"CALL"] && [cell(table, 2, @"value") isEqualToString:@"VE3AAA"],
              "CALL row: %s = %s", cell(table, 2, @"field").UTF8String, cell(table, 2, @"value").UTF8String);
        CHECK(table.selectedRow == 2, "the field under the caret is selected (%ld)", (long)table.selectedRow);
        CHECK([findTitle(H.panelView) hasPrefix:@"Record 1 of 1"], "title: %s", findTitle(H.panelView).UTF8String);

        id panel = table.dataSource;
        void (^edit)(NSInteger, NSString *) = [panel valueForKey:@"onEditValue"];
        edit(2, @"VE3AAA/P");
        pump(0.1);
        CHECK(H.doc.find("<CALL:8>VE3AAA/P") != std::string::npos, "panel edit writes the length:\n%s", H.doc.c_str());
        void (^add)(NSString *, NSString *) = [panel valueForKey:@"onAddField"];
        add(@"RST_SENT", @"599");
        pump(0.1);
        CHECK(H.doc.find("<NAME:9>Bob Smith\n<RST_SENT:3>599 <EOR>") != std::string::npos ||
                  H.doc.find("<RST_SENT:3>599") != std::string::npos,
              "panel add:\n%s", H.doc.c_str());
        CHECK([table.dataSource numberOfRowsInTableView:table] == 8, "panel shows the new field");
        void (^remove)(NSInteger) = [panel valueForKey:@"onRemoveField"];
        remove(5);  // BAND_RX
        pump(0.1);
        CHECK(H.doc.find("BAND_RX") == std::string::npos, "panel remove:\n%s", H.doc.c_str());
        CHECK([table.dataSource numberOfRowsInTableView:table] == 7, "panel row removed");
        // The log read-only: an edit is refused, and the panel's health line says why (VoiceOver is told the same).
        {
            const std::string writable = H.doc;
            H.readOnly = true;
            edit(2, @"VE3AAA/M");
            pump(0.1);
            H.readOnly = false;
            NSString *why = labelContaining(H.panelView, @"read-only");
            CHECK(H.doc == writable && [why isEqualToString:@"This document is read-only."],
                  "a panel edit on a read-only log: nothing written (%s), and the health line says why: %s", H.doc == writable ? "so" : "written",
                  why.UTF8String);
        }
        NSInteger callRow = -1;
        for (NSInteger r = 0; r < 7; ++r)
            if ([cell(table, r, @"field") isEqualToString:@"BAND"]) callRow = r;
        CHECK(callRow >= 0, "BAND row present");
        NSTableColumn *valueCol = [table tableColumnWithIdentifier:@"value"];
        NSView *bandCell = callRow >= 0 ? [table.delegate tableView:table viewForTableColumn:valueCol row:callRow] : nil;
        CHECK([bandCell isKindOfClass:NSComboBox.class] && ((NSComboBox *)bandCell).numberOfItems >= 30,
              "BAND is a combo box of bands");

        // Click a heading: the rows sort; an edit still goes to its field; # brings back the record's order.
        table.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"field" ascending:YES] ];
        std::vector<std::string> names;
        for (NSInteger r = 0; r < [table.dataSource numberOfRowsInTableView:table]; ++r)
            names.push_back(cell(table, r, @"field").UTF8String);
        CHECK(names.size() == 7 && std::is_sorted(names.begin(), names.end()) && names[0] != "QSO_DATE",
              "rows sorted by field name: %s first", names.empty() ? "" : names[0].c_str());
        NSInteger nameRow = -1;
        for (NSInteger r = 0; r < (NSInteger)names.size(); ++r)
            if (names[(size_t)r] == "NAME") nameRow = r;
        NSTextField *nameCell =
            nameRow >= 0 ? [table viewAtColumn:[table columnWithIdentifier:@"value"] row:nameRow makeIfNecessary:YES] : nil;
        CHECK([nameCell isKindOfClass:NSTextField.class] && [nameCell.stringValue isEqualToString:@"Bob Smith"],
              "NAME's value in the sorted view: %s", nameCell.stringValue.UTF8String);
        nameCell.stringValue = @"Bob Smyth";
        [(id)panel controlTextDidEndEditing:[NSNotification notificationWithName:NSControlTextDidEndEditingNotification
                                                                          object:nameCell]];
        pump(0.2);
        CHECK(H.doc.find("<NAME:9>Bob Smyth") != std::string::npos && H.doc.find("Bob Smith") == std::string::npos,
              "an edit in the sorted view goes to NAME:\n%s", H.doc.c_str());
        NSString *panelIni = @(::ini().c_str());
        CHECK([panelIni containsString:@"panelSort=field:a"], "the panel's sort is remembered");
        // Problem: a field with an error comes first (an unknown MODE, put back afterwards).
        NSInteger modeModel = -1;
        NSString *oldMode = nil;
        for (NSInteger r = 0; r < [table.dataSource numberOfRowsInTableView:table]; ++r)
            if ([cell(table, r, @"field") isEqualToString:@"MODE"]) {
                modeModel = [cell(table, r, @"pos") integerValue] - 1;
                oldMode = cell(table, r, @"value");
            }
        edit(modeModel, @"XYZ");
        pump(0.3);
        table.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"note" ascending:YES] ];
        CHECK([cell(table, 0, @"field") isEqualToString:@"MODE"] && [cell(table, 0, @"note") length] > 0,
              "Problem: the field with an error first (%s)", cell(table, 0, @"field").UTF8String);
        edit(modeModel, oldMode);
        pump(0.3);
        table.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"pos" ascending:YES] ];
        CHECK([cell(table, 0, @"pos") isEqualToString:@"1"] && [cell(table, 2, @"field") isEqualToString:@"CALL"],
              "# restores the record's order");

        // Moving the caret to another record updates the panel.
        H.doc += "<CALL:5>K1ABC <BAND:3>40m <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.6);
        H.pos = (intptr_t)H.doc.find("K1ABC");
        notify(SCN_UPDATEUI, 0, 0, 0, SC_UPDATE_SELECTION);
        pump(0.3);
        CHECK([findTitle(H.panelView) hasPrefix:@"Record 2 of 2"], "title after caret move: %s", findTitle(H.panelView).UTF8String);
        CHECK([table.dataSource numberOfRowsInTableView:table] == 2, "record 2 has 2 fields");
    }
}

#pragma mark - Settings

void settings() {
    {
        run("Settings...");
        showSettingsPage(@"editor");  // made when first shown: run alone, no earlier part has shown it
        NSWindow *sw = settingsWindow();
        NSSwitch *countBox = sw ? toggleBeside(sw.contentView, @"Count lengths in characters, not bytes (for UTF-8 logs)") : nil;
        NSSwitch *colourBox = sw ? toggleBeside(sw.contentView, @"Colour ADIF syntax") : nil;
        CHECK(countBox && colourBox && countBox.state == NSControlStateValueOff && colourBox.state == NSControlStateValueOn,
              "Settings > Editor shows the options");
        for (NSSwitch *s in countBox && colourBox ? @[ countBox, colourBox ] : @[]) {  // not found: the check above says so
            s.state = s.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
            [s sendAction:s.action to:s.target];
        }
        CHECK(countFills(kName) == 0, "colours cleared when switched off");
        closeSettings();
    }
    NSString *ini = @(::ini().c_str());
    CHECK(ini && [ini containsString:@"countCharacters=1"] && [ini containsString:@"colour=0"] &&
              [ini containsString:@"recordPanel=1"],
          "settings saved: %s", ini.UTF8String);

    {
        std::string hl;
        CHECK(noErrors(&hl), "Check Log headline: %s", hl.c_str());
    }
}

#pragma mark - Check Log when a file opens

// The switch is on Settings' Linting page. A later activation of the same file, and a text file, open nothing.
void checkLogOnOpen() {
    NSString *adi = [tmp stringByAppendingPathComponent:@"opened.adi"];
    NSString *txt = [tmp stringByAppendingPathComponent:@"opened.txt"];
    [@"log\n<ADIF_VER:5>3.1.8\n<EOH>\n" writeToFile:adi atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"just notes\n" writeToFile:txt atomically:YES encoding:NSUTF8StringEncoding error:nil];
    std::string keepPath = H.path, keepDoc = H.doc;
    auto activate = [&](intptr_t buffer, NSString *file) {
        H.bufferId = buffer;
        H.path = file.UTF8String;
        H.doc = ([NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String;
        notify(NPPN_BUFFERACTIVATED);
        pump(0.3);
    };
    auto checkLogShown = []() -> BOOL {
        NSWindow *cw = windowTitled(@"Check Log");
        return cw && cw.visible;
    };
    auto setOnOpen = [&](BOOL on) {
        run("Settings...");
        NSWindow *ow = settingsWindow();
        openSettingsGroup(ow, @"settings.checklog");
        NSSwitch *s = ow ? (NSSwitch *)viewWithIdentifier(ow.contentView, @"settings.checkonopen.switch") : nil;
        if (s) {
            s.state = on ? NSControlStateValueOn : NSControlStateValueOff;
            [s sendAction:s.action to:s.target];
        }
        closeSettings();
    };
    run("Settings...");
    NSWindow *ow = settingsWindow();
    openSettingsGroup(ow, @"settings.checklog");
    NSSwitch *onOpen = ow ? (NSSwitch *)viewWithIdentifier(ow.contentView, @"settings.checkonopen.switch") : nil;
    CHECK(onOpen && onOpen.state == NSControlStateValueOff, "Check Log when a file opens: off at first");
    closeSettings();
    activate(9001, adi);
    CHECK(!checkLogShown(), "off: an ADI file's opening doesn't open Check Log");
    setOnOpen(YES);
    NSString *ini = @(::ini().c_str());
    CHECK([ini containsString:@"checkLogOnOpen=1"], "the switch is saved in ADIFLint.ini");
    activate(9002, adi);
    CHECK(checkLogShown(), "on: an ADI file's opening opens Check Log");
    [windowTitled(@"Check Log") orderOut:nil];
    activate(9002, adi);
    CHECK(!checkLogShown(), "a later activation of the same file doesn't open Check Log again");
    activate(9003, txt);
    CHECK(!checkLogShown(), "a text file doesn't open Check Log");
    setOnOpen(NO);
    [windowTitled(@"Check Log") orderOut:nil];
    H.bufferId = 1;
    H.path = keepPath;
    H.doc = keepDoc;
}

#pragma mark - The ADIF version the checks follow

void adifVersion() {
    run("Settings...");
    NSWindow *sw2 = settingsWindow();
    openSettingsGroup(sw2, @"settings.adifversion");
    NSPopUpButton *ver = (NSPopUpButton *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.popup");
    [sw2.contentView layoutSubtreeIfNeeded];
    CHECK(overlaps(sw2.contentView) == 0, "Settings with the Linting page open does not overlap (%d)", overlaps(sw2.contentView));
    snapshot(sw2, "settings-linting");
    CHECK(ver && ver.numberOfItems == 18 && [ver.titleOfSelectedItem hasPrefix:@"ADIF 3.1.8 (the newest"] &&
              [[ver itemAtIndex:1].title isEqualToString:@"Each log's ADIF_VER"] &&
              [[ver itemAtIndex:17].title isEqualToString:@"ADIF 3.0.2 (2012-06-09)"],
          "the ADIF versions offered: %s", ver.titleOfSelectedItem.UTF8String);
    // Open Log... and Save Log As...: ADIF Lint's own, with the log formats (Nextpad++'s dialogs can't be told).
    {
        std::string keepDoc = H.doc, keepPath = H.path;
        NSString *savedAs = [tmp stringByAppendingPathComponent:@"saved-as.adi"];
        setenv("ADIFLINT_TEST_SAVE_LOG", savedAs.UTF8String, 1);
        run("Save Log As...");
        unsetenv("ADIFLINT_TEST_SAVE_LOG");
        bool saved = H.path == std::string(savedAs.UTF8String) && fileText(H.path) == keepDoc;
        size_t openedBefore = H.opened.size();
        setenv("ADIFLINT_TEST_OPEN_LOG", savedAs.UTF8String, 1);
        run("Open Log...");
        unsetenv("ADIFLINT_TEST_OPEN_LOG");
        pump(0.1);
        CHECK(saved && H.opened.size() == openedBefore + 1 && H.opened.back() == std::string(savedAs.UTF8String),
              "Save Log As writes the log where chosen (.adi); Open Log opens it in Nextpad++");
        H.doc = keepDoc, H.path = keepPath;
        notify(NPPN_BUFFERACTIVATED);
        pump(0.1);
    }
    // Newer versions: adif.org.uk's latest release number (here the fixture's "318"), looked up at once by Check Now.
    [(NSButton *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.check") performClick:nil];
    NSTextField *adifUpdate = (NSTextField *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.update");
    waitUntil([&] { return [adifUpdate.stringValue containsString:@"is the newest"]; });
    NSSwitch *weekly = (NSSwitch *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.weekly");
    CHECK([adifUpdate.stringValue hasPrefix:@"ADIF 3.1.8 is the newest (looked "] && [adifUpdate.stringValue hasSuffix:@"ADIF Lint has it."] &&
              [weekly isKindOfClass:NSSwitch.class] && weekly.state == NSControlStateValueOn,
          "Check Now: adif.org.uk says 3.1.8 is the newest, which ADIF Lint has (%s)", adifUpdate.stringValue.UTF8String);
    std::string saved = H.doc;
    H.doc = "log\n<ADIF_VER:5>3.1.3\n<EOH>\n<CALL:4>W1AW <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:2>CW "
            "<POTA_REF:7>US-1234 <EOR>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    std::string vh;
    CHECK(noWarnings(&vh), "POTA_REF is an ADIF 3.1.8 field: %s", vh.c_str());
    [ver selectItemAtIndex:[ver indexOfItemWithRepresentedObject:@"3.1.3"]];
    [ver sendAction:ver.action to:ver.target];
    pump(0.3);
    CHECK(!noWarnings(&vh) && vh.rfind("0 errors, 1 warning", 0) == 0,
          "checked against ADIF 3.1.3, POTA_REF is too new: %s", vh.c_str());
    NSString *ini = @(::ini().c_str());
    CHECK([ini containsString:@"adifVersion=3.1.3\n"] &&
              [labelContaining(viewWithIdentifier(sw2.contentView, @"settings.adifversion"), @"ADIF 3.1.3") isEqualToString:@"ADIF 3.1.3"],
          "the version is kept, and Linting's ADIF Version card says it");
    [ver selectItemAtIndex:0];
    [ver sendAction:ver.action to:ver.target];
    pump(0.3);
    CHECK(noWarnings(&vh), "back to the newest: %s", vh.c_str());

    // Check Log offers the same choice, kept in the same setting; "each log's own" reads its ADIF_VER (3.1.3 here).
    run("Check Log...");
    NSWindow *cw = windowTitled(@"Check Log");
    NSPopUpButton *cv = cw ? (NSPopUpButton *)viewWithIdentifier(cw.contentView, @"checklog.version") : nil;
    CHECK(cv && cv.numberOfItems == 18 && cv.indexOfSelectedItem == 0 &&
              [labelContaining(cw.contentView, @"Checked against") isEqualToString:@"Checked against ADIF 3.1.8; the log declares ADIF 3.1.3."],
          "Check Log's version menu and note: %s", labelContaining(cw.contentView, @"Checked against").UTF8String);
    [cv selectItemAtIndex:[cv indexOfItemWithRepresentedObject:@"file"]];
    [cv sendAction:cv.action to:cv.target];
    pump(0.3);
    CHECK([labelWithLines(cw.contentView, 2) hasPrefix:@"0 errors, 1 warning"] &&
              [labelContaining(cw.contentView, @"Checked against") hasPrefix:@"Checked against ADIF 3.1.3;"],
          "the log's own version: POTA_REF is too new for 3.1.3: %s", labelWithLines(cw.contentView, 2).UTF8String);
    ini = @(::ini().c_str());
    CHECK([ini containsString:@"adifVersion=file\n"] && [[ver.selectedItem representedObject] isEqual:@"file"],
          "Check Log's choice is the setting, and Settings shows it");
    [cv selectItemAtIndex:0];
    [cv sendAction:cv.action to:cv.target];
    pump(0.3);
    CHECK([labelWithLines(cw.contentView, 2) isEqualToString:@"No problems found."] ||
              [labelWithLines(cw.contentView, 2) hasPrefix:@"0 errors, 0 warnings"],
          "back to the newest from Check Log: %s", labelWithLines(cw.contentView, 2).UTF8String);
    [cw orderOut:nil];
    H.doc = saved;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.2);
    closeSettings();
}

}  // namespace editor
