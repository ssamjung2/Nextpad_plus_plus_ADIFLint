// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Activations' checks: station profiles in Settings (a profile's fields, its accounts, Activate and Default, its TQSL certificate
// and passphrase); Start Activation (two parks into a new log, its layout, New QSO on it, a ClubsOTA spot, Finish); the Activation
// Tracker and Export Activation Logs, which follow the program (WWFF and SOTA).
//
// Needs:    the log tools' POTA export folder and the features log as Sort and Organize leaves it; Settings' accounts (W1AW's
//           logbook key, which a profile chooses).
// Never:    the real Keychain (test mode keeps passphrases in memory), the real TQSL (its certificates and keys are made in the
//           stand-in's folder, tqslDir), the network (ClubsOTA's spot goes to the lookup fixtures' log).

#import "Harness.h"
#import "Parts.h"
#include "../tqsl_fixture.h"

namespace activations {

#pragma mark - WWFF and SOTA

void programs() {
    auto spec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
    auto prec = [&](const char *call, const char *date, const char *time, const char *refField, const char *ref) {
        return spec("CALL", call) + spec("QSO_DATE", date) + spec("TIME_ON", time) + spec("BAND", "40m") + spec("MODE", "CW") +
               spec("STATION_CALLSIGN", "KW9D") + spec(refField, ref) + "<EOR>\n";
    };
    H.doc = "programs\n<ADIF_VER:5>3.1.7\n<EOH>\n" + prec("K1AA", "20261006", "1500", "MY_WWFF_REF", "KFF-1234") +
            prec("K1AB", "20261006", "1501", "MY_WWFF_REF", "KFF-1234") + prec("K1AC", "20261006", "1502", "MY_WWFF_REF", "KFF-1234") +
            prec("N7AA", "20261007", "1800", "MY_SOTA_REF", "W7A/AE-001") + prec("N7AB", "20261007", "1801", "MY_SOTA_REF", "W7A/AE-001") +
            prec("N7AC", "20261007", "1802", "MY_SOTA_REF", "W7A/AE-001") + prec("N7AD", "20261007", "1803", "MY_SOTA_REF", "W7A/AE-001");
    H.path = "/tmp/programs.adi";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    run("Activation Tracker...");
    NSWindow *aw = windowTitled(@"Activation Tracker");
    NSTableView *at = aw ? findTable(aw.contentView) : nil;
    NSPopUpButton *prog = aw ? findPopup(aw.contentView) : nil;
    if (NEED(at && prog, "Activation Tracker opens, with its table and program popup")) {
        CHECK(tableRows(at) == 0 && [labelWithLines(aw.contentView, 2) containsString:@"No POTA activations"], "no POTA here");
        [prog selectItemWithTitle:@"WWFF"];
        [prog sendAction:prog.action to:prog.target];
        CHECK(tableRows(at) == 1 && [cell(at, 0, @"0") isEqualToString:@"KFF-1234"] && [cell(at, 0, @"3") isEqualToString:@"3"] &&
                  [cell(at, 0, @"4") isEqualToString:@"41 more"],
              "WWFF: %s %s %s", cell(at, 0, @"0").UTF8String, cell(at, 0, @"3").UTF8String, cell(at, 0, @"4").UTF8String);
        CHECK([labelWithLines(aw.contentView, 2) containsString:@"KFF-1234 (all days): 3 QSOs, 41 more to activate"],
              "WWFF headline: %s", labelWithLines(aw.contentView, 2).UTF8String);
        [prog selectItemWithTitle:@"SOTA"];
        [prog sendAction:prog.action to:prog.target];
        CHECK(tableRows(at) == 1 && [cell(at, 0, @"0") isEqualToString:@"W7A/AE-001"] && [cell(at, 0, @"4") isEqualToString:@"done"],
              "SOTA: %s %s", cell(at, 0, @"0").UTF8String, cell(at, 0, @"4").UTF8String);
        CHECK([labelWithLines(aw.contentView, 2) containsString:@"W7A/AE-001 on 2026-10-07: 4 stations, points scored"],
              "SOTA headline: %s", labelWithLines(aw.contentView, 2).UTF8String);
        CHECK(ini().find("trackerProgram=SOTA") != std::string::npos, "the program is remembered");
        [aw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(aw.contentView) == 0, "Tracker with the program row does not overlap (%d)", overlaps(aw.contentView));
        snapshot(aw, "activation-tracker-sota");
        [findButton(aw.contentView, @"Export Logs…") performClick:nil];
        NSWindow *pw = windowTitled(@"Export Activation Logs");
        NSTableView *pt = pw ? findTable(pw.contentView) : nil;
        CHECK(pt && tableRows(pt) == 1 && [cell(pt, 0, @"0") isEqualToString:@"KW9D_W7A-AE-001_20261007.adi"], "SOTA file: %s",
              pt ? cell(pt, 0, @"0").UTF8String : "");
        if (pw && pt) {
            [findButton(pw.contentView, @"Save 1 File") performClick:nil];
            // The folder chosen in the POTA export earlier is remembered.
            NSString *sf = [NSString stringWithContentsOfFile:[[tmp stringByAppendingPathComponent:@"out"]
                                                                  stringByAppendingPathComponent:@"KW9D_W7A-AE-001_20261007.adi"]
                                                     encoding:NSUTF8StringEncoding
                                                        error:nil];
            CHECK([sf containsString:@"<MY_SOTA_REF:10>W7A/AE-001"] && [sf containsString:@"<CALL:4>N7AD"], "SOTA file written:\n%s",
                  sf.UTF8String);
            NSPopUpButton *ep = findPopupWith(pw.contentView, @"WWFF");
            [ep selectItemWithTitle:@"WWFF"];
            [ep sendAction:ep.action to:ep.target];
            CHECK(tableRows(pt) == 1 && [cell(pt, 0, @"0") isEqualToString:@"KW9D @ KFF-1234 20261006.adi"], "WWFF file: %s",
                  cell(pt, 0, @"0").UTF8String);
            [pw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(pw.contentView) == 0, "Export with the program row does not overlap (%d)", overlaps(pw.contentView));
            snapshot(pw, "export-wwff");
            [pw orderOut:nil];
        }
        [prog selectItemWithTitle:@"POTA"];
        [prog sendAction:prog.action to:prog.target];
        [aw orderOut:nil];
    }
}

#pragma mark - Station profiles and activations

void profiles() {
    NSString *work = [tmp stringByAppendingPathComponent:@"activations"];
    [[NSFileManager defaultManager] createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
    run("Settings...");
    NSWindow *sw = settingsWindow();
    showSettingsPage(@"station");
    pump(0.1);
    NSView *profilesPage = viewWithIdentifier(sw.contentView, @"settings.page.station");
    CHECK(profilesPage && !profilesPage.hidden, "Settings opens at its Profiles");
    [(NSButton *)viewWithIdentifier(sw.contentView, @"settings.profiles.add") performClick:nil];
    pump(0.1);
    NSStackView *plist = (NSStackView *)viewWithIdentifier(sw.contentView, @"settings.profiles.list");
    NSView *card = plist.arrangedSubviews.firstObject;
    auto box = [&](NSString *ident) { return card ? (NSTextField *)viewWithIdentifier(card, ident) : nil; };
    NSTextField *nameBox = box(@"profile.name");
    bool nameFocused = [sw.firstResponder isKindOfClass:NSTextView.class] && ((NSTextView *)sw.firstResponder).delegate == (id)nameBox;
    CHECK(plist.arrangedSubviews.count == 1 && card && !viewWithIdentifier(card, @"profile.body").hidden &&
              [nameBox.stringValue isEqualToString:@"Profile 1"] && nameFocused,
          "Station Profiles: a profile added, open, its name ready to type (%lu cards)", (unsigned long)plist.arrangedSubviews.count);
    auto saveProfile = [&] {
        [findButton(card, @"Save") performClick:nil];
        pump(0.1);
    };
    nameBox.stringValue = @"Portable";
    box(@"profile.field.STATION_CALLSIGN").stringValue = @"kw9d";
    box(@"profile.field.MY_GRIDSQUARE").stringValue = @"en52WA";
    box(@"profile.field.TX_PWR").stringValue = @"5W";
    saveProfile();
    CHECK([box(@"profile.status").stringValue containsString:@"number of watts"] && [findButton(card, @"Revert") isEnabled],
          "a power with its unit is refused, and the edits kept to fix: %s", box(@"profile.status").stringValue.UTF8String);
    box(@"profile.field.TX_PWR").stringValue = @"5";
    box(@"profile.field.MY_RIG").stringValue = @"Elecraft T1";
    ((NSComboBox *)viewWithIdentifier(card, @"profile.tqsllocation")).stringValue = @"Portable";  // its TQSL Station Location
    // Its QSOs go to the W1AW logbook (Settings' accounts part set that account up).
    NSPopUpButton *qrzLink = (NSPopUpButton *)viewWithIdentifier(card, @"profile.link.qrz-logbook");
    NSPopUpButton *lotwLink = (NSPopUpButton *)viewWithIdentifier(card, @"profile.link.lotw");
    CHECK(qrzLink && lotwLink && [qrzLink indexOfItemWithTitle:@"W1AW"] >= 0 &&
              [qrzLink.titleOfSelectedItem isEqualToString:@"By the log's callsign"],
          "the profile chooses among the logbook accounts (%ld items)", (long)qrzLink.numberOfItems);
    [qrzLink selectItemWithTitle:@"W1AW"];
    saveProfile();
    NSString *saved = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"]
                                                encoding:NSUTF8StringEncoding
                                                   error:nil];
    CHECK([saved containsString:@"<APP_ADIFLINT_PROFILE:8>Portable <STATION_CALLSIGN:4>KW9D <MY_GRIDSQUARE:6>EN52wa"] &&
              [saved containsString:@"<TX_PWR:1>5"] && [saved containsString:@"<MY_RIG:11>Elecraft T1"] &&
              [saved containsString:@"<APP_ADIFLINT_TQSL:8>Portable"] && [saved containsString:@"<APP_ADIFLINT_LINK_QRZ_LOGBOOK:4>W1AW"] &&
              ![saved containsString:@"APP_ADIFLINT_LINK_LOTW"],
          "the profile saved, with its TQSL Station Location and QRZ.com Logbook: %s", saved.UTF8String);
    NSTextField *title = box(@"profile.title");
    CHECK([card.identifier isEqualToString:@"settings.profile.Portable"] && [title.stringValue isEqualToString:@"Portable"] &&
              !viewWithIdentifier(card, @"profile.lotw").hidden && ![findButton(card, @"Revert") isEnabled] &&
              [box(@"profile.status").stringValue isEqualToString:@"Saved Portable."],
          "its card renamed, the LoTW pill shown, nothing left to revert: %s", box(@"profile.status").stringValue.UTF8String);
    // Activate: the profile in use now; Default: the one in use when Nextpad++ starts. Your Station's control follows.
    [(NSButton *)viewWithIdentifier(card, @"profile.activate") performClick:nil];
    pump(0.1);
    NSSegmentedControl *inUse = (NSSegmentedControl *)viewWithIdentifier(sw.contentView, @"settings.station.profile");
    CHECK(!viewWithIdentifier(card, @"profile.newqso").hidden && viewWithIdentifier(card, @"profile.activate").hidden &&
              [inUse isKindOfClass:NSSegmentedControl.class] && inUse.segmentCount == 2 && inUse.selectedSegment == 1 &&
              [[inUse labelForSegment:0] isEqualToString:@"Log's Own"] && [[inUse labelForSegment:1] isEqualToString:@"Portable"],
          "Activate: its Active pill, and Your Station's control on Portable (%ld)", (long)inUse.selectedSegment);
    [(NSButton *)viewWithIdentifier(card, @"profile.makedefault") performClick:nil];
    pump(0.1);
    NSString *profileIni = @(::ini().c_str());
    CHECK(!viewWithIdentifier(card, @"profile.default").hidden && viewWithIdentifier(card, @"profile.makedefault").hidden &&
              [profileIni containsString:@"profileDefault=Portable\n"] && [profileIni containsString:@"qsoProfile=Portable\n"],
          "Default: its Default pill, kept as the default");
    inUse = (NSSegmentedControl *)viewWithIdentifier(sw.contentView, @"settings.station.profile");
    inUse.selectedSegment = 0;
    [inUse sendAction:inUse.action to:inUse.target];
    pump(0.1);
    CHECK(viewWithIdentifier(card, @"profile.newqso").hidden && !viewWithIdentifier(card, @"profile.activate").hidden,
          "Your Station's control back on Log's Own: the profile is no longer active");
    [sw.contentView layoutSubtreeIfNeeded];
    snapshot(sw, "settings-profiles");
    CHECK(overlaps(sw.contentView) == 0, "Settings' Profiles does not overlap (%d)", overlaps(sw.contentView));

    // The TQSL certificate, in the profile's popup: TQSL's certificates listed; one whose key has a passphrase asks for it,
    // tests it against the key and keeps it (in the Keychain; in test mode, in memory); one whose key this Mac lacks, or one
    // that the TQSL password 1.10.0 and earlier kept unlocks, is kept without asking.
    {
        using namespace tqslfixture;
        Key club = makeKey(), mine = makeKey(), old = makeKey();
        NSFileManager *fm = NSFileManager.defaultManager;
        for (NSString *d in @[ @"certs", @"keys" ])
            [fm createDirectoryAtPath:[tqslDir stringByAppendingPathComponent:d] withIntermediateDirectories:YES attributes:nil error:nil];
        std::string user = pem("CERTIFICATE", certificate(club, "W9CLB", 4242, "2015-01-01", "", 291)) +
                           pem("CERTIFICATE", certificate(mine, "KW9D", 77, "2010-01-01", "", 291)) +
                           pem("CERTIFICATE", certificate(old, "K9OLD", 55, "2010-01-01", "", 291));
        [[NSData dataWithBytes:user.data() length:user.size()] writeToFile:[tqslDir stringByAppendingPathComponent:@"certs/user"] atomically:YES];
        // KW9D's key is not on this Mac; K9OLD's passphrase is the one TQSL password 1.10.0 and earlier kept for every certificate
        // ("test": test mode's TQSL account).
        for (auto [key, call, pass] : {std::tuple{&club, "W9CLB", @"club pass"}, std::tuple{&old, "K9OLD", @"test"}}) {
            std::string file = keyRecord(*key, call, privateKeyPem(*key, "pkcs8", pass));
            [[NSData dataWithBytes:file.data() length:file.size()]
                writeToFile:[tqslDir stringByAppendingPathComponent:[@"keys/" stringByAppendingString:@(call)]]
                 atomically:YES];
        }
        NSPopUpButton *certs = (NSPopUpButton *)viewWithIdentifier(card, @"profile.certificate");
        auto note = [&] { return std::string(box(@"profile.certificatenote").stringValue.UTF8String ?: ""); };
        auto choose = [&](NSString *prefix) {
            for (NSMenuItem *item in certs.itemArray)
                if ([item.title hasPrefix:prefix]) {
                    [certs selectItem:item];
                    [certs sendAction:certs.action to:certs.target];
                    pump(0.1);
                    return;
                }
            CHECK(false, "the certificate popup offers %s (%s)", prefix.UTF8String, [certs.itemTitles componentsJoinedByString:@" | "].UTF8String);
        };
        auto profilesFile = [&] {
            return [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"] encoding:NSUTF8StringEncoding
                                                error:nil] ?: @"";
        };
        CHECK([certs.titleOfSelectedItem isEqualToString:@"The Station Location's own"], "no certificate chosen yet: %s",
              certs.titleOfSelectedItem.UTF8String);
        choose(@"Refresh List");
        // TQSL's files are read on the status snapshot's queue, after any snapshot already being made: waited for, not a fixed time.
        waitUntil([&] { return [certs itemWithTitle:@"W9CLB (serial 4242)"] != nil; });
        NSString *titles = [certs.itemTitles componentsJoinedByString:@" | "];
        CHECK([titles containsString:@"K9OLD (serial 55)"] && [titles containsString:@"KW9D (serial 77)"] &&
                  [titles containsString:@"W9CLB (serial 4242)"] && [certs itemWithTitle:@"W9CLB (serial 4242)"].toolTip.length > 0,
              "Refresh List: TQSL's certificates listed (%s)", titles.UTF8String);
        choose(@"W9CLB");
        NSWindow *prompt = sw.attachedSheet;
        NSSecureTextField *pf = prompt ? (NSSecureTextField *)viewWithIdentifier(prompt.contentView, @"tqslcert.passphrase") : nil;
        auto said = [&] {
            return std::string(prompt ? ((NSTextField *)viewWithIdentifier(prompt.contentView, @"tqslcert.problem")).stringValue.UTF8String : "");
        };
        CHECK(prompt && [prompt.identifier isEqualToString:@"tqslcert.prompt"] && pf, "W9CLB has a passphrase: choosing it asks for it");
        if (prompt) {
            [prompt.contentView layoutSubtreeIfNeeded];
            snapshot(prompt, "tqsl-passphrase");
            CHECK(overlaps(prompt.contentView) == 0, "the passphrase sheet does not overlap (%d)", overlaps(prompt.contentView));
        }
        pf.stringValue = @"wrong";
        [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.save") performClick:nil];
        pump(0.1);
        CHECK(sw.attachedSheet == prompt && said().find("does not unlock") != std::string::npos && ![profilesFile() containsString:@"W9CLB"],
              "a wrong passphrase is refused, and nothing kept: %s", said().c_str());
        pf.stringValue = @"club pass";
        [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.save") performClick:nil];
        pump(0.2);
        CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"] &&
                  [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_SERIAL:4>4242"] && ![profilesFile() containsString:@"club pass"] &&
                  [certs.titleOfSelectedItem hasPrefix:@"W9CLB"] &&
                  note().find("The passphrase unlocks the W9CLB certificate (serial 4242).") != std::string::npos &&
                  [findButton(card, @"Forget Passphrase") isHidden] == NO,
              "the right one: the certificate kept in the profile, never its passphrase (%s)", note().c_str());
        CHECK([box(@"profile.status").stringValue containsString:@"its passphrase in your Keychain"], "the profile says where the passphrase is: %s",
              box(@"profile.status").stringValue.UTF8String);
        // KW9D, whose key this Mac lacks: kept without asking, and said so.
        choose(@"KW9D");
        // A choice is kept, and its note said, once TQSL's state for it is in (the status snapshot's queue, after any snapshot being
        // made, then Settings' refresh): waited for, as Refresh List's is, not a fixed time.
        waitUntil([&] { return note().find("This Mac has no key for the KW9D certificate (serial 77)") != std::string::npos; });
        CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:4>KW9D"] &&
                  note().find("This Mac has no key for the KW9D certificate (serial 77)") != std::string::npos,
              "no key on this Mac: kept without asking (%s)", note().c_str());
        // K9OLD: the TQSL password 1.10.0 and earlier kept unlocks it, so it becomes its passphrase without asking.
        choose(@"K9OLD");
        waitUntil([&] { return note().find("The passphrase unlocks the K9OLD certificate (serial 55).") != std::string::npos; });
        CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>K9OLD"] &&
                  note().find("The passphrase unlocks the K9OLD certificate (serial 55).") != std::string::npos,
              "the old TQSL password moves to the certificate it unlocks (%s)", note().c_str());
        // Forget Passphrase, then W9CLB again: asked again; Cancel leaves the profile's certificate as it was.
        choose(@"W9CLB");
        pump(0.1);
        waitUntil([&] { return [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"]; });
        CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"],
              "W9CLB again: its saved passphrase unlocks it");
        [findButton(card, @"Forget Passphrase") performClick:nil];
        pump(0.1);
        waitUntil([&] { return note().find("The W9CLB certificate has a passphrase: enter it.") != std::string::npos; });
        CHECK(note().find("The W9CLB certificate has a passphrase: enter it.") != std::string::npos &&
                  ![findButton(card, @"Enter Passphrase…") isHidden],
              "forgotten: %s", note().c_str());
        // Enter Passphrase... asks for the chosen one's; Cancel leaves W9CLB the profile's, its passphrase still to enter.
        [findButton(card, @"Enter Passphrase…") performClick:nil];
        waitUntil([&] { return sw.attachedSheet != nil; });
        prompt = sw.attachedSheet;
        CHECK(prompt && labelContaining(prompt.contentView, @"Passphrase for W9CLB") != nil, "Enter Passphrase... asks for the chosen W9CLB's");
        [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.cancel") performClick:nil];
        waitUntil([&] { return !sw.attachedSheet; });
        CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"] &&
                  ![findButton(card, @"Enter Passphrase…") isHidden],
              "Enter Passphrase... cancelled: W9CLB stays the profile's, its passphrase still to enter (%s)", note().c_str());
        choose(@"KW9D");
        waitUntil([&] { return [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:4>KW9D"]; });
        choose(@"W9CLB");
        waitUntil([&] { return sw.attachedSheet != nil; });
        prompt = sw.attachedSheet;
        [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.cancel") performClick:nil];
        pump(0.2);
        CHECK(prompt && !sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:4>KW9D"] &&
                  [certs.titleOfSelectedItem hasPrefix:@"KW9D"],
              "Cancel: the profile keeps KW9D (%s)", certs.titleOfSelectedItem.UTF8String);
        // Choosing W9CLB again asks for its passphrase; saved, W9CLB is the profile's again, as the tests after expect.
        choose(@"W9CLB");
        prompt = sw.attachedSheet;
        ((NSSecureTextField *)viewWithIdentifier(prompt.contentView, @"tqslcert.passphrase")).stringValue = @"club pass";
        [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.save") performClick:nil];
        pump(0.2);
        CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"], "W9CLB kept again");
        [sw.contentView layoutSubtreeIfNeeded];
        NSView *footer = findButton(card, @"Remove");
        [footer scrollRectToVisible:footer.bounds];
        snapshot(sw, "settings-profiles-lower");
        CHECK(overlaps(sw.contentView) == 0, "the profile's LoTW and logbook choices do not overlap (%d)", overlaps(sw.contentView));
        CFRelease(club.secKey);
        CFRelease(mine.secKey);
        CFRelease(old.secKey);
    }
    CHECK(!viewWithIdentifier(sw.contentView, @"settings.tqsl") && !viewWithIdentifier(sw.contentView, @"settings.account.tqsl"),
          "no TQSL password of its own in Settings: each certificate keeps its passphrase");
    closeSettings();

    // Start Activation: a two-fer into a new log, New QSO opening on it.
    H.doc = "old\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    H.path = "/tmp/old.adi";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("Start Activation...");
    NSWindow *aw = windowTitled(@"Start Activation");
    NSMutableArray *fields = [NSMutableArray array];
    collect(aw.contentView, NSTextField.class, fields);
    NSTextField *refs = nil;
    for (NSTextField *f in fields)
        if ([f.placeholderString hasPrefix:@"e.g. US-7929"]) refs = f;
    refs.stringValue = @"us-7929, US-1234";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:refs];
    NSPopUpButton *profile = findPopupWith(aw.contentView, @"Portable");
    [profile selectItemWithTitle:@"Portable"];
    [profile sendAction:profile.action to:profile.target];
    setenv("ADIFLINT_TEST_FOLDER", work.UTF8String, 1);
    [findButton(aw.contentView, @"Choose…") performClick:nil];
    unsetenv("ADIFLINT_TEST_FOLDER");
    std::string name = "KW9D@US-7929+US-1234-" + utcDate() + ".adi";
    CHECK(labelContaining(aw.contentView, @(name.c_str())) != nil, "the new log's name: %s", name.c_str());
    if (aw) {
        [aw.contentView layoutSubtreeIfNeeded];
        snapshot(aw, "start-activation");
        CHECK(overlaps(aw.contentView) == 0, "Start Activation does not overlap");
        if (NSWindow *console = windowIdentified(@"console.window")) {  // the activation layout around it, as it opens and at its least
            NSRect was = console.frame;  // its own size again after: the tests after expect it
            [console setFrame:NSMakeRect(0, 0, 1440, 900) display:YES];
            pump(0.3);
            snapshot(console, "activation-console");
            [console setContentSize:console.contentMinSize];
            pump(0.3);
            snapshot(console, "activation-console-least");
            [console setFrame:was display:YES];
        }
    }
    [findButton(aw.contentView, @"Start") performClick:nil];
    pump(0.5);
    std::string file = std::string(work.UTF8String) + "/" + name;
    CHECK(!H.opened.empty() && H.opened.back() == file && H.path == file && H.doc.find("<EOH>") != std::string::npos,
          "the new log created and opened: %s", H.path.c_str());
    NSWindow *qw5 = windowTitled(@"QSO");
    CHECK(panelShown(qw5), "New QSO opened on the new log");
    NSString *note = qw5 ? labelContaining(panelView(qw5), @"activating") : nil;
    CHECK([note containsString:@"profile Portable, activating US-7929, US-1234"] &&
              [note containsString:@"MY_POTA_REF US-7929,US-1234"],
          "New QSO names what it will write: %s", note.UTF8String);
    qsoControl(qw5, @"CALL").stringValue = @"K1PRK";
    qsoControl(qw5, @"BAND").stringValue = @"20m";
    qsoControl(qw5, @"MODE").stringValue = @"CW";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qw5, @"CALL")];
    pump(0.4);
    if (NSWindow *console = windowIdentified(@"console.window")) {  // QSO Details: who it is, and why it's worth having
        NSView *details = nil;
        for (NSWindow *w in NSApp.windows)
            if ([w.title isEqualToString:@"QSO Details"]) details = panelView(w);
        NSTextField *call = details ? (NSTextField *)viewWithIdentifier(details, @"qsodetails.call") : nil;
        NSView *fresh = details ? viewWithIdentifier(details, @"qsodetails.why.2") : nil;  // adif::InterestKind::NewForActivation
        CHECK([call.stringValue isEqualToString:@"K1PRK"] && fresh, "QSO Details: the call, and new for this activation (%s)",
              call.stringValue.UTF8String);
        NSRect was = console.frame;  // its own size again after: the tests after expect it
        [console setFrame:NSMakeRect(0, 0, 1440, 900) display:YES];
        if (getenv("ADIFLINT_SNAPSHOT_DIR")) {  // the layout as it starts at this size (Reset Panel Sizes)
            std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
                for (NSMenuItem *mi in m.itemArray) {
                    if ([mi.title isEqualToString:@"Reset Panel Sizes"]) return mi;
                    if (mi.submenu)
                        if (NSMenuItem *f = seek(mi.submenu)) return f;
                }
                return nil;
            };
            if (NSMenuItem *reset = seek(NSApp.mainMenu)) [reset.menu performActionForItemAtIndex:[reset.menu indexOfItem:reset]];
        }
        pump(0.3);
        snapshot(console, "activation-console-qso");
        [console setContentSize:console.contentMinSize];
        pump(0.3);
        snapshot(console, "activation-console-qso-least");
        // At its least, New QSO's Log QSO is in sight: the frame is the whole height.
        NSButton *logBtn = findButton(panelView(qw5), @"Log QSO");
        NSRect vis = logBtn.visibleRect;
        CHECK(logBtn && vis.size.height >= logBtn.bounds.size.height - 0.5, "the activation layout at its least: Log QSO in sight");
        [console setFrame:was display:YES];
    }
    // ClubsOTA: yourself at the first park, the other in the comment.
    NSButton *spotClub = (NSButton *)viewWithIdentifier(panelView(qw5), @"qso.spot.clubsota");
    if (spotClub && spotClub.state != NSControlStateValueOn) [spotClub performClick:nil];
    qsoControl(qw5, @"FREQ").stringValue = @"14.062";
    [findButton(panelView(qw5), @"Log QSO") performClick:nil];
    pump(0.3);
    {
        NSString *fakeLog = [@(getenv("ADIFLINT_FAKE_LOOKUP_DIR")) stringByAppendingPathComponent:@"uploads.log"];
        std::string sent = ([NSString stringWithContentsOfFile:fakeLog encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String;
        NSTextField *line = (NSTextField *)viewWithIdentifier(panelView(qw5), @"qso.spot.status");
        CHECK(spotClub && !spotClub.hiddenOrHasHiddenAncestor &&
                  sent.find(R"(CLUBSOTA SPOT {"activator_callsign":)") != std::string::npos &&
                  sent.find(R"("park_reference":"US-7929","frequency":"14.062","mode":"CW","comments":"also US-1234"})") != std::string::npos &&
                  [line.stringValue containsString:@"ClubsOTA: spotted at US-7929."],
              "ClubsOTA: spotted at the activation's first park, the other in the comment (%s)", line.stringValue.UTF8String);
        if (spotClub.state == NSControlStateValueOn) [spotClub performClick:nil];
    }
    CHECK(H.doc.find("<CALL:5>K1PRK") != std::string::npos && H.doc.find("<MY_POTA_REF:15>US-7929,US-1234") != std::string::npos &&
              H.doc.find("<MY_SIG:4>POTA") != std::string::npos && H.doc.find("<STATION_CALLSIGN:4>KW9D") != std::string::npos &&
              H.doc.find("<MY_GRIDSQUARE:6>EN52wa") != std::string::npos && H.doc.find("<TX_PWR:1>5") != std::string::npos,
          "the QSO carries the profile and the activation:\n%s", H.doc.c_str());
    CHECK(labelContaining(panelView(qw5), @"US-7929 today: 1 of 10") != nil, "New QSO shows the activation's progress");

    // Finish: Check Log and the export open; New QSO stops writing the activation.
    [findButton(aw.contentView, @"Finish…") performClick:nil];
    pump(0.3);
    CHECK(windowTitled(@"Check Log").visible && windowTitled(@"Export Activation Logs").visible, "Finish opens Check Log and Export");
    NSString *settingsText = @(::ini().c_str());
    CHECK([settingsText containsString:@"activationActive=0\n"], "the activation is over");
    // LoTW signs with the profile's own Station Location, not the one last used without it (Home QTH).
    run("Upload to LoTW (TQSL)...");
    if (NSWindow *lw2 = windowTitled(@"Upload to LoTW (TQSL)")) {
        NSMutableArray *combos = [NSMutableArray array];
        collect(lw2.contentView, NSComboBox.class, combos);
        CHECK([((NSComboBox *)combos.firstObject).stringValue isEqualToString:@"Portable"],
              "LoTW offers the profile's Station Location: %s", ((NSComboBox *)combos.firstObject).stringValue.UTF8String);
        NSComboBox *cert2 = (NSComboBox *)viewWithIdentifier(lw2.contentView, @"lotw.certificate");
        CHECK([cert2.stringValue isEqualToString:@"W9CLB"], "and its certificate: %s", cert2.stringValue.UTF8String);
        [lw2 orderOut:nil];
    } else {
        CHECK(false, "Upload to LoTW opens");
    }
    for (NSString *t in @[ @"Check Log", @"Export Activation Logs", @"Start Activation" ]) [windowTitled(t) orderOut:nil];
    [findButton(panelView(windowTitled(@"QSO")), @"Close") performClick:nil];  // in the activation layout's console: its frame closed
}

}  // namespace activations
