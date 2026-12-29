// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// New QSO's checks: logging (the required fields, the same contact again, a new log's header); choosing its fields (New QSO Fields);
// the call looked up as it is typed (Look up's menu, the facts in QSO Details, the Static Map, empty fields filled from the prefix);
// a callbook's answer that comes after Log QSO; and its spot boxes through a burst of spot changes, measured.
//
// Needs:    the document as the Editor's checks leave it (its last record's band), and the features log as Enrich Log's country
//           data leaves it (the parts' `after`, main.mm).
// Never:    the network (the lookup fixtures' stand-in QRZ.com); the Keychain (test mode keeps the accounts in memory).

#import "Harness.h"
#import "Parts.h"

#include <mach/mach_time.h>
#include <mutex>

namespace newqso {

static NSWindow *qw;  // New QSO, as logging() opened it

#pragma mark - Logging

void logging() {
    run("New QSO...");
    qw = qsoWindow();
    CHECK(qw != nil, "New QSO window created");
    if (qw) {
        [qw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(qw.contentView) == 0, "New QSO controls do not overlap (%d overlaps)", overlaps(qw.contentView));
        snapshot(qw, "new-qso");
        {  // The form: CALL the panel's width, just under the station's row while its fields are folded; the triangle opens them.
            NSTextField *c = qsoControl(qw, @"CALL");
            NSView *row = viewWithIdentifier(qw.contentView, @"qso.station"), *fields = viewWithIdentifier(qw.contentView, @"qso.station.fields");
            auto top = [](NSView *v) { return NSMaxY([v convertRect:v.bounds toView:nil]); };
            auto bottom = [](NSView *v) { return NSMinY([v convertRect:v.bounds toView:nil]); };
            const CGFloat gap = bottom(row) - top(c), wide = NSWidth(c.frame) / NSWidth(qw.contentView.frame);
            CHECK(fields.hidden && gap > 0 && gap < 45 && wide > 0.85, "the call the panel's width (%.2f), %.0f points under the station", wide, gap);
            NSButton *open = (NSButton *)viewWithIdentifier(qw.contentView, @"qso.fold.station");
            if (!open.hidden) {
                [open performClick:nil];
                [qw.contentView layoutSubtreeIfNeeded];
                const bool shown = !fields.hidden && overlaps(qw.contentView) == 0 && ::ini().find("qsoFoldsOpen=station") != std::string::npos;
                [open performClick:nil];
                CHECK(shown && fields.hidden, "the station's fields open and fold by their triangle, and stay as left");
            }
        }
        NSTextField *call = qsoControl(qw, @"CALL"), *band = qsoControl(qw, @"BAND"), *freq = qsoControl(qw, @"FREQ");
        NSTextField *date = qsoControl(qw, @"QSO_DATE"), *rst = qsoControl(qw, @"RST_SENT");
        CHECK(call && band && freq && date && rst, "core rows present");
        CHECK(call.stringValue.length == 0, "CALL starts empty");
        CHECK([band.stringValue isEqualToString:@"40m"], "BAND carried from the last record: %s", band.stringValue.UTF8String);
        CHECK([band isKindOfClass:NSComboBox.class], "BAND is a combo box");
        CHECK([date.stringValue isEqualToString:@(utcDate().c_str())] && !date.editable, "QSO_DATE is today's UTC date, filled at logging");
        NSButton *logButton = findButton(qw.contentView, @"Log QSO");
        CHECK(logButton != nil && [logButton.keyEquivalent isEqualToString:@"\r"], "Log QSO is the Return button");

        // Required fields block logging.
        std::string before = H.doc;
        [logButton performClick:nil];
        CHECK(H.doc == before, "nothing logged without CALL and MODE");
        CHECK([summaryLabel(qw.contentView).stringValue containsString:@"Still needed: Call"] && band.superview && call.layer.borderWidth > 0,
              "the line over Log QSO names what is missing, and its field is edged: %s", summaryLabel(qw.contentView).stringValue.UTF8String);

        call.stringValue = @"n0call";
        freq.stringValue = @"7.074";
        qsoControl(qw, @"MODE").stringValue = @"CW";
        [logButton performClick:nil];
        pump(0.2);
        CHECK([band.stringValue isEqualToString:@"40m"], "BAND follows FREQ");
        size_t rec = H.doc.find("<CALL:6>N0CALL");
        CHECK(rec != std::string::npos, "logged with an upper-case call and its length:\n%s", H.doc.c_str());
        CHECK(H.doc.find("<FREQ:5>7.074") != std::string::npos &&
                  H.doc.find("<MODE:2>CW <RST_SENT:3>599 <RST_RCVD:3>599 <EOR>\n", rec) != std::string::npos,
              "fields and <EOR> appended:\n%s", H.doc.substr(rec == std::string::npos ? 0 : rec).c_str());
        CHECK(H.doc.find("<QSO_DATE:8>" + utcDate(), rec) != std::string::npos, "logged with the UTC date");
        CHECK(H.pos == (intptr_t)rec, "caret on the new record");
        CHECK([summaryLabel(qw.contentView).stringValue hasPrefix:@"Logged N0CALL as record 3"], "summary: %s",
              summaryLabel(qw.contentView).stringValue.UTF8String);
        CHECK(call.stringValue.length == 0 && [freq.stringValue isEqualToString:@"7.074"], "CALL cleared, FREQ kept");
        CHECK([rst.stringValue isEqualToString:@"599"], "RST reset to the CW default: %s", rst.stringValue.UTF8String);

        // The same contact again is logged, with a warning.
        call.stringValue = @"N0CALL";
        [logButton performClick:nil];
        pump(0.2);
        CHECK([summaryLabel(qw.contentView).stringValue containsString:@"already in this log"], "duplicate warned: %s",
              summaryLabel(qw.contentView).stringValue.UTF8String);

        // A brand-new empty document gets a header first.
        H.doc.clear();
        H.pos = 0;
        H.path = "/tmp/new.txt";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        run("New QSO...");
        call = qsoControl(qw, @"CALL");
        call.stringValue = @"W1AW";
        qsoControl(qw, @"BAND").stringValue = @"20m";
        qsoControl(qw, @"MODE").stringValue = @"SSB";
        [findButton(qw.contentView, @"Log QSO") performClick:nil];
        pump(0.2);
        CHECK(H.doc.rfind("ADIF log created with ADIF Lint\n<ADIF_VER:5>3.1.8\n<PROGRAMID:9>ADIF Lint\n", 0) == 0 &&
                  H.doc.find("<EOH>\n\n<CALL:4>W1AW ") != std::string::npos,
              "new log with a header:\n%s", H.doc.c_str());
        CHECK(H.doc.find("<RST_SENT:2>59 ") != std::string::npos, "SSB report defaults to 59");

        {
            std::string hl;
            CHECK(noWarnings(&hl), "new log lints clean: %s", hl.c_str());
        }
    }
}

#pragma mark - Choosing its fields

void fields() {
    if (qw) {
        H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:5>K1ABC <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m "
                "<MODE:3>SSB <STATION_CALLSIGN:4>KW9D <MY_SIG_INFO:7>US-7929 <EOR>\n";
        H.path = "/tmp/pota.adi";
        H.pos = (intptr_t)H.doc.size();
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        run("New QSO...");
        std::vector<std::string> names = qsoRowNames(qw);
        CHECK(contains(names, "MY_SIG_INFO") && contains(names, "RST_RCVD"), "automatic: the log's fields plus the core ones");
        [findButton(qw.contentView, @"Fields…") performClick:nil];
        NSWindow *fw = windowTitled(@"New QSO Fields");
        CHECK(fw != nil, "New QSO Fields window opened");
        if (fw) {
            [fw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(fw.contentView) == 0, "Fields controls do not overlap (%d overlaps)", overlaps(fw.contentView));
            snapshot(fw, "qso-fields-all");
            NSTableView *ft = findTable(fw.contentView);
            CHECK([ft.dataSource numberOfRowsInTableView:ft] == (NSInteger)names.size(), "the list starts as the window's rows");
            auto selectRow = [&](NSString *name) {
                NSInteger r = tableRowNamed(ft, name);
                if (r >= 0) [ft selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
                return r;
            };
            NSButton *remove = findButton(fw.contentView, @"Remove");
            selectRow(@"CALL");
            CHECK(!remove.enabled, "CALL cannot be removed");
            for (NSString *n in @[ @"MY_SIG_INFO", @"STATION_CALLSIGN", @"RST_RCVD" ]) {
                selectRow(n);
                CHECK(remove.enabled, "%s can be removed", n.UTF8String);
                [remove performClick:nil];
            }
            selectRow(@"FREQ");
            [remove performClick:nil];
            selectRow(@"BAND");
            CHECK(!remove.enabled, "BAND stays when FREQ is gone");
            // Search the available fields, which carry brief descriptions.
            NSMutableArray *searches = [NSMutableArray array];
            collect(fw.contentView, NSSearchField.class, searches);
            NSSearchField *search = searches.firstObject;
            NSMutableArray *tables = [NSMutableArray array];
            collect(fw.contentView, NSTableView.class, tables);
            NSTableView *avail = tables.count > 1 ? tables[1] : nil;
            CHECK(search && avail, "search field and available list");
            auto availRows = [&]() {
                std::vector<std::string> v;
                NSInteger n = [avail.dataSource numberOfRowsInTableView:avail];
                for (NSInteger r = 0; r < n; ++r) {
                    NSView *nv = [avail.delegate tableView:avail viewForTableColumn:[avail tableColumnWithIdentifier:@"name"] row:r];
                    NSView *dv = [avail.delegate tableView:avail viewForTableColumn:[avail tableColumnWithIdentifier:@"brief"] row:r];
                    v.push_back(std::string(((NSTextField *)nv).stringValue.UTF8String) + " | " +
                                ((NSTextField *)dv).stringValue.UTF8String);
                }
                return v;
            };
            CHECK(availRows().size() > 100, "every addable field is listed (%zu)", availRows().size());
            auto setSearch = [&](NSString *q) {
                search.stringValue = q;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:search];
            };
            setSearch(@"park");
            std::vector<std::string> park = availRows();
            bool potaListed = false;
            for (const std::string &r : park)
                potaListed |=
                    r.rfind("POTA_REF | A comma-delimited list of one or more of the contacted station's POTA (Parks on the Air) reference(s)",
                            0) == 0;
            CHECK(potaListed, "search by description finds POTA_REF, with its description (%zu rows)", park.size());
            setSearch(@"sig_info");
            std::vector<std::string> sig = availRows();
            CHECK(!sig.empty() && sig[0].rfind("SIG_INFO | Information associated with the contacted station's activity", 0) == 0,
                  "SIG_INFO and its description: %s", sig.empty() ? "" : sig[0].c_str());
            NSView *typeCell = [avail.delegate tableView:avail viewForTableColumn:[avail tableColumnWithIdentifier:@"type"] row:0];
            CHECK([((NSTextField *)typeCell).stringValue isEqualToString:@"String"], "type shown");
            CHECK(((NSTextField *)typeCell).toolTip.length > 0, "full description on hover");
            setSearch(@"zzzz");
            CHECK(availRows().empty(), "no match, no rows");
            setSearch(@"sig_info");
            [avail selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            selectRow(@"RST_SENT");  // add after this one
            [findButton(fw.contentView, @"Add to New QSO") performClick:nil];
            CHECK(tableRowNamed(ft, @"SIG_INFO") == tableRowNamed(ft, @"RST_SENT") + 1, "added after the selected field");
            bool stillAvailable = false;
            for (const std::string &r : availRows()) stillAvailable |= r.rfind("SIG_INFO |", 0) == 0;
            CHECK(!stillAvailable, "an added field leaves the available list");
            NSInteger sigRow = selectRow(@"SIG_INFO");
            [findButton(fw.contentView, @"Move Up") performClick:nil];
            CHECK(tableRowNamed(ft, @"SIG_INFO") == sigRow - 1, "Move Up");
            snapshot(fw, "qso-fields");
            [findButton(fw.contentView, @"Save") performClick:nil];
            names = qsoRowNames(qw);
            CHECK(contains(names, "SIG_INFO") && !contains(names, "MY_SIG_INFO") && !contains(names, "RST_RCVD") &&
                      !contains(names, "FREQ"),
                  "the window shows the chosen fields");
            CHECK([labelWithLines(qw.contentView, 3) containsString:@"STATION_CALLSIGN KW9D"] &&
                      [labelWithLines(qw.contentView, 3) containsString:@"MY_SIG_INFO US-7929"],
                  "hidden station fields are listed: %s", labelWithLines(qw.contentView, 3).UTF8String);
            NSString *ini2 = @(::ini().c_str());
            CHECK([ini2 containsString:@"SIG_INFO"] && [ini2 containsString:@"qsoFields=CALL,"] && ![ini2 containsString:@"RST_RCVD"],
                  "the list is saved: %s", ini2.UTF8String);
            snapshot(qw, "new-qso-custom");

            qsoControl(qw, @"CALL").stringValue = @"n1abc";
            qsoControl(qw, @"MODE").stringValue = @"SSB";
            qsoControl(qw, @"SIG_INFO").stringValue = @"US-1234";
            [findButton(qw.contentView, @"Log QSO") performClick:nil];
            pump(0.2);
            size_t rec = H.doc.find("<CALL:5>N1ABC");
            CHECK(rec != std::string::npos && H.doc.find("<SIG_INFO:7>US-1234", rec) != std::string::npos &&
                      H.doc.find("<STATION_CALLSIGN:4>KW9D <MY_SIG_INFO:7>US-7929 <EOR>", rec) != std::string::npos,
                  "hidden station fields written:\n%s", H.doc.substr(rec == std::string::npos ? 0 : rec).c_str());

            // Back to the log's own fields.
            [findButton(qw.contentView, @"Fields…") performClick:nil];
            [findButton(fw.contentView, @"Use the Log's Fields") performClick:nil];
            names = qsoRowNames(qw);
            CHECK(contains(names, "MY_SIG_INFO") && contains(names, "SIG_INFO") && contains(names, "RST_RCVD"),
                  "automatic again: the last record's fields");
            ini2 = @(::ini().c_str());
            CHECK([ini2 containsString:@"qsoFields=\n"], "automatic is saved as an empty list");
        }
        [qw orderOut:nil];
    }
}

#pragma mark - Lookups as the call is typed

void lookups() {
    // Look up's menu (the default account, then Edit Settings); the call's facts (country, zones, distance and bearing, local time)
    // shown in QSO Details, not in New QSO; the Static Map; the empty fields filled from the prefix, and taken back with the call.
    run("New QSO...");
    NSWindow *qw = qsoWindow();
    if (qw) {
        NSStackView *row = lookupRow(qw);
        NSPopUpButton *pop = row ? (NSPopUpButton *)row.arrangedSubviews[1] : nil;
        CHECK(pop && [pop.titleOfSelectedItem isEqualToString:@"QRZ.com (default)"], "Look up starts with the default account");
        CHECK(pop.itemArray.count == 6 && pop.itemArray[4].isSeparatorItem &&
                  [[pop itemTitleAtIndex:5] isEqualToString:@"Edit Settings"],
              "Look up menu has a divider and Edit Settings");
        if (pop && pop.itemArray.count == 6) {
            [pop selectItemAtIndex:5];
            [pop sendAction:pop.action to:pop.target];
            pump(0.2);
            NSWindow *settings = settingsWindow();
            CHECK(settings.visible && pop.selectedItem.tag == 2, "Edit Settings opens settings and keeps the lookup source");
            [settings orderOut:nil];
        }
        qsoControl(qw, @"GRIDSQUARE").stringValue = @"JO62";
        qsoControl(qw, @"CALL").stringValue = @"DL2XYZ";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qw, @"CALL")];
        // The lookup's facts are QSO Details': New QSO links to it while it is closed (closed here: earlier checks opened it).
        for (NSWindow *w in [NSApp.windows copy])
            if ([w.title isEqualToString:@"QSO Details"] && w.visible) [w performClose:nil];
        pump(0.2);
        NSButton *detailsLink = (NSButton *)viewWithIdentifier(qw.contentView, @"qso.lookup.details");
        waitUntil([&] { return !detailsLink.hidden; });
        bool linked = detailsLink && !detailsLink.hidden && [detailsLink.title isEqualToString:@"View Contact Details"] &&
                      detailsLink.bezelStyle != NSBezelStyleInline;
        [detailsLink performClick:nil];
        pump(0.3);
        NSWindow *dw = windowTitled(@"QSO Details");
        waitUntil([&] { return lookupInfo(dw, @"qsodetails.facts").find("km") != std::string::npos; });
        std::string info = lookupInfo(dw, @"qsodetails.facts");
        CHECK(linked && dw.visible && detailsLink.hidden && lookupInfo(qw).find("Country") == std::string::npos &&
                  info.find("Country: FEDERAL REPUBLIC OF GERMANY \u00B7 EU \u00B7 CQ 14 \u00B7 ITU 28 \u00B7 DXCC 230") != std::string::npos &&
                  info.find("Distance: ") != std::string::npos && info.find(" km at ") != std::string::npos &&
                  info.find("(long path ") != std::string::npos && info.find("Local time: ") != std::string::npos &&
                  info.find("(UTC+1)") != std::string::npos,
              "the lookup's facts in QSO Details, not New QSO (View Contact Details %d, then hidden): %s", linked, info.c_str());
        NSFont *callFont = ((NSTextField *)viewWithIdentifier(panelView(dw), @"qsodetails.call")).font;
        CHECK(callFont.pointSize == 22 && (callFont.fontDescriptor.symbolicTraits & NSFontDescriptorTraitMonoSpace) &&
                  std::fabs([[callFont.fontDescriptor objectForKey:NSFontTraitsAttribute][NSFontWeightTrait] doubleValue] - NSFontWeightBold) < 0.01,
              "QSO Details' call in Title 1's size, emphasized (bold), monospaced: %g points, %s", callFont.pointSize, callFont.fontName.UTF8String);
        if (dw) {
            [dw setContentSize:NSMakeSize(420, 420)];
            snapshot(dw, "qso-details");
        }
        [dw performClose:nil];
        pump(0.2);
        {  // The Static Map: the contact at its grid, the way from your station (Your Station's grid) in its caption; Spot Info (its
           // card when the station is spotted) on at first, a click turning it off and another back on.
            NSMenuItem *show = nil;
            std::function<void(NSMenu *)> seekPanel = [&](NSMenu *m) {
                for (NSMenuItem *mi in m.itemArray) {
                    if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.contactmap"]) show = mi;
                    if (mi.submenu) seekPanel(mi.submenu);
                }
            };
            seekPanel(NSApp.mainMenu);
            if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
            pump(0.3);
            NSWindow *cm = windowTitled(@"Static Map");
            [cm setContentSize:NSMakeSize(520, 340)];
            [cm.contentView display];  // drawn: its caption is its tooltip
            snapshot(cm, "contact-map");
            NSString *caption = cm.contentView.toolTip ?: @"";
            NSButton *spotInfo = cm ? (NSButton *)viewWithIdentifier(cm.contentView, @"contactmap.spotinfo") : nil;
            bool infoOn = spotInfo.state == NSControlStateValueOn;
            [spotInfo performClick:nil];
            bool infoOff = spotInfo.state == NSControlStateValueOff;
            [spotInfo performClick:nil];
            CHECK(cm.visible && [caption hasPrefix:@"DL2XYZ  \u00B7  JO62  \u00B7  "] && [caption containsString:@" at "] && infoOn && infoOff,
                  "the Contact Map: %s; Spot Info on, then off (%d %d)", caption.UTF8String, infoOn, infoOff);
            [cm performClose:nil];
            pump(0.2);
        }
        CHECK([qsoControl(qw, @"DXCC").stringValue isEqualToString:@"230"] && [qsoControl(qw, @"CONT").stringValue isEqualToString:@"EU"],
              "empty fields filled from the prefix");
        [qw.contentView layoutSubtreeIfNeeded];
        [qw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(qw.contentView) == 0, "New QSO with the lookup row does not overlap (%d)", overlaps(qw.contentView));
        snapshot(qw, "new-qso-lookup");
        // Another call takes back what the lookup filled.
        qsoControl(qw, @"CALL").stringValue = @"";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qw, @"CALL")];
        pump(0.8);
        CHECK(qsoControl(qw, @"DXCC").stringValue.length == 0, "cleared with the call");
        qsoControl(qw, @"GRIDSQUARE").stringValue = @"";
        [qw orderOut:nil];
    }
}

