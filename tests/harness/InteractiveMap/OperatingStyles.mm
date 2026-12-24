// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's operating styles' checks: the toolbar's styles set the Map for Social, Chasing, Contest or Portable; each
// keeps its changes; Reset, Save, Restore Previous Style, What Changed, Info; the map's place never moves; VoiceOver and the
// keyboard; no style moving a panel or a window, wherever the Map is. Then the Map's toolbar: its items, More's actions as the
// commands, how they go as it narrows, Find on Map in a popover, Export's sheet, arranged by the person (Customize Toolbar), the
// frame's row following it and Map Display's Reset putting both back.
//
// Shares:   the style bar and styleMenu() (Operating Aids follow the style chosen).
// Needs:    for the panels left alone, the console and New QSO as Operating Aids' checks leave them (OperatingAids.aids).
// See:      docs/OPERATING_STYLES_PLAN.md, "Acceptance criteria".

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

NSSegmentedControl *styleBar;
NSSegmentedControl *wfBar;
static NSPopUpButton *styleActions;
// The styles' ids, in their segments' order (styleMenu() chooses one by clicking its segment).
static NSArray<NSString *> *const styleIds = @[ @"social", @"chasing", @"contest", @"portable" ];
static NSInteger styleItem(NSString *title) {
    [styleActions.menu.delegate menuNeedsUpdate:styleActions.menu];  // as when it opens
    for (NSInteger k = 1; k < styleActions.menu.numberOfItems; ++k)
        if ([[styleActions.menu itemAtIndex:k].title hasPrefix:title]) return k;
    return -1;
}

static NSView *inPopover(NSString *ident) {
    for (NSWindow *w in NSApp.windows)
        if (w.visible)
            if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
    return nil;
}

static void closePopovers() {
    for (NSWindow *w in [NSApp.windows copy])
        if (viewWithIdentifier(w.contentView, @"map.operatingstyle.info")) [w orderOut:nil];
}

// The menu bar's Interactive Map ▸ Operating Style, as it is when it opens: the styles, No Style, Reset, Save, Info….
static NSMenu *menuBarStyles() {
    NSMenu *found = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"map.command.operatingstyle"]) found = mi.submenu;
            if (mi.submenu && !found) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    [found.delegate menuNeedsUpdate:found];
    return found;
}

bool styleMenu(NSString *titleOrId) {
    if (!styleBar && ![titleOrId isEqualToString:@"Restore Previous Style"]) {
        // The styles never shown (no Operating view yet): the menu bar's Operating Style, a style by its title.
        NSMenu *m = menuBarStyles();
        NSUInteger seg = [styleIds indexOfObject:titleOrId];
        NSString *title = seg == NSNotFound ? titleOrId : titleOrId.capitalizedString;
        NSInteger i = -1;
        for (NSInteger k = 0; k < m.numberOfItems && i < 0; ++k)
            if ([[m itemAtIndex:k].title isEqualToString:title]) i = k;
        if (i >= 0 && [m itemAtIndex:i].enabled) [m performActionForItemAtIndex:i];
        pump(0.3);
        return i >= 0;
    }
    if ([titleOrId isEqualToString:@"Restore Previous Style"]) {  // Info's button
        styleMenu(@"Info…");
        NSButton *b = (NSButton *)inPopover(@"map.operatingstyle.restore");
        bool ok = b.enabled;
        if (ok) [b performClick:nil];
        pump(0.3);
        closePopovers();
        return ok;
    }
    NSUInteger seg = [styleIds indexOfObject:titleOrId];
    if (seg != NSNotFound) {
        [styleBar setSelected:YES forSegment:(NSInteger)seg];
        [styleBar sendAction:styleBar.action to:styleBar.target];
        pump(0.3);
        return true;
    }
    NSInteger i = styleItem(titleOrId);
    if (i > 0 && [styleActions.menu itemAtIndex:i].enabled) [styleActions.menu performActionForItemAtIndex:i];
    pump(0.3);
    return i > 0;
}

static std::string styleShown() {  // the chosen segment's label ("" none)
    for (NSInteger k = 0; k < styleBar.segmentCount; ++k)
        if ([styleBar isSelectedForSegment:k]) return [styleBar labelForSegment:k].UTF8String;
    return "";
}

