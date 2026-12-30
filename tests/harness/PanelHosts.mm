// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The containment mode's checks: each panel's view controller in its host, on its own (its window host) and in the Operating
// view (a console frame), moved and closed every way, then all 11 in the console through their hosts. Each panel gets the same
// checks (hostedPanelChecks: the Panels menu, Night Mode, the language, the keyboard, its frame closed, the console closed, a layout)
// and its own; New QSO's clock, the Map's feeds and the section panels' controls follow every move. One run: the panels' checks
// share the console and these helpers, and each panel's open depends on the ones before it.
//
// Modes:    the containment mode alone (ADIFLINT_TEST_CONTAINMENT, the test host_harness_containment), its ini seeded first (seedIni).
// Never:    the network: what the panels fetch comes from the lookup fixtures (ADIFLINT_FAKE_LOOKUP_DIR; Spots' minute
//           also from a copy in the run's folder).
// See:      docs/design/WINDOWING_ARCHITECTURE.md, 10.2 "One type for each kind of surface".

#import "Harness.h"
#import "Parts.h"

#include "adif_settings.h"
using logtable::editChecks;

namespace panelhosts {

void seedIni() {
    // Six clocks: digital, 12-hour without seconds, so each shows AM or PM (`face=dial` only keeps the analogue face they would have)
    [@"clockZones=America/New_York,local,America/Denver,America/Los_Angeles,Pacific/Honolulu,UTC\n"
     @"clockLooks=America/New_York face=dial hours=12 seconds=no;local face=dial hours=12 seconds=no;America/Denver face=dial hours=12 "
     @"seconds=no;America/Los_Angeles face=dial hours=12 seconds=no;Pacific/Honolulu face=dial hours=12 seconds=no;UTC face=dial "
     @"hours=12 seconds=no\n"
     // and the Map's dividers where they were left, a Home View (Start Logging centres the Map there), day and night drawn (its sun's
     // minute redraws it)
     @"mapSidebarWidth=340\nmapSelectedWidth=250\nmapListHeight=150\nmapHomeView=-89.4,43.07,3\nmapDayNight=1\n"
     // and a layout of yours that names Map Appearance (mapstyle), an earlier version's panel whose settings Settings' Map Display
     // page holds, as New QSO's tab beside Clocks
     @"consoleLayouts={\"v\":1,\"layouts\":[{\"name\":\"Old\",\"layout\":{\"v\":1,\"console\":{\"row\":[{\"stack\":[\"newqso\",\"mapstyle\"],"
     @"\"front\":1},{\"stack\":[\"clocks\"]}]}}}]}\n"
     // and the open cards Map Appearance kept (mapStyleGroupsOpen, written by 1.10.0 and earlier; no code reads it: Map Display's
     // groups are always open)
     @"mapStyleGroupsOpen=colours,sun\n"
     // and the switch earlier versions had for showing panels in their hosts, off (windowContainment: no code reads it; the panels
     // are in their hosts all the same, and the line stays as it is)
     @"windowContainment=0\n" writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES
                                                 encoding:NSUTF8StringEncoding
                                                    error:nil];
}

#pragma mark - Panels in their hosts

// The panels in turn: Clocks, Sync Activity, Operating Aids, the Static Map, QSO Details, Spots, the Log Table, Spot
// Configuration, Your Station, New QSO and the Interactive Map. No other surface's parts run in this mode.
void panelHosts() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/sample.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    const bool oldLayoutNamed = ini().find("\"mapstyle\"") != std::string::npos;  // as seedIni wrote it
    auto panelsMenuItem = [&](NSString *ident) {  // a panel's item in the Panels menu
        NSMenuItem *found = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:ident]) found = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        return found;
    };
    auto titleOf = [&](NSMenuItem *mi) -> std::string {  // the Panels menu's item as it opens: Show Clocks or Hide Clocks
        [mi.menu.delegate menuNeedsUpdate:mi.menu];
        return mi.title.UTF8String ?: "";
    };
    auto toggle = [&](NSMenuItem *mi) {
        if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
        pump(0.3);
    };
    NSMenuItem *clocksItem = panelsMenuItem(@"org.nextpad.adiflint.panels.clocks");
    auto menuTitle = [&]() { return titleOf(clocksItem); };
    auto toggleClocks = [&]() { toggle(clocksItem); };
    NSWindow *console = nil;
    auto frames = [&]() {
        NSMutableArray<NSView *> *out = [NSMutableArray array];
        std::function<void(NSView *)> walk = [&](NSView *v) {
            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"]) [out addObject:v];
            for (NSView *k in v.subviews) walk(k);
        };
        if (console.visible) walk(console.contentView);
        return out;
    };
    auto frameOf = [&](NSView *v) -> NSView * {
        for (NSView *f in frames())
            if (v && [v isDescendantOf:f]) return f;
        return nil;
    };
    auto act = [&](NSView *frame, NSString *ident, NSString *panelName) {  // a frame's actions menu: an item, or a panel in its submenu
        NSPopUpButton *more = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
        [more.menu.delegate menuNeedsUpdate:more.menu];
        for (NSMenuItem *mi in more.menu.itemArray) {
            if (![mi.identifier isEqualToString:ident]) continue;
            if (!panelName) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
            else if ([mi.submenu indexOfItemWithTitle:panelName] >= 0)
                [mi.submenu performActionForItemAtIndex:[mi.submenu indexOfItemWithTitle:panelName]];
        }
        pump(0.4);
    };
    auto filtersAbove = [](NSView *v) {  // the views from v up that have a content filter (Night Mode's red one)
        int k = 0;
        for (NSView *p = v; p; p = p.superview) k += p.contentFilters.count > 0;
        return k;
    };
    auto dark = [](NSView *v) { return [v.effectiveAppearance.name isEqualToString:NSAppearanceNameDarkAqua]; };
    auto language = [&](const char *code) {  // Nextpad++'s language changed (Settings, Preferences): ADIF Lint's follows
        setenv("ADIFLINT_TEST_HOST_LANGUAGE", code, 1);
        [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
        pump(0.3);
    };
    struct Header {  // what a frame's header says: its menu's choice, or its tabs; its title; its close button's tooltip
        std::string choice, tabs, title, close;
        bool operator==(const Header &o) const { return choice == o.choice && tabs == o.tabs && title == o.title && close == o.close; }
        std::string said() const { return "[" + (tabs.empty() ? choice : tabs) + "] \"" + title + "\" (" + close + ")"; }
    };
    auto header = [](NSView *frame) {
        Header h;
        for (NSView *head in frame.subviews) {
            if (![NSStringFromClass(head.class) isEqualToString:@"ADIFConsoleHeader"]) continue;
            for (NSView *v in head.subviews) {
                if ([v isKindOfClass:NSPopUpButton.class]) {
                    if (![v.identifier isEqualToString:@"frame.actions"] && !v.hidden)
                        h.choice = ((NSPopUpButton *)v).titleOfSelectedItem.UTF8String ?: "";
                } else if ([v isKindOfClass:NSSegmentedControl.class]) {
                    NSSegmentedControl *t = (NSSegmentedControl *)v;
                    for (NSInteger i = 0; !t.hidden && i < t.segmentCount; ++i)
                        h.tabs += std::string(i ? "|" : "") + ([t labelForSegment:i].UTF8String ?: "");
                } else if ([v isKindOfClass:NSButton.class]) {
                    if (((NSButton *)v).action == NSSelectorFromString(@"closePressed:")) h.close = v.toolTip.UTF8String ?: "";
                } else if ([v isKindOfClass:NSTextField.class] && !v.hidden)
                    h.title = ((NSTextField *)v).stringValue.UTF8String ?: "";
            }
        }
        return h;
    };
    auto typeCall = [&](NSString *call) {  // a call typed in New QSO, which Start Logging's layout holds
        NSTextField *field = qsoControl(qsoWindow(), @"CALL");
        field.stringValue = call;
        [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:field];
        pump(0.4);
        return field != nil;
    };

    // The checks every panel gets: on its own, in the console, its frame closed, the console closed, and in its frame from the
    // layout; Night Mode on its own and in the console; its own window's frame after it leaves the console; retitled in the console
    // when the language changes.
    struct HostedPanel {
        const char *name;                           // as the menus show it
        NSString *menuItem;                         // its Panels menu item's identifier
        std::function<NSWindow *()> window;         // its own window
        std::function<NSView *(NSWindow *)> view;   // its view controller's view, found in its own window
        Class controller;                           // its view controller's class (exactly)
        NSSize least;                               // the least size its frame gives the view (the panel table's)
        bool escapeCloses;                          // Escape in it presses its Close (a tool pane's): its frame closes
        std::function<void(NSView *)> docked, hidden;  // its own checks while in the console, and with its frame closed
        const char *german;                         // its name in German (data/lang/de.json; English where it has none)
        NSSize leastWithList;                       // the Map's with its list showing (the panel table's), else none
        std::function<std::string()> rest = {};     // what its title adds to its name, its frame's title (the Map's log), else nothing
    };
    auto hostedPanelChecks = [&](const HostedPanel &p) {
        NSMenuItem *item = panelsMenuItem(p.menuItem);
        const std::string show = std::string("Show ") + p.name, hide = std::string("Hide ") + p.name;
        auto title = [&]() { return titleOf(item); };
        auto leftover = [&](NSView *c) {  // the least sizes a frame gave the view, which must go as the view leaves it
            int k = 0;
            for (NSLayoutConstraint *x in c.constraints)
                if (x.firstItem == c && !x.secondItem && x.relation == NSLayoutRelationGreaterThanOrEqual &&
                    ((x.firstAttribute == NSLayoutAttributeWidth &&
                      (x.constant == p.least.width || (p.leastWithList.width > 0 && x.constant == p.leastWithList.width))) ||
                     (x.firstAttribute == NSLayoutAttributeHeight &&
                      (x.constant == p.least.height || (p.leastWithList.height > 0 && x.constant == p.leastWithList.height)))))
                    ++k;
            return k;
        };
        CHECK(item && title() == show, "Containment: the Panels menu offers Show %s (%s)", p.name, title().c_str());

        // On its own: its own window, which is visible and has the panel's view controller.
        toggle(item);
        NSWindow *cw = p.window();
        NSView *panel = cw ? p.view(cw) : nil;  // the panel's view
        CHECK(cw && panel && cw.visible && panel.window == cw && cw.contentView == panel && title() == hide,
              "Containment: %s on its own shows in its own window, which is visible (%s)", p.name, title().c_str());
        NSViewController *vc = cw.contentViewController;
        CHECK(vc && vc.view == panel && vc.class == p.controller,
              "Containment: %s on its own: its window's content is its view controller's view (%s)", p.name,
              vc ? NSStringFromClass(vc.class).UTF8String : "none");
        const NSRect ownFrame = cw.frame;
        {  // Night Mode on its own: its window dark, its content through the red filter, its own; off, as it was.
            NSString *was = panel.effectiveAppearance.name;
            run("Night Mode");
            pump(0.2);
            int on = filtersAbove(panel);
            bool own = panel.contentFilters.count == 1, isDark = dark(panel) && [cw.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
            run("Night Mode");
            pump(0.2);
            CHECK(on == 1 && own && isDark && filtersAbove(panel) == 0 && [panel.effectiveAppearance.name isEqualToString:was],
                  "Containment: Night Mode, %s on its own: dark, tinted once, by its own window (%d, %s); off, as it was (%d, %s)", p.name, on,
                  own ? "its own" : "not its own", filtersAbove(panel), panel.effectiveAppearance.name.UTF8String);
        }
        toggle(item);
        CHECK(!cw.visible && title() == show, "Containment: %s hidden again from the Panels menu", p.name);

        // In the console: split in under a frame from that frame's actions menu.
        run("Start Logging");
        pump(0.5);
        console = windowIdentified(@"console.window");
        CHECK(console.visible && frames().count > 0, "Containment: Start Logging opens the console (%lu frames)",
              (unsigned long)frames().count);
        act(frames().firstObject, @"frame.actions.splitdown", @(p.name));
        CHECK(panel.window == console && frameOf(panel),
              "Containment: %s split in from a frame's actions menu: its view is in the console's window", p.name);
        CHECK(vc && [console.contentViewController.childViewControllers containsObject:vc] &&
                  console.contentViewController.view == console.contentView && panel.nextResponder == vc && vc.nextResponder == panel.superview,
              "Containment: %s docked: its view controller a child of the console window's, in the responder chain between its view and the frame",
              p.name);
        CHECK(!cw.visible && !cw.contentView,
              "Containment: %s docked: its own window is not visible and has no content of its own (no empty view standing in; %s, %s)",
              p.name, cw.visible ? "visible" : "not visible", cw.contentView ? NSStringFromClass(cw.contentView.class).UTF8String : "none");
        CHECK(title() == hide, "Containment: %s docked: the Panels menu says Hide (%s)", p.name, title().c_str());
        {  // Night Mode in the console: dark, and tinted once, by the console (none of its own); off, as it was.
            NSString *was = panel.effectiveAppearance.name;
            run("Night Mode");
            pump(0.2);
            int on = filtersAbove(panel);
            bool own = panel.contentFilters.count > 0, isDark = dark(panel);
            run("Night Mode");
            pump(0.2);
            CHECK(on == 1 && !own && isDark && filtersAbove(panel) == 0 && [panel.effectiveAppearance.name isEqualToString:was],
                  "Containment: Night Mode, %s docked: dark, tinted once, by the console (%d, %s); off, as it was (%d, %s)", p.name, on,
                  own ? "its own too" : "none of its own", filtersAbove(panel), panel.effectiveAppearance.name.UTF8String);
        }
        {  // Retitled in the console: the language changed (German), then back. The Panels menu follows. Every panel's window is titled
           // by its entry in the language chosen (the Map's by its module, with its log's name after), its view controller titled the
           // same, and its frame follows through its host: the frame's title is what the window adds to the name (nothing but the
           // Map's log), its menu says the German name and its header is redone in German (its close button's tooltip).
            NSView *f = frameOf(panel);
            const Header was = header(f);
            NSString *ownWas = [cw.title copy];
            language("de");
            const Header de = header(f);
            const std::string menuDe = title();
            NSString *ownDe = [cw.title copy], *vcDe = [vc.title copy];
            language("en");
            const Header en = header(f);
            const std::string hideDe = std::string(p.german) + " ausblenden";
            NSString *rest = [ownDe hasPrefix:@(p.german)]  // what the frame shows of it: the title less the panel's name (the Map's document)
                                 ? [[ownDe substringFromIndex:@(p.german).length]
                                       stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
                                 : nil;
            const std::string restWanted = p.rest ? p.rest() : "";
            bool retitled = rest && rest.UTF8String == restWanted && de.title == restWanted && de.choice == p.german && de.tabs.empty() &&
                            de.close == "Diesen Rahmen schließen";
            CHECK(f && frameOf(panel) == f && menuDe == hideDe && retitled && (!vc || [vcDe isEqualToString:ownDe]) && en == was &&
                      [cw.title isEqualToString:ownWas] && title() == hide,
                  "Containment: %s docked, the language changed: the Panels menu's item (%s), its window (%s) and its frame retitled %s; "
                  "back: %s",
                  p.name, menuDe.c_str(), ownDe.UTF8String, de.said().c_str(), en.said().c_str());
        }
        if (p.docked) p.docked(panel);
        {  // A control in the panel in the console (a field put there for the test) becomes the console's first responder; Escape
           // typed in it stays in its frame (the console's key routing finds the panel by its view): a tool pane's Close closes that
           // frame.
            NSTextField *probe = [NSTextField textFieldWithString:@""];
            probe.frame = NSMakeRect(0, 0, 60, 22);
            [panel addSubview:probe];
            BOOL took = [console makeFirstResponder:probe];
            NSResponder *fr = console.firstResponder;
            BOOL isProbe = fr == probe || ([fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)probe);
            NSUInteger before = frames().count;
            NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                        windowNumber:console.windowNumber context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b"
                                           isARepeat:NO keyCode:53];
            BOOL kept = [console performKeyEquivalent:esc];
            pump(0.3);
            bool stays = p.escapeCloses ? !frameOf(panel) && frames().count + 1 == before && title() == show
                                        : frameOf(panel) && frames().count == before;
            CHECK(took && isProbe && kept && stays,
                  "Containment: a control in the docked %s becomes the console's first responder (%s); Escape stays in its frame (%s)", p.name,
                  NSStringFromClass(fr.class).UTF8String, p.escapeCloses ? "its Close closed the frame" : "the frame kept");
            [console makeFirstResponder:nil];
            [probe removeFromSuperview];
            if (p.escapeCloses) {  // shown again, as before
                toggle(item);
                CHECK(panel.window == console && frameOf(panel) && frames().count == before && title() == hide,
                      "Containment: %s shown again from the Panels menu after Escape closed its frame", p.name);
            }
        }

        // Its frame closed: hidden, back in its own window with none of the frame's least sizes, its window's frame as it was;
        // shown again, in its place.
        NSView *frame = frameOf(panel);
        NSUInteger at = [frames() indexOfObject:frame], count = frames().count;
        act(frame, @"frame.actions.close", nil);
        CHECK(console.visible && !frameOf(panel) && panel.window != console && !cw.visible && title() == show && leftover(panel) == 0 &&
                  frames().count + 1 == count,
              "Containment: its frame closed: %s hidden, out of the console, no least sizes left (%d)", p.name, leftover(panel));
        CHECK(![console.contentViewController.childViewControllers containsObject:vc] && cw.contentViewController == vc,
              "Containment: %s, its frame closed: its view controller no longer the console's child, its own window's content again", p.name);
        CHECK(NSEqualRects(cw.frame, ownFrame), "Containment: %s, its frame closed: its own window's frame as it was (%s, was %s)", p.name,
              NSStringFromRect(cw.frame).UTF8String, NSStringFromRect(ownFrame).UTF8String);
        if (p.hidden) p.hidden(panel);
        toggle(item);
        NSUInteger again = [frames() indexOfObject:frameOf(panel)];
        CHECK(panel.window == console && again == at && frames().count == count && !cw.visible && title() == hide,
              "Containment: %s shown again from the Panels menu, in its place (frame %lu, was %lu)", p.name, (unsigned long)again,
              (unsigned long)at);

        // The console closed: not shown, its view back in its own window, its window's frame as it was.
        [console performClose:nil];
        pump(0.3);
        CHECK(!console.visible && !cw.visible && panel.window == cw && cw.contentView == panel && title() == show && leftover(panel) == 0,
              "Containment: the console closed: %s not shown, back in its own window, no least sizes left (%s, %s, %d)", p.name,
              panel.window == cw ? "its window" : panel.window ? "another window" : "no window", title().c_str(), leftover(panel));
        toggle(item);
        CHECK(cw.visible && panel.window == cw && title() == hide && NSEqualRects(cw.frame, ownFrame),
              "Containment: then %s on its own again, in its own window, its frame as it was (%s, was %s)", p.name,
              NSStringFromRect(cw.frame).UTF8String, NSStringFromRect(ownFrame).UTF8String);
        toggle(item);

        // A layout: Start Logging again puts it in its place from the arrangement, not in its own window.
        run("Start Logging");
        pump(0.5);
        CHECK(console.visible && panel.window == console && frameOf(panel) && !cw.visible && title() == hide,
              "Containment: Start Logging again: %s in its frame from the layout", p.name);
        [console performClose:nil];
        pump(0.3);

        // Night Mode across the moves: on while it is on its own (its window's filter), then into the console (the console's
        // filter only: its own taken off), then on its own again (its window's again).
        toggle(item);
        run("Night Mode");
        pump(0.2);
        int alone = filtersAbove(panel), aloneOwn = (int)panel.contentFilters.count;
        bool aloneDark = dark(panel);
        run("Start Logging");
        pump(0.5);
        int docked = filtersAbove(panel), dockedOwn = (int)panel.contentFilters.count;
        bool dockedDark = dark(panel) && panel.window == console;
        [console performClose:nil];
        pump(0.3);
        toggle(item);
        int back = filtersAbove(panel), backOwn = (int)panel.contentFilters.count;
        bool backDark = dark(panel) && panel.window == cw && cw.visible;
        run("Night Mode");
        pump(0.2);
        CHECK(alone == 1 && aloneOwn == 1 && aloneDark && docked == 1 && dockedOwn == 0 && dockedDark && back == 1 && backOwn == 1 &&
                  backDark && filtersAbove(panel) == 0,
              "Containment: Night Mode on across the moves: %s on its own tinted by its window (%d, %d), docked by the console only (%d, %d), on "
              "its own again by its window (%d, %d); off, none (%d)",
              p.name, alone, aloneOwn, docked, dockedOwn, back, backOwn, filtersAbove(panel));
        toggle(item);
    };
    // The Interactive Map's first open, into the console by Start Logging, before the panels' checks below open it: its dividers
    // where they were left (seedIni: the sidebar 340 wide, the selected panel 250, the list 150 high) restored to its frame
    // (MapWindow.mm, once, as it first opens: while it is in the console its own window's layoutIfNeeded lays none of it out, the
    // console does); its list shown in Map Focus, hidden while the Log Table is beside it, and at its height again when that frame
    // closes. Its timers captured as they are made: its sun's minute, fired by its checks below.
    NSTimer *mapSunTimer = nil;
    {
        captureTimers(true);
        run("Start Logging");
        pump(0.5);
        console = windowIdentified(@"console.window");
        NSWindow *own = windowIdentified(@"map.window");
        NSView *root = panelView(own);
        NSView *sidebar = viewWithIdentifier(root, @"map.sidebar"), *selected = viewWithIdentifier(root, @"map.selected"),
               *list = viewWithIdentifier(root, @"map.list");
        auto sizes = [&]() {
            return std::string([NSString stringWithFormat:@"sidebar %.0f%@, selected %.0f%@, list %.0f%@", NSWidth(sidebar.frame),
                                                          sidebar.hidden ? @" (hidden)" : @"", NSWidth(selected.frame),
                                                          selected.hidden ? @" (hidden)" : @"", NSHeight(list.frame),
                                                          list.hidden ? @" (hidden)" : @""].UTF8String);
        };
        // Start Logging's Map: On the Air, the last five minutes' spots, plain DX, at 2.5× about the Home View you set (seeded at 43.07 N,
        // 89.4 W), once its frame is laid out (map::showForLogging, after the console opens). Where its middle then is (measured): the
        // Home View's latitude, and 28.15 W, its frame laid out again after it was centred (the map keeps its west edge as its frame
        // widens); or about the Home View itself, 89.4 W, when its frame was laid out before (as a probe that lays the Map out at each
        // notification makes it; 90.2 W measured, a degree being 3.5 points here). Its latitude: the Home View's, or, in a map too
        // low to put it in the middle at 2.5× (the Map at its least in this frame, 508 × 385: half its height 55° tall), as far
        // north as the map goes, its top edge at the pole (the Map never shows past it: clampCenter).
        NSView *map = nil;
        std::function<void(NSView *)> seekMap = [&](NSView *v) {
            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) map = v;
            for (NSView *k in v.subviews)
                if (!map) seekMap(k);
        };
        if (root) seekMap(root);
        double lon = 0, lat = 0, zoom = 0;
        BOOL known = NO;
        if (map) {
            SEL sel = NSSelectorFromString(@"viewLon:lat:zoom:");
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[map methodSignatureForSelector:sel]];
            inv.target = map;
            inv.selector = sel;
            double *lonAt = &lon, *latAt = &lat, *zoomAt = &zoom;
            [inv setArgument:&lonAt atIndex:2];
            [inv setArgument:&latAt atIndex:3];
            [inv setArgument:&zoomAt atIndex:4];
            [inv invoke];
            [inv getReturnValue:&known];
        }
        double topLon = 0, topLat = 0;  // the top edge's middle
        if (map)
            ((BOOL (*)(id, SEL, NSPoint, double *, double *))objc_msgSend)(map, NSSelectorFromString(@"lonLatAt:lon:lat:"),
                                                                          NSMakePoint(NSMidX(map.bounds), NSMaxY(map.bounds) - 0.5),
                                                                          &topLon, &topLat);
        bool atPole = topLat > 89.5 && lat < 43.07;
        NSSegmentedControl *workflow = (NSSegmentedControl *)viewWithIdentifier(root, @"map.workflow");
        NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(root, @"map.filter.age");
        CHECK(map.window == console && known && (std::fabs(lon + 28.15) < 0.5 || std::fabs(lon + 89.4) < 1) &&
                  (std::fabs(lat - 43.07) < 0.5 || atPole) && std::fabs(zoom - 2.5) < 0.01 &&
                  workflow.selectedSegment == 1 && age.indexOfSelectedItem == 1,
              "Containment: Start Logging: the Interactive Map docked, On the Air, the last 5 minutes, the hunt as ticked, at %.2f× "
              "about %.2f, "
              "%.2f (the Home View%s; %s)",
              zoom, lat, lon, atPole ? ", as far north as the map goes, its top at the pole" : "", known ? "known" : "not known");
        const std::string first = sizes();
        auto placed = [&](bool listed) {
            return root.window == console && !sidebar.hidden && !selected.hidden && list.hidden == !listed &&
                   (!listed || NSHeight(list.frame) == 150) && NSWidth(sidebar.frame) == 340 && NSWidth(selected.frame) == 250;
        };
        bool restored = placed(true);  // Map Focus: no Log Table beside it, its list shown
        NSMenuItem *logOption = nil;  // Layout Options' Log Table: ticked, it joins the Map's layout
        std::function<void(NSMenu *)> seekOption = [&](NSMenu *m) {
            [m.delegate menuNeedsUpdate:m];
            for (NSMenuItem *mi in m.itemArray) {
                if (mi.action == NSSelectorFromString(@"frameToggled:") && [mi.title isEqualToString:@"Log Table"]) logOption = mi;
                if (mi.submenu && !logOption) seekOption(mi.submenu);
            }
        };
        auto tickLog = [&] {
            logOption = nil;
            seekOption(NSApp.mainMenu);
            if (logOption) [logOption.menu performActionForItemAtIndex:[logOption.menu indexOfItem:logOption]];
            pump(0.3);
        };
        tickLog();
        const std::string beside = sizes();
        bool hidden = logOption && placed(false);  // the Log Table beside it: its list hidden
        tickLog();  // its frame closed: the Map's list shows again
        const std::string without = sizes();
        bool listBack = placed(true);
        CHECK(restored && hidden && listBack,
              "Containment: the Interactive Map's first open, docked (Start Logging, Map Focus): its dividers where they were left (%s); "
              "the Log Table ticked into the layout, beside it: its list hidden (%s); its frame closed: its list again at its height (%s)",
              first.c_str(), beside.c_str(), without.c_str());
        [console performClose:nil];
        pump(0.3);
        for (NSTimer *t in gScheduledMade)
            if (t.timeInterval == 60 && t.valid) mapSunTimer = t;
        captureTimers(false);
    }
    hostedPanelChecks({"Clocks", @"org.nextpad.adiflint.panels.clocks", [] { return windowIdentified(@"clocks.window"); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"clocks.shelf").superview; }, NSViewController.class, {220, 100},
                     false, nullptr, nullptr, "Uhren", NSZeroSize});
    NSWindow *cw = windowIdentified(@"clocks.window");
    NSView *shelf = cw ? viewWithIdentifier(cw.contentView, @"clocks.shelf") : nil;

    // The six 12-hour clocks seedIni wrote, on their own, in the console and on their own again, each time on screen and ticking;
    // then one display without its colour, the state that crashed a clock: an AM/PM display that threw in drawRect, which AppKit
    // makes a crash. It draws nothing then, as its segments do, and the clocks go on.
    {
        auto displays = [&](NSWindow *in) {  // the clocks' LED displays in a window that show AM or PM, their clocks ticking
            NSMutableArray<NSView *> *out = [NSMutableArray array];
            std::function<void(NSView *)> walk = [&](NSView *v) {
                if ([v.identifier isEqualToString:@"clock.digits"] && [[v valueForKey:@"meridiem"] length] == 2 &&
                    [[v.superview.superview valueForKey:@"timer"] isValid])
                    [out addObject:v];
                for (NSView *k in v.subviews) walk(k);
            };
            if (in) walk(in.contentView);
            return out;
        };
        toggleClocks();  // on its own, from the Panels menu
        pump(3);         // on screen: each display drawn again each second
        NSUInteger own = displays(cw).count;
        CHECK(cw.visible && shelf.window == cw && own == 6,  // on screen, though another app's window may cover it
              "Containment: the owner's six 12-hour clocks on their own, on screen and ticking for 3 s (%lu showing AM or PM; %s, %s)",
              (unsigned long)own, cw.visible ? "visible" : "not visible",
              shelf.window == cw ? "its window" : shelf.window ? "another window" : "no window");
        run("Start Logging");  // into the console: in its frame from the layout
        pump(2);
        NSUInteger docked = displays(console).count;
        CHECK(console.visible && shelf.window == console && docked == 6, "Containment: then docked, ticking for 2 s in the console (%lu)",
              (unsigned long)docked);
        [console performClose:nil];  // out of the console: back in its own window, then shown on its own again
        pump(0.3);
        toggleClocks();
        pump(2);
        NSArray<NSView *> *undocked = displays(cw);
        CHECK(cw.visible && shelf.window == cw && undocked.count == 6 && menuTitle() == "Hide Clocks",
              "Containment: then undocked, on its own again and ticking for 2 s (%lu)", (unsigned long)undocked.count);
        NSView *bare = undocked.firstObject;
        [bare setValue:nil forKey:@"lit"];
        [cw displayIfNeeded];  // drawn without its colour now, covered or not; then the others go on with theirs
        pump(1.5);
        CHECK(bare && bare.window == cw && ![bare valueForKey:@"lit"] && displays(cw).count == 6 && cw.visible,
              "Containment: an AM/PM display without its colour is drawn (as nothing) and the clocks go on");
        toggleClocks();
    }
    {  // Clocks' own window where you put it, at the size you made it: on its own, moved and made larger, then closed and shown again,
       // then in the console (Start Logging) and back (the console closed, shown on its own again): the same frame each time. Put
       // back as it was.
        toggleClocks();
        const NSRect was = cw.frame;
        [cw setFrame:NSMakeRect(NSMinX(was) + 40, NSMinY(was) - 30, NSWidth(was) + 60, NSHeight(was) + 40) display:YES];
        const NSRect put = cw.frame;
        toggleClocks();
        toggleClocks();
        const NSRect reopened = cw.frame;
        run("Start Logging");
        pump(0.5);
        const bool docked = console.visible && shelf.window == console && !cw.visible;
        [console performClose:nil];
        pump(0.3);
        toggleClocks();
        const NSRect back = cw.frame;
        const bool shownBack = cw.visible && shelf.window == cw;
        [cw setFrame:was display:YES];
        toggleClocks();
        CHECK(!NSEqualRects(put, was) && NSEqualRects(reopened, put) && docked && shownBack && NSEqualRects(back, put) && !cw.visible,
              "Containment: Clocks' own window kept where you put it and its size: closed and shown again (%s), docked and back (%s), as "
              "you left it (%s)",
              NSStringFromRect(reopened).UTF8String, NSStringFromRect(back).UTF8String, NSStringFromRect(put).UTF8String);
    }

    // Sync Activity: its content its tool pane. While it shows, in the console too, it refreshes when the applications or Sync
    // change; not while its frame is closed (SyncActivity.mm's two observers). Each label is written over first: only a refresh
    // puts it back.
    auto refreshed = [](NSView *panel, NSString *ident, NSString *notification) {
        NSTextField *label = (NSTextField *)viewWithIdentifier(panel, ident);
        NSString *was = label.stringValue ?: @"";
        label.stringValue = @"(stale)";
        [NSNotificationCenter.defaultCenter postNotificationName:notification object:nil];
        pump(0.2);
        return label && was.length && [label.stringValue isEqualToString:was];
    };
    hostedPanelChecks({"Sync Activity", @"org.nextpad.adiflint.panels.activity", [] { return windowTitled(@"Sync Activity"); },
                     [](NSWindow *w) { return findTable(w.contentView).enclosingScrollView.superview; }, NSClassFromString(@"ADIFToolPane"),
                     {460, 240}, true,
                     [&](NSView *panel) {
                         bool apps = refreshed(panel, @"activity.applications", @"ADIFApplicationsChanged"),
                              sync = refreshed(panel, @"activity.sync", @"ADIFSyncChangedNotification");
                         CHECK(apps && sync,
                               "Containment: Sync Activity docked: refreshed when the applications change (%s) and when Sync does (%s)",
                               apps ? "yes" : "no", sync ? "yes" : "no");
                     },
                     [&](NSView *panel) {
                         bool apps = refreshed(panel, @"activity.applications", @"ADIFApplicationsChanged"),
                              sync = refreshed(panel, @"activity.sync", @"ADIFSyncChangedNotification");
                         CHECK(!apps && !sync, "Containment: Sync Activity with its frame closed: not refreshed (%s, %s)",
                               apps ? "refreshed" : "not", sync ? "refreshed" : "not");
                     },
                     "Synchronisierungsaktivität", NSZeroSize});
    // “Elmer” Operating Aids: its content its scroll view, in a view controller of its own (ADIFAidsPanel).
    hostedPanelChecks({"“Elmer” Operating Aids", @"org.nextpad.adiflint.panels.aids", [] { return windowIdentified(@"aids.window"); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"aids").enclosingScrollView; },
                     NSClassFromString(@"ADIFAidsPanel"), {300, 90}, false, nullptr, nullptr, "„Elmer“-Betriebshilfen", NSZeroSize});
    // The Static Map: its view kept by its module, in a plain view controller. In the console it is drawn again when New QSO's
    // contact changes (its view's own observer), as on its own: its caption, its tooltip as it draws, written over first, so only
    // drawing puts one back.
    hostedPanelChecks({"Static Map", @"org.nextpad.adiflint.panels.contactmap", [] { return windowTitled(@"Static Map"); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"contactmap.spotinfo").superview; }, NSViewController.class,
                     {240, 160}, false,
                     [&](NSView *panel) {
                         bool typed = typeCall(@"JA1XYZ");
                         [panel.window displayIfNeeded];
                         NSString *first = [panel.toolTip copy] ?: @"";
                         panel.toolTip = @"(stale)";
                         typeCall(@"DL1ABC");
                         [panel.window displayIfNeeded];
                         NSString *now = panel.toolTip ?: @"";
                         CHECK(typed && [first hasPrefix:@"Approximate home location: "] && [now hasPrefix:@"Approximate home location: "] &&
                                   ![now isEqualToString:first],
                               "Containment: the Static Map docked: drawn again when New QSO's contact changes (%s, then %s)",
                               first.UTF8String, now.UTF8String);
                         typeCall(@"");
                     },
                     nullptr, "Statische Karte", NSZeroSize});
    // QSO Details: its view kept by its module, in a plain view controller. Worked out only while it shows
    // (newqso::updateQsoDetails asks qsodetails::shown()), in the console too, as on its own; not while its frame is closed.
    auto detailsCall = [](NSView *panel) {  // the call QSO Details was last worked out for
        return std::string(((NSTextField *)viewWithIdentifier(panel, @"qsodetails.call")).stringValue.UTF8String ?: "");
    };
    hostedPanelChecks({"QSO Details", @"org.nextpad.adiflint.panels.qsodetails", [] { return windowTitled(@"QSO Details"); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"qsodetails.stack").superview; }, NSViewController.class,
                     {320, 200}, false,
                     [&](NSView *panel) {
                         bool typed = typeCall(@"W9DOC");
                         CHECK(typed && detailsCall(panel) == "W9DOC",
                               "Containment: QSO Details docked: worked out for the call typed in New QSO (%s)", detailsCall(panel).c_str());
                     },
                     [&](NSView *panel) {
                         typeCall(@"W9HID");
                         CHECK(detailsCall(panel) == "W9DOC", "Containment: QSO Details with its frame closed: not worked out (%s, for W9HID)",
                               detailsCall(panel).c_str());
                         typeCall(@"");  // not worked out either: it opens again for no call, as it first showed (its window sized for that)
                     },
                     "QSO-Details", NSZeroSize});
    typeCall(@"");

    // Spots: its content its tool pane. While it shows, in the console too, its minute's refresh fetches the spots
    // again and a change to the log marks them again (ActivationsSpots.mm's timer and documentChanged, its host asked whether it
    // shows); neither while its frame is closed. Its minute is fired here, not waited for: its timer captured as the panel makes it.
    NSString *moreSpots = [tmp stringByAppendingPathComponent:@"containment-spots"];  // the fixture's POTA spots and a newer one, N9NEW
    {
        [[NSFileManager defaultManager] createDirectoryAtPath:[moreSpots stringByAppendingPathComponent:@"pota"]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        NSMutableArray *list = [[NSJSONSerialization
            JSONObjectWithData:[NSData dataWithContentsOfFile:[@(argv[2]) stringByAppendingPathComponent:@"pota/spots.json"]]
                       options:NSJSONReadingMutableContainers
                         error:nil] mutableCopy];
        NSMutableDictionary *newer = [list.firstObject mutableCopy];
        newer[@"spotId"] = @99;
        newer[@"activator"] = @"N9NEW";
        newer[@"spotTime"] = @"2026-10-07T21:15:00";
        if (newer) [list insertObject:newer atIndex:0];
        [[NSJSONSerialization dataWithJSONObject:list ?: @[] options:0 error:nil]
            writeToFile:[moreSpots stringByAppendingPathComponent:@"pota/spots.json"]
             atomically:YES];
    }
    auto spotRows = [](NSView *panel) {
        NSTableView *t = findTable(panel);
        return t ? (long)[t.dataSource numberOfRowsInTableView:t] : -1L;
    };
    auto worked = [](NSView *panel, NSString *call) -> std::string {  // a spot's Needed column: NEW park, worked, today...
        NSTableView *t = findTable(panel);
        for (NSInteger r = 0; t && r < [t.dataSource numberOfRowsInTableView:t]; ++r)
            if ([cell(t, r, @"1") isEqualToString:call]) return cell(t, r, @"5").UTF8String ?: "";
        return "(no spot)";
    };
    auto minuteTimers = []() {  // the repeating timers of a minute made while captured: Spots' refresh
        int k = 0;
        for (NSTimer *t in gTimersMade) k += t.timeInterval == 60;
        return k;
    };
    auto minute = [&](NSView *panel, NSString *dir) {  // its minute's refresh, the spots read from `dir`: its rows after it
        long was = spotRows(panel);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", dir.UTF8String, 1);
        for (NSTimer *t in gTimersMade)
            if (t.timeInterval == 60 && t.valid) [t fire];
        waitUntil([&] { return spotRows(panel) != was; });
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
        return spotRows(panel);
    };
    // WG0Y logged today on 20m (its spot's band): its Needed column then; the log put back. Showing, the change is waited for (to 10 s,
    // under load); closed, nothing may change, which can't be waited for: a fixed wait.
    auto loggedToday = [&](NSView *panel, bool shows) {
        std::string was = H.doc, before = worked(panel, @"WG0Y");
        auto settle = [&](bool changed) {
            if (shows) waitUntil([&] { return (worked(panel, @"WG0Y") != before) == changed; }, 10);
            else pump(1.2);
        };
        H.doc += "<QSO_DATE:8>" + utcDate() + " <TIME_ON:4>1200 <CALL:4>WG0Y <BAND:3>20m <MODE:2>CW <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        settle(true);
        std::string marked = worked(panel, @"WG0Y");
        H.doc = was;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        settle(false);
        return marked;
    };
    captureTimers(true);  // its timer, as it is made (it first opens on its own)
    hostedPanelChecks({"Spots", @"org.nextpad.adiflint.panels.spots", [] { return windowTitled(@"Spots"); },
                     [](NSWindow *w) { return findTable(w.contentView).enclosingScrollView.superview; }, NSClassFromString(@"ADIFToolPane"),
                     {400, 220}, true,
                     [&](NSView *panel) {
                         long before = spotRows(panel), after = minute(panel, moreSpots);
                         std::string was = worked(panel, @"WG0Y"), marked = loggedToday(panel, true);
                         CHECK(minuteTimers() == 1 && before == 5 && after == 6 && was == "NEW park" && marked == "today",
                               "Containment: Spots docked: its minute's refresh fetches the spots again (%ld, then %ld; %d timer), "
                               "and a change to the log marks them again (WG0Y %s, then %s)",
                               before, after, minuteTimers(), was.c_str(), marked.c_str());
                     },
                     [&](NSView *panel) {
                         long before = spotRows(panel), after = minute(panel, moreSpots);
                         std::string was = worked(panel, @"WG0Y"), marked = loggedToday(panel, false);
                         CHECK(before == 5 && after == 5 && was == "NEW park" && marked == "NEW park",
                               "Containment: Spots with its frame closed: neither refreshed (%ld, then %ld) nor marked again "
                               "(WG0Y %s, then %s)",
                               before, after, was.c_str(), marked.c_str());
                     },
                     "Spots", NSZeroSize});
    {  // The Spots panel wants the spot feeds while it shows (the hunt lists the DX cluster's spots with the activators, bv-14): on
       // its own, Spothole's timer runs; hidden, it stops. Then its frame in Start Logging's layout closed, so that the Map's checks
       // below see the feeds the Map alone wants.
        auto feedsRunning = []() {
            for (NSTimer *t in gScheduledMade)
                if (t.valid && (t.timeInterval == 120 || t.timeInterval == 300)) return true;
            return false;
        };
        NSMenuItem *spotsItem = panelsMenuItem(@"org.nextpad.adiflint.panels.spots");
        const bool idle = !feedsRunning();
        toggle(spotsItem);
        pump(0.3);
        const bool alone = feedsRunning();
        NSWindow *sw = windowTitled(@"Spots");
        NSView *sp = sw ? findTable(sw.contentView).enclosingScrollView.superview : nil;
        toggle(spotsItem);
        pump(0.3);
        const bool hidden = !feedsRunning();
        run("Start Logging");
        pump(0.5);
        if (NSView *f = frameOf(sp)) act(f, @"frame.actions.close", nil);
        const bool gone = sp && !frameOf(sp);
        [console performClose:nil];
        pump(0.3);
        CHECK(idle && alone && hidden && gone,
              "Containment: the Spots panel on its own starts the spot feeds (%s, then %s), hidden stops them (%s); its frame closed in "
              "Start Logging's layout (%s)",
              idle ? "off" : "on", alone ? "on" : "off", hidden ? "stopped" : "still on", gone ? "closed" : "not closed");
    }
    captureTimers(false);

    // The Log Table: its content its tool pane, a spreadsheet. While it shows, in the console too, it follows the log: its columns
    // made again when the log's fields change (LogTable.mm's tableRefresh, its host asked whether it shows); not while its frame
    // is closed. In the console its table takes the keyboard in the console's window, keeps its selection on its record when a
    // record arrives above it, and keeps a cell's edit while rows arrive, the edit then written to the log; Add Field's name box
    // takes the keyboard and gives it back (LogTableEditing.mm, through its host). Its edit checks (editChecks) run there too.
    auto columnOf = [](NSTableView *t, NSString *title) -> NSInteger {  // its column's identifier (its model column), or -1
        for (NSTableColumn *c in t.tableColumns)
            if ([c.title isEqualToString:title]) return c.identifier.integerValue;
        return -1;
    };
    auto withRecord = [&](const std::string &record, bool first) {  // a record added to the log, first or last; the log as it was
        std::string was = H.doc;
        size_t at = first ? H.doc.find("<EOH>\n") + 6 : H.doc.size();
        H.doc.insert(at, record);
        notify(SCN_MODIFIED, 0, (intptr_t)at, SC_MOD_INSERTTEXT);
        pump(1.2);
        return was;
    };
    auto putBack = [&](const std::string &was) {
        H.doc = was;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        pump(1.2);
    };
    auto calls = [](const std::string &call) {  // the records with CALL `call`
        std::string tag = "<CALL:" + std::to_string(call.size()) + ">" + call + " ";
        size_t k = 0;
        for (size_t at = H.doc.find(tag); at != std::string::npos; at = H.doc.find(tag, at + 1)) ++k;
        return k;
    };
    const std::string rstRecord = "<QSO_DATE:8>20261001 <TIME_ON:4>1200 <CALL:4>K9RS <BAND:3>20m <MODE:2>CW <RST_RCVD:3>579 <EOR>\n";
    hostedPanelChecks({"Log Table", @"org.nextpad.adiflint.panels.logtable", [] { return windowTitled(@"Log Table"); },
                     [](NSWindow *w) { return findTable(w.contentView).enclosingScrollView.superview; }, NSClassFromString(@"ADIFToolPane"),
                     {380, 240}, true,
                     [&](NSView *panel) {
                         NSTableView *gt = findTable(panel);
                         id grid = gt.delegate;  // its records table (UI/RecordsTable)
                         std::string was = withRecord(rstRecord, false);
                         bool added = columnOf(gt, @"RST_RCVD") >= 0;
                         putBack(was);
                         bool gone = columnOf(gt, @"RST_RCVD") < 0;
                         CHECK(added && gone,
                               "Containment: the Log Table docked: its columns made again when the log's fields change (RST_RCVD %s, then %s)",
                               added ? "added" : "not added", gone ? "gone" : "still there");

                         // The keyboard: its table the console's first responder, in the console's window. A record arriving above the
                         // selected one: the selection stays on its record.
                         const NSInteger rows = [gt.dataSource numberOfRowsInTableView:gt], callColumn = columnOf(gt, @"CALL");
                         NSString *callId = [NSString stringWithFormat:@"%ld", (long)callColumn];
                         [gt selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
                         NSString *chosen = [cell(gt, 2, callId) copy];
                         BOOL took = [console makeFirstResponder:gt];
                         bool keyboard = took && gt.window == console && console.firstResponder == gt;
                         was = withRecord("<QSO_DATE:8>20240101 <TIME_ON:4>0000 <CALL:4>K9UP <BAND:3>20m <MODE:2>CW <EOR>\n", true);
                         bool arrived = [gt.dataSource numberOfRowsInTableView:gt] == rows + 1;
                         bool selection = gt.numberOfSelectedRows == 1 && [cell(gt, gt.selectedRow, callId) isEqualToString:chosen] &&
                                          console.firstResponder == gt;
                         putBack(was);
                         CHECK(keyboard && arrived && selection && gt.numberOfSelectedRows == 1 &&
                                   [cell(gt, gt.selectedRow, callId) isEqualToString:chosen],
                               "Containment: the Log Table docked: its table the console's first responder (%s), its selection kept on its "
                               "record (%s) when a record arrives above it (%s)",
                               keyboard ? "in the console's window" : "not", chosen.UTF8String, selection ? "kept" : "lost");

                         // Typing in it: a key starts editing the active cell (CALL) with it, the field editor the console's first
                         // responder, and the rest is typed in. Rows that arrive meanwhile (a record logged at the end) wait for the edit,
                         // which Return writes to the log, in the record it was typed in; then they show.
                         [grid setValue:@(callColumn) forKey:@"activeColumn"];
                         const size_t had = calls(chosen.UTF8String);
                         [console sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                                         windowNumber:console.windowNumber context:nil characters:@"W"
                                          charactersIgnoringModifiers:@"W" isARepeat:NO keyCode:13]];
                         auto editing = [&]() -> NSTextField * {  // the cell being edited: the console's field editor's delegate
                             id fr = console.firstResponder;
                             id f = [fr isKindOfClass:NSTextView.class] ? ((NSTextView *)fr).delegate : nil;
                             return [f isKindOfClass:NSTextField.class] && [(NSView *)f isDescendantOf:gt] ? (NSTextField *)f : nil;
                         };
                         NSTextField *edited = editing();
                         NSTextView *editor = edited ? (NSTextView *)console.firstResponder : nil;
                         bool started = edited && [gt rowForView:edited] == gt.selectedRow &&
                                        [gt columnForView:edited] == [gt columnWithIdentifier:callId] && [editor.string isEqualToString:@"W"];
                         [editor insertText:@"9MID" replacementRange:NSMakeRange(NSNotFound, 0)];
                         was = withRecord("<QSO_DATE:8>20261002 <TIME_ON:4>1200 <CALL:5>K9ARR <BAND:3>20m <MODE:2>CW <EOR>\n", false);
                         bool kept = edited && editing() == edited && console.firstResponder == editor && [editor.string isEqualToString:@"W9MID"] &&
                                     [gt.dataSource numberOfRowsInTableView:gt] == rows;
                         [editor doCommandBySelector:@selector(insertNewline:)];
                         pump(1.2);
                         bool written = calls("W9MID") == 1 && calls(chosen.UTF8String) + 1 == had && !editing() &&
                                        console.firstResponder == gt && [gt.dataSource numberOfRowsInTableView:gt] == rows + 1;
                         putBack(was);
                         CHECK(started && kept && written,
                               "Containment: the docked Log Table's cell takes typing (%s), keeps it while rows arrive (%s), and Return writes it "
                               "to its record in the log, the rows then shown (%s)",
                               started ? "W, the field editor the console's first responder" : "not", kept ? "W9MID" : "lost",
                               written ? "written" : "not written");

                         // Add Field...: its name box takes the keyboard, given back once the column is added; the column then removed
                         // (no record has it).
                         NSMenu *headings = gt.headerView.menu;
                         NSInteger addItem = [headings indexOfItemWithTitle:@"Add Field…"];
                         if (addItem >= 0) [headings performActionForItemAtIndex:addItem];
                         pump(0.1);
                         NSMutableArray *combos = [NSMutableArray array];
                         collect(panel, NSComboBox.class, combos);
                         NSComboBox *name = nil;
                         for (NSComboBox *c in combos)
                             if ([c.placeholderString isEqualToString:@"e.g. RST_SENT"]) name = c;
                         id fr = console.firstResponder;
                         bool nameKeys = name && name.window == console && [fr isKindOfClass:NSTextView.class] &&
                                         ((NSTextView *)fr).delegate == (id)name;
                         name.stringValue = @"rst_sent";
                         [findButton(panel, @"Add Column") performClick:nil];
                         pump(0.1);
                         bool column = columnOf(gt, @"RST_SENT") >= 0 && console.firstResponder == console;
                         void (^menuOpen)(NSInteger) = [grid valueForKey:@"onHeaderMenuOpen"];
                         if (menuOpen) menuOpen(columnOf(gt, @"RST_SENT"));
                         NSInteger removeItem = [headings indexOfItemWithTitle:@"Remove RST_SENT from Every Record"];
                         if (removeItem >= 0) [headings performActionForItemAtIndex:removeItem];
                         pump(0.1);
                         CHECK(nameKeys && column && columnOf(gt, @"RST_SENT") < 0,
                               "Containment: the docked Log Table's Add Field: its name box the console's first responder (%s), the keyboard "
                               "given back once the column is added (%s); removed again",
                               nameKeys ? "yes" : "no", column ? "yes" : "no");
                         [console makeFirstResponder:nil];

                         // An edit goes into the record edited, or into none, in the console as on its own; its frame closed
                         // mid-edit too.
                         editChecks("docked", [&]() -> NSView * { return panel; }, [&]() {
                             act(frameOf(panel), @"frame.actions.close", nil);
                             toggle(panelsMenuItem(@"org.nextpad.adiflint.panels.logtable"));
                         });
                     },
                     [&](NSView *panel) {
                         NSTableView *gt = findTable(panel);
                         std::string was = withRecord(rstRecord, false);
                         bool added = columnOf(gt, @"RST_RCVD") >= 0;
                         putBack(was);
                         CHECK(!added, "Containment: the Log Table with its frame closed: not made again (RST_RCVD %s)",
                               added ? "added" : "not added");
                     },
                     "Logtabelle", NSZeroSize});

    // Spot Configuration and Your Station: Settings' Spots and Station sections as panels of their own (Settings/SectionPanels.mm),
    // each one's content an ADIFSectionPanel. As the panel opens, in the console too, the section's controls move into it, and
    // Settings says where they are (its ".away" note, with Show It); they go back to Settings, and its heading offers the panel
    // again (".openpanel"), when the panel closes: on its own, when its window closes; in the console, when the console closes its
    // frame, closes, or puts it out (a layout, its frame's menu). Its host tells it so either way (ADIFPanelClosedNotification, for
    // its window's closing and for its frame's). Moved without closing (into the console, between frames, behind a tab), the
    // controls stay in the panel.
    struct Section {
        const char *name;   // the panel's
        NSString *group;    // its Settings group
        NSString *control;  // one of its controls
        NSString *field;    // a field in it to type in
        NSString *menuItem; // its Panels menu item
        NSString *window;   // its own window's identifier
        bool saves;         // what is typed is kept when the field is left (Your Station's)
    };
    const Section spotsSection{"Spot Configuration", @"settings.spots", @"settings.spots.spothole", @"settings.spots.pskcall",
                               @"org.nextpad.adiflint.panels.spotsources", @"settings.panel.spotsources", false};
    const Section stationSection{"Your Station", @"settings.station", @"settings.station.call", @"settings.station.call",
                                 @"org.nextpad.adiflint.panels.station", @"settings.panel.station", true};
    {  // The Map's Map Display... before Settings was ever made: Settings made, and shown at Map Display (settingsAtMapDisplay).
       // Then put away at the page Settings shows first, and the Map closed, as they were.
        bool unmade = !settingsWindow();
        bool mapWas = windowIdentified(@"map.window").visible;
        openPanel(@"map");
        pump(0.3);
        NSWindow *mapW = windowIdentified(@"map.window");
        NSMenuItem *item = mapW ? moreItem(@"map.display.open") : nil;  // the Map's More: Map Display...
        watchFront();
        chooseMore(@"map.display.open");
        std::string said;
        bool shown = settingsWindow() && settingsAtMapDisplay(&said);
        CHECK(unmade && item && shown, "Containment: Map Display... with Settings never made: made, and shown at Map Display (%s)", said.c_str());
        if (settingsWindow()) showSettingsPage(@"station");
        doneWithSettings();
        if (!mapWas) [mapW performClose:nil];
        pump(0.2);
        CHECK(mapDisplayGroupsOpen(tmp) == "colours,sun",
              "Containment: Settings made and shown at Map Display: mapStyleGroupsOpen as seeded (%s: reserved, never read or written)",
              mapDisplayGroupsOpen(tmp).c_str());
    }
    run("Settings...");  // Settings' window, where the sections are when not lent: made, then put away (its views are what is asked)
    pump(0.3);
    NSWindow *setW = settingsWindow();
    doneWithSettings();
    auto settingsHas = [&](NSString *ident) { return viewWithIdentifier(setW.contentView, ident) != nil; };
    auto lentTo = [&](const Section &s, NSView *panel) {  // its controls in the panel, Settings saying so
        return panel && viewWithIdentifier(panel, s.control) && !settingsHas(s.control) &&
               settingsHas([s.group stringByAppendingString:@".away"]);
    };
    auto backIn = [&](const Section &s, NSView *panel) {  // its controls back in Settings, no note, its heading offering the panel
        return panel && !viewWithIdentifier(panel, s.control) && settingsHas(s.control) &&
               !settingsHas([s.group stringByAppendingString:@".away"]) && settingsHas([s.group stringByAppendingString:@".openpanel"]);
    };
    auto said = [&](const Section &s, NSView *panel) {  // where its controls are, for the messages
        NSView *c = viewWithIdentifier(panel, s.control) ?: viewWithIdentifier(setW.contentView, s.control);
        NSString *where = !c ? @"nowhere" : [c isDescendantOf:panel] ? @"in the panel" : @"in Settings";
        return std::string(where.UTF8String) + (settingsHas([s.group stringByAppendingString:@".away"]) ? ", Settings' note" : ", no note");
    };
    // Its controls work where they are: a field takes the keyboard of the window the panel is in and is typed in (a key, then
    // text); Your Station keeps what was typed when the field is left. Each put back after (the field, its card closed again, the setting).
    auto works = [&](const Section &s, NSView *panel) -> std::string {
        NSWindow *in = panel.window;
        NSTextField *field = (NSTextField *)viewWithIdentifier(panel, s.field);
        NSView *card = field;  // PSKReporter's card holds its field: opened while it is typed in
        while (card && ![card respondsToSelector:NSSelectorFromString(@"setExpanded:")]) card = card.superview;
        bool opened = card && field.hiddenOrHasHiddenAncestor;
        if (opened) [card setValue:@YES forKey:@"expanded"];
        NSString *was = [field.stringValue copy] ?: @"";
        const std::string savedWas = iniValue("stationCall");
        if (!in || !field || ![in makeFirstResponder:field]) return "no keyboard";
        [in sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:in.windowNumber
                                        context:nil characters:@"K" charactersIgnoringModifiers:@"K" isARepeat:NO keyCode:40]];
        id fr = in.firstResponder;
        NSTextView *editor = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)field ? (NSTextView *)fr : nil;
        [editor insertText:@"9TYP" replacementRange:NSMakeRange(NSNotFound, 0)];
        std::string out = editor && [field.stringValue isEqualToString:@"K9TYP"] ? "typed" : "not typed";
        if (s.saves) {
            [in makeFirstResponder:nil];  // the field left: what was typed kept (Your Station keeps it as typed)
            NSTextField *status = (NSTextField *)viewWithIdentifier(panel, @"settings.station.status");
            out += iniValue("stationCall") == "K9TYP" && [status.stringValue isEqualToString:@"Saved."] ? ", saved" : ", not saved";
            field.stringValue = was;
            [field sendAction:field.action to:field.target];  // as leaving it sends
            if (iniValue("stationCall") != savedWas) out += " (not put back)";
        } else {
            [in makeFirstResponder:nil];
            field.stringValue = was;
        }
        if (opened) [card setValue:@NO forKey:@"expanded"];
        return out;
    };
    auto worksAll = [](const Section &s) { return std::string(s.saves ? "typed, saved" : "typed"); };
    auto sectionInConsole = [&](const Section &s) {
        return [&, s](NSView *panel) {
            std::string w = works(s, panel);
            CHECK(lentTo(s, panel) && panel.window == console && w == worksAll(s),
                  "Containment: %s docked: its section's controls in its frame (%s), and they work there (%s)", s.name, said(s, panel).c_str(),
                  w.c_str());
        };
    };
    auto sectionHidden = [&](const Section &s) {
        return [&, s](NSView *panel) {
            CHECK(backIn(s, panel), "Containment: %s, its frame closed: its section's controls back in Settings (%s)", s.name,
                  said(s, panel).c_str());
        };
    };
    hostedPanelChecks({"Spot Configuration", spotsSection.menuItem, [] { return windowIdentified(@"settings.panel.spotsources"); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"settings.spots.panel").enclosingScrollView; },
                     NSClassFromString(@"ADIFSectionPanel"), {340, 300}, false, sectionInConsole(spotsSection), sectionHidden(spotsSection),
                     "Spot-Konfiguration", NSZeroSize});
    hostedPanelChecks({"Your Station", stationSection.menuItem, [] { return windowIdentified(@"settings.panel.station"); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"settings.station.panel").enclosingScrollView; },
                     NSClassFromString(@"ADIFSectionPanel"), {320, 220}, false, sectionInConsole(stationSection), sectionHidden(stationSection),
                     "Ihre Station", NSZeroSize});

    // Each section panel through every way the console moves or closes it: its controls stay in it while it moves (into the
    // console from its own window, between frames, behind a tab and forward again, to a frame of its own), and go back to
    // Settings each time it is closed (another layout, the Panels menu, its frame's close, the console closed with it behind a
    // tab, and put out of its frame by its frame's menu, the other section panel chosen there). Opened in the console (the layout,
    // the Panels menu, Settings' Show It and Open Panel), its controls are in its frame and work.
    NSMutableArray<NSMenuItem *> *layouts = [NSMutableArray array];  // Layout Options' layouts
    std::function<void(NSMenu *)> findLayouts = [&](NSMenu *m) {
        [m.delegate menuNeedsUpdate:m];
        for (NSMenuItem *mi in m.itemArray) {
            if (mi.action == NSSelectorFromString(@"presetChosen:")) [layouts addObject:mi];
            if (mi.submenu) findLayouts(mi.submenu);
        }
    };
    findLayouts(NSApp.mainMenu);
    auto tabs = [](NSView *frame) -> NSSegmentedControl * {
        NSSegmentedControl *t = frame ? (NSSegmentedControl *)viewWithIdentifier(frame, @"frame.tabs") : nil;
        return t.hidden ? nil : t;
    };
    auto contents = [](NSView *frame) -> NSPopUpButton * {  // a frame's menu: what it shows
        NSMutableArray *popups = [NSMutableArray array];
        if (frame) collect(frame, NSPopUpButton.class, popups);
        for (NSPopUpButton *b in popups)
            if ([b.accessibilityLabel isEqualToString:@"Frame contents"] && !b.hidden) return b;
        return (NSPopUpButton *)nil;
    };
    auto sectionMoves = [&](const Section &s, const Section &other) {
        NSMenuItem *item = panelsMenuItem(s.menuItem), *otherItem = panelsMenuItem(other.menuItem);
        const std::string show = std::string("Show ") + s.name, hide = std::string("Hide ") + s.name;
        auto title = [&]() { return titleOf(item); };
        auto click = [&](NSString *ident) {  // a button of Settings'
            [(NSButton *)viewWithIdentifier(setW.contentView, ident) performClick:nil];
            pump(0.4);
        };

        // Moved without closing: on its own, then into the console (Start Logging's layout holds it), then a tab in another
        // frame, then behind that frame's first tab; Show It brings it forward; then to a frame of its own.
        toggle(item);
        NSWindow *cw = windowIdentified(s.window);
        NSView *panel = cw.contentView;  // its content's view, on its own (as in its frame later)
        CHECK(cw.visible && lentTo(s, panel) && title() == hide, "Containment: %s on its own: its section's controls in its window (%s)",
              s.name, said(s, panel).c_str());
        run("Start Logging");
        pump(0.5);
        CHECK(console.visible && panel.window == console && frameOf(panel) && lentTo(s, panel),
              "Containment: %s from its own window into the console (Start Logging): its section's controls stay in it (%s)", s.name,
              said(s, panel).c_str());
        NSView *elsewhere = nil;
        for (NSView *f in frames())
            if (f != frameOf(panel) && !elsewhere) elsewhere = f;
        act(elsewhere, @"frame.actions.addtab", @(s.name));
        NSView *shared = frameOf(panel);
        CHECK(shared && tabs(shared).segmentCount >= 2 && panel.window == console && lentTo(s, panel),
              "Containment: %s a tab in another frame: its section's controls stay in it (%s)", s.name, said(s, panel).c_str());
        NSSegmentedControl *t = tabs(shared);
        t.selectedSegment = 0;
        [t sendAction:t.action to:t.target];
        pump(0.4);
        CHECK(!panel.window && title() == hide && lentTo(s, panel),
              "Containment: %s behind a tab: shown, its section's controls stay in it (%s; %s)", s.name, said(s, panel).c_str(),
              title().c_str());
        click([s.group stringByAppendingString:@".showpanel"]);
        std::string w = works(s, panel);
        CHECK(panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
              "Containment: %s behind a tab, Settings' Show It: its tab in front, its section's controls there (%s), and they work (%s)",
              s.name, said(s, panel).c_str(), w.c_str());

        // Closed with it behind a tab: the console. Its controls back in Settings; Start Logging and Show It: in front again.
        t = tabs(frameOf(panel));
        t.selectedSegment = 0;
        [t sendAction:t.action to:t.target];
        pump(0.4);
        bool behind = !panel.window && title() == hide;
        [console performClose:nil];
        pump(0.3);
        CHECK(behind && !console.visible && !cw.visible && backIn(s, panel) && title() == show,
              "Containment: the console closed with %s behind a tab: its section's controls back in Settings (%s)", s.name,
              said(s, panel).c_str());
        run("Start Logging");
        pump(0.5);
        bool tabbed = !panel.window && title() == hide && lentTo(s, panel);
        click([s.group stringByAppendingString:@".showpanel"]);
        CHECK(tabbed && panel.window == console && lentTo(s, panel),
              "Containment: Start Logging: %s in its place behind a tab, its section's controls taken there; Show It: in front (%s)", s.name,
              said(s, panel).c_str());
        act(frameOf(panel), @"frame.actions.split", nil);
        CHECK(frameOf(panel) && !tabs(frameOf(panel)) && panel.window == console && lentTo(s, panel),
              "Containment: %s moved to a frame of its own: its section's controls stay in it (%s)", s.name, said(s, panel).c_str());

        // Another layout, without it: closed. Start Logging's layout again: in its frame, its controls taken there.
        NSMenuItem *another = layouts.lastObject;
        if (another) [another.menu performActionForItemAtIndex:[another.menu indexOfItem:another]];
        pump(0.5);
        CHECK(another && console.visible && !frameOf(panel) && !cw.visible && backIn(s, panel) && title() == show,
              "Containment: another layout without %s (%s): its section's controls back in Settings (%s)", s.name, another.title.UTF8String,
              said(s, panel).c_str());
        run("Start Logging");
        pump(0.5);
        w = works(s, panel);
        CHECK(panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
              "Containment: Start Logging's layout again: %s in its frame, its section's controls there (%s), and they work (%s)", s.name,
              said(s, panel).c_str(), w.c_str());

        // Closed from the Panels menu; Settings' Open Panel opens it in its place. Its frame's close; the Panels menu opens it there.
        toggle(item);
        CHECK(console.visible && !frameOf(panel) && backIn(s, panel) && title() == show,
              "Containment: %s hidden from the Panels menu while docked: its section's controls back in Settings (%s)", s.name,
              said(s, panel).c_str());
        click([s.group stringByAppendingString:@".openpanel"]);
        w = works(s, panel);
        CHECK(panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s) && title() == hide,
              "Containment: Settings' Open Panel: %s in its place in the console, its section's controls there (%s), and they work (%s)",
              s.name, said(s, panel).c_str(), w.c_str());
        act(frameOf(panel), @"frame.actions.close", nil);
        bool closed = !frameOf(panel) && backIn(s, panel);
        toggle(item);
        w = works(s, panel);
        CHECK(closed && panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
              "Containment: %s's frame closed, then shown from the Panels menu: in its place, its section's controls there (%s), and they "
              "work (%s)", s.name, said(s, panel).c_str(), w.c_str());

        // Its frame's menu: the other section panel chosen there (not in the console: its frame closed first, when it is) puts this
        // one out, its controls back in Settings, and that one's in the frame; this one chosen in that frame, the other way round.
        if (titleOf(otherItem) == std::string("Hide ") + other.name) toggle(otherItem);
        NSPopUpButton *menu = contents(frameOf(panel));
        [menu selectItemWithTitle:@(other.name)];
        [menu sendAction:menu.action to:menu.target];
        pump(0.5);
        NSWindow *ow = windowIdentified(other.window);
        NSView *otherPanel = ow ? panelView(ow) : nil;
        CHECK(menu && !frameOf(panel) && backIn(s, panel) && title() == show && otherPanel.window == console && frameOf(otherPanel) &&
                  lentTo(other, otherPanel),
              "Containment: %s's frame's menu, %s chosen: %s's section's controls back in Settings (%s), %s's in the frame (%s)", s.name,
              other.name, s.name, said(s, panel).c_str(), other.name, said(other, otherPanel).c_str());
        menu = contents(frameOf(otherPanel));
        [menu selectItemWithTitle:@(s.name)];
        [menu sendAction:menu.action to:menu.target];
        pump(0.5);
        w = works(s, panel);
        CHECK(menu && !frameOf(otherPanel) && backIn(other, otherPanel) && titleOf(otherItem) == std::string("Show ") + other.name &&
                  panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
              "Containment: and %s chosen back in that frame: %s's controls back in Settings (%s), %s's in the frame (%s), working (%s)",
              s.name, other.name, said(other, otherPanel).c_str(), s.name, said(s, panel).c_str(), w.c_str());

        // The other split in again (Start Logging's layout holds both, as before); then the console closed with both in their frames:
        // both sections' controls back in Settings.
        act(frames().firstObject, @"frame.actions.splitdown", @(other.name));
        bool both = otherPanel.window == console && frameOf(otherPanel) && lentTo(other, otherPanel) &&
                    titleOf(otherItem) == std::string("Hide ") + other.name;
        [console performClose:nil];
        pump(0.3);
        CHECK(both && !console.visible && !cw.visible && panel.window == cw && backIn(s, panel) && title() == show &&
                  backIn(other, otherPanel) && titleOf(otherItem) == std::string("Show ") + other.name,
              "Containment: the console closed with %s and %s in their frames: both sections' controls back in Settings (%s; %s)", s.name,
              other.name, said(s, panel).c_str(), said(other, otherPanel).c_str());
    };
    sectionMoves(spotsSection, stationSection);
    sectionMoves(stationSection, spotsSection);

    // New QSO: its content a view of its own (Panels/Qso/QsoPanel.mm) in a plain view controller. Shown, hidden and asked through
    // its host; what it gives the keyboard to (a field at open and after each QSO, a note appended to a field, the field being edited
    // committed before logging) goes to the window its content is in, in the console the console's; its clock (the current time in
    // QSO_DATE and TIME_ON, a timer of a second) ticks while it shows and stops when the console closes it, as when its own window
    // closes (its host tells it so: ADIFPanelClosedNotification). A note appended while it is in the console leaves the caret after
    // it, in the console's field editor.
    NSMenuItem *qsoItem = panelsMenuItem(@"org.nextpad.adiflint.panels.newqso");
    auto qsoPanel = []() -> id { return qsoWindow().delegate; };  // its ADIFQsoPanel: its window's delegate
    auto qsoTimer = [&]() -> NSTimer * {  // its clock's timer while it has one, as it was made (captured: ui::every's, in the common modes)
        NSTimer *t = [qsoPanel() valueForKey:@"timer"];
        return t && [gTimersMade containsObject:t] ? t : nil;
    };
    auto ticks = [&](NSTimer *t) {  // TIME_ON written over, the timer fired as the run loop would: the time of day back in it
        NSTextField *on = qsoControl(qsoWindow(), @"TIME_ON");
        on.stringValue = @"000000";
        [t fire];
        return on && on.stringValue.length >= 4 && ![on.stringValue isEqualToString:@"000000"];
    };
    auto kept = [&](NSTimer *t) { return t && t.valid && qsoTimer() == t && ticks(t); };  // its clock still that timer, ticking
    auto stopped = [&](NSTimer *t) { return t && !t.valid && ![qsoPanel() valueForKey:@"timer"] && !ticks(t); };  // and none since
    auto fieldOf = [](NSResponder *r) -> std::string {  // the New QSO field a first responder (or its field editor) is, by its row
        id d = [r isKindOfClass:NSTextView.class] && ((NSTextView *)r).isFieldEditor ? (id)((NSTextView *)r).delegate : (id)r;
        NSWindow *qw = qsoWindow();
        for (const std::string &name : qsoRowNames(qw))
            if (qsoControl(qw, @(name.c_str())) == d) return name;
        return r ? std::string("(") + NSStringFromClass(r.class).UTF8String + ")" : std::string("(none)");
    };
    auto keyIn = [](NSWindow *in, NSString *k, unsigned short code) {  // a key typed in a window, to its first responder
        [in sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:in.windowNumber
                                        context:nil characters:k charactersIgnoringModifiers:k isARepeat:NO keyCode:code]];
    };
    // A contact typed in New QSO in the console and logged with its Log QSO button, or Return: its call typed (a key through the
    // console's window, the rest into its field editor), then a field typed into and left uncommitted (its field editor still has
    // it). Each value typed is in the record logged; the field's edit ended (it was committed) before the record was written; the
    // call field has the keyboard again, in the console's window, and the field typed into is cleared for the next contact. The log
    // put back.
    auto logContact = [&](NSString *call, NSString *field, NSString *typed, bool withReturn) -> std::string {
        NSWindow *qw = qsoWindow();
        NSView *panel = panelView(qw);
        NSTextField *callField = qsoControl(qw, @"CALL"), *f = qsoControl(qw, field);
        if (!callField || !f || panel.window != console) return "not docked";
        const std::string was = H.doc;
        [console makeFirstResponder:callField];
        keyIn(console, [call substringToIndex:1], 40);
        NSTextView *editor = (NSTextView *)console.firstResponder;
        if (![editor isKindOfClass:NSTextView.class] || editor.delegate != (id)callField) return "the call not typed (" + fieldOf(editor) + ")";
        [editor insertText:[call substringFromIndex:1] replacementRange:NSMakeRange(NSNotFound, 0)];
        [console makeFirstResponder:f];
        editor = (NSTextView *)console.firstResponder;
        if (![editor isKindOfClass:NSTextView.class] || editor.delegate != (id)f) return "the field not typed in (" + fieldOf(editor) + ")";
        [editor selectAll:nil];
        [editor insertText:typed replacementRange:NSMakeRange(NSNotFound, 0)];
        __block bool ended = false, endedFirst = false;
        id watch = [NSNotificationCenter.defaultCenter addObserverForName:NSControlTextDidEndEditingNotification object:f queue:nil
                                                             usingBlock:^(NSNotification *) {
                                                                 if (!ended) endedFirst = H.doc == was;  // the record not yet written
                                                                 ended = true;
                                                             }];
        if (withReturn)
            [console performKeyEquivalent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                                       windowNumber:console.windowNumber context:nil characters:@"\r"
                                        charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36]];
        else
            [findButton(panel, @"Log QSO") performClick:nil];
        pump(0.3);
        [NSNotificationCenter.defaultCenter removeObserver:watch];
        const std::string tag = "<CALL:" + std::to_string(call.length) + ">" + call.UTF8String + " ";
        const std::string value = "<" + std::string(field.UTF8String) + ":" + std::to_string(typed.length) + ">" + typed.UTF8String + " ";
        size_t at = was.find(tag) == std::string::npos ? H.doc.find(tag) : std::string::npos;
        std::string record = at == std::string::npos ? std::string() : H.doc.substr(at, H.doc.find("<EOR>", at) - at);
        NSResponder *fr = console.firstResponder;
        bool callKeys = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)callField && callField.window == console;
        bool cleared = !f.currentEditor && ![f.stringValue isEqualToString:typed];
        H.doc = was;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        pump(0.3);
        [console makeFirstResponder:nil];
        std::string out = record.find(value) != std::string::npos ? "logged" : "not logged (" + record + ")";
        if (!endedFirst) out += ended ? ", committed only after it was written" : ", never committed";
        if (!callKeys) out += ", the keyboard on " + fieldOf(fr) + ", not the call";
        if (!cleared) out += ", the field not cleared";
        return out;
    };
    NSTimer *qsoDockedTimer = nil;  // its clock's timer while it was in the console, in the shared checks
    auto qsoInConsole = [&](NSView *panel) {
        NSWindow *qw = qsoWindow();
        // Its clock: the current time, ticking while it is in the console.
        qsoDockedTimer = qsoTimer();
        bool ticking = qsoDockedTimer.valid && ticks(qsoDockedTimer);
        CHECK(ticking, "Containment: QSO docked: its clock ticks (%s)", qsoDockedTimer ? "its timer fired" : "no timer");

        // Logging, with its button and with Return.
        std::string button = logContact(@"K9LOG", @"RST_SENT", @"559", false), ret = logContact(@"K9RET", @"RST_SENT", @"449", true);
        CHECK(button == "logged" && ret == "logged",
              "Containment: QSO docked: a call and a field typed (the field not committed), Log QSO: every value typed in the QSO logged, "
              "the field committed first, the call field the console's first responder again (%s); the same with Return (%s)",
              button.c_str(), ret.c_str());

        // A note appended to a field (appendText:toField:, which Operating Aids' Note calls): the field the console's first responder,
        // the caret after the note, to finish it.
        NSTextField *grid = qsoControl(qw, @"GRIDSQUARE");
        grid.stringValue = @"EN52";
        ((void (*)(id, SEL, const std::string &, const std::string &))objc_msgSend)(qsoPanel(), NSSelectorFromString(@"appendText:toField:"),
                                                                                  std::string("a note"), std::string("GRIDSQUARE"));
        NSResponder *fr = console.firstResponder;
        NSTextView *editor = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)grid ? (NSTextView *)fr : nil;
        NSRange caret = editor ? editor.selectedRange : NSMakeRange(NSNotFound, 0);
        CHECK(editor && grid.window == console && [editor.string isEqualToString:@"EN52; a note"] && caret.location == editor.string.length &&
                  caret.length == 0,
              "Containment: QSO docked: a note appended to a field: the field the console's first responder (%s), the caret after the note "
              "(\"%s\", %s)",
              fieldOf(fr).c_str(), editor ? editor.string.UTF8String : "", NSStringFromRange(caret).UTF8String);
        [console makeFirstResponder:nil];
        grid.stringValue = @"";

        // Tab: from the call field, each field under it that takes typing, in turn, in the console's window (it works its key view
        // loop out again, as New QSO's own window does).
        std::vector<std::string> want, got;
        bool from = false;
        for (const std::string &name : qsoRowNames(qw)) {
            from |= name == "CALL";
            if (from && qsoControl(qw, @(name.c_str())).enabled) want.push_back(name);
        }
        [console makeFirstResponder:qsoControl(qw, @"CALL")];
        got.push_back(fieldOf(console.firstResponder));
        for (size_t k = 1; k < want.size(); ++k) {
            keyIn(console, @"\t", 48);
            got.push_back(fieldOf(console.firstResponder));
        }
        std::string said;
        for (const std::string &g : got) said += (said.empty() ? "" : " > ") + g;
        CHECK(want.size() > 3 && got == want && qsoControl(qw, @"CALL").window == console,
              "Containment: QSO docked: Tab moves through its fields in order, in the console's window (%s)", said.c_str());
        [console makeFirstResponder:nil];
    };
    auto qsoHidden = [&](NSView *panel) {  // its frame closed: its clock stopped, none started since, and not ticking
        bool stopped = qsoDockedTimer && !qsoDockedTimer.valid && ![qsoPanel() valueForKey:@"timer"];
        CHECK(stopped && !ticks(qsoDockedTimer), "Containment: QSO, its frame closed: its clock stopped (%s)",
              ![qsoPanel() valueForKey:@"timer"] ? "no timer" : "a timer still running");
    };
    captureTimers(true);  // its clock's timers, as they are made (it first opens on its own)
    hostedPanelChecks({"QSO", @"org.nextpad.adiflint.panels.newqso", [] { return qsoWindow(); },
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"newqso.note").superview; }, NSViewController.class, {420, 300},
                     true, qsoInConsole, qsoHidden, "QSO", NSZeroSize});

    // New QSO's clock through every way the console moves or closes it (the section panels' moves above): kept, and ticking, while
    // New QSO moves (a tab in another frame, behind that tab and in front again, a frame of its own) and started again each time it
    // is shown (from its own window into the console, or into its frame again); stopped each time the console closes it (the console
    // closed, with it behind a tab too and with it in its frame; another layout without it, here one of your own; Hide from the
    // Panels menu; its frame's Close; its frame's menu, another panel chosen there), as when its own window closes.
    {
        auto title = [&]() { return titleOf(qsoItem); };
        auto qsoView = [&]() { return panelView(qsoWindow()); };
        auto tabbedIn = [&]() -> NSView * {  // the frame with New QSO among its tabs
            for (NSView *f in frames())
                for (NSInteger i = 0; tabs(f) && i < tabs(f).segmentCount; ++i)
                    if ([[tabs(f) labelForSegment:i] isEqualToString:@"QSO"]) return f;
            return nil;
        };
        auto chooseTab = [&](NSView *frame, bool qso) {  // its tab in front, or the first other
            NSSegmentedControl *t = tabs(frame);
            for (NSInteger i = 0; t && i < t.segmentCount; ++i)
                if ([[t labelForSegment:i] isEqualToString:@"QSO"] == qso) {
                    t.selectedSegment = i;
                    [t sendAction:t.action to:t.target];
                    break;
                }
            pump(0.4);
        };
        NSMenu *options = layouts.firstObject.menu;
        auto optionsItem = [&](NSString *ident) -> NSMenuItem * {
            [options.delegate menuNeedsUpdate:options];  // as when it opens
            for (NSMenuItem *mi in options.itemArray)
                if ([mi.identifier isEqualToString:ident]) return mi;
            return nil;
        };
        auto choose = [](NSMenuItem *mi) {
            if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
            pump(0.5);
        };

        toggle(qsoItem);  // on its own
        NSTimer *t = qsoTimer();
        CHECK(qsoWindow().visible && title() == "Hide QSO" && kept(t), "Containment: QSO on its own: its clock ticks");
        run("Start Logging");
        pump(0.5);
        t = qsoTimer();
        CHECK(qsoView().window == console && frameOf(qsoView()) && kept(t),
              "Containment: QSO from its own window into the console (Start Logging): its clock started again, ticking");
        NSView *elsewhere = nil;
        for (NSView *f in frames())
            if (f != frameOf(qsoView()) && !elsewhere) elsewhere = f;
        act(elsewhere, @"frame.actions.addtab", @"QSO");
        NSView *shared = frameOf(qsoView());
        CHECK(shared && tabs(shared).segmentCount >= 2 && kept(t), "Containment: QSO a tab in another frame: its clock kept, ticking");
        chooseTab(shared, false);
        CHECK(!qsoView().window && title() == "Hide QSO" && kept(t), "Containment: QSO behind a tab: shown, its clock kept, ticking");
        chooseTab(shared, true);
        CHECK(qsoView().window == console && frameOf(qsoView()) == shared && kept(t), "Containment: QSO in front again: its clock kept, ticking");
        chooseTab(shared, false);
        bool behind = !qsoView().window && title() == "Hide QSO";
        [console performClose:nil];
        pump(0.3);
        CHECK(behind && !console.visible && title() == "Show QSO" && stopped(t),
              "Containment: the console closed with QSO behind a tab: its clock stopped");
        run("Start Logging");
        pump(0.5);
        t = qsoTimer();
        NSView *tabbed = tabbedIn();
        bool inPlace = tabbed && !qsoView().window && title() == "Hide QSO" && kept(t);
        chooseTab(tabbed, true);
        act(frameOf(qsoView()), @"frame.actions.split", nil);
        CHECK(inPlace && frameOf(qsoView()) && !tabs(frameOf(qsoView())) && qsoView().window == console && kept(t),
              "Containment: Start Logging: QSO in its place behind a tab, its clock ticking; to a frame of its own: kept, ticking");

        // Another layout with it (Log Focus): kept. Its frame's Close there; the console saved without it as a layout of your own
        // ("No QSO"); Map Focus (it opens in its place), then your layout: it closes.
        NSMenuItem *logFocus = nil, *mapFocus = nil;
        for (NSMenuItem *mi in layouts) {
            if ([mi.title isEqualToString:@"Log Focus"]) logFocus = mi;
            if ([mi.title isEqualToString:@"Map Focus"]) mapFocus = mi;
        }
        choose(logFocus);
        CHECK(logFocus && qsoView().window == console && frameOf(qsoView()) && kept(t),
              "Containment: another layout with QSO in it (Log Focus): its clock kept, ticking");
        act(frameOf(qsoView()), @"frame.actions.close", nil);
        CHECK(console.visible && !frameOf(qsoView()) && title() == "Show QSO" && stopped(t), "Containment: QSO's frame's Close: its clock stopped");
        choose(optionsItem(@"org.nextpad.adiflint.layouts.save"));
        NSWindow *sheet = console.attachedSheet;
        NSTextField *name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
        name.stringValue = @"No QSO";
        [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:name];
        [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") performClick:nil];
        pump(0.3);
        choose(logFocus);
        choose(optionsItem(@"org.nextpad.adiflint.layouts.reset"));  // as it comes, with QSO, for what is tried in it later
        choose(mapFocus);
        t = qsoTimer();
        bool reopened = qsoView().window == console && frameOf(qsoView()) && kept(t);
        NSMenuItem *mine = optionsItem(@"org.nextpad.adiflint.layouts.mine.No QSO");
        choose(mine);
        bool closedByLayout = console.visible && !frameOf(qsoView()) && title() == "Show QSO" && stopped(t);
        NSMenuItem *remove = optionsItem(@"org.nextpad.adiflint.layouts.delete");  // yours deleted again, while it is the one chosen
        NSInteger gone = [remove.submenu indexOfItemWithTitle:@"No QSO"];
        if (gone >= 0) [remove.submenu performActionForItemAtIndex:gone];
        pump(0.2);
        bool deleted = gone >= 0 && !optionsItem(@"org.nextpad.adiflint.layouts.mine.No QSO");
        CHECK(sheet && name && mapFocus && reopened && mine && closedByLayout && deleted,
              "Containment: another layout without QSO (yours, saved with its frame closed): its clock stopped (Map Focus first: %s; your "
              "layout %s after)",
              reopened ? "in its frame, ticking" : "not reopened", deleted ? "deleted" : "not deleted");

        // Start Logging's layout again; Hide from the Panels menu; shown again in its place.
        run("Start Logging");
        pump(0.5);
        t = qsoTimer();
        bool opened = frameOf(qsoView()) && kept(t);
        toggle(qsoItem);
        CHECK(opened && console.visible && !frameOf(qsoView()) && title() == "Show QSO" && stopped(t),
              "Containment: QSO hidden from the Panels menu while docked: its clock stopped");
        toggle(qsoItem);
        t = qsoTimer();
        CHECK(qsoView().window == console && frameOf(qsoView()) && title() == "Hide QSO" && kept(t),
              "Containment: QSO shown again from the Panels menu: in its place, its clock ticking");

        // Its frame's menu: Clocks chosen there (not in the console: its frame closed first, when it shows) puts New QSO out; New QSO
        // chosen back in that frame.
        if (titleOf(clocksItem) == "Hide Clocks") toggle(clocksItem);
        NSUInteger place = [frames() indexOfObject:frameOf(qsoView())];
        NSPopUpButton *menu = contents(frameOf(qsoView()));
        [menu selectItemWithTitle:@"Clocks"];
        [menu sendAction:menu.action to:menu.target];
        pump(0.5);
        bool out = menu && !frameOf(qsoView()) && titleOf(clocksItem) == "Hide Clocks" && title() == "Show QSO" && stopped(t);
        NSView *clocksFrame = nil;
        for (NSView *f in frames())
            if ([contents(f).titleOfSelectedItem isEqualToString:@"Clocks"]) clocksFrame = f;
        NSUInteger clocksAt = [frames() indexOfObject:clocksFrame];
        menu = contents(clocksFrame);
        [menu selectItemWithTitle:@"QSO"];
        [menu sendAction:menu.action to:menu.target];
        pump(0.5);
        t = qsoTimer();
        NSUInteger back = [frames() indexOfObject:frameOf(qsoView())];
        CHECK(out && clocksFrame && clocksAt == place && back == place && kept(t),
              "Containment: QSO's frame's menu, Clocks chosen (not in the console): its clock stopped (%s; Clocks in frame %ld, was QSO's "
              "%ld); QSO chosen back in that frame (%ld): ticking again (%s)",
              out ? "yes" : "no", (long)clocksAt, (long)place, (long)back, kept(t) ? "yes" : t ? "not ticking" : "no timer");

        // The console closed with it in its frame.
        [console performClose:nil];
        pump(0.3);
        CHECK(!console.visible && title() == "Show QSO" && stopped(t), "Containment: the console closed with QSO in its frame: its clock stopped");
    }

    // The Interactive Map: its content a view of its own (MapWindow.mm), given to its host; shown, hidden and asked
    // through it (map::mapShown, closeMap), retitled through it (its frame's title follows the document), the keyboard put in the
    // window its content is in (⌘F, the list's grid field, the map as it opens), and told it closed by the console as by its own
    // window: its spot feeds, space weather and beacons then stop (its close observer).
    NSMenuItem *mapItem = panelsMenuItem(@"org.nextpad.adiflint.panels.map");
    auto mapOwn = []() { return windowIdentified(@"map.window"); };
    auto mapRoot = [&]() { return panelView(mapOwn()); };
    auto mapViewIn = [](NSView *root) -> NSView * {  // its map
        NSView *found = nil;
        std::function<void(NSView *)> seek = [&](NSView *v) {
            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) found = v;
            for (NSView *k in v.subviews)
                if (!found) seek(k);
        };
        if (root) seek(root);
        return found;
    };
    auto validTimer = [](NSTimeInterval every) -> NSTimer * {  // the newest timer of that interval made while captured, still running
        for (NSTimer *t in gScheduledMade.reverseObjectEnumerator)
            if (t.valid && t.timeInterval == every) return t;
        return (NSTimer *)nil;
    };
    // The spot feeds wanted: Spothole's timer running (Spots.mm's restart makes it, its stopAll ends it: every 2 minutes, 5 on a slow
    // connection).
    auto feedsOn = [&]() { return validTimer(120) || validTimer(300); };
    // Space weather or the aurora wanted: NOAA SWPC's timer of 15 minutes running (Solar.mm).
    auto solarOn = [&]() { return validTimer(900) != nil; };
    auto setMapBox = [](NSButton *b, bool on) {  // a box of the Map's, as a click sets it
        b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
        [b sendAction:b.action to:b.target];
        pump(0.1);
    };
    NSTimer *beacon = nil;  // the beacons' timer (Propagation.mm's, of a second), as the Map made it last
    auto beaconsBox = [&]() { return (NSButton *)viewWithIdentifier(mapRoot(), @"map.beacons"); };
    // The beacons' timer the Map started since `since` timers were captured: the beacons turned off (the Map's own call), the one of
    // them that stops; turned on again, the one then made (kept as `beacon`). False when none of theirs started (or several stop).
    auto beaconsStarted = [&](NSUInteger since) {
        NSMutableArray<NSTimer *> *made = [NSMutableArray array];
        for (NSUInteger i = since; i < gScheduledMade.count; ++i)
            if (gScheduledMade[i].valid && gScheduledMade[i].timeInterval == 1) [made addObject:gScheduledMade[i]];
        setMapBox(beaconsBox(), false);
        int ended = 0;
        for (NSTimer *t in made) ended += !t.valid;
        NSUInteger from = gScheduledMade.count;
        setMapBox(beaconsBox(), true);
        beacon = nil;
        for (NSUInteger i = from; i < gScheduledMade.count; ++i)
            if (gScheduledMade[i].valid && gScheduledMade[i].timeInterval == 1) beacon = gScheduledMade[i];
        return ended == 1 && beacon != nil;
    };
    auto mapSaid = [&]() {  // its feeds, space weather and beacons, for the messages
        return std::string("feeds ") + (feedsOn() ? "on" : "off") + ", space weather " + (solarOn() ? "on" : "off") + ", beacons " +
               (!beacon ? "no timer" : beacon.valid ? "on" : "off");
    };
    auto mapStopped = [&]() { return !feedsOn() && !solarOn() && beacon && !beacon.valid; };
    auto layoutNamed = [&](NSString *name) -> NSMenuItem * {  // one of Layout Options' layouts
        for (NSMenuItem *mi in layouts)
            if ([mi.title isEqualToString:name]) return mi;
        return (NSMenuItem *)nil;
    };
    auto choose = [](NSMenuItem *mi) {
        if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
        pump(0.5);
    };
    // Its frame's header's title: the window's title less the panel's name ("— sample.adi").
    auto mapHeader = [&]() { return header(frameOf(mapRoot())).title; };
    auto mapInConsole = [&](NSView *panel) {
        NSWindow *own = mapOwn();
        // The Spots layer on, in the console and showing: the feeds wanted.
        NSButton *spots = (NSButton *)viewWithIdentifier(panel, @"map.show.spots");
        CHECK(spots.state == NSControlStateValueOn && feedsOn(),
              "Containment: Interactive Map docked and showing, its Spots layer on: its spot feeds wanted (%s)", mapSaid().c_str());

        // Its title follows the document: another made active, its frame says its name (and its window, its view controller); back.
        const intptr_t bufferWas = H.bufferId;
        const std::string pathWas = H.path;
        auto activate = [&](intptr_t buffer, const std::string &path, NSString *want) {
            H.bufferId = buffer;
            H.path = path;
            notify(NPPN_BUFFERACTIVATED);
            waitUntil([&] { return [own.title hasSuffix:want]; });
            pump(0.1);
        };
        activate(9601, std::string(tmp.UTF8String) + "/evening.adi", @"evening.adi");
        const std::string other = mapHeader();
        NSString *ownOther = [own.title copy], *vcOther = [panelController(own).title copy];
        activate(bufferWas, pathWas, @"sample.adi");
        const std::string back = mapHeader();
        CHECK(other == "— evening.adi" && [ownOther isEqualToString:@"Interactive Map — evening.adi"] &&
                  (!vcOther || [vcOther isEqualToString:ownOther]) && back == "— sample.adi",
              "Containment: Interactive Map docked, another document made active: its frame says its name (\"%s\"; its window \"%s\"); back "
              "(\"%s\")",
              other.c_str(), ownOther.UTF8String, back.c_str());

        // The sun's minute (its timer captured as the Map first opened, fired here as the run loop would): the spots aged (the
        // situation written again), while it is in the console. (Its redraw, under the same test of whether the Map shows, is said,
        // not checked: the map view's needsDisplay reads NO after it.)
        NSView *map = mapViewIn(panel);
        NSTextField *situation = (NSTextField *)viewWithIdentifier(panel, @"map.situation");
        [console displayIfNeeded];
        map.needsDisplay = NO;
        situation.stringValue = @"(stale)";
        [mapSunTimer fire];
        bool redrawn = map.needsDisplay, aged = situation && ![situation.stringValue isEqualToString:@"(stale)"];
        CHECK(mapSunTimer.valid && map && aged,
              "Containment: Interactive Map docked: its sun's minute redraws it (%s) and ages its spots (%s)", redrawn ? "yes" : "no",
              aged ? "the situation written again" : "the situation left as it was");
    };
    auto mapHidden = [&](NSView *) {  // its frame closed: its feeds stopped
        CHECK(!feedsOn(), "Containment: Interactive Map, its frame closed: its spot feeds stopped (%s)", mapSaid().c_str());
    };
    hostedPanelChecks({"Interactive Map", @"org.nextpad.adiflint.panels.map", mapOwn,
                     [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"map.footer").superview; }, NSViewController.class, {720, 460},
                     false, mapInConsole, mapHidden, "Interaktive Karte", {720, 600},
                     [] { return "— " + H.path.substr(H.path.find_last_of('/') + 1); }});

    // The Map's spot feeds, space weather and beacons through every way the console moves or closes it (the moves of the section
    // panels and New QSO's clock above), with its Spots layer, the aurora and the beacons on: kept while it moves (from its own
    // window into the console, a tab in another frame, behind that tab, where its sun's minute and a change of look ask again, in
    // front again, a frame of its own, another layout with it); started again each time it is shown; stopped each time the console
    // closes it (the console closed with it behind a tab and in its frame, a layout without it, its frame's Close, Hide from the
    // Panels menu, its frame's menu with another panel chosen), as when its own window closes.
    {
        auto title = [&]() { return titleOf(mapItem); };
        auto mapFrame = [&]() { return frameOf(mapRoot()); };
        auto tabbedIn = [&]() -> NSView * {  // the frame with the Map among its tabs
            for (NSView *f in frames())
                for (NSInteger i = 0; tabs(f) && i < tabs(f).segmentCount; ++i)
                    if ([[tabs(f) labelForSegment:i] isEqualToString:@"Interactive Map"]) return f;
            return nil;
        };
        auto chooseTab = [&](NSView *frame, bool map) {  // its tab in front, or the first other
            NSSegmentedControl *t = tabs(frame);
            for (NSInteger i = 0; t && i < t.segmentCount; ++i)
                if ([[t labelForSegment:i] isEqualToString:@"Interactive Map"] == map) {
                    t.selectedSegment = i;
                    [t sendAction:t.action to:t.target];
                    break;
                }
            pump(0.4);
        };
        auto kept = [&](NSTimer *b) { return feedsOn() && solarOn() && beacon == b && b.valid; };
        auto lookChanged = [&]() {  // a change of look, made as Settings makes it (Map Display's Hatch switch turned and turned back, so
                                     // the plugin's own declaration is told): the Map applies it, asking whether it shows. The harness's
                                     // copy of the core has declarations of its own, which the plugin's observers by identity never see.
            NSSwitch *hatch = (NSSwitch *)viewWithIdentifier(madeSettingsPage(@"map-display"), @"settings.mapdisplay.hatch");
            CHECK([hatch isKindOfClass:NSSwitch.class], "Containment: Map Display's Hatch switch, to change the Map's look");
            for (int turn = 0; turn < 2; ++turn) {
                hatch.state = hatch.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
                [hatch sendAction:hatch.action to:hatch.target];
            }
            pump(0.2);
        };

        toggle(mapItem);  // on its own
        setMapBox((NSButton *)viewWithIdentifier(mapRoot(), @"map.show.spots"), true);
        setMapBox((NSButton *)viewWithIdentifier(mapRoot(), @"map.aurora"), true);
        NSUInteger from = gScheduledMade.count;
        setMapBox(beaconsBox(), true);
        for (NSUInteger i = from; i < gScheduledMade.count; ++i)
            if (gScheduledMade[i].valid && gScheduledMade[i].timeInterval == 1) beacon = gScheduledMade[i];
        NSTimer *b = beacon;
        CHECK(mapOwn().visible && title() == "Hide Interactive Map" && kept(b),
              "Containment: the Map on its own, its Spots layer, the aurora and the beacons on: its spot feeds, space weather and beacons "
              "running (%s)",
              mapSaid().c_str());
        run("Start Logging");
        pump(0.5);
        CHECK(mapRoot().window == console && mapFrame() && kept(b),
              "Containment: the Map from its own window into the console (Start Logging): kept, running (%s)", mapSaid().c_str());
        NSView *elsewhere = nil;
        for (NSView *f in frames())
            if (f != mapFrame() && !elsewhere) elsewhere = f;
        act(elsewhere, @"frame.actions.addtab", @"Interactive Map");
        NSView *shared = mapFrame();
        CHECK(shared && tabs(shared).segmentCount >= 2 && kept(b), "Containment: the Map a tab in another frame: kept (%s)", mapSaid().c_str());
        chooseTab(shared, false);
        bool behindShown = !mapRoot().window && title() == "Hide Interactive Map" && kept(b);
        [mapSunTimer fire];
        lookChanged();
        CHECK(behindShown && !mapRoot().window && kept(b),
              "Containment: the Map behind a tab: shown, kept, also when its sun's minute and a change of look ask again (%s)", mapSaid().c_str());
        chooseTab(shared, true);
        CHECK(mapRoot().window == console && mapFrame() == shared && kept(b), "Containment: the Map in front again: kept (%s)", mapSaid().c_str());
        chooseTab(shared, false);
        bool behind = !mapRoot().window && title() == "Hide Interactive Map";
        [console performClose:nil];
        pump(0.3);
        CHECK(behind && !console.visible && title() == "Show Interactive Map" && mapStopped(),
              "Containment: the console closed with the Map behind a tab: stopped (%s)", mapSaid().c_str());

        from = gScheduledMade.count;
        run("Start Logging");
        pump(0.5);
        NSView *tabbed = tabbedIn();
        bool inPlace = tabbed && !mapRoot().window && title() == "Hide Interactive Map" && feedsOn() && solarOn() && beaconsStarted(from);
        b = beacon;
        chooseTab(tabbed, true);
        act(mapFrame(), @"frame.actions.split", nil);
        CHECK(inPlace && mapFrame() && !tabs(mapFrame()) && mapRoot().window == console && kept(b),
              "Containment: Start Logging: the Map in its place behind a tab, started again; to a frame of its own: kept (%s)", mapSaid().c_str());
        NSMenuItem *spotsFocus = layoutNamed(@"Spots Focus"), *old = nil;
        choose(spotsFocus);
        CHECK(spotsFocus && mapRoot().window == console && mapFrame() && kept(b),
              "Containment: another layout with the Map in it (Spots Focus): kept (%s)", mapSaid().c_str());
        [spotsFocus.menu.delegate menuNeedsUpdate:spotsFocus.menu];  // as when it opens: your layouts listed
        for (NSMenuItem *mi in spotsFocus.menu.itemArray)
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.mine.Old"]) old = mi;
        choose(old);
        CHECK(old && console.visible && !mapFrame() && title() == "Show Interactive Map" && mapStopped(),
              "Containment: a layout without the Map (yours, New QSO and Clocks): stopped (%s)", mapSaid().c_str());

        from = gScheduledMade.count;
        run("Start Logging");
        pump(0.5);
        bool started = mapFrame() && feedsOn() && solarOn() && beaconsStarted(from);
        act(mapFrame(), @"frame.actions.close", nil);
        CHECK(started && console.visible && !mapFrame() && title() == "Show Interactive Map" && mapStopped(),
              "Containment: Start Logging, started again; the Map's frame's Close: stopped (%s)", mapSaid().c_str());
        from = gScheduledMade.count;
        toggle(mapItem);
        started = mapRoot().window == console && mapFrame() && feedsOn() && solarOn() && beaconsStarted(from);
        toggle(mapItem);
        CHECK(started && console.visible && !mapFrame() && title() == "Show Interactive Map" && mapStopped(),
              "Containment: the Map shown from the Panels menu, in its place, started again; hidden from the Panels menu while docked: stopped "
              "(%s)",
              mapSaid().c_str());

        // Its frame's menu: Clocks chosen there (not in the console: its frame closed first, when it shows) puts the Map out; the Map
        // chosen back in that frame.
        from = gScheduledMade.count;
        toggle(mapItem);
        started = mapFrame() && feedsOn() && solarOn() && beaconsStarted(from);
        if (titleOf(clocksItem) == "Hide Clocks") toggle(clocksItem);
        NSUInteger place = [frames() indexOfObject:mapFrame()];
        NSPopUpButton *menu = contents(mapFrame());
        [menu selectItemWithTitle:@"Clocks"];
        [menu sendAction:menu.action to:menu.target];
        pump(0.5);
        bool out = menu && !mapFrame() && titleOf(clocksItem) == "Hide Clocks" && title() == "Show Interactive Map" && mapStopped();
        NSView *clocksFrame = nil;
        for (NSView *f in frames())
            if ([contents(f).titleOfSelectedItem isEqualToString:@"Clocks"]) clocksFrame = f;
        NSUInteger clocksAt = [frames() indexOfObject:clocksFrame];
        menu = contents(clocksFrame);
        from = gScheduledMade.count;
        [menu selectItemWithTitle:@"Interactive Map"];
        [menu sendAction:menu.action to:menu.target];
        pump(0.5);
        NSUInteger backAt = [frames() indexOfObject:mapFrame()];
        bool again = feedsOn() && solarOn() && beaconsStarted(from);
        CHECK(started && out && clocksFrame && clocksAt == place && backAt == place && again,
              "Containment: the Map's frame's menu, Clocks chosen (not in the console): stopped (%s; Clocks in frame %ld, was the Map's %ld); the "
              "Map chosen back in that frame (%ld): started again (%s)",
              out ? "yes" : "no", (long)clocksAt, (long)place, (long)backAt, mapSaid().c_str());

        // The console closed with it in its frame; then on its own, as it began (the aurora and the beacons off again).
        [console performClose:nil];
        pump(0.3);
        CHECK(!console.visible && title() == "Show Interactive Map" && mapStopped(),
              "Containment: the console closed with the Map in its frame: stopped (%s)", mapSaid().c_str());
        toggle(mapItem);
        setMapBox(beaconsBox(), false);
        setMapBox((NSButton *)viewWithIdentifier(mapRoot(), @"map.aurora"), false);
        toggle(mapItem);
    }

    // The Map in the console (Start Logging): as it opens there the map has the keyboard, in the console's window; with its list
    // showing (Spots Focus without its spots: a Log Table or spots beside the Map hide it) and its DXCC entities listed, its shortcuts
    // (MapShortcuts.mm, through the console's key routing and its host) from the map, the list and the Find field: ⌥⌘] and ⌥⌘[ the
    // list's next and previous row, chosen on the map; ⌘L centred on it; ⌘D watched and again not; ⌘F the Find field in charge. The
    // list's grid field takes the keyboard when the distances are to be from a grid not yet typed. (⌥⌘G and ⌘↩ need spots, which this
    // mode's feeds don't bring: they answer the same way, and are tried by hand.)
    {
        run("Start Logging");
        pump(0.5);
        NSView *root = mapRoot(), *map = mapViewIn(root);
        [console makeFirstResponder:nil];
        run("Map & Explorer...");
        pump(0.3);
        NSResponder *opened = console.firstResponder;
        CHECK(map && map.window == console && opened == map,
              "Containment: Map & Explorer... from Operating: the World Map view, the map with the keyboard in the same window (%s)",
              opened ? NSStringFromClass(opened.class).UTF8String : "none");
        choose(layoutNamed(@"Spots Focus"));
        frameAction(windowTitled(@"Spots"), @"frame.actions.close");  // no spots beside the Map: its list shows
        NSView *listPanel = viewWithIdentifier(root, @"map.list");
        NSTableView *list = (NSTableView *)viewWithIdentifier(root, @"map.list.table");
        NSSearchField *find = (NSSearchField *)viewWithIdentifier(root, @"map.find");
        NSButton *watch = (NSButton *)viewWithIdentifier(root, @"map.watch");
        NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(root, @"map.list.kind");
        [findButton(root, @"World") performClick:nil];
        const NSInteger kindWas = kind.selectedSegment;
        kind.selectedSegment = 6;  // the DXCC entities worked (each one watchable: ⌘D)
        [kind sendAction:kind.action to:kind.target];
        pump(0.4);  // the list's rows follow a moment after (queueViewList)
        auto cmd = [&](NSString *k, NSEventModifierFlags also = 0) {
            return (bool)[console performKeyEquivalent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                                                   modifierFlags:NSEventModifierFlagCommand | also timestamp:0
                                                                    windowNumber:console.windowNumber context:nil characters:k
                                                        charactersIgnoringModifiers:k isARepeat:NO keyCode:0]];
        };
        auto inFind = [&]() {
            NSResponder *fr = console.firstResponder;
            return [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)find;
        };
        std::string said;
        bool all = !listPanel.hidden && list.numberOfRows >= 2 && watch;
        for (NSView *from : @[ map, list, find ]) {
            [list deselectAll:nil];
            pump(0.3);  // settled: the list's rows follow a change 1/6 s later (queueViewList), its selection with them
            [console makeFirstResponder:from];
            auto step = [&](NSString *k, NSInteger by) {  // the list's next (or previous) row: the first when none is (MapShortcuts.mm)
                NSInteger was = list.selectedRow, want = was < 0 ? 0 : std::clamp<NSInteger>(was + by, 0, list.numberOfRows - 1);
                return cmd(k, NSEventModifierFlagOption) && list.selectedRow == want;
            };
            bool next = step(@"]", 1), after = step(@"]", 1), before = step(@"[", -1);
            bool centred = cmd(@"l");
            bool watched = cmd(@"d") && [watch.title isEqualToString:@"Watching"];
            bool unwatched = cmd(@"d") && [watch.title isEqualToString:@"Watch"];
            bool found = cmd(@"f") && inFind() && find.window == console;
            said += std::string(said.empty() ? "" : "; ") + NSStringFromClass(from.class).UTF8String + ": " + (next ? "⌥⌘]" : "-") + " " +
                    (after ? "⌥⌘]" : "-") + " " + (before ? "⌥⌘[" : "-") + " " + (centred ? "⌘L" : "-") + " " + (watched ? "⌘D" : "-") + " " +
                    (unwatched ? "⌘D" : "-") + " " + (found ? "⌘F" : "-");
            all = all && next && after && before && centred && watched && unwatched && found;
            [console makeFirstResponder:nil];
        }
        CHECK(all, "Containment: the Map docked, its shortcuts from the map, the list and the Find field (%s; %ld rows)", said.c_str(),
              (long)list.numberOfRows);
        // The list's grid field: the distances from a grid square, none typed yet: the field takes the keyboard, in the console's window.
        NSPopUpButton *fromMenu = (NSPopUpButton *)viewWithIdentifier(root, @"map.list.from");
        NSTextField *grid = (NSTextField *)viewWithIdentifier(root, @"map.list.grid");
        const NSInteger fromWas = fromMenu.indexOfSelectedItem;
        NSString *gridWas = [grid.stringValue copy];
        grid.stringValue = @"";
        [console makeFirstResponder:map];
        [fromMenu selectItemAtIndex:2];
        [fromMenu sendAction:fromMenu.action to:fromMenu.target];
        NSResponder *fr = console.firstResponder;
        bool gridKeys = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)grid && grid.window == console;
        [console makeFirstResponder:nil];
        grid.stringValue = gridWas;
        [grid sendAction:grid.action to:grid.target];
        [fromMenu selectItemAtIndex:fromWas];
        [fromMenu sendAction:fromMenu.action to:fromMenu.target];
        CHECK(gridKeys, "Containment: the Map docked, its list's distances from a grid square not yet typed: the grid field has the keyboard, in "
                        "the console's window (%s)",
              fr ? NSStringFromClass(fr.class).UTF8String : "none");
        kind.selectedSegment = kindWas;
        [kind sendAction:kind.action to:kind.target];
        [console performClose:nil];
        pump(0.3);
    }

    // New QSO logs a QSO beside the Map in the console (Start Logging): the Map chooses it (map::showRecord, while it shows: listed in
    // Selected, its square chosen), seen as the plugin's own observer leaves it, then a moment after. And Settings → Map Detail offers
    // "The area shown on the Map" while it shows, zoomed in, in the console too (map::shownArea asks whether it shows; Start
    // Logging's layout, where the Map has room); with its frame closed, not. Its place given back after.
    {
        run("Start Logging");
        pump(0.5);
        NSView *root = mapRoot(), *map = mapViewIn(root);
        NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(root, @"map.list.kind");
        NSTableView *list = (NSTableView *)viewWithIdentifier(root, @"map.list.table");
        NSTextField *contact = (NSTextField *)viewWithIdentifier(root, @"map.contact.title");
        NSTextField *status = (NSTextField *)viewWithIdentifier(root, @"map.status");  // what is chosen, described
        auto seen = [&]() {
            return std::string([NSString stringWithFormat:@"kind %ld, %ld rows, first %@, contact \"%@\", status \"%@\"", (long)kind.selectedSegment,
                                                          (long)list.numberOfRows, list.numberOfRows ? cell(list, 0, @"call") : @"none",
                                                          contact.stringValue ?: @"", status.stringValue ?: @""].UTF8String);
        };
        __block std::string atOnce;
        id watchLog = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFQsoLogged" object:nil queue:nil
                                                                 usingBlock:^(NSNotification *) { atOnce = seen(); }];
        NSWindow *qw = qsoWindow();
        const std::string was = H.doc;
        NSTextField *callField = qsoControl(qw, @"CALL"), *gridField = qsoControl(qw, @"GRIDSQUARE");
        callField.stringValue = @"K9MAP";
        gridField.stringValue = @"EN52wa";
        for (NSTextField *f in @[ callField, gridField ])
            [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:f];
        [findButton(panelView(qw), @"Log QSO") performClick:nil];
        pump(0.05);
        const std::string soon = seen();
        pump(0.6);
        const std::string later = seen();
        [NSNotificationCenter.defaultCenter removeObserver:watchLog];
        bool logged = H.doc.find("<CALL:5>K9MAP ") != std::string::npos;
        H.doc = was;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        pump(0.3);
        CHECK(logged && atOnce.find("kind 0,") == 0 && atOnce.find("contact \"EN52\"") != std::string::npos &&
                  atOnce.find("status \"EN52: ") != std::string::npos && later == atOnce,
              "Containment: New QSO logs a QSO beside the docked Map: the Map chooses it, its square in Selected and described, kept as "
              "the log's own check of the write ends (as the plugin's observer leaves it: %s; a moment after: %s; later: %s)",
              atOnce.c_str(), soon.c_str(), later.c_str());

        choose(layoutNamed(@"Spots Focus"));
        if (map) {  // zoomed in, about the middle
            SEL zoomBy = NSSelectorFromString(@"zoomBy:");
            NSInvocation *zoom = [NSInvocation invocationWithMethodSignature:[map methodSignatureForSelector:zoomBy]];
            zoom.target = map;
            zoom.selector = zoomBy;
            double factor = 4;
            [zoom setArgument:&factor atIndex:2];
            [zoom invoke];
        }
        pump(0.2);
        auto offered = [&]() {  // Settings at Map Detail, its choices made again (as a region downloaded or removed does)
            run("Settings...");
            openSettingsGroup(settingsWindow(), @"settings.mapdetail");
            [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFMapDetailChanged" object:nil];
            pump(0.3);
            NSPopUpButton *region = (NSPopUpButton *)viewWithIdentifier(settingsWindow().contentView, @"settings.mapdetail.region");
            bool has = region.numberOfItems > 0 && [region indexOfItemWithRepresentedObject:@"view"] >= 0;
            doneWithSettings();
            return has;
        };
        bool docked = map.window == console && offered();
        act(frameOf(root), @"frame.actions.close", nil);
        bool closed = !frameOf(root) && offered();
        CHECK(docked && !closed,
              "Containment: Settings → Map Detail: the area shown on the Map offered while it is docked and zoomed in (%s, zoom %.1f); not "
              "with its frame closed (%s)",
              docked ? "yes" : "no", [[map valueForKey:@"zoom"] doubleValue], closed ? "still offered" : "not");
        toggle(mapItem);  // in its place again
        [console performClose:nil];
        pump(0.3);
    }

    // Start Logging opens the console with New QSO in it (Console.mm's openPreset asks whether it opened: its host adopted), and the
    // keyboard in its call field. With a document that isn't an ADIF log New QSO won't open, so the console gives up
    // before anything moves: it isn't shown, nothing is taken in, the layout in force stays, and Start Contest opens no contest set-up.
    // The Map and the Log Table, shown on their own before, stay shown there where they were, neither told it closed, the Map's feeds as
    // they were; New QSO, on its own before, as it was, its clock going on.
    {
        run("Start Logging");
        pump(0.5);
        NSWindow *qw = qsoWindow();
        NSTextField *call = qsoControl(qw, @"CALL");
        id responder = console.firstResponder;
        bool callTyped = call && (responder == call ||
                                  ([responder isKindOfClass:NSTextView.class] && ((NSTextView *)responder).delegate == (id)call));
        CHECK(console.visible && panelView(qw).window == console && frameOf(panelView(qw)) && consoleOf(qw) == console &&
                  titleOf(qsoItem) == "Hide QSO",
              "Containment: Start Logging opens the console, QSO docked in it (%s)", console.visible ? "open" : "given up");
        CHECK(callTyped, "Containment: Start Logging: the keyboard in New QSO's call field (the console's first responder: %s)",
              responder ? NSStringFromClass([responder class]).UTF8String : "none");
        [console performClose:nil];
        pump(0.3);
        openPanel(@"map");
        openPanel(@"logtable");
        toggle(qsoItem);
        NSWindow *mw = windowIdentified(@"map.window"), *tw = windowTitled(@"Log Table");
        NSTimer *t = qsoTimer();
        bool before = mw.visible && panelShown(tw) && qw.visible && kept(t) && !console.visible;
        const bool feedsBefore = feedsOn(), solarBefore = solarOn();
        const NSRect mapAt = mw.frame, tableAt = tw.frame;
        const std::string layoutWas = iniValue("consoleLayout"), presetWas = iniValue("consoleLayoutPreset");
        const std::string wasDoc = H.doc;
        H.doc = "Notes for tonight: not a log.\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        int told = 0, *tells = &told;  // the observers' blocks count through the pointer, the checks read `told`
        id closing = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:nil queue:nil
                                                               usingBlock:^(NSNotification *n) {
                                                                   *tells += n.object == mw || n.object == tw || n.object == qw;
                                                               }];
        id closed = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFPanelClosedNotification" object:nil queue:nil
                                                              usingBlock:^(NSNotification *) { ++*tells; }];
        auto asWere = [&](const char *command) {
            watchFront();
            run(command);
            pump(0.5);
            NSWindow *contest = nil;
            for (NSWindow *w in NSApp.windows)
                if (w.visible && viewWithIdentifier(w.contentView, @"contest.preset")) contest = w;
            bool consoleAsWas = !console.visible && gAskedFront != console;
            bool mapAsWas = mw.visible && panelView(mw).window == mw && NSEqualRects(mw.frame, mapAt) &&
                            viewWithIdentifier(mw.contentView, @"map.sidebar");
            bool tableAsWas = tw.visible && panelShown(tw) && panelView(tw).window == tw && NSEqualRects(tw.frame, tableAt) &&
                              findTable(tw.contentView);
            bool qsoAsWas = qw.visible && panelView(qw).window == qw && titleOf(qsoItem) == "Hide QSO" && kept(t);
            bool feedsAsWere = feedsBefore && feedsOn() == feedsBefore && solarOn() == solarBefore;
            bool layoutAsWas = iniValue("consoleLayout") == layoutWas && iniValue("consoleLayoutPreset") == presetWas;
            CHECK(before && consoleAsWas && mapAsWas && tableAsWas && qsoAsWas && told == 0 && feedsAsWere && layoutAsWas && !contest,
                  "Containment: %s with a document that isn't a log: the console given up before it shows (%s); the Map and the Log Table "
                  "shown in their own windows where they were (%s, %s); QSO on its own as it was, its clock going on (%s); none told it "
                  "closed (%d); the Map's feeds as they were (%s); the layout in force as it was (%s, '%s'); no contest set-up (%s)",
                  command, consoleAsWas ? "yes" : console.visible ? "still open" : "asked in front", mapAsWas ? "the Map" : "not the Map",
                  tableAsWas ? "the Log Table" : "not the Log Table", qsoAsWas ? "yes" : "no", told, feedsAsWere ? "yes" : "no",
                  layoutAsWas ? "yes" : "changed", iniValue("consoleLayoutPreset").c_str(), contest ? "opened" : "none");
            if (contest) [contest performClose:nil];
            pump(0.2);
        };
        asWere("Start Logging");
        asWere("Start Contest...");
        [NSNotificationCenter.defaultCenter removeObserver:closing];
        [NSNotificationCenter.defaultCenter removeObserver:closed];
        H.doc = wasDoc;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
        toggle(qsoItem);
        // The Map and the Log Table closed, as the checks after expect them.
        if (mw.visible) toggle(mapItem);
        if (panelShown(tw)) toggle(panelsMenuItem(@"org.nextpad.adiflint.panels.logtable"));
    }

    // Fields... while New QSO is in the console: the rows chosen change, and New QSO fits them: its own window (hidden) keeps its own
    // width, not the frame's, and takes the rows' height, the view still filling its frame; its frame closed, on its own at that
    // size. The log's fields again after.
    {
        run("Start Logging");
        pump(0.5);
        NSWindow *qw = qsoWindow();
        NSView *qv = panelView(qw);
        const CGFloat ownWidth = [qw contentRectForFrameRect:qw.frame].size.width;
        std::vector<std::string> rows = qsoRowNames(qw);
        [findButton(qv, @"Fields…") performClick:nil];
        NSWindow *fw = windowTitled(@"New QSO Fields");
        NSTableView *ft = fw ? findTable(fw.contentView) : nil;
        NSInteger r = ft ? tableRowNamed(ft, @"RST_RCVD") : -1;
        if (r >= 0) [ft selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
        [findButton(fw.contentView, @"Remove") performClick:nil];
        [findButton(fw.contentView, @"Save") performClick:nil];
        pump(0.3);
        std::vector<std::string> fewer = qsoRowNames(qw);
        NSSize own = [qw contentRectForFrameRect:qw.frame].size, fit = qv.fittingSize;
        bool fitted = own.width == MAX(ownWidth, fit.width) && fit.height == own.height;
        bool fills = qv.window == console && frameOf(qv) && NSEqualSizes(qv.frame.size, qv.superview.bounds.size);
        act(frameOf(qv), @"frame.actions.close", nil);
        NSSize alone = [qw contentRectForFrameRect:qw.frame].size;
        CHECK(fw && r >= 0 && fewer.size() + 1 == rows.size() && !contains(fewer, "RST_RCVD") && fitted && fills && qv.window == qw &&
                  NSEqualSizes(alone, own) && NSEqualSizes(qv.frame.size, own),
              "Containment: QSO docked, Fields... (RST_RCVD removed): %zu rows, then %zu; its own window fitted to them at its own width (%s, "
              "%g before, fitting %s), the view filling its frame (%s); its frame closed, in its own window at that size (%s, the view %s)",
              rows.size(), fewer.size(), NSStringFromSize(own).UTF8String, ownWidth, NSStringFromSize(fit).UTF8String, fills ? "yes" : "no",
              NSStringFromSize(alone).UTF8String, NSStringFromRect(qv.frame).UTF8String);
        toggle(qsoItem);
        [findButton(panelView(qw), @"Fields…") performClick:nil];
        [findButton(fw.contentView, @"Use the Log's Fields") performClick:nil];
        pump(0.3);
        CHECK(qsoRowNames(qw) == rows, "Containment: QSO, Fields...: the log's fields again (%zu rows)", qsoRowNames(qw).size());
        [console performClose:nil];
        pump(0.3);
    }

    // Every panel in the registry has a host. Each of the 11 into the console (those not in Start Logging's layout as tabs of its
    // first frame), then each on its own: no panel's window holds its content while it is in the console, and the console holds each
    // through its host (its hosts' table full). And the ini seeded with windowContainment=0 (an earlier version's switch, which no
    // code reads): the panels in their hosts all the same, the line still there as it was.
    {
        struct Panel {
            NSString *name, *menuItem;
            std::function<NSWindow *()> window;
        };
        const std::vector<Panel> all = {
            {@"QSO", @"newqso", [] { return qsoWindow(); }},
            {@"Log Table", @"logtable", [] { return windowTitled(@"Log Table"); }},
            {@"Interactive Map", @"map", [] { return windowIdentified(@"map.window"); }},
            {@"Spots", @"spots", [] { return windowTitled(@"Spots"); }},
            {@"Static Map", @"contactmap", [] { return windowTitled(@"Static Map"); }},
            {@"QSO Details", @"qsodetails", [] { return windowTitled(@"QSO Details"); }},
            {@"“Elmer” Operating Aids", @"aids", [] { return windowIdentified(@"aids.window"); }},
            {@"Sync Activity", @"activity", [] { return windowTitled(@"Sync Activity"); }},
            {@"Clocks", @"clocks", [] { return windowIdentified(@"clocks.window"); }},
            {@"Spot Configuration", @"spotsources", [] { return windowIdentified(@"settings.panel.spotsources"); }},
            {@"Your Station", @"station", [] { return windowIdentified(@"settings.panel.station"); }},
        };
        id consoleObject = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"ADIFConsole"), NSSelectorFromString(@"shared"));
        auto docked = [&](NSWindow *w) { return consoleOf(w) == console && panelController(w) && !w.visible && !w.contentView; };
        run("Start Logging");
        pump(0.5);
        for (const Panel &p : all)
            if (!consoleOf(p.window())) act(frames().firstObject, @"frame.actions.addtab", p.name);
        std::string notIn;
        for (const Panel &p : all)
            if (!docked(p.window())) notIn += std::string(" ") + p.name.UTF8String;
        NSUInteger hosts = [[consoleObject valueForKey:@"hosts"] count];
        CHECK(notIn.empty() && hosts == all.size(),
              "Containment: all 11 panels in the console, each through its host: no window holds its content (%lu hosts; not contained:%s)",
              (unsigned long)hosts, notIn.empty() ? " none" : notIn.c_str());
        paneltable::checkEveryPanel("containment: all 11 panels in the console");
        [console performClose:nil];
        pump(0.3);
        std::string notOwn;
        for (const Panel &p : all) {
            NSMenuItem *mi = panelsMenuItem([@"org.nextpad.adiflint.panels." stringByAppendingString:p.menuItem]);
            toggle(mi);
            NSWindow *w = p.window();
            if (!(w.visible && panelView(w).window == w && w.contentViewController))
                notOwn += std::string(" ") + p.name.UTF8String;
            toggle(mi);
        }
        CHECK(notOwn.empty(), "Containment: each of the 11 panels on its own: in its own window, through its host (not:%s)",
              notOwn.empty() ? " none" : notOwn.c_str());
        NSString *ini = @(::ini().c_str());
        NSUInteger lines = 0;
        std::string kept;
        for (NSString *line in [ini componentsSeparatedByString:@"\n"])
            if ([line hasPrefix:@"windowContainment"]) ++lines, kept = line.UTF8String;
        CHECK(lines == 1 && kept == "windowContainment=0" && notIn.empty() && notOwn.empty(),
              "Containment: an ini from before with windowContainment=0: the panels contained all the same, the line kept as it was (%lu, "
              "\"%s\")",
              (unsigned long)lines, kept.c_str());
    }
    {  // A layout of yours that names Map Appearance, an earlier version's panel, as New QSO's tab beside Clocks (seedIni wrote it):
       // chosen, New QSO and Clocks in two frames, nothing of Map Appearance. Your layouts were written again earlier in the run (No
       // QSO, saved and deleted above), without it: the ini named it only until then.
        NSString *ini = @(::ini().c_str());
        run("Start Logging");
        pump(0.5);
        console = windowIdentified(@"console.window");
        NSMenu *options = nil;  // Layout Options: the menu of the layouts
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if (mi.action == NSSelectorFromString(@"presetChosen:")) options = m;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        [options.delegate menuNeedsUpdate:options];  // as when it opens: your layouts listed
        NSMenuItem *old = nil;
        for (NSMenuItem *mi in options.itemArray)
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.mine.Old"]) old = mi;
        if (old) [options performActionForItemAtIndex:[options indexOfItem:old]];
        pump(0.5);
        std::string seen, appearance;
        for (NSView *f in frames()) {
            Header h = header(f);
            seen += (seen.empty() ? "" : " | ") + (h.tabs.empty() ? h.choice : h.tabs);
            if (h.said().find("Map Appearance") != std::string::npos) appearance += " " + h.said();
        }
        CHECK(oldLayoutNamed && old && frames().count == 2 && (seen == "QSO | Clocks" || seen == "Clocks | QSO") && appearance.empty() &&
                  ![ini containsString:@"mapstyle"],
              "Containment: your layout naming Map Appearance chosen: QSO and Clocks in two frames (%s), no Map Appearance; written since "
              "without it",
              seen.c_str());
        paneltable::checkEveryPanel("containment: your layout naming Map Appearance chosen");
        [console performClose:nil];
        pump(0.3);
        paneltable::checkEveryPanel("containment: the end");
    }
    // Every repeating timer the panels made since New QSO first opened (ui::every's: New QSO's and the console's clocks, Clocks', the
    // Map's sun and beacons, the spot feeds', space weather's) may fire up to a tenth of its interval late (Apple's rule for a
    // repeating timer; docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "One way to do each common thing"), so the system can group their
    // wake-ups.
    {
        size_t repeating = 0;
        std::string short_;
        for (NSArray<NSTimer *> *made in @[ gTimersMade, gScheduledMade ])
            for (NSTimer *t in made) {
                if (t.timeInterval <= 0) continue;  // one that fires once
                ++repeating;
                if (t.tolerance < t.timeInterval / 10 - 1e-9 && short_.size() < 200)
                    short_ += " " + std::to_string(t.timeInterval) + " s (" + std::to_string(t.tolerance) + ")";
            }
        CHECK(repeating > 5 && short_.empty(), "Containment: each of the %zu repeating timers made may fire a tenth of its interval late "
              "(without:%s)", repeating, short_.empty() ? " none" : short_.c_str());
    }
    captureTimers(false);

}

}  // namespace panelhosts
