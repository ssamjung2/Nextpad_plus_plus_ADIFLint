// SPDX-License-Identifier: GPL-3.0-or-later

// Offline Mode's checks: every request refused and links not opened while it is on; the menu's tick and Settings' switch agree.

#import "Harness.h"
#import "Parts.h"

namespace offlinemode {

#pragma mark - Offline Mode

// Offline Mode: every request refused, links not opened; the menu tick and Settings agree
void offline() {
    FuncItem *off = byName["Offline Mode"];
    auto ticked = [&]() { return H.checks[(uintptr_t)off->_cmdID] == 1; };
    auto ini = [&]() {
        NSString *t = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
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
    run("Settings...");
    NSWindow *setw = settingsWindow();
    NSSwitch *box = (NSSwitch *)viewWithIdentifier(setw.contentView, @"settings.offline.switch");
    CHECK(box.state == NSControlStateValueOn, "Settings shows Offline Mode on");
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
