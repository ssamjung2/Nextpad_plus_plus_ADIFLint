// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Window frames' checks: every window where it was left. Each task window and Settings once for every layout, by its identifier; a
// panel's own window in the layout in force; a first opening centred; the Record Panel's own window on a host that can't dock it;
// full screen, a quit with no window closed, the screens there are as the next run starts; and the two Resets that forget them.
//
// Modes:    ADIFLINT_TEST_WINDOW_FRAMES: left() leaves windows about, quits the plugin and runs the harness again on its ini, as
//           Nextpad++ starts again (ADIFLINT_TEST_WINDOW_FRAMES_AGAIN, the ini's path), where again() looks where they come back.
//           The full run: identifiers(), the task windows' identifiers, which their frames are kept under.
// Moves:    setFrame:display: on a window on screen posts what a drag posts (NSWindowDidMoveNotification); a resize by the mouse
//           also posts NSWindowDidEndLiveResizeNotification, which is posted here.

#import "Harness.h"
#import "Parts.h"

#include "adif_layout.h"

#include <cmath>
#include <map>
#include <set>

namespace windowframes {

namespace layout = adif::layout;

static const double kSettled = 0.8;  // past the half second with nothing moved, after which a move is kept

static NSRect visible() { return NSScreen.screens.firstObject.visibleFrame; }
// A frame `x`, `y` in from the main screen's visible part, as the plugin's windows are moved here: all in sight.
static NSRect at(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return NSMakeRect(NSMinX(visible()) + x, NSMinY(visible()) + y, w, h); }
static NSString *said(NSRect r) { return NSStringFromRect(r); }
static bool same(NSRect a, NSRect b) {
    return std::fabs(NSMinX(a) - NSMinX(b)) < 1 && std::fabs(NSMinY(a) - NSMinY(b)) < 1 && std::fabs(NSWidth(a) - NSWidth(b)) < 1 &&
           std::fabs(NSHeight(a) - NSHeight(b)) < 1;
}
static NSRect rectOf(const layout::Frame &f) { return NSMakeRect(f.x, f.y, f.w, f.h); }

// Where AppKit's own center puts a window of that size.
static NSRect centred(NSRect frame) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:YES];
    [w setFrame:frame display:NO];
    [w center];
    return w.frame;
}

static void moveTo(NSWindow *w, NSRect frame) {
    [w setFrame:frame display:YES];
    pump(kSettled);
}

// The ini's task windows' frames, and the frame a layout has for a panel's own window (all 0: none).
static std::map<std::string, layout::Frame> toolFrames() { return layout::readFrames(iniValue("windowFrames")); }
static NSRect toolFrame(const char *identifier) {
    std::map<std::string, layout::Frame> all = toolFrames();
    return all.count(identifier) ? rectOf(all[identifier]) : NSZeroRect;
}
static NSRect inLayout(const char *preset, const char *panel) {
    std::map<std::string, layout::Arrangement> adjusted = layout::readAdjusted(iniValue("consoleLayoutsAdjusted"));
    std::optional<layout::Frame> f = adjusted.count(preset) ? layout::frameOf(adjusted[preset], panel) : std::nullopt;
    return f ? rectOf(*f) : NSZeroRect;
}

#pragma mark - The windows and the layouts, as a person gets to them

static NSMenu *layoutsMenu() {
    NSMenu *found = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if (mi.action == NSSelectorFromString(@"presetChosen:")) found = m;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    return found;
}

static NSMenuItem *layoutItem(NSString *title) {
    NSMenu *m = layoutsMenu();
    [m.delegate menuNeedsUpdate:m];  // as when it opens
    return [m itemWithTitle:title];
}

static void choose(NSString *title) {
    NSMenuItem *mi = layoutItem(title);
    if (mi && mi.enabled) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    pump(0.3);
}

static NSWindow *tool(const char *command, NSString *title) {
    run(command);
    pump(0.1);
    return windowTitled(title);
}

static NSWindow *fieldsWindow() {
    [findButton(panelView(qsoWindow()), @"Fields…") performClick:nil];
    pump(0.1);
    return windowTitled(@"New QSO Fields");
}

static NSWindow *clocksWindow() { return showPanel(@"clocks", @"Clocks"); }
static NSWindow *activityWindow() { return showPanel(@"activity", @"Sync Activity"); }

