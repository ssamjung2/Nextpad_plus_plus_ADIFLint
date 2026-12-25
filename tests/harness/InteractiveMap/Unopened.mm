// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks with the Map never opened: what the other panels ask of the Map's spots (Services/Opportunities),
// Operating Aids' Hunting among them, each answered as a Map with no spots, the Map never made; Settings' Map Display before the Map;
// and keys earlier versions stored, read as they should be.
//
// Modes:    the unopened mode alone (ADIFLINT_TEST_UNOPENED_MAP, the test host_harness_unopened_map), its ini seeded first (seedIni).

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

void seedIni() {  // its checks: keys earlier versions stored, before the plugin reads its settings: the Chasing style chosen
    // (mapOperatingStyle; the styles are gone: read once into the hunt, the POTA workflow's hunt then in its place); Map Appearance's
    // open cards (mapStyleGroupsOpen, kept by 1.10.0 and earlier; no code reads it, as Map Display's groups are always open); Operating
    // Aids' layout from before the list, cards and status display (minimal: read as the list, the line kept until another is chosen);
    // the spotters hidden, as mapSpotters (the key versions before 1.4.0 stored) said (0): Spotters' choice never made, read from it;
    // and the console's layout as 1.7 and earlier kept it (layoutPreset), an index past the nine standard layouts they had (a
    // hand-edited file); and the Map's four workflows as 1.10 kept them: POTA in force (mapWorkflow=3, its values the keys'), DX Chase
    // kept apart (mapWf2…), each to be read once into On the Air
    NSString *ini = @"mapOperatingStyle=chasing\nmapStyleGroupsOpen=colours,sun\naidsLayout=minimal\nmapSpotters=0\nlayoutPreset=10\n"
                    @"mapWorkflow=3\nmapQuickView=6\nmapShowPota=1\nmapWf2Saved=1\nmapWf2mapQuickView=1\nmapWf2mapGreyLine=1\n";
    [ini writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

#pragma mark - Unopened

void unopened() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/sample.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    auto mapMade = [&]() { return windowIdentified(@"map.window") != nil; };
    auto showPanel = [&](NSString *ident) {  // a panel from the Panels menu
        NSMenuItem *show = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:ident]) show = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
        pump(0.3);
        return show != nil;
    };
    CHECK(!mapMade(), "Unopened Map: the Interactive Map not made at the start");
    {  // The four workflows read once into two: POTA in force On the Air with the hunt its Quick View (POTA activators) asked for,
       // POTA ticked (the Chasing style read first, then put aside); DX Chase and POTA each a Quick View of your own under On the Air,
       // named for it, with its hunt; nothing of the old workflows or the style left to read again.
        const std::string views = iniValue("mapUserViews");
        CHECK(iniValue("mapWorkflow") == "1" && iniValue("mapQuickView") == "0" && iniValue("mapWf2Saved").empty() &&
                  iniValue("huntTicks") == "POTA" && iniValue("huntNeeded") == "all" && iniValue("mapOperatingStyle").empty() &&
                  views.find("\"DX Chase\"") != std::string::npos && views.find("\"POTA\"") != std::string::npos &&
                  views.find("\"hunt\"") != std::string::npos && views.find("\"wf\":2") == std::string::npos &&
                  views.find("\"wf\":3") == std::string::npos,
              "Unopened Map: an earlier version's POTA in force and DX Chase kept: On the Air hunting POTA (workflow %s, Quick View %s, "
              "hunt %s, %s), each a Quick View of your own (%s)",
              iniValue("mapWorkflow").c_str(), iniValue("mapQuickView").c_str(), iniValue("huntTicks").c_str(),
              iniValue("huntNeeded").c_str(), views.c_str());
    }

    // The console's layout as 1.7 and earlier kept it, an index past the standard layouts (layoutPreset=10): Layout Options
    // ticks the layout whose panels it ticks: the one the last layout an index named (Map + Log) opens in, Map Focus, not one for the
    // built-in layout at that place.
    {
        NSMenu *options = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.standard"]) options = m;
                if (mi.submenu && !options) seek(mi.submenu);
            }
        };
        seek(pluginMenu);
        [options.delegate menuNeedsUpdate:options];
        std::string ticked;
        std::set<std::string> panels;
        for (NSMenuItem *mi in options.itemArray) {
            if (mi.state != NSControlStateValueOn) continue;
            if (mi.action == NSSelectorFromString(@"presetChosen:")) ticked += std::string(ticked.empty() ? "" : ", ") + mi.title.UTF8String;
            if (mi.action == NSSelectorFromString(@"frameToggled:")) panels.insert([mi.representedObject UTF8String] ?: "");
        }
        std::string shown;
        for (const std::string &p : panels) shown += " " + p;
        CHECK(ticked == "Map Focus" && panels == std::set<std::string>({"map", "newqso"}),
              "Unopened Map: an old layoutPreset past the layouts it named: Layout Options ticks the layout whose panels it ticks "
              "(ticked '%s'; panels%s)", ticked.c_str(), shown.c_str());
    }

    // New QSO from its toolbar button: Operating Aids (Hunting, as a spot used would choose) ask the Map for the opportunities at once,
    // for no call.
    operatingaids::activity(@"hunting");
    notify(NPPN_TBMODIFICATION);
    FuncItem *newQso = nullptr;
    for (const auto &t : H.toolbar)
        for (int i = 0; i < n; ++i)
            if (t.second == "toolbar-newqso.png" && (uintptr_t)items[i]._cmdID == t.first) newQso = &items[i];
    if (newQso && newQso->_pFunc) newQso->_pFunc();
    pump(0.3);
    NSWindow *qw = qsoWindow();
    CHECK(newQso && qw && qw.visible, "Unopened Map: New QSO opened from its toolbar button, for Hunting");

    // Operating Aids in their panel; a call with no grid (and none from a lookup) typed in New QSO.
    bool aidsItem = showPanel(@"org.nextpad.adiflint.panels.aids");
    NSWindow *pw = windowIdentified(@"aids.window");
    auto text = [&](NSString *ident) {
        NSControl *c = pw ? (NSControl *)viewWithIdentifier(pw.contentView, ident) : nil;
        return std::string((c ? c.stringValue : @"").UTF8String);
    };
    auto rowsSaid = [&]() {
        std::string all;
        for (int k = 0; k < 40; ++k)
            if (NSView *v = pw ? viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.row.%d", k]) : nil)
                all += std::string(all.empty() ? "" : " | ") + ((NSTextField *)v).stringValue.UTF8String;
        return all;
    };
    auto nextLinks = [&]() {
        int links = 0;
        for (int k = 0; k < 40; ++k)
            if (pw && viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.next.%d", k])) ++links;
        return links;
    };
    auto typeCall = [&](NSString *call) {  // and the aids are for it: they follow a call once it has settled
        NSTextField *f = qsoControl(qw, @"CALL");
        f.stringValue = call;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        waitUntil([&] { return rowsSaid().find(std::string("with ") + call.UTF8String) != std::string::npos; });
        pump(0.2);
    };
    const std::string none = "No opportunities: On the Air shows the spots, with the Spots layer on";
    std::string empty = rowsSaid();
    CHECK(aidsItem && pw && pw.visible && text(@"aids.title") == "Operating Aids" && empty.find(none) != std::string::npos &&
              nextLinks() == 0,
          "Unopened Map: the Aids for no call say a Map with no spots' line, with no Next (%s: %s)", text(@"aids.title").c_str(), empty.c_str());
    typeCall(@"JA1XYZ");
    std::string typed = rowsSaid();
    CHECK(qsoControl(qw, @"GRIDSQUARE").stringValue.length == 0 && typed.find(none) != std::string::npos && nextLinks() == 0 &&
              typed.find("Opportunity ") == std::string::npos && typed.find("is spotted") == std::string::npos,
          "Unopened Map: the Aids for JA1XYZ (no grid): not spotted, the same line, no Next (%s)", typed.c_str());

    // Next, as the Aids' Next link sends it (they show none here): nothing to choose, the Aids as they were.
    NSView *aidsView = pw ? viewWithIdentifier(pw.contentView, @"aids") : nil;  // an ADIFAidsView: its links call its onAid
    void (^onAid)(NSString *, NSInteger) = [aidsView respondsToSelector:NSSelectorFromString(@"onAid")] ? [aidsView valueForKey:@"onAid"] : nil;
    if (onAid) onAid(@"next", 0);
    pump(0.3);
    CHECK(onAid && rowsSaid() == typed && !mapMade(), "Unopened Map: Next chooses nothing, the Aids as they were, the Map not opened (%s)",
          rowsSaid().c_str());
    {  // The layout seeded from before the three layouts (aidsLayout=minimal): the Aids as the list, Prompt Style's List ticked; the
       // line kept as it was
        NSMenu *look = nil;
        for (NSMenuItem *mi in aidsView.menu.itemArray)
            if ([mi.title isEqualToString:@"Prompt Style"]) look = mi.submenu;
        std::string ticked;
        for (NSMenuItem *mi in look.itemArray)
            if (mi.state == NSControlStateValueOn) ticked += std::string(ticked.empty() ? "" : ", ") + mi.title.UTF8String;
        std::function<int(NSView *)> cards = [&](NSView *v) {
            int n = 0;
            for (NSView *k in v.subviews) n += [NSStringFromClass(k.class) isEqualToString:@"ADIFAidCard"] + cards(k);
            return n;
        };
        CHECK(look && ticked == "List, System, Plain" && ((NSStackView *)aidsView).edgeInsets.top == 0 && cards(aidsView) == 0 &&
                  viewWithIdentifier(pw.contentView, @"aids.row.0") && iniValue("aidsLayout") == "minimal",
              "Unopened Map: Operating Aids' layout saved as minimal opens as the list (Prompt Style's ticks: %s), the line kept as it was (%s)",
              ticked.c_str(), iniValue("aidsLayout").c_str());
    }

    // The Static Map, Spot Info on: the contact placed by its country (no spot places it), no spot card.
    bool staticItem = showPanel(@"org.nextpad.adiflint.panels.contactmap");
    NSWindow *cm = windowTitled(@"Static Map");
    NSButton *spotInfo = cm ? (NSButton *)viewWithIdentifier(cm.contentView, @"contactmap.spotinfo") : nil;
    [cm setContentSize:NSMakeSize(520, 340)];
    [cm.contentView display];  // drawn: where the spot places the call asked, and its Spot Info
    NSString *caption = cm.contentView.toolTip ?: @"";
    CHECK(staticItem && cm.visible && spotInfo.state == NSControlStateValueOn && [caption hasPrefix:@"Approximate home location: "],
          "Unopened Map: the Static Map with Spot Info on places JA1XYZ by its country (%s)", caption.UTF8String);
    [cm performClose:nil];
    pump(0.2);

    // Logged: the Map's turn after a QSO (Hunting's next opportunity) has no Map to turn; the Aids again for the cleared call.
    qsoControl(qw, @"FREQ").stringValue = @"14.025";
    qsoControl(qw, @"MODE").stringValue = @"CW";
    [findButton(qw.contentView, @"Log QSO") performClick:nil];
    pump(0.8);
    CHECK(H.doc.find("<CALL:6>JA1XYZ ") != std::string::npos && rowsSaid().find(none) != std::string::npos && !mapMade(),
          "Unopened Map: JA1XYZ logged in Hunting; the Aids say the same line; the Map never made (%s)", rowsSaid().c_str());
    [qw orderOut:nil];
    operatingaids::activity(nil);

    // Settings' Map Display before the Map was ever made: its page shows, a palette chosen there is kept, nothing of the Map made, and
    // the distance rings can't be chosen yet (the Map's home is found as it opens). The palette put back.
    run("Settings...");
    pump(0.2);
    showSettingsPage(@"map-display");
    NSView *display = settingsWindow() ? viewWithIdentifier(settingsWindow().contentView, @"settings.page.map-display") : nil;
    NSPopUpButton *palette = (NSPopUpButton *)viewWithIdentifier(display, @"settings.mapdisplay.palette");
    NSSwitch *rings = (NSSwitch *)viewWithIdentifier(display, @"settings.mapdisplay.rings");
    [palette selectItemWithTitle:@"High contrast"];
    [palette sendAction:palette.action to:palette.target];
    NSString *ini = @(::ini().c_str());
    CHECK(display && !display.hidden && palette.enabled && [ini containsString:@"mapPalette=2\n"] && rings && !rings.enabled && !mapMade(),
          "Unopened Map: Settings' Map Display shows, a palette chosen is kept, the rings unavailable (no home yet), the Map never made");
    [palette selectItemWithTitle:@"Standard"];
    [palette sendAction:palette.action to:palette.target];
    // Spotters never chosen: as mapSpotters says, read when the popup shows, as the Map reads it as it draws: Hidden, as seeded.
    // Reset to Defaults takes mapSpotters away too: the page, not made again, shows Markers, what the Map would then draw. And the
    // Map's toolbar arrangement AppKit kept (here host_harness's defaults), with no Map to hold it, goes.
    NSPopUpButton *spotters = (NSPopUpButton *)viewWithIdentifier(display, @"settings.mapdisplay.spotters");
    std::string seeded = spotters.titleOfSelectedItem.UTF8String ?: "none";
    NSString *const toolbarKey = @"NSToolbar Configuration map.window.toolbar";
    [NSUserDefaults.standardUserDefaults setObject:@{@"TB Item Identifiers" : @[ @"map.sidebar.toggle", @"map.more" ]} forKey:toolbarKey];
    NSButton *reset = (NSButton *)viewWithIdentifier(display, @"settings.mapdisplay.reset");
    [reset performClick:nil];
    pump(0.3);
    std::string afterReset = spotters.titleOfSelectedItem.UTF8String ?: "none";
    CHECK(seeded == "Hidden" && afterReset == "Markers" && iniValue("mapSpotters").empty() && iniValue("mapSpotterStyle").empty() &&
              viewWithIdentifier(settingsWindow().contentView, @"settings.mapdisplay.spotters") == spotters &&
              ![NSUserDefaults.standardUserDefaults objectForKey:toolbarKey] && !mapMade(),
          "Unopened Map: Map Display's Spotters, never chosen, as mapSpotters says when it shows (%s); after Reset to Defaults, on the same "
          "page, Markers (%s); the Map's kept toolbar arrangement gone, the Map never made",
          seeded.c_str(), afterReset.c_str());
    [NSUserDefaults.standardUserDefaults removeObjectForKey:toolbarKey];
    doneWithSettings();
    // mapStyleGroupsOpen, seeded before the plugin started, kept as it was: no code reads or writes it (Map Display's groups are
    // always open).
    CHECK(mapDisplayGroupsOpen(tmp) == "colours,sun",
          "Unopened Map: Map Display visited, a palette chosen and put back: mapStyleGroupsOpen as seeded (%s)", mapDisplayGroupsOpen(tmp).c_str());
}

}  // namespace interactivemap
