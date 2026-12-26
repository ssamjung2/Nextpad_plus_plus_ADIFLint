// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Sync Activity's checks: the QSOs other programs announce (WSJT-X and JS8Call, ADIF over UDP, N1MM, HRD Logbook's commands over
// TCP, MacLoggerDX; a watched file) taken into the chosen log, queued while it is in another tab; Settings' Applications and their
// cards; MacLoggerDX's radio, which New QSO follows; and Sync's Logs pipelines, which send to two online logbooks.
//
// Needs:    New QSO made (New QSO's logging), for New QSO following the radio.
// Never:    the network: the programs' messages go to loopback ports away from the real ones (ADIFLINT_TEST_PORTS), and the
//           uploads to the lookup fixtures' stand-ins (ADIFLINT_FAKE_LOOKUP_DIR).

#import "Harness.h"
#import "Parts.h"

namespace syncactivity {

#pragma mark - QSOs other programs announce

void capture() {
    NSString *work = [tmp stringByAppendingPathComponent:@"monitor"];
    [[NSFileManager defaultManager] createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
    const int base = 47000 + (int)(getpid() % 500) * 5;  // WSJT-X, ADIF, N1MM, TCP, MacLoggerDX: away from the real ports
    setenv("ADIFLINT_TEST_PORTS", std::to_string(base).c_str(), 1);
    const std::string logPath = std::string(work.UTF8String) + "/station.adi";
    const std::string otherPath = std::string(work.UTF8String) + "/other.adi";
    const std::string otherDoc = "other\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    auto count = [](const std::string &hay, const std::string &needle) {
        size_t n = 0;
        for (size_t at = hay.find(needle); at != std::string::npos; at = hay.find(needle, at + 1)) ++n;
        return n;
    };
    auto activate = [&](const std::string &path, const std::string &doc, std::vector<std::string> others) {
        H.doc = doc;
        H.path = path;
        H.openFiles = std::move(others);
        notify(NPPN_BUFFERACTIVATED);
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    };
    activate(logPath, "station\n<ADIF_VER:5>3.1.7\n<EOH>\n", {});
    __block int shownPosts = 0;  // the console's panel buttons, and what else shows the panels' state, follow this notice
    id shownWatch = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFPanelShownNotification" object:nil queue:nil
                                                                usingBlock:^(NSNotification *) { ++shownPosts; }];
    run("Sync Activity...");
    pump(0.1);
    [NSNotificationCenter.defaultCenter removeObserver:shownWatch];
    CHECK(shownPosts > 0, "Sync Activity's command says the panel shows, as every panel's open does (%d notices)", shownPosts);
    NSWindow *mw = windowTitled(@"Sync Activity");
    NSTableView *mt = mw ? findTable(mw.contentView) : nil;
    CHECK(mw.visible && mt && ![mw isKindOfClass:NSPanel.class], "Sync Activity opens: a normal window, as the operating panels are");
    {  // An operating panel: the Panels menu has it, and says Hide while it shows.
        NSMenuItem *activityItem = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *menu) {
            for (NSMenuItem *mi in menu.itemArray) {
                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.activity"]) activityItem = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        if (activityItem) [activityItem.menu.delegate menuNeedsUpdate:activityItem.menu];
        CHECK([activityItem.title isEqualToString:@"Hide Sync Activity"], "the Panels menu has Sync Activity (%s)", activityItem.title.UTF8String);
    }
    // What it listens to is Settings → Applications: nothing at first; each program added from Add Application's list.
    NSString *listensTo = ((NSTextField *)viewWithIdentifier(mw.contentView, @"activity.applications")).stringValue ?: @"";
    CHECK([listensTo hasPrefix:@"nothing yet"], "Sync Activity names no application yet: %s", listensTo.UTF8String);
    [(NSButton *)viewWithIdentifier(mw.contentView, @"activity.applications.open") performClick:nil];
    pump(0.2);
    NSWindow *aset = settingsWindow();
    NSView *appsPage = aset ? viewWithIdentifier(aset.contentView, @"settings.page.applications") : nil;
    CHECK(appsPage && !appsPage.hidden && viewWithIdentifier(appsPage, @"settings.applications.none") != nil,
          "Applications... opens Settings at Applications, none added yet");
    auto addApp = [&](NSString *appId) {
        [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.applications.add") performClick:nil];
        pump(0.2);
        NSWindow *sheet = aset.attachedSheet;
        NSButton *choice = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, [@"apps.add." stringByAppendingString:appId]) : nil;
        [choice performClick:nil];
        pump(0.2);
        return choice != nil && !aset.attachedSheet;
    };
    bool addedAll = true;
    for (NSString *appId in @[ @"wsjtx", @"adif-udp", @"n1mm", @"logger-tcp", @"maclogger" ]) addedAll &= addApp(appId);
    auto appState = [&](NSString *id_) {
        return std::string(((NSTextField *)viewWithIdentifier(aset.contentView,
            [@"settings.apps.state.app." stringByAppendingString:id_])).stringValue.UTF8String ?: "");
    };
    CHECK(addedAll && viewWithIdentifier(aset.contentView, @"settings.apps.card.app.a5") && appState(@"a1") == "Ready" &&
              [((NSTextField *)viewWithIdentifier(aset.contentView, @"settings.apps.status.app.a1")).stringValue
                  containsString:@"press Start in Sync Activity"],
          "five applications added from Add Application; WSJT-X's card Ready while Sync Activity is stopped (%s)", appState(@"a1").c_str());
    if (aset) {
        [aset.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(aset.contentView) == 0, "Applications does not overlap");
        snapshot(aset, "settings-applications");
        {  // Each application's settings a row of Settings' (its Port, Multicast group, File...), its Save and Remove at its card's
           // trailing edge.
            std::string seen, off = settingRowsUnlike(appsPage);
            off += buttonRowsUnlike(aset, {{@"applications", @[ @"settings.apps.a1.save", @"settings.apps.a1.remove" ], nil,
                                            @"settings.apps.card.app.a1"},
                                           {@"applications", @[ @"settings.apps.a5.save", @"settings.apps.a5.remove" ], nil,
                                            @"settings.apps.card.app.a5"}},
                                    &seen);
            CHECK(off.empty(), "Applications' cards: each setting a row alike, their buttons at the trailing edge: %s (not:%s)", seen.c_str(),
                  off.empty() ? " none" : off.c_str());
        }
        // Without a pointer: the cards' keys and menu, VoiceOver's actions on the card, each move said; the applications' order after a
        // key move the one a drag writes, and left as it was.
        std::string said, off = cardMovesUnlike(aset, (NSStackView *)viewWithIdentifier(aset.contentView, @"settings.applications.cards"),
                                                @"source.title", [&] { return iniValue("applications"); }, &said);
        CHECK(off.empty(), "Applications' cards moved without a pointer: %s (not:%s)", said.c_str(), off.empty() ? " none" : off.c_str());
    }
    [findButton(mw.contentView, @"Start") performClick:nil];
    pump(0.2);
    NSString *head = labelWithLines(mw.contentView, 2);
    std::string ports = std::to_string(base);
    CHECK([head containsString:@(("Listening: WSJT-X " + ports).c_str())] && [head containsString:@"N1MM"] && [head containsString:@"TCP"] &&
              findButton(mw.contentView, @"Stop") != nil,
          "Sync Activity listens: %s", head.UTF8String);
    auto lastResult = [&]() { return std::string(cell(mt, 0, @"7").UTF8String ?: ""); };  // the Result column
    // No log chosen yet: a QSO waits, its row saying so; the first log chosen gets it, and its row says where it went.
    sendUdp(base + 1, "<CALL:5>K0NOL <QSO_DATE:8>20261009 <TIME_ON:4>1100 <BAND:3>20m <MODE:2>CW <EOR>");
    pump(0.3);
    waitUntil([&] { return lastResult().find("no log chosen") != std::string::npos; });
    bool waitedForLog = lastResult() == "Queued: no log chosen";
    [findButton(mw.contentView, @"Use the Open Log") performClick:nil];
    pump(0.1);
    CHECK(waitedForLog && H.doc.find("<CALL:5>K0NOL") != std::string::npos && lastResult() == "Added as record 1, from the queue" &&
              !findButton(mw.contentView, @"Add 1 Queued QSO"),
          "a QSO queued with no log chosen: the log chosen gets it, and its row says so, not Queued (%s)", lastResult().c_str());
    activate(logPath, "station\n<ADIF_VER:5>3.1.7\n<EOH>\n", {});  // the log as the checks below begin it

    // WSJT-X sends QSO Logged, then Logged ADIF, for one QSO: one record, from the ADIF.
    std::string adif = "\n<adif_ver:5>3.1.0\n<programid:6>WSJT-X\n<EOH>\n<call:4>W1AW <gridsquare:4>FN31 <mode:3>FT8 "
                       "<rst_sent:3>-10 <rst_rcvd:3>-12 <qso_date:8>20261009 <time_on:6>120015 <qso_date_off:8>20261009 "
                       "<time_off:6>120130 <band:3>20m <freq:9>14.075123 <station_callsign:4>KW9D <my_gridsquare:4>EN52 <eor>";
    sendUdp(base, wsjtxQsoLogged("W1AW", "FT8", 14075123, (12 * 3600 + 15) * 1000));
    sendUdp(base, wsjtxMessage(12) + qString(adif));
    pump(0.4);
    waitUntil([&] { return lastResult() == "Added as record 1"; });
    CHECK(count(H.doc, "<CALL:4>W1AW") == 1 && H.doc.find("<FREQ:9>14.075123") != std::string::npos &&
              lastResult() == "Added as record 1",
          "WSJT-X: one record from QSO Logged + Logged ADIF (%s):\n%s", lastResult().c_str(), H.doc.c_str());
    pump(0.1);
    CHECK(appState(@"a1") == "Hearing" && appState(@"a3") == "Listening" &&
              [((NSTextField *)viewWithIdentifier(aset.contentView, @"settings.apps.status.app.a1")).stringValue containsString:@"Last heard"],
          "WSJT-X's card: Hearing, last heard; N1MM's Listening (%s, %s)", appState(@"a1").c_str(), appState(@"a3").c_str());
    {  // Decodes from WSJT-X, already Hearing, a main-queue turn apart: none changes its state, so none tells the others (Sync
       // Activity, Settings' pages); its card's "Last heard" line follows each second on its own. Measured: the posts over 20 decodes.
        __block int posts = 0;
        id token = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFApplicationsChanged" object:nil queue:nil
                                                               usingBlock:^(NSNotification *) { ++posts; }];
        for (int i = 0; i < 20; ++i) {
            sendUdp(base, wsjtxMessage(2) + qString("decode"));
            pump(0.05);
        }
        pump(0.2);
        [NSNotificationCenter.defaultCenter removeObserver:token];
        NSTextField *heardLine = (NSTextField *)viewWithIdentifier(aset.contentView, @"settings.apps.status.app.a1");
        NSString *was = heardLine.stringValue ?: @"";
        pump(1.5);
        NSString *now = heardLine.stringValue ?: @"";
        std::printf("measure: 20 decodes from WSJT-X while Hearing: %d applications-changed posts\n", posts);
        CHECK(posts == 0 && appState(@"a1") == "Hearing" && [now containsString:@"Last heard"] && ![now isEqualToString:was],
              "20 decodes from WSJT-X while Hearing: %d changes told (none); its card's line follows on its own ('%s', then '%s')", posts,
              was.UTF8String, now.UTF8String);
    }
    // Each source's state as the strip above the list shows it (its symbol, and what VoiceOver says), for the check once the
    // last of them has shown.
    std::vector<StateLook> sourceLooks;
    auto sourceLook = [&](const char *state, const char *words, NSString *id_) {  // words: the state as Settings' card says it
        NSButton *b = (NSButton *)viewWithIdentifier(mw.contentView, [@"activity.source." stringByAppendingString:id_]);
        sourceLooks.push_back({state, b.image, voiceOverSays(b), words});
    };
    sourceLook("hearing", "Hearing", @"a1");
    sourceLook("listening", "Listening", @"a3");
    // QSO Logged alone (an older program) is used after a moment.
    sendUdp(base, wsjtxQsoLogged("K2XYZ", "FT4", 14080000, (12 * 3600 + 30 * 60) * 1000));
    pump(0.3);
    CHECK(H.doc.find("K2XYZ") == std::string::npos, "QSO Logged waits for a Logged ADIF");
    pump(1.8);
    waitUntil([&] { return H.doc.find("<CALL:5>K2XYZ") != std::string::npos; });  // used after a moment
    CHECK(H.doc.find("<CALL:5>K2XYZ") != std::string::npos && H.doc.find("<MODE:4>MFSK") != std::string::npos &&
              H.doc.find("<SUBMODE:3>FT4") != std::string::npos && H.doc.find("<TIME_ON:6>123000") != std::string::npos &&
              H.doc.find("<BAND:3>20m") != std::string::npos,
          "QSO Logged on its own becomes a record:\n%s", H.doc.c_str());
    // A burst of decodes (WSJT-X sends a datagram for each) doesn't crowd out a QSO; JS8Call's
    // JSON LOG.QSO arrives on the same port.
    for (int i = 0; i < 40; ++i) sendUdp(base, wsjtxMessage(2) + qString("decode"));
    sendUdp(base, "{\"type\":\"LOG.QSO\",\"value\":\"<call:5>K8JSC <qso_date:8>20261009 <time_on:6>121000 <band:3>40m "
                  "<mode:4>MFSK <submode:3>JS8\",\"params\":{\"CALL\":\"K8JSC\"}}");
    pump(0.4);
    waitUntil([&] { return H.doc.find("<CALL:5>K8JSC") != std::string::npos; });
    CHECK(H.doc.find("<CALL:5>K8JSC") != std::string::npos && H.doc.find("<SUBMODE:3>JS8") != std::string::npos,
          "JS8Call's LOG.QSO after a burst of decodes");

