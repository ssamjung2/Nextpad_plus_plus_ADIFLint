// SPDX-License-Identifier: GPL-3.0-or-later

// Offline Mode's checks: every request refused and links not opened while it is on, a task window saying so in its status line with no
// alert; the menu's tick and Settings' switch agree.

#import "Harness.h"
#import "Parts.h"

namespace offlinemode {

#pragma mark - Offline Mode

// Offline Mode: every request refused, links not opened; the menu tick and Settings agree
void offline() {
    FuncItem *off = byName["Offline Mode"];
    auto ticked = [&]() { return H.checks[(uintptr_t)off->_cmdID] == 1; };
    auto ini = [&]() {
        NSString *t = @(::ini().c_str());
        return [t containsString:@"\noffline=1\n"];
    };
    runItem("Offline Mode");
    CHECK(ticked() && ini(), "Offline Mode: ticked and saved");
    run("Spots & Hunting...");
    NSWindow *spw = windowTitled(@"Activations & Spots");
    [findButton(spw.contentView, @"Refresh") performClick:nil];
    waitUntil([&] { return labelContaining(spw.contentView, @"Offline mode is on") != nil; });
    CHECK(labelContaining(spw.contentView, @"Offline mode is on") != nil, "offline: Spots makes no request and says why: %s",
          labelWithLines(spw.contentView, 4).UTF8String);
    [spw orderOut:nil];
    NSString *urlLog = [tmp stringByAppendingPathComponent:@"urls.txt"];
    setenv("ADIFLINT_TEST_URL_LOG", urlLog.UTF8String, 1);
    run("Start Activation...");
    NSWindow *aw = windowTitled(@"Start Activation");
    NSButton *potaApp = findButton(aw.contentView, @"Open pota.app Uploads");
    [potaApp performClick:nil];
    NSString *urls = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil];
    CHECK([urls isEqualToString:@"refused https://pota.app/#/user/logs\n"], "offline: pota.app not opened: %s", urls.UTF8String);
    // HIG Alerts: "Avoid using an alert merely to provide information". A task window says it in its status line: pressed again with the
    // URL log away (the tests' only guard against the alert), any alert is noted and ended by a timer that runs in a modal loop too.
    __block bool alerted = false;
    NSTimer *watch = [NSTimer timerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *) {
        if (NSApp.modalWindow) alerted = true, [NSApp abortModal];
    }];
    [NSRunLoop.currentRunLoop addTimer:watch forMode:NSRunLoopCommonModes];
    unsetenv("ADIFLINT_TEST_URL_LOG");
    [potaApp performClick:nil];
    pump(0.6);
    setenv("ADIFLINT_TEST_URL_LOG", urlLog.UTF8String, 1);
    NSString *said = labelContaining(aw.contentView, @"didn't open pota.app") ?: @"(nothing)";
    CHECK(!alerted && [said containsString:@"Turn Offline Mode off in Settings, General"],
          "offline: Start Activation says it in its status line, no alert (alert %d): %s", alerted, said.UTF8String);
    // Awards' Open Awards Page goes through Offline Mode too, said in its status line: the sites' refused requests answered first (each
    // answer redraws the status line), the site chosen before put back.
    run("Awards...");
    NSWindow *awards = windowTitled(@"Awards");
    NSPopUpButton *site = (NSPopUpButton *)viewWithIdentifier(awards.contentView, @"awards.site");
    NSInteger chosenBefore = site.indexOfSelectedItem;
    [site selectItemWithTitle:@"ClubsOTA"];
    [site sendAction:site.action to:site.target];
    pump(0.5);
    [findButton(awards.contentView, @"Open Awards Page") performClick:nil];
    [watch invalidate];
    urls = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil];
    NSString *awardsSaid = labelContaining(awards.contentView, @"didn't open") ?: @"(nothing)";
    CHECK(!alerted && [urls isEqualToString:@"refused https://clubsota.app/awards\n"] &&
              [awardsSaid containsString:@"Turn Offline Mode off in Settings, General"],
          "offline: Awards' page not opened (%s), said in its status line: %s", urls.UTF8String, awardsSaid.UTF8String);
    [site selectItemAtIndex:chosenBefore];
    [site sendAction:site.action to:site.target];
    [awards orderOut:nil];
    run("Settings...");
    NSWindow *setw = settingsWindow();
    NSSwitch *box = (NSSwitch *)viewWithIdentifier(setw.contentView, @"settings.offline.switch");
    CHECK(box.state == NSControlStateValueOn, "Settings shows Offline Mode on");
    {  // A window with no status line says why in an alert on it, a sheet (HIG, Sheets): Settings' link to the rules, refused.
        NSString *shownWas = settingsPageShown();  // shown again after
        NSButton *rules = (NSButton *)viewWithIdentifier(madeSettingsPage(@"linting"), @"settings.rules.link");
        [rules performClick:nil];
        pump(0.4);
        NSString *refusedUrl = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil];
        NSWindow *sheet = setw.attachedSheet;
        NSString *sheetSaid = sheet ? labelContaining(sheet.contentView, @"didn't open") : nil;
        bool appModal = NSApp.modalWindow != nil && NSApp.modalWindow != sheet;
        CHECK(rules && [refusedUrl hasPrefix:@"refused https://"] && sheet && !appModal &&
                  [sheetSaid containsString:@"Turn Offline Mode off in Settings, General"] && labelContaining(sheet.contentView, @"Offline mode is on"),
              "offline: Settings' rules link not opened (%s), why said on a sheet on Settings' window (%s), not app-modal (%d): %s",
              refusedUrl.UTF8String, sheet ? "a sheet" : "none", appModal, (sheetSaid ?: @"(nothing)").UTF8String);
        if (sheet) [setw endSheet:sheet];
        pump(0.3);
        if (shownWas) showSettingsPage(shownWas);
    }
    if (setw) {
        [setw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(setw.contentView) == 0, "Settings does not overlap with Offline Mode (%d)", overlaps(setw.contentView));
    }
    box.state = NSControlStateValueOff;
    [box sendAction:box.action to:box.target];
    CHECK(!ticked() && !ini(), "Offline Mode off from Settings: the menu tick follows");
    [potaApp performClick:nil];
    urls = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil];
    CHECK([urls isEqualToString:@"opened https://pota.app/#/user/logs\n"], "online again: pota.app opens: %s", urls.UTF8String);
    unsetenv("ADIFLINT_TEST_URL_LOG");
    [aw orderOut:nil];
    doneWithSettings();
}

}  // namespace offlinemode
