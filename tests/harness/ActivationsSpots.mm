// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Activations & Spots' checks: POTA, WWFF, Spothole and ClubsOTA spots, the selection kept through a refresh, the band and program
// filters, the Worked column, a spot used in New QSO (its fields, its lookup line, its program's reference); a change of program
// while a fetch is under way; the header naming the active log.
//
// Never:    the network: the lookup fixtures answer (ADIFLINT_FAKE_LOOKUP_DIR; one check points it at a copy in the run's folder,
//           then back).

#import "Harness.h"
#import "Parts.h"

namespace activationsspots {

#pragma mark - Spots from each program

void spots() {
    // New QSO with an SSB entry, so a CW spot must clear its SUBMODE.
    run("New QSO...");
    NSWindow *qw3 = qsoWindow();
    if (NEED(qw3, "New QSO opens")) {
        qsoControl(qw3, @"MODE").stringValue = @"SSB";
        qsoControl(qw3, @"SUBMODE").stringValue = @"USB";
        [qw3.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(qw3.contentView) == 0, "New QSO does not overlap (%d)", overlaps(qw3.contentView));
    }

    // POTA spots (fixture): the malformed spot is dropped; one fills New QSO.
    run("Spots & Hunting...");
    NSWindow *spw = windowTitled(@"Activations & Spots");
    NSTableView *spt = spw ? findTable(spw.contentView) : nil;
    waitUntil([&] { return !spt || [spt.dataSource numberOfRowsInTableView:spt] != 0; });
    CHECK(spt && [spt.dataSource numberOfRowsInTableView:spt] == 3, "3 usable spots (%ld)",
          spt ? (long)[spt.dataSource numberOfRowsInTableView:spt] : -1L);
    if (spt) {
        NSInteger wg = -1;
        for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
            if ([cell(spt, r, @"1") isEqualToString:@"WG0Y"]) wg = r;
        CHECK(wg >= 0 && [cell(spt, wg, @"4") isEqualToString:@"US-12593"] && [cell(spt, wg, @"2") isEqualToString:@"14059.1"],
              "WG0Y spot row");
        [spw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(spw.contentView) == 0, "Spots controls do not overlap (%d)", overlaps(spw.contentView));
        snapshot(spw, "pota-spots");
        [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)wg] byExtendingSelection:NO];
        // A refresh that brings a newer spot keeps WG0Y selected (the rows move down one).
        NSString *more = [tmp stringByAppendingPathComponent:@"spots2"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[more stringByAppendingPathComponent:@"pota"]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        NSMutableArray *list = [[NSJSONSerialization
            JSONObjectWithData:[NSData dataWithContentsOfFile:[@(argv[2]) stringByAppendingPathComponent:@"pota/spots.json"]]
                       options:NSJSONReadingMutableContainers
                         error:nil] mutableCopy];
        NSMutableDictionary *newer = [list[0] mutableCopy];
        newer[@"spotId"] = @99;
        newer[@"activator"] = @"N9NEW";
        newer[@"spotTime"] = @"2026-10-07T21:15:00";
        [list insertObject:newer atIndex:0];
        [[NSJSONSerialization dataWithJSONObject:list options:0 error:nil]
            writeToFile:[more stringByAppendingPathComponent:@"pota/spots.json"]
             atomically:YES];
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", more.UTF8String, 1);
        [findButton(spw.contentView, @"Refresh") performClick:nil];
        pump(0.3);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
        CHECK([spt.dataSource numberOfRowsInTableView:spt] == 4 && spt.selectedRow == wg + 1 &&
                  [cell(spt, spt.selectedRow, @"1") isEqualToString:@"WG0Y"],
              "refresh keeps WG0Y selected (%ld)", (long)spt.selectedRow);
        [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
        pump(0.3);
        NSWindow *qw4 = qsoWindow();
        CHECK(qw4 && [qsoControl(qw4, @"CALL").stringValue isEqualToString:@"WG0Y"] &&
                  [qsoControl(qw4, @"FREQ").stringValue isEqualToString:@"14.0591"] &&
                  [qsoControl(qw4, @"MODE").stringValue isEqualToString:@"CW"] &&
                  [qsoControl(qw4, @"SIG").stringValue isEqualToString:@"POTA"] &&
                  [qsoControl(qw4, @"SIG_INFO").stringValue isEqualToString:@"US-12593"],
              "spot copied to New QSO, with SIG and SIG_INFO rows added");
        if (qw4) {
            pump(0.8);
            waitUntil([&] {  // the lookup line (country, the park's history) fills in after a pause
                std::string f = detailsFacts();
                return f.find("Country: UNITED STATES OF AMERICA") == 0 && f.find("Reference: US-12593: a new park!") != std::string::npos;
            });
            std::string spotInfo = detailsFacts();
            CHECK(spotInfo.find("Country: UNITED STATES OF AMERICA") == 0 && spotInfo.find("Reference: US-12593: a new park!") != std::string::npos,
                  "a spot runs the lookup: %s", spotInfo.c_str());
            snapshot(qw4, "new-qso-spot");
        }
        CHECK(qw4 && qsoControl(qw4, @"SUBMODE").stringValue.length == 0, "the spot's CW clears an earlier USB");
        if (qw4) {
            // Park-to-park: the same activator at another park is a new contact, not a repeat.
            [findButton(qw4.contentView, @"Log QSO") performClick:nil];
            pump(0.2);
            if (getenv("ADIFLINT_DEBUG")) {
                std::printf("after Log QSO: %s\n", summaryLabel(qw4.contentView).stringValue.UTF8String);
                NSGridView *grid = findGrid(qw4.contentView);
                for (NSInteger gr = 0; gr < grid.numberOfRows; ++gr)
                    std::printf("  %s = [%s] %s\n", ((NSTextField *)[grid cellAtColumnIndex:0 rowIndex:gr].contentView).stringValue.UTF8String,
                                ((NSTextField *)[grid cellAtColumnIndex:1 rowIndex:gr].contentView).stringValue.UTF8String,
                                ((NSTextField *)[grid cellAtColumnIndex:2 rowIndex:gr].contentView).stringValue.UTF8String);
            }
            auto summaryFor = [&](NSString *park) {
                qsoControl(qw4, @"CALL").stringValue = @"WG0Y";
                qsoControl(qw4, @"SIG_INFO").stringValue = park;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification
                                                                    object:qsoControl(qw4, @"CALL")];
                pump(0.4);
                return str(summaryLabel(qw4.contentView).stringValue);
            };
            std::string other = summaryFor(@"US-99999"), same = summaryFor(@"US-12593");
            CHECK(other.find("already in this log") == std::string::npos, "another park is not a repeat: %s", other.c_str());
            CHECK(same.find("already in this log") != std::string::npos, "the same park is: %s", same.c_str());
            qsoControl(qw4, @"CALL").stringValue = @"";
            qsoControl(qw4, @"SIG_INFO").stringValue = @"";
        }
        // Band filter.
        NSMutableArray *pops = [NSMutableArray array];
        collect(spw.contentView, NSPopUpButton.class, pops);
        NSPopUpButton *programPop = nil, *bandPop = nil;
        for (NSPopUpButton *pb in pops) {
            if ([pb indexOfItemWithTitle:@"WWFF"] >= 0) programPop = pb;
            if ([pb indexOfItemWithTitle:@"40m"] >= 0) bandPop = pb;
        }
        [bandPop selectItemWithTitle:@"40m"];
        [bandPop sendAction:bandPop.action to:bandPop.target];
        CHECK([spt.dataSource numberOfRowsInTableView:spt] == 1 && [cell(spt, 0, @"1") isEqualToString:@"K1AE"],
              "40m filter: K1AE only");
        [bandPop selectItemAtIndex:0];
        [bandPop sendAction:bandPop.action to:bandPop.target];
        // The station just logged shows as worked today; a park not in any log is NEW.
        [findButton(spw.contentView, @"Refresh") performClick:nil];
        waitUntil([&] { return [spt.dataSource numberOfRowsInTableView:spt] == 3; });  // the fixture's 3, where the 4 before showed
        std::map<std::string, std::string> workedCol;
        for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
            workedCol[cell(spt, r, @"1").UTF8String] = cell(spt, r, @"7").UTF8String;
        CHECK(workedCol["WG0Y"] == "today" && workedCol["K1AE"] == "NEW", "Worked column: WG0Y %s, K1AE %s",
              workedCol["WG0Y"].c_str(), workedCol["K1AE"].c_str());
        // WWFF spots from spots.wwff.co (fixture).
        [programPop selectItemWithTitle:@"WWFF"];
        [programPop sendAction:programPop.action to:programPop.target];
        waitUntil([&] { return [cell(spt, 0, @"4") hasSuffix:@"FF-5255"] || [cell(spt, 0, @"4") hasSuffix:@"FF-0100"]; });
        NSInteger k3 = -1;
        for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
            if ([cell(spt, r, @"1") isEqualToString:@"K3MTO"]) k3 = r;
        CHECK([spt.dataSource numberOfRowsInTableView:spt] == 2 && k3 >= 0 && [cell(spt, k3, @"4") isEqualToString:@"KFF-5255"] &&
                  [cell(spt, k3, @"2") isEqualToString:@"14025"] && [cell(spt, k3, @"7") isEqualToString:@"NEW"],
              "WWFF spots: %ld rows", (long)[spt.dataSource numberOfRowsInTableView:spt]);
        if (k3 >= 0) {
            [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)k3] byExtendingSelection:NO];
            [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
            const std::string copiedSaid = lastAnnounced();
            CHECK(copiedSaid.rfind("Copied K3MTO at KFF-5255 (14025 kHz", 0) == 0 && copiedSaid.find(") to New QSO.") != std::string::npos,
                  "VoiceOver: the spot copied to New QSO, said: %s", copiedSaid.c_str());
            pump(0.3);
            NSWindow *qw5 = qsoWindow();
            CHECK(qw5 && [qsoControl(qw5, @"CALL").stringValue isEqualToString:@"K3MTO"] &&
                      [qsoControl(qw5, @"FREQ").stringValue isEqualToString:@"14.025"] &&
                      [qsoControl(qw5, @"SIG").stringValue isEqualToString:@"WWFF"] &&
                      [qsoControl(qw5, @"SIG_INFO").stringValue isEqualToString:@"KFF-5255"],
                  "WWFF spot copied to New QSO");
            pump(0.8);
            // The lookup line, after a pause.
            waitUntil([&] { return qw5 && detailsFacts().find("KFF-5255: a new reference!") != std::string::npos; });
            std::string info = qw5 ? detailsFacts() : "";
            CHECK(info.find("KFF-5255: a new reference!") != std::string::npos, "the reference's history: %s", info.c_str());
            if (qw5) {
                qsoControl(qw5, @"CALL").stringValue = @"";
                qsoControl(qw5, @"SIG").stringValue = @"";
                qsoControl(qw5, @"SIG_INFO").stringValue = @"";
                [qw5 orderOut:nil];
            }
        }
        // More programs, from Spothole (fixtures): its programs without SOTA, POTA or WWFF, and a program filter.
        [programPop selectItemWithTitle:@"More programs (Spothole)"];
        [programPop sendAction:programPop.action to:programPop.target];
        waitUntil([&] { return [cell(spt, 0, @"6") isEqualToString:@"GMA"]; });
        NSInteger gma = -1;
        for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
            if ([cell(spt, r, @"1") isEqualToString:@"DL1ABC/P"]) gma = r;
        CHECK([spt.dataSource numberOfRowsInTableView:spt] == 3 && gma >= 0 && [cell(spt, gma, @"2") isEqualToString:@"7032.5"] &&
                  [cell(spt, gma, @"4") isEqualToString:@"DA/NI-001"] && [cell(spt, gma, @"6") isEqualToString:@"GMA"] &&
                  [cell(spt, gma, @"7") isEqualToString:@"NEW"],
              "Spothole spots: %ld rows", (long)[spt.dataSource numberOfRowsInTableView:spt]);
        NSMutableArray *pops2 = [NSMutableArray array];
        collect(spw.contentView, NSPopUpButton.class, pops2);
        NSPopUpButton *programs = nil;
        for (NSPopUpButton *pb in pops2)
            if ([pb indexOfItemWithTitle:@"All programs"] >= 0) programs = pb;
        CHECK(programs && !programs.hidden && [programs indexOfItemWithTitle:@"WWBOTA"] >= 0 && [programs indexOfItemWithTitle:@"ZLOTA"] >= 0 &&
                  [programs indexOfItemWithTitle:@"SOTA"] < 0 && [programs indexOfItemWithTitle:@"POTA"] < 0 &&
                  [programs indexOfItemWithTitle:@"WWFF"] < 0 && [programs indexOfItemWithTitle:@"JOTA"] < 0,
              "Spothole's programs: outdoor ones with references, never SOTA (%ld)", (long)programs.numberOfItems);
        [programs selectItemWithTitle:@"WWBOTA"];
        [programs sendAction:programs.action to:programs.target];
        CHECK([spt.dataSource numberOfRowsInTableView:spt] == 1 && [cell(spt, 0, @"1") isEqualToString:@"M1DDD/P"], "the program filter");
        [programs selectItemAtIndex:0];
        [programs sendAction:programs.action to:programs.target];
        CHECK([labelWithLines(spw.contentView, 4) containsString:@"from Spothole (spothole.app; refreshed every 2 minutes; SOTA left out)"],
              "the status names Spothole: %s", labelWithLines(spw.contentView, 4).UTF8String);
        if (spw) {
            [spw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(spw.contentView) == 0, "Spots with Spothole does not overlap");
            snapshot(spw, "spots-spothole");
        }
        for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
            if ([cell(spt, r, @"1") isEqualToString:@"DL1ABC/P"]) gma = r;
        if (gma >= 0) {
            [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)gma] byExtendingSelection:NO];
            [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
            pump(0.3);
            NSWindow *qw6 = qsoWindow();
            CHECK(qw6 && [qsoControl(qw6, @"CALL").stringValue isEqualToString:@"DL1ABC/P"] &&
                      [qsoControl(qw6, @"FREQ").stringValue isEqualToString:@"7.0325"] &&
                      [qsoControl(qw6, @"SIG").stringValue isEqualToString:@"GMA"] &&
                      [qsoControl(qw6, @"SIG_INFO").stringValue isEqualToString:@"DA/NI-001"],
                  "a GMA spot from Spothole copied to New QSO");
            if (qw6) {
                qsoControl(qw6, @"CALL").stringValue = @"";
                qsoControl(qw6, @"SIG").stringValue = @"";
                qsoControl(qw6, @"SIG_INFO").stringValue = @"";
                [qw6 orderOut:nil];
            }
        }
        // ClubsOTA's board (fixture): its own spots and POTA's, a QRT one left out; MHz shown as kHz, the club in the comments.
        [programPop selectItemWithTitle:@"ClubsOTA"];
        [programPop sendAction:programPop.action to:programPop.target];
        waitUntil([&] { return [spt.dataSource numberOfRowsInTableView:spt] == 2; });
        NSInteger club = -1, pota = -1;
        for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r) {
            if ([cell(spt, r, @"1") isEqualToString:@"K9COT"]) club = r;
            if ([cell(spt, r, @"1") isEqualToString:@"AA4SS"]) pota = r;
        }
        CHECK([spt.dataSource numberOfRowsInTableView:spt] == 2 && club >= 0 && pota >= 0 && [cell(spt, club, @"2") isEqualToString:@"7038.5"] &&
                  [cell(spt, club, @"4") isEqualToString:@"US-1234"] && [cell(spt, club, @"6") isEqualToString:@"US-WI · ClubsOTA"] &&
                  [cell(spt, club, @"9") isEqualToString:@"QRV for the club · club: Badger Parks Club"] &&
                  [cell(spt, pota, @"2") isEqualToString:@"14074"] && [cell(spt, pota, @"0") isEqualToString:@"16:48"] &&
                  [labelWithLines(spw.contentView, 4) containsString:@"from ClubsOTA's board"] &&
                  [labelWithLines(spw.contentView, 4) containsString:@"Parks on the Air®"] &&
                  [@(::ini().c_str()) containsString:@"spotsProgram=CLUBSOTA"],
              "ClubsOTA spots: %ld rows; %s", (long)[spt.dataSource numberOfRowsInTableView:spt], labelWithLines(spw.contentView, 4).UTF8String);
        if (club >= 0) {
            [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)club] byExtendingSelection:NO];
            [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
            pump(0.3);
            NSWindow *qw7 = qsoWindow();
            CHECK(qw7 && [qsoControl(qw7, @"CALL").stringValue isEqualToString:@"K9COT"] &&
                      [qsoControl(qw7, @"FREQ").stringValue isEqualToString:@"7.0385"],
                  "a ClubsOTA spot copied to New QSO");
            if (qw7) {
                qsoControl(qw7, @"CALL").stringValue = @"";
                qsoControl(qw7, @"SIG").stringValue = @"";
                qsoControl(qw7, @"SIG_INFO").stringValue = @"";
                qsoControl(qw7, @"POTA_REF").stringValue = @"";
                [qw7 orderOut:nil];
            }
        }
        if (spw) {
            [spw.contentView layoutSubtreeIfNeeded];
            snapshot(spw, "spots-clubsota");
        }
        [programPop selectItemWithTitle:@"POTA"];
        [programPop sendAction:programPop.action to:programPop.target];
        waitUntil([&] { return [spt.dataSource numberOfRowsInTableView:spt] == 3; });

        // A change of program while a fetch is in flight: the answer for the program left is dropped, and the one chosen is fetched
        // and shown. (The fixtures answer on the main queue, after the turn that asked.)
        auto refsAre = [&](bool wwff, NSInteger count) {  // `count` rows, every reference WWFF's (KFF-5255) or none, and nothing fetching
            NSInteger rows = [spt.dataSource numberOfRowsInTableView:spt];
            bool all = rows == count;
            for (NSInteger r = 0; all && r < rows; ++r) all = ([cell(spt, r, @"4") rangeOfString:@"FF-"].location != NSNotFound) == wwff;
            return all && ![labelWithLines(spw.contentView, 4) containsString:@"Fetching"];
        };
        NSButton *refresh = findButton(spw.contentView, @"Refresh");
        [refresh sendAction:refresh.action to:refresh.target];  // POTA asked
        [programPop selectItemWithTitle:@"WWFF"];
        [programPop sendAction:programPop.action to:programPop.target];
        bool wwffShown = waitUntil([&] { return refsAre(true, 2); }, 5);
        pump(0.3);  // and stays so: nothing else is asked
        CHECK(wwffShown && refsAre(true, 2), "Spots: WWFF chosen while POTA's spots were being fetched: WWFF's spots, not POTA's (%ld rows, %s): %s",
              (long)[spt.dataSource numberOfRowsInTableView:spt], cell(spt, 0, @"4").UTF8String, labelWithLines(spw.contentView, 4).UTF8String);
        [programPop selectItemWithTitle:@"ClubsOTA"];
        [programPop sendAction:programPop.action to:programPop.target];  // ClubsOTA asked
        [programPop selectItemWithTitle:@"POTA"];
        [programPop sendAction:programPop.action to:programPop.target];
        bool potaBack = waitUntil([&] { return refsAre(false, 3); }, 5);
        pump(0.3);
        CHECK(potaBack && refsAre(false, 3), "Spots: POTA chosen while ClubsOTA's board was being fetched: POTA's spots, fetched (%ld rows): %s",
              (long)[spt.dataSource numberOfRowsInTableView:spt], labelWithLines(spw.contentView, 4).UTF8String);

        // Another log made active: the header names the log the Worked column is worked out from, the one active now.
        const intptr_t wasBuffer = H.bufferId;
        const std::string wasPath = H.path;
        H.bufferId = wasBuffer + 13;
        H.path = "/tmp/other-hunt.adi";
        notify(NPPN_BUFFERACTIVATED);
        bool named = waitUntil([&] { return labelContaining(spw.contentView, @"other-hunt.adi") != nil; }, 5);
        CHECK(named, "Spots: another log active, the header names it (%s)",
              (labelContaining(spw.contentView, @"Log: ") ?: @"no Log line").UTF8String);
        H.bufferId = wasBuffer;
        H.path = wasPath;
        notify(NPPN_BUFFERACTIVATED);
        waitUntil([&] { return labelContaining(spw.contentView, @"other-hunt.adi") == nil; }, 5);
        [spw orderOut:nil];
        if (qw4) [qw4 orderOut:nil];
    }
}

}  // namespace activationsspots
