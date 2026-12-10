// SPDX-License-Identifier: GPL-3.0-or-later

// Map Display's checks (Settings' page, opened by the Map's More menu, its Map Display...): the item's title; Settings
// shown at the page and put back as it was; the Map following the page live; Reset to Defaults, the headings following at once; the
// cards' old memory (mapStyleGroupsOpen, a stored key) never written.
//
// Needs:    the Map open (InteractiveMap's opening), and for the Map following the page, its drawing checks before.

#import "Harness.h"
#import "Parts.h"

namespace mapdisplay {

using namespace interactivemap;

#pragma mark - The Map's Map Display...

void button() {
    // The Map's own window's More menu opens Settings' Map Display page (decision 8; D9: More, not a button in the toolbar): its item
    // titled as the page, with the identifier the header's button had (map.display.open; before that map.style.open, which no view
    // has now). A menu item has no tooltip or symbol of its own: the button's are gone with it.
    NSMenuItem *item = moreItem(@"map.display.open");
    CHECK([item.title isEqualToString:@"Map Display..."] && !mapControl(@"map.display.open") && !mapControl(@"map.style.open"),
          "the Map's More: Map Display... (%s), no button for it in the Map's window", item.title.UTF8String ?: "none");
    // More's item shows Settings at Map Display (settingsAtMapDisplay): first with Settings closed (made, at another page); then open at
    // Station, with a callsign typed there and not saved, which it keeps. Each time Settings put back as it was.
    {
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

void live() {  // The Map to Map Display, live: with the page open, and never opened again, a palette chosen in the Map's sidebar, its Grey line
   // box, its Lines and Night Mode (the command, then General's switch) each show on the page at once. Each put back after.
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
    // again); the cards' old memory never written by the page's visits, its search or Reset.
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
    // Map Display's groups are always open: the cards' old memory, mapStyleGroupsOpen, never written in all the run's visits to the
    // page, its search and Reset (reserved).
    CHECK(mapDisplayGroupsOpen(tmp).empty(), "Map Display: mapStyleGroupsOpen never written through the run ('%s')", mapDisplayGroupsOpen(tmp).c_str());
}

}  // namespace mapdisplay
