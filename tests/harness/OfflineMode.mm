// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Offline Mode's checks: while it is on, every request refused and no web page opened, each window saying why where it says things
// (Spots' and a task window's status line, with no alert; Settings, which has no status line, in a sheet); the command's
// tick and Settings' switch agree. And every session's User-Agent, in one spelling.
//
// Never:    the network or the browser: pages opened or refused are written to a URL log (ADIFLINT_TEST_URL_LOG), and the
//           User-Agent's requests go to an HTTP server of the run's own on 127.0.0.1.

#import "Harness.h"
#import "Parts.h"

#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <memory>

namespace offlinemode {

#pragma mark - Offline Mode

void offline() {
    FuncItem *off = byName["Offline Mode"];
    auto ticked = [&]() { return H.checks[(uintptr_t)off->_cmdID] == 1; };
    auto ini = [&]() {
        NSString *t = @(::ini().c_str());
        return [t containsString:@"\noffline=1\n"];
    };
    runItem("Offline Mode");
    CHECK(ticked() && ini(), "Offline Mode: ticked and saved");
    openPanel(@"spots");
    NSWindow *spw = windowTitled(@"Spots");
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
    // HIG Alerts: "Avoid using an alert merely to provide information". A task window says it in its status line: pressed again with no
    // URL log (nothing of the tests' hook in play), any alert is noted and ended by a timer that runs in a modal loop too.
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
    madeSettingsPage(@"general");  // a page is made the first time it is shown, or asked for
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
                  [sheetSaid containsString:@"Turn Offline Mode off in Settings, General"] &&
                  labelContaining(sheet.contentView, @"Offline mode is on"),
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

#pragma mark - The User-Agent

namespace {

// The loaded plugin's version, from its LC_ID_DYLIB current version: CMake sets it from PROJECT_VERSION, as it does the
// ADIFLINT_VERSION the plugin's User-Agent names, so it is a second witness of the version and not the plugin's own word.
std::string pluginVersion() {
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char *name = _dyld_get_image_name(i);
        size_t len = name ? strlen(name) : 0;
        if (len < 14 || strcmp(name + len - 14, "ADIFLint.dylib") != 0) continue;
        const mach_header_64 *h = (const mach_header_64 *)_dyld_get_image_header(i);
        const char *at = (const char *)(h + 1);
        for (uint32_t k = 0; k < h->ncmds; ++k, at += ((const load_command *)at)->cmdsize) {
            if (((const load_command *)at)->cmd != LC_ID_DYLIB) continue;
            uint32_t v = ((const dylib_command *)at)->dylib.current_version;
            return std::to_string(v >> 16) + "." + std::to_string((v >> 8) & 0xff) + "." + std::to_string(v & 0xff);
        }
    }
    return "";
}

// What the run's own HTTP server on this Mac was sent (each request's path and User-Agent) and what the plugin heard back.
struct Asked {
    std::map<std::string, std::string> agents;  // path: the User-Agent its request came with
    std::map<int, NSInteger> statuses;
    std::map<int, std::string> errors;
};

}  // namespace

// Every session says who is asking in one spelling, ADIFLint/<version> (+<project URL>): a GET through each (Network.h's
// ADIFSession: the services', the downloads' and the park outlines') to an HTTP server of the run's own on this Mac, never the
// network, which answers 200 and notes the User-Agent each came with. The plugin's test hook asks no other server.
void userAgent() {
    int lfd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t alen = sizeof a;
    bool listening = lfd >= 0 && bind(lfd, (sockaddr *)&a, sizeof a) == 0 && listen(lfd, 4) == 0 &&
                     getsockname(lfd, (sockaddr *)&a, &alen) == 0;
    Class network = NSClassFromString(@"ADIFNetwork");
    if (!NEED(listening && network, "an HTTP server on this Mac (%d) and the plugin's test hook (%d)", listening, network != nil)) {
        if (lfd >= 0) close(lfd);
        return;
    }
    auto asked = std::make_shared<Asked>();
    dispatch_source_t accepting = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)lfd, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(accepting, ^{
        int cfd = accept(lfd, nullptr, nullptr);
        if (cfd < 0) return;
        timeval wait{5, 0};
        setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &wait, sizeof wait);
        std::string got;
        char buf[1024];
        for (ssize_t n; got.find("\r\n\r\n") == std::string::npos && (n = read(cfd, buf, sizeof buf)) > 0;) got.append(buf, (size_t)n);
        std::string path, agent;
        if (size_t sp = got.find(' '); sp != std::string::npos) path = got.substr(sp + 1, got.find(' ', sp + 1) - sp - 1);
        for (size_t at = got.find("\r\n"); at != std::string::npos && at + 2 < got.size(); at = got.find("\r\n", at + 2)) {
            std::string line = got.substr(at + 2, got.find("\r\n", at + 2) - at - 2);
            if (strncasecmp(line.c_str(), "User-Agent:", 11) == 0)
                agent = line.substr(std::min(line.size(), line.find_first_not_of(' ', 11)));
        }
        asked->agents[path] = agent;
        const char reply[] = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok";
        write(cfd, reply, sizeof reply - 1);
        close(cfd);
    });
    dispatch_source_set_cancel_handler(accepting, ^{ close(lfd); });
    dispatch_resume(accepting);

    const char *const sessions[] = {"services", "downloads", "outlines"};  // ADIFSessionKind's order
    int port = ntohs(a.sin_port);
    auto ask = [&](int index, NSString *url, NSInteger kind) {
        ((void (*)(id, SEL, NSString *, NSInteger, void (^)(NSInteger, NSString *)))objc_msgSend)(
            network, NSSelectorFromString(@"getForTests:session:done:"), url, kind, ^(NSInteger status, NSString *error) {
                asked->statuses[index] = status;
                asked->errors[index] = error.UTF8String ?: "";
            });
    };
    for (int k = 0; k < 3; ++k) ask(k, [NSString stringWithFormat:@"http://127.0.0.1:%d/%s", port, sessions[k]], k);
    ask(3, [NSString stringWithFormat:@"http://localhost:%d/elsewhere", port], 0);  // this Mac still, but not the address the hook allows
    waitUntil([&] { return asked->statuses.size() == 4; }, 30);
    dispatch_source_cancel(accepting);

    std::string version = pluginVersion();
    std::string expected = "ADIFLint/" + version + " (+https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)", said;
    bool same = !version.empty();
    for (int k = 0; k < 3; ++k) {
        std::string agent = asked->agents["/" + std::string(sessions[k])];
        same = same && asked->statuses[k] == 200 && agent == expected;
        said += std::string(k ? "; " : "") + sessions[k] + " " + std::to_string((long)asked->statuses[k]) + " \"" + agent + "\"" +
                (asked->errors[k].empty() ? "" : " (" + asked->errors[k] + ")");
    }
    CHECK(same, "every session's requests say who is asking in one spelling, \"%s\": %s", expected.c_str(), said.c_str());
    CHECK(asked->statuses[3] == -1 && !asked->agents.count("/elsewhere"),
          "the test hook asks no server but the run's own at 127.0.0.1 (%ld)", (long)asked->statuses[3]);
}

}  // namespace offlinemode
