// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's toolbar checks, and the toggles that were once a style's: Offline Mode and Night Mode moving no panel or
// window, wherever the Map is; the console's Log Table button; Spots a normal window. Then the Map's toolbar: its items, More's
// actions as the commands, how they go as it narrows, Find on Map in a popover, Export's sheet, arranged by the person (Customize
// Toolbar), the frame's row following it and Map Display's Reset putting both back.
//
// Shares:   wfBar, the Map's workflows (Operating Aids step through On the Air with it).
// Needs:    for the panels left alone, the console and New QSO as Operating Aids' checks leave them (OperatingAids.aids).
// See:      docs/reference/views-and-layouts.md, "The views".

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

NSSegmentedControl *wfBar;

#pragma mark - The panels left alone

void togglesLeavePanels() {
    auto chooseConsoleLayout = [&](NSString *name) {
        std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.title isEqualToString:name]) return mi;
                if (mi.submenu)
                    if (NSMenuItem *f = seek(mi.submenu)) return f;
            }
            return nil;
        };
        if (NSMenuItem *mi = seek(NSApp.mainMenu)) {
            [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
            [mi.menu.delegate menuNeedsUpdate:mi.menu];  // as the layout comes (it keeps your changes)
            for (NSMenuItem *r in mi.menu.itemArray)
                if ([r.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"] && r.enabled)
                    [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:r]];
        }
        pump(0.5);
    };
    // Where every window is and what each panel is in, with the console's arrangement as the ini keeps it.
    auto windows = [&] {
        std::string said;
        for (NSWindow *w in NSApp.windows)
            if (w.visible && w.identifier.length)
                said += std::string(w.identifier.UTF8String) + " " + NSStringFromRect(w.frame).UTF8String +
                        (consoleOf(w) ? " (in the console)" : "") + "; ";
        for (NSString *title : @[ @"Log Table", @"Spots", @"QSO Details", @"Static Map" ])
            if (NSWindow *w = windowTitled(title); w && panelShown(w))
                said += std::string(title.UTF8String) + (consoleOf(w) ? " in the console; " : "; ");
        return said + iniValue("consoleLayoutPreset") + " " + iniValue("consoleLayout") + " " + iniValue("consoleLayoutsAdjusted");
    };
    // Each toggle that was once a style's (Portable's), on and off again: Offline Mode and Night Mode, as the Activation view's
    // switches and the menu bar turn them; the first after which a window or panel differs is named.
    auto everyChange = [&] {
        const std::string was = windows();
        std::string moved;
        auto look = [&](const char *after) {
            pump(0.2);
            if (std::string now = windows(); moved.empty() && now != was) moved = std::string(after) + ": " + now + " (was " + was + ")";
        };
        for (const char *toggle : {"Offline Mode", "Night Mode"})
            for (int k = 0; k < 2; ++k) {
                run(toggle);
                look(toggle);
            }
        return moved;
    };
    if (NSWindow *open = windowIdentified(@"console.window"); open.visible) [open performClose:nil];
    pump(0.3);
    openPanel(@"map");
    pump(0.3);
    bool own = mapw.visible && !consoleOf(mapw);
    std::string moved = everyChange();
    CHECK(own && moved.empty() && !windowIdentified(@"console.window").visible,
          "Offline and Night Mode, the Map in its own window: every window and panel where it was, the console closed (%s)",
          moved.empty() ? "so" : moved.c_str());

    run("Start Logging");  // the Map in the console
    pump(0.5);
    chooseConsoleLayout(@"All-in-One");  // the Log Table beside it
    NSWindow *console = windowIdentified(@"console.window"), *logW = windowTitled(@"Log Table");
    bool docked = console.visible && consoleOf(mapw) == console && consoleOf(logW) == console;
    moved = everyChange();
    CHECK(docked && moved.empty() && console.visible,
          "Offline and Night Mode, the Map in the console: every panel in its frame, and the console's layout, as they were (%s)",
          moved.empty() ? "so" : moved.c_str());
    {  // The console's Log Table button (the panels' buttons are the console's toolbar's, not the Map's) closes its frame, and
       // opens it again in its place there, not as a window of its own
        NSToolbarItemGroup *group = nil;
        NSInteger at = -1;
        bool button = toolbarItem(console, @"console.toolbar.logtable", &group, &at) && group;
        auto on = [&]() { return button && [group isSelectedAtIndex:at]; };
        auto where = [&]() {
            NSView *v = panelView(logW);
            return NSStringFromRect([v convertRect:v.bounds toView:nil]);
        };
        NSString *was = where();
        clickToolbarItem(console, @"console.toolbar.logtable");
        pump(0.4);
        bool closed = consoleOf(logW) != console && !panelShown(logW) && !on();
        clickToolbarItem(console, @"console.toolbar.logtable");
        pump(0.4);
        NSString *now = where();
        CHECK(button && closed && consoleOf(logW) == console && on() && [now isEqualToString:was],
              "the Log Table button closes its frame (%d) and opens it in its place in the console again (%s, was %s)", closed,
              now.UTF8String, was.UTF8String);
    }
    chooseConsoleLayout(@"Spots Focus");
    NSWindow *spotsW = windowTitled(@"Spots"), *bulkLike = nil;
    for (NSWindow *w in NSApp.windows)
        if ([w isKindOfClass:NSPanel.class] && [w respondsToSelector:NSSelectorFromString(@"panelId")] && ![w valueForKey:@"panelId"])
            bulkLike = w;
    CHECK(spotsW && ![spotsW isKindOfClass:NSPanel.class] && (spotsW.styleMask & NSWindowStyleMaskMiniaturizable) &&
              (!bulkLike || ((NSPanel *)bulkLike).floatingPanel),
          "Spots: a normal window (its filters are typed in); the task windows stay floating panels");

    bool beside = openInNewWindow(mapw) && console.visible && mapw.visible && !consoleOf(mapw);
    moved = everyChange();
    CHECK(beside && moved.empty() && console.visible && mapw.visible && !consoleOf(mapw),
          "Offline and Night Mode, the Map in its own window beside the console: every window and panel where it was (%s)",
          moved.empty() ? "so" : moved.c_str());

    [console performClose:nil];
    pump(0.3);
    openPanel(@"map");
    pump(0.3);
    CHECK(mapw.visible && !consoleOf(mapw), "the console closed, the Map on its own again");
    wfBar = (NSSegmentedControl *)mapControl(@"map.workflow");  // On the Air, as the tests left it
    wfBar.selectedSegment = 1;
    [wfBar sendAction:wfBar.action to:wfBar.target];
    pump(0.2);
}

