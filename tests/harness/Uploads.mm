// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Uploads & Confirmations' checks: Settings' upload accounts; each service's upload, what it sends and keeps and what its status
// line says; LoTW through a stand-in TQSL, checked first against TQSL's Station Locations and certificates; the overview per
// service, with a Keychain that refuses; Awards; the marks for replies that come after the log changed, in their own records or
// named; and the account each upload goes as, never one switched off.
//
// Needs:    the log the log tools and Activations & Spots leave (it adds two QSOs to it).
// Never:    the network (the lookup fixtures answer every service, each upload noted in their uploads.log), the real TQSL (a
//           script of the run's own, its data in ADIFLINT_TEST_TQSL_DIR), the Keychain (test mode's accounts, in memory).

#import "Harness.h"
#import "Parts.h"

namespace uploads {

#pragma mark - Uploads

void uploads() {
    NSString *fake = @(argv[2]);
    NSString *logPath = [fake stringByAppendingPathComponent:@"uploads.log"];
    [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[fake stringByAppendingPathComponent:@"wrl"] error:nil];  // a failed run's answers
    auto uploadsLog = [&]() {
        return std::string(([NSString stringWithContentsOfFile:logPath encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
    };
    auto count = [](const std::string &hay, const std::string &needle) {
        size_t n = 0;
        for (size_t p = hay.find(needle); p != std::string::npos; p = hay.find(needle, p + 1)) ++n;
        return n;
    };
    // One QSO the logbook already has, and one that can't be sent (no MODE).
    H.doc += "<CALL:4>DUPE <QSO_DATE:8>20261006 <TIME_ON:4>2315 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>\n"
             "<CALL:4>NOMO <QSO_DATE:8>20261006 <TIME_ON:4>2320 <BAND:3>20m <STATION_CALLSIGN:4>KW9D <EOR>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    size_t records = count(H.doc, "<EOR>");
    auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };
    auto waitDone = [&](NSWindow *w) {
        for (int i = 0; i < 200; ++i) {
            std::string s = status(w);
            if (s.find("Sending") == std::string::npos && s.find("is signing") == std::string::npos) break;
            pump(0.05);
        }
    };

    // Settings lists the upload accounts.
    run("Settings...");
    NSWindow *setw = settingsWindow();
    if (NEED(setw, "Settings opens")) {
        openSettingsGroup(setw, @"settings.accounts");
        SettingsRow club = settingsRow(setw, 4);
        CHECK(club.title && [club.title.stringValue isEqualToString:@"Club Log"] &&
                  [labelContaining(club.box, @"Token") length] > 0 && !findButton(club.box, @"Test Sign-In").hidden,
              "Club Log's card asks for a token, and can test it: %s", club.secret.placeholderString.UTF8String);
        NSView *eq = viewWithIdentifier(setw.contentView, @"settings.account.eqsl");
        NSButton *test = eq ? findButton(eq, @"Test Sign-In") : nil;
        CHECK(eq && test && test.hidden, "eQSL has no sign-in test button");
        NSView *ql = viewWithIdentifier(setw.contentView, @"settings.account.qrz-logbook");
        CHECK(ql && !findButton(ql, @"Test Sign-In").hidden, "QRZ Logbook key can be tested");
        SettingsRow hrd = settingsRow(setw, 9);
        CHECK(hrd.title && [hrd.title.stringValue isEqualToString:@"HRDLog.net"] && [hrd.user.placeholderString isEqualToString:@"Callsign"],
              "HRDLog asks for a callsign and upload code");
        SettingsRow wrlRow = settingsRow(setw, 8);
        openAccount(wrlRow);
        NSButton *wtest = wrlRow.box ? findButton(wrlRow.box, @"Test Sign-In") : nil;
        [wtest performClick:nil];
        waitUntil([&] { return [wrlRow.pill.toolTip containsString:@"accepted the key"]; });
        NSString *said = wrlRow.pill.toolTip ?: @"";
        CHECK(wtest && !wtest.hidden && [wrlRow.pill.stringValue isEqualToString:@"Signed in"] &&
                  [said containsString:@"World Radio League accepted the key (membership: premium). Uploads of up to 50000 QSOs a day. Uploads go to your default logbook."],
              "the WRL key test: the pill says Signed in, its detail in the tooltip: %s", said.UTF8String);
        closeSettings();
    }

    // QRZ.com Logbook: lists what it would send; nothing goes until Upload.
    run("Upload to QRZ.com Logbook...");
    NSWindow *qz = windowTitled(@"Upload to QRZ.com Logbook");
    NSTableView *qt = qz ? findTable(qz.contentView) : nil;
    CHECK(qt && (size_t)[qt.dataSource numberOfRowsInTableView:qt] == records, "every record listed (%ld of %zu)",
          qt ? (long)[qt.dataSource numberOfRowsInTableView:qt] : -1L, records);
    NSButton *send = qz ? findButton(qz.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) : nil;
    CHECK(send != nil && status(qz).find("Nothing is sent until you press Upload") != std::string::npos,
          "Upload button counts the sendable QSOs: %s", status(qz).c_str());
    CHECK(uploadsLog().empty(), "nothing sent before Upload");
    if (qt) {
        [qz.contentView layoutSubtreeIfNeeded];
        NSButton *box = [qt viewAtColumn:0 row:0 makeIfNecessary:YES];
        [box performClick:nil];
        NSString *less = [NSString stringWithFormat:@"Upload %zu QSOs", records - 2];
        CHECK(findButton(qz.contentView, less) != nil, "the count follows the ticks");
        H.doc += "\n";
        notify(SCN_MODIFIED, 0, (intptr_t)H.doc.size() - 1, SC_MOD_INSERTTEXT);
        pump(1.2);
        CHECK(![qz.contentView isHidden] && findButton(qz.contentView, less) != nil &&
                  ![(NSButton *)[qt viewAtColumn:0 row:0 makeIfNecessary:YES] state],
              "an unticked QSO stays unticked after an edit to the log");
        [findButton(qz.contentView, @"Tick All") performClick:nil];
        send = findButton(qz.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]);
    }
    if (qz) {
        [qz.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(qz.contentView) == 0, "Upload controls do not overlap (%d)", overlaps(qz.contentView));
        snapshot(qz, "upload-qrz");
    }
    [send performClick:nil];
    waitDone(qz);
    std::string log = uploadsLog();
    CHECK(count(log, "QRZ <CALL:") == records - 1 && log.find("QRZCOM_QSO_UPLOAD") == std::string::npos &&
              log.find("<CALL:4>NOMO") == std::string::npos,
          "one INSERT per QSO, no status fields, nothing for the record without MODE");
    CHECK(count(H.doc, "<QRZCOM_QSO_UPLOAD_STATUS:1>Y") == records - 1 && count(H.doc, "<QRZCOM_QSO_UPLOAD_DATE:8>" + utcDate()) == records - 1,
          "status Y and today's date on the %zu sent (DUPE counts: already in the logbook)", records - 1);
    CHECK(status(qz).find("Sent " + std::to_string(records - 1) + " of " + std::to_string(records - 1)) == 0 &&
              status(qz).find("one undo step") != std::string::npos,
          "QRZ summary: %s", status(qz).c_str());
    if (qt) {
        bool dupeShown = false;
        for (NSInteger r = 0; r < [qt.dataSource numberOfRowsInTableView:qt]; ++r)
            if ([cell(qt, r, @"1") isEqualToString:@"DUPE"]) dupeShown = [cell(qt, r, @"7") isEqualToString:@"already in the logbook"];
        CHECK(dupeShown, "the duplicate is reported as already in the logbook");
        snapshot(qz, "upload-qrz-done");
    }
    CHECK(!findButton(qz.contentView, @"Upload").enabled, "Upload is off after a run until Refresh");
    [findButton(qz.contentView, @"Refresh") performClick:nil];
    CHECK(status(qz).find("Nothing to send") == 0, "afterwards nothing is left to send: %s", status(qz).c_str());
    // Sending uploaded QSOs again replaces QRZ's copies.
    NSButton *listSent = nil;
    NSMutableArray *qboxes = [NSMutableArray array];
    collect(qz.contentView, NSButton.class, qboxes);
    for (NSButton *b in qboxes)
        if ([b.title isEqualToString:@"Also list QSOs already sent"]) listSent = b;
    [listSent performClick:nil];
    [findButton(qz.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
    waitDone(qz);
    CHECK(count(uploadsLog(), "QRZ REPLACE <CALL:") == records - 1, "re-sent with OPTION=REPLACE (%zu)",
          count(uploadsLog(), "QRZ REPLACE <CALL:"));
    [listSent performClick:nil];
    // Editing an uploaded QSO by hand makes it M: modified since upload.
    size_t k1 = H.doc.find("<CALL:4>K1AB");
    size_t st = k1 == std::string::npos ? k1 : H.doc.find("<MY_STATE:2>KS", k1);
    CHECK(st != std::string::npos, "the log has K1AB's record, with MY_STATE KS, to edit by hand");
    if (st == std::string::npos) return;
    H.doc.replace(st + 12, 2, "MO");
    notify(SCN_MODIFIED, 0, (intptr_t)st + 12, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
    pump(1.0);
    std::string k1rec = H.doc.substr(k1, H.doc.find("<EOR>", k1) - k1);
    CHECK(k1rec.find("<QRZCOM_QSO_UPLOAD_STATUS:1>M") != std::string::npos, "hand edit marks M:\n%s", k1rec.c_str());
    [qz orderOut:nil];

    // eQSL, with a QTH nickname.
    run("Upload to eQSL...");
    NSWindow *eq = windowTitled(@"Upload to eQSL");
    if (NEED(eq, "Upload to eQSL opens")) {
        NSMutableArray *fields = [NSMutableArray array];
        collect(eq.contentView, NSTextField.class, fields);
        for (NSTextField *f in fields)
            if ([f.placeholderString isEqualToString:@"optional"]) f.stringValue = @"PARK";
        [findButton(eq.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(eq);
        log = uploadsLog();
        CHECK(count(log, "EQSL ") == records - 1 && count(log, "<APP_EQSL_QTH_NICKNAME:4>PARK <EOR>") == records - 1 &&
                  count(log, "<EOH>") >= records - 1,
              "eQSL: one file per QSO with the nickname");
        CHECK(count(H.doc, "<EQSL_QSL_SENT:1>Y") == records - 1, "EQSL_QSL_SENT set: %s", status(eq).c_str());
        [eq orderOut:nil];
    }

    // Club Log: its REST API, one POST /qso/batch for these few, each QSO under the callsign chosen, each marked from
    // its own result.
    run("Upload to Club Log...");
    NSWindow *cl = windowTitled(@"Upload to Club Log");
    if (NEED(cl, "Upload to Club Log opens")) {
        CHECK([labelContaining(cl.contentView, @"Club Log token saved") length] > 0, "the Club Log account line names the token");
        [findButton(cl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(cl);
        log = uploadsLog();
        CHECK(count(log, "CLUBLOG {\"qsos\":[") == 1 && count(log, "{\"call\":\"KW9D\",\"adif\":") == records - 1,
              "Club Log: one batch, every QSO under KW9D");
        CHECK(count(H.doc, "<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                  status(cl).find("Club Log took " + std::to_string(records - 2) + " and already had 1.") == 0,  // DUPE: had it
              "Club Log status: %s", status(cl).c_str());
        snapshot(cl, "upload-clublog");
        [cl orderOut:nil];
    }

    // World Radio League: start an import, send the file to its address, ask until it is done.
    run("Upload to World Radio League...");
    NSWindow *wl = windowTitled(@"Upload to World Radio League");
    auto waitWrl = [&](NSWindow *w) {  // its steps end in "…" until the run is over
        waitUntil([&] { return !status(w).empty() && status(w).rfind("…") != status(w).size() - 3; });
    };
    if (NEED(wl, "Upload to World Radio League opens")) {
        CHECK([labelContaining(wl.contentView, @"World Radio League API key saved") containsString:@"default logbook"],
              "the WRL account line");
        [findButton(wl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitWrl(wl);
        log = uploadsLog();
        CHECK(count(log, "WRL START {\"programId\":\"ADIF Lint\"}") == 1 && count(log, "WRL PUT https://storage.example.test/upload") == 1 &&
                  count(log, "<CALL:") >= records - 1,
              "WRL: one import started and its file sent");
        std::string want = "World Radio League imported " + std::to_string(records - 2) + " of " + std::to_string(records - 1) +
                           " QSOs; 1 was already there.";
        CHECK(count(H.doc, "<APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                  count(H.doc, "<APP_ADIFLINT_WRL_QSO_UPLOAD_DATE:8>" + utcDate()) == records - 1 && status(wl).find(want) == 0,
              "WRL status: %s", status(wl).c_str());
        [wl.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(wl.contentView) == 0, "WRL controls do not overlap");
        snapshot(wl, "upload-wrl");
        // One import at a time: a second gets 409 CONFLICT, and nothing is marked.
        NSString *wrlDir = [fake stringByAppendingPathComponent:@"wrl"];
        [[NSFileManager defaultManager] createDirectoryAtPath:wrlDir withIntermediateDirectories:YES attributes:nil error:nil];
        [@"HTTP 409\n\n{\"data\":null,\"meta\":null,\"error\":{\"code\":\"CONFLICT\",\"message\":\"An ADIF import is already running for this account.\"}}"
            writeToFile:[wrlDir stringByAppendingPathComponent:@"start.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSButton *listSentW = nil;
        NSMutableArray *wboxes = [NSMutableArray array];
        collect(wl.contentView, NSButton.class, wboxes);
        for (NSButton *b in wboxes)
            if ([b.title isEqualToString:@"Also list QSOs already sent"]) listSentW = b;
        [listSentW performClick:nil];
        std::string beforeW = H.doc;
        [findButton(wl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitWrl(wl);
        CHECK(H.doc == beforeW && status(wl).find("Another import is running") == 0 &&
                  status(wl).find("It says: An ADIF import is already running") != std::string::npos,
              "WRL conflict: %s", status(wl).c_str());
        // A rejected file: its reason, nothing marked.
        [[NSFileManager defaultManager] removeItemAtPath:[wrlDir stringByAppendingPathComponent:@"start.txt"] error:nil];
        [@"{\"data\":{\"id\":\"8d2f4b1a-3c5e-4f60-9a7b-1c2d3e4f5a6b\",\"status\":\"rejected\",\"errorCode\":\"IMPORT_QUOTA_EXHAUSTED\"},\"meta\":null,\"error\":null}"
            writeToFile:[wrlDir stringByAppendingPathComponent:@"import.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [findButton(wl.contentView, @"Refresh") performClick:nil];
        [findButton(wl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitWrl(wl);
        CHECK(H.doc == beforeW && status(wl).find("World Radio League refused the file (today's import allowance is used up") == 0,
              "WRL rejected: %s", status(wl).c_str());
        [[NSFileManager defaultManager] removeItemAtPath:wrlDir error:nil];
        [listSentW performClick:nil];
        [wl orderOut:nil];
    }

    // HRDLog.net and HamQTH: one QSO per request; the duplicate counts as already in the log.
    run("Upload to HRDLog.net...");
    NSWindow *hr = windowTitled(@"Upload to HRDLog.net");
    if (NEED(hr, "Upload to HRDLog.net opens")) {
        [findButton(hr.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(hr);
        log = uploadsLog();
        CHECK(count(log, "HRDLOG <CALL:") == records - 1 && count(H.doc, "<HRDLOG_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                  status(hr).find("Sent " + std::to_string(records - 1) + " of " + std::to_string(records - 1) + " to HRDLog.net") == 0,
              "HRDLog: %s", status(hr).c_str());
        [hr orderOut:nil];
    }
    run("Upload to HamQTH...");
    NSWindow *hq = windowTitled(@"Upload to HamQTH");
    if (NEED(hq, "Upload to HamQTH opens")) {
        [findButton(hq.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(hq);
        log = uploadsLog();
        CHECK(count(log, "HAMQTH POST {") == records - 1 && count(log, "HAMQTH POST {\"callsign\":\"KW9D\",\"qso\":{\"call\":\"K1AB\"") == 1 &&
                  log.find("\"original\"") == std::string::npos &&
                  count(H.doc, "<HAMQTH_QSO_UPLOAD_STATUS:1>Y") == records - 1,
              "HamQTH: %s", status(hq).c_str());
        [hq.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(hq.contentView) == 0, "HamQTH controls do not overlap");
        snapshot(hq, "upload-hamqth");
        // An edit makes both M; the next upload replaces their copies.
        size_t k2 = H.doc.find("<CALL:4>K1AB");
        size_t v = H.doc.find("<MY_STATE:2>", k2) + 12;
        H.doc.replace(v, 2, H.doc.substr(v, 2) == "KS" ? "MO" : "KS");
        notify(SCN_MODIFIED, 0, (intptr_t)v, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
        pump(1.0);
        std::string w2 = H.doc.substr(k2, H.doc.find("<EOR>", k2) - k2);
        CHECK(w2.find("<HRDLOG_QSO_UPLOAD_STATUS:1>M") != std::string::npos && w2.find("<HAMQTH_QSO_UPLOAD_STATUS:1>M") != std::string::npos,
              "an edit marks HRDLog and HamQTH M:\n%s", w2.c_str());
        [findButton(hq.contentView, @"Refresh") performClick:nil];
        [findButton(hq.contentView, @"Upload 1 QSO") performClick:nil];
        waitDone(hq);
        CHECK(count(uploadsLog(), "HAMQTH PUT {") == 1 && uploadsLog().find(",\"original\":{\"call\":\"K1AB\"") != std::string::npos &&
                  status(hq).find("Sent 1 of 1") == 0,
              "HamQTH replaces the changed QSO: %s", status(hq).c_str());
        [hq orderOut:nil];
        run("Upload to HRDLog.net...");
        if (NSWindow *hr2 = windowTitled(@"Upload to HRDLog.net")) {
            [findButton(hr2.contentView, @"Refresh") performClick:nil];
            [findButton(hr2.contentView, @"Upload 1 QSO") performClick:nil];
            waitDone(hr2);
            CHECK(count(uploadsLog(), "HRDLOG UPDATE <CALL:4>K1AB <QSO_DATE:8>") == 1, "HRDLog updates the changed QSO: %s", status(hr2).c_str());
            [hr2 orderOut:nil];
        }
    }

    // eQSL.info: one import, duplicates skipped (it counts them, so all are marked).
    run("Upload to eQSL.info...");
    if (NSWindow *ew = windowTitled(@"Upload to eQSL.info")) {
        [findButton(ew.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(ew);
        CHECK(count(uploadsLog(), "EQSLINFO IMPORT ") == 1 && count(H.doc, "<APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                  status(ew).find("eQSL.info imported ") == 0 && uploadsLog().find("APP_ADIFLINT_EQSLINFO") == std::string::npos,
              "eQSL.info: %s", status(ew).c_str());
        [ew.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(ew.contentView) == 0, "eQSL.info upload controls do not overlap");
        [ew orderOut:nil];
    }
    // Wavelog: its station locations offered (the active one chosen), then one QSO at a time; the duplicate counts as there.
    run("Upload to Wavelog...");
    if (NSWindow *ww = windowTitled(@"Upload to Wavelog")) {
        NSPopUpButton *station = (NSPopUpButton *)viewWithIdentifier(ww.contentView, @"wavelog.station");
        waitUntil([&] { return station.numberOfItems >= 2; });
        CHECK(station.numberOfItems == 2 && [station.titleOfSelectedItem isEqualToString:@"Home (TEST)"] && station.enabled,
              "Wavelog's station locations: %ld, %s", (long)station.numberOfItems, station.titleOfSelectedItem.UTF8String);
        [findButton(ww.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(ww);
        CHECK(count(uploadsLog(), "WAVELOG QSO station=1 <CALL:") == records - 1 &&
                  count(H.doc, "<APP_ADIFLINT_WAVELOG_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                  status(ww).find("Sent " + std::to_string(records - 1) + " of " + std::to_string(records - 1) + " to Wavelog") == 0 &&
                  uploadsLog().find("wl") == std::string::npos,
              "Wavelog: %s", status(ww).c_str());
        [ww.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(ww.contentView) == 0, "Wavelog upload controls do not overlap");
        snapshot(ww, "upload-wavelog");
        // Refresh is off while a run goes, and the run sends every QSO to the station location chosen at its start, whatever the
        // popup shows meanwhile (Refresh empties it while it asks Wavelog again).
        NSButton *alsoSent = nil;
        NSMutableArray *wboxes = [NSMutableArray array];
        collect(ww.contentView, NSButton.class, wboxes);
        for (NSButton *b in wboxes)
            if ([b.title isEqualToString:@"Also list QSOs already sent"]) alsoSent = b;
        [alsoSent performClick:nil];
        size_t toStation = count(uploadsLog(), "WAVELOG QSO station=1 <CALL:"), toNone = count(uploadsLog(), "WAVELOG QSO station= <CALL:");
        NSButton *sendAll = findButton(ww.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]);
        [sendAll sendAction:sendAll.action to:sendAll.target];
        bool refreshOff = !findButton(ww.contentView, @"Refresh").enabled;
        [station removeAllItems];
        [station addItemWithTitle:@"Asking Wavelog…"];
        waitDone(ww);
        CHECK(sendAll && refreshOff && count(uploadsLog(), "WAVELOG QSO station=1 <CALL:") == toStation + records - 1 &&
                  count(uploadsLog(), "WAVELOG QSO station= <CALL:") == toNone,
              "Wavelog: Refresh off while it sends (%s), and every QSO to the station chosen at the start: %s", refreshOff ? "so" : "on",
              status(ww).c_str());
        [alsoSent performClick:nil];
        [findButton(ww.contentView, @"Refresh") performClick:nil];
        waitUntil([&] { return station.numberOfItems >= 2; });
        [ww orderOut:nil];
    }
    // DxQSO: the QSOs as one ADIF file, each marked by the result DxQSO gives for it (inserted, or updated: it had it).
    {
        std::string kept = H.doc;
        run("Upload to DxQSO...");
        if (NSWindow *dw = windowTitled(@"Upload to DxQSO")) {
            [findButton(dw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
            waitDone(dw);
            std::string dl = uploadsLog();
            CHECK(count(dl, "DXQSO UPLOAD ") == 1 && count(H.doc, "<APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                      status(dw).find("DxQSO added " + std::to_string(records - 2) + " and updated 1 it already had.") == 0 &&
                      dl.find("APP_ADIFLINT_DXQSO") == std::string::npos,
                  "DxQSO: %s", status(dw).c_str());
            [dw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(dw.contentView) == 0, "DxQSO upload controls do not overlap");
            [dw orderOut:nil];
        }
        // QRZCQ (alpha): one file, queued; a second upload within the minute waits, as QRZCQ asks.
        H.doc = kept;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        run("Upload to QRZCQ...");
        if (NSWindow *qw = windowTitled(@"Upload to QRZCQ")) {
            [findButton(qw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
            waitDone(qw);
            std::string ql = uploadsLog();
            CHECK(count(ql, "QRZCQ LOGUPLOAD call=TEST ") == 1 && ql.find("\"key\"") == std::string::npos &&
                      count(H.doc, "<APP_ADIFLINT_QRZCQ_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                      status(qw).find("QRZCQ queued the " + std::to_string(records - 1) + " QSOs (DATA_QUEUED)") == 0 &&
                      labelContaining(qw.contentView, @"alpha"),
                  "QRZCQ: %s", status(qw).c_str());
            H.doc = kept;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(1.0);  // the window's own re-listing after the edit, done before Refresh
            [findButton(qw.contentView, @"Refresh") performClick:nil];
            [findButton(qw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
            pump(0.2);
            CHECK(count(uploadsLog(), "QRZCQ LOGUPLOAD") == 1 && status(qw).find("QRZCQ asks for no more than one upload a minute") == 0,
                  "QRZCQ: once a minute (%s)", status(qw).c_str());
            [qw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(qw.contentView) == 0, "QRZCQ upload controls do not overlap");
            snapshot(qw, "upload-qrzcq");
            [qw orderOut:nil];
        }
        H.doc = kept;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }
    // ClubsOTA: only the QSOs from parks activated, as one log per park (a two-fer in both).
    {
        std::string kept = H.doc;
        H.doc = "parks\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<CALL:4>K1AB <QSO_DATE:8>20261107 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:7>US-1234 <EOR>\n"
                "<CALL:4>K1AC <QSO_DATE:8>20261107 <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:15>US-1234,US-5678 <EOR>\n"
                "<CALL:4>K1AD <QSO_DATE:8>20261107 <TIME_ON:4>1202 <BAND:3>20m <MODE:2>CW <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.4);
        run("Upload to ClubsOTA...");
        if (NSWindow *cw = windowTitled(@"Upload to ClubsOTA")) {
            [findButton(cw.contentView, @"Refresh") performClick:nil];
            NSTableView *ct = findTable(cw.contentView);
            CHECK(ct && [ct.dataSource numberOfRowsInTableView:ct] == 2, "ClubsOTA lists the 2 park QSOs");
            [findButton(cw.contentView, @"Upload 2 QSOs") performClick:nil];
            waitUntil([&] { return status(cw).find("Sent 2 park logs") == 0; });
            std::string cl = uploadsLog();
            CHECK(count(cl, "CLUBSOTA LOG {\"adif\":") == 2 && cl.find("\"park_reference\":\"US-1234\"}") != std::string::npos &&
                      cl.find("\"park_reference\":\"US-5678\"}") != std::string::npos &&
                      count(H.doc, "<APP_ADIFLINT_CLUBSOTA_QSO_UPLOAD_STATUS:1>Y") == 2 &&
                      status(cw).find("Sent 2 park logs to ClubsOTA (2 QSOs taken).") == 0 &&
                      status(cw).find("2026-12-07") != std::string::npos,
                  "ClubsOTA: %s", status(cw).c_str());
            [cw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(cw.contentView) == 0, "ClubsOTA upload controls do not overlap");
            [cw orderOut:nil];
        }
        H.doc = kept;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }

    // LoTW through a stand-in TQSL that records its arguments.
    NSString *script = [tmp stringByAppendingPathComponent:@"tqsl"];
    NSString *argsFile = [tmp stringByAppendingPathComponent:@"tqsl-args.txt"];
    NSString *body = [NSString stringWithFormat:@"#!/bin/sh\nfor a in \"$@\"; do echo \"$a\"; done > '%@'\n"
                                                @"echo 'Signed and uploaded' >&2\nexit ${FAKE_TQSL_EXIT:-0}\n", argsFile];
    [body writeToFile:script atomically:YES encoding:NSUTF8StringEncoding error:nil];
    chmod(script.fileSystemRepresentation, 0755);
    setenv("ADIFLINT_TEST_OPEN_FILE", script.UTF8String, 1);
    run("Upload to LoTW (TQSL)...");
    NSWindow *lw = windowTitled(@"Upload to LoTW (TQSL)");
    if (NEED(lw, "Upload to LoTW (TQSL) opens")) {
        [findButton(lw.contentView, @"Choose…") performClick:nil];
        NSMutableArray *combos = [NSMutableArray array];
        collect(lw.contentView, NSComboBox.class, combos);
        ((NSComboBox *)combos.firstObject).stringValue = @"Home QTH";
        [lw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(lw.contentView) == 0, "LoTW controls do not overlap (%d)", overlaps(lw.contentView));
        snapshot(lw, "upload-lotw");
        [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(lw);
        NSString *args = [NSString stringWithContentsOfFile:argsFile encoding:NSUTF8StringEncoding error:nil];
        CHECK([args hasPrefix:@"-x\n-d\n-u\n-a\ncompliant\n-l\nHome QTH\n"] && [args containsString:@"adiflint-lotw-"],
              "TQSL arguments:\n%s", args.UTF8String);
        CHECK([args containsString:@"\n-p\ntest\n"], "the saved certificate password goes to TQSL with -p");
        CHECK(count(H.doc, "<LOTW_QSL_SENT:1>Y") == records - 1 && status(lw).find("TQSL: all QSOs were signed and uploaded") == 0,
              "LoTW: %s", status(lw).c_str());
        // Exit 9 (some ignored): nothing is marked, and TQSL's report is shown.
        setenv("FAKE_TQSL_EXIT", "9", 1);
        NSButton *again = nil;
        NSMutableArray *boxes = [NSMutableArray array];
        collect(lw.contentView, NSButton.class, boxes);
        for (NSButton *b in boxes)
            if ([b.title isEqualToString:@"Also list QSOs already sent"]) again = b;
        [again performClick:nil];
        std::string before = H.doc;
        [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitDone(lw);
        CHECK(H.doc == before && status(lw).find("some QSOs were uploaded") != std::string::npos &&
                  status(lw).find("Signed and uploaded") != std::string::npos,
              "exit 9 marks nothing: %s", status(lw).c_str());
        unsetenv("FAKE_TQSL_EXIT");
        // A TQSL that never finishes is stopped after the time limit.
        NSString *slow = [tmp stringByAppendingPathComponent:@"tqsl-slow"];
        [@"#!/bin/sh\nexec sleep 30\n" writeToFile:slow atomically:YES encoding:NSUTF8StringEncoding error:nil];
        chmod(slow.fileSystemRepresentation, 0755);
        setenv("ADIFLINT_TEST_OPEN_FILE", slow.UTF8String, 1);
        [findButton(lw.contentView, @"Choose…") performClick:nil];
        setenv("ADIFLINT_TEST_TQSL_SECONDS", "1", 1);
        [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        waitUntil([&] { return status(lw).find("did not finish") != std::string::npos; });
        CHECK(status(lw).find("did not finish within 1 seconds, so it was stopped") != std::string::npos,
              "TQSL time limit: %s", status(lw).c_str());
        unsetenv("ADIFLINT_TEST_TQSL_SECONDS");
        // Stop pressed while TQSL works: said as stopped, not as what the signal's number means as an exit code of TQSL's.
        [findButton(lw.contentView, @"Refresh") performClick:nil];
        [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        bool working = waitUntil([&] { return status(lw).find("TQSL is signing") != std::string::npos; });
        [findButton(lw.contentView, @"Stop") performClick:nil];
        waitUntil([&] { return status(lw).find("TQSL is signing") == std::string::npos; });
        CHECK(working && status(lw).find("Stopped. TQSL may have sent some QSOs") == 0 && status(lw).find("passphrase") == std::string::npos,
              "TQSL stopped: %s", status(lw).c_str());
        // The window closed while TQSL works: the run goes on to its end, and the window opened again shows its result, not a list
        // made again.
        NSString *quick = [tmp stringByAppendingPathComponent:@"tqsl-quick"];
        [@"#!/bin/sh\nsleep 1\necho 'Signed and uploaded' >&2\nexit 0\n" writeToFile:quick atomically:YES encoding:NSUTF8StringEncoding error:nil];
        chmod(quick.fileSystemRepresentation, 0755);
        setenv("ADIFLINT_TEST_OPEN_FILE", quick.UTF8String, 1);
        [findButton(lw.contentView, @"Choose…") performClick:nil];
        [findButton(lw.contentView, @"Refresh") performClick:nil];
        [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
        working = waitUntil([&] { return status(lw).find("TQSL is signing") != std::string::npos; });
        [lw performClose:nil];
        bool ended = waitUntil([&] { return status(lw).find("TQSL is signing") == std::string::npos; });
        run("Upload to LoTW (TQSL)...");
        CHECK(working && ended && lw.visible && status(lw).find("TQSL: all QSOs were signed and uploaded") == 0,
              "LoTW's window closed while TQSL works: the run ends, and the window opened again shows its result: %s", status(lw).c_str());

        // Pre-flight: QSOs whose station fields disagree with the Station Location, as TQSL compares them.
        [[NSFileManager defaultManager] createDirectoryAtPath:tqslDir withIntermediateDirectories:YES attributes:nil error:nil];
        [@"<StationDataFile>\n  <StationData name=\"Home QTH\">\n    <CALL>KW9D</CALL>\n    <DXCC>291</DXCC>\n"
         @"    <GRIDSQUARE>EN52wa</GRIDSQUARE>\n    <US_STATE>IL</US_STATE>\n  </StationData>\n"
         @"  <StationData name=\"Portable\">\n    <CALL>KW9D</CALL>\n    <DXCC>291</DXCC>\n    <GRIDSQUARE>EN61</GRIDSQUARE>\n"
         @"    <US_STATE>IL</US_STATE>\n  </StationData>\n</StationDataFile>\n"
            writeToFile:[tqslDir stringByAppendingPathComponent:@"station_data"]
             atomically:YES
               encoding:NSUTF8StringEncoding
                  error:nil];
        std::string savedDoc = H.doc;
        auto spec = [](const char *name, const std::string &v) {
            return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " ";
        };
        H.doc = "pre\n<ADIF_VER:5>3.1.7\n<EOH>\n" + spec("CALL", "K1AA") + spec("QSO_DATE", "20261009") + spec("TIME_ON", "1200") +
                spec("BAND", "20m") + spec("MODE", "CW") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_GRIDSQUARE", "EN52") +
                spec("MY_STATE", "IL") + "<EOR>\n" + spec("CALL", "K2BB") + spec("QSO_DATE", "20261009") + spec("TIME_ON", "1210") +
                spec("BAND", "20m") + spec("MODE", "CW") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_GRIDSQUARE", "EN61") +
                "<EOR>\n" + spec("CALL", "K3CC") + spec("QSO_DATE", "20261009") + spec("TIME_ON", "1220") + spec("BAND", "20m") +
                spec("MODE", "CW") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_STATE", "WI") + "<EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        NSMutableArray *combos2 = [NSMutableArray array];
        collect(lw.contentView, NSComboBox.class, combos2);
        NSComboBox *loc = combos2.firstObject;
        loc.stringValue = @"Home QTH";
        [loc sendAction:loc.action to:loc.target];
        CHECK([loc.objectValues containsObject:@"Portable"], "the Station Locations come from station_data");
        NSTableView *lt2 = findTable(lw.contentView);
        std::string rowsText;
        for (NSInteger row = 0; row < [lt2.dataSource numberOfRowsInTableView:lt2]; ++row)
            rowsText += std::string(cell(lt2, row, @"1").UTF8String) + ": " + cell(lt2, row, @"6").UTF8String + "\n";
        CHECK(rowsText == "K1AA: \nK2BB: can't send: TQSL would refuse it: MY_GRIDSQUARE EN61 (the location: EN52wa); it "
                          "matches Portable\nK3CC: can't send: TQSL would refuse it: MY_STATE WI (the location: IL)\n" &&
                  findButton(lw.contentView, @"Upload 1 QSO") != nil &&
                  status(lw).find("2 QSOs disagree with the Station Location Home QTH") != std::string::npos,
              "LoTW pre-flight:\n%s%s", rowsText.c_str(), status(lw).c_str());
        loc.stringValue = @"Nowhere";
        [loc sendAction:loc.action to:loc.target];
        CHECK(status(lw).find("TQSL has no Station Location named Nowhere (2 locations in") != std::string::npos,
              "an unknown location: %s", status(lw).c_str());
        // A certificate callsign (TQSL's -c): offered from certs/user and the locations' calls, checked in place
        // of the location's CALL, and passed to TQSL.
        [[NSFileManager defaultManager] createDirectoryAtPath:[tqslDir stringByAppendingPathComponent:@"certs"]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        [@"-----BEGIN CERTIFICATE-----\nMAMCAQEwEgYJKwYBBAHgPAEBEwVXOUNMQg==\n-----END CERTIFICATE-----\n"
            writeToFile:[tqslDir stringByAppendingPathComponent:@"certs/user"]
             atomically:YES
               encoding:NSUTF8StringEncoding
                  error:nil];
        NSComboBox *cert = (NSComboBox *)viewWithIdentifier(lw.contentView, @"lotw.certificate");
        loc.stringValue = @"Home QTH";
        cert.stringValue = @"w9clb";
        [cert sendAction:cert.action to:cert.target];
        CHECK(([cert.objectValues isEqualToArray:@[ @"KW9D", @"W9CLB" ]]), "the certificates offered: %s",
              [cert.objectValues componentsJoinedByString:@" "].UTF8String);
        std::string certRows;
        NSTableView *lt3 = findTable(lw.contentView);
        for (NSInteger row = 0; row < [lt3.dataSource numberOfRowsInTableView:lt3]; ++row)
            certRows += std::string(cell(lt3, row, @"6").UTF8String) + "\n";
        CHECK(certRows.find("can't send: TQSL would refuse it: STATION_CALLSIGN KW9D (the certificate: W9CLB)") == 0 &&
                  status(lw).find("3 QSOs disagree with the certificate W9CLB or the Station Location Home QTH") != std::string::npos &&
                  status(lw).find("TQSL has no certificate") == std::string::npos,
              "checked against the certificate:\n%s%s", certRows.c_str(), status(lw).c_str());
        cert.stringValue = @"N0CALL";
        [cert sendAction:cert.action to:cert.target];
        CHECK(status(lw).find("TQSL has no certificate for N0CALL (1 certificate in") != std::string::npos,
              "an unknown certificate: %s", status(lw).c_str());
        cert.stringValue = @"KW9D";
        [cert sendAction:cert.action to:cert.target];
        setenv("ADIFLINT_TEST_OPEN_FILE", script.UTF8String, 1);
        [findButton(lw.contentView, @"Choose…") performClick:nil];
        [findButton(lw.contentView, @"Upload 1 QSO") performClick:nil];
        waitDone(lw);
        NSString *certArgs = [NSString stringWithContentsOfFile:argsFile encoding:NSUTF8StringEncoding error:nil];
        CHECK([certArgs hasPrefix:@"-x\n-d\n-u\n-a\ncompliant\n-l\nHome QTH\n-c\nKW9D\n"], "TQSL signs with -c:\n%s",
              certArgs.UTF8String);
        [lw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(lw.contentView) == 0, "LoTW controls with a certificate do not overlap (%d)", overlaps(lw.contentView));
        cert.stringValue = @"";
        H.doc = savedDoc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        [lw orderOut:nil];
    }
    unsetenv("ADIFLINT_TEST_OPEN_FILE");

    // Uploads & Confirmations sums the log up per service.
    runItem("Uploads & Confirmations...");
    NSWindow *sync = windowTitled(@"Uploads & Confirmations");
    NSTableView *syncTable = sync ? findTable(sync.contentView) : nil;
    CHECK(syncTable && [syncTable.dataSource numberOfRowsInTableView:syncTable] == 12 && [cell(syncTable, 3, @"0") isEqualToString:@"eQSL"] &&
              [cell(syncTable, 3, @"4") isEqualToString:@(std::to_string(records - 1).c_str())] && [cell(syncTable, 2, @"6") isEqualToString:@"—"] &&
              [cell(syncTable, 1, @"8") isEqualToString:@"never"],
          "Uploads & Confirmations: eQSL uploaded %s, Club Log confirmations %s, LoTW last download %s", cell(syncTable, 3, @"4").UTF8String,
          cell(syncTable, 2, @"6").UTF8String, cell(syncTable, 1, @"8").UTF8String);
    [syncTable selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
    CHECK(findButton(sync.contentView, @"Upload…").enabled && !findButton(sync.contentView, @"Download…").enabled,
          "Club Log: Upload, but no confirmations to download");
    if (sync) {
        [sync.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(sync.contentView) == 0, "Uploads & Confirmations does not overlap");
        snapshot(sync, "qsl-sync");
    }
    [sync orderOut:nil];
    // A Keychain that refuses (no account found): every service's Account says none, LoTW's too, whose account line is empty.
    setenv("ADIFLINT_TEST_KEYCHAIN_REFUSES", "1", 1);
    runItem("Uploads & Confirmations...");
    std::string accounts;
    bool none = syncTable && [syncTable.dataSource numberOfRowsInTableView:syncTable] == 12;
    for (NSInteger row = 0; syncTable && row < [syncTable.dataSource numberOfRowsInTableView:syncTable]; ++row) {
        accounts += std::string(cell(syncTable, row, @"0").UTF8String) + " " + cell(syncTable, row, @"1").UTF8String + "; ";
        none = none && [cell(syncTable, row, @"1") isEqualToString:@"none"];
    }
    unsetenv("ADIFLINT_TEST_KEYCHAIN_REFUSES");
    runItem("Uploads & Confirmations...");
    [sync orderOut:nil];
    CHECK(none, "Uploads & Confirmations with no account found: each service's Account says none: %s", accounts.c_str());

    // Awards: each site's badges, drawn (no site serves images): ClubsOTA's definitions and the ones earned,
    // eQSL.info's catalogue, progress and certificates, LoTW's DXCC credits, POTA's profile and QRZ.com's awards
    // counted from the log; filtered by site and by earned.
    auto setStationCall = [&](NSString *call) {  // Your Station's callsign, saved (POTA's profile and QRZ.com's page use it)
        runItem("Settings...");
        NSWindow *sw = settingsWindow();
        openSettingsGroup(sw, @"settings.station");
        NSTextField *field = sw ? (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.call") : nil;
        field.stringValue = call;
        [field sendAction:field.action to:field.target];  // kept as typed, as leaving the field does
        closeSettings();
    };
    setStationCall(@"KW9D");
    runItem("Awards...");
    NSWindow *aw = windowTitled(@"Awards");
    NSView *awardsView = aw ? viewWithIdentifier(aw.contentView, @"awards.view") : nil;
    waitUntil([&] {
        return [awardsView.accessibilityLabel containsString:@"ClubsOTA: 2 of 5 awards earned"] &&
               [awardsView.accessibilityLabel containsString:@"eQSL.info: 1 of 3 awards earned"] &&
               [awardsView.accessibilityLabel containsString:@"LoTW: 0 of 18 awards earned"] &&
               [awardsView.accessibilityLabel containsString:@"POTA: 3 of 5 awards earned"];
    });
    NSString *spokenAwards = awardsView.accessibilityLabel ?: @"";
    CHECK(awardsView && [spokenAwards containsString:@"ClubsOTA: 2 of 5 awards earned"] &&
              [spokenAwards containsString:@"not affiliated with Parks on the Air"] &&
              [spokenAwards containsString:@"eQSL.info: 1 of 3 awards earned"] && NSHeight(awardsView.frame) > 300,
          "Awards: %s (%.0f points tall)", spokenAwards.UTF8String, NSHeight(awardsView.frame));
    CHECK([spokenAwards containsString:@"LoTW: 0 of 18 awards earned"] &&
              [spokenAwards containsString:@"DXCC record W1AW, 4 credits, updated 2026-10-15"],
          "LoTW's DXCC credits (qslcards.php): %s", spokenAwards.UTF8String);
    CHECK([spokenAwards containsString:@"POTA: 3 of 5 awards earned"] && [spokenAwards containsString:@"W1AW: 12 parks activated, 36 parks hunted"] &&
              [spokenAwards containsString:@"POTA documents no interface for programs"],
          "POTA's profile, said to be undocumented: %s", spokenAwards.UTF8String);
    CHECK([spokenAwards containsString:@"QRZ.com: QRZ.com's own awards"] &&
              [spokenAwards containsString:@"are confirmed on QRZ.com (APP_QRZLOG_STATUS C)"],
          "QRZ.com: nothing confirmed there in this log, said so: %s", spokenAwards.UTF8String);
    CHECK(awardsView.accessibilityChildren.count == 31, "8 badges of ClubsOTA's and eQSL.info's, 18 of LoTW's, 5 of POTA's: %lu",
          (unsigned long)awardsView.accessibilityChildren.count);
    {  // The badges' tooltips: the view owns them and gives each one's text (a string given as owner can be released before the tip
       // shows, which crashes)
        NSString *tip = [awardsView conformsToProtocol:@protocol(NSViewToolTipOwner)]
                            ? [(id<NSViewToolTipOwner>)awardsView view:awardsView stringForToolTip:0 point:NSZeroPoint userData:(void *)0]
                            : nil;
        CHECK([tip containsString:@"What it takes"], "an award's tooltip, from the view itself: %s", tip.UTF8String);
    }
    NSString *badges = [[awardsView.accessibilityChildren valueForKey:@"accessibilityLabel"] componentsJoinedByString:@" | "];
    CHECK([badges containsString:@"Activator Bronze. Activator · 10 unique parks. Earned 2026-10-01"] &&
              [badges containsString:@"Worked All States. Zones & states · 50. Earned 2026-10-30 · certificate EQI-2026-000123"] &&
              [badges containsString:@"DXCC 100. DXCC & geography · 100. 42 of 100 · 42%"] &&
              [badges containsString:@"Activator Silver. Activator · 25 unique parks. Not yet"],
          "each badge says what it takes and where you stand: %s", badges.UTF8String);
    CHECK([badges containsString:@"DXCC Mixed. DXCC · 100 entities. 4 of 100"] &&
              [badges containsString:@"DXCC 20 m. Band · 100 entities. 2 of 100"] &&
              [badges containsString:@"DXCC Challenge. Challenge · 1000 band-entities. 4 of 1,000"] &&
              [badges containsString:@"Hunter Gold. Earned 2026-09-20"] &&
              [badges containsString:@"Activator Silver. Next · 20 parks activated. 12 of 20"] &&
              [badges containsString:@"Hunter Platinum. Next · 40 parks hunted. 36 of 40"],
          "LoTW's and POTA's badges: %s", badges.UTF8String);
    NSPopUpButton *awardsShow = (NSPopUpButton *)viewWithIdentifier(aw.contentView, @"awards.show"),
                  *awardsSite = (NSPopUpButton *)viewWithIdentifier(aw.contentView, @"awards.site");
    [awardsShow selectItemWithTitle:@"Earned"];
    [awardsShow sendAction:awardsShow.action to:awardsShow.target];
    size_t earnedShown = awardsView.accessibilityChildren.count;
    [awardsSite selectItemWithTitle:@"ClubsOTA"];
    [awardsSite sendAction:awardsSite.action to:awardsSite.target];
    CHECK(earnedShown == 6 && awardsView.accessibilityChildren.count == 2 && findButton(aw.contentView, @"Open Awards Page").enabled &&
              ![awardsView.accessibilityLabel containsString:@"eQSL.info"],
          "Awards filtered: %zu earned, %lu of ClubsOTA's", earnedShown, (unsigned long)awardsView.accessibilityChildren.count);
    if (aw) {
        [awardsShow selectItemAtIndex:0];
        [awardsShow sendAction:awardsShow.action to:awardsShow.target];
        [aw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(aw.contentView) == 0, "Awards does not overlap");
        snapshot(aw, "awards");
        [awardsSite selectItemAtIndex:0];
        [awardsSite sendAction:awardsSite.action to:awardsSite.target];
        CHECK(!findButton(aw.contentView, @"Open Awards Page").enabled, "all sites: no one awards page to open");
        // QRZ.com's count follows the log: QSOs QRZ.com confirmed (APP_QRZLOG_STATUS C) count, others don't; DC is Maryland.
        auto qspec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
        std::string keptDoc = H.doc;
        H.doc = "<ADIF_VER:5>3.1.7\n<EOH>\n" + qspec("CALL", "DL1ABC") + qspec("APP_QRZLOG_STATUS", "C") + qspec("GRIDSQUARE", "JO62") +
                "<EOR>\n" + qspec("CALL", "K1AB") + qspec("APP_QRZLOG_STATUS", "C") + qspec("STATE", "DC") + qspec("GRIDSQUARE", "FM18") +
                "<EOR>\n" + qspec("CALL", "N1EF") + qspec("APP_QRZLOG_STATUS", "N") + qspec("STATE", "CA") + "<EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        [awardsSite selectItemWithTitle:@"QRZ.com"];
        [awardsSite sendAction:awardsSite.action to:awardsSite.target];
        waitUntil([&] { return [awardsView.accessibilityLabel containsString:@"Counted from the 2 QSOs"]; });
        NSString *qrzSpoken = awardsView.accessibilityLabel ?: @"";
        NSString *qrzBadges = [[awardsView.accessibilityChildren valueForKey:@"accessibilityLabel"] componentsJoinedByString:@" | "];
        CHECK([qrzSpoken containsString:@"QRZ.com: 0 of 4 awards earned"] && [qrzSpoken containsString:@"Counted from the 2 QSOs"] &&
                  [qrzSpoken containsString:@"QRZ.com has no interface for programs to read your awards"] &&
                  [qrzBadges containsString:@"World Continents Award. 6 continents. 2 of 6"] &&
                  [qrzBadges containsString:@"United States Award. 50 states. 1 of 50"] &&
                  [qrzBadges containsString:@"Grid Squared Award. 100 grid squares. 2 of 100"] &&
                  [qrzBadges containsString:@"DX World Award. 100 DXCC entities. 2 of 100"],
              "QRZ.com, counted from the log: %s | %s", qrzSpoken.UTF8String, qrzBadges.UTF8String);
        NSString *qrzPage = findButton(aw.contentView, @"Open Awards Page").toolTip;
        CHECK([qrzPage isEqualToString:@"https://www.qrz.com/db/KW9D"], "QRZ.com's page is your callsign's: %s", qrzPage.UTF8String);
        H.doc = keptDoc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        [awardsSite selectItemAtIndex:0];
        [awardsSite sendAction:awardsSite.action to:awardsSite.target];
        [aw orderOut:nil];
    }
    setStationCall(@"");  // later tests log into logs that name their own station
    [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
}

#pragma mark - Marks for replies that come later

// QRZ.com Logbook's replies come after the log may have changed: each QSO sent is marked in its record, found in the log as it is
// then; one that went is marked nowhere and named; another log active then gets nothing (the text byte for byte), and every QSO
// sent is named.
void marks() {
    const std::string was = H.doc, wasPath = H.path;
    const intptr_t wasBuffer = H.bufferId;
    NSString *logPath = [@(argv[2]) stringByAppendingPathComponent:@"uploads.log"];
    auto rec = [](const char *call, const char *time) {
        return "<CALL:" + std::to_string(std::strlen(call)) + ">" + call + " <QSO_DATE:8>20261006 <TIME_ON:4>" + time +
               " <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>\n";
    };
    const std::string head = "marks\n<ADIF_VER:5>3.1.7\n<EOH>\n", base = head + rec("K1AA", "2200") + rec("K1AB", "2205");
    const size_t top = head.size();
    auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };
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
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and replies with it
    auto marked = [&](const char *call) { return lineOf(H.doc, call).find("<QRZCOM_QSO_UPLOAD_STATUS:1>Y") != std::string::npos; };
    H.path = "/tmp/marks.adi";
    shown(base);
    run("Upload to QRZ.com Logbook...");
    NSWindow *qz = windowTitled(@"Upload to QRZ.com Logbook");
    if (!qz) return;
    auto start = [&]() {  // the list made again, then Upload: the replies come on later turns
        [findButton(qz.contentView, @"Refresh") performClick:nil];
        NSButton *send = findButton(qz.contentView, @"Upload 2 QSOs");
        press(send);
        return send != nil && status(qz).find("Sending") != std::string::npos;
    };
    auto done = [&]() { return waitUntil([&] { return status(qz).find("Sending") == std::string::npos; }); };
    const std::string notMarked = "Not written: 1 QSO changed, or wasn't in the active log, when the reply came, so it isn't marked as sent: "
                                  "K1AB 2026-10-06 22:05. Find it, then mark it by hand or send it again.";
    const std::string bothNotMarked = "Not written: 2 QSOs changed, or weren't in the active log, when the reply came, so they aren't "
                                      "marked as sent: K1AA 2026-10-06 22:00, K1AB 2026-10-06 22:05. Find them, then mark them by hand or "
                                      "send them again.";

    // A record arriving above them before the replies: both marked, each in its own record; the new one left alone.
    bool sent = start();
    H.doc.insert(top, rec("W9ZZ", "2100"));
    notify(SCN_MODIFIED, 0, (intptr_t)top, SC_MOD_INSERTTEXT);
    std::string w9zz = lineOf(H.doc, "W9ZZ");
    bool finished = done();
    CHECK(sent && finished && marked("K1AA") && marked("K1AB") && lineOf(H.doc, "W9ZZ") == w9zz &&
              status(qz).find("Not written") == std::string::npos,
          "Uploads, a record arriving above while the replies come: each QSO sent marked in its own record, the new one left alone:\n%s",
          H.doc.c_str());

    // One sent deleted before the replies: the other marked; it, marked nowhere and named.
    shown(base);
    sent = start();
    if (size_t k1ab = H.doc.find(lineOf(base, "K1AB")); k1ab != std::string::npos) H.doc.erase(k1ab, lineOf(base, "K1AB").size());
    notify(SCN_MODIFIED, 0, (intptr_t)top, SC_MOD_DELETETEXT);
    finished = done();
    CHECK(sent && finished && marked("K1AA") && lineOf(H.doc, "K1AB").empty() && std::count(H.doc.begin(), H.doc.end(), '\n') == 4 &&
              status(qz).find(notMarked) != std::string::npos,
          "Uploads, a QSO sent deleted before the replies: the other marked, it named: %s", status(qz).c_str());

    // One sent corrected before the replies (K1AB's station callsign, the key unchanged): the other marked; it, found by its key but
    // not what QRZ took, left unmarked and named, so the next upload sends it again.
    shown(base);
    sent = start();
    size_t station = H.doc.find("<STATION_CALLSIGN:4>KW9D", H.doc.find("K1AB"));
    if (station != std::string::npos) H.doc.replace(station + 20, 4, "KW9E");
    notify(SCN_MODIFIED, 0, (intptr_t)station, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
    finished = done();
    CHECK(sent && finished && marked("K1AA") && !marked("K1AB") && lineOf(H.doc, "K1AB").find("KW9E") != std::string::npos &&
              status(qz).find(notMarked) != std::string::npos,
          "Uploads, a QSO sent corrected before the replies: the other marked, it left unmarked (%s) and named: %s",
          lineOf(H.doc, "K1AB").c_str(), status(qz).c_str());

    // Another log active when the replies come (here a copy of the same QSOs): nothing written into it, every QSO sent named.
    shown(base);
    sent = start();
    const std::string copy = "copy\n<ADIF_VER:5>3.1.7\n<EOH>\n" + rec("K1AA", "2200") + rec("K1AB", "2205");
    H.bufferId = wasBuffer + 7;
    H.path = "/tmp/marks-copy.adi";
    H.doc = copy;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    finished = done();
    CHECK(sent && finished && H.doc == copy && status(qz).find(bothNotMarked) != std::string::npos,
          "Uploads, another log active when the replies come: nothing written into it (%s), every QSO sent named: %s",
          H.doc == copy ? "so" : "written", status(qz).c_str());

    // A QSO unticked, the window put away, the log edited meanwhile (the follow pass passes a hidden window by), then Upload: refused,
    // as the list is older than the log, with the QSO still unticked, so that a second press doesn't send it.
    H.bufferId = wasBuffer;
    H.path = "/tmp/marks.adi";
    H.doc = base;
    notify(NPPN_BUFFERACTIVATED);
    shown(base);
    [findButton(qz.contentView, @"Refresh") performClick:nil];
    NSTableView *list = findTable(qz.contentView);
    NSButton *k1aa = nil;
    for (NSInteger row = 0; list && row < [list.dataSource numberOfRowsInTableView:list]; ++row)
        for (NSInteger col = 1; col < list.numberOfColumns; ++col)
            if ([[[list viewAtColumn:col row:row makeIfNecessary:YES] valueForKey:@"stringValue"] isEqual:@"K1AA"])
                k1aa = [list viewAtColumn:0 row:row makeIfNecessary:YES];
    if ([k1aa isKindOfClass:NSButton.class]) [k1aa performClick:nil];
    bool unticked = findButton(qz.contentView, @"Upload 1 QSO") != nil;
    [qz orderOut:nil];
    int checked = gDocChecks;
    station = H.doc.find("<STATION_CALLSIGN:4>KW9D", H.doc.find("K1AB"));
    if (station != std::string::npos) H.doc.replace(station + 20, 4, "KW9E");
    notify(SCN_MODIFIED, 0, (intptr_t)station, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
    documentFollowed(checked);
    [qz orderFront:nil];
    const std::string afterEdit = H.doc;
    press(findButton(qz.contentView, @"Upload 1 QSO"));
    CHECK(unticked && H.doc == afterEdit && status(qz).find("The log changed; check the list, then Upload again.") != std::string::npos &&
              findButton(qz.contentView, @"Upload 1 QSO") != nil,
          "Uploads, Upload refused after the log changed behind a hidden window: the unticked QSO stays unticked (%s), nothing sent: %s",
          findButton(qz.contentView, @"Upload 1 QSO") ? "so" : "ticked again", status(qz).c_str());

    // Another member of the family chosen in the popup, its window titled in another language (made before a change of language):
    // found all the same, it takes this window's place.
    run("Upload to Club Log...");
    NSWindow *cl = windowIdentified(@"upload.clublog.window");
    NSString *clTitle = cl.title;
    cl.title = @"Zu Club Log hochladen";
    [cl orderOut:nil];
    [qz makeKeyAndOrderFront:nil];
    NSPopUpButton *family = (NSPopUpButton *)viewWithIdentifier(qz.contentView, @"family.popup");
    [family selectItemWithTitle:@"Club Log"];
    [family sendAction:family.action to:family.target];
    CHECK(cl && cl.visible && !qz.visible, "Uploads, Club Log chosen in the family popup, its window titled in German: it shows (%s), in "
          "QRZ's place (QRZ's hidden: %s)", cl.visible ? "so" : "not", qz.visible ? "no" : "yes");
    if (clTitle) cl.title = clTitle;
    [cl orderOut:nil];

    // The window closed while the replies come: the run goes on to its end, every QSO sent and marked, and the window opened again
    // shows its result, not a list made again. Opened again, it is no run stopped: the next Upload sends all it lists.
    shown(base);
    run("Upload to QRZ.com Logbook...");
    sent = start();
    [qz performClose:nil];
    finished = done();
    run("Upload to QRZ.com Logbook...");
    CHECK(sent && finished && qz.visible && marked("K1AA") && marked("K1AB") && status(qz).find("Sent 2 of 2") == 0,
          "Uploads, the window closed while the replies come: the run ends, both marked, and the window opened again says so: %s",
          status(qz).c_str());
    shown(base);
    sent = start();
    [qz performClose:nil];
    run("Upload to QRZ.com Logbook...");
    finished = done();
    CHECK(sent && finished && marked("K1AA") && marked("K1AB") && status(qz).find("Sent 2 of 2") == 0,
          "Uploads, the window closed and opened again during a run: the run isn't stopped: %s", status(qz).c_str());
    // The log read-only when the replies come: nothing marked, and said as read-only, not as a change.
    shown(base);
    sent = start();
    H.readOnly = true;
    finished = done();
    H.readOnly = false;
    CHECK(sent && finished && !marked("K1AA") && !marked("K1AB") && status(qz).find("the log is read-only") != std::string::npos &&
              status(qz).find("changed, or") == std::string::npos,
          "Uploads, the log read-only when the replies come: nothing marked, and said so: %s", status(qz).c_str());
    [qz orderOut:nil];
    H.bufferId = wasBuffer;
    H.path = wasPath;
    H.doc = was;
    notify(NPPN_BUFFERACTIVATED);
    shown(was);
    [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
}

#pragma mark - The account an upload goes as

// An upload goes as the account its window and the overview name: the first of the service's accounts that is on, never one switched
// off. Club Log, eQSL, HRDLog.net, World Radio League and HamQTH, each with its first account off: with no other, nothing goes; with a
// second on (TEST2, whose credential the stand-in Keychain holds), each sends as the second, and nothing as the first. The accounts
// file is written as a hand-edited one would be, then put back; the log is one of its own, put back after.
void accountUsed() {
    const std::string was = H.doc, wasPath = H.path;
    NSString *logPath = [@(argv[2]) stringByAppendingPathComponent:@"uploads.log"];
    NSString *accountsPath = [tmp stringByAppendingPathComponent:@"ADIFLint-integrations.json"];
    NSData *accountsWere = [NSData dataWithContentsOfFile:accountsPath];
    if (!NEED(accountsWere != nil, "Uploads, the account used: the accounts file is there to change")) return;
    auto logText = [&] {
        return std::string(([NSString stringWithContentsOfFile:logPath encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
    };
    auto count = [](const std::string &hay, const std::string &needle) {
        size_t n = 0;
        for (size_t p = hay.find(needle); p != std::string::npos; p = hay.find(needle, p + 1)) ++n;
        return n;
    };
    auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };
    auto shown = [&](const std::string &doc) {
        int checked = gDocChecks;
        H.doc = doc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    struct Service {
        NSString *integration;
        const char *command, *title;
        std::string first, second;  // its line in uploads.log as the first account sends it, and as TEST2 does
        NSString *named;            // what its window's account line says of TEST2's ("" when it names no account)
    };
    const Service services[] = {
        {@"clublog", "Upload to Club Log...", "Upload to Club Log", "CLUBLOG {", "CLUBLOG as TEST2 {", @""},
        {@"eqsl", "Upload to eQSL...", "Upload to eQSL", "EQSL ADIF", "EQSL as TEST2 ADIF", @"TEST2 (saved in your Keychain)"},
        {@"hrdlog", "Upload to HRDLog.net...", "Upload to HRDLog.net", "HRDLOG <", "HRDLOG as TEST2 <",
         @"TEST2 (upload code saved in your Keychain)"},
        {@"wrl", "Upload to World Radio League...", "Upload to World Radio League", "WRL START", "WRL as TEST2 START", @""},
        {@"hamqth", "Upload to HamQTH...", "Upload to HamQTH", "HAMQTH POST", "HAMQTH as TEST2 POST", @"TEST2 (saved in your Keychain)"},
    };
    // The accounts file with each service's first account off, and with a second on when asked.
    auto writeAccounts = [&](bool second) {
        NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:accountsWere options:NSJSONReadingMutableContainers error:nil];
        NSMutableArray *list = [json isKindOfClass:NSDictionary.class] ? json[@"accounts"] : nil;
        for (NSMutableDictionary *a in list)
            for (const Service &s : services)
                if ([a[@"integration"] isEqualToString:s.integration] && !a[@"label"]) a[@"enabled"] = @NO;
        if (second)
            for (const Service &s : services) [list addObject:@{@"integration" : s.integration, @"label" : @"TEST2", @"enabled" : @YES}];
        NSData *d = json ? [NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingPrettyPrinted error:nil] : nil;
        return d && [d writeToFile:accountsPath atomically:YES];
    };
    // Each service's upload of the one QSO: what it wrote to uploads.log, and what its window named.
    auto upload = [&](const Service &s, std::string *named) {
        size_t from = logText().size();
        run(s.command);
        NSWindow *w = windowTitled(@(s.title));
        if (!w) return std::string("(no window)");
        if (named) *named = str(labelContaining(w.contentView, @"TEST2"));
        [findButton(w.contentView, @"Upload 1 QSO") performClick:nil];
        // Sending, or World Radio League's steps ("…"), until the run is over.
        waitUntil([&] {
            std::string st = status(w);
            return !st.empty() && st.find("Sending") == std::string::npos && st.rfind("…") != st.size() - 3;
        });
        [w orderOut:nil];
        std::string text = logText();
        return text.size() > from ? text.substr(from) : std::string();
    };
    auto firstLine = [](const std::string &text) { return text.substr(0, text.find('\n')); };
    // A log of one QSO no service has: each part has its own, so what one sent can't leave the next nothing to send.
    auto oneQso = [&](const char *call) {
        shown(std::string("accounts\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>") + call +
              " <QSO_DATE:8>20261006 <TIME_ON:4>2330 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>\n");
    };
    H.path = "/tmp/accounts.adi";
    oneQso("W2XX");

    // The first account off, and no other: nothing goes.
    std::string sentAnyway;
    if (NEED(writeAccounts(false), "Uploads, the account used: the accounts file written with the first accounts off"))
        for (const Service &s : services)
            if (std::string sent = upload(s, nullptr); !sent.empty()) sentAnyway += "\n  " + firstLine(sent);
    CHECK(sentAnyway.empty(), "Uploads, each service's only account switched off: nothing sent (sent:%s)",
          sentAnyway.empty() ? " none" : sentAnyway.c_str());

    // A second account on: each sends as it, as its window says, and nothing as the first.
    oneQso("W3XX");
    std::string wrong;
    if (NEED(writeAccounts(true), "Uploads, the account used: the accounts file written with a second account on"))
        for (const Service &s : services) {
            std::string named, sent = upload(s, &named);
            bool asSecond = count(sent, s.second) >= 1 && count(sent, s.first) == 0 && named == str(s.named);
            if (!asSecond)
                wrong += "\n  " + str(s.integration) + " (its window: \"" + named + "\"): " + (sent.empty() ? "nothing sent" : firstLine(sent));
        }
    CHECK(wrong.empty(), "Uploads, the first account off and a second on: each upload goes as the second, which its window names, and "
                         "none as the first (wrong:%s)", wrong.empty() ? " none" : wrong.c_str());

    [accountsWere writeToFile:accountsPath atomically:YES];
    H.path = wasPath;
    shown(was);
}

}  // namespace uploads
