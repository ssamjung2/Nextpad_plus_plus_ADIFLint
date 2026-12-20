// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Check Log's checks: every problem found and the known repairs applied together; the Record Panel's repair and its log line;
// problems with no repair; a problem in many records as one row; and a list made before the log changed repairing nothing, as a
// repair in a record with wrong lengths does.
//
// Needs:    the Record Panel shown, as the Editor's checks leave it.

#import "Harness.h"
#import "Parts.h"

namespace checklog {

#pragma mark - Every problem, and the repairs

void problems() {
    H.doc = "check\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>k1aa <QSO_DATE:10>2026-10-06 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>USB <STATION_CALLSIGN:4>KW9D <EOR>\n"
            "<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:5>22:05 <FREQ:5>14074 <BAND:3>20m <MODE:3>FT8 <SAT_NAME:4>AO-7 "
            "<STATION_CALLSIGN:4>KW9D <EOR>\n";
    H.path = "/tmp/check.adi";
    H.pos = 0;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    run("Check Log...");
    NSWindow *cw = windowTitled(@"Check Log");
    NSTableView *ct = cw ? findTable(cw.contentView) : nil;
    long rows = ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L;
    NSInteger modeRow = -1;
    for (NSInteger r = 0; r < rows; ++r)
        if ([cell(ct, r, @"5") isEqualToString:@"MODE SSB, SUBMODE USB"]) modeRow = r;
    CHECK(cw && rows == 6 && modeRow >= 0 && [cell(ct, modeRow, @"0") isEqualToString:@"1"],
          "Check Log lists 6 problems, MODE USB with its repair (%ld rows)", rows);
    if (cw) {
        [cw.contentView layoutSubtreeIfNeeded];
        snapshot(cw, "check-log");
        CHECK(overlaps(cw.contentView) == 0, "Check Log does not overlap (%d)", overlaps(cw.contentView));
    }
    NSButton *repair = cw ? findButton(cw.contentView, @"Repair 6 Ticked") : nil;
    CHECK(repair != nil, "the button counts the 6 ticked repairs");
    [repair performClick:nil];
    pump(0.5);
    auto has = [](const std::string &x) { return H.doc.find(x) != std::string::npos; };
    CHECK(has("<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB") && has("<SUBMODE:3>USB") &&
              has("<TIME_ON:4>2205 <FREQ:6>14.074") && has("<PROP_MODE:3>SAT"),
          "the repairs, as one change:\n%s", H.doc.c_str());
    NSString *head = cw ? labelWithLines(cw.contentView, 2) : nil;
    CHECK([head isEqualToString:@"No problems found."], "nothing left: %s", head.UTF8String);

    // The Record Panel's right-click repair.
    const std::string panelDoc = "panel\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>FT4 <EOR>\n";
    H.pos = (intptr_t)panelDoc.find("<MODE");
    replaceDocument(panelDoc);  // the repairs above are the user's: their places move out of the new text, as in Nextpad++
    pump(0.5);
    waitUntil([&] { return labelContaining(H.panelView, @"1 error, 0 warnings") != nil; });
    CHECK(labelContaining(H.panelView, @"1 error, 0 warnings") != nil, "the panel's log line counts the error");
    NSTableView *pt = findTable(H.panelView);
    id panel = pt.menu.delegate;
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:nil keyEquivalent:@""];
    item.tag = 4;  // MODE, the record's fifth field
    if ([panel respondsToSelector:@selector(repairRow:)]) [panel performSelector:@selector(repairRow:) withObject:item];
    pump(0.3);
    CHECK(has("<MODE:4>MFSK <SUBMODE:3>FT4 <EOR>"), "the panel repaired MODE FT4:\n%s", H.doc.c_str());
    waitUntil([&] { return labelContaining(H.panelView, @"No problems") != nil; });
    CHECK(labelContaining(H.panelView, @"No problems") != nil, "the log line after the repair");

    // The log line: QSOs waiting for a service the log uses, and today's activation.
    std::string today = utcDate();
    const std::string health = "health\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AA <QSO_DATE:8>" + today +
            " <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <MY_POTA_REF:7>US-7929 "
            "<QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n<CALL:4>K1AB <QSO_DATE:8>" + today +
            " <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <MY_POTA_REF:7>US-7929 <EOR>\n";
    H.pos = 0;
    replaceDocument(health);  // the panel's repair was the user's: K1AA, uploaded, isn't edited by it
    pump(0.5);
    waitUntil([&] { return labelContaining(H.panelView, @"to upload") != nil; });
    NSString *line = labelContaining(H.panelView, @"to upload");
    CHECK([line containsString:@"to upload: QRZ 1"] && [line containsString:@"US-7929 today: 2 of 10"] &&
              ![line containsString:@"LoTW"],
          "the log line: %s", line.UTF8String);

    // Problems with no repair: their field is named, and they have no tick box. A service
    // that only says N (QRZ.com writes EQSL_QSL_SENT N) isn't "to upload".
    const std::string norepair = "norepair\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m "
            "<MODE:4>DATA <USER_DEFINED_9:8>20230721 <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EQSL_QSL_SENT:1>N <EOR>\n";
    H.pos = 0;
    replaceDocument(norepair);
    pump(0.5);
    run("Check Log...");
    long nr = ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L;
    bool named = nr == 2, hidden = nr == 2;
    for (NSInteger r = 0; r < nr; ++r) {
        NSString *field = cell(ct, r, @"3");
        named &= [field isEqualToString:@"MODE"] || [field isEqualToString:@"USER_DEFINED_9"];
        NSView *tick = [ct.delegate tableView:ct viewForTableColumn:[ct tableColumnWithIdentifier:@"__use"] row:r];
        hidden &= tick.hidden;
    }
    CHECK(named && hidden, "no-repair rows: field named, no tick box (%ld rows)", nr);
    NSString *noEqsl = labelContaining(H.panelView, @"error");
    CHECK(noEqsl && ![noEqsl containsString:@"eQSL"] && ![noEqsl containsString:@"to upload"], "N alone isn't a service in use: %s",
          noEqsl.UTF8String);