// What a run leaves, the next one finds: worked out from the main screen, the same in both. Each no smaller than its window's content
// lets it be (Auto Layout's least, which AppKit holds a frame to: Enrich Log's 710 wide, an upload's 430 high, Sync Activity's 454).
static NSRect checkLogAt() { return at(40, 60, 700, 420); }
static NSRect uploadQrzAt() { return at(120, 90, 640, 450); }
static NSRect uploadClubLogAt() { return at(260, 140, 620, 470); }
static NSRect enrichAt() { return at(70, 30, 740, 580); }
static NSRect fieldsAt() { return at(90, 50, 860, 520); }
static NSRect clocksAt() { return at(30, 40, 420, 170); }       // in Logging
static NSRect clocksToo() { return at(500, 300, 380, 190); }    // in QSO + Spots
static NSRect clocksQuit() { return at(510, 310, 380, 190); }   // moved there as the plugin quits
static NSRect activityAt() { return at(150, 120, 720, 480); }   // in Logging; left there in QSO + Spots too, as the plugin quits
static NSRect recordAt() { return at(380, 70, 380, 460); }      // the Record panel's own window, on a host that can't dock it

// The Record panel's own window, shown or hidden with its command (the host docks no panel in these runs: Nextpad++ before 1.0.3).
static NSWindow *recordWindow(bool shown) {
    NSWindow *w = nil;
    for (NSWindow *x in NSApp.windows)
        if ([x.identifier isEqualToString:@"record.window"]) w = x;
    bool is = w.visible;
    if (is != shown) runItem("Record Panel");
    pump(0.1);
    for (NSWindow *x in NSApp.windows)
        if ([x.identifier isEqualToString:@"record.window"]) w = x;
    return w;
}

// The panels the first run doesn't open (the Map's, Log Table's, the two of Settings' sections...), each left in a window of its own in
// the layout it ends with: put in the next run's ini, where each must open so.
static std::vector<std::pair<const char *, NSRect>> otherPanels() {
    return {{layout::kLogTable, at(44, 33, 800, 480)},    {layout::kMap, at(21, 12, 1320, 900)},        {layout::kSpots, at(64, 77, 1100, 500)},
            {layout::kStaticMap, at(91, 101, 420, 330)},  {layout::kQsoDetails, at(13, 222, 430, 360)}, {layout::kAids, at(222, 13, 460, 340)},
            {layout::kSpotSources, at(35, 45, 560, 620)}, {layout::kStation, at(55, 65, 580, 600)}};
}

#pragma mark - Left