#pragma mark - A callbook answer after Log QSO

// The answer is the logged contact's, so it fills nothing in the next one. The stand-in QRZ.com answers on the main queue's next
// turn: Log QSO pressed in the same turn as the lookup starts comes first.
void lateAnswer() {
    const std::string docWas = H.doc, pathWas = H.path;
    const intptr_t posWas = H.pos;
    H.doc = "log\n<ADIF_VER:5>3.1.8\n<EOH>\n"
            "<CALL:5>K1ABC <QSO_DATE:8>20261010 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <NAME:3>BOB <QTH:6>BOSTON <GRIDSQUARE:6>FN42aa <EOR>\n";
    H.path = std::string(tmp.UTF8String) + "/late-answer.adi";
    H.pos = (intptr_t)H.doc.size();
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("New QSO...");
    NSWindow *w = qsoWindow();
    NSStackView *row = w ? lookupRow(w) : nil;
    NSPopUpButton *pop = row.arrangedSubviews.count > 1 ? (NSPopUpButton *)row.arrangedSubviews[1] : nil;
    NSTextField *call = qsoControl(w, @"CALL"), *grid = qsoControl(w, @"GRIDSQUARE"), *name = qsoControl(w, @"NAME"), *qth = qsoControl(w, @"QTH");
    NSButton *logButton = w ? findButton(panelView(w), @"Log QSO") : nil;
    CHECK(pop && [pop indexOfItemWithTag:2] >= 0 && call && grid && name && qth && logButton,
          "New QSO with Look up, CALL, GRIDSQUARE, NAME, QTH and Log QSO");
    if (!pop || [pop indexOfItemWithTag:2] < 0 || !call || !grid || !name || !qth || !logButton) return;
    for (NSTextField *f in @[ grid, name, qth ]) f.stringValue = @"";
    call.stringValue = @"W0TEST";
    qsoControl(w, @"BAND").stringValue = @"20m";
    qsoControl(w, @"MODE").stringValue = @"CW";
    // QRZ.com chosen in Look up: W0TEST asked at once, its answer queued. Log QSO pressed before it comes.
    [pop selectItemAtIndex:[pop indexOfItemWithTag:2]];
    [pop sendAction:pop.action to:pop.target];
    [logButton performClick:nil];
    const bool logged = H.doc.find("<CALL:6>W0TEST") != std::string::npos;
    queuedAfter(0.3);
    std::string left;
    for (NSString *f in @[ @"GRIDSQUARE", @"NAME", @"QTH", @"STATE", @"CNTY", @"DXCC", @"CQZ", @"ITUZ", @"CONT", @"COUNTRY", @"LAT", @"LON",
                           @"DISTANCE" ])
        if (NSTextField *c = qsoControl(w, f); c.stringValue.length) left += std::string(" ") + f.UTF8String + "=" + c.stringValue.UTF8String;
    CHECK(logged && left.empty() && call.stringValue.length == 0,
          "W0TEST logged (%d) before QRZ.com answered: the answer fills none of the next contact's fields (%s)", logged,
          left.empty() ? "none" : left.c_str());
    // The same call typed again is looked up again: the callbook answers, and fills them.
    call.stringValue = @"W0TEST";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:call];
    waitUntil([&] { return [grid.stringValue isEqualToString:@"DM79ms"]; }, 5);
    CHECK([grid.stringValue isEqualToString:@"DM79ms"] && [name.stringValue isEqualToString:@"TEST STATION"],
          "W0TEST typed again after it was logged: looked up again, its grid and name filled (%s, %s)", grid.stringValue.UTF8String,
          name.stringValue.UTF8String);
    for (NSString *f in @[ @"CALL", @"GRIDSQUARE", @"NAME", @"QTH", @"STATE", @"CNTY", @"DXCC", @"CQZ", @"ITUZ", @"CONT", @"COUNTRY", @"LAT",
                           @"LON", @"DISTANCE" ])
        qsoControl(w, f).stringValue = @"";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:call];
    pump(0.8);
    [w orderOut:nil];
    H.doc = docWas, H.path = pathWas, H.pos = posWas;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
}