#pragma mark - The toolbar

// The identifiers of a toolbar's items in its order, AppKit's spaces left out.
static NSMutableArray<NSString *> *toolbarIds(NSArray *ids) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id i in ids) {
        NSString *ident = [i isKindOfClass:NSToolbarItem.class] ? ((NSToolbarItem *)i).itemIdentifier : i;
        if (![ident hasPrefix:@"NSToolbar"]) [out addObject:ident];
    }
    return out;
}

// The arrangement AppKit keeps of the Map's toolbar, in the host's defaults (here host_harness's): its items, nil when none is kept.
static NSArray<NSString *> *keptIds() {
    NSArray *ids =
        [NSUserDefaults.standardUserDefaults dictionaryForKey:@"NSToolbar Configuration map.window.toolbar"][@"TB Item Identifiers"];
    return ids ? toolbarIds(ids) : nil;
}

// The Map's row in its console frame, its views' identifiers in its order (a group by its segmented control's).
static NSMutableArray<NSString *> *rowIds() {
    NSStackView *bar = (NSStackView *)viewWithIdentifier(panelView(mapw), @"map.frame.bar");
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSView *v in bar.views) {
        NSString *ident = v.identifier;
        if (!ident.length && [v isKindOfClass:NSStackView.class])
            for (NSView *k in ((NSStackView *)v).arrangedSubviews)
                if (!ident.length && k.identifier.length) ident = k.identifier;
        [out addObject:ident.length ? ident : @"?"];
    }
    return out;
}