void seedIni() {
    [@"firstRunDone=1\n" writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    H.docksPanels = false;
}

static int runAgain(NSString *kept) {
    NSTask *next = [[NSTask alloc] init];
    next.executableURL = NSBundle.mainBundle.executableURL;
    next.arguments = @[ @(argv[1]), @(argv[2]) ];
    NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
    [environment removeObjectForKey:@"ADIFLINT_TEST_WINDOW_FRAMES"];
    environment[@"ADIFLINT_TEST_WINDOW_FRAMES_AGAIN"] = kept;
    next.environment = environment;
    std::fflush(stdout);
    if (![next launchAndReturnError:nil]) return -1;
    [next waitUntilExit];
    return next.terminationStatus;
}

void left() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/sample.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    choose(@"Logging");

    // The first time: centred, and nothing kept of a window nobody moved. (Enrich Log is centred at the size it is made, then grows to
    // its content as it shows, so it isn't compared.)
    NSWindow *check = tool("Check Log...", @"Check Log"), *enrich = tool("Enrich from Country Data...", @"Enrich from Country Data");
    NSWindow *qrz = tool("Upload to QRZ.com Logbook...", @"Upload to QRZ.com Logbook");
    NSWindow *clocks = clocksWindow(), *activity = activityWindow(), *details = showPanel(@"qsodetails", @"QSO Details");
    run("New QSO...");
    NSWindow *qso = qsoWindow(), *fields = fieldsWindow();
    run("Settings...");
    pump(0.3);
    NSWindow *settings = settingsWindow();
    std::string off;
    for (NSWindow *w : {check, qrz, clocks, activity, details, fields, settings})
        if (w && (!w.visible || !same(w.frame, centred(w.frame))))
            off += std::string(" ") + w.title.UTF8String + " at " + said(w.frame).UTF8String + ", not " + said(centred(w.frame)).UTF8String + ";";
    CHECK(check && enrich && qrz && clocks && activity && details && fields && settings && off.empty(),
          "Window frames: opened for the first time, each window is centred (Check Log, an upload, New QSO Fields, Settings, three panels)%s",
          off.c_str());
    pump(kSettled);
    CHECK(toolFrames().empty() && NSIsEmptyRect(inLayout("qso-log", "clocks")) &&
              iniValue("consoleLayoutsAdjusted").find("frames") == std::string::npos,
          "Window frames: a window only opened, fitted to its content or brought in front is nowhere in the ini (%s)",
          iniValue("windowFrames").c_str());

    // A task window, moved and resized: kept once it rests, with nothing closed; the same when it opens again.
    moveTo(check, checkLogAt());
    CHECK(same(toolFrame("checklog.window"), checkLogAt()), "Window frames: Check Log moved: its frame is kept in half a second (%s)",
          iniValue("windowFrames").c_str());
    NSRect wide = NSMakeRect(NSMinX(checkLogAt()), NSMinY(checkLogAt()) - 20, NSWidth(checkLogAt()) + 60, NSHeight(checkLogAt()) + 20);
    [check setFrame:wide display:YES];  // its top left corner where it was, as a drag of its lower right one leaves it
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidEndLiveResizeNotification object:check];
    CHECK(same(toolFrame("checklog.window"), wide), "Window frames: its resize ended: kept at once (%s)",
          said(toolFrame("checklog.window")).UTF8String);
    [check performClose:nil];
    pump(0.1);
    bool closed = !check.visible;
    tool("Check Log...", @"Check Log");
    CHECK(closed && check.visible && same(check.frame, wide), "Window frames: Check Log closed and opened again where it was (%s)",
          said(check.frame).UTF8String);
    moveTo(check, checkLogAt());

    // The Record panel on a host that can't dock it: a window host's floating window of its own, kept by its identifier as a task
    // window is; hidden and shown again where it was left.
    NSWindow *record = recordWindow(true);
    bool hosted = record.visible && [record respondsToSelector:NSSelectorFromString(@"panelId")] && [record isKindOfClass:NSPanel.class] &&
                  ((NSPanel *)record).floatingPanel;
    if (record) moveTo(record, recordAt());
    bool keptThere = same(toolFrame("record.window"), recordAt());
    recordWindow(false);
    bool hidden = !record.visible;
    record = recordWindow(true);
    CHECK(hosted && keptThere && hidden && record.visible && same(record.frame, recordAt()),
          "Window frames: the Record panel's own window (no docking): a floating window host's (%d), its place kept (%s), hidden and shown "
          "again where it was (%s)", hosted, said(toolFrame("record.window")).UTF8String, said(record ? record.frame : NSZeroRect).UTF8String);
    recordWindow(false);

    // Two of a family, each its own frame. One never left anywhere opens in the place of the one it was chosen from.
    moveTo(qrz, uploadQrzAt());
    auto chooseIn = [](NSWindow *w, NSString *item) {
        NSPopUpButton *p = findPopupWith(w.contentView, @"Club Log");
        [p selectItemWithTitle:item];
        [p sendAction:p.action to:p.target];
        pump(kSettled);
    };
    chooseIn(qrz, @"Club Log");
    NSWindow *clubLog = windowTitled(@"Upload to Club Log");
    CHECK(clubLog.visible && !qrz.visible && std::fabs(NSMinX(clubLog.frame) - NSMinX(uploadQrzAt())) < 1 &&
              std::fabs(NSMaxY(clubLog.frame) - NSMaxY(uploadQrzAt())) < 1 && NSIsEmptyRect(toolFrame("upload.clublog.window")),
          "Window frames: Upload to Club Log, chosen in Upload to QRZ's window for the first time, opens in its place, which is not its own yet (%s)",
          said(clubLog.frame).UTF8String);
    moveTo(clubLog, uploadClubLogAt());
    chooseIn(clubLog, @"QRZ.com Logbook");
    bool qrzBack = qrz.visible && same(qrz.frame, uploadQrzAt());
    chooseIn(qrz, @"Club Log");
    CHECK(qrzBack && same(clubLog.frame, uploadClubLogAt()) && same(toolFrame("upload.qrz.window"), uploadQrzAt()) &&
              same(toolFrame("upload.clublog.window"), uploadClubLogAt()),
          "Window frames: two uploads keep a frame each, and each comes back to its own (%s; %s)", said(qrz.frame).UTF8String,
          said(clubLog.frame).UTF8String);

    moveTo(enrich, enrichAt());
    moveTo(fields, fieldsAt());
    NSRect settingsAt = at(60, 20, NSWidth(settings.frame), 520);
    moveTo(settings, settingsAt);
    NSRect qsoAt = at(20, 10, 600, NSHeight(qso.frame));
    moveTo(qso, qsoAt);
    [settings performClose:nil];
    run("Settings...");
    pump(0.2);
    CHECK(same(toolFrame("enrich.window"), enrichAt()) && same(toolFrame("qsofields.window"), fieldsAt()) &&
              same(toolFrame("settings.window"), settingsAt) && same(settings.frame, settingsAt),
          "Window frames: Enrich Log, New QSO Fields and Settings each keep theirs (%s)", iniValue("windowFrames").c_str());

    // A panel's own window: in the layout in force. The task windows stay where they are.
    moveTo(clocks, clocksAt());
    moveTo(activity, activityAt());
    std::string tools = iniValue("windowFrames");
    CHECK(same(inLayout("qso-log", "clocks"), clocksAt()) && same(inLayout("qso-log", "activity"), activityAt()) && !tools.empty() &&
              tools.find("clocks") == std::string::npos,
          "Window frames: Clocks' and Sync Activity's are kept in the layout in force, Logging (%s)", iniValue("consoleLayoutsAdjusted").c_str());
    choose(@"QSO + Spots");
    CHECK(same(clocks.frame, clocksAt()) && NSIsEmptyRect(inLayout("qso-spots-details", "clocks")),
          "Window frames: a layout that has Clocks' window nowhere leaves it where it is (%s)", said(clocks.frame).UTF8String);
    [clocks setFrame:clocksToo() display:YES];  // and the layout chosen before the move has settled: it was made in this one
    choose(@"Logging");
    bool back = same(clocks.frame, clocksAt()) && same(check.frame, checkLogAt()) && same(clubLog.frame, uploadClubLogAt()) &&
                same(settings.frame, settingsAt);
    choose(@"QSO + Spots");
    CHECK(back && same(clocks.frame, clocksToo()) && same(check.frame, checkLogAt()) && same(clubLog.frame, uploadClubLogAt()) &&
              same(settings.frame, settingsAt) && iniValue("windowFrames") == tools,
          "Window frames: each layout chosen puts Clocks where it was left in it; Check Log, an upload and Settings stay put (Clocks %s, Check Log %s)",
          said(clocks.frame).UTF8String, said(check.frame).UTF8String);

    // The same with the console open, which holds New QSO: its own window is put away, and back where it was when the console closes.
    run("Start Logging");
    NSWindow *console = nil;
    waitUntil([&] { return (console = windowTitled(@"Operating Console")) && console.visible && consoleOf(qso) == console; });
    bool taken = NSIsEmptyRect(inLayout("logging", "newqso"));  // put away by the console, New QSO's window wasn't left there in its layout
    choose(@"Logging");
    bool first = console.visible && consoleOf(qso) == console && same(clocks.frame, clocksAt());
    choose(@"QSO + Spots");
    CHECK(taken && first && consoleOf(qso) == console && same(clocks.frame, clocksToo()) && same(check.frame, checkLogAt()) &&
              same(inLayout("qso-log", "newqso"), qsoAt),
          "Window frames: the same while the console is open; New QSO in it keeps where its own window was (Clocks %s, New QSO %s)",
          said(clocks.frame).UTF8String, said(inLayout("qso-log", "newqso")).UTF8String);
    std::optional<layout::Arrangement> now = layout::read(iniValue("consoleLayout"));
    CHECK(now && now->windows.empty() && layout::shown(*now) == layout::shown(layout::preset("qso-spots-details")->arrangement),
          "Window frames: no panel is counted as shown for its window's frame (%s)", iniValue("consoleLayout").c_str());
    [console performClose:nil];
    pump(0.3);

    // In full screen the frame is the one before it (the notifications AppKit posts round it: no window of the harness enters it).
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowWillEnterFullScreenNotification object:check];
    [check setFrame:NSScreen.screens.firstObject.frame display:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidEnterFullScreenNotification object:check];
    pump(kSettled);
    bool untouched = same(toolFrame("checklog.window"), checkLogAt());
    [check setFrame:checkLogAt() display:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowDidExitFullScreenNotification object:check];
    pump(kSettled);
    CHECK(untouched && same(toolFrame("checklog.window"), checkLogAt()),
          "Window frames: in full screen, the frame from before it stays the one kept (%s)",
          said(toolFrame("checklog.window")).UTF8String);

    // An entry into full screen that fails (NSWindow.h: "in the midst of handling some other animation or user gesture"; AppKit tells
    // only the window's delegate, which the keeper isn't): will-enter, and no did-enter, the window never full screen. Once the entry
    // would have ended, its moves are kept again.
    [NSNotificationCenter.defaultCenter postNotificationName:NSWindowWillEnterFullScreenNotification object:check];
    moveTo(check, at(330, 210, 700, 420));
    bool during = same(toolFrame("checklog.window"), checkLogAt());  // while it may still be going in: not kept, as in full screen
    int tries = 0;
    bool after = waitUntil([&] {  // a move each time (a frame set again as it is posts none)
        NSRect to = at(340 + 10 * (++tries % 2), 210, 700, 420);
        moveTo(check, to);
        return same(toolFrame("checklog.window"), to);
    }, 10);
    moveTo(check, checkLogAt());
    CHECK(during && after && same(toolFrame("checklog.window"), checkLogAt()),
          "Window frames: a full screen that fails to open: its moves kept again once it would have opened (%d, %d; %s)", during, after,
          said(toolFrame("checklog.window")).UTF8String);

    // A move that comes as the displays change is AppKit's, which brings the windows of one unplugged to another: the place it was left
    // in stays the one kept.
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidChangeScreenParametersNotification object:NSApp];
    moveTo(check, at(300, 200, 700, 420));
    untouched = same(toolFrame("checklog.window"), checkLogAt());
    pump(2);
    moveTo(check, at(310, 200, 700, 420));
    bool kept = same(toolFrame("checklog.window"), at(310, 200, 700, 420));
    moveTo(check, checkLogAt());
    CHECK(untouched && kept, "Window frames: a window moved as the displays change keeps the place it was left in; the next move is kept (%d, %d)",
          untouched, kept);

    // Nextpad++ quits with windows on screen: a move just made is kept, and a window the layout in force had nowhere.
    CHECK(activity.visible && same(activity.frame, activityAt()) && NSIsEmptyRect(inLayout("qso-spots-details", "activity")),
          "Window frames: Sync Activity, left in Logging, is still where it was in QSO + Spots, which has it nowhere yet");
    [clocks setFrame:clocksQuit() display:YES];
    notify(NPPN_SHUTDOWN);
    CHECK(same(inLayout("qso-spots-details", "clocks"), clocksQuit()) && same(inLayout("qso-spots-details", "activity"), activityAt()),
          "Window frames: kept as the plugin quits, with no window closed (Clocks %s, Sync Activity %s)",
          said(inLayout("qso-spots-details", "clocks")).UTF8String, said(inLayout("qso-spots-details", "activity")).UTF8String);

    // The next run's ini: this one's, with windows this run never opened left on a screen that is gone, under the Dock, under the menu
    // bar, and larger than the screen.
    NSRect v = visible();
    std::map<std::string, layout::Frame> all = toolFrames();
    all["summary.window"] = {NSMaxX(v) + 5000, NSMinY(v) - 4000, 300, 200};
    all["workedbefore.window"] = {NSMinX(v) + 30, NSMinY(v) - 300, 700, 400};
    all["tracker.window"] = {NSMinX(v) + 30, NSMaxY(v) - 100, 700, 400};
    all["organize.window"] = {NSMinX(v) - 200, NSMinY(v) - 200, NSWidth(v) + 900, NSHeight(v) + 900};
    std::string text = ini(), was = "windowFrames=" + iniValue("windowFrames"), line = "windowFrames=" + layout::writeFrames(all);
    size_t from = text.find(was);
    if (was == "windowFrames=" || from == std::string::npos) text += line + "\n";
    else text.replace(from, was.size(), line);
    std::string arranged = iniValue("consoleLayout");
    if (std::optional<layout::Arrangement> a = layout::read(arranged)) {
        for (const auto &[panel, frame] : otherPanels())
            *a = layout::keepFrame(*a, panel, {NSMinX(frame), NSMinY(frame), NSWidth(frame), NSHeight(frame)});
        const std::string key = "consoleLayout=";
        if (size_t from = text.find(key + arranged); from != std::string::npos)
            text.replace(from, key.size() + arranged.size(), key + layout::write(*a));
    }
    NSString *next = [tmp stringByAppendingPathComponent:@"again.ini"];
    [@(text.c_str()) writeToFile:next atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (const char *dir = getenv("ADIFLINT_TEST_KEEP_INI"))  // a copy of this session's ini, to compare two builds'
        [@(ini().c_str()) writeToFile:@(dir) atomically:YES encoding:NSUTF8StringEncoding error:nil];
    int status = runAgain(next);
    CHECK(status == 0, "Window frames: the next run finds them (its own checks above; exit %d)", status);
}