    // A problem repeated in many records is one row; repairing it repairs them all.
    std::string grouped = "grouped\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    for (int i = 0; i < 3; ++i)
        grouped += "<CALL:4>K1A" + std::to_string(i) + " <QSO_DATE:10>2026-10-06 <TIME_ON:4>120" + std::to_string(i) +
                 " <BAND:3>20m <MODE:2>CW <IOTA:4>none <USER_DEFINED_9:8>20230721 <EOR>\n";
    H.pos = 0;
    replaceDocument(grouped);
    pump(0.5);
    run("Check Log...");
    long gr = ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L;
    NSString *firstWhere = gr > 0 ? cell(ct, 0, @"0") : @"";
    CHECK(gr == 3 && [firstWhere isEqualToString:@"1 +2"] && [cell(ct, 0, @"4") hasPrefix:@"(3 records) "],
          "three problems in three records: three rows (%ld), the first '%s'", gr, firstWhere.UTF8String);
    if (cw) {
        [cw.contentView layoutSubtreeIfNeeded];
        snapshot(cw, "check-log-grouped");
        CHECK(overlaps(cw.contentView) == 0, "Check Log with grouping does not overlap");
    }
    NSButton *repairAll = cw ? findButton(cw.contentView, @"Repair 6 Ticked") : nil;
    CHECK(repairAll != nil, "two ticked rows repair six problems");
    [repairAll performClick:nil];
    pump(0.4);
    CHECK(!has("2026-10-06") && !has("<IOTA") && has("<USER_DEFINED_9"), "dates and IOTA none repaired in every record:\n%s",
          H.doc.c_str());
    [cw close];
}

#pragma mark - A list made before the log changed

// Repair Ticked repairs what the list showed only in the log it was made from: the log edited in the editor between the list and the
// click, nothing is written (the text byte for byte), the status line says so, and the list is made again; then it repairs.
void stale() {
    const std::string was = H.doc, wasPath = H.path;
    const std::string base = "stale\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                             "<CALL:4>K1AA <QSO_DATE:10>2026-10-06 <TIME_ON:4>2200 <BAND:3>20m <MODE:2>CW <EOR>\n"
                             "<CALL:4>K1AB <QSO_DATE:10>2026-10-06 <TIME_ON:4>2205 <BAND:3>20m <MODE:2>CW <EOR>\n";
    const std::string refused = "Not written: the log changed since the list was made. The list now shows the log as it is: check it, then "
                                "apply again.";
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and replies with it
    H.path = "/tmp/stale.adi";
    replaceDocument(base);
    run("Check Log...");
    NSWindow *cw = windowTitled(@"Check Log");
    NSButton *repair = cw ? findButton(cw.contentView, @"Repair 2 Ticked") : nil;
    size_t at = H.doc.find("<BAND:3>20m");
    H.doc.replace(at, 11, "<BAND:3>40m");  // K1AA's band, in the editor
    notify(SCN_MODIFIED, 0, (intptr_t)at, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
    const std::string then = H.doc;
    press(repair);
    std::string said = cw ? std::string(labelWithLines(cw.contentView, 4).UTF8String) : "";
    CHECK(repair && H.doc == then && said == refused, "Check Log, the log edited after the list was made: Repair Ticked writes nothing (%s), "
          "and says so: %s", H.doc == then ? "so" : "written", said.c_str());
    NSButton *again = cw ? findButton(cw.contentView, @"Repair 2 Ticked") : nil;
    press(again);
    CHECK(again && H.doc.find("2026-10-06") == std::string::npos && H.doc.find("<BAND:3>40m") != std::string::npos,
          "and the list made again, Repair Ticked repairs both:\n%s", H.doc.c_str());
    // A repair in a record whose data lengths are wrong waits for Fix Field Lengths: Repair Ticked writes nothing, and says why.
    int waited = gDocChecks;
    replaceDocument("waits\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AA <QSO_DATE:10>2026-10-06 <TIME_ON:4>2200 <BAND:3>20m <MODE:2>CW "
                    "<COMMENT:3>abcdef <EOR>\n");
    documentFollowed(waited);
    pump(0.4);  // Check Log's own follow-up, 0.3 s on
    NSButton *waits = nil;
    NSMutableArray *buttons = [NSMutableArray array];
    if (cw) collect(cw.contentView, NSButton.class, buttons);
    for (NSButton *b in buttons)
        if ([b.title hasPrefix:@"Repair "] && [b.title hasSuffix:@" Ticked"] && b.enabled) waits = b;
    const std::string waitsDoc = H.doc;
    press(waits);
    said = cw ? std::string(labelWithLines(cw.contentView, 4).UTF8String) : "";
    CHECK(waits && H.doc == waitsDoc && said == "Those repairs wait for Fix Field Lengths (their records have wrong lengths).",
          "Check Log, a repair in a record with a wrong length: nothing written (%s), and why said: %s", H.doc == waitsDoc ? "so" : "written",
          said.c_str());
    [cw close];
    H.path = wasPath;
    int checked = gDocChecks;
    replaceDocument(was);  // the repairs here were the user's: none of their places is left in the log the next surface finds
    documentFollowed(checked);
}

}  // namespace checklog