#pragma mark - The styles

void stylesFirst() {
    // Where the Map is, put back at the end (the checks after measure it in its own window).
    const bool consoleWas = windowIdentified(@"console.window").visible, ownWas = mapw.visible && !consoleOf(mapw);
    const NSRect ownFrame = mapw.frame;
    run("Start Logging");  // the Operating view, the Map in its frame with that view's set-up
    pump(0.5);
    // The Map in a window of its own, keeping that set-up (the view it left), and the one window in the Activation view, whose toolbar
    // has the styles: what they set up in sight beside them.
    const bool apart = openInNewWindow(mapw);
    run("Activation");
    pump(0.4);
    NSWindow *styled = windowIdentified(@"console.window");
    styleBar = (NSSegmentedControl *)consoleControl(@"map.operatingstyle");
    if (!styleBar || !apart) {
        CHECK(false, "the Activation view's toolbar has the style menu, the Map in its own window (%d)", apart);
        return;
    }
    styleActions = (NSPopUpButton *)consoleControl(@"map.operatingstyle.menu");
    NSWindow *shownIn = mapw;  // for the pictures: the Map they set up
    const std::vector<std::string> watched = {"mapWorkflow", "mapQuickView", "mapPalette", "mapTextSize", "mapRings", "mapShowSpots",
                                              "mapGreyLine", "mapDayNight", "mapDxcc", "mapSpotLabels", "mapShowCq", "mapCqZones",
                                              "mapShowPota", "mapSpotsProgram", "mapSpotsDxOnly", "mapContacts", "mapPaths"};
    auto values = [&]() {
        std::string v;
        for (const std::string &k : watched) v += k + "=" + iniValue(k) + " ";
        return v;
    };
    auto place = [&]() {  // the map's centre and zoom
        double lon = 0, lat = 0, zoom = 0;
        SEL sel = NSSelectorFromString(@"viewLon:lat:zoom:");
        if (![mapView respondsToSelector:sel]) return std::string("?");
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
        inv.target = mapView;
        inv.selector = sel;
        double *l = &lon, *a = &lat, *z = &zoom;
        [inv setArgument:&l atIndex:2];
        [inv setArgument:&a atIndex:3];
        [inv setArgument:&z atIndex:4];
        [inv invoke];
        char b[64];
        snprintf(b, sizeof b, "%.3f,%.3f,%.3f", lon, lat, zoom);
        return std::string(b);
    };
    wfBar = (NSSegmentedControl *)mapControl(@"map.workflow");
    wfBar.selectedSegment = 0;  // History, so that Chasing changes the workflow
    [wfBar sendAction:wfBar.action to:wfBar.target];
    pump(0.2);
    NSTableView *quick = (NSTableView *)viewWithIdentifier(panelView(mapw), @"map.views");
    std::string start = values(), where = place();
    CHECK(styleShown().empty(), "the styles: none chosen at first (%s)", styleShown().c_str());
    CHECK(styleBar.accessibilityLabel.length && styleBar.segmentCount == 4 && [[styleBar labelForSegment:0] isEqualToString:@"Social"] &&
              [[styleBar labelForSegment:3] isEqualToString:@"Portable"] && styleActions && styleItem(@"No Style") == 1 &&
              styleItem(@"Reset") > 1 && styleItem(@"Save") > styleItem(@"Reset") && styleItem(@"Info…") > styleItem(@"Save") &&
              styleItem(@"Info…") == styleActions.menu.numberOfItems - 1 && ![styleActions.menu itemAtIndex:styleItem(@"Save")].enabled,
          "the styles in the Activation view's toolbar: four segments, labelled for VoiceOver; their menu No Style, Reset, Save, Info and "
          "nothing else");

    styleMenu(@"chasing");
    CHECK(wfBar.selectedSegment == 1 && quick.selectedRow == 1 && iniValue("mapOperatingStyle") == "chasing" &&
              iniValue("mapGreyLine") == "1" && iniValue("mapSpotsDxOnly") == "1" && styleShown() == "Chasing",
          "Chasing: On the Air, Needed on its band, Only DX, the grey line (%s)", values().c_str());
    CHECK(place() == where, "a style leaves the map where it was (%s, was %s)", place().c_str(), where.c_str());
    styleMenu(@"Info…");
    NSGridView *changes = nil;
    for (NSWindow *w in NSApp.windows)
        if (!changes) changes = (NSGridView *)viewWithIdentifier(w.contentView, @"map.operatingstyle.changes");
    bool workflowRow = false;
    for (NSInteger r = 1; changes && r < changes.numberOfRows; ++r)
        if ([((NSTextField *)[changes cellAtColumnIndex:0 rowIndex:r].contentView).stringValue isEqualToString:@"Workflow"] &&
            [((NSTextField *)[changes cellAtColumnIndex:2 rowIndex:r].contentView).stringValue isEqualToString:@"On the Air"])
            workflowRow = true;
    CHECK(changes && changes.numberOfRows > 2 && workflowRow,
          "What Changed lists each setting, Workflow to On the Air among them (%ld rows)", changes ? (long)changes.numberOfRows : -1L);
    snapshot(shownIn, "map-style-chasing");
    if (changes) snapshot(changes.window, "map-style-changes");
    closePopovers();
    styleMenu(@"Restore Previous Style");
    CHECK(values() == start && wfBar.selectedSegment == 0 && iniValue("mapOperatingStyle").empty(),
          "Restore Previous Style: exactly as before (%s; was %s)", values().c_str(), start.c_str());

    styleMenu(@"chasing");  // again: as it was left
    NSButton *greyLine = findButton(panelView(mapw), @"Grey line");
    setBox(greyLine, false);
    pump(0.2);
    CHECK(iniValue("mapGreyLine") == "0" && styleShown() == "Chasing \u2022",
          "a change to Chasing marks it changed (%s)", styleShown().c_str());
    styleMenu(@"contest");
    CHECK(wfBar.selectedSegment == 1 && quick.selectedRow == 0 && iniValue("mapPalette") == "2" && iniValue("mapSpotLabels") == "1" &&
              iniValue("mapShowCq") == "1" && iniValue("mapDxcc") == "0" && iniValue("mapStyleChasingSaved") == "1",
          "Contest: On the Air, All spots, high contrast, spot labels and CQ zones; Chasing kept (%s)", values().c_str());
    styleMenu(@"chasing");
    CHECK(wfBar.selectedSegment == 1 && iniValue("mapGreyLine") == "0" && iniValue("mapPalette") == "0" &&
              styleShown() == "Chasing \u2022",
          "Chasing again as it was left: the grey line off (%s)", values().c_str());
    styleMenu(@"Reset");
    CHECK(iniValue("mapGreyLine") == "1" && styleShown() == "Chasing" && iniValue("mapStyleChasingSaved").empty(),
          "Reset Chasing: its defaults again (%s)", values().c_str());
    styleMenu(@"Restore Previous Style");
    CHECK(iniValue("mapGreyLine") == "0", "Restore Previous Style undoes Reset (grey line %s)", iniValue("mapGreyLine").c_str());
    std::string chasing = values();
    styleMenu(@"portable");
    CHECK(wfBar.selectedSegment == 0 && quick.selectedRow == 10 && iniValue("mapShowSpots") == "0" && iniValue("mapPalette") == "2" &&
              iniValue("mapTextSize") == "1" && iniValue("mapRings") == "1" && iniValue("mapContacts") == "1" && iniValue("mapGrid") == "0" &&
              place() == where,
          "Portable: History, Contacts, no spots or grid, high contrast, large text, rings; the map where it was (%s)", values().c_str());
    snapshot(shownIn, "map-style-portable");
    styleMenu(@"Restore Previous Style");
    CHECK(values() == chasing && iniValue("mapOperatingStyle") == "chasing", "Restore Previous Style: Chasing exactly as it was (%s)",
          values().c_str());
    styleMenu(@"No Style");
    CHECK(values() == chasing && iniValue("mapOperatingStyle").empty() && styleShown().empty(),
          "No Style: the map stays as it is (%s)", values().c_str());

    // Save: these settings the style's own defaults; Reset gives them back; Info has the recommended again.
    styleMenu(@"chasing");
    setBox(greyLine, true);
    setBox(greyLine, false);
    pump(0.2);
    bool changedBefore = styleShown() == "Chasing \u2022";
    styleMenu(@"Save");
    CHECK(changedBefore && styleShown() == "Chasing" && iniValue("mapStyleChasingMine") == "1" &&
              [styleBar.selectedSegmentBezelColor isEqual:NSColor.systemOrangeColor],
          "Save: Chasing's own defaults now (no dot), its segment in Chasing's orange (%s)", styleShown().c_str());
    setBox(greyLine, true);
    pump(0.2);
    styleMenu(@"Reset");
    CHECK(iniValue("mapGreyLine") == "0" && styleShown() == "Chasing", "Reset: Chasing's saved defaults, the grey line off (%s)",
          iniValue("mapGreyLine").c_str());
    styleMenu(@"Info…");
    NSTextField *infoTitle = nil;
    bool yours = false;
    if (NSView *info = inPopover(@"map.operatingstyle.info"))
        for (NSView *v in ((NSStackView *)info).arrangedSubviews)
            if ([v isKindOfClass:NSTextField.class]) {
                if (!infoTitle) infoTitle = (NSTextField *)v;
                yours |= [((NSTextField *)v).stringValue isEqualToString:@"Its defaults: yours, saved with Save"];
            }
    NSButton *recommended = (NSButton *)inPopover(@"map.operatingstyle.recommended");
    setBox(greyLine, true);  // something that differs, for the picture
    if (NSView *info = inPopover(@"map.operatingstyle.info")) snapshot(info.window, "map-style-info");
    snapshot(shownIn, "map-style-colour");
    setBox(greyLine, false);
    CHECK([infoTitle.stringValue isEqualToString:@"Chasing"] && yours && recommended, "Info: Chasing, its defaults yours, the recommended on offer");
    [recommended performClick:nil];
    pump(0.3);
    closePopovers();
    CHECK(iniValue("mapGreyLine") == "1" && iniValue("mapStyleChasingMine").empty() && styleShown() == "Chasing",
          "Use Recommended Defaults: yours forgotten, the grey line on again");
    styleMenu(@"No Style");

    // What a style keeps: the band chosen and what is chosen on the map. Contest stops what moves by itself: the beacons, which take
    // turns every 10 seconds.
    NSPopUpButton *bandMenu = findPopupWith(panelView(mapw), @"All bands");
    NSInteger band20 = bandMenu ? [bandMenu indexOfItemWithTitle:@"20m"] : -1;
    if (band20 > 0) {
        [bandMenu selectItemAtIndex:band20];
        [bandMenu sendAction:bandMenu.action to:bandMenu.target];
    }
    NSButton *beacons = (NSButton *)viewWithIdentifier(panelView(mapw), @"map.beacons");
    styleMenu(@"social");
    {  // a contact chosen, from the list's Contacts (its first row), as a click on it would
        NSSegmentedControl *kinds = (NSSegmentedControl *)viewWithIdentifier(panelView(mapw), @"map.list.kind");
        NSTableView *listed = (NSTableView *)viewWithIdentifier(panelView(mapw), @"map.list.table");
        kinds.selectedSegment = 1;
        [kinds sendAction:kinds.action to:kinds.target];
        pump(0.2);
        if ([listed.dataSource numberOfRowsInTableView:listed] > 0) {
            [listed selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [listed.delegate
                tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:listed]];
        }
        pump(0.3);
    }
    NSTextField *chosenTitle = (NSTextField *)viewWithIdentifier(panelView(mapw), @"map.contact.title");
    NSString *chosenSocial = [chosenTitle.stringValue copy] ?: @"";
    styleMenu(@"portable");
    CHECK(band20 > 0 && bandMenu.indexOfSelectedItem == band20 && chosenSocial.length &&
              [chosenTitle.stringValue isEqualToString:chosenSocial],
          "Social to Portable: the band (%s) and what is chosen (%s, was %s) stay", bandMenu.titleOfSelectedItem.UTF8String,
          chosenTitle.stringValue.UTF8String, chosenSocial.UTF8String);
    setBox(beacons, true);  // on in Portable: Contest turns them off
    std::string placed = place();
    styleMenu(@"contest");
    CHECK(iniValue("mapBeacons") == "0" && beacons.state == NSControlStateValueOff && bandMenu.indexOfSelectedItem == band20 &&
              place() == placed && [chosenTitle.stringValue isEqualToString:chosenSocial],
          "Contest: the beacons off, so nothing moves by itself; the band, what is chosen (%s) and the map's place (%s) kept",
          chosenTitle.stringValue.UTF8String, place().c_str());
    // VoiceOver: Info reads as words, each cell a label.
    styleMenu(@"Info…");
    NSGridView *said = nil;
    for (NSWindow *w in NSApp.windows)
        if (!said && w.visible) said = (NSGridView *)viewWithIdentifier(w.contentView, @"map.operatingstyle.changes");
    bool cellsSpoken = said && said.numberOfRows > 1;
    std::string unspoken;
    for (NSInteger r = 0; said && r < said.numberOfRows; ++r)
        for (NSInteger c = 0; c < said.numberOfColumns; ++c) {
            NSView *v = [said cellAtColumnIndex:c rowIndex:r].contentView;
            // AppKit gives a label's accessibility to its cell: static text, its value the words.
            if (![v isKindOfClass:NSTextField.class] ||
                ![[((NSTextField *)v).cell accessibilityRole] isEqualToString:NSAccessibilityStaticTextRole] ||
                ![[v.accessibilityValue description] isEqualToString:((NSTextField *)v).stringValue] || !((NSTextField *)v).stringValue.length)
                cellsSpoken = false, unspoken += " " + std::to_string(r) + ":" + std::to_string(c) + "=" + v.accessibilityRole.UTF8String + "/" +
                                                     std::to_string(v.isAccessibilityElement) + "/" + [v.accessibilityValue description].UTF8String;
        }
    CHECK(cellsSpoken, "VoiceOver: What Changed reads as words, a label a cell (%ld rows;%s)", said ? (long)said.numberOfRows : -1L,
          unspoken.c_str());
    closePopovers();
    styleMenu(@"Restore Previous Style");
    CHECK(iniValue("mapBeacons") == "1" && beacons.state == NSControlStateValueOn,
          "Restore Previous Style: the beacons on again (%s, box %ld, style %s)", iniValue("mapBeacons").c_str(), (long)beacons.state,
          iniValue("mapOperatingStyle").c_str());
    setBox(beacons, false);
    [bandMenu selectItemAtIndex:0];
    [bandMenu sendAction:bandMenu.action to:bandMenu.target];

    // The keyboard and VoiceOver: the styles in the Activation view's toolbar's Tab order, after the view switcher, as they show;
    // labelled, their value the style; each segment and menu item named.
    [styled recalculateKeyViewLoop];
    NSView *switcherView = toolbarItem(styled, @"views.switcher").view;
    NSInteger styleAt = -1, switcherAt = -1, step = 0;
    NSView *loopStart = switcherView, *k = loopStart;
    do {
        if (k == styleBar || [k isDescendantOf:styleBar]) styleAt = styleAt < 0 ? step : styleAt;
        if (k == switcherView || [k isDescendantOf:switcherView]) switcherAt = switcherAt < 0 ? step : switcherAt;
        k = k.nextKeyView;
        ++step;
    } while (k && k != loopStart && step < 5000);
    CHECK(switcherView && switcherAt == 0 && styleAt > switcherAt && !styleBar.refusesFirstResponder,
          "the keyboard: the style menu in the Activation view's toolbar's Tab order, after the view switcher (%ld, %ld)", (long)styleAt,
          (long)switcherAt);
    [styleActions.menu.delegate menuNeedsUpdate:styleActions.menu];
    bool named = styleActions.accessibilityLabel.length > 0;
    for (NSInteger i = 1; i < styleActions.menu.numberOfItems; ++i) {
        NSMenuItem *mi = [styleActions.menu itemAtIndex:i];
        if (!mi.separatorItem && !mi.title.length) named = false;
    }
    for (NSInteger i = 0; i < styleBar.segmentCount; ++i)
        if (![styleBar labelForSegment:i].length || ![styleBar toolTipForSegment:i].length) named = false;
    NSString *spokenValue = [styleBar.accessibilityValue description] ?: @"";
    std::string shown = styleShown();
    std::string bare = shown.substr(0, shown.find(" \u2022"));
    CHECK([styleBar.accessibilityLabel isEqualToString:@"Operating style"] && spokenValue.length && [spokenValue hasPrefix:@(bare.c_str())] &&
              named,
          "VoiceOver: the styles labelled (%s), their value the style (%s, shown %s), every segment and menu item named and explained",
          styleBar.accessibilityLabel.UTF8String, spokenValue.UTF8String, shown.c_str());
    styleMenu(@"No Style");

    // The two set-ups: the World Map view's is never a style's. A style chosen while it is in force (in the Activation view after the
    // World Map view) waits, Reset and Save dimmed, and the Operating view's takes it when it shows; the World Map's is as it was each
    // time.
    auto setup = [&](const char *name) {
        std::string v;
        for (const std::string &key : watched) v += key + "=" + iniValue(std::string("mapSetup") + name + key) + " ";
        return v;
    };
    run("World Map");
    pump(0.4);
    std::string worldMap = values(), operating = setup("Operating");
    run("Activation");
    pump(0.4);
    styleMenu(@"contest");
    bool waited = values() == worldMap && iniValue("mapOperatingStyle") == "contest" && iniValue("mapSetupInForce") != "1" &&
                  styleItem(@"Save") > 0 && ![styleActions.menu itemAtIndex:styleItem(@"Save")].enabled &&
                  ![styleActions.menu itemAtIndex:styleItem(@"Reset")].enabled && setup("Operating") == operating;
    CHECK(waited, "Contest chosen after the World Map view: its set-up as it was (%s), Reset and Save dimmed, the Operating view's "
                  "waiting (%s)", values().c_str(), setup("Operating").c_str());
    run("Operating");
    pump(0.4);
    CHECK(iniValue("mapSetupInForce") == "1" && wfBar.selectedSegment == 1 && iniValue("mapPalette") == "2" &&
              iniValue("mapShowCq") == "1" && styleShown() == "Contest" && setup("WorldMap") == worldMap,
          "the Operating view again: Contest set up there (%s); the World Map's kept apart as it was", values().c_str());
    styleMenu(@"Restore Previous Style");
    styleMenu(@"No Style");
    run("World Map");
    pump(0.4);
    CHECK(values() == worldMap && iniValue("mapSetupInForce") != "1",
          "the World Map view again: its set-up exactly as it was (%s; was %s)", values().c_str(), worldMap.c_str());
    // The Map as the checks after want it: in its own window again, as large as it was, with the Operating view's set-up (the view it
    // left: the styles set it up, and it has the styles' values as these checks left them), and the console closed when it was.
    run("Operating");
    pump(0.4);
    if (ownWas && openInNewWindow(mapw)) [mapw setFrame:ownFrame display:YES];
    if (NSWindow *console = windowIdentified(@"console.window"); !consoleWas && console.visible) [console performClose:nil];
    pump(0.3);
}