#pragma mark - Again

void seedAgain() {
    [NSFileManager.defaultManager copyItemAtPath:@(getenv("ADIFLINT_TEST_WINDOW_FRAMES_AGAIN"))
                                          toPath:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                           error:nil];
    H.docksPanels = false;
}

void again() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/sample.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    NSWindow *check = tool("Check Log...", @"Check Log"), *qrz = tool("Upload to QRZ.com Logbook...", @"Upload to QRZ.com Logbook");
    NSWindow *clubLog = tool("Upload to Club Log...", @"Upload to Club Log"),
             *enrich = tool("Enrich from Country Data...", @"Enrich from Country Data");
    CHECK(same(check.frame, checkLogAt()) && same(qrz.frame, uploadQrzAt()) && same(clubLog.frame, uploadClubLogAt()) &&
              same(enrich.frame, enrichAt()),
          "Window frames, the next run: Check Log, two uploads and Enrich Log open where they were left (%s, %s, %s, %s)",
          said(check.frame).UTF8String, said(qrz.frame).UTF8String, said(clubLog.frame).UTF8String, said(enrich.frame).UTF8String);
    NSWindow *clocks = clocksWindow(), *activity = activityWindow();
    CHECK(same(clocks.frame, clocksQuit()) && same(activity.frame, activityAt()),
          "Window frames, the next run: Clocks and Sync Activity open where they were as the last one quit (%s, %s)", said(clocks.frame).UTF8String,
          said(activity.frame).UTF8String);
    NSWindow *record = recordWindow(true);
    CHECK(record.visible && same(record.frame, recordAt()), "Window frames, the next run: the Record panel's own window opens where it was left (%s)",
          said(record ? record.frame : NSZeroRect).UTF8String);
    recordWindow(false);
    std::string others, wrong;
    for (const auto &[panel, frame] : otherPanels()) {
        NSString *panelId = @(panel), *ident = [@"org.nextpad.adiflint.panels." stringByAppendingString:panelId];
        NSMenuItem *show = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:ident]) show = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
        NSWindow *w = nil;
        waitUntil([&] {
            for (NSWindow *x in NSApp.windows)
                if ([x respondsToSelector:NSSelectorFromString(@"panelId")] && [[x valueForKey:@"panelId"] isEqual:panelId]) w = x;
            return w.visible;
        }, 10);
        others += std::string(others.empty() ? "" : ", ") + panel;
        if (!w.visible || !same(w.frame, frame))
            wrong += std::string("; ") + panel + " at " + said(w ? w.frame : NSZeroRect).UTF8String + ", not " + said(frame).UTF8String;
        [w performClose:nil];
    }
    CHECK(wrong.empty(), "Window frames, the next run: every other panel's own window opens where it was left (%s)%s", others.c_str(), wrong.c_str());
    choose(@"Logging");  // New QSO was left in it
    run("New QSO...");
    NSWindow *qso = qsoWindow(), *fields = fieldsWindow();
    run("Settings...");
    pump(0.3);
    NSWindow *settings = settingsWindow();
    CHECK(same(fields.frame, fieldsAt()) && same(settings.frame, at(60, 20, NSWidth(settings.frame), 520)),
          "Window frames, the next run: New QSO Fields and Settings open where they were left (%s, %s)", said(fields.frame).UTF8String,
          said(settings.frame).UTF8String);
    CHECK(same(clocks.frame, clocksAt()) && same(activity.frame, activityAt()) && same(check.frame, checkLogAt()) &&
              std::fabs(NSMinX(qso.frame) - NSMinX(at(20, 0, 0, 0))) < 1 && std::fabs(NSWidth(qso.frame) - 600) < 1,
          "Window frames, the next run: Logging chosen puts Clocks where it was left in it, and New QSO opens where and as wide as it was (%s, %s)",
          said(clocks.frame).UTF8String, said(qso.frame).UTF8String);

    // Fitted to the screens there are.
    NSRect v = visible();
    NSWindow *summary = tool("Log Summary...", @"Log Summary"), *worked = tool("Worked Before...", @"Worked Before");
    NSWindow *tracker = tool("Activation Tracker...", @"Activation Tracker"), *organize = tool("Sort & Organize...", @"Sort and Organize");
    NSSize least = [summary frameRectForContentRect:NSMakeRect(0, 0, summary.contentMinSize.width, summary.contentMinSize.height)].size;
    CHECK(summary.visible && NSContainsRect(v, summary.frame) && std::fabs(NSWidth(summary.frame) - least.width) < 1 &&
              std::fabs(NSHeight(summary.frame) - least.height) < 1 && least.width >= 520,
          "Window frames: left off every screen and under its least size, Log Summary opens on the main one, at its least size (%s)",
          said(summary.frame).UTF8String);
    CHECK(same(worked.frame, NSMakeRect(NSMinX(v) + 30, NSMinY(v), 700, 400)) &&
              same(tracker.frame, NSMakeRect(NSMinX(v) + 30, NSMaxY(v) - 400, 700, 400)),
          "Window frames: left under the Dock or the menu bar, a window opens clear of them, its size kept (%s, %s)", said(worked.frame).UTF8String,
          said(tracker.frame).UTF8String);
    CHECK(same(organize.frame, v), "Window frames: left larger than the screen, Sort and Organize opens over all of its visible part (%s)",
          said(organize.frame).UTF8String);
    pump(kSettled);
    std::map<std::string, layout::Frame> kept = toolFrames();
    CHECK(kept.count("summary.window") && kept["summary.window"].x > NSMaxX(v),
          "Window frames: a window only fitted to this screen keeps the place it was left in, for when its own is back");

    // Restore Default Layout: the layout in force (Logging) as it comes, its panels' own windows centred at their first size. Another
    // layout's, and the task windows, stay as they are.
    auto first = [](NSWindow *w, CGFloat wide, CGFloat high) {  // centred, its content the size it was made
        NSSize size = [w contentRectForFrameRect:w.frame].size;
        return w.visible && same(w.frame, centred(w.frame)) && std::fabs(size.width - wide) < 1 && std::fabs(size.height - high) < 1;
    };
    std::string tools = iniValue("windowFrames");
    choose(@"Restore Default Layout");
    pump(kSettled);
    CHECK(first(clocks, 460, 150) && first(activity, 900, 560) && NSIsEmptyRect(inLayout("qso-log", "clocks")) &&
              NSIsEmptyRect(inLayout("qso-log", "activity")) && !layoutItem(@"Restore Default Layout").enabled,
          "Window frames: Restore Default Layout forgets where the layout's own windows were left: Clocks and Sync Activity centred as at first (%s, %s)",
          said(clocks.frame).UTF8String, said(activity.frame).UTF8String);
    CHECK(same(check.frame, checkLogAt()) && !tools.empty() && iniValue("windowFrames") == tools &&
              same(inLayout("qso-spots-details", "clocks"), clocksQuit()),
          "Window frames: it leaves the tool windows, and another layout's panels, where they were");
    choose(@"QSO + Spots");
    CHECK(same(clocks.frame, clocksQuit()), "Window frames: and that layout chosen puts Clocks where it was left in it (%s)",
          said(clocks.frame).UTF8String);

    // Reset Tool Windows: each task window and Settings as at first, at once or, closed, as it next opens; the panels' stay.
    [clubLog performClose:nil];
    pump(0.1);
    NSMenuItem *reset = layoutItem(@"Reset Tool Windows");
    bool offered = reset.enabled && reset.toolTip.length;
    choose(@"Reset Tool Windows");
    pump(kSettled);
    tool("Upload to Club Log...", @"Upload to Club Log");
    CHECK(offered && first(check, 960, 580) && first(clubLog, 860, 560) && first(settings, NSWidth(settings.frame), 700) && toolFrames().empty() &&
              !layoutItem(@"Reset Tool Windows").enabled,
          "Window frames: Reset Tool Windows centres them at their first size, one closed as it next opens, and forgets them (Check Log %s, Upload to Club "
          "Log %s, Settings %s)", said(check.frame).UTF8String, said(clubLog.frame).UTF8String, said(settings.frame).UTF8String);
    CHECK(same(clocks.frame, clocksQuit()) && same(inLayout("qso-spots-details", "clocks"), clocksQuit()),
          "Window frames: it leaves the panels' own windows where they were");
}