    // Plain ADIF over UDP (Log4OM's "ADD"), N1MM's add, replace and delete, HRD's command over TCP.
    sendUdp(base + 1, "ADD <CALL:5>K3ADD <QSO_DATE:8>20261009 <TIME_ON:4>1215 <FREQ:5>7.074 <MODE:3>FT8 <EOR>");
    pump(0.3);
    waitUntil([&] { return H.doc.find("<CALL:5>K3ADD") != std::string::npos; });
    CHECK(H.doc.find("<CALL:5>K3ADD") != std::string::npos && H.doc.find("<BAND:3>40m") != std::string::npos, "ADIF over UDP");
    std::string n1mm = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<contactinfo><app>N1MM</app><contestname>CQ-WW-CW</contestname>"
                       "<timestamp>2026-10-09 16:43:38</timestamp><mycall>KW9D</mycall><band>3.5</band><rxfreq>352519</rxfreq>"
                       "<txfreq>352519</txfreq><mode>CW</mode><call>W1N1M</call><snt>599</snt><rcv>599</rcv>"
                       "<ID>abc123</ID></contactinfo>";
    sendUdp(base + 2, n1mm);
    pump(0.3);
    waitUntil([&] { return H.doc.find("<CALL:5>W1N1M") != std::string::npos; });
    size_t before = count(H.doc, "<EOR>");
    CHECK(H.doc.find("<CALL:5>W1N1M") != std::string::npos && H.doc.find("<APP_N1MM_ID:6>abc123") != std::string::npos &&
              H.doc.find("<CONTEST_ID:8>CQ-WW-CW") != std::string::npos,
          "N1MM contact added");
    std::string fixed = n1mm;
    fixed.replace(fixed.find("<contactinfo>"), 13, "<contactreplace>");
    fixed.replace(fixed.find("</contactinfo>"), 14, "</contactreplace>");
    fixed.replace(fixed.find("W1N1M"), 5, "W1N1X");
    sendUdp(base + 2, fixed);
    pump(0.3);
    waitUntil([&] { return H.doc.find("<CALL:5>W1N1X") != std::string::npos; });
    CHECK(H.doc.find("W1N1M") == std::string::npos && H.doc.find("<CALL:5>W1N1X") != std::string::npos &&
              count(H.doc, "<EOR>") == before && lastResult().rfind("Replaced record", 0) == 0,
          "N1MM's correction replaces the record (%s)", lastResult().c_str());
    sendUdp(base + 2, "<?xml version=\"1.0\"?><contactdelete><call>W1N1X</call><ID>abc123</ID></contactdelete>");
    pump(0.3);
    waitUntil([&] { return H.doc.find("W1N1X") == std::string::npos; });
    CHECK(H.doc.find("W1N1X") == std::string::npos && count(H.doc, "<EOR>") == before - 1, "N1MM's delete removes it");
    {  // The sources above the list: each application's rows counted; one chosen shows only its rows.
        NSButton *n1mmSource = (NSButton *)viewWithIdentifier(mw.contentView, @"activity.source.a3");
        NSString *n1mmTitle = n1mmSource.title ?: @"";
        [n1mmSource performClick:nil];
        pump(0.1);
        long shownRows = (long)[mt.dataSource numberOfRowsInTableView:mt];
        bool onlyN1mm = shownRows == 3;
        for (long r = 0; r < shownRows; ++r) onlyN1mm &= [cell(mt, (NSInteger)r, @"1") isEqualToString:@"N1MM Logger+"];
        [(NSButton *)viewWithIdentifier(mw.contentView, @"activity.source.all") performClick:nil];
        pump(0.1);
        CHECK(onlyN1mm && [n1mmTitle isEqualToString:@"N1MM Logger+ 3"] && (long)[mt.dataSource numberOfRowsInTableView:mt] > 3,
              "N1MM Logger+'s source shows its 3 rows (%s, %ld); All shows them all", n1mmTitle.UTF8String, shownRows);
    }
    CHECK(sendTcp(base + 3, "ver\rdb add {CALL=\"K4HRD\" QSO_DATE=\"20261009\" TIME_ON=\"121700\" FREQ=\"14074000\" MODE=\"FT8\" }\rexit\r"),
          "connected to the TCP port");
    pump(0.4);
    waitUntil([&] { return H.doc.find("<CALL:5>K4HRD") != std::string::npos; });
    CHECK(H.doc.find("<CALL:5>K4HRD") != std::string::npos && H.doc.find("<FREQ:6>14.074") != std::string::npos,
          "HRD's db add over TCP");
    sendUdp(base + 1, "<CALL:5>K3ADD <QSO_DATE:8>20261009 <TIME_ON:4>1216 <FREQ:5>7.074 <MODE:3>FT8 <EOR>");
    pump(0.3);
    waitUntil([&] { return lastResult().rfind("Already in the log", 0) == 0; });
    CHECK(count(H.doc, "K3ADD") == 1 && lastResult().rfind("Already in the log", 0) == 0, "a repeat isn't added (%s)",
          lastResult().c_str());
    std::string hl;
    CHECK(noErrors(&hl), "the captured log is clean: %s", hl.c_str());

