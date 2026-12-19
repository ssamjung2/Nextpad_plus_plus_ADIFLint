// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks of Map Detail: Settings' Reference Data cuts a region out of the made-up build (its size checked,
// downloaded, kept as a card), and the Map draws it past 1,024x, from tiles for the view: the lake in the sea's colour, buildings
// apart from the land; offline, nothing is asked for; Remove deletes it.
//
// Never:    the network: the build's index and tiles come from the lookup fixtures' mapdetail folder (ADIFLINT_FAKE_LOOKUP_DIR).

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

void zoomMap(double factor) {
    SEL sel = NSSelectorFromString(@"zoomBy:");
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
    inv.target = mapView;
    inv.selector = sel;
    [inv setArgument:&factor atIndex:2];
    [inv invoke];
}

#pragma mark - Map Detail

void mapDetail() {
    menuAction(programsMenu, @"IOTA (islands)");
    pick(colour, @"Colour by confirmation");
    setBox(linesBox, false);

    auto mapZoom = [&]() { return [[mapView valueForKey:@"zoom"] doubleValue]; };
    auto osmShown = [&]() {
        mapImage();  // draws it
        return (bool)[[mapView valueForKey:@"osmDrawn"] boolValue];
    };
    {
        pick(proj, @"Equirectangular");
        [findButton(mapw.contentView, @"World") performClick:nil];
        run("Settings...");
        NSWindow *setw = settingsWindow();
        openSettingsGroup(setw, @"settings.mapdetail");  // its regions' parts shown, as Manage... shows them
        NSPopUpButton *region = (NSPopUpButton *)viewWithIdentifier(setw.contentView, @"settings.mapdetail.region");
        NSSegmentedControl *level = (NSSegmentedControl *)viewWithIdentifier(setw.contentView, @"settings.mapdetail.level");
        NSView *regionCards = viewWithIdentifier(setw.contentView, @"settings.mapdetail.regions");
        NSTextField *detailStatus = (NSTextField *)viewWithIdentifier(setw.contentView, @"settings.mapdetail.status");
        NSView *section = viewWithIdentifier(setw.contentView, @"settings.mapdetail");
        auto waitFor = [&](NSString *text) {
            waitUntil([&] { return [detailStatus.stringValue containsString:text]; }, 40);
            return (bool)[detailStatus.stringValue containsString:text];
        };
        NSInteger wi = [region indexOfItemWithRepresentedObject:@"state:WI"];
        CHECK(region && wi >= 0 && [[region itemAtIndex:wi].title isEqualToString:@"Wisconsin (US)"] && level.segmentCount == 3 &&
                  [region indexOfItemWithRepresentedObject:@"country:Italy"] > wi &&
                  [labelContaining(regionCards, @"None downloaded yet.") containsString:@"None"],
              "Map Detail: states, then countries; three levels; nothing downloaded yet");
        [region selectItemAtIndex:wi];
        level.selectedSegment = 2;  // Detailed: zoom 15, streets and buildings
        [findButton(section, @"Check Size") performClick:nil];
        CHECK(waitFor(@"Press Download") && [detailStatus.stringValue hasPrefix:@"Wisconsin, Streets and buildings (zoom 15): "] &&
                  [detailStatus.stringValue containsString:@"build of 2026-10-18"] && findButton(section, @"Download").enabled,
              "Check Size reads the newest build's index: %s", detailStatus.stringValue.UTF8String);
        [findButton(section, @"Download") performClick:nil];
        CHECK(waitFor(@"Downloaded Wisconsin"), "Download: %s", detailStatus.stringValue.UTF8String);
        NSString *kept = [tmp stringByAppendingPathComponent:@"maps/Wisconsin z15 20261018.pmtiles"];
        CHECK([[NSFileManager defaultManager] fileExistsAtPath:kept] && labelContaining(regionCards, @"Wisconsin") != nil &&
                  labelContaining(regionCards, @"Detailed: streets and buildings") != nil,
              "the region kept in the settings folder's maps (a card in Map Detail)");
        CHECK(setw, "Settings opens, at Map Detail");  // the block below runs only if it did: its checks fail, not pass by not running
        if (setw) {
            openSettingsGroup(setw, @"settings.mapdetail");
            [section scrollRectToVisible:section.bounds];
            [setw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(setw.contentView) == 0, "Settings with Map Detail does not overlap (%d)", overlaps(setw.contentView));
            snapshot(setw, "settings-map-detail");
        }
        doneWithSettings();

        // The Map: Testville's lake, park, buildings and streets; past 1,024x where the detail is.
        showBox(-89.395, 43.066, -89.372, 43.079);
        zoomMap(16);
        bool z11 = osmShown() && mapZoom() <= 1024;  // a town's worth: zoom 10 or 11 tiles
        NSColor *sea = colourAt(mapImage(), pointFor(-89.46, 43.072));  // the tile's water, outside the made-up land
        zoomMap(16);
        NSBitmapImageRep *img = mapImage();
        NSColor *lake = colourAt(img, pointFor(-89.395, 43.077)), *building = colourAt(img, pointFor(-89.37875, 43.07175)),
                *land = colourAt(img, pointFor(-89.3735, 43.0775));
        int tileZoom = [[mapView valueForKey:@"osmZoom"] intValue];
        CHECK(z11 && osmShown() && mapZoom() > 1024 && colourGap(lake, sea) < 0.03 && colourGap(building, land) > 0.04,
              "Map Detail drawn (zoom %.0f): the lake in the sea's colour (%.3f apart), a building apart from the land (%.3f)", mapZoom(),
              colourGap(lake, sea), colourGap(building, land));
        // The tiles for the view, not for a box whole degrees wider (which would take in hundreds of tiles and fall back to zoom 10).
        CHECK(tileZoom >= (int)std::floor(std::log2(mapZoom())) - 1, "Map Detail at %.0fx draws zoom %d tiles", mapZoom(), tileZoom);
        snapshot(mapw, "map-detail");
        [findButton(mapw.contentView, @"World") performClick:nil];
        CHECK(!osmShown(), "the whole world: the base map only");

        // Offline: no check; then Remove.
        run("Settings...");
        runItem("Offline Mode");
        [findButton(section, @"Check Size") performClick:nil];
        CHECK(waitFor(@"Offline mode is on"), "offline: Map Detail asks for nothing: %s", detailStatus.stringValue.UTF8String);
        runItem("Offline Mode");
        [findButton(regionCards, @"Remove") performClick:nil];
        CHECK(![[NSFileManager defaultManager] fileExistsAtPath:kept] &&
                  [labelContaining(regionCards, @"None downloaded yet.") containsString:@"None"] &&
                  [detailStatus.stringValue isEqualToString:@"Removed."],
              "Remove deletes the region: %s", detailStatus.stringValue.UTF8String);
        showBox(-89.395, 43.066, -89.372, 43.079);
        CHECK(!osmShown() && mapZoom() <= 1024, "without it, the base map and 1,024x at most");
        [findButton(mapw.contentView, @"World") performClick:nil];
        doneWithSettings();
    }
}

}  // namespace interactivemap