#pragma mark - The spot boxes through spot changes

namespace {
// The Keychain's credential reads on the main thread, and New QSO's spot boxes refreshed (each refresh, and its time), through the
// plugin's timing hook (Foundation/Signposts.h).
std::mutex gReadsLock;
int gMainReads = 0, gBoxes = 0;
uint64_t gBoxesTime = 0;
void readsHook(const char *name, const char *, uint64_t start, uint64_t end, bool main) {
    std::lock_guard<std::mutex> hold(gReadsLock);
    gMainReads += main && !std::strcmp(name, "savedCredential");
    if (!std::strcmp(name, "spotBoxes")) ++gBoxes, gBoxesTime += end - start;
}
using Hook = void (*)(const char *, const char *, uint64_t, uint64_t, bool);
void hookReads(bool on) {
    ((void (*)(id, SEL, Hook))objc_msgSend)(NSClassFromString(@"ADIFSignposts"), NSSelectorFromString(@"setTimingHook:"), on ? readsHook : nullptr);
}
int mainReads() {
    std::lock_guard<std::mutex> hold(gReadsLock);
    return gMainReads;
}
std::pair<int, uint64_t> boxes() {
    std::lock_guard<std::mutex> hold(gReadsLock);
    return {gBoxes, gBoxesTime};
}
}  // namespace