    // The log open in another tab: queued, then added when it's active again.
    std::string stationDoc = H.doc;
    activate(otherPath, otherDoc, {logPath});
    sendUdp(base + 1, "<CALL:5>K5QUE <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:3>20m <MODE:2>CW <EOR>");
    pump(0.3);
    std::string queuePath = std::string(tmp.UTF8String) + "/ADIFLint-queue.adi";
    waitUntil([&] { return fileText(queuePath).find("<CALL:5>K5QUE") != std::string::npos; });
    CHECK(H.doc == otherDoc && fileText(queuePath).find("<CALL:5>K5QUE") != std::string::npos &&
              lastResult().find("station.adi is open in another tab") != std::string::npos &&
              findButton(mw.contentView, @"Add 1 Queued QSO") != nil,
          "queued while the log is in another tab (%s)", lastResult().c_str());
    activate(logPath, stationDoc, {otherPath});
    CHECK(H.doc.find("<CALL:5>K5QUE") != std::string::npos && fileText(queuePath).empty() &&
              lastResult().find("from the queue") != std::string::npos,
          "the queue goes in when the log is active (%s)", lastResult().c_str());
    // The queue file can't be written (a folder in its place fails the write, as a full disk would): the QSO waits in memory, the
    // status line says it is kept only until Nextpad++ quits, and it goes in when the log is active.
    [[NSFileManager defaultManager] createDirectoryAtPath:@(queuePath.c_str()) withIntermediateDirectories:NO attributes:nil error:nil];
    std::string withQueued = H.doc;
    activate(otherPath, otherDoc, {logPath});
    sendUdp(base + 1, "<CALL:5>K5QU2 <QSO_DATE:8>20261009 <TIME_ON:4>1222 <BAND:3>20m <MODE:2>CW <EOR>");
    pump(0.3);
    waitUntil([&] { return lastResult().find("station.adi is open in another tab") != std::string::npos &&
                    [cell(mt, 0, @"2") containsString:@"K5QU2"]; });
    NSString *keptLine = labelWithLines(mw.contentView, 4);
    bool keptInMemory = findButton(mw.contentView, @"Add 1 Queued QSO") != nil && [keptLine containsString:@"kept only until Nextpad++ quits"];
    activate(logPath, withQueued, {otherPath});
    BOOL folder = NO;
    bool queueGone = ![[NSFileManager defaultManager] fileExistsAtPath:@(queuePath.c_str()) isDirectory:&folder];
    CHECK(keptInMemory && H.doc.find("<CALL:5>K5QU2") != std::string::npos && queueGone,
          "the queue file can't be written: the QSO kept in memory and said (%s), then added when the log is active (%s)", keptLine.UTF8String,
          lastResult().c_str());
    if (!queueGone) [[NSFileManager defaultManager] removeItemAtPath:@(queuePath.c_str()) error:nil];