// The toolbar's items with the frame row's Filters (n) in the middle, after the leading group (the sidebar's button and the
// workflows), as the row has them: without Mode, Offline and Night, which the view's toolbar has.
static NSMutableArray<NSString *> *asRow(NSArray<NSString *> *ids) {
    NSMutableArray<NSString *> *out = [ids mutableCopy];
    [out removeObjectsInArray:@[ @"map.mode", @"map.offline", @"map.night" ]];  // the view's toolbar has its own
    NSUInteger at = [out indexOfObject:@"map.workflow"];
    if (at != NSNotFound) [out insertObject:@"map.frame.filters" atIndex:at + 1];
    return out;
}

static std::string joined(NSArray<NSString *> *ids) { return ids ? [ids componentsJoinedByString:@" "].UTF8String : "none kept"; }

// One of the Map's commands (map.command.<name>) in the menu bar's Map menu, as it is when that menu opens: filled and validated.
static NSMenuItem *menuBarCommand(NSString *ident) {
    NSMenu *found = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.map"]) found = mi.submenu;
            if (mi.submenu && !found) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    [found.delegate menuNeedsUpdate:found];
    [found update];
    for (NSMenuItem *mi in found.itemArray)
        if ([mi.identifier isEqualToString:ident]) {
            if (mi.submenu) [mi.submenu.delegate menuNeedsUpdate:mi.submenu], [mi.submenu update];
            return mi;
        }
    return nil;
}

// Find on Map chosen from the menu bar: whether the keyboard is then in the Map's search field (or its field editor), in a window
// on screen and in sight there; what was found said in `said`.
static bool findTakesKeyboard(NSSearchField *field, std::string &said) {
    NSMenuItem *find = menuBarCommand(@"map.command.find");
    if (!find.enabled) return said = "Find on Map not enabled", false;
    [find.menu performActionForItemAtIndex:[find.menu indexOfItem:find]];
    auto inField = [&] {
        NSResponder *r = field.window.firstResponder;
        return field.window.visible && !NSIsEmptyRect(field.visibleRect) &&
               (r == field || ([r isKindOfClass:NSText.class] && ((NSText *)r).delegate == (id)field));
    };
    bool ok = waitUntil(inField, 2);
    said = !field.window ? "the field in no window" : !field.window.visible ? "the field's window not on screen"
         : ok ? "the keyboard in the field, in " + std::string(NSStringFromClass(field.window.class).UTF8String)
              : "the keyboard elsewhere";
    return ok;
}

// The window the field is in closed, when it is a popover's (Find's); nothing else.
static void closeFindPopover(NSSearchField *field) {
    for (NSResponder *r = field.window.contentView; r; r = r.nextResponder)
        if ([r isKindOfClass:NSPopover.class]) return [(NSPopover *)r close];
    for (NSView *v = field.superview; v; v = v.superview)
        for (NSResponder *r = v.nextResponder; r; r = r.nextResponder)
            if ([r isKindOfClass:NSPopover.class]) return [(NSPopover *)r close];
}