#pragma mark - In the full run

// The task windows' identifiers, which their frames are kept under (the windowFrames setting): one more when there is another window,
// never another for the same one.
void identifiers() {
    static const std::map<std::string, std::string> kIds = {
        {"Activation Tracker", "tracker.window"}, {"Awards", "awards.window"}, {"Bulk Edit", "bulkedit.window"}, {"Check Log", "checklog.window"},
        {"Compare and Merge Logs", "compare.window"}, {"Contest", "contest.window"}, {"Enrich from Country Data", "enrich.window"},
        {"Enrich from HamQTH", "enrich.window"},
        {"Enrich from QRZ.com", "enrich.window"},
        {"Export Activation Logs", "export.activations.window"}, {"Export CSV", "export.csv.window"}, {"Export Cabrillo", "export.cabrillo.window"},
        {"Import CSV", "import.csv.window"}, {"Import from DxQSO", "import.dxqso.window"}, {"Import from LoTW", "import.lotw.window"},
        {"Import from QRZ.com Logbook", "import.qrz.window"}, {"Import from eQSL", "import.eqsl.window"},
        {"Import from eQSL.info", "import.eqslinfo.window"},
        {"Log Summary", "summary.window"}, {"New QSO Fields", "qsofields.window"}, {"Print QSL Labels", "export.labels.window"},
        {"Remove Duplicates", "duplicates.window"}, {"Scripts", "scripts.window"}, {"Sort and Organize", "organize.window"},
        {"Start Activation", "startactivation.window"}, {"Upload to Club Log", "upload.clublog.window"},
        {"Upload to ClubsOTA", "upload.clubsota.window"},
        {"Upload to DxQSO", "upload.dxqso.window"}, {"Upload to HRDLog.net", "upload.hrdlog.window"}, {"Upload to HamQTH", "upload.hamqth.window"},
        {"Upload to LoTW (TQSL)", "upload.lotw.window"}, {"Upload to QRZ.com Logbook", "upload.qrz.window"},
        {"Upload to QRZCQ", "upload.qrzcq.window"},
        {"Upload to Wavelog", "upload.wavelog.window"}, {"Upload to World Radio League", "upload.wrl.window"},
        {"Upload to eQSL", "upload.eqsl.window"},
        {"Upload to eQSL.info", "upload.eqslinfo.window"}, {"Uploads & Confirmations", "uploads.window"}, {"Worked Before", "workedbefore.window"}};
    std::string wrong;
    int seen = 0;
    for (NSWindow *w in NSApp.windows) {
        auto it = kIds.find(w.title.UTF8String);
        if (it == kIds.end()) continue;
        ++seen;
        if (it->second != (w.identifier ?: @"").UTF8String) wrong += "; " + it->first + " is " + (w.identifier ?: @"(none)").UTF8String;
    }
    std::set<std::string> distinct;
    for (const auto &[title, id] : kIds) distinct.insert(id);
    CHECK(seen >= 20 && wrong.empty() && distinct.size() == kIds.size() - 2 /* Enrich Log's one window, by its source */,
          "Window frames: each of the %d tool windows the run opened has its own identifier%s",
          seen, wrong.c_str());
}

}  // namespace windowframes