    // The log not open at all: written to its file.
    [[NSData dataWithBytes:H.doc.data() length:H.doc.size()] writeToFile:@(logPath.c_str()) atomically:YES];
    activate(otherPath, otherDoc, {});
    sendUdp(base + 1, "<CALL:5>K6DSK <QSO_DATE:8>20261009 <TIME_ON:4>1225 <BAND:3>20m <MODE:2>CW <EOR>");
    pump(0.3);
    waitUntil([&] { return fileText(logPath).find("<CALL:5>K6DSK") != std::string::npos; });
    CHECK(H.doc == otherDoc && fileText(logPath).find("<CALL:5>K6DSK") != std::string::npos &&
              lastResult().find("(in the file)") != std::string::npos,
          "written to the log's file when it isn't open (%s)", lastResult().c_str());

    // A watched file: only the QSOs added to it once it is watched.
    const std::string watchPath = std::string(work.UTF8String) + "/wsjtx_log.adi";
    std::string watched = "WSJT-X ADIF Export<eoh>\n<call:4>OLD1 <qso_date:8>20261008 <time_on:6>100000 <band:3>20m <mode:3>FT8 <eor>\n";
    [[NSData dataWithBytes:watched.data() length:watched.size()] writeToFile:@(watchPath.c_str()) atomically:NO];
    setenv("ADIFLINT_TEST_WATCH", watchPath.c_str(), 1);
    CHECK(addApp(@"adif-file"), "a file another program writes, added as an application");
    unsetenv("ADIFLINT_TEST_WATCH");
    pump(0.3);
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:@(watchPath.c_str())];
    [fh seekToEndOfFile];
    [fh writeData:[@"<call:5>K7FIL <qso_date:8>20261009 <time_on:6>122900 <band:3>20m <mode:3>FT8 <eor>\n"
                      dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
    waitUntil([&] { return fileText(logPath).find("K7FIL") != std::string::npos; });
    CHECK(fileText(logPath).find("<CALL:5>K7FIL") != std::string::npos && fileText(logPath).find("OLD1") == std::string::npos,
          "a QSO appended to a watched file is captured, the old ones aren't");
    head = labelWithLines(mw.contentView, 2);
    CHECK([head containsString:@(("Listening: WSJT-X " + ports).c_str())] && [head containsString:@"file wsjtx_log.adi"] &&
              ![labelWithLines(mw.contentView, 4) containsString:@"in use"],
          "after a restart the ports are listened to again: %s", head.UTF8String);

    // MacLoggerDX: a Log Report is a QSO; a Radio Report is the radio New QSO follows, once it is the chosen source.
    sendUdp(base + 4, "[Log Report:Call:N2BJ, RxMHz:21.08580, TxMHz:21.08580, Band:15M, Mode:FSK, Power:5, dxcc_num:291, "
                      "logged_time:2026-10-09 12:40:00 +0000, dxcc_string:United States, city:NEW LENOX, state:IL, first_name:Barry, last_name:COHEN]");
    pump(0.4);
    waitUntil([&] { return (H.doc + fileText(logPath)).find("N2BJ") != std::string::npos; });
    std::string mldx = H.doc + fileText(logPath);
    CHECK(count(mldx, "<CALL:4>N2BJ") == 1 && mldx.find("<MODE:4>RTTY") != std::string::npos && mldx.find("<FREQ:9>21.085800") != std::string::npos,
          "MacLoggerDX Log Report logged:\n%s", mldx.c_str());
    // MacLoggerDX's card: New QSO follows its radio.
    NSButton *followMldx = (NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.followradio");
    followMldx.state = NSControlStateValueOn;
    [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.save") performClick:nil];
    // The Save restarts the listener, which is closed for a turn or more: the report is sent again until the card says it was heard.
    NSView *mldxRadio = viewWithIdentifier(aset.contentView, @"settings.apps.a5.radio");
    sendUdpUntil(base + 4, "[Radio Report:RxMHz:14.07400, TxMHz:14.07400, Band:20M, Mode:USB, Power:5]", [&] {
        return [mldxRadio respondsToSelector:@selector(title)] && [[mldxRadio valueForKey:@"title"] isEqualToString:@"Used for the radio"];
    });
    NSString *mldxRadioTitle = [mldxRadio respondsToSelector:@selector(title)] ? [mldxRadio valueForKey:@"title"] : @"";
    CHECK([mldxRadioTitle isEqualToString:@"Used for the radio"] && followMldx.state == NSControlStateValueOn,
          "the radio from MacLoggerDX: its card says Used for the radio (%s)", mldxRadioTitle.UTF8String);
    if (NSWindow *rq = qsoWindow()) {
        sendUdpUntil(base + 4, "[Radio Report:RxMHz:7.03000, TxMHz:7.03000, Band:40M, Mode:CW, Power:5]",
                     [&] { return [qsoControl(rq, @"FREQ").stringValue isEqualToString:@"7.030000"]; });
        CHECK([qsoControl(rq, @"FREQ").stringValue isEqualToString:@"7.030000"] && [qsoControl(rq, @"BAND").stringValue isEqualToString:@"40m"] &&
                  [qsoControl(rq, @"MODE").stringValue isEqualToString:@"CW"],
              "New QSO follows the radio: %s %s", qsoControl(rq, @"FREQ").stringValue.UTF8String, qsoControl(rq, @"MODE").stringValue.UTF8String);
    }
    NSButton *followAgain = (NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.followradio");
    followAgain.state = NSControlStateValueOff;
    [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.save") performClick:nil];
    pump(0.3);
    if (mw) {
        [mw.contentView layoutSubtreeIfNeeded];
        snapshot(mw, "monitor");
        CHECK(overlaps(mw.contentView) == 0, "Sync Activity does not overlap");
    }

    // Sync: a Logs pipeline taking WSJT-X's QSOs into a log of its own, through its steps, sent to QRZ.com Logbook and Club Log as
    // logged, and marked sent in that log; then a local log file as a source too.
    if (aset) {
        NSString *syncLog = [tmp stringByAppendingPathComponent:@"sync-ft8.adi"];
        auto uploadsLog = [&]() {  // what the services' stand-ins were sent (Services/Lookup.mm's test mode)
            NSString *f = [@(getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "") stringByAppendingPathComponent:@"uploads.log"];
            return std::string(([NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
        };
        auto baseName = [](const std::string &p) { return p.substr(p.find_last_of('/') + 1); };
        auto syncIni = [&]() {
            return @(::ini().c_str());
        };
        showSettingsPage(@"sync");
        pump(0.1);
        NSView *syncPage = viewWithIdentifier(aset.contentView, @"settings.page.sync");
        CHECK(syncPage && !syncPage.hidden && viewWithIdentifier(syncPage, @"settings.sync.none") &&
                  [((NSButton *)viewWithIdentifier(syncPage, @"settings.sync.startstop")).title isEqualToString:@"Stop Sync"],
              "the Sync page: no pipeline yet, and Stop Sync while Sync Activity listens");
        [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.sync.add") performClick:nil];
        pump(0.1);
        // Each change is kept at once and the cards are made again: a control is looked up afresh each time.
        auto syncControl = [&](NSString *rest) { return (NSControl *)viewWithIdentifier(aset.contentView,
            [@"settings.sync.p1." stringByAppendingString:rest]); };
        auto subCard = [&](NSString *rest) { return viewWithIdentifier(aset.contentView,
            [@"settings.sync.card.sync.p1." stringByAppendingString:rest]); };
        auto act = [&](NSControl *c) {
            [c sendAction:c.action to:c.target];
            pump(0.05);
        };
        NSView *pipe = viewWithIdentifier(aset.contentView, @"settings.sync.card.sync.p1");
        CHECK(pipe && subCard(@"from") && subCard(@"step.0") && subCard(@"step.1") && !subCard(@"step.2") && subCard(@"to.log") &&
                  subCard(@"to.logbook") && subCard(@"to.qrz-logbook") && subCard(@"to.clublog") &&
                  ((NSButton *)syncControl(@"from.a1")).state == NSControlStateValueOn &&
                  [syncControl(@"log.path").stringValue containsString:@(baseName(logPath).c_str())] &&
                  [syncControl(@"to.qrz-logbook") isKindOfClass:NSSwitch.class] &&
                  ((NSSwitch *)syncControl(@"to.qrz-logbook")).state == NSControlStateValueOff,
              "Add: a card of sub-cards (sources, two steps, the log, a logbook, each online logbook), every application, Sync Activity's log, "
              "no online logbook on (%s)", syncControl(@"log.path").stringValue.UTF8String);
        for (NSString *other in @[ @"a2", @"a3", @"a4", @"a5", @"a6" ])
            if (NSButton *box = (NSButton *)syncControl([@"from." stringByAppendingString:other]); box && box.state == NSControlStateValueOn) {
                box.state = NSControlStateValueOff;
                act(box);
            }
        // A step added (a field), filled in, moved up: steps run in order, a kind may come more than once.
        NSPopUpButton *addStep = (NSPopUpButton *)syncControl(@"steps.add");
        for (NSMenuItem *mi in addStep.itemArray)
            if ([mi.representedObject isEqual:@"add"]) [addStep selectItem:mi];
        act(addStep);
        NSTextField *stepName = (NSTextField *)syncControl(@"step.2.name");
        stepName.stringValue = @"comment";
        act(stepName);
        NSTextField *stepValue = (NSTextField *)syncControl(@"step.2.value");
        stepValue.stringValue = @"via Sync, FT8";
        act(stepValue);
        act(syncControl(@"step.2.up"));
        CHECK([syncIni() containsString:@"sync.p1.stepCount=3\n"] && [syncIni() containsString:@"sync.p1.step.1=add:COMMENT=via Sync, FT8\n"] &&
                  [syncIni() containsString:@"sync.p1.step.2=country\n"] && subCard(@"step.1") && !syncControl(@"step.0.up").enabled,
              "a field step added, filled in and moved up: kept in order, one key each");
        setenv("ADIFLINT_TEST_SYNC_LOG", syncLog.UTF8String, 1);
        act(syncControl(@"log.choose"));
        unsetenv("ADIFLINT_TEST_SYNC_LOG");
        for (NSString *acct in @[ @"qrz-logbook", @"clublog" ]) {
            NSSwitch *on = (NSSwitch *)syncControl([@"to." stringByAppendingString:acct]);
            on.state = NSControlStateValueOn;
            act(on);
        }
        bool logKept = [syncIni() containsString:[@"sync.p1.to.0.target=" stringByAppendingFormat:@"%@\n", syncLog]];
        CHECK([syncIni() containsString:@"syncPipelines=p1\n"] && [syncIni() containsString:@"sync.p1.sourceCount=1\n"] &&
                  [syncIni() containsString:@"sync.p1.source.0=a1\n"] && logKept && [syncIni() containsString:@"sync.p1.to.1.target=qrz-logbook\n"] &&
                  [syncIni() containsString:@"sync.p1.to.2.target=clublog\n"] && [syncIni() containsString:@"sync.p1.to.2.timing=as-logged\n"],
              "the pipeline is kept in ADIFLint.ini as each change is made");
        {  // The cards' switches (each application's, the pipeline's, each online logbook's): a row of its card named as it, none in a heading.
            std::string seen, off;
            cardSwitchesUnlike(@[ @"applications", @"sync" ], &seen, &off);
            CHECK(off.empty(), "Applications' and Sync's switches, each a row of its card%s (not:%s)",
                  seen.c_str(), off.empty() ? " none" : off.c_str());
        }
        {  // A pipeline's settings each a row of Settings' (its Name, a step's Field and Value, the logbook, an online logbook's When and
           // Wait), its buttons at the trailing edge of its card and its parts.
            NSView *syncPage = viewWithIdentifier(aset.contentView, @"settings.page.sync");
            NSString *card = @"settings.sync.card.sync.p1";
            std::string seen, off = settingRowsUnlike(syncPage);
            off += buttonRowsUnlike(aset, {{@"sync", @[ @"settings.sync.p1.sendnow", @"settings.sync.p1.remove" ], nil, card},
                                           {@"sync", @[ @"settings.sync.p1.log.choose", @"settings.sync.p1.log.useopen" ], nil,
                                            [card stringByAppendingString:@".to.log"]},
                                           {@"sync", @[ @"settings.sync.p1.step.0.up", @"settings.sync.p1.step.0.down",
                                                        @"settings.sync.p1.step.0.remove" ], nil,
                                            [card stringByAppendingString:@".step.0"]},
                                           {@"sync", @[ @"settings.sync.p1.steps.add" ], nil, card}},
                                    &seen);
            CHECK(off.empty(), "Sync's pipeline: each setting a row alike, its buttons at the trailing edge of its card and parts: %s (not:%s)",
                  seen.c_str(), off.empty() ? " none" : off.c_str());
        }
        std::string uploadsBefore = uploadsLog();
        sendUdp(base, wsjtxQsoLogged("9A5SYN", "FT8", 14074000, (13 * 3600) * 1000));
        sendUdp(base, wsjtxMessage(12) + qString("<call:6>9A5SYN <mode:3>FT8 <qso_date:8>20261009 <time_on:6>130000 <band:3>20m "
                                                 "<freq:9>14.074000 <station_callsign:4>KW9D <eor>"));
        waitUntil([&] { return fileText(std::string(syncLog.UTF8String)).find("<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") != std::string::npos; });
        std::string inPipe = fileText(std::string(syncLog.UTF8String)),
                    sentNow = uploadsLog().substr(std::min(uploadsBefore.size(), uploadsLog().size()));
        CHECK(count(inPipe, "<CALL:6>9A5SYN") == 1 && inPipe.find("<DXCC:3>497") != std::string::npos &&
                  inPipe.find("<COMMENT:13>via Sync, FT8") != std::string::npos && H.doc.find("9A5SYN") == std::string::npos &&
                  lastResult().find("in sync-ft8.adi") != std::string::npos,
              "WSJT-X's QSO went into the pipeline's own log, through its steps (%s):\n%s", lastResult().c_str(), inPipe.c_str());
        CHECK(sentNow.find("QRZ <") != std::string::npos && sentNow.find("<CALL:6>9A5SYN") != std::string::npos &&
                  sentNow.find("CLUBLOG {\"qsos\":[{\"call\":\"KW9D\"") != std::string::npos &&
                  inPipe.find("<QRZCOM_QSO_UPLOAD_STATUS:1>Y") != std::string::npos &&
                  inPipe.find("<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") != std::string::npos,
              "sent to QRZ.com Logbook and Club Log as logged, and marked sent in the log:\n%s\n%s", sentNow.c_str(), inPipe.c_str());
        pump(0.1);
        NSString *qrzLine = syncControl(@"status.qrz-logbook").stringValue ?: @"";
        NSTextField *qrzPill = (NSTextField *)viewWithIdentifier(aset.contentView, @"settings.sync.state.sync.p1.to.qrz-logbook");
        CHECK([qrzLine isEqualToString:@"Sent 1."] && [qrzPill.stringValue isEqualToString:@"1 sent"],
              "QRZ.com Logbook's sub-card says so: %s, %s", qrzLine.UTF8String, qrzPill.stringValue.UTF8String);
        // Sync Activity's line says each online logbook's state in the words its sub-card's pill has.
        NSTextField *clubPill = (NSTextField *)viewWithIdentifier(aset.contentView, @"settings.sync.state.sync.p1.to.clublog");
        NSString *syncSaid = ((NSTextField *)viewWithIdentifier(mw.contentView, @"activity.sync")).stringValue ?: @"";
        NSString *syncWords = [NSString stringWithFormat:@"QRZ.com Logbook, %@ · Club Log, %@", qrzPill.stringValue, clubPill.stringValue];
        CHECK(clubPill && [syncSaid isEqualToString:syncWords], "Sync Activity's line in the Sync page's words: %s (%s)", syncSaid.UTF8String,
              syncWords.UTF8String);
        // A local log file as a source: what it holds when added stays as it is; a QSO added to it later goes through.
        NSString *home = [tmp stringByAppendingPathComponent:@"home-log.adi"];
        [@"Home log\n<EOH>\n<CALL:5>9A1OLD <QSO_DATE:8>20261009 <TIME_ON:4>1100 <BAND:3>40m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
            writeToFile:home atomically:YES encoding:NSUTF8StringEncoding error:nil];
        setenv("ADIFLINT_TEST_SYNC_SOURCE", home.UTF8String, 1);
        act(syncControl(@"files.add"));
        unsetenv("ADIFLINT_TEST_SYNC_SOURCE");
        bool fileListed = [syncIni() containsString:[@"sync.p1.source.1=file:" stringByAppendingFormat:@"%@\n", home]] &&
                          syncControl(@"file.0.remove") != nil;
        pump(5.5);  // Sync looks at the file: its first look only notes what is there
        NSFileHandle *append = [NSFileHandle fileHandleForWritingAtPath:home];
        [append seekToEndOfFile];
        [append writeData:[@"<CALL:6>9A2NEW <QSO_DATE:8>20261009 <TIME_ON:4>1400 <BAND:3>40m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
                              dataUsingEncoding:NSUTF8StringEncoding]];
        [append closeFile];
        waitUntil([&] { return fileText(std::string(syncLog.UTF8String)).find("9A2NEW") != std::string::npos; });
        std::string fromFile = fileText(std::string(syncLog.UTF8String));
        CHECK(fileListed && fromFile.find("<CALL:6>9A2NEW") != std::string::npos && fromFile.find("9A1OLD") == std::string::npos &&
                  fromFile.find("<COMMENT:13>via Sync, FT8") != std::string::npos,
              "a local log file as a source: the QSO added to it went through the pipeline, the one there before didn't:\n%s", fromFile.c_str());
        [aset.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(aset.contentView) == 0, "Sync does not overlap");
        snapshot(aset, "settings-sync");
        // Removed: Remove Pipeline asks first, a sheet on the Settings window (Cancel keeps it); then WSJT-X's QSOs go into Sync
        // Activity's log again.
        NSView *syncPageNow = viewWithIdentifier(aset.contentView, @"settings.page.sync");
        SheetAsked kept = askInSheet(aset, syncPageNow, @"settings.sync.p1.remove", @"Cancel");
        bool stays = viewWithIdentifier(aset.contentView, @"settings.sync.card.sync.p1") != nil;
        SheetAsked gone = askInSheet(aset, syncPageNow, @"settings.sync.p1.remove", @"Remove");
        pump(0.1);
        CHECK(kept.ok && gone.ok && stays, "Sync's Remove Pipeline asks first: %s; its Cancel keeps the pipeline (%d)", gone.said.c_str(), stays);
        CHECK(viewWithIdentifier(aset.contentView, @"settings.sync.none") != nil, "the pipeline removed");
    }

    // Another program on the WSJT-X port: said plainly.
    [findButton(mw.contentView, @"Stop") performClick:nil];
    pump(0.1);
    CHECK([labelWithLines(mw.contentView, 2) isEqualToString:@"Stopped"], "Sync Activity stops");
    sourceLook("stopped", "Ready", @"a1");
    // The rows' menu: the buttons' commands as they are (Start now) and Hide Buttons, kept; the commands stay in it while hidden.
    {
        NSTableView *at = findTable(mw.contentView);
        auto opened = [&]() {  // as it opens from the keyboard, on the selection
            NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                        windowNumber:at.window.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@""
                                           isARepeat:NO keyCode:0];
            [at willOpenMenu:at.menu withEvent:key];
            return at.menu;
        };
        auto menuItemWith = [](NSMenu *menu, NSString *ident) -> NSMenuItem * {
            for (NSMenuItem *mi in menu.itemArray)
                if ([mi.identifier isEqualToString:ident]) return mi;
            return nil;
        };
        auto choose = [](NSMenuItem *mi) {
            if (mi.menu) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
            pump(0.2);
        };
        NSButton *startButton = findButton(mw.contentView, @"Start");
        NSMenu *menu = opened();
        CHECK([menuItemWith(menu, @"activity.row.start").title isEqualToString:@"Start"] && menuItemWith(menu, @"activity.row.flush") &&
                  [menuItemWith(menu, @"pane.buttons").title isEqualToString:@"Hide Buttons"],
              "Sync Activity's rows' menu: Start, Add Queued QSOs, Hide Buttons");
        choose(menuItemWith(menu, @"pane.buttons"));
        menu = opened();
        CHECK(startButton.isHiddenOrHasHiddenAncestor && iniValue("activityButtonsHidden") == "1" &&
                  menuItemWith(menu, @"activity.row.start") &&
                  [menuItemWith(menu, @"pane.buttons").title isEqualToString:@"Show Buttons"],
              "Hide Buttons: hidden and kept (%s), Start still in the menu", iniValue("activityButtonsHidden").c_str());
        choose(menuItemWith(menu, @"pane.buttons"));
        CHECK(!startButton.isHiddenOrHasHiddenAncestor && iniValue("activityButtonsHidden") != "1", "Show Buttons: shown again");
    }
    int blocker = socket(AF_INET, SOCK_DGRAM, 0);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)base);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    bind(blocker, (sockaddr *)&a, sizeof a);
    [findButton(mw.contentView, @"Start") performClick:nil];
    pump(0.2);
    NSString *status = labelWithLines(mw.contentView, 4);
    CHECK([status containsString:@"is in use by another program"] && [status containsString:@"multicast"],
          "a port in use is explained: %s", status.UTF8String);
    sourceLook("needs attention", "Needs attention", @"a1");
    std::string apart = statesUnlike(sourceLooks);
    CHECK(apart.empty() && sourceLooks.size() == 4,
          "Sync Activity's sources: hearing, listening, needs attention and stopped each a symbol of its own, and said in Settings' words "
          "(not:%s)",
          apart.empty() ? " none" : apart.c_str());
    [findButton(mw.contentView, @"Stop") performClick:nil];
    close(blocker);
    // Two watched files, the first switched off while Sync Activity is stopped: the other's QSOs logged meanwhile still come in at
    // Start, from where it stopped (its saved place found by its file, not by its place in the list).
    {
        const std::string jtdxPath = std::string(work.UTF8String) + "/Журнал-ß.adi";
        std::string jtdx = "JTDX ADIF Export<eoh>\n<call:4>OLD2 <qso_date:8>20261008 <time_on:6>110000 <band:3>20m <mode:3>FT8 <eor>\n";
        [[NSData dataWithBytes:jtdx.data() length:jtdx.size()] writeToFile:@(jtdxPath.c_str()) atomically:NO];
        showSettingsPage(@"applications");
        setenv("ADIFLINT_TEST_WATCH", jtdxPath.c_str(), 1);
        bool second = addApp(@"adif-file");
        unsetenv("ADIFLINT_TEST_WATCH");
        [findButton(mw.contentView, @"Start") performClick:nil];
        pump(0.3);
        // Its source button names it as it is (UTF-8), and VoiceOver says the same.
        NSButton *jtdxSource = (NSButton *)viewWithIdentifier(mw.contentView, @"activity.source.a7");
        std::string jtdxTitle = jtdxSource.title.UTF8String ?: "", jtdxSaid = voiceOverSays(jtdxSource);
        CHECK(jtdxTitle == "Журнал-ß.adi 0" && jtdxSaid.find("Журнал-ß.adi 0") != std::string::npos,
              "a watched file whose name isn't ASCII: its source button says it as it is (%s; %s)", jtdxTitle.c_str(), jtdxSaid.c_str());
        [findButton(mw.contentView, @"Stop") performClick:nil];
        pump(0.1);
        auto setOn = [&](NSString *id_, bool on) {
            NSSwitch *sw = (NSSwitch *)viewWithIdentifier(aset.contentView, [NSString stringWithFormat:@"settings.apps.%@.switch", id_]);
            sw.state = on ? NSControlStateValueOn : NSControlStateValueOff;
            [sw sendAction:sw.action to:sw.target];
            pump(0.1);
            return sw != nil;
        };
        bool switched = setOn(@"a6", false);
        NSFileHandle *jh = [NSFileHandle fileHandleForWritingAtPath:@(jtdxPath.c_str())];
        [jh seekToEndOfFile];
        [jh writeData:[@"<call:5>K7JTD <qso_date:8>20261009 <time_on:6>124500 <band:3>20m <mode:3>FT8 <eor>\n"
                          dataUsingEncoding:NSUTF8StringEncoding]];
        [jh closeFile];
        [findButton(mw.contentView, @"Start") performClick:nil];
        bool caught = waitUntil([&] { return (H.doc + fileText(logPath)).find("K7JTD") != std::string::npos; });
        [findButton(mw.contentView, @"Stop") performClick:nil];
        pump(0.1);
        setOn(@"a6", true);
        SheetAsked removed = askInSheet(aset, viewWithIdentifier(aset.contentView, @"settings.page.applications"),
                                        @"settings.apps.a7.remove", @"Remove");
        CHECK(second && switched && caught && removed.ok,
              "the first watched file switched off while stopped: the second's QSO logged meanwhile comes in at Start (%s)", removed.said.c_str());
    }
    NSString *ini = @(::ini().c_str());
    CHECK([ini containsString:@(("monitorTarget=" + logPath + "\n").c_str())] && [ini containsString:@"application.a3.kind=n1mm\n"] &&
              [ini containsString:@"applications=a1,a2,a3,a4,a5,a6\n"],
          "Sync Activity's log and the applications are kept");
    closeSettings();
    [mw orderOut:nil];
    unsetenv("ADIFLINT_TEST_PORTS");

    // Import... offers WSJT-X's own log (Merge, from that file).
    setenv("ADIFLINT_TEST_WSJTX_LOG", watchPath.c_str(), 1);
    run("Import WSJT-X Log...");
    unsetenv("ADIFLINT_TEST_WSJTX_LOG");
    NSWindow *gw2 = windowTitled(@"Compare and Merge Logs");
    CHECK(gw2.visible && labelContaining(gw2.contentView, @"wsjtx_log.adi") != nil, "Import: the WSJT-X log, in Compare");
    [gw2 orderOut:nil];
}

}  // namespace syncactivity
