// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Import window's checks: confirmations from QRZ.com Logbook, eQSL, LoTW, eQSL.info and DxQSO on the features log (QSOs the log
// lacks added, the ones it has gaining confirmations), and a CSV spreadsheet's names and formats made ADIF; a list made before the log
// changed, or for another log, importing nothing.
//
// Shares:   outDir, the features log's folder for what its tools save (ADIFLINT_TEST_SAVE_DIR, ADIFLINT_TEST_FOLDER).
// Needs:    for the CSV import, the features log as Cabrillo's export leaves it; for the list made before the log changed,
//           Settings' accounts.
// Never:    the network: the lookup fixtures answer each download (what is asked is logged in their uploads.log).

#import "Harness.h"
#import "Parts.h"

namespace imports {

NSString *outDir;

#pragma mark - Confirmations

// The features log, which the parts after it work on in turn (the Log Table's edits, country data, lookups, distance, Cabrillo,
// CSV, Sort and Organize), and its folder.
void confirmations() {
    outDir = [tmp stringByAppendingPathComponent:@"out8"];
    [[NSFileManager defaultManager] createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
    setenv("ADIFLINT_TEST_SAVE_DIR", outDir.UTF8String, 1);
    setenv("ADIFLINT_TEST_FOLDER", outDir.UTF8String, 1);
    H.doc = "features\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>K1AD <QSO_DATE:8>20261006 <TIME_ON:4>2250 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
            "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:6>FN42aa <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
            "<CALL:4>K1AE <QSO_DATE:8>20261006 <TIME_ON:4>2255 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
            "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>FN31 <CLUBLOG_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
            "<CALL:5>DL1AB <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D "
            "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>JO62 <EOR>\n";
    H.path = "/tmp/features.adi";
    H.pos = 0;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);

    // Import from a site (fixtures): QSOs the log lacks are added, the ones it has gain confirmations.
    // One row per downloaded QSO: action, call, ..., changes; ticks as shown.
    auto importRows = [&](NSWindow *iw) {
        std::vector<std::string> out;
        NSTableView *it = findTable(iw.contentView);
        NSInteger n = it ? [it.dataSource numberOfRowsInTableView:it] : 0;
        for (NSInteger r = 0; r < n; ++r) {
            NSView *tick = [it.delegate tableView:it viewForTableColumn:[it tableColumnWithIdentifier:@"__use"] row:r];
            bool on = [tick isKindOfClass:NSButton.class] && ((NSButton *)tick).state == NSControlStateValueOn;
            out.push_back(std::string(on ? "[x] " : "[ ] ") + cell(it, r, @"0").UTF8String + " " + cell(it, r, @"1").UTF8String +
                          " " + cell(it, r, @"8").UTF8String);
        }
        return out;
    };
    auto download = [&](const char *item, NSString *title) {
        run(item);
        NSWindow *iw = windowTitled(title);
        CHECK(iw != nil, "%s window", title.UTF8String);
        if (!iw) return (NSWindow *)nil;
        [findButton(iw.contentView, @"Download") performClick:nil];
        waitUntil([&] { return [labelWithLines(iw.contentView, 4) containsString:@"downloaded from"]; });
        return iw;
    };
    auto dumpRows = [](const std::vector<std::string> &rows) {
        std::string d;
        for (const std::string &r : rows) d += "\n  " + r;
        return d;
    };
    NSWindow *qi = download("Import from QRZ.com Logbook...", @"Import from QRZ.com Logbook");
    if (qi) {
        std::vector<std::string> rows = importRows(qi);
        CHECK(rows.size() == 2 &&
                  hasRow(rows, "[x] update K1AE QRZCOM_QSO_UPLOAD_STATUS=Y, QRZCOM_QSO_DOWNLOAD_STATUS=Y, QRZCOM_QSO_DOWNLOAD_DATE=" +
                                   utcDate() + ", APP_QRZLOG_STATUS=C, APP_QRZLOG_QSLDATE=20261007") &&
                  hasRow(rows, "[x] add W8NEW new record"),
              "QRZ.com Logbook rows (K1AD has nothing to add):%s", dumpRows(rows).c_str());
        CHECK([labelWithLines(qi.contentView, 4) containsString:@"3 QSOs downloaded from QRZ.com Logbook from 2026-10-06 to 2026-10-06: "
                                                                @"1 QSO to add, 1 record to update, 1 already in the log"],
              "QRZ status: %s", labelWithLines(qi.contentView, 4).UTF8String);
        NSButton *also = findButton(qi.contentView, @"Also list QSOs already in the log");
        [also performClick:nil];
        CHECK(importRows(qi).size() == 3 && hasRow(importRows(qi), "[ ] in log K1AD nothing to add"), "in-log rows listed:%s",
              dumpRows(importRows(qi)).c_str());
        [also performClick:nil];
        [qi.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(qi.contentView) == 0, "Import controls do not overlap (%d)", overlaps(qi.contentView));
        snapshot(qi, "import-qrz");
        int undo = H.undoActions;
        applyAll(qi, 2);
        CHECK(H.undoActions == undo + 1 && has("<APP_QRZLOG_STATUS:1>C") && has("<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") &&
                  has("<CALL:5>W8NEW <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                      "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>EN61 <RST_SENT:2>59 <RST_RCVD:2>57 <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>") &&
                  !has("APP_QRZLOG_LOGID"),
              "QRZ import in one undo step; confirmation fields don't make K1AE modified:\n%s", H.doc.c_str());
        CHECK([labelWithLines(qi.contentView, 4) hasPrefix:@"Added 1 QSO and updated 1 record from QRZ.com Logbook"],
              "QRZ applied: %s", labelWithLines(qi.contentView, 4).UTF8String);
        [qi orderOut:nil];
    }
    NSWindow *ei = download("Import from eQSL...", @"Import from eQSL");
    if (ei) {
        std::vector<std::string> rows = importRows(ei);
        CHECK(rows.size() == 2 && hasRow(rows, "[x] update K1AD EQSL_QSL_RCVD=Y, EQSL_QSLRDATE=20261007") &&
                  hasRow(rows, "[ ] add W9NO new record"),
              "eQSL rows (W9NO offered, not ticked):%s", dumpRows(rows).c_str());
        applyAll(ei, 1);
        CHECK(has("<EQSL_QSL_RCVD:1>Y") && has("<QRZCOM_QSO_UPLOAD_STATUS:1>Y") && !has("W9NO"),
              "eQSL confirmation written, W9NO not added, upload status kept");
        [ei orderOut:nil];
    }
    NSWindow *li = download("Import from LoTW...", @"Import from LoTW");
    if (li) {
        std::vector<std::string> rows = importRows(li);
        CHECK(rows.size() == 3 && hasRow(rows, "[x] add AA7BQ new record") &&
                  hasRow(rows, "[x] update K1AD STATE=MA, LOTW_QSL_SENT=Y, LOTW_QSLSDATE=20261007, LOTW_QSL_RCVD=Y, LOTW_QSLRDATE=20261008") &&
                  hasRow(rows, "[x] update DL1AB LOTW_QSL_SENT=Y, LOTW_QSLSDATE=20261007"),
              "LoTW rows:%s", dumpRows(rows).c_str());
        // Untick AA7BQ: it is not added.
        NSTableView *lt = findTable(li.contentView);
        NSInteger aa = -1;
        for (NSInteger r = 0; r < (NSInteger)rows.size(); ++r)
            if ([cell(lt, r, @"1") isEqualToString:@"AA7BQ"]) aa = r;
        NSButton *tick = aa >= 0 ? [lt viewAtColumn:[lt columnWithIdentifier:@"__use"] row:aa makeIfNecessary:YES] : nil;
        [tick performClick:nil];
        applyAll(li, 2);
        CHECK(!has("AA7BQ") && has("<STATE:2>MA") && has("<LOTW_QSL_RCVD:1>Y") && has("<QRZCOM_QSO_UPLOAD_STATUS:1>M"),
              "LoTW applied without AA7BQ; K1AD's new STATE makes its QRZ upload out of date (M):\n%s", H.doc.c_str());
        [li orderOut:nil];
    }
    // eQSL.info: your QSOs there; the one the log has is marked as on eQSL.info, the other added. The log is put
    // back afterwards, for the checks below.
    std::string beforeEqslInfo = H.doc;
    NSWindow *eiw = download("Import from eQSL.info...", @"Import from eQSL.info");
    if (eiw) {
        std::vector<std::string> rows = importRows(eiw);
        CHECK(rows.size() == 2 && hasRow(rows, "[x] update K1AE APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS=Y") &&
                  hasRow(rows, "[x] add W0NEW new record") &&
                  fileText(std::string(argv[2]) + "/uploads.log").find("EQSLINFO EXPORT since=2026-10-06 until=2026-10-06") != std::string::npos,
              "eQSL.info rows:%s", dumpRows(rows).c_str());
        applyAll(eiw, 2);
        CHECK(has("<CALL:5>W0NEW") && has("<APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS:1>Y"), "eQSL.info applied");
        [eiw orderOut:nil];
        H.doc = beforeEqslInfo;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }
    // DxQSO: every page of the log (each page's token sent back), only the log's dates kept; marked as in DxQSO.
    NSWindow *dxw = download("Import from DxQSO...", @"Import from DxQSO");
    if (dxw) {
        std::vector<std::string> rows = importRows(dxw);
        std::string dl = fileText(std::string(argv[2]) + "/uploads.log");
        CHECK(rows.size() == 2 && hasRow(rows, "[x] update K1AE APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS=Y") &&
                  hasRow(rows, "[x] add K1DXQ new record") &&
                  dl.find("DXQSO DOWNLOAD page 1") != std::string::npos && dl.find("DXQSO DOWNLOAD page 2 token page2") != std::string::npos &&
                  !hasRow(rows, "JA1OLD"),
              "DxQSO rows:%s", dumpRows(rows).c_str());
        applyAll(dxw, 2);
        CHECK(has("<CALL:5>K1DXQ") && has("<APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS:1>Y") && !has("APP_DXQSO_ID"),
              "DxQSO applied, without its own fields");
        [dxw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(dxw.contentView) == 0, "DxQSO import controls do not overlap");
        [dxw orderOut:nil];
        H.doc = beforeEqslInfo;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }
}

#pragma mark - A CSV spreadsheet

void csv() {
    NSString *csvPath = [tmp stringByAppendingPathComponent:@"park.csv"];
    [@"\xEF\xBB\xBF" @"Callsign,Date,UTC,Freq (kHz),Mode,Notes\r\nW1AW,2026-10-06,23:10,14250,SSB,\"hello, world\"\r\n"
        writeToFile:csvPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    setenv("ADIFLINT_TEST_OPEN_FILE", csvPath.UTF8String, 1);
    run("Import CSV...");
    NSWindow *iw = windowTitled(@"Import CSV");
    if (NEED(iw, "Import CSV opens")) {
        [findButton(iw.contentView, @"Choose…") performClick:nil];
        NSTableView *it = findTable(iw.contentView);
        CHECK(tableRows(it) == 1 && [cell(it, 0, @"0") isEqualToString:@"W1AW"] && [cell(it, 0, @"3") isEqualToString:@"20m"],
              "CSV preview: %s", status(iw).c_str());
        [iw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(iw.contentView) == 0, "Import CSV controls do not overlap (%d)", overlaps(iw.contentView));
        snapshot(iw, "import-csv");
        int undo = H.undoActions;
        [findButton(iw.contentView, @"Add 1 QSO") performClick:nil];
        pump(0.2);
        CHECK(has("<CALL:4>W1AW") && has("<TIME_ON:4>2310") && has("<FREQ:6>14.250") && has("<COMMENT:12>hello, world") &&
                  H.undoActions == undo + 1,
              "CSV row added in one undo step:\n%s", H.doc.c_str());
        CHECK(status(iw).find("Added 1 QSO from park.csv") == 0, "import status: %s", status(iw).c_str());
        [iw orderOut:nil];
    }
    unsetenv("ADIFLINT_TEST_OPEN_FILE");
    {
        std::string hl;
        CHECK(noErrors(&hl), "the log lints clean after all of that: %s", hl.c_str());
    }
}

#pragma mark - A list made before the log changed

// Apply imports what the list showed only into the log it was made from: the log edited in the editor between the download and Apply,
// or another log active then, nothing is written (the text byte for byte), the status line says so, and the list is made again.
void stale() {
    const std::string was = H.doc, wasPath = H.path;
    const intptr_t wasBuffer = H.bufferId;
    const std::string base = "features\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                             "<CALL:4>K1AD <QSO_DATE:8>20261006 <TIME_ON:4>2250 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                             "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:6>FN42aa <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
                             "<CALL:4>K1AE <QSO_DATE:8>20261006 <TIME_ON:4>2255 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                             "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>FN31 <CLUBLOG_QSO_UPLOAD_STATUS:1>Y <EOR>\n";
    const std::string refused = "Not written: the log changed since the list was made. The list now shows the log as it is: check it, then "
                                "apply again.";
    auto shown = [&](const std::string &doc) {
        int checked = gDocChecks;
        H.doc = doc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    H.path = "/tmp/features.adi";
    shown(base);
    run("Import from QRZ.com Logbook...");
    NSWindow *qi = windowTitled(@"Import from QRZ.com Logbook");
    if (!qi) return;
    auto download = [&]() {
        [findButton(qi.contentView, @"Download") performClick:nil];
        return waitUntil([&] { return [labelWithLines(qi.contentView, 4) containsString:@"downloaded from"]; });
    };
    auto said = [&]() { return std::string(labelWithLines(qi.contentView, 4).UTF8String); };
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and replies with it

    // The log edited (K1AD's band, in the editor) after the download was listed.
    bool listed = download();
    NSButton *apply = findButton(qi.contentView, @"Apply 2 Changes");
    size_t at = H.doc.find("<BAND:3>20m");
    H.doc.replace(at, 11, "<BAND:3>40m");
    notify(SCN_MODIFIED, 0, (intptr_t)at, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
    std::string then = H.doc;
    press(apply);
    CHECK(listed && apply && H.doc == then && said() == refused, "Import, the log edited after the list was made: Apply writes nothing "
          "(%s), and says so: %s", H.doc == then ? "so" : "written", said().c_str());

    // Another log active (a copy of the same QSOs) when Apply is pressed on the list made for this one.
    shown(base);
    listed = download();
    apply = findButton(qi.contentView, @"Apply 2 Changes");
    const std::string copy = "copy\n<ADIF_VER:5>3.1.7\n<EOH>\n" + base.substr(base.find("<CALL:4>K1AD"));
    H.bufferId = wasBuffer + 9;
    H.path = "/tmp/features-copy.adi";
    H.doc = copy;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    press(apply);
    CHECK(listed && apply && H.doc == copy && said() == refused, "Import, another log active when Apply is pressed: nothing written into it "
          "(%s), and said: %s", H.doc == copy ? "so" : "written", said().c_str());

    [qi orderOut:nil];
    H.bufferId = wasBuffer;
    H.path = wasPath;
    H.doc = was;
    notify(NPPN_BUFFERACTIVATED);
    shown(was);
}

}  // namespace imports
