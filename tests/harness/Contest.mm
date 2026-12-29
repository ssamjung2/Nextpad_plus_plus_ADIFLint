// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Contest's checks: the Contest window, from New QSO's Contest... button; Field Day's exchange, its dupes and its bands; serial
// numbers counting up; no contest fields after Stop; a contest known by its rules (CQ WW SSB: the zone sent and asked for, once per
// band, its bands).

#import "Harness.h"
#import "Parts.h"

namespace contest {

#pragma mark - Field Day, serial numbers and CQ WW

void fieldDay() {
    H.doc = "fd\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    H.path = std::string(tmp.UTF8String) + "/fieldday.adi";
    H.openFiles.clear();
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("New QSO...");
    NSWindow *qwc = qsoWindow();
    CHECK(qwc && findButton(panelView(qwc), @"Contest…") != nil, "New QSO has a Contest button");
    [findButton(panelView(qwc), @"Contest…") performClick:nil];
    NSWindow *cwin = windowTitled(@"Contest");
    CHECK(cwin.visible, "the Contest window opens");
    NSMutableArray *cfields = [NSMutableArray array];
    collect(cwin.contentView, NSTextField.class, cfields);
    NSTextField *sent = nil, *cid = nil;
    for (NSTextField *f in cfields) {
        if ([f.placeholderString hasPrefix:@"e.g. 1D"]) sent = f;
        if ([f.placeholderString hasPrefix:@"e.g. CQ-WPX"]) cid = f;
    }
    NSPopUpButton *preset = findPopupWith(cwin.contentView, @"Winter Field Day");
    [preset selectItemAtIndex:0];
    [preset sendAction:preset.action to:preset.target];
    sent.stringValue = @"1d";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sent];
    CHECK(!findButton(cwin.contentView, @"Start").enabled && [labelWithLines(cwin.contentView, 4) containsString:@"class and section"],
          "Start waits for a whole exchange: %s", labelWithLines(cwin.contentView, 4).UTF8String);
    sent.stringValue = @"1D IL";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sent];
    [findButton(cwin.contentView, @"Start") performClick:nil];
    pump(0.3);
    qwc = qsoWindow();
    CHECK(qsoControl(qwc, @"CLASS") && qsoControl(qwc, @"ARRL_SECT"), "New QSO asks for CLASS and ARRL_SECT");
    auto logOne = [&](NSString *call, NSString *band, NSString *mode, NSString *cls, NSString *sect) {
        qsoControl(qwc, @"CALL").stringValue = call;
        qsoControl(qwc, @"BAND").stringValue = band;
        qsoControl(qwc, @"MODE").stringValue = mode;
        if (cls) qsoControl(qwc, @"CLASS").stringValue = cls;
        if (sect) qsoControl(qwc, @"ARRL_SECT").stringValue = sect;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwc, @"CALL")];
        pump(0.3);
        std::string summary = ((NSTextField *)viewWithIdentifier(panelView(qwc), @"qso.verdict")).stringValue.UTF8String;  // the line under the call
        [findButton(panelView(qwc), @"Log QSO") performClick:nil];
        pump(0.3);
        return summary;
    };
    logOne(@"K1ABC", @"20m", @"SSB", @"3a", @"ema");
    CHECK(H.doc.find("<CONTEST_ID:14>ARRL-FIELD-DAY") != std::string::npos && H.doc.find("<STX_STRING:5>1D IL") != std::string::npos &&
              H.doc.find("<SRX_STRING:6>3A EMA") != std::string::npos && H.doc.find("<MY_ARRL_SECT:2>IL") != std::string::npos &&
              H.doc.find("<CLASS:2>3A") != std::string::npos,
          "a Field Day QSO:\n%s", H.doc.c_str());
    logOne(@"G4XYZ", @"20m", @"CW", @"1A", @"DX");
    CHECK(H.doc.find("<SRX_STRING:5>1A DX") != std::string::npos && H.doc.find("<ARRL_SECT:2>DX") == std::string::npos,
          "DX goes into SRX_STRING, not ARRL_SECT");
    std::string dupSummary = logOne(@"K1ABC", @"20m", @"FM", @"3A", @"EMA");
    CHECK(dupSummary.find("already in the contest on 20m Phone") != std::string::npos, "FM after SSB is a Field Day dupe: %s",
          dupSummary.c_str());
    qsoControl(qwc, @"CALL").stringValue = @"W9XY";
    qsoControl(qwc, @"BAND").stringValue = @"30m";
    qsoControl(qwc, @"MODE").stringValue = @"FT8";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwc, @"CALL")];
    pump(0.3);
    std::string bandRule = summaryLabel(panelView(qwc)).stringValue.UTF8String;
    CHECK(bandRule.find("not 30m") != std::string::npos, "New QSO warns of a band Field Day doesn't count: %s", bandRule.c_str());
    std::string hl;
    CHECK(noErrors(&hl), "the Field Day log is clean: %s", hl.c_str());
    if (cwin) {
        [cwin.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(cwin.contentView) == 0, "Contest does not overlap");
        snapshot(cwin, "contest");
    }
    if (qwc) {
        [panelView(qwc) layoutSubtreeIfNeeded];
        CHECK(overlaps(panelView(qwc)) == 0, "New QSO with contest rows does not overlap (%d)", overlaps(panelView(qwc)));
    }
    // Serial numbers count up.
    [findButton(cwin.contentView, @"Stop") performClick:nil];
    [preset selectItemAtIndex:2];
    [preset sendAction:preset.action to:preset.target];
    cid.stringValue = @"CQ-WPX-SSB";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:cid];
    [findButton(cwin.contentView, @"Start") performClick:nil];
    pump(0.3);
    qwc = qsoWindow();
    CHECK(qsoControl(qwc, @"SRX") != nil, "serials: New QSO asks for SRX");
    qsoControl(qwc, @"SRX").stringValue = @"15";
    logOne(@"W2AA", @"40m", @"SSB", nil, nil);
    qsoControl(qwc, @"SRX").stringValue = @"22";
    logOne(@"W3BB", @"40m", @"SSB", nil, nil);
    size_t w2 = H.doc.find("<CALL:4>W2AA"), w3 = H.doc.find("<CALL:4>W3BB");
    auto recordAt = [&](size_t at) { return at == std::string::npos ? std::string() : H.doc.substr(at, H.doc.find("<EOR>", at) - at); };
    CHECK(recordAt(w2).find("<CONTEST_ID:10>CQ-WPX-SSB") != std::string::npos && recordAt(w2).find("<SRX:2>15") != std::string::npos &&
              recordAt(w2).find("<STX:1>1") != std::string::npos && recordAt(w3).find("<STX:1>2") != std::string::npos,
          "serials 1 and 2:\n%s", H.doc.c_str());
    [findButton(cwin.contentView, @"Stop") performClick:nil];
    pump(0.2);
    logOne(@"W4CC", @"40m", @"SSB", nil, nil);
    size_t w4 = H.doc.find("<CALL:4>W4CC");
    CHECK(w4 != std::string::npos && H.doc.find("CONTEST_ID", w4) == std::string::npos && H.doc.find("<STX:", w4) == std::string::npos,
          "after Stop, QSOs carry no contest fields:\n%s", w4 == std::string::npos ? "" : H.doc.substr(w4).c_str());
    {  // A contest known by its rules: CQ WW SSB. Your zone sent; theirs asked for; once per band; its bands.
        NSInteger ww = [preset indexOfItemWithRepresentedObject:@"CQ-WW-SSB"];
        [preset selectItemAtIndex:ww];
        [preset sendAction:preset.action to:preset.target];
        NSTextField *sentF = (NSTextField *)viewWithIdentifier(cwin.contentView, @"contest.sent");
        NSTextField *rulesF = (NSTextField *)viewWithIdentifier(cwin.contentView, @"contest.rules");
        sentF.stringValue = @"41";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sentF];
        bool refused = !findButton(cwin.contentView, @"Start").enabled;
        sentF.stringValue = @"4";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sentF];
        CHECK(ww > 3 && refused && [sentF.placeholderString isEqualToString:@"e.g. 4"] &&
                  [rulesF.stringValue containsString:@"Rules: cqww.com/rules"] &&
                  [labelWithLines(cwin.contentView, 4) containsString:@"New QSO asks for CQZ and writes CONTEST_ID CQ-WW-SSB"],
              "CQ WW SSB in the Contest window: a zone of 41 refused; %s | %s", labelWithLines(cwin.contentView, 4).UTF8String,
              rulesF.stringValue.UTF8String);
        [cwin.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(cwin.contentView) == 0, "Contest with a defined contest does not overlap");
        snapshot(cwin, "contest-cqww");
        [findButton(cwin.contentView, @"Start") performClick:nil];
        pump(0.3);
        qwc = qsoWindow();
        CHECK(qsoControl(qwc, @"CQZ") != nil, "CQ WW: New QSO asks for CQZ");
        qsoControl(qwc, @"CQZ").stringValue = @"14";
        logOne(@"DL1ABC", @"20m", @"SSB", nil, nil);
        size_t dl = H.doc.find("<CALL:6>DL1ABC");
        std::string rec = dl == std::string::npos ? "" : H.doc.substr(dl, H.doc.find("<EOR>", dl) - dl);
        CHECK(rec.find("<CONTEST_ID:9>CQ-WW-SSB") != std::string::npos && rec.find("<MY_CQ_ZONE:1>4") != std::string::npos &&
                  rec.find("<STX_STRING:1>4") != std::string::npos && rec.find("<CQZ:2>14") != std::string::npos &&
                  rec.find("<SRX_STRING:2>14") != std::string::npos,
              "a CQ WW QSO: %s", rec.c_str());
        qsoControl(qwc, @"CQZ").stringValue = @"14";
        std::string again = logOne(@"DL1ABC", @"20m", @"SSB", nil, nil);
        CHECK(again.find("already in the contest on 20m Phone") != std::string::npos && again.find("once per band") != std::string::npos,
              "the same station on the same band: %s", again.c_str());
        qsoControl(qwc, @"CALL").stringValue = @"G4XYZ";
        qsoControl(qwc, @"BAND").stringValue = @"30m";
        qsoControl(qwc, @"CQZ").stringValue = @"14";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwc, @"CALL")];
        pump(0.3);
        waitUntil([&] { return [summaryLabel(panelView(qwc)).stringValue containsString:@"doesn't count 30m"]; });
        std::string thirty = summaryLabel(panelView(qwc)).stringValue.UTF8String;
        CHECK(thirty.find("doesn't count 30m") != std::string::npos, "CQ WW: 30 m isn't one of its bands: %s", thirty.c_str());
        [findButton(cwin.contentView, @"Stop") performClick:nil];
        pump(0.2);
    }
    [cwin orderOut:nil];
    [findButton(panelView(qsoWindow()), @"Close") performClick:nil];  // in the console's activation layout, left in force: its frame closed
}

}  // namespace contest
