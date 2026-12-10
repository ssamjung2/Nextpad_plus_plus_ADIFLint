// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's operating styles (docs/OPERATING_STYLES_PLAN.md): the toolbar's style menu sets the Map for Social, Chasing,
// Contest or Portable; each keeps its changes; Reset, Save, Restore Previous Layout, What Changed, Info; the map's place never moves;
// VoiceOver and the keyboard; Arrange Panels putting the console in each style's layout; then the Map's toolbar: its items, how they
// go as it narrows, and arranged by the person (Customize Toolbar), the frame's row following it and Map Display's Reset putting both
// back.
//
// Shares:   the style bar and styleMenu() (Operating Aids follow the style chosen).
// Needs:    for Arrange Panels, the console and New QSO as Operating Aids' checks leave them.

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

NSSegmentedControl *styleBar;
NSSegmentedControl *wfBar;
static NSPopUpButton *styleActions;
// A style: its segment clicked. Anything else: the menu beside them (No Style, Reset, Restore, What Changed).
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

bool styleMenu(NSString *titleOrId) {
    if ([titleOrId isEqualToString:@"Restore Previous Layout"]) {  // Info's button
        styleMenu(@"Info...");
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
    // Operating styles (docs/OPERATING_STYLES_PLAN.md): the toolbar's style menu sets the
    // Map for Social, Chasing, Contest or Portable; each keeps its changes; Reset, Restore
    // Previous Layout and What Changed; the map's place never moves.
    run("Map & Explorer...");
    pump(0.2);
    styleBar = (NSSegmentedControl *)mapControl(@"map.operatingstyle");
    if (!styleBar) {
        CHECK(false, "the Map's toolbar has the style menu");
        return;
    }
    styleActions = (NSPopUpButton *)mapControl(@"map.operatingstyle.menu");
    const std::vector<std::string> watched = {"mapWorkflow", "mapQuickView", "mapPalette", "mapTextSize", "mapRings", "mapShowSpots", "mapGreyLine",
                                              "mapDayNight", "mapDxcc", "mapSpotLabels", "mapShowCq", "mapCqZones", "mapShowPota", "mapSpotsProgram",
                                              "mapContacts", "mapPaths"};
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
    NSTableView *quick = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
    std::string start = values(), where = place();
    CHECK(styleShown().empty(), "the styles: none chosen at first (%s)", styleShown().c_str());
    {  // Arrange Panels: on at first; off for the checks of the map's settings (its own checks come at the end)
        NSInteger at = styleItem(@"Arrange Panels");
        bool onAtFirst = at > 0 && [styleActions.menu itemAtIndex:at].state == NSControlStateValueOn;
        styleMenu(@"Arrange Panels");
        at = styleItem(@"Arrange Panels");
        CHECK(onAtFirst && at > styleItem(@"Info...") && [styleActions.menu itemAtIndex:at].state == NSControlStateValueOff &&
                  iniValue("stylesArrangePanels") == "0",
              "the styles' menu: Arrange Panels, on at first, after Info; off when chosen");
    }
    CHECK(styleBar.accessibilityLabel.length && styleBar.segmentCount == 4 && [[styleBar labelForSegment:0] isEqualToString:@"Social"] &&
              [[styleBar labelForSegment:3] isEqualToString:@"Portable"] && styleActions && styleItem(@"No Style") == 1 && styleItem(@"Reset") > 1 &&
              styleItem(@"Save") > styleItem(@"Reset") && styleItem(@"Info...") > styleItem(@"Save") &&
              ![styleActions.menu itemAtIndex:styleItem(@"Save")].enabled,
          "the styles: four segments, as the workflows', labelled for VoiceOver; their menu No Style, Reset, Save, Info");

    styleMenu(@"chasing");
    CHECK(wfBar.selectedSegment == 2 && quick.selectedRow == 1 && iniValue("mapOperatingStyle") == "chasing" && iniValue("mapGreyLine") == "1" &&
              styleShown() == "Chasing",
          "Chasing: DX Chase, Needed on its band, the grey line (%s)", values().c_str());
    CHECK(place() == where, "a style leaves the map where it was (%s, was %s)", place().c_str(), where.c_str());
    styleMenu(@"Info...");
    NSGridView *changes = nil;
    for (NSWindow *w in NSApp.windows)
        if (!changes) changes = (NSGridView *)viewWithIdentifier(w.contentView, @"map.operatingstyle.changes");
    bool workflowRow = false;
    for (NSInteger r = 1; changes && r < changes.numberOfRows; ++r)
        if ([((NSTextField *)[changes cellAtColumnIndex:0 rowIndex:r].contentView).stringValue isEqualToString:@"Workflow"] &&
            [((NSTextField *)[changes cellAtColumnIndex:2 rowIndex:r].contentView).stringValue isEqualToString:@"DX Chase"])
            workflowRow = true;
    CHECK(changes && changes.numberOfRows > 2 && workflowRow, "What Changed lists each setting, Workflow to DX Chase among them (%ld rows)",
          changes ? (long)changes.numberOfRows : -1L);
    snapshot(mapw, "map-style-chasing");
    if (changes) snapshot(changes.window, "map-style-changes");
    closePopovers();
    styleMenu(@"Restore Previous Layout");
    CHECK(values() == start && wfBar.selectedSegment == 1 && iniValue("mapOperatingStyle").empty(),
          "Restore Previous Layout: exactly as before (%s; was %s)", values().c_str(), start.c_str());

    styleMenu(@"chasing");  // again: as it was left
    NSButton *greyLine = findButton(mapw.contentView, @"Grey line");
    setBox(greyLine, false);
    pump(0.2);
    CHECK(iniValue("mapGreyLine") == "0" && styleShown() == "Chasing \u2022",
          "a change to Chasing marks it changed (%s)", styleShown().c_str());
    styleMenu(@"contest");
    CHECK(wfBar.selectedSegment == 1 && quick.selectedRow == 0 && iniValue("mapPalette") == "2" && iniValue("mapSpotLabels") == "1" &&
              iniValue("mapShowCq") == "1" && iniValue("mapDxcc") == "0" && iniValue("mapStyleChasingSaved") == "1",
          "Contest: Live, All spots, high contrast, spot labels and CQ zones; Chasing kept (%s)", values().c_str());
    styleMenu(@"chasing");
    CHECK(wfBar.selectedSegment == 2 && iniValue("mapGreyLine") == "0" && iniValue("mapPalette") == "0" &&
              styleShown() == "Chasing \u2022",
          "Chasing again as it was left: the grey line off (%s)", values().c_str());
    styleMenu(@"Reset");
    CHECK(iniValue("mapGreyLine") == "1" && styleShown() == "Chasing" && iniValue("mapStyleChasingSaved").empty(),
          "Reset Chasing: its defaults again (%s)", values().c_str());
    styleMenu(@"Restore Previous Layout");
    CHECK(iniValue("mapGreyLine") == "0", "Restore Previous Layout undoes Reset (grey line %s)", iniValue("mapGreyLine").c_str());
    std::string chasing = values();
    styleMenu(@"portable");
    CHECK(wfBar.selectedSegment == 0 && quick.selectedRow == 10 && iniValue("mapShowSpots") == "0" && iniValue("mapPalette") == "2" &&
              iniValue("mapTextSize") == "1" && iniValue("mapRings") == "1" && iniValue("mapContacts") == "1" && iniValue("mapGrid") == "0" &&
              place() == where,
          "Portable: History, Contacts, no spots or grid, high contrast, large text, rings; the map where it was (%s)", values().c_str());
    snapshot(mapw, "map-style-portable");
    styleMenu(@"Restore Previous Layout");
    CHECK(values() == chasing && iniValue("mapOperatingStyle") == "chasing", "Restore Previous Layout: Chasing exactly as it was (%s)", values().c_str());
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
    CHECK(iniValue("mapGreyLine") == "0" && styleShown() == "Chasing", "Reset: Chasing's saved defaults, the grey line off (%s)", iniValue("mapGreyLine").c_str());
    styleMenu(@"Info...");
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
    snapshot(mapw, "map-style-colour");
    setBox(greyLine, false);
    CHECK([infoTitle.stringValue isEqualToString:@"Chasing"] && yours && recommended, "Info: Chasing, its defaults yours, the recommended on offer");
    [recommended performClick:nil];
    pump(0.3);
    closePopovers();
    CHECK(iniValue("mapGreyLine") == "1" && iniValue("mapStyleChasingMine").empty() && styleShown() == "Chasing",
          "Use Recommended Defaults: yours forgotten, the grey line on again");
    styleMenu(@"No Style");

    // What a style keeps (criterion 6): the band chosen and what is chosen on the map. Contest
    // stops what moves by itself (criterion 7): the beacons, which take turns every 10 seconds.
    NSPopUpButton *bandMenu = findPopupWith(mapw.contentView, @"All bands");
    NSInteger band20 = bandMenu ? [bandMenu indexOfItemWithTitle:@"20m"] : -1;
    if (band20 > 0) {
        [bandMenu selectItemAtIndex:band20];
        [bandMenu sendAction:bandMenu.action to:bandMenu.target];
    }
    NSButton *beacons = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.beacons");
    styleMenu(@"social");
    {  // a contact chosen, from the list's Contacts (its first row), as a click on it would
        NSSegmentedControl *kinds = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        NSTableView *listed = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
        kinds.selectedSegment = 1;
        [kinds sendAction:kinds.action to:kinds.target];
        pump(0.2);
        if ([listed.dataSource numberOfRowsInTableView:listed] > 0) {
            [listed selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [listed.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:listed]];
        }
        pump(0.3);
    }
    NSTextField *chosenTitle = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title");
    NSString *chosenSocial = [chosenTitle.stringValue copy] ?: @"";
    styleMenu(@"portable");
    CHECK(band20 > 0 && bandMenu.indexOfSelectedItem == band20 && chosenSocial.length && [chosenTitle.stringValue isEqualToString:chosenSocial],
          "Social to Portable: the band (%s) and what is chosen (%s, was %s) stay", bandMenu.titleOfSelectedItem.UTF8String,
          chosenTitle.stringValue.UTF8String, chosenSocial.UTF8String);
    setBox(beacons, true);  // on in Portable: Contest turns them off
    std::string placed = place();
    styleMenu(@"contest");
    CHECK(iniValue("mapBeacons") == "0" && beacons.state == NSControlStateValueOff && bandMenu.indexOfSelectedItem == band20 && place() == placed &&
              [chosenTitle.stringValue isEqualToString:chosenSocial],
          "Contest: the beacons off, so nothing moves by itself; the band, what is chosen (%s) and the map's place (%s) kept",
          chosenTitle.stringValue.UTF8String, place().c_str());
    // VoiceOver (criterion 8): Info reads as words, each cell a label.
    styleMenu(@"Info...");
    NSGridView *said = nil;
    for (NSWindow *w in NSApp.windows)
        if (!said && w.visible) said = (NSGridView *)viewWithIdentifier(w.contentView, @"map.operatingstyle.changes");
    bool cellsSpoken = said && said.numberOfRows > 1;
    std::string unspoken;
    for (NSInteger r = 0; said && r < said.numberOfRows; ++r)
        for (NSInteger c = 0; c < said.numberOfColumns; ++c) {
            NSView *v = [said cellAtColumnIndex:c rowIndex:r].contentView;
            // AppKit gives a label's accessibility to its cell: static text, its value the words.
            if (![v isKindOfClass:NSTextField.class] || ![[((NSTextField *)v).cell accessibilityRole] isEqualToString:NSAccessibilityStaticTextRole] ||
                ![[v.accessibilityValue description] isEqualToString:((NSTextField *)v).stringValue] || !((NSTextField *)v).stringValue.length)
                cellsSpoken = false, unspoken += " " + std::to_string(r) + ":" + std::to_string(c) + "=" + v.accessibilityRole.UTF8String + "/" +
                                                     std::to_string(v.isAccessibilityElement) + "/" + [v.accessibilityValue description].UTF8String;
        }
    CHECK(cellsSpoken, "VoiceOver: What Changed reads as words, a label a cell (%ld rows;%s)", said ? (long)said.numberOfRows : -1L, unspoken.c_str());
    closePopovers();
    styleMenu(@"Restore Previous Layout");
    CHECK(iniValue("mapBeacons") == "1" && beacons.state == NSControlStateValueOn, "Restore Previous Layout: the beacons on again (%s, box %ld, style %s)",
          iniValue("mapBeacons").c_str(), (long)beacons.state, iniValue("mapOperatingStyle").c_str());
    setBox(beacons, false);
    [bandMenu selectItemAtIndex:0];
    [bandMenu sendAction:bandMenu.action to:bandMenu.target];

    // The keyboard and VoiceOver (criterion 8): the menu in the toolbar's Tab order, after the workflow as they show (K2: the workflows
    // lead, the styles centred; before K2 the styles came first); labelled, its value the style; each item named; What Changed in
    // words, each cell a label.
    [mapw recalculateKeyViewLoop];
    NSInteger styleAt = -1, workflowAt = -1, step = 0;
    NSView *loopStart = wfBar, *k = loopStart;
    do {
        if (k == styleBar || [k isDescendantOf:styleBar]) styleAt = styleAt < 0 ? step : styleAt;
        if (k == wfBar) workflowAt = step;
        k = k.nextKeyView;
        ++step;
    } while (k && k != loopStart && step < 5000);
    CHECK(workflowAt == 0 && styleAt > workflowAt && !styleBar.refusesFirstResponder,
          "the keyboard: the style menu in the toolbar's Tab order, after the workflow (%ld, %ld)", (long)styleAt, (long)workflowAt);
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
    CHECK([styleBar.accessibilityLabel isEqualToString:@"Operating style"] && spokenValue.length && [spokenValue hasPrefix:@(bare.c_str())] && named,
          "VoiceOver: the styles labelled (%s), their value the style (%s, shown %s), every segment and menu item named and explained",
          styleBar.accessibilityLabel.UTF8String, spokenValue.UTF8String, shown.c_str());
    styleMenu(@"No Style");

}

#pragma mark - Arrange Panels

void arrangePanels() {
    if (!styleBar) return;
    {  // Arrange Panels on: a style puts the console in its layout; Save keeps yours; Restore Previous Layout; the recommended again
        auto infoPanels = [&]() -> std::string {
            styleMenu(@"Info...");
            NSTextField *f = (NSTextField *)inPopover(@"map.operatingstyle.layout");
            std::string t = f ? f.stringValue.UTF8String : "";
            closePopovers();
            return t;
        };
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
        styleMenu(@"Arrange Panels");  // on again
        styleMenu(@"chasing");
        pump(0.5);
        NSWindow *console = windowTitled(@"Operating Console");
        NSWindow *spotsW = windowTitled(@"Activations & Spots"), *qsoW = qsoWindow();
        std::string chasingPanels = infoPanels();
        NSWindow *bulkLike = nil;
        for (NSWindow *w in NSApp.windows)
            if ([w isKindOfClass:NSPanel.class] && [w respondsToSelector:NSSelectorFromString(@"panelId")] && ![w valueForKey:@"panelId"]) bulkLike = w;
        CHECK(spotsW && ![spotsW isKindOfClass:NSPanel.class] && (spotsW.styleMask & NSWindowStyleMaskMiniaturizable) &&
                  (!bulkLike || ((NSPanel *)bulkLike).floatingPanel),
              "Activations & Spots: a normal window (its filters are typed in); the task windows stay floating panels");
        CHECK(console.visible && consoleOf(mapw) == console && consoleOf(spotsW) == console && consoleOf(qsoW) == console &&
                  chasingPanels == "Its panels: Chasing: the Map over the spots, New QSO and “Elmer” Operating Aids beside them",
              "Arrange Panels: Chasing opens the console with the Map over the spots and New QSO beside them (%s)", chasingPanels.c_str());
        chooseConsoleLayout(@"Map + Log");
        NSWindow *logW = windowTitled(@"Log Table");
        bool saveOn = [styleActions.menu itemAtIndex:styleItem(@"Save")].enabled;
        styleMenu(@"Save");
        std::string kept = iniValue("consoleStyleLayoutChasing"), ownPanels = infoPanels();
        CHECK(saveOn && consoleOf(logW) == console && kept.find("\"logtable\"") != std::string::npos && kept.find("\"spots\"") == std::string::npos &&
                  ownPanels == "Its panels: Yours, kept with Save",
              "Save with the panels moved: the console's arrangement kept as Chasing's own (%s)", ownPanels.c_str());
        {  // The console's Log Table button (D7: the Map's panel buttons are its toolbar's) closes its frame, and opens it again in its
           // place there, not as a window of its own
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
        styleMenu(@"social");
        pump(0.5);
        NSWindow *detailsW = windowTitled(@"QSO Details");
        bool social = consoleOf(detailsW) == console && consoleOf(logW) != console && consoleOf(mapw) == console;
        bool restored = styleMenu(@"Restore Previous Layout");
        pump(0.5);
        CHECK(social && restored && styleShown() == "Chasing" && consoleOf(logW) == console && consoleOf(detailsW) != console && consoleOf(mapw) == console,
              "Social arranges its panels (the Map, New QSO, QSO Details); Restore Previous Layout puts back Chasing and its own panels");
        styleMenu(@"Info...");
        if (NSButton *recommended = (NSButton *)inPopover(@"map.operatingstyle.recommended")) [recommended performClick:nil];
        pump(0.5);
        closePopovers();
        CHECK(iniValue("consoleStyleLayoutChasing").empty() && consoleOf(spotsW) == console && consoleOf(logW) != console &&
                  infoPanels() == "Its panels: Chasing: the Map over the spots, New QSO and “Elmer” Operating Aids beside them",
              "Use Recommended Defaults: Chasing's own panels forgotten, its built-in layout again");
        styleMenu(@"No Style");
        styleMenu(@"Arrange Panels");  // off, as the tests after expect
        [console performClose:nil];
        pump(0.3);
        run("Map & Explorer...");
        pump(0.3);
        CHECK(iniValue("stylesArrangePanels") == "0" && mapw.visible && !consoleOf(mapw) && styleShown().empty(),
              "No Style moves nothing; the console closed, the Map on its own again");
    }
    wfBar.selectedSegment = 1;  // Live, as the tests left it
    [wfBar sendAction:wfBar.action to:wfBar.target];
    pump(0.2);
}

#pragma mark - The panels in the toolbar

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
    NSArray *ids = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"NSToolbar Configuration map.window.toolbar"][@"TB Item Identifiers"];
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

// The toolbar's items with the frame row's Filters (n) after the styles, as the row has them.
static NSMutableArray<NSString *> *asRow(NSArray<NSString *> *ids) {
    NSMutableArray<NSString *> *out = [ids mutableCopy];
    NSUInteger at = [out indexOfObject:@"map.operatingstyle"];
    if (at != NSNotFound) [out insertObject:@"map.frame.filters" atIndex:at + 1];
    return out;
}

static std::string joined(NSArray<NSString *> *ids) { return ids ? [ids componentsJoinedByString:@" "].UTF8String : "none kept"; }

void toolbarPanels() {
    // The Map's own window's toolbar (K2, D8): three groups, its items in Apple's order (HIG Toolbars): the sidebar's button first, at
    // the leading edge, then the workflows; the operating styles in the middle; space weather and the bell (D11), Find, the list's
    // and the selected panel's buttons, More last at the trailing edge. No panel's button (the console's toolbar has them, K1); More
    // has their Panels menu.
    run("Map & Explorer...");
    pump(0.2);
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NSToolbarItem *i in mapw.toolbar.items)
        if (![i.itemIdentifier hasPrefix:@"NSToolbar"]) [order addObject:i.itemIdentifier];
    NSArray *want = @[ @"map.sidebar.toggle", @"map.workflow", @"map.operatingstyle", @"map.solar", @"map.bell", @"map.find", @"map.list.toggle",
                       @"map.selected.toggle", @"map.more" ];
    bool centred = false;
    if (@available(macOS 13.0, *)) centred = [mapw.toolbar.centeredItemIdentifiers isEqualToSet:[NSSet setWithObject:@"map.operatingstyle"]];
    std::string found;
    for (NSString *ident in @[ @"map.newqso", @"map.logtable", @"map.spotstable", @"map.contactmap", @"map.qsodetails" ])
        if (mapControl(ident)) found += std::string(" ") + ident.UTF8String;
    NSMenuItem *panels = moreItem(@"map.more.panels");
    CHECK([order isEqualToArray:want] && centred && found.empty() && panels.submenu.numberOfItems > 0,
          "the Map's toolbar: %s (the styles centred: %d); no panel's button in it:%s; More's Panels menu (%ld items)",
          [order componentsJoinedByString:@" "].UTF8String, centred, found.empty() ? " none" : found.c_str(), (long)panels.submenu.numberOfItems);

    // Narrowed, the items go into the overflow menu in the table's order, as they go from the frame's row: the styles first, then the
    // selected panel's and the list's buttons, Find and the workflows; space weather and the bell last (D11). What has gone at each
    // width is the start of that order.
    NSArray<NSString *> *goes = @[ @"Operating style", @"Selected", @"List", @"Search", @"Workflow", @"Space weather", @"Watch list alerts" ];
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
    run("Map & Explorer...");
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
    NSWindow *console = windowTitled(@"Operating Console");
    NSMutableArray<NSString *> *row = rowIds();
    NSView *frame = panelView(mapw);
    while (frame && ![NSStringFromClass(frame.class) isEqualToString:@"ADIFConsoleFrame"]) frame = frame.superview;
    NSPopUpButton *rowMore = (NSPopUpButton *)viewWithIdentifier(panelView(mapw), @"map.more");
    NSPopUpButton *frameMore = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
    auto symbolOf = [](NSPopUpButton *b) -> std::string {  // "... symbol = <name>>"
        NSString *d = b.itemArray.firstObject.image.description ?: @"";
        NSRange r = [d rangeOfString:@"symbol = "];
        return r.location == NSNotFound ? "none" : [[d substringFromIndex:NSMaxRange(r)] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@">"]].UTF8String;
    };
    CHECK(console && consoleOf(mapw) == console && [row isEqualToArray:asRow(less)],
          "the Map in a console frame: its row the toolbar's items in the toolbar's order, the bell taken out not among them (%s)",
          joined(row).c_str());
    CHECK(symbolOf(rowMore) == "chevron.down.circle" && symbolOf(frameMore) == "ellipsis.circle",
          "the Map's row in a frame: its More a chevron in a circle (%s), the frame's own menu ⋯ (%s)", symbolOf(rowMore).c_str(),
          symbolOf(frameMore).c_str());
    std::string consoleSheet = console ? exportSheet(console) : "no console";
    CHECK(consoleSheet.empty(), "Export PNG... from the Map in a console frame: its save panel a sheet on the Operating Console, gone "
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
    [console performClose:nil];
    pump(0.3);
    run("Map & Explorer...");
    pump(0.5);
    NSArray<NSString *> *back = toolbarIds(mapw.toolbar.items), *keptAfter = keptIds();
    CHECK(reset && [rowAfter isEqualToArray:asRow(want)] && [back isEqualToArray:want] && mapControl(@"map.bell").window == mapw &&
              (!keptAfter || [keptAfter isEqualToArray:want]),
          "Map Display's Reset to Defaults puts the bell back: in the frame's row at once (%s), and in the toolbar (%s); kept: %s",
          joined(rowAfter).c_str(), joined(back).c_str(), joined(keptAfter).c_str());
}

}  // namespace interactivemap
