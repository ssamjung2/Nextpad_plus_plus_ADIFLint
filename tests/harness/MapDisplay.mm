// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Map Display's checks (Settings' page): opened from the Map's More menu, its item's title, and Settings shown at the page and put
// back as it was; the page following the Map's sidebar and Night Mode live; Reset to Defaults, the headings following at once; and
// mapStyleGroupsOpen (where 1.10.0 and earlier kept Map Appearance's open cards) never written.
//
// Needs:    the Map open (InteractiveMap's opening); for the page following the Map, its Lines box found and on (InteractiveMap's drawing).

#import "Harness.h"
#import "Parts.h"

namespace mapdisplay {

using namespace interactivemap;

#pragma mark - Map Display from the More menu

void button() {
    // The Map's own window's More menu opens Settings' Map Display page: its item titled as the page (map.display.open). No control in
    // the Map's window has that identifier, nor map.style.open (an earlier version's button). A menu item has no tooltip or symbol, so
    // none is checked.
    NSMenuItem *item = moreItem(@"map.display.open");
    CHECK([item.title isEqualToString:@"Map Display…"] && !mapControl(@"map.display.open") && !mapControl(@"map.style.open"),
          "the Map's More: Map Display... (%s), no button for it in the Map's window", item.title.UTF8String ?: "none");
    // More's item shows Settings at Map Display (settingsAtMapDisplay): first with Settings closed (made, at another page); then open at
    // Station, with a callsign typed there and not saved, which it keeps. Each time Settings put back as it was.
    {
        if (!settingsWindow()) run("Settings..."), doneWithSettings();  // made, and closed
        auto atMapDisplay = [&](std::string *said) { return settingsAtMapDisplay(said); };
        NSString *pageWas = settingsPageShown();
        bool closedBefore = settingsWindow() && !settingsWindow().visible && pageWas && ![pageWas isEqualToString:@"map-display"];
        watchFront();
        chooseMore(@"map.display.open");
        std::string said;
        bool opened = atMapDisplay(&said);
        showSettingsPage(pageWas);
        doneWithSettings();
        CHECK(closedBefore && opened && [settingsPageShown() isEqualToString:pageWas],
              "Map Display...: Settings, closed at %s, shown at Map Display (%s)", pageWas.UTF8String, said.c_str());
        [settingsWindow() makeKeyAndOrderFront:nil];
        showSettingsPage(@"station");
        NSTextField *call = (NSTextField *)viewWithIdentifier(settingsWindow().contentView, @"settings.station.call");
        NSString *callWas = call.stringValue;
        call.stringValue = @"N0CALL";
        watchFront();
        chooseMore(@"map.display.open");
        std::string switched;
        bool fromStation = atMapDisplay(&switched);
        showSettingsPage(@"station");
        bool kept = [call.stringValue isEqualToString:@"N0CALL"];
        call.stringValue = callWas;
        showSettingsPage(pageWas);
        doneWithSettings();
        CHECK(call && fromStation && kept, "Map Display...: Settings, open at Station, switched to Map Display (%s); Station's callsign typed kept",
              switched.c_str());
    }
}

#pragma mark - The Map following the page live

void live() {
    // With the page open, and not opened again: a palette chosen in the Map's sidebar, its Grey line box, its Lines box and Night Mode
    // (the command, then General's switch) each show on the page at once. Each is put back after.
    NSView *page = mapDisplayPage();
    auto control = [&](NSString *name) {
        return page ? (NSControl *)viewWithIdentifier(page, [@"settings.mapdisplay." stringByAppendingString:name]) : nil;
    };
    NSPopUpButton *palette = (NSPopUpButton *)control(@"palette");
    NSSwitch *grey = (NSSwitch *)control(@"greyline");
    NSView *nightNote = control(@"nightnote");
    NSSegmentedControl *bar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
    NSButton *sideGrey = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.greyline");
    NSInteger paletteWas = bar.selectedSegment, other = paletteWas == 2 ? 1 : 2;
    bar.selectedSegment = other;
    [bar sendAction:bar.action to:bar.target];
    bool paletteFollows = palette.indexOfSelectedItem == other;
    NSString *colours = groupSummary(page, @"colours");  // the Colours group's heading: the palette chosen in the sidebar
    std::string summedOther;
    bool summaryFollows = [colours isEqualToString:[palette itemTitleAtIndex:other]] && groupsSaid(page, &summedOther);
    bar.selectedSegment = paletteWas;
    [bar sendAction:bar.action to:bar.target];
    paletteFollows &= palette.indexOfSelectedItem == paletteWas;
    NSString *coloursBack = groupSummary(page, @"colours");
    std::string summedBack;
    summaryFollows &= [coloursBack isEqualToString:[palette itemTitleAtIndex:paletteWas]] && groupsSaid(page, &summedBack);
    CHECK(page && summaryFollows, "Map Display's Colours heading follows the sidebar's palette bar, the page open (%s, then %s; %s)",
          colours.UTF8String ?: "(none)", coloursBack.UTF8String ?: "(none)", summedBack.c_str());
    bool greyWas = sideGrey.state == NSControlStateValueOn;
    setBox(sideGrey, !greyWas);
    bool greyFollows = (grey.state == NSControlStateValueOn) == !greyWas;
    setBox(sideGrey, greyWas);
    greyFollows &= (grey.state == NSControlStateValueOn) == greyWas;
    auto linesUsable = [&]() { return control(@"line").enabled && control(@"width").enabled && control(@"strength").enabled; };
    bool linesWere = linesBox.state == NSControlStateValueOn;
    setBox(linesBox, false);
    bool linesOff = !linesUsable();
    setBox(linesBox, true);
    bool linesOn = linesUsable();
    setBox(linesBox, linesWere);
    run("Night Mode");
    pump(0.1);
    bool nightSet = !palette.enabled && !nightNote.hidden;
    run("Night Mode");
    pump(0.1);
    bool nightUnset = palette.enabled && nightNote.hidden;
    showSettingsPage(@"general");  // then its switch: Settings makes a page when first shown, so it may not be there before
    NSSwitch *night = (NSSwitch *)viewWithIdentifier(mapDisplayWindow().contentView, @"settings.night.switch");
    night.state = NSControlStateValueOn;
    [night sendAction:night.action to:night.target];
    showSettingsPage(@"map-display");
    bool prefsSet = !palette.enabled && !nightNote.hidden;
    showSettingsPage(@"general");
    night.state = NSControlStateValueOff;
    [night sendAction:night.action to:night.target];
    showSettingsPage(@"map-display");
    bool prefsUnset = palette.enabled && nightNote.hidden;
    CHECK(page && paletteFollows && greyFollows && linesWere && linesOff && linesOn && nightSet && nightUnset && night && prefsSet &&
              prefsUnset,
          "Map Display follows the Map live: the sidebar's palette (%d) and Grey line (%d), Lines (%d %d), Night Mode from its command (%d %d) "
          "and from General (%d %d)",
          paletteFollows, greyFollows, linesOff, linesOn, nightSet, nightUnset, prefsSet, prefsUnset);
}

#pragma mark - Reset to Defaults

void defaults() {
    // Back to the defaults for any later run with this config. The page's headings follow at once, with the page as it is (not opened
    // again); mapStyleGroupsOpen is never written by the page's visits, its search or Reset.
    NSView *resetPage = mapDisplayPage();
    [(NSButton *)viewWithIdentifier(resetPage, @"settings.mapdisplay.reset") performClick:nil];
    {
        std::string said;
        bool summed = groupsSaid(resetPage, &said);
        CHECK(summed && [groupSummary(resetPage, @"colours") isEqualToString:@"Standard"] &&
                  [groupSummary(resetPage, @"lines") isEqualToString:@"Solid · Medium · Medium"] && mapDisplayGroupsOpen(tmp).empty(),
              "Map Display → Reset to Defaults: each group's heading its popups' defaults at once (%s); mapStyleGroupsOpen never written ('%s')",
              said.c_str(), mapDisplayGroupsOpen(tmp).c_str());
    }
    CHECK([((NSPopUpButton *)mapDisplayControl(@"palette")).titleOfSelectedItem isEqualToString:@"Standard"] &&
              ((NSSwitch *)mapDisplayControl(@"rings")).state == NSControlStateValueOff &&
              [((NSPopUpButton *)mapDisplayControl(@"line")).titleOfSelectedItem isEqualToString:@"Solid"] &&
              [((NSPopUpButton *)mapDisplayControl(@"width")).titleOfSelectedItem isEqualToString:@"Medium"],
          "Style Options → Reset to Defaults");
    closeMapDisplay();
}

#pragma mark - Never written

void neverWritten() {
    // A retired key: no visit to the page in the whole run, nor its search or Reset, writes it.
    CHECK(mapDisplayGroupsOpen(tmp).empty(), "Map Display: mapStyleGroupsOpen never written through the run ('%s')",
          mapDisplayGroupsOpen(tmp).c_str());
}

}  // namespace mapdisplay
