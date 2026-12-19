// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Enrich Log's checks: QRZ.com (missing fields, a changed record skipped, Connection refused held for 24 hours), HamQTH, the country
// data, and lookups again once an account is back; the country data from the AD1C file on the features log; changes proposed
// before the log changed going into their own records, or none; its status line in the language chosen.
//
// Shares:   its window (ew), its Find Data button and choose(): Settings' accounts check what an account removed does to Find Data.
// Needs:    Settings' accounts, for lookups again; the features log as the Log Table's part leaves it, for its country data.
// Never:    the network: the lookup fixtures answer (ADIFLINT_FAKE_LOOKUP_DIR; QRZ.com's refusal from a folder of the run's own).

#import "Harness.h"
#import "Parts.h"

namespace enrichlog {

NSWindow *ew;
NSButton *findData;
void choose(NSInteger i) {
    const char *items[] = {"Enrich from QRZ.com...", "Enrich from HamQTH...", "Enrich from Country Data..."};
    run(items[i]);
}

#pragma mark - Enrich Log

void qrz() {
    H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:5>AA7BQ <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:3>SSB <EOR>\n"
            "<CALL:7>AA7BQ/P <QSO_DATE:8>20261006 <TIME_ON:4>2305 <BAND:3>20m <MODE:3>SSB <EOR>\n"
            "<CALL:5>W1XYZ <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>20m <MODE:3>SSB <EOR>\n"
            "<CALL:6>OK2CQR <QSO_DATE:8>20261006 <TIME_ON:4>2315 <BAND:3>20m <MODE:2>CW <EOR>\n";
    H.path = "/tmp/enrich.adi";
    H.pos = 0;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    run("Enrich from QRZ.com...");
    ew = windowTitled(@"Enrich from QRZ.com");
    CHECK(ew != nil, "Enrich from QRZ.com window created");
    if (ew) {
        NSTableView *review = findTable(ew.contentView);
        findData = findButton(ew.contentView, @"Find Data");
        CHECK(review && findData && findButton(ew.contentView, @"Settings…"), "window controls present");
        NSPopUpButton *sourcePopup = findPopupWith(ew.contentView, @"HamQTH");
        CHECK(sourcePopup && sourcePopup.numberOfItems == 3 && [sourcePopup.titleOfSelectedItem isEqualToString:@"QRZ.com"],
              "Enrich from: QRZ.com, HamQTH, Country Data");
        [ew.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(ew.contentView) == 0, "Enrich controls do not overlap (%d overlaps)", overlaps(ew.contentView));

        // QRZ: missing fields for AA7BQ, the name only for AA7BQ/P, W1XYZ not found.
        choose(0);
        [findData performClick:nil];
        waitForStatus(ew, @"Untick", 3);
        std::vector<std::string> rows = reviewRows(review);
        snapshot(ew, "enrich-review");
        CHECK(hasRow(rows, "1 AA7BQ GRIDSQUARE=DM32af") && hasRow(rows, "1 AA7BQ CNTY=AZ,Maricopa") &&
                  hasRow(rows, "1 AA7BQ COUNTRY=UNITED STATES OF AMERICA") && hasRow(rows, "2 AA7BQ/P NAME=FRED L LLOYD"),
              "QRZ proposals (%zu rows)", rows.size());
        bool portableLocation = false;
        for (const std::string &r : rows) portableLocation |= r.rfind("2 AA7BQ/P GRIDSQUARE", 0) == 0;
        CHECK(!portableLocation, "no callbook location for the portable call");
        CHECK([labelWithLines(ew.contentView, 3) containsString:@"Found 1 of 3 calls (2 not found)"], "status: %s",
              labelWithLines(ew.contentView, 3).UTF8String);
        NSButton *apply = findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Changes", rows.size()]);
        CHECK(apply != nil, "Apply button names the count");
        int undo = H.undoActions;
        [apply performClick:nil];
        pump(0.1);
        CHECK(H.undoActions == undo + 1, "applied as one undo step");
        CHECK(H.doc.find("<MODE:3>SSB <NAME:12>FRED L LLOYD <QTH:10>SCOTTSDALE ") != std::string::npos &&
                  H.doc.find("<GRIDSQUARE:6>DM32af") != std::string::npos && H.doc.find("<CNTY:11>AZ,Maricopa") != std::string::npos,
              "QRZ data written with lengths:\n%s", H.doc.c_str());
        CHECK([labelWithLines(ew.contentView, 3) hasPrefix:@"Applied"], "applied status: %s", labelWithLines(ew.contentView, 3).UTF8String);
        {
            std::string hl;
            CHECK(noWarnings(&hl), "enriched log lints clean: %s", hl.c_str());
        }

        // Run again: nothing left to add.
        [findData performClick:nil];
        waitForStatus(ew, @"Nothing to add", 3);
        CHECK([labelWithLines(ew.contentView, 3) containsString:@"Nothing to add"], "second run: nothing to add");

        // HamQTH.
        choose(1);
        CHECK([ew.title isEqualToString:@"Enrich from HamQTH"] && reviewRows(review).empty(), "switched to HamQTH: %s",
              ew.title.UTF8String);
        [findData performClick:nil];
        waitForStatus(ew, @"Untick", 3);
        rows = reviewRows(review);
        CHECK(hasRow(rows, "4 OK2CQR GRIDSQUARE=jo70gg") && hasRow(rows, "4 OK2CQR CONT=EU") &&
                  hasRow(rows, "4 OK2CQR COUNTRY=CZECH REPUBLIC"),
              "HamQTH proposals (%zu rows)", rows.size());
        CHECK(findButton(ew.contentView, @"Untick All") != nil, "untick control");
        [findButton(ew.contentView, @"Untick All") performClick:nil];
        CHECK(findButton(ew.contentView, @"Apply Changes") != nil && !findButton(ew.contentView, @"Apply Changes").enabled,
              "nothing ticked: Apply disabled");
        [findButton(ew.contentView, @"Tick All") performClick:nil];
        [findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Changes", rows.size()]) performClick:nil];
        pump(0.1);
        CHECK(H.doc.find("<CONT:2>EU") != std::string::npos && H.doc.find("<GRIDSQUARE:6>jo70gg") != std::string::npos,
              "HamQTH data written");

        // Country data: CONT is still missing for AA7BQ.
        choose(2);
        [findData performClick:nil];
        waitForStatus(ew, @"known prefix", 3);
        rows = reviewRows(review);
        CHECK(hasRow(rows, "1 AA7BQ CONT=NA"), "country proposals (%zu rows): %s", rows.size(),
              labelWithLines(ew.contentView, 3).UTF8String);

        // An edit after Find Data: that record's changes are skipped, not misapplied.
        H.doc.replace(H.doc.find("<CALL:5>AA7BQ"), 13, "<CALL:5>AA7BX");
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        [findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Change%@", rows.size(), rows.size() == 1 ? @"" : @"s"])
            performClick:nil];
        pump(0.1);
        CHECK([labelWithLines(ew.contentView, 3) containsString:@"Skipped"], "changed record skipped: %s",
              labelWithLines(ew.contentView, 3).UTF8String);
        size_t bx = H.doc.find("<CALL:5>AA7BX");
        CHECK(bx != std::string::npos && H.doc.substr(bx, H.doc.find("<EOR>", bx) - bx).find("<CONT:") == std::string::npos,
              "nothing written to the changed record");

        // QRZ.com refuses service ("Connection refused": no sign-in for at least 24 hours, QRZ.com's XML Interface Specification
        // 1.34, "Error Conditions", read 2026-11-08): the run stops, and the next one doesn't ask QRZ.com at all until a sign-in
        // works (the account test, in Settings).
        NSString *refused = [tmp stringByAppendingPathComponent:@"qrz-refused"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[refused stringByAppendingPathComponent:@"qrz"]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        for (NSString *c in @[ @"AA7BX", @"AA7BQ", @"W1XYZ", @"OK2CQR" ])
            [@"<?xml version=\"1.0\" ?><QRZDatabase version=\"1.34\"><Session><Error>Connection refused</Error>"
             @"<GMTime>Sun Nov  8 16:00:00 2026</GMTime></Session></QRZDatabase>"
                writeToFile:[refused stringByAppendingPathComponent:[NSString stringWithFormat:@"qrz/%@.xml", c]]
                 atomically:YES
                   encoding:NSUTF8StringEncoding
                      error:nil];
        choose(0);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", refused.UTF8String, 1);
        [findData performClick:nil];
        waitForStatus(ew, @"24 hours", 3);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
        NSString *refusedSaid = labelWithLines(ew.contentView, 3);
        NSString *refusedIni = @(::ini().c_str());
        NSRange held = [refusedIni rangeOfString:@"qrzRefusedUntil="];
        CHECK([refusedSaid containsString:@"Connection refused"] && [refusedSaid containsString:@"at least 24 hours"] &&
                  held.location != NSNotFound && NSMaxRange(held) < refusedIni.length &&
                  isdigit([refusedIni characterAtIndex:NSMaxRange(held)]),
              "QRZ.com's Connection refused stops the run and is kept: %s", refusedSaid.UTF8String);
        [findData performClick:nil];  // the usual fixtures now, but QRZ.com isn't asked
        waitForStatus(ew, @"lookups wait until", 3);
        CHECK([labelWithLines(ew.contentView, 3) containsString:@"lookups wait until"],
              "within the 24 hours, Find Data doesn't ask QRZ.com: %s", labelWithLines(ew.contentView, 3).UTF8String);

    }
}

#pragma mark - Lookups again

void lookupsAgain() {
    if (ew) {
        // With the account back, lookups work again.
        choose(0);
        [findData performClick:nil];
        waitForStatus(ew, @"Found", 3);
        // AA7BQ's record has its fields since the first run, so only the others are looked up.
        CHECK([labelWithLines(ew.contentView, 3) containsString:@"Found 0 of 3 calls (3 not found)"] &&
                  [labelWithLines(ew.contentView, 3) containsString:@"1 record already had these fields"],
              "lookups after saving: %s", labelWithLines(ew.contentView, 3).UTF8String);
        [ew orderOut:nil];
    }
}

#pragma mark - Country data on the features log

void countryData() {
    auto findData = [&](const char *item, NSString *title, NSString *wait) {
        run(item);
        NSWindow *ew = windowTitled(title);
        CHECK(ew != nil, "%s window", title.UTF8String);
        if (!ew) return std::make_pair((NSWindow *)nil, std::vector<std::string>());
        [findButton(ew.contentView, @"Find Data") performClick:nil];
        waitForStatus(ew, wait, 3);
        return std::make_pair(ew, reviewRows(findTable(ew.contentView)));
    };
    // Country data (the AD1C file installed beside the plugin).
    auto [ce, crows] = findData("Enrich from Country Data...", @"Enrich from Country Data", @"known prefix");
    if (ce) {
        CHECK(hasRow(crows, "3 DL1AB DXCC=230") && hasRow(crows, "3 DL1AB CQZ=14") && hasRow(crows, "3 DL1AB CONT=EU") &&
                  hasRow(crows, "1 K1AD DXCC=291") && hasRow(crows, "2 K1AE ITUZ=8"),
              "country proposals (%zu rows): %s", crows.size(), labelWithLines(ce.contentView, 3).UTF8String);
        CHECK([labelWithLines(ce.contentView, 3) containsString:@"4 of 4 calls have a known prefix"], "country status: %s",
              labelWithLines(ce.contentView, 3).UTF8String);
        applyAll(ce, crows.size());
        CHECK(has("<DXCC:3>230") && has("<CLUBLOG_QSO_UPLOAD_STATUS:1>M"), "country data written; the uploaded QSO is now M");
        snapshot(ce, "enrich-country");
        [ce orderOut:nil];
    }
}

#pragma mark - Changes proposed before the log changed

// The lookups come before the log may have been edited: Apply finds each change's record again in the log as it is (a record typed
// above them moves them, and they are written into their own records); a record that went gets nothing, and its changes stay listed;
// another log active, nothing is written into it.
void stale() {
    const std::string was = H.doc, wasPath = H.path;
    const intptr_t wasBuffer = H.bufferId;
    const std::string head = "stale\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    const std::string base = head + "<CALL:5>3A2MW <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:2>CW <EOR>\n"
                                    "<CALL:5>4L1AB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m <MODE:2>CW <EOR>\n";
    const std::string above = "<CALL:4>W9ZZ <QSO_DATE:8>20261006 <TIME_ON:4>2100 <BAND:3>20m <MODE:2>CW <EOR>\n";
    auto shown = [&](const std::string &doc) {
        int checked = gDocChecks;
        H.doc = doc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    auto lineOf = [](const std::string &doc, const char *call) {
        size_t at = doc.find("<CALL:" + std::to_string(std::strlen(call)) + ">" + call + " ");
        if (at == std::string::npos) return std::string();
        size_t b = doc.rfind('\n', at) + 1, e = doc.find('\n', at);
        return doc.substr(b, e - b + 1);
    };
    H.path = "/tmp/stale.adi";
    shown(base);
    run("Enrich from Country Data...");
    NSWindow *ce = windowTitled(@"Enrich from Country Data");
    if (!ce) return;
    auto find = [&]() {
        [findButton(ce.contentView, @"Find Data") performClick:nil];
        waitUntil([&] { return [labelWithLines(ce.contentView, 3) containsString:@"known prefix"]; });
        return reviewRows(findTable(ce.contentView));
    };
    auto said = [&]() { return std::string(labelWithLines(ce.contentView, 3).UTF8String); };
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and replies with it
    auto applyThem = [&](size_t n) {  // "Apply n Change(s)", as applyAll finds it, pressed at once
        NSButton *b = findButton(ce.contentView, [NSString stringWithFormat:@"Apply %zu Change%@", n, n == 1 ? @"" : @"s"]);
        press(b);
        return b != nil;
    };

    // A record typed above them in the editor after Find Data: each change written into its own record; the new one left alone.
    std::vector<std::string> proposed = find();
    H.doc.insert(head.size(), above);
    notify(SCN_MODIFIED, 0, (intptr_t)head.size(), SC_MOD_INSERTTEXT);
    bool applied = applyThem(proposed.size());
    CHECK(applied && hasRow(proposed, "2 4L1AB DXCC=75") && hasRow(proposed, "1 3A2MW DXCC=260") && lineOf(H.doc, "W9ZZ") == above &&
              lineOf(H.doc, "4L1AB").find("<DXCC:2>75") != std::string::npos && lineOf(H.doc, "3A2MW").find("<DXCC:3>260") != std::string::npos &&
              said().find("Skipped") == std::string::npos,
          "Enrich, a record typed above after Find Data: each change in its own record, the new one left alone (%s):\n%s", said().c_str(),
          H.doc.c_str());

    // 4L1AB deleted after Find Data: 3A2MW's written; 4L1AB's written nowhere, still listed, and counted.
    shown(base);
    proposed = find();
    if (size_t gone = H.doc.find(lineOf(base, "4L1AB")); gone != std::string::npos) H.doc.erase(gone, lineOf(base, "4L1AB").size());
    notify(SCN_MODIFIED, 0, (intptr_t)head.size(), SC_MOD_DELETETEXT);
    applied = applyThem(proposed.size());
    std::vector<std::string> left = reviewRows(findTable(ce.contentView));
    CHECK(applied && lineOf(H.doc, "3A2MW").find("<DXCC:3>260") != std::string::npos && lineOf(H.doc, "4L1AB").empty() && !left.empty() &&
              hasRow(left, "2 4L1AB DXCC=75") && said().find("Skipped") != std::string::npos,
          "Enrich, a record deleted after Find Data: the other's changes written, its own still listed (%zu) and counted: %s", left.size(),
          said().c_str());

    // Another log active when Apply is pressed (a copy of the same QSOs): nothing written into it.
    shown(base);
    proposed = find();
    const std::string copy = "copy\n<ADIF_VER:5>3.1.7\n<EOH>\n" + base.substr(head.size());
    H.bufferId = wasBuffer + 11;
    H.path = "/tmp/stale-copy.adi";
    H.doc = copy;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    applied = applyThem(proposed.size());
    CHECK(applied && H.doc == copy && said() == "Switch back to the log these changes are for, then Apply.",
          "Enrich, another log active at Apply: nothing written into it (%s): %s", H.doc == copy ? "so" : "written", said().c_str());

    // The status line in the language chosen (Nextpad++'s): Find Data's refusal said in German once German is chosen.
    {
        auto language = [](const char *code) {
            setenv("ADIFLINT_TEST_HOST_LANGUAGE", code, 1);
            [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
            pump(0.3);
        };
        NSButton *findIt = findButton(ce.contentView, @"Find Data");
        shown("no records here\n");
        language("de");
        press(findIt);
        std::string german = said();
        language("en");
        CHECK(german == "Dieses Dokument hat keine ADIF-Datensätze.", "Enrich's status line, German chosen: %s", german.c_str());
    }

    [ce orderOut:nil];
    H.bufferId = wasBuffer;
    H.path = wasPath;
    H.doc = was;
    notify(NPPN_BUFFERACTIVATED);
    shown(was);
}

}  // namespace enrichlog
