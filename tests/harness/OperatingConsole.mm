// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating view's checks: Start Logging's layout (Map Focus, the Map On the Air), then All-in-One, its Map put back; a long note
// wrapping; the Log Table's New File and Open File; the layouts (Layout Options' items) and the console's toolbar, each
// layout at the window's least size with nothing cut off; frames dragged into tabs, their actions and regions, all kept by the
// layout; Night Mode; Save Layout As; each panel's own view keeping none of the console's least sizes; Start Contest's layout, and
// the console filling its screen as it opens again. And, in a mode of their own, layouts saved by a newer build (another version).
//
// Needs:    the Map open (InteractiveMap's opening); HRDLog.net On Air said in New QSO, as the Map's spots leave it (onAirShown()
//           posts it when they haven't run).
// Modes:    versions() alone, in the layout versions mode (ADIFLINT_TEST_LAYOUT_VERSIONS), its ini seeded first (seedIni).

#import "Harness.h"
#import "Parts.h"

namespace operatingconsole {

using namespace interactivemap;

NSWindow *qwL;
static NSWindow *host, *mapw0, *tw;
static NSTableView *tt;

// HRDLog.net On Air said in New QSO's spot line, as the Map's spots leave it (Spot when logging posts it once, and the line stays):
// posted here, once, when they haven't run, so the layouts' checks see New QSO as in the whole run.
static void onAirShown() {
    if (partRan("InteractiveMap.spots")) return;
    NSWindow *q = qsoWindow();
    NSTextField *line = (NSTextField *)viewWithIdentifier(panelView(q), @"qso.spot.status");
    NSButton *box = (NSButton *)viewWithIdentifier(panelView(q), @"qso.spot.hrdlog");
    setBox(box, true);
    qsoControl(q, @"CALL").stringValue = @"DL2XYZ";
    qsoControl(q, @"FREQ").stringValue = @"7.012";
    qsoControl(q, @"MODE").stringValue = @"CW";
    [findButton(panelView(q), @"Log QSO") performClick:nil];
    waitUntil([&] { return [line.stringValue containsString:@"On Air: 7012"]; });
    setBox(box, false);
}

#pragma mark - Start Logging

// One of Layout Options' layouts, by its title (the menu bar's Logging & Operating).
static NSMenuItem *layoutTitled(NSString *title) {
    NSMenuItem *found = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        [m.delegate menuNeedsUpdate:m];
        for (NSMenuItem *mi in m.itemArray) {
            if (mi.action == NSSelectorFromString(@"presetChosen:") && [mi.title isEqualToString:title]) found = mi;
            if (mi.submenu && !found) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    return found;
}

void startLogging() {
    for (NSString *key in NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys)
        if ([key hasPrefix:@"NSSplitView Subview Frames adif.layout"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    // New QSO with a contact half typed: Start Logging brings it into the console with what is typed kept. It starts in its own
    // window, or in the console when the console is open already (in the whole run, the activation layout is left open before this).
    run("New QSO...");
    NSWindow *own = qsoWindow();
    const bool inOwn = own && own.visible && !consoleOf(own);
    qsoControl(own, @"CALL").stringValue = @"W1AW";
    qsoControl(own, @"RST_SENT").stringValue = @"579";
    run("Start Logging");
    pump(0.3);
    host = windowIdentified(@"console.window");
    mapw0 = mapw;
    qwL = qsoWindow();
    NSMenuItem *mapFocus = layoutTitled(@"Map Focus"), *allInOne = layoutTitled(@"All-in-One");
    CHECK(host && host.visible && panelShown(qwL) && panelShown(mapw0) && mapFocus.state == NSControlStateValueOn &&
              !panelShown(windowTitled(@"Log Table")),
          "Start Logging: the Map and New QSO share the Map Focus layout, the Log Table not in it");
    CHECK(consoleOf(qwL) && [qsoControl(qwL, @"CALL").stringValue isEqualToString:@"W1AW"] &&
              [qsoControl(qwL, @"RST_SENT").stringValue isEqualToString:@"579"],
          "Start Logging: New QSO, half typed (%s), in the console with what was typed kept (CALL %s, RST_SENT %s)",
          inOwn ? "in its own window" : "docked already", qsoControl(qwL, @"CALL").stringValue.UTF8String,
          qsoControl(qwL, @"RST_SENT").stringValue.UTF8String);
    {  // and the keyboard in its call field, as when New QSO opens with Start Logging
        NSTextField *call = qsoControl(qwL, @"CALL");
        id responder = host.firstResponder;
        const bool callTyped =
            call && (responder == call || ([responder isKindOfClass:NSTextView.class] && ((NSTextView *)responder).delegate == (id)call));
        CHECK(callTyped, "Start Logging: New QSO, half typed (%s), has the keyboard in its call field (the console's first responder: %s)",
              inOwn ? "in its own window" : "docked already", responder ? NSStringFromClass([responder class]).UTF8String : "none");
    }
    // The checks that follow work in All-in-One: the Map, the Log Table and New QSO together (and the spots).
    if (allInOne) [allInOne.menu performActionForItemAtIndex:[allInOne.menu indexOfItem:allInOne]];
    pump(0.3);
    tw = windowTitled(@"Log Table");
    tt = tw ? findTable(panelView(tw)) : nil;
    CHECK(allInOne && host.visible && panelShown(qwL) && panelShown(mapw0) && panelShown(tw),
          "All-in-One: the Map, the Log Table and New QSO share it");
    qsoControl(qwL, @"CALL").stringValue = @"";
    qsoControl(qwL, @"RST_SENT").stringValue = @"599";
    if (qwL && consoleOf(qwL)) {  // its rows made again while in the console: its own window keeps its width, not the frame's
        const NSSize was = [qwL contentRectForFrameRect:qwL.frame].size;
        const CGFloat frameWidth = NSWidth(panelView(qwL).frame), own = frameWidth + 157;
        [qwL setContentSize:NSMakeSize(own, was.height)];
        run("New QSO...");
        pump(0.2);
        const CGFloat after = [qwL contentRectForFrameRect:qwL.frame].size.width;
        CHECK(consoleOf(qwL) && after == own, "New QSO's rows made again in the console: its own window keeps its width (%g, not the frame's %g): %g",
              own, frameWidth, after);
        [qwL setContentSize:was];
    }
    // Its Map: On the Air, the last five minutes' spots, plain DX (no POTA), at 2.5×.
    pump(0.2);
    if (mapw0) {
        NSView *mc = panelView(mapw0);  // in the console its window has no content
        NSTextField *zoomText = nil;
        std::function<void(NSView *)> seekZoom = [&](NSView *v) {
            if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue hasSuffix:@"×"]) zoomText = (NSTextField *)v;
            for (NSView *k in v.subviews) seekZoom(k);
        };
        seekZoom(mc);
        CHECK(((NSSegmentedControl *)viewWithIdentifier(mc, @"map.workflow")).selectedSegment == 1 &&
                  ((NSPopUpButton *)viewWithIdentifier(mc, @"map.filter.age")).indexOfSelectedItem == 1 &&
                  !viewWithIdentifier(mc, @"map.hunt").hidden && [zoomText.stringValue isEqualToString:@"2.5×"],
              "Start Logging's Map: On the Air, the last 5 minutes, the hunt shown, at 2.5× (%s)", zoomText.stringValue.UTF8String);
        // Back as the tests after expect: the whole world in view (the list shows the stations in view), the
        // last 30 minutes' spots.
        NSButton *world = nil;
        std::function<void(NSView *)> seekWorld = [&](NSView *v) {
            if ([v isKindOfClass:NSButton.class] && [v.toolTip hasPrefix:@"The whole world"]) world = (NSButton *)v;
            for (NSView *k in v.subviews) seekWorld(k);
        };
        seekWorld(mc);
        CHECK(world != nil, "the Map's World button");
        [world performClick:nil];
        NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(mc, @"map.filter.age");
        [age selectItemAtIndex:4];
        [age sendAction:age.action to:age.target];
    }
}

#pragma mark - Layouts, frames and tabs

void layouts() {
    onAirShown();
    if (qwL) {  // within the frame as it is seen, with a long note: the note wraps, nothing widens it
        NSView *qc = panelView(qwL);
        NSTextField *note = (NSTextField *)viewWithIdentifier(qc, @"newqso.note");
        NSString *was = note.stringValue;
        note.stringValue = @"Also written, from the profile Profile 1: MY_STATE IN, MY_RIG QMX, TX_PWR 5 W, MY_ANTENNA EFHW, "
                           @"MY_CITY Indianapolis, MY_COUNTY Marion";
        [host.contentView layoutSubtreeIfNeeded];
        [host.contentView layoutSubtreeIfNeeded];  // the note's height follows its width
        NSClipView *clip = qc.enclosingScrollView.contentView;
        CGFloat seen = clip ? NSWidth(clip.bounds) : NSWidth(qc.bounds);
        NSRect nr = note ? [note convertRect:note.bounds toView:qc] : NSZeroRect;
        // What it needs fits the Operating view's least frame (420, New QSO's entry in the panel table, PanelTable.mm), so its clocks
        // and notes never run past a narrow frame's edge.
        CHECK(qc.fittingSize.width <= 420, "New QSO needs no more than its least frame: %.0f wide", qc.fittingSize.width);
        CHECK(clip && NSWidth(qc.frame) <= seen + 0.5 && note && NSMaxX(nr) <= seen &&
                  (NSHeight(nr) > 20 || note.attributedStringValue.size.width <= NSWidth(nr) + 1),  // wrapped, or it fits on one line
              "New QSO with a long note: as wide as its frame (%.0f of %.0f), the note wrapped (to %.0f, %.0f high)", NSWidth(qc.frame), seen,
              NSMaxX(nr), NSHeight(nr));
        note.stringValue = was;
    }
    // The Log Table in a frame: Add Row under it, alone; its other commands in its frame's ⋯ menu (Log, Import, Export, Log Tools), the
    // menus the Logbook view's toolbar has (in its window, the toolbar's).
    {
        NSView *tablePane = tw ? panelView(tw) : nil;
        NSView *frame = tablePane;
        while (frame && ![NSStringFromClass(frame.class) isEqualToString:@"ADIFConsoleFrame"]) frame = frame.superview;
        // A frame's ⋯ menu is its front panel's: the Log Table's tab brought to the front first, the other put back after.
        NSSegmentedControl *tabs = frame ? (NSSegmentedControl *)viewWithIdentifier(frame, @"frame.tabs") : nil;
        const NSInteger frontWas = tabs.hidden ? -1 : tabs.selectedSegment;
        auto showTab = [&](NSInteger at) {
            if (at < 0 || at >= tabs.segmentCount || at == tabs.selectedSegment) return;
            tabs.selectedSegment = at;
            [tabs sendAction:tabs.action to:tabs.target];
            pump(0.3);
        };
        for (NSInteger i = 0; !tabs.hidden && i < tabs.segmentCount; ++i)
            if ([[tabs labelForSegment:i] isEqualToString:@"Log Table"]) showTab(i);
        // Each menu by an item of it: the frame's ⋯ submenus, or the toolbar's when an earlier part left the table in its own window.
        std::string menus;
        for (NSString *item : {@"log.log.openfile", @"log.import.0", @"log.export.shown.csv", @"log.tools.check"})
            if (NSMenuItem *mi = logbookItem(tablePane, [item componentsSeparatedByString:@"."][1], item))
                menus += (menus.empty() ? "" : " ") + str(mi.identifier);
        NSMutableArray *buttons = [NSMutableArray array];
        if (tablePane) collect(tablePane, NSButton.class, buttons);
        std::string titled;  // the buttons under the table (the filter bar's More Filters… is above it, Details' Add Field… beside it)
        for (NSButton *b in buttons)
            if (([b.title hasSuffix:@"…"] || [b.title isEqualToString:@"Add Row"]) && ![b.identifier hasPrefix:@"table.filter."] &&
                ![b.identifier hasPrefix:@"table.fields."])
                titled += (titled.empty() ? "" : ", ") + str(b.title);
        CHECK(viewWithIdentifier(tablePane, @"table.addrow") && titled == "Add Row" &&
                  menus == "log.log.openfile log.import.0 log.export.shown.csv log.tools.check",
              "Log Table %s: Add Row under it, alone (%s); its menus' %s", frame ? "in a frame" : "in its window", titled.c_str(),
              menus.c_str());
        showTab(frontWas);
    }
    // The layouts: Layout Options' items (the menu bar's Logging & Operating).
    NSMutableArray<NSMenuItem *> *layouts = [NSMutableArray array];
    std::function<void(NSMenu *)> findLayouts = [&](NSMenu *m) {
        [m.delegate menuNeedsUpdate:m];
        for (NSMenuItem *mi in m.itemArray) {
            if (mi.action == NSSelectorFromString(@"presetChosen:")) [layouts addObject:mi];
            if (mi.submenu) findLayouts(mi.submenu);
        }
    };
    findLayouts(NSApp.mainMenu);
    auto resetLayout = [&](NSMenu *options) {  // Restore Default Layout, when the chosen layout was changed
        [options.delegate menuNeedsUpdate:options];
        for (NSMenuItem *r in options.itemArray)
            if ([r.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"] && r.enabled)
                return [options performActionForItemAtIndex:[options indexOfItem:r]], true;
        return false;
    };
    auto chooseAsChanged = [&](NSInteger i) {  // a layout as you left it
        NSMenuItem *mi = layouts[(NSUInteger)i];
        [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    };
    auto chooseLayout = [&](NSInteger i) {  // a layout as it comes: a layout keeps your changes, so the tests' own are reset
        chooseAsChanged(i);
        resetLayout(layouts[(NSUInteger)i].menu);
    };
    NSInteger count = (NSInteger)layouts.count;
    CHECK(count == 4, "Map Focus, Log Focus, Spots Focus and All-in-One to choose (%ld)", (long)count);
    if (count < 4) return;
    const NSInteger kAllInOne = 3, kLogFocus = 1;
    if (mapw0) {  // a request isn't given back later: Start Logging asks New QSO for the keyboard, a layout chosen doesn't
        NSView *map = nil;
        std::function<void(NSView *)> seekMap = [&](NSView *v) {
            if ([v isKindOfClass:NSClassFromString(@"ADIFMapView")]) map = v;
            for (NSView *k in v.subviews)
                if (!map) seekMap(k);
        };
        seekMap(panelView(mapw0));
        const bool clicked = map && [host makeFirstResponder:map];  // the keyboard in the Map, as a click there puts it
        chooseLayout(kAllInOne);  // the same layout, rebuilt
        NSTextField *call = qsoControl(qwL, @"CALL");
        id responder = host.firstResponder;
        const bool callTyped =
            call && (responder == call || ([responder isKindOfClass:NSTextView.class] && ((NSTextView *)responder).delegate == (id)call));
        CHECK(clicked && !callTyped, "the keyboard put in the Map, then a layout chosen: New QSO's call field doesn't take it back (%s)",
              responder ? NSStringFromClass([responder class]).UTF8String : "none");
    }
    NSMenu *layoutMenu = layouts.firstObject.menu;
    auto menuItem = [&](NSString *identifier) -> NSMenuItem * {
        for (NSMenuItem *mi in layoutMenu.itemArray)
            if ([mi.identifier isEqualToString:identifier]) return mi;
        return nil;
    };
    NSInteger standard = [layoutMenu indexOfItem:menuItem(@"org.nextpad.adiflint.layouts.standard")];
    NSInteger visible = [layoutMenu indexOfItem:menuItem(@"org.nextpad.adiflint.layouts.visible")];
    NSMenuItem *removeLayout = menuItem(@"org.nextpad.adiflint.layouts.delete");
    CHECK(standard >= 0 && visible > standard && [layoutMenu itemAtIndex:standard].title.length &&
              [layoutMenu itemAtIndex:visible].title.length && [[layouts.firstObject title] isEqualToString:@"Map Focus"] &&
              [[layouts.lastObject title] isEqualToString:@"All-in-One"] &&
              [layouts.firstObject.toolTip isEqualToString:@"The Map, with New QSO beside it"] &&
              menuItem(@"org.nextpad.adiflint.layouts.preset.log-focus") == layouts[1],
          "Layout Options: the standard layouts under their heading, short names, each described by its tooltip");
    CHECK(removeLayout && !removeLayout.enabled, "Delete Saved Layout is disabled for a built-in layout");
    // The console's toolbar (Windowing/ConsoleToolbar.h): its layout menu shows Layout Options' own menu, the one the plugin's
    // menu holds (not a copy); and the toolbar keeps nothing: not customisable, its configuration not autosaved (AppKit would keep it in
    // the defaults, as "NSToolbar Configuration" and its identifier), nothing of it in the ini.
    NSMenuToolbarItem *layoutItem = (NSMenuToolbarItem *)toolbarItem(host, @"console.toolbar.layout");
    {
        NSToolbar *bar = host.toolbar;
        std::string kept;
        for (NSString *key in NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys)
            if ([key containsString:@"console.toolbar"]) kept += std::string(" ") + key.UTF8String;
        CHECK([layoutItem isKindOfClass:NSMenuToolbarItem.class] && layoutItem.menu == layoutMenu && layoutMenu.supermenu != nil &&
                  [bar.identifier isEqualToString:@"console.toolbar"],
              "the console's toolbar: its layout menu is Layout Options' own menu, the plugin's menu's still (%s in %s)",
              layoutItem.menu.title.UTF8String ?: "no menu", layoutMenu.supermenu.title.UTF8String ?: "none");
        CHECK(bar && !bar.allowsUserCustomization && !bar.autosavesConfiguration && kept.empty() && ini().find("toolbar") == std::string::npos,
              "the console's toolbar keeps nothing: not customisable, its configuration not autosaved, no defaults key and no ini line for "
              "it (%s)", kept.empty() ? "none" : kept.c_str());
    }
    auto mapNamed = [&]() {  // a frame of the console names the Map (its menu, or a tab): asked of the console, not the Map
        bool named = false;
        std::function<void(NSView *)> seek = [&](NSView *v) {
            if ([v isKindOfClass:NSPopUpButton.class] && [v.accessibilityLabel isEqualToString:@"Frame contents"] && !v.hidden)
                named |= [((NSPopUpButton *)v).titleOfSelectedItem isEqualToString:@"Interactive Map"];
            if ([v isKindOfClass:NSSegmentedControl.class] && [v.identifier isEqualToString:@"frame.tabs"] && !v.hidden)
                for (NSInteger k = 0; k < ((NSSegmentedControl *)v).segmentCount; ++k)
                    named |= [[(NSSegmentedControl *)v labelForSegment:k] isEqualToString:@"Interactive Map"];
            for (NSView *k in v.subviews) seek(k);
        };
        if (host.visible) seek(host.contentView);
        return named;
    };
    std::string misnamed;  // each layout the toolbar's layout menu doesn't name as it is chosen
    for (NSInteger i = 0; i < count; ++i) {
        chooseLayout(i);
        pump(0.3);
        if (![layoutItem.title isEqualToString:layouts[(NSUInteger)i].title])
            misnamed += std::string(" ") + layouts[(NSUInteger)i].title.UTF8String + ": " + (layoutItem.title.UTF8String ?: "none") + ";";
        [host.contentView layoutSubtreeIfNeeded];
        std::vector<NSRect> rects;
        std::string bad;
        bool mapLooked = false;  // the positive half: where a frame holds the Map, it was measured (not skipped as not shown)
        for (NSWindow *w : {mapw0, tw, qwL}) {
            if (!panelShown(w)) continue;
            mapLooked |= w == mapw0 && panelView(w);
            NSView *c = panelView(w);
            NSRect r = [c convertRect:c.visibleRect toView:nil];
            for (const NSRect &o : rects)
                if (NSIntersectionRect(o, r).size.width > 1 && NSIntersectionRect(o, r).size.height > 1) bad += " overlap";
            rects.push_back(r);
        }
        for (NSWindow *w : {qwL, tw})
            for (NSString *title : {@"Log QSO", @"Close", @"Fields…", @"Spots…", @"Contest…"}) {
                NSButton *btn = findButton(panelView(w), title);
                if (w == qwL && [title isEqualToString:@"Log QSO"] && (!btn || btn.hidden))  // New QSO is in each layout
                    bad += " Log QSO missing";
                if (!btn || btn.hidden) continue;
                NSRect vis = btn.visibleRect;
                if (vis.size.width < btn.bounds.size.width - 0.5 || vis.size.height < btn.bounds.size.height - 0.5)
                    bad += std::string(" ") + title.UTF8String + " cut off";
            }
        if (mapNamed() && !mapLooked) bad += " the Map in a frame but not measured";
        CHECK(bad.empty(), "Operating view %ld: no frame over another, New QSO's buttons in view (%s)", (long)i, bad.c_str());
    }
    CHECK(count && misnamed.empty(), "the console's toolbar names each layout as it is chosen, as Layout Options does (%ld layouts;%s)",
          (long)count, misnamed.c_str());
    {  // every layout at the window's least size: no button or menu cut off in any frame
        int controls = 0;  // the buttons and menus looked at (the positive half: the Map's were found)
        std::function<void(NSView *, std::string &)> cut = [&](NSView *v, std::string &out) {
            if (v.hidden) return;
            if ([v isKindOfClass:NSScrollView.class] &&
                ![NSStringFromClass([((NSScrollView *)v).documentView class]) isEqualToString:@"ADIFConsoleBody"])
                return;
            if ([v isKindOfClass:NSButton.class] || [v isKindOfClass:NSPopUpButton.class]) {
                ++controls;
                NSRect vr = v.visibleRect;
                if (v.bounds.size.width > 4 && (vr.size.width < v.bounds.size.width - 0.5 || vr.size.height < v.bounds.size.height - 0.5))
                    out += std::string(" [") + (([v isKindOfClass:NSButton.class] ? ((NSButton *)v).title : @"menu") ?: @"").UTF8String + "]";
            }
            for (NSView *k in v.subviews) cut(k, out);
        };
        // With the toolbar (Windowing/ConsoleToolbar.h): at its least size the window is its content's least (the frames' and the status
        // bar's, to which the toolbar adds nothing) under its title bar with the toolbar; the toolbar's height is what that bar has over
        // a title bar alone (measured, not assumed: it differs between macOS versions).
        // The panel buttons go into the toolbar's overflow menu first, the layout menu last (HIG Toolbars: define which items move
        // there): at each layout's least size the layout menu in view, and the panel buttons whole in view or listed in the overflow
        // menu as the Panels menu lists them (Show or Hide each), never AppKit's collapsed pop-up, blank for buttons that can each be on.
        auto panelsListed = [](NSToolbarItemGroup *buttons) {
            std::string expected = std::string(buttons.menuFormRepresentation.title.UTF8String ?: "?") + " >";
            for (NSUInteger k = 0; k < buttons.subitems.count; ++k)
                expected += std::string(k ? " | " : " ") + ([buttons isSelectedAtIndex:(NSInteger)k] ? "Hide " : "Show ") +
                            (buttons.subitems[k].label.UTF8String ?: "");
            return expected;
        };
        std::string overflowed, overflowBad, overflowSaid;
        std::string lessThan;
        CGFloat barHeight = 0, titleBar = NSHeight([NSWindow frameRectForContentRect:NSMakeRect(0, 0, 100, 100) styleMask:host.styleMask]) - 100;
        for (NSInteger i = 0; i < count; ++i) {
            chooseLayout(i);
            [host setContentSize:host.contentMinSize];
            pump(0.3);
            {
                CGFloat bar = NSHeight(host.frame) - NSHeight(host.contentView.frame);
                if (!barHeight) barHeight = bar;
                if (std::fabs(bar - barHeight) > 0.5 || std::fabs(host.minSize.height - (host.contentMinSize.height + bar)) > 0.5 ||
                    std::fabs(host.minSize.width - host.contentMinSize.width) > 0.5 ||
                    std::fabs(NSHeight(host.contentView.frame) - host.contentMinSize.height) > 0.5)
                    lessThan += " " + std::to_string((long)i) + ": the window " + NSStringFromSize(host.frame.size).UTF8String + ", least " +
                                NSStringFromSize(host.minSize).UTF8String + ", content least " +
                                NSStringFromSize(host.contentMinSize).UTF8String + ";";
            }
            {
                NSToolbarItem *layoutShown = toolbarItem(host, @"console.toolbar.layout");
                NSToolbarItemGroup *buttons = (NSToolbarItemGroup *)toolbarItem(host, @"console.toolbar.panels");
                NSArray *inView = host.toolbar.visibleItems ?: @[];
                if (![inView containsObject:layoutShown]) overflowBad += " " + std::to_string((long)i) + ": the layout menu not in view;";
                if (!buttons || buttons.controlRepresentation != NSToolbarItemGroupControlRepresentationExpanded)
                    overflowBad += " " + std::to_string((long)i) + ": the panel buttons can collapse into a pop-up;";
                else if (![inView containsObject:buttons]) {
                    std::vector<std::string> said = toolbarOverflow(host);
                    if (std::find(said.begin(), said.end(), panelsListed(buttons)) == said.end())
                        overflowed += " " + std::to_string((long)i);
                }
            }
            std::string o;
            bool mapLooked = false;
            for (NSWindow *w : {mapw0, tw, qwL}) {
                if (!panelShown(w)) continue;  // not in this layout: its content back in its own (hidden) window
                std::string one;
                int before = controls;
                cut(panelView(w), one);
                mapLooked |= w == mapw0 && controls > before;
                if (!one.empty()) o += std::string(" | ") + w.title.UTF8String + ":" + one;
            }
            if (mapNamed() && !mapLooked) o += " | the Map in a frame, none of its buttons or menus found";
            CHECK(o.empty(), "Operating view %ld at its least size (%s): no button or menu cut off (%s)", (long)i,
                  NSStringFromSize(host.contentMinSize).UTF8String, o.c_str());
        }
        {   // At its narrowest, 480 points (rebuild's floor: a console of one narrow panel at its least), the view switcher stays in
            // view; the layout menu and the panel buttons are in the overflow menu, which lists the layout by its name and every panel as
            // the Panels menu does (Show or Hide each, as each is lit). The window narrowed alone, the arrangement left as it is.
            [host setContentSize:NSMakeSize(480, host.contentMinSize.height)];
            pump(0.5);
            NSToolbarItemGroup *buttons = (NSToolbarItemGroup *)toolbarItem(host, @"console.toolbar.panels");
            NSArray *inView = host.toolbar.visibleItems ?: @[];
            std::string expected = panelsListed(buttons);
            std::vector<std::string> said = toolbarOverflow(host);
            for (const std::string &line : said) overflowSaid += " [" + line + "]";
            NSToolbarItem *layoutShown = toolbarItem(host, @"console.toolbar.layout");
            if (![inView containsObject:toolbarItem(host, @"views.switcher")]) overflowBad += " at 480: the view switcher not in view;";
            if (![inView containsObject:layoutShown] && std::find(said.begin(), said.end(), layoutItem.title.UTF8String) == said.end())
                overflowBad += " at 480: the layout menu neither in view nor listed;";
            if (!buttons || [inView containsObject:buttons]) overflowBad += " at 480: the panel buttons in view;";
            if (std::find(said.begin(), said.end(), expected) == said.end()) overflowBad += " at 480: not listed: " + expected + ";";
            [host setFrame:NSMakeRect(0, 90, 1728, 994) display:YES];
            pump(0.3);
        }
        CHECK(count && overflowBad.empty() && overflowed.empty(),
              "the console's toolbar: at each layout's least size its layout menu in view and its panel buttons in view or listed in the "
              "overflow menu, never a pop-up (%ld layouts); at 480 points wide, the view switcher in view, the layout menu and the panel "
              "buttons listed in the overflow menu (%s;%s%s)",
              (long)count, overflowSaid.c_str(), overflowBad.c_str(),
              overflowed.empty() ? "" : (" in neither at the least size of" + overflowed).c_str());
        // And the room it keeps is whole: each layout chosen with the window at its least size (the console sizes its frames as it
        // builds them), every frame at least its panels' least size. (A window made smaller with a layout in it shares the change among
        // each split's frames in proportion: the frames are sized to their least only as the console builds them.)
        for (NSInteger i = 0; i < count; ++i) {
            chooseLayout(i);
            [host setContentSize:host.contentMinSize];
            pump(0.2);
            chooseLayout(i);
            pump(0.3);
            NSMutableArray *framesNow = [NSMutableArray array];
            std::function<void(NSView *)> seekFrames = [&](NSView *v) {
                if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"]) [framesNow addObject:v];
                else
                    for (NSView *k in v.subviews) seekFrames(k);
            };
            seekFrames(host.contentView);
            for (NSView *f in framesNow) {
                NSSize least = [[f valueForKey:@"leastSize"] sizeValue];
                if (NSWidth(f.frame) < least.width - 0.5 || NSHeight(f.frame) < least.height - 0.5)
                    lessThan += " " + std::to_string((long)i) + ": a frame " + NSStringFromSize(f.frame.size).UTF8String + " under its least " +
                                NSStringFromSize(least).UTF8String + " in " + NSStringFromSize(host.contentView.frame.size).UTF8String + ";";
            }
            if (framesNow.count == 0) lessThan += " " + std::to_string((long)i) + ": no frames;";
        }
        CHECK(count && lessThan.empty() && barHeight > titleBar,
              "Operating view at its least size, with its toolbar: the window its content's least (the frames' and the status bar's) "
              "under a title bar of %.0f points with the toolbar (%.0f more than a title bar alone); each layout chosen there, every frame "
              "at least its panels' least size (%ld layouts;%s)",
              barHeight, barHeight - titleBar, (long)count, lessThan.c_str());
        [host setFrame:NSMakeRect(0, 90, 1728, 994) display:YES];
    }
    {  // the window at its least: the buttons move, none is lost
        [host setContentSize:host.contentMinSize];
        pump(0.3);
        [host.contentView layoutSubtreeIfNeeded];
        std::string bad;
        for (NSString *title : {@"Log QSO", @"Close", @"Fields…", @"Spots…", @"Contest…"}) {
            NSButton *btn = findButton(panelView(qwL), title);
            if (btn && (btn.visibleRect.size.width < btn.bounds.size.width - 0.5 || btn.visibleRect.size.height < btn.bounds.size.height - 0.5))
                bad += std::string(" ") + title.UTF8String;
        }
        CHECK(bad.empty(), "Operating view at its least size: New QSO's buttons all in view (%s)", bad.c_str());
        NSTextField *st = (NSTextField *)viewWithIdentifier(host.contentView, @"console.status");
        NSTextField *clk = (NSTextField *)viewWithIdentifier(host.contentView, @"console.clock");
        CHECK(st && clk && st.stringValue.length > 0 && [clk.stringValue hasSuffix:@"UTC"] && NSMinY(st.frame) >= 0,
              "Operating view: a status bar with the log and the UTC time (%s; %s)", st.stringValue.UTF8String, clk.stringValue.UTF8String);
        // Its clock keeps time on the second, with every clock (one shared tick: Foundation/Timers.h), and in every run loop mode: it
        // goes on while a menu is open or a window is resized (the event-tracking mode, run here in slices of 5 ms).
        NSString *shownBefore = clk.stringValue;
        double turnedAt = -1;
        for (NSDate *until = [NSDate dateWithTimeIntervalSinceNow:1.5]; turnedAt < 0 && until.timeIntervalSinceNow > 0;) {
            [NSRunLoop.currentRunLoop runMode:NSEventTrackingRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
            if (![clk.stringValue isEqualToString:shownBefore]) turnedAt = std::fmod(NSDate.date.timeIntervalSince1970, 1);
        }
        CHECK(turnedAt >= 0 && turnedAt < 0.25,
              "Operating: its UTC clock ticks while a menu tracks, just after each second turns (%.3f s after it; -1: no tick)", turnedAt);
        [host setFrame:NSMakeRect(0, 90, 1728, 994) display:YES];
        pump(0.2);
    }
    chooseLayout(kAllInOne);
    pump(0.3);
    qsoControl(qwL, @"CALL").stringValue = @"W1LAY";
    qsoControl(qwL, @"FREQ").stringValue = @"14.074";
    qsoControl(qwL, @"MODE").stringValue = @"FT8";
    if (NSTextField *grid = qsoControl(qwL, @"GRIDSQUARE")) grid.stringValue = @"FN42";
    [findButton(panelView(qwL), @"Log QSO") performClick:nil];
    pump(0.5);
    NSString *chosenCall = @"none";
    NSString *callColumn = @"";
    for (NSTableColumn *c in tt.tableColumns)
        if ([c.title isEqualToString:@"CALL"]) callColumn = c.identifier;
    if (tt.selectedRow >= 0) chosenCall = cell(tt, tt.selectedRow, callColumn);
    CHECK([chosenCall isEqualToString:@"W1LAY"], "the QSO logged is chosen in the Log Table (%s)", chosenCall.UTF8String);
    {  // A frame dragged onto another's header becomes a tab there; a tab brings its panel forward; both are kept
        auto framesOf = [&]() {
            std::vector<NSView *> out;
            std::function<void(NSView *)> seek = [&](NSView *v) {
                if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"]) out.push_back(v);
                for (NSView *k in v.subviews) seek(k);
            };
            seek(host.contentView);
            return out;
        };
        auto headerOf = [&](NSView *f) -> NSView * {
            for (NSView *k in f.subviews)
                if ([NSStringFromClass(k.class) isEqualToString:@"ADIFConsoleHeader"]) return k;
            return nil;
        };
        auto frameShowing = [&](NSWindow *w) -> NSView * {  // the frame whose front panel is that window's
            for (NSView *f : framesOf())
                if ([panelView(w) isDescendantOf:f]) return f;
            return nil;
        };
        auto ini = [&]() {
            return @(::ini().c_str());
        };
        NSView *qf = frameShowing(qwL), *lf = frameShowing(tw);
        size_t before = framesOf().size();
        FakeDrag *fake = [[FakeDrag alloc] init];
        fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
        [fake.draggingPasteboard clearContents];
        [fake.draggingPasteboard setString:[[lf valueForKey:@"index"] stringValue] forType:@"org.nextpad.adiflint.frame"];
        id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)fake;
        NSView *qh = headerOf(qf);
        NSRect qhr = qh ? [qh convertRect:qh.bounds toView:nil] : NSZeroRect;
        NSRect qbr = qf ? [qf convertRect:qf.bounds toView:nil] : NSZeroRect;
        fake.draggingLocation = NSMakePoint(NSMidX(qbr), NSMidY(qbr) - NSHeight(qbr) / 4);  // its body: they would swap
        NSDragOperation overBody = qf ? [(id<NSDraggingDestination>)qf draggingUpdated:info] : NSDragOperationNone;
        bool bodyMarked = qf.layer.borderWidth > 0;
        fake.draggingLocation = NSMakePoint(NSMidX(qhr), NSMidY(qhr));  // its header: a tab there
        NSDragOperation overHeader = qf ? [(id<NSDraggingDestination>)qf draggingUpdated:info] : NSDragOperationNone;
        bool headerMarked = qf.layer.borderWidth == 0;
        NSDragOperation overItself = lf ? [(id<NSDraggingDestination>)lf draggingUpdated:info] : NSDragOperationMove;
        bool dropped = qf && [(id<NSDraggingDestination>)qf performDragOperation:info];
        pump(0.3);
        [host.contentView layoutSubtreeIfNeeded];
        NSView *both = frameShowing(tw);
        NSSegmentedControl *tabs = both ? (NSSegmentedControl *)viewWithIdentifier(both, @"frame.tabs") : nil;
        NSArray *items = [both valueForKey:@"panels"];
        NSString *saved = ini();
        CHECK(qf && lf && qf != lf && overBody == NSDragOperationMove && bodyMarked && overHeader == NSDragOperationMove && headerMarked &&
                  overItself == NSDragOperationNone && dropped && framesOf().size() == before - 1 && tabs && !tabs.hidden &&
                  tabs.segmentCount == 2 && items.count == 2 && [[tabs labelForSegment:tabs.selectedSegment] isEqualToString:@"Log Table"] &&
                  panelShown(tw) && panelShown(qwL) && !frameShowing(qwL) &&
                  [saved containsString:@"{\"stack\":[\"newqso\",\"logtable\"],\"front\":1,"],
              "The Log Table's frame dropped on New QSO's header: one frame, two tabs, the Log Table in front, New QSO behind "
              "its tab, the layout saved (%zu to %zu frames; %ld tabs)",
              before, framesOf().size(), (long)tabs.segmentCount);
        if (tabs) {
            NSInteger qsoTab = -1;
            for (NSInteger k = 0; k < tabs.segmentCount; ++k)
                if ([[tabs labelForSegment:k] isEqualToString:@"QSO"]) qsoTab = k;
            tabs.selectedSegment = qsoTab;
            [tabs sendAction:tabs.action to:tabs.target];
            pump(0.3);
            NSView *front = frameShowing(qwL);
            NSSegmentedControl *after = front ? (NSSegmentedControl *)viewWithIdentifier(front, @"frame.tabs") : nil;
            CHECK(qsoTab >= 0 && front && !frameShowing(tw) && after && [[after labelForSegment:after.selectedSegment] isEqualToString:@"QSO"] &&
                      [findButton(panelView(qwL), @"Log QSO") window] == host && panelShown(tw),
                  "New QSO's tab: New QSO in front, the Log Table behind its tab and still open");
        }
        chooseLayout(kAllInOne);  // as it was
        pump(0.3);
        CHECK(framesOf().size() == before && frameShowing(qwL) && frameShowing(tw) && frameShowing(qwL) != frameShowing(tw),
              "The layout chosen again: a frame each, no tabs");
        // The Map's list is hidden while the Log Table shares the console. The Log Table's frame closed, then the Map's: the Map opens
        // in its place again. Opened in a window of its own from its frame, its list is at its size there (at least 110 points high,
        // not collapsed with its search field's button over the status bar), nothing overlapping.
        auto closeFrameOf = [&](NSWindow *w) {
            NSView *f = frameShowing(w);
            NSButton *close = nil;
            std::function<void(NSView *)> seek = [&](NSView *v) {
                if ([v isKindOfClass:NSButton.class] && [v.toolTip isEqualToString:@"Close this frame"]) close = (NSButton *)v;
                for (NSView *k in v.subviews) seek(k);
            };
            if (f) seek(f);
            [close performClick:nil];
            pump(0.3);
            return close != nil;
        };
        chooseLayout(kAllInOne);
        pump(0.3);
        NSView *mapList = viewWithIdentifier(panelView(mapw0), @"map.list");  // in the console
        bool hiddenWithLog = mapList.hidden;
        bool closedBoth = closeFrameOf(tw) && closeFrameOf(mapw0);
        openPanel(@"map");
        pump(0.5);
        bool mapBack = frameShowing(mapw0) != nil;
        const bool apart = openInNewWindow(mapw0);
        mapList = viewWithIdentifier(mapw0.contentView, @"map.list");
        CHECK(hiddenWithLog && closedBoth && mapBack && apart && mapw0.visible && !frameShowing(mapw0) && mapList && !mapList.hidden &&
                  NSHeight(mapList.frame) >= 110 && overlaps(mapw0.contentView) == 0,
              "The Map's frame closed: it opens in its place again (%d); on its own, its list shown at its size (%.0f high)", mapBack,
              NSHeight(mapList.frame));
        [mapw0 performClose:nil];
        {  // Open in New Window: the layout keeps the panel's place. Its window closed, the panel opens there again; a layout chosen
           // while the window is open takes the panel back, and the window goes.
            auto shape = [] { return adif::layout::shown(*adif::layout::read(iniValue("consoleLayout"))); };
            auto place = [&] { return NSStringFromRect([panelView(tw) convertRect:panelView(tw).bounds toView:nil]); };
            chooseLayout(kAllInOne);
            pump(0.3);
            const auto arranged = shape();
            const size_t frames = framesOf().size();
            NSString *was = place();
            const bool out = openInNewWindow(tw) && framesOf().size() == frames - 1 && shape() == arranged;
            [tw performClose:nil];
            pump(0.3);
            const bool gone = !tw.visible && !consoleOf(tw);
            openPanel(@"logtable");
            pump(0.4);
            [host.contentView layoutSubtreeIfNeeded];
            const bool back = consoleOf(tw) == host && !tw.visible && [place() isEqualToString:was];
            CHECK(out && gone && back && shape() == arranged,
                  "Open in New Window: the Log Table in its own window, the layout as it was (%d); closed (%d) and opened again, in its "
                  "place in the console (%d: %s, was %s)",
                  out, gone, back, place().UTF8String, was.UTF8String);
            NSMenuItem *listed = nil;  // Visible Panels' Log Table
            for (NSMenuItem *mi in layoutMenu.itemArray)
                if ([mi.representedObject isEqual:@"logtable"]) listed = mi;
            auto ticked = [&] {
                [layoutMenu.delegate menuNeedsUpdate:layoutMenu];
                return listed.state == NSControlStateValueOn;
            };
            const bool there = ticked() && openInNewWindow(tw) && !ticked();
            [layoutMenu performActionForItemAtIndex:[layoutMenu indexOfItem:listed]];
            pump(0.4);
            [host.contentView layoutSubtreeIfNeeded];
            CHECK(there && ticked() && consoleOf(tw) == host && !tw.visible && [place() isEqualToString:was] && shape() == arranged,
                  "Open in New Window: Visible Panels ticks the Log Table while the console shows it, not in its own window (%d); chosen "
                  "there, it is back in its place (%s, was %s)", there, place().UTF8String, was.UTF8String);
            const bool again = openInNewWindow(tw);
            chooseAsChanged(kLogFocus);
            pump(0.4);
            CHECK(again && consoleOf(tw) == host && !tw.visible && frameShowing(tw),
                  "Open in New Window, then a layout chosen: the Log Table's window put away, the panel in its frame of that layout");
        }
        chooseLayout(kAllInOne);
        pump(0.3);
        {  // The frame's actions menu: what a drag does, from the keyboard and VoiceOver
            auto actions = [&](NSWindow *w) -> NSMenu * {
                NSView *f = frameShowing(w);
                NSPopUpButton *more = f ? (NSPopUpButton *)viewWithIdentifier(f, @"frame.actions") : nil;
                if (more) [more.menu.delegate menuNeedsUpdate:more.menu];  // as when it opens
                return more.menu;
            };
            auto act = [&](NSMenu *m, NSString *ident, NSString *sub) {
                for (NSMenuItem *mi in m.itemArray) {
                    if (![mi.identifier isEqualToString:ident]) continue;
                    if (!sub) return mi.enabled ? ([m performActionForItemAtIndex:[m indexOfItem:mi]], pump(0.3), true) : false;
                    for (NSMenuItem *k in mi.submenu.itemArray)
                        if ([k.title isEqualToString:sub])
                            return [mi.submenu performActionForItemAtIndex:[mi.submenu indexOfItem:k]], pump(0.3), true;
                }
                return false;
            };
            auto detailsCall = [&]() -> NSString * {
                for (NSWindow *w in NSApp.windows)
                    if ([w.title isEqualToString:@"QSO Details"] && panelShown(w))
                        return ((NSTextField *)viewWithIdentifier(panelView(w), @"qsodetails.call")).stringValue ?: @"";
                return @"(closed)";
            };
            NSWindow *qdw = showPanel(@"qsodetails", @"QSO Details");  // on its own: the layout has it nowhere
            for (NSMenuItem *mi in layoutMenu.itemArray)  // into the console, as Visible Panels puts it
                if ([mi.representedObject isEqual:@"qsodetails"]) [layoutMenu performActionForItemAtIndex:[layoutMenu indexOfItem:mi]];
            pump(0.4);
            auto typeCall = [&](NSString *c) {
                qsoControl(qwL, @"CALL").stringValue = c;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwL, @"CALL")];
                pump(0.4);
            };
            typeCall(@"W9DET");
            NSString *shownFirst = detailsCall();
            bool closed = qdw && act(actions(qdw), @"frame.actions.close", nil) && !qdw.visible;
            typeCall(@"W9NEW");  // QSO Details closed: not worked out
            NSMenu *qsoActions = actions(qwL);
            bool splitOff = true;
            for (NSMenuItem *mi in qsoActions.itemArray)
                if ([mi.identifier isEqualToString:@"frame.actions.split"]) splitOff = !mi.enabled;
            bool added = act(qsoActions, @"frame.actions.addtab", @"QSO Details");
            NSView *both = frameShowing(qdw);
            NSArray *items = [both valueForKey:@"panels"];
            CHECK([shownFirst isEqualToString:@"W9DET"] && closed && splitOff && added && items.count == 2 &&
                      [detailsCall() isEqualToString:@"W9NEW"],
                  "Frame actions: Close closes QSO Details; Add Tab opens it as a tab in New QSO's frame, worked out for the call as it "
                  "opens (%s, then %s); Move to Its Own Frame off with one tab",
                  shownFirst.UTF8String, detailsCall().UTF8String);
            size_t tabbed = framesOf().size();
            bool split = act(actions(qdw), @"frame.actions.split", nil);
            CHECK(split && framesOf().size() == tabbed + 1 && frameShowing(qdw) && frameShowing(qwL) && frameShowing(qdw) != frameShowing(qwL) &&
                      [[frameShowing(qwL) valueForKey:@"panels"] count] == 1,
                  "Frame actions: Move QSO Details to Its Own Frame gives it a frame again (%zu to %zu frames)", tabbed, framesOf().size());
            bool logTab = act(actions(qwL), @"frame.actions.addtab", @"Log Table");
            CHECK(logTab && frameShowing(tw) && !frameShowing(qwL) && [[frameShowing(tw) valueForKey:@"panels"] count] == 2,
                  "Frame actions: Add Tab moves the Log Table from its frame into New QSO's, in front of it");
            typeCall(@"");
            chooseLayout(kAllInOne);
            pump(0.3);
        }
        {  // Regions: a frame's region split in two (Split Down), its frames side by side, a frame to the console's edge,
           // one dropped near another's edge; a panel chosen into a frame too small for it gets the room it needs; and
           // the layout keeps all of it (a closed panel's place too) until Restore Default Layout.
            auto menuOf = [&](NSWindow *w) -> NSMenu * {
                NSView *f = frameShowing(w);
                NSPopUpButton *more = f ? (NSPopUpButton *)viewWithIdentifier(f, @"frame.actions") : nil;
                if (more) [more.menu.delegate menuNeedsUpdate:more.menu];
                return more.menu;
            };
            auto item = [&](NSMenu *m, NSString *ident) -> NSMenuItem * {
                for (NSMenuItem *mi in m.itemArray)
                    if ([mi.identifier isEqualToString:ident]) return mi;
                return nil;
            };
            auto choose = [&](NSMenuItem *mi, NSString *sub) {
                NSMenu *m = sub ? mi.submenu : mi.menu;
                NSInteger at = sub ? [m indexOfItemWithTitle:sub] : [m indexOfItem:mi];
                if (!mi || at < 0 || !(sub ? [m itemAtIndex:at] : mi).enabled) return false;
                [m performActionForItemAtIndex:at];
                pump(0.4);
                [host.contentView layoutSubtreeIfNeeded];
                return true;
            };
            auto rectOf = [&](NSWindow *w) {
                NSView *f = frameShowing(w);
                return f ? [f convertRect:f.bounds toView:nil] : NSZeroRect;
            };
            NSWindow *qdw = nil;
            for (NSWindow *w in NSApp.windows)
                if ([w.title isEqualToString:@"QSO Details"]) qdw = w;
            chooseLayout(kAllInOne);
            pump(0.3);
            size_t frames = framesOf().size();
            NSMenu *qsoMenu = menuOf(qwL);
            bool aloneInRow = !item(qsoMenu, @"frame.actions.oneabove").state && item(qsoMenu, @"frame.actions.sidebyside").state;
            bool splitDown = choose(item(qsoMenu, @"frame.actions.splitdown"), @"QSO Details");
            if (!qdw)
                for (NSWindow *w in NSApp.windows)
                    if ([w.title isEqualToString:@"QSO Details"]) qdw = w;
            NSRect q = rectOf(qwL), d = rectOf(qdw);
            CHECK(aloneInRow && splitDown && framesOf().size() == frames + 1 && std::fabs(NSMinX(q) - NSMinX(d)) < 2 && NSMaxY(d) <= NSMinY(q) + 2 &&
                      std::fabs(NSWidth(q) - NSWidth(d)) < 2,
                  "Split Down: New QSO's region in two, QSO Details below it (%s under %s)", NSStringFromRect(d).UTF8String,
                  NSStringFromRect(q).UTF8String);
            NSMenu *detailsMenu = menuOf(qdw);
            bool above = item(detailsMenu, @"frame.actions.oneabove").state == NSControlStateValueOn;
            bool turned = choose(item(detailsMenu, @"frame.actions.sidebyside"), nil);
            q = rectOf(qwL), d = rectOf(qdw);
            CHECK(above && turned && std::fabs(NSMinY(q) - NSMinY(d)) < 2 && NSMinX(d) >= NSMaxX(q) - 2,
                  "Side by Side: New QSO and QSO Details beside each other (%s, %s)", NSStringFromRect(q).UTF8String, NSStringFromRect(d).UTF8String);
            NSRect all = [framesOf().front().superview convertRect:framesOf().front().superview.bounds toView:nil];
            for (NSView *f : framesOf()) all = NSUnionRect(all, [f convertRect:f.bounds toView:nil]);
            bool moved = choose(item(menuOf(qdw), @"frame.actions.move"), @"To the Left Edge");
            d = rectOf(qdw);
            CHECK(moved && std::fabs(NSMinX(d) - NSMinX(all)) < 2 && NSHeight(d) >= NSHeight(all) - 2,
                  "Move Frame to the left edge: QSO Details the whole height on the left (%s in %s)", NSStringFromRect(d).UTF8String,
                  NSStringFromRect(all).UTF8String);
            // QSO Details' frame dropped near the bottom edge of the log's: below the log, the log's region in two.
            NSView *df = frameShowing(qdw), *lfr = frameShowing(tw);
            FakeDrag *edge = [[FakeDrag alloc] init];
            edge.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
            [edge.draggingPasteboard clearContents];
            [edge.draggingPasteboard setString:[[df valueForKey:@"index"] stringValue] forType:@"org.nextpad.adiflint.frame"];
            NSRect lr = [lfr convertRect:lfr.bounds toView:nil];
            edge.draggingLocation = NSMakePoint(NSMidX(lr), NSMinY(lr) + 6);
            bool edgeMarked =
                [(id<NSDraggingDestination>)lfr draggingUpdated:(id<NSDraggingInfo>)(id)edge] == NSDragOperationMove && !lfr.layer.borderWidth;
            bool edgeDropped = [(id<NSDraggingDestination>)lfr performDragOperation:(id<NSDraggingInfo>)(id)edge];
            pump(0.4);
            [host.contentView layoutSubtreeIfNeeded];
            NSRect l = rectOf(tw);
            d = rectOf(qdw);
            CHECK(edgeMarked && edgeDropped && NSMaxY(d) <= NSMinY(l) + 2 && std::fabs(NSMinX(d) - NSMinX(l)) < 2,
                  "A frame dropped near the log's bottom edge: below the log (%s under %s)", NSStringFromRect(d).UTF8String,
                  NSStringFromRect(l).UTF8String);
            // The Map chosen in QSO Details' frame (the header's menu): they swap, and the Map's frame gets what the Map needs.
            NSPopUpButton *contents = nil;
            std::function<void(NSView *)> seekChoice = [&](NSView *v) {
                if ([v isKindOfClass:NSPopUpButton.class] && [v.accessibilityLabel isEqualToString:@"Frame contents"]) contents = (NSPopUpButton *)v;
                for (NSView *k in v.subviews) seekChoice(k);
            };
            seekChoice(frameShowing(qdw));
            [contents selectItemWithTitle:@"Interactive Map"];
            [contents sendAction:contents.action to:contents.target];
            pump(0.4);
            [host.contentView layoutSubtreeIfNeeded];
            NSRect m = rectOf(mapw0);
            CHECK(contents && NSWidth(m) >= 720 - 1 && NSHeight(m) >= 460 + 24 - 1 && frameShowing(qdw),
                  "The Map chosen in a small frame: it swaps in, its frame at least the Map's least size (%s)", NSStringFromRect(m).UTF8String);
            // The layout keeps it all: another chosen, then this one again; a closed panel's place too.
            closeFrameOf(tw);
            NSMenu *options = layouts.firstObject.menu;
            chooseAsChanged(kLogFocus);
            pump(0.3);
            chooseAsChanged(kAllInOne);
            pump(0.3);
            bool kept = frameShowing(qdw) != nil && !frameShowing(tw);
            [options.delegate menuNeedsUpdate:options];
            bool resettable = item(options, @"org.nextpad.adiflint.layouts.reset").enabled;
            bool logButton = clickToolbarItem(host, @"console.toolbar.logtable");  // the console's toolbar's Log Table button
            pump(0.4);
            bool placed = frameShowing(tw) != nil && panelShown(tw);
            bool reset = resetLayout(options);
            pump(0.4);
            [options.delegate menuNeedsUpdate:options];
            CHECK(kept && resettable && logButton && placed && reset && !frameShowing(qdw) && frameShowing(tw) && frameShowing(mapw0) &&
                      framesOf().size() == frames && !item(options, @"org.nextpad.adiflint.layouts.reset").enabled,
                  "Another layout and back: the changes kept, the Log Table opening in its place (%d %d); Restore Default Layout: as the layout comes",
                  kept, placed);
            chooseLayout(kAllInOne);
            pump(0.3);
        }
        {  // Night Mode in the console: themed once, by the console; a panel that leaves it themed on its own again
            auto filtersAbove = [&](NSView *v) {
                int n = 0;
                for (NSView *p = v; p; p = p.superview) n += p.contentFilters.count > 0;
                return n;
            };
            chooseLayout(kAllInOne);
            pump(0.3);
            NSView *call = qsoControl(qwL, @"CALL"), *workflow = viewWithIdentifier(panelView(mapw0), @"map.workflow");  // in the console
            run("Night Mode");
            pump(0.2);
            int qsoOn = filtersAbove(call), mapOn = filtersAbove(workflow);
            bool dark = [host.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
            openInNewWindow(mapw0);
            int alone = filtersAbove(workflow);
            bool own = workflow.window == mapw0 && mapw0.visible;
            run("Night Mode");
            pump(0.2);
            CHECK(dark && qsoOn == 1 && mapOn == 1 && own && alone == 1 && filtersAbove(call) == 0 && filtersAbove(workflow) == 0,
                  "Night Mode in the console: New QSO and the Map tinted once, by the console (%d, %d); the Map on its own tinted by its "
                  "window (%d); off, none (%d, %d)",
                  qsoOn, mapOn, alone, filtersAbove(call), filtersAbove(workflow));
            [mapw0 performClose:nil];
            pump(0.2);
        }
        {  // Map Appearance, an earlier version's panel (its settings are Settings' Map Display page), is no panel: the Map's frame offers
           // it in none of its menus (Add Tab, Split Right, Split Down, its contents), nor do Layout Options' own items. The Map's
           // console frame's Interactive Map Settings... shows Settings, open behind the console, in front of it at Map Display;
           // Settings put back after.
            chooseLayout(kAllInOne);
            pump(0.3);
            NSView *mapFrame = frameShowing(mapw0);
            NSPopUpButton *more = mapFrame ? (NSPopUpButton *)viewWithIdentifier(mapFrame, @"frame.actions") : nil;
            NSPopUpButton *contents = nil;
            NSMutableArray *popups = [NSMutableArray array];
            if (mapFrame) collect(mapFrame, NSPopUpButton.class, popups);
            for (NSPopUpButton *p in popups)
                if ([p.accessibilityLabel isEqualToString:@"Frame contents"]) contents = p;
            [more.menu.delegate menuNeedsUpdate:more.menu];
            NSMenu *options = layouts.firstObject.menu;
            [options.delegate menuNeedsUpdate:options];
            std::string offered;
            int lists = 0;
            auto offers = [&](NSMenu *m, const char *where) {
                ++lists;
                for (NSMenuItem *mi in m.itemArray)
                    if ([mi.title containsString:@"Map Appearance"] || [mi.title containsString:@"Map Display"])
                        offered += std::string(" ") + where;
            };
            for (NSMenuItem *mi in more.menu.itemArray)
                if ([@[ @"frame.actions.addtab", @"frame.actions.splitright", @"frame.actions.splitdown" ]
                        containsObject:mi.identifier ?: @""])
                    offers(mi.submenu, mi.identifier.UTF8String);
            if (contents) offers(contents.menu, "contents");
            if (options) offers(options, "Layout Options");
            CHECK(lists == 5 && offered.empty(), "the Map's frame and Layout Options offer no Map Appearance (%d menus;%s)", lists,
                  offered.c_str());
            NSString *pageWas = settingsPageShown();
            watchFront();
            [settingsWindow() makeKeyAndOrderFront:nil];
            [host makeKeyAndOrderFront:nil];
            auto above = [&]() {  // as the window server orders them now (the check's own is what was asked)
                NSArray *order = NSApp.orderedWindows;
                NSUInteger s = [order indexOfObject:settingsWindow()], c = [order indexOfObject:host];
                return s != NSNotFound && c != NSNotFound && s < c;
            };
            bool behind = settingsWindow().visible && gAskedFront == host;
            NSMenuItem *docked = nil;  // the frame's ⋯: Interactive Map Settings... (the frame's row has no Map Display...)
            [more.menu.delegate menuNeedsUpdate:more.menu];
            for (NSMenuItem *mi in more.menu.itemArray)
                if ([mi.identifier isEqualToString:@"frame.actions.settings"]) docked = mi;
            if (docked) [more.menu performActionForItemAtIndex:[more.menu indexOfItem:docked]];
            pump(0.2);
            NSView *displayPage = viewWithIdentifier(settingsWindow().contentView, @"settings.page.map-display");
            CHECK(behind && docked && gAskedFront == settingsWindow() && displayPage && !displayPage.hidden &&
                      [settingsPageShown() isEqualToString:@"map-display"],
                  "the docked Map's frame's Interactive Map Settings...: Settings, open behind the console (%d), asked in front of it at Map "
                  "Display (%s, %s; in front now: %d)",
                  behind, gAskedFront.title.UTF8String ?: "none", settingsPageShown().UTF8String, above());
            showSettingsPage(pageWas);
            doneWithSettings();
            chooseLayout(kAllInOne);
            pump(0.3);
        }
        {  // Save Layout As...: the console as it is, the Map's panes too, as a layout of your own; chosen again; deleted
            NSMenu *options = layouts.firstObject.menu;
            auto item = [&](NSString *ident) -> NSMenuItem * {
                [options.delegate menuNeedsUpdate:options];  // as when it opens
                for (NSMenuItem *mi in options.itemArray)
                    if ([mi.identifier isEqualToString:ident]) return mi;
                return nil;
            };
            auto ini = [&]() {
                return @(::ini().c_str());
            };
            chooseLayout(kAllInOne);
            pump(0.3);
            NSButton *sideToggle = (NSButton *)viewWithIdentifier(panelView(mapw0), @"map.sidebar.toggle");  // in the console
            NSView *sidebar = viewWithIdentifier(panelView(mapw0), @"map.sidebar");
            if (sideToggle.state == NSControlStateValueOn) [sideToggle performClick:nil];
            pump(0.2);
            bool sideHidden = sidebar.hidden;
            NSMenuItem *saveAs = item(@"org.nextpad.adiflint.layouts.save");
            bool canSave = saveAs.enabled;
            if (saveAs) [options performActionForItemAtIndex:[options indexOfItem:saveAs]];
            pump(0.3);
            NSWindow *sheet = host.attachedSheet;
            NSTextField *name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
            NSButton *ok = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") : nil;
            name.stringValue = @"  Test Evening  ";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:name];
            NSString *okTitle = ok.title;
            [ok performClick:nil];
            pump(0.3);
            NSMenuItem *mine = item(@"org.nextpad.adiflint.layouts.mine.Test Evening");
            NSString *saved = ini();
            CHECK(sideHidden && canSave && sheet && name && [okTitle isEqualToString:@"Save"] && !host.attachedSheet && mine &&
                      mine.state == NSControlStateValueOn &&
                      [saved containsString:@"consoleLayouts={\"v\":1,\"layouts\":[{\"name\":\"Test Evening\""] &&
                      [saved containsString:@"\"selected\":true,\"sidebar\":false}}}}]}"] && removeLayout.enabled,
                  "Save Layout As...: a sheet for its name; the console and the Map's hidden sidebar kept as \"Test Evening\", listed and ticked");
            {  // the toolbar's layout menu, the same menu: your layout listed as it opens, and its name the menu's title
                [layoutItem.menu.delegate menuNeedsUpdate:layoutItem.menu];
                bool listed = false;
                for (NSMenuItem *mi in layoutItem.menu.itemArray)
                    listed = listed || [mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.mine.Test Evening"];
                CHECK(listed && [layoutItem.title isEqualToString:@"Test Evening"],
                      "the console's toolbar follows a layout of yours: listed in its layout menu, which names it (%s)", layoutItem.title.UTF8String);
            }
            chooseLayout(kLogFocus);
            pump(0.3);
            [sideToggle performClick:nil];  // the sidebar shown again outside your layout
            pump(0.2);
            mine = item(@"org.nextpad.adiflint.layouts.mine.Test Evening");
            bool unticked = mine.state == NSControlStateValueOff && !sidebar.hidden;
            bool deleteDisabled = !removeLayout.enabled;
            if (mine) [options performActionForItemAtIndex:[options indexOfItem:mine]];
            pump(0.5);
            CHECK(unticked && deleteDisabled && panelShown(mapw0) && frameShowing(mapw0) && frameShowing(tw) && frameShowing(qwL) && sidebar.hidden &&
                      item(@"org.nextpad.adiflint.layouts.mine.Test Evening").state == NSControlStateValueOn,
                  "Your layout chosen: the Map, the log and New QSO back in their frames, the Map's sidebar hidden as it was saved");
            if (saveAs) [options performActionForItemAtIndex:[options indexOfItem:saveAs]];
            pump(0.3);
            sheet = host.attachedSheet;
            name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
            ok = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") : nil;
            NSString *offered = name.stringValue, *again = ok.title;
            [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.cancel") performClick:nil];
            pump(0.2);
            CHECK([offered isEqualToString:@"Test Evening"] && [again isEqualToString:@"Replace"] && !host.attachedSheet,
                  "Save Layout As... again: your layout's name offered, Replace; Cancel keeps it as it was (%s, %s)", offered.UTF8String,
                  again.UTF8String);
            [sideToggle performClick:nil];
            pump(0.2);
            NSMenuItem *remove = item(@"org.nextpad.adiflint.layouts.delete");
            NSMenuItem *gone = remove.submenu.itemArray.firstObject;
            if (gone) [remove.submenu performActionForItemAtIndex:0];
            pump(0.2);
            CHECK(remove.enabled && [remove.title isEqualToString:@"Delete Saved Layout…"] &&
                      [gone.title isEqualToString:@"Test Evening"] && !item(@"org.nextpad.adiflint.layouts.mine.Test Evening") &&
                      !item(@"org.nextpad.adiflint.layouts.delete").enabled && ![ini() containsString:@"Test Evening"] && !sidebar.hidden,
                  "Delete Saved Layout: your layout gone from the menu and settings; the console stays as it is");
            CHECK([layoutItem.title isEqualToString:@"Layout Options"],
                  "the console's toolbar, your layout in force deleted: its layout menu names none, titled Layout Options (%s)",
                  layoutItem.title.UTF8String);
            chooseLayout(kAllInOne);
            pump(0.3);
        }
    }
    auto near = [](NSRect a, NSRect b) {
        return std::fabs(NSMinX(a) - NSMinX(b)) < 1 && std::fabs(NSMinY(a) - NSMinY(b)) < 1 && std::fabs(NSWidth(a) - NSWidth(b)) < 1 &&
               std::fabs(NSHeight(a) - NSHeight(b)) < 1;
    };
    {  // Each layout with New QSO's frame closed: the window keeps its size and can still be sized to its screen (its visible part).
        // Map Focus left the Map alone in it, which held the window at the width the Map's frame had shown beside New QSO.
        NSMutableArray<NSString *> *held = [NSMutableArray array];
        for (NSInteger i = 0; i < count; ++i) {
            chooseLayout(i);
            pump(0.3);
            const NSRect screen = host.screen.visibleFrame;
            [host setFrame:screen display:YES];
            pump(0.2);
            NSView *f = panelView(qsoWindow());
            while (f && ![NSStringFromClass(f.class) isEqualToString:@"ADIFConsoleFrame"]) f = f.superview;
            NSButton *close = nil;
            std::function<void(NSView *)> seek = [&](NSView *v) {
                if ([v isKindOfClass:NSButton.class] && [v.toolTip isEqualToString:@"Close this frame"]) close = (NSButton *)v;
                for (NSView *k in v.subviews) seek(k);
            };
            if (f) seek(f);
            [close performClick:nil];
            pump(0.4);
            const NSRect kept = host.frame;
            [host setFrame:NSInsetRect(screen, 200, 150) display:YES];
            pump(0.3);
            [host setFrame:screen display:YES];
            pump(0.4);
            NSView *row = viewWithIdentifier(host.contentView, @"map.frame.bar");  // the Map's row out to what its frame shows
            const CGFloat rowShort = row && !row.hidden ? NSMaxX([row.superview convertRect:row.superview.visibleRect toView:nil]) -
                                                              NSMaxX([row convertRect:row.bounds toView:nil])
                                                        : 0;
            if (!close || !near(kept, screen) || !near(host.frame, screen) || std::fabs(rowShort) >= 2)
                [held addObject:[NSString stringWithFormat:@"%@ (closed %d): %@, then %@, the Map's row %.0f short",
                                                           layouts[(NSUInteger)i].title, close != nil, NSStringFromRect(kept),
                                                           NSStringFromRect(host.frame), rowShort]];
            chooseLayout(i);  // as it comes again, New QSO back, for the checks after
            pump(0.3);
        }
        CHECK(!held.count, "Each layout, New QSO's frame closed: the window keeps its size and sizes to its screen (%s)",
              [held componentsJoinedByString:@"; "].UTF8String);
    }
    chooseLayout(kAllInOne);
    pump(0.3);
    // A size set while it is open stays (a layout chosen keeps it), and is the one kept for the window; it is left at that size.
    NSRect smaller = NSInsetRect(host.screen.visibleFrame, 120, 90);
    smaller.size.height = std::max(NSHeight(smaller), host.minSize.height);  // no less than the layout needs
    [host setFrame:smaller display:YES];
    pump(0.2);
    chooseLayout(kAllInOne);
    pump(0.3);
    const bool sizeKept = near(host.frame, smaller);
    NSString *keptFrame = [NSUserDefaults.standardUserDefaults stringForKey:@"NSWindow Frame ADIFLoggingLayout"];
    [host performClose:nil];
    pump(0.2);
    CHECK(!host.visible && !qwL.visible && !panelShown(mapw0) && !tw.visible,
          "Operating view closes with its frames");
    {  // After all the frames above, each panel's own view keeps none of the least sizes its frames gave it: those constraints are on
        // the panel's view itself, so a frame must take them off as the panel leaves it.
        auto leftover = [](NSWindow *w, CGFloat width) {
            int n = 0;
            NSView *c = w.contentView;
            if (!c) return -1;  // no view of its own back in its window: nothing to look at
            for (NSLayoutConstraint *k in c.constraints)
                if (k.firstItem == c && !k.secondItem && k.relation == NSLayoutRelationGreaterThanOrEqual &&
                    k.firstAttribute == NSLayoutAttributeWidth && k.constant == width)
                    ++n;
            return n;
        };
        int mapLeft = leftover(mapw0, 720), logLeft = leftover(tw, 380);  // the panel table's least sizes (PanelTable.mm)
        CHECK(mapLeft == 0 && logLeft == 0, "Undocked, the Map and the Log Table keep none of the console's least sizes (%d, %d left)",
              mapLeft, logLeft);
    }
    // The Map again, on its own (the tests after use it): as a user would, from the menu.
    openPanel(@"map");
    pump(0.3);
    CHECK(mapw.visible && mapw.contentView.window == mapw && mapControl(@"map.workflow").window == mapw,
          "the Map shown after the console closed: in its own window again");
    {  // Start Contest: the console in the Log Focus layout (the log over QSO Details, New QSO beside them), then the Contest window
        run("Start Contest...");
        pump(0.5);
        NSWindow *contestW = nil;
        for (NSWindow *w in NSApp.windows)
            if (w.visible && viewWithIdentifier(w.contentView, @"contest.preset")) contestW = w;
        NSWindow *qwC = qsoWindow();
        CHECK(host.visible && layoutTitled(@"Log Focus").state == NSControlStateValueOn && consoleOf(tw) == host &&
                  consoleOf(qwC) == host && panelShown(windowTitled(@"QSO Details")) && consoleOf(mapw) != host && contestW,
              "Start Contest: the console in the Log Focus layout (the log, QSO Details, New QSO; no Map), and the Contest window");
        // Opened again, it fills its screen (the visible part, beside the menu bar and the Dock), not the size it was left at.
        CHECK(sizeKept && keptFrame && host.screen && near(host.frame, host.screen.visibleFrame),
              "the Operating view fills its screen as it opens again: a size set while open kept until then (%d; kept as %s), then "
              "%s for the screen's visible %s",
              sizeKept, keptFrame.UTF8String ?: "nothing", NSStringFromRect(host.frame).UTF8String,
              NSStringFromRect(host.screen.visibleFrame).UTF8String);
        [contestW performClose:nil];
        [host performClose:nil];
        pump(0.3);
        openPanel(@"map");
        pump(0.3);
    }
}

#pragma mark - Layouts of another version

// A newer build's layouts, of version 99, as it saved them: the console's arrangement and the layout it came from, the adjusted
// layouts, and a style's own; beside them a layout of yours of version 1, and Social's own as an earlier version's Save kept it.
static const std::string kNewerLayout = R"({"v":99,"stencil":"rails","console":{"stack":["clocks"]}})";
static const std::string kNewerPreset = "rails:activation";
static const std::string kNewerAdjusted = R"({"v":99,"adjusted":{"rails:activation":{"v":99,"console":{"stack":["map"]}}}})";
static const std::string kNewerStyle = R"({"v":99,"console":{"stack":["map","newqso"]}})";
static const std::string kSocialOwn =
    R"({"v":1,"console":{"row":[{"stack":["qsodetails"],"share":0.5},{"stack":["newqso"],"share":0.5}]}})";
static const std::string kYours =
    R"({"v":1,"layouts":[{"name":"Evening","layout":{"v":1,"console":{"row":[{"stack":["newqso"],"share":0.4},{"stack":["logtable"],"share":0.6}]}}}]})";

void seedIni() {
    std::string ini = "consoleLayout=" + kNewerLayout + "\nconsoleLayoutPreset=" + kNewerPreset + "\nconsoleLayoutsAdjusted=" + kNewerAdjusted +
                      "\nconsoleStyleLayoutContest=" + kNewerStyle + "\nconsoleStyleLayoutSocial=" + kSocialOwn +
                      "\nconsoleLayouts=" + kYours + "\n";
    [@(ini.c_str()) writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// Nothing of the newer layouts restored, and each kept as it is through a run that saves layouts every way the console does (its
// arrangement as it changes, your layouts, the adjusted ones), while yours of version 1 is restored and saved again beside them, with
// Social's own made one of them.
void versions() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/sample.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("Start Logging");
    NSWindow *console = nil;
    waitUntil([&] { return (console = windowIdentified(@"console.window")) && console.visible && panelShown(qsoWindow()); });
    NSWindow *qw = qsoWindow(), *log = windowTitled(@"Log Table"), *map = windowIdentified(@"map.window");
    NSWindow *clocksWindow = windowIdentified(@"clocks.window");
    CHECK(console.visible && consoleOf(qw) == console && !panelShown(log) && consoleOf(map) == console && !panelShown(clocksWindow),
          "Layouts of another version: Start Logging's own layout (Map Focus: the Map and New QSO), nothing of the newer build's "
          "arrangement (Clocks alone) or its adjusted layouts");

    NSMenu *options = nil;  // Layout Options
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if (mi.action == NSSelectorFromString(@"presetChosen:")) options = m;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    auto item = [&](NSString *ident) -> NSMenuItem * {
        [options.delegate menuNeedsUpdate:options];  // as when it opens
        for (NSMenuItem *mi in options.itemArray)
            if ([mi.identifier isEqualToString:ident]) return mi;
        return nil;
    };
    auto choose = [&](NSMenuItem *mi) {
        if (mi) [options performActionForItemAtIndex:[options indexOfItem:mi]];
        pump(0.5);
    };
    NSMenuItem *evening = item(@"org.nextpad.adiflint.layouts.mine.Evening");
    choose(evening);
    log = windowTitled(@"Log Table");
    CHECK(evening && consoleOf(qw) == console && panelShown(qw) && consoleOf(log) == console && panelShown(log) && !panelShown(map),
          "Layouts of another version: your layout of version 1 beside them restored, listed and chosen (New QSO and the Log Table)");

    // A style's own layout, as an earlier version's Save kept it: one of yours, named for the style; a newer build's isn't.
    NSMenuItem *social = item(@"org.nextpad.adiflint.layouts.mine.Social (yours)");
    choose(social);
    NSWindow *details = windowTitled(@"QSO Details");
    CHECK(social && consoleOf(details) == console && panelShown(details) && consoleOf(qw) == console && !panelShown(log) &&
              iniValue("consoleLayoutPreset") == kNewerPreset && iniValue("consoleStyleLayoutsMoved") == "1" &&
              !item(@"org.nextpad.adiflint.layouts.mine.Contest (yours)"),
          "a style's own layout, kept by an earlier version's Save: listed with yours as Social (yours) and chosen (QSO Details and New "
          "QSO); Contest's, a newer build's, not");

    // Saved every way: your layouts (Save Layout As), the console's arrangement and its adjusted layouts as it changes (Start Logging
    // again, Evening again).
    choose(item(@"org.nextpad.adiflint.layouts.save"));
    NSWindow *sheet = console.attachedSheet;
    NSTextField *name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
    name.stringValue = @"Morning";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:name];
    [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") performClick:nil];
    pump(0.3);
    run("Start Logging");
    pump(0.5);
    choose(item(@"org.nextpad.adiflint.layouts.mine.Evening"));
    [console performClose:nil];
    pump(0.3);
    std::string text = ini(), yours = iniValue("consoleLayouts");
    auto line = [&](const std::string &key, const std::string &value) { return text.find("\n" + key + "=" + value + "\n") != std::string::npos; };
    CHECK(sheet && name && !console.visible && line("consoleLayout", kNewerLayout) && line("consoleLayoutPreset", kNewerPreset) &&
              line("consoleLayoutsAdjusted", kNewerAdjusted) && line("consoleStyleLayoutContest", kNewerStyle) &&
              line("consoleStyleLayoutSocial", kSocialOwn),
          "Layouts of another version: each kept in the ini as the newer build wrote it, through a run that saved layouts every way");
    CHECK(yours.rfind(R"({"v":1,"layouts":[{"name":"Evening","layout":{"v":1,)", 0) == 0 &&
              yours.find(R"x({"name":"Social (yours)","layout":{"v":1,)x") != std::string::npos &&
              yours.find(R"({"name":"Morning","layout":{"v":1,)") != std::string::npos,
          "Layouts of another version: yours saved beside them, of version 1, Evening, Social (yours) and Morning (%s)", yours.c_str());
}

}  // namespace operatingconsole