// The spot feeds' changes are told one every half second at most (ADIFSpotsChangedNotification). Hidden, New QSO does nothing for them
// (shown again, its check refreshes the boxes); shown, the spotting accounts' credentials are read once, not on each change. The feeds
// themselves ask for their two accounts' (ClubsOTA, HRDLog.net) every 2 seconds at most, whoever is shown: allowed by the time taken.
// Measured: 200 changes each way, the boxes' refreshes and their time, and the credential reads on the main thread.
void quietSpots() {
    run("New QSO...");
    NSWindow *w = qsoWindow();
    CHECK(w != nil, "New QSO shown");
    if (!w) return;
    pump(0.5);
    hookReads(true);
    auto burst = [&](int *reads, int *refreshes, int *feeds) {
        int was = mainReads();
        CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
        auto [n0, t0] = boxes();
        // Each in a pool of its own, as each comes in an event's of its own: the Map makes its Situation's buttons again each time, and
        // 200 changes' at once can exhaust AppKit's store for them (AttributeGraph, macOS 27.3).
        for (int i = 0; i < 200; ++i) @autoreleasepool {
            [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFSpotsChanged" object:nil];
        }
        auto [n1, t1] = boxes();
        *reads = mainReads() - was;
        *feeds = 2 * (1 + (int)((CFAbsoluteTimeGetCurrent() - began) / 2));
        *refreshes = n1 - n0;
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        return (double)(t1 - t0) * tb.numer / tb.denom / 1e6;
    };
    int shownReads = 0, hiddenReads = 0, shownBoxes = 0, hiddenBoxes = 0, shownFeeds = 0, hiddenFeeds = 0;
    double shownMs = burst(&shownReads, &shownBoxes, &shownFeeds);
    [w performClose:nil];
    pump(0.3);
    const bool hidden = !w.visible;
    double hiddenMs = burst(&hiddenReads, &hiddenBoxes, &hiddenFeeds);
    hookReads(false);
    run("New QSO...");
    pump(0.5);
    const bool again = qsoWindow().visible;
    std::printf("measure: New QSO's spot boxes, 200 spots changes: shown %d refreshes in %.2f ms, %d main-thread Keychain reads; hidden %d "
                "refreshes in %.2f ms, %d reads\n",
                shownBoxes, shownMs, shownReads, hiddenBoxes, hiddenMs, hiddenReads);
    CHECK(hidden && again && shownBoxes == 200 && shownReads <= shownFeeds + 1 && hiddenBoxes == 0 && hiddenReads <= hiddenFeeds,
          "New QSO's spot boxes, 200 spots changes: shown, %d refreshes in %.2f ms and %d Keychain reads on the main thread (the feeds' %d "
          "at most, and the accounts' once); hidden, %d refreshes (none) in %.2f ms (%d reads, the feeds' %d at most); shown again (%d)",
          shownBoxes, shownMs, shownReads, shownFeeds, hiddenBoxes, hiddenMs, hiddenReads, hiddenFeeds, again);
    [qsoWindow() orderOut:nil];
}

}  // namespace newqso