void toolbarPanels() {
    // The Map's own window's toolbar: two groups, its items in Apple's order (HIG, Toolbars): the sidebar's button first, at the
    // leading edge, then the workflows and Mode; space weather and the bell, Find, Offline and Night, the list's and the selected
    // panel's buttons, More last at the trailing edge. No panel's button (the console's toolbar has them); More has their Panels menu.
    openPanel(@"map");
    pump(0.2);
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NSToolbarItem *i in mapw.toolbar.items)
        if (![i.itemIdentifier hasPrefix:@"NSToolbar"]) [order addObject:i.itemIdentifier];
    NSArray *want = @[ @"map.sidebar.toggle", @"map.workflow", @"map.mode", @"map.solar", @"map.bell", @"map.find", @"map.offline",
                       @"map.night", @"map.list.toggle", @"map.selected.toggle", @"map.more" ];
    bool centred = false;  // nothing centred
    if (@available(macOS 13.0, *)) centred = mapw.toolbar.centeredItemIdentifiers.count > 0;
    std::string found;
    for (NSString *ident in @[ @"map.newqso", @"map.logtable", @"map.spotstable", @"map.contactmap", @"map.qsodetails" ])
        if (mapControl(ident)) found += std::string(" ") + ident.UTF8String;
    NSMenuItem *panels = moreItem(@"map.more.panels");
    CHECK([order isEqualToArray:want] && !centred && found.empty() && panels.submenu.numberOfItems > 0,
          "the Map's toolbar: %s (an item centred: %d); no panel's button in it:%s; More's Panels menu (%ld items)",
          [order componentsJoinedByString:@" "].UTF8String, centred, found.empty() ? " none" : found.c_str(),
          (long)panels.submenu.numberOfItems);

    // More's actions are the Map's commands (MapCommands.mm's table, as the frame's ⋯ menu's are): each item has the menu bar's
    // command's target and action and, as its menu opens, the command's title in the language chosen (German, then English again)
    // and its tick; the workflows' form in the overflow menu chooses through the commands' target too.
    NSSearchField *field = (NSSearchField *)mapControl(@"map.find");
    {
        auto language = [](const char *code) {
            if (code) setenv("ADIFLINT_TEST_HOST_LANGUAGE", code, 1);
            else unsetenv("ADIFLINT_TEST_HOST_LANGUAGE");
            [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
            pump(0.3);
        };
        struct Pair {
            NSString *more, *command, *english;
        };
        const Pair pairs[] = {{@"map.toolbar.saveview", @"map.command.saveview", @"Save View…"},
                              {@"map.toolbar.copy", @"map.command.copy", @"Copy Map"},
                              {@"map.toolbar.export", @"map.command.export", @"Export PNG…"},
                              {@"map.toolbar.focus", @"map.command.focus", @"Focus Map"},
                              {@"map.toolbar.newwindow", @"map.command.newwindow", @"Open in New Window"},
                              {@"map.display.open", @"map.command.display", @"Map Display…"}};
        auto unlike = [&](bool german) {
            std::string out;
            for (const Pair &p : pairs) {
                NSMenuItem *m = moreItem(p.more), *c = menuBarCommand(p.command);
                [m.menu update];  // as when it opens
                bool same = m && c && m.target == c.target && m.action == c.action && [m.title isEqualToString:c.title] &&
                            m.state == c.state && [c.title isEqualToString:p.english] != german;
                if (!same)
                    out += std::string("; ") + p.more.UTF8String + " \"" + (m.title.UTF8String ?: "none") + "\" against \"" +
                           (c.title.UTF8String ?: "none") + "\"" + (m && c && m.target != c.target ? " (another target)" : "");
            }
            return out;
        };
        language("de");
        std::string inGerman = unlike(true);
        language(nullptr);
        std::string inEnglish = unlike(false);
        auto firstOfForm = [](NSString *ident) {
            return toolbarItem(mapw, ident).menuFormRepresentation.submenu.itemArray.firstObject;
        };
        NSMenuItem *wfForm = firstOfForm(@"map.workflow");
        NSMenuItem *wfCommand = menuBarCommand(@"map.command.workflow").submenu.itemArray.firstObject;
        bool forms = wfForm && wfForm.target == wfCommand.target && wfForm.action == wfCommand.action &&
                     menuBarCommand(@"map.command.workflow").submenu.numberOfItems == 2;
        CHECK(inGerman.empty() && inEnglish.empty() && forms,
              "More's actions are the Map's commands: their target, action, tick and title, in German (%s) and in English again (%s); "
              "the workflows' form (two) chooses through the commands' target (%d)",
              inGerman.empty() ? "as the menu bar's" : inGerman.c_str() + 2,
              inEnglish.empty() ? "as the menu bar's" : inEnglish.c_str() + 2, forms);
    }

    // Narrowed, the items go into the overflow menu in the table's order, as they go from the frame's row: the selected panel's and
    // the list's buttons first, Night and Offline, Find, Mode and the workflows; space weather and the bell last. What has gone at
    // each width is the start of that order.
    NSArray<NSString *> *goes = @[ @"Selected", @"List", @"Night", @"Offline", @"Search", @"Mode", @"Workflow", @"Space weather",
                                   @"Watch list alerts" ];
    NSRect was = mapw.frame;
    for (CGFloat width : {1100.0, 900.0, 700.0}) {
        [mapw setFrame:NSMakeRect(NSMinX(was), NSMinY(was), width, NSHeight(was)) display:YES];
        pump(0.3);
        std::vector<std::string> out = toolbarOverflow(mapw);
        NSMutableSet<NSString *> *gone = [NSMutableSet set];
        std::string said;
        for (const std::string &line : out) {
            NSString *title = @(line.c_str());
            if (NSRange r = [title rangeOfString:@" >"]; r.location != NSNotFound) title = [title substringToIndex:r.location];
            [gone addObject:title];
            said += (said.empty() ? "" : ", ") + line.substr(0, line.find(" >"));
        }
        bool prefix = true, seenKept = false;
        for (NSString *t in goes) {
            if ([gone containsObject:t] && seenKept) prefix = false;
            if (![gone containsObject:t]) seenKept = true;
        }
        CHECK(prefix, "the Map's toolbar %.0f wide: what went into its overflow went in the table's order, space weather and the bell "
                      "last (%s)", NSWidth(mapw.frame), said.empty() ? "none" : said.c_str());
    }
    [mapw setFrame:was display:YES];
    pump(0.3);

    // Find on Map with Search taken out of the toolbar: the field shows in a popover from the Map's corner with the keyboard in it, and
    // goes back into Search when that is put back.
    {
        NSToolbar *t = mapw.toolbar;
        NSInteger at = (NSInteger)[[t.items valueForKey:@"itemIdentifier"] indexOfObject:@"map.find"];
        if (at != NSNotFound) [t removeItemAtIndex:at];
        pump(0.3);
        std::string said;
        bool shown = at != NSNotFound && findTakesKeyboard(field, said);
        bool apart = field.window && field.window != mapw;
        closeFindPopover(field);
        pump(0.3);
        if (at != NSNotFound) [t insertItemWithItemIdentifier:@"map.find" atIndex:at];
        pump(0.3);
        CHECK(shown && apart && mapControl(@"map.find") == field && field.window == mapw,
              "Find on Map with Search taken out of the Map's toolbar: %s (in a window of its own: %d); with Search back, the field in "
              "the toolbar again (%d)",
              said.c_str(), apart, field.window == mapw);
    }

    // Export PNG...'s save panel: a sheet on the window the Map is in, here its own (cancelled: nothing saved).
    auto exportSheet = [&](NSWindow *on) {
        std::string said = "no sheet";
        chooseMore(@"map.toolbar.export");
        pump(0.6);
        NSWindow *sheet = on.attachedSheet;
        if (sheet) said = NSStringFromClass(sheet.class).UTF8String;
        bool saving = [sheet isKindOfClass:NSSavePanel.class];
        if (sheet) [on endSheet:sheet returnCode:NSModalResponseCancel];
        pump(0.4);
        return saving && !on.attachedSheet ? std::string() : said;
    };
    std::string ownSheet = exportSheet(mapw);
    CHECK(ownSheet.empty(), "Export PNG... in the Map's own window: its save panel a sheet on that window, gone when cancelled (%s)",
          ownSheet.empty() ? "so" : ownSheet.c_str());

    // Customisable: the person arranges it; AppKit keeps the arrangement in the host's defaults, not ADIFLint.ini. The palette
    // offers every item, the display items (bv-18: in no toolbar at first) and AppKit's space and flexible space; while it is open the
    // controls stay in the toolbar (the palette has likenesses of them).
    NSToolbar *t = mapw.toolbar;
    NSArray *allowed = [t.delegate toolbarAllowedItemIdentifiers:t];
    bool offered = [[NSSet setWithArray:allowed] isEqualToSet:[[NSSet setWithArray:want] setByAddingObjectsFromArray:@[
                       @"map.display.projection", @"map.display.labels", @"map.display.layers", @"map.display.legend", @"map.filterbar",
                       @"map.display.region", @"map.display.heatmap", NSToolbarSpaceItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier
                   ]]];
    [t runCustomizationPalette:nil];
    pump(0.6);
    bool running = t.customizationPaletteIsRunning;
    NSWindow *sheet = mapw.attachedSheet;
    bool stayed = mapControl(@"map.workflow").window == mapw && mapControl(@"map.find").window == mapw;
    if (NSButton *done = sheet ? findButton(sheet.contentView, @"Done") : nil) [done performClick:nil];
    else if (sheet) [mapw endSheet:sheet];
    pump(0.5);
    CHECK(t.allowsUserCustomization && t.autosavesConfiguration && offered && running && stayed && !t.customizationPaletteIsRunning &&
              !mapw.attachedSheet,
          "the Map's toolbar is the person's to arrange, kept by AppKit (customisable %d, autosaved %d); Customize Toolbar offers every "
          "item, the display items and the spaces (%d), the controls staying in the toolbar while it is open (%d, %d), Done closes it",
          t.allowsUserCustomization, t.autosavesConfiguration, offered, running, stayed);

    // The bell taken out (as the palette's drag does, through the toolbar's API): it stays out with the Map closed and opened again,
    // kept in the defaults without it; nothing in ADIFLint.ini.
    NSUInteger bell = [toolbarIds(t.items) indexOfObject:@"map.bell"];
    if (bell != NSNotFound) [t removeItemAtIndex:(NSInteger)[[t.items valueForKey:@"itemIdentifier"] indexOfObject:@"map.bell"]];
    pump(0.3);
    [mapw performClose:nil];
    pump(0.3);
    openPanel(@"map");
    pump(0.5);
    NSMutableArray<NSString *> *less = [want mutableCopy];
    [less removeObject:@"map.bell"];
    NSArray<NSString *> *reopened = toolbarIds(mapw.toolbar.items), *kept = keptIds();
    CHECK(bell != NSNotFound && [reopened isEqualToArray:less] && !mapControl(@"map.bell") && [kept isEqualToArray:less] &&
              ini().find("toolbar") == std::string::npos,
          "the bell taken out of the Map's toolbar stays out, the Map closed and opened again (%s); kept in the host's defaults (%s), "
          "nothing in the ini",
          joined(reopened).c_str(), joined(kept).c_str());

    // In a console frame (Start Logging) the Map's row has the toolbar's items in its order, the bell not among them; its More a
    // chevron in a circle, not the frame's ⋯ (AppKit names an image's symbol in its description, macOS 27.2).
    run("Start Logging");
    pump(0.6);
    NSWindow *console = windowIdentified(@"console.window");
    NSMutableArray<NSString *> *row = rowIds();
    NSView *frame = panelView(mapw);
    while (frame && ![NSStringFromClass(frame.class) isEqualToString:@"ADIFConsoleFrame"]) frame = frame.superview;
    NSPopUpButton *rowMore = (NSPopUpButton *)viewWithIdentifier(panelView(mapw), @"map.more");
    NSPopUpButton *frameMore = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
    auto symbolOf = [](NSPopUpButton *b) -> std::string {  // "... symbol = <name>>"
        NSString *d = b.itemArray.firstObject.image.description ?: @"";
        NSRange r = [d rangeOfString:@"symbol = "];
        return r.location == NSNotFound
                   ? "none"
                   : [[d substringFromIndex:NSMaxRange(r)]
                         stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@">"]].UTF8String;
    };
    CHECK(console && consoleOf(mapw) == console && [row isEqualToArray:asRow(less)],
          "the Map in a console frame: its row the toolbar's items in the toolbar's order, the bell taken out not among them (%s)",
          joined(row).c_str());
    {  // Find on Map with the row too narrow for Find (Start Logging's frame, the console narrowed until the row lets Find go): the
       // field shows in a popover from the row's More with the keyboard in it; closed, the field is back among the row's items. More's
       // actions here too are the commands'.
        NSStackView *bar = (NSStackView *)viewWithIdentifier(panelView(mapw), @"map.frame.bar");
        NSRect consoleWas = console.frame;
        bool detached = false;
        for (int i = 0; i < 26 && console && !(detached = [bar.detachedViews containsObject:field]); ++i) {
            NSRect f = console.frame;
            [console setFrame:NSMakeRect(NSMinX(f), NSMinY(f), NSWidth(f) - 60, NSHeight(f)) display:YES];
            [console.contentView layoutSubtreeIfNeeded];
            pump(0.3);
        }
        std::string said;
        bool shown = findTakesKeyboard(field, said);
        bool apart = field.window && field.window != console;
        closeFindPopover(field);
        pump(0.3);
        bool home = [bar.views containsObject:field];
        if (console) [console setFrame:consoleWas display:YES];
        pump(0.3);
        std::string unlike;
        for (NSString *ident : @[ @"saveview", @"copy", @"export", @"focus" ]) {
            NSMenuItem *m = moreItem([@"map.toolbar." stringByAppendingString:ident]),
                       *c = menuBarCommand([@"map.command." stringByAppendingString:ident]);
            if (!m || !c || m.target != c.target || m.action != c.action) unlike += std::string(" ") + ident.UTF8String;
        }
        CHECK(detached && shown && apart && home && unlike.empty(),
              "Find on Map in Start Logging's frame, the row with no room for Find (%d): %s (in a window of its own: %d), the field back "
              "in the row after (%d); the row's More's actions the commands' (%s)",
              detached, said.c_str(), apart, home, unlike.empty() ? "each" : unlike.c_str());
    }
    CHECK(symbolOf(rowMore) == "chevron.down.circle" && symbolOf(frameMore) == "ellipsis.circle",
          "the Map's row in a frame: its More a chevron in a circle (%s), the frame's own menu ⋯ (%s)", symbolOf(rowMore).c_str(),
          symbolOf(frameMore).c_str());
    std::string consoleSheet = console ? exportSheet(console) : "no console";
    CHECK(consoleSheet.empty(), "Export PNG... from the Map in a console frame: its save panel a sheet on the Operating view, gone "
          "when cancelled (%s)", consoleSheet.empty() ? "so" : consoleSheet.c_str());

    // Map Display's Reset to Defaults, the Map still in its frame: the row has the bell again at once; the console closed and the Map
    // opened again, its toolbar the default, AppKit keeping no arrangement of its items.
    run("Settings...");
    pump(0.2);
    showSettingsPage(@"map-display");
    NSView *page = settingsWindow() ? viewWithIdentifier(settingsWindow().contentView, @"settings.page.map-display") : nil;
    NSButton *reset = (NSButton *)viewWithIdentifier(page, @"settings.mapdisplay.reset");
    [reset performClick:nil];
    pump(0.4);
    NSMutableArray<NSString *> *rowAfter = rowIds();
    doneWithSettings();
    // The row narrowed until it lets the selected panel's button go (the first to go), then the Map in its own window: every item of
    // its toolbar in sight.
    NSStackView *narrow = (NSStackView *)viewWithIdentifier(panelView(mapw), @"map.frame.bar");
    NSView *firstToGo = mapControl(@"map.selected.toggle");
    auto letGo = [&] {
        for (NSView *v in narrow.detachedViews)
            if (firstToGo && [firstToGo isDescendantOf:v]) return true;
        return false;
    };
    bool gone = false;
    for (int i = 0; i < 16 && console && !(gone = letGo()); ++i) {
        NSRect f = console.frame;
        [console setFrame:NSMakeRect(NSMinX(f), NSMinY(f), NSWidth(f) - 60, NSHeight(f)) display:YES];
        [console.contentView layoutSubtreeIfNeeded];
        pump(0.3);
    }
    [console performClose:nil];
    pump(0.3);
    openPanel(@"map");
    pump(0.5);
    std::string blank;
    for (NSToolbarItem *item in mapw.toolbar.items)
        if (item.view.hiddenOrHasHiddenAncestor) blank += std::string(" ") + item.itemIdentifier.UTF8String;
    CHECK(gone && blank.empty() && firstToGo.window == mapw && !firstToGo.hiddenOrHasHiddenAncestor,
          "the row in a frame too narrow for the selected panel's button (let go: %d), then the Map in its own window: its toolbar's "
          "items all in sight (hidden:%s)", gone, blank.empty() ? " none" : blank.c_str());
    NSArray<NSString *> *back = toolbarIds(mapw.toolbar.items), *keptAfter = keptIds();
    CHECK(reset && [rowAfter isEqualToArray:asRow(want)] && [back isEqualToArray:want] && mapControl(@"map.bell").window == mapw &&
              (!keptAfter || [keptAfter isEqualToArray:want]),
          "Map Display's Reset to Defaults puts the bell back: in the frame's row at once (%s), and in the toolbar (%s); kept: %s",
          joined(rowAfter).c_str(), joined(back).c_str(), joined(keptAfter).c_str());
}

}  // namespace interactivemap