#pragma mark - The panels left alone

void stylesLeavePanels() {
    if (!styleBar) return;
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
    // Every way a style changes the map: each chosen, one changed and saved, Reset, Restore Previous Style, the recommended defaults
    // again and No Style; the first after which a window or panel differs is named.
    auto everyChange = [&] {
        const std::string was = windows();
        std::string moved;
        auto look = [&](const char *after) {
            pump(0.2);
            if (std::string now = windows(); moved.empty() && now != was) moved = std::string(after) + ": " + now + " (was " + was + ")";
        };
        for (NSString *id in styleIds) {
            styleMenu(id);
            look(id.UTF8String);
        }
        wfBar.selectedSegment = wfBar.selectedSegment == 1 ? 0 : 1;  // a change to the style, so that Save is on
        [wfBar sendAction:wfBar.action to:wfBar.target];
        pump(0.2);
        bool saveOn = [styleActions.menu itemAtIndex:styleItem(@"Save")].enabled;
        styleMenu(@"Save");
        look("Save");
        styleMenu(@"Reset");
        look("Reset");
        bool restored = styleMenu(@"Restore Previous Style");
        look("Restore Previous Style");
        styleMenu(@"Info…");
        NSButton *recommended = (NSButton *)inPopover(@"map.operatingstyle.recommended");
        bool mine = recommended != nil;
        [recommended performClick:nil];
        closePopovers();
        look("Use Recommended Defaults");
        styleMenu(@"No Style");
        look("No Style");
        if (saveOn && restored && mine) return moved;
        return "Save on " + std::to_string(saveOn) + ", restored " + std::to_string(restored) + ", its own defaults " +
               std::to_string(mine) + "; " + moved;
    };
    if (NSWindow *open = windowIdentified(@"console.window"); open.visible) [open performClose:nil];
    pump(0.3);
    openPanel(@"map");
    pump(0.3);
    bool own = mapw.visible && !consoleOf(mapw);
    std::string moved = everyChange();
    CHECK(own && moved.empty() && !windowIdentified(@"console.window").visible,
          "a style in the Map's own window: every window and panel where it was, the console closed (%s)",
          moved.empty() ? "so" : moved.c_str());

    run("Start Logging");  // the Map in the console
    pump(0.5);
    chooseConsoleLayout(@"All-in-One");  // the Log Table beside it
    NSWindow *console = windowIdentified(@"console.window"), *logW = windowTitled(@"Log Table");
    bool docked = console.visible && consoleOf(mapw) == console && consoleOf(logW) == console;
    moved = everyChange();
    CHECK(docked && moved.empty() && console.visible && iniValue("consoleStyleLayoutPortable").empty(),
          "a style with the Map in the console: every panel in its frame, and the console's layout, as they were (%s)",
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
          "a style in the Map's own window beside the console: every window and panel where it was (%s)",
          moved.empty() ? "so" : moved.c_str());

    [console performClose:nil];
    pump(0.3);
    openPanel(@"map");
    pump(0.3);
    CHECK(mapw.visible && !consoleOf(mapw) && styleShown().empty(), "the console closed, the Map on its own again, no style chosen");
    wfBar.selectedSegment = 1;  // On the Air, as the tests left it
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

// The Map's row in its console frame, its views' identifiers in its order (the styles' group by its segmented control's).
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
// workflows), as the row has them.
static NSMutableArray<NSString *> *asRow(NSArray<NSString *> *ids) {
    NSMutableArray<NSString *> *out = [ids mutableCopy];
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
    // leading edge, then the workflows; space weather and the bell, Find, the list's and the selected panel's buttons, More last at
    // the trailing edge. No operating style (the Activation view's toolbar has them) and no panel's button (the console's toolbar has
    // them); More has their Panels menu.
    openPanel(@"map");
    pump(0.2);
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NSToolbarItem *i in mapw.toolbar.items)
        if (![i.itemIdentifier hasPrefix:@"NSToolbar"]) [order addObject:i.itemIdentifier];
    NSArray *want = @[ @"map.sidebar.toggle", @"map.workflow", @"map.solar", @"map.bell", @"map.find", @"map.list.toggle",
                       @"map.selected.toggle", @"map.more" ];
    bool centred = false;  // nothing centred: the styles were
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
    // the list's buttons first, Find and the workflows; space weather and the bell last. What has gone at each width is the start of
    // that order.
    NSArray<NSString *> *goes = @[ @"Selected", @"List", @"Search", @"Workflow", @"Space weather", @"Watch list alerts" ];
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
    // offers every item and AppKit's space and flexible space; while it is open the controls stay in the toolbar (the palette has
    // likenesses of them).
    NSToolbar *t = mapw.toolbar;
    NSArray *allowed = [t.delegate toolbarAllowedItemIdentifiers:t];
    bool offered = [[NSSet setWithArray:allowed] isEqualToSet:[[NSSet setWithArray:want] setByAddingObjectsFromArray:@[
                       NSToolbarSpaceItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier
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
          "item and the spaces (%d), the controls staying in the toolbar while it is open (%d, %d), Done closes it",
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
