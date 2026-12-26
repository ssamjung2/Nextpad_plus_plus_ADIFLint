// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Spots' checks: POTA's and WWFF's spots listed together, the selection kept through a refresh, a site that doesn't answer, a
// spot used in New QSO (its fields, its lookup line, its program's reference); the hunt (its ticks, Needed, kept in the settings),
// the band strip, the mode, the Needed column; the header naming the active log.
//
// Never:    the network: the lookup fixtures answer (ADIFLINT_FAKE_LOOKUP_DIR; one check points it at a copy in the run's folder,
//           then back).

#import "Harness.h"
#import "Parts.h"

namespace activationsspots {

static NSInteger rowsOf(NSTableView *t) { return t ? [t.dataSource numberOfRowsInTableView:t] : -1; }

static NSInteger rowOf(NSTableView *t, NSString *call) {
    for (NSInteger r = 0; r < rowsOf(t); ++r)
        if ([cell(t, r, @"1") isEqualToString:call]) return r;
    return -1;
}

static std::string neededOf(NSTableView *t, NSString *call) {  // its Needed column ("NEW park", "today")
    NSInteger r = rowOf(t, call);
    return r < 0 ? "" : cell(t, r, @"5").UTF8String;
}

static void tick(NSButton *box, bool on) {
    if (!box) return;
    box.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [box sendAction:box.action to:box.target];
    pump(0.1);
}

static void segment(NSSegmentedControl *c, NSInteger i) {
    if (!c) return;
    c.selectedSegment = i;
    [c sendAction:c.action to:c.target];
    pump(0.1);
}

#pragma mark - Spots and the hunt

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

    // POTA's and WWFF's spots (fixtures), nothing ticked: every one, the malformed spot dropped; one fills New QSO.
    openPanel(@"spots");
    NSWindow *spw = windowTitled(@"Spots");
    NSTableView *spt = spw ? findTable(spw.contentView) : nil;
    waitUntil([&] { return !spt || rowsOf(spt) >= 5; });
    CHECK(spt && rowsOf(spt) == 5, "5 usable spots, POTA's 3 and WWFF's 2 (%ld)", (long)rowsOf(spt));
    if (spt) {
        NSInteger wg = rowOf(spt, @"WG0Y");
        CHECK(wg >= 0 && [cell(spt, wg, @"4") hasPrefix:@"US-12593"] && [cell(spt, wg, @"2") isEqualToString:@"14059.1"] &&
                  [cell(spt, wg, @"3") isEqualToString:@"CW"] && [cell(spt, wg, @"8") isEqualToString:@"POTA"],
              "WG0Y spot row: %s", wg >= 0 ? cell(spt, wg, @"4").UTF8String : "none");
        {  // Distance from the parks' own places (pota.app's latitude and longitude, spots.wwff.co's), not the country's centre (≈):
           // a home grid for it from a QSO's MY_GRIDSQUARE, the log put back after.
            const std::string was = H.doc;
            H.doc += "<QSO_DATE:8>20200101 <TIME_ON:4>1200 <CALL:4>N0GR <BAND:3>20m <MODE:2>CW <MY_GRIDSQUARE:6>EN52wa <EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            auto km = [&](NSString *call) {
                NSInteger r = rowOf(spt, call);
                return r >= 0 ? cell(spt, r, @"6") : @"";
            };
            waitUntil([&] { return km(@"WG0Y").length > 0; }, 5);
            NSString *wgKm = km(@"WG0Y"), *mtoKm = km(@"K3MTO");
            H.doc = was;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
            waitUntil([&] { return km(@"WG0Y").length == 0; }, 5);
            CHECK(wgKm.length && mtoKm.length && ![wgKm hasPrefix:@"\u2248"] && ![mtoKm hasPrefix:@"\u2248"] &&
                      ![wgKm isEqualToString:mtoKm],
                  "the parks' own places: WG0Y %s, K3MTO %s", wgKm.UTF8String, mtoKm.UTF8String);
        }
        [spw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(spw.contentView) == 0, "Spots controls do not overlap (%d)", overlaps(spw.contentView));
        snapshot(spw, "pota-spots");
        [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)wg] byExtendingSelection:NO];
        // A refresh that brings a newer spot keeps WG0Y selected (the rows move); spots.wwff.co not answering, WWFF's spots stay
        // and the status says so.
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
        CHECK(rowsOf(spt) == 6 && spt.selectedRow >= 0 && [cell(spt, spt.selectedRow, @"1") isEqualToString:@"WG0Y"] &&
                  rowOf(spt, @"N9NEW") >= 0 && rowOf(spt, @"K3MTO") >= 0,
              "refresh keeps WG0Y selected (%ld of %ld)", (long)spt.selectedRow, (long)rowsOf(spt));
        CHECK([labelWithLines(spw.contentView, 4) containsString:@"spots.wwff.co did not answer"],
              "a site that doesn't answer is named: %s", labelWithLines(spw.contentView, 4).UTF8String);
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
        // The band strip: a segment each band, with its count; one chosen shows only it.
        NSSegmentedControl *bands = (NSSegmentedControl *)viewWithIdentifier(spw.contentView, @"spots.bands");
        NSInteger forty = -1;
        for (NSInteger i = 0; bands && i < bands.segmentCount; ++i)
            if ([[bands labelForSegment:i] hasPrefix:@"40m "]) forty = i;
        CHECK(bands && [[bands labelForSegment:0] hasPrefix:@"All ("] && forty > 0 &&
                  [[bands labelForSegment:forty] isEqualToString:@"40m (2)"],
              "the band strip: All, then each band with its count (40m: %s)",
              forty > 0 ? [bands labelForSegment:forty].UTF8String : "none");
        if (forty > 0) segment(bands, forty);
        bool fortyOnly = rowsOf(spt) == 2;
        for (NSInteger r = 0; r < rowsOf(spt); ++r)
            fortyOnly = fortyOnly && ([cell(spt, r, @"1") isEqualToString:@"K1AE"] || [cell(spt, r, @"1") isEqualToString:@"VE3XYZ"]);
        CHECK(fortyOnly, "40m chosen: K1AE and VE3XYZ only (%ld)", (long)rowsOf(spt));
        segment(bands, 0);
        // The station just logged shows as worked today; a park not in any log is needed.
        [findButton(spw.contentView, @"Refresh") performClick:nil];
        waitUntil([&] { return rowsOf(spt) == 5; });  // the fixtures' 5, where the 6 before showed
        CHECK(rowsOf(spt) == 5 && neededOf(spt, @"WG0Y") == "today" && neededOf(spt, @"K1AE").rfind("NEW", 0) == 0,
              "Needed column: WG0Y %s, K1AE %s (%ld rows)", neededOf(spt, @"WG0Y").c_str(), neededOf(spt, @"K1AE").c_str(),
              (long)rowsOf(spt));
        // The hunt: WWFF ticked alone, WWFF's activators only, kept in the settings.
        NSButton *wwffTick = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.wwff"),
                 *potaTick = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.pota"),
                 *p2pTick = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.p2p");
        CHECK(wwffTick && potaTick && p2pTick && !p2pTick.enabled, "the hunt's ticks; Park-to-Park only while an activation runs");
        tick(wwffTick, true);
        NSInteger k3 = rowOf(spt, @"K3MTO");
        bool allWwff = rowsOf(spt) == 2;
        for (NSInteger r = 0; r < rowsOf(spt); ++r) allWwff = allWwff && [cell(spt, r, @"8") isEqualToString:@"WWFF"];
        CHECK(allWwff && k3 >= 0 && [cell(spt, k3, @"4") hasPrefix:@"KFF-5255"] && [cell(spt, k3, @"2") isEqualToString:@"14025"] &&
                  [cell(spt, k3, @"5") hasPrefix:@"NEW"] && iniValue("huntTicks") == "WWFF",
              "WWFF ticked: WWFF's spots, %ld rows; huntTicks=%s", (long)rowsOf(spt), iniValue("huntTicks").c_str());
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
        // POTA ticked too: both; Needed only leaves out the station worked today, Needed first puts it last.
        tick(potaTick, true);
        CHECK(rowsOf(spt) == 5 && iniValue("huntTicks") == "POTA,WWFF", "POTA and WWFF ticked: %ld rows; huntTicks=%s", (long)rowsOf(spt),
              iniValue("huntTicks").c_str());
        NSSegmentedControl *needed = (NSSegmentedControl *)viewWithIdentifier(spw.contentView, @"spots.hunt.needed");
        segment(needed, 2);
        CHECK(rowsOf(spt) == 4 && rowOf(spt, @"WG0Y") < 0 && iniValue("huntNeeded") == "only",
              "Needed only: WG0Y (worked today) left out, %ld rows; huntNeeded=%s", (long)rowsOf(spt), iniValue("huntNeeded").c_str());
        segment(needed, 1);
        CHECK(rowsOf(spt) == 5 && rowOf(spt, @"WG0Y") == 4 && iniValue("huntNeeded") == "first",
              "Needed first: WG0Y last (row %ld)", (long)rowOf(spt, @"WG0Y"));
        segment(needed, 0);
        // The mode: CW only.
        NSPopUpButton *mode = (NSPopUpButton *)viewWithIdentifier(spw.contentView, @"spots.mode");
        [mode selectItemWithTitle:@"CW"];
        [mode sendAction:mode.action to:mode.target];
        pump(0.1);
        bool cwOnly = rowsOf(spt) == 3;
        for (NSInteger r = 0; r < rowsOf(spt); ++r) cwOnly = cwOnly && [cell(spt, r, @"3") isEqualToString:@"CW"];
        CHECK(cwOnly, "CW chosen: the CW spots only (%ld)", (long)rowsOf(spt));
        [mode selectItemAtIndex:0];
        [mode sendAction:mode.action to:mode.target];
        // Nothing ticked: every spot again.
        tick(potaTick, false);
        tick(wwffTick, false);
        CHECK(rowsOf(spt) == 5 && iniValue("huntTicks").empty(), "nothing ticked: every spot (%ld)", (long)rowsOf(spt));
        CHECK([labelWithLines(spw.contentView, 4) containsString:@"from pota.app, spots.wwff.co and the spot sources turned on"],
              "the status names the sources: %s", labelWithLines(spw.contentView, 4).UTF8String);
        if (spw) {
            [spw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(spw.contentView) == 0, "Spots with the hunt's controls does not overlap (%d)", overlaps(spw.contentView));
        }

        // Another log made active: the header names the log the Needed column is worked out from, the one active now.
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
        [spw performClose:nil];  // closed, not only ordered out: the panel stops wanting the spot feeds (its host tells it)
        pump(0.2);
        if (qw4) [qw4 orderOut:nil];
    }
}

}  // namespace activationsspots
