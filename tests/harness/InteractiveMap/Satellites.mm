// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's satellites: their data fetched and kept, the markers moving each second in a layer of their own, one chosen
// (its facts, footprint, track and section of the legend), the globe zoomed out with the satellites in orbit and turned with it, and Offline Mode.
//
// Never:    the network: the fixtures (lookup/satellites) hold six of CelesTrak's amateur group with their drag set to 0, so that
//           they are placed on any date, and made-up transmitters; AO-85 has none that is heard.

#import "Harness.h"
#import "Parts.h"

#include <cmath>
#include <ctime>
#include <map>
#include <sstream>
#include <string>

namespace interactivemap {

namespace {

struct Seen {
    long long catalog = 0;
    std::string name, how;  // how it is seen: "here", "behind", "edge", "no"
    double lon = 0, lat = 0, height = 0, x = 0, y = 0;
    int track = 0;  // its track's points, 0 none drawn
    double off = -1;  // how far its track passes from it in the view
    unsigned kind = 0;  // 1 FM, 2 linear, 4 digital, 8 APRS
};

// The satellites as the Map draws them, by name.
std::map<std::string, Seen> shown() {
    std::map<std::string, Seen> out;
    SEL sel = NSSelectorFromString(@"satellitesForTests");
    if (![mapView respondsToSelector:sel]) return out;
    NSString *all = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, sel);
    for (NSString *line in [all componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
        if (f.count < 9) continue;
        Seen s;
        s.catalog = f[0].longLongValue, s.name = f[1].UTF8String, s.lon = f[2].doubleValue, s.lat = f[3].doubleValue, s.height = f[4].doubleValue;
        s.how = f[5].UTF8String, s.x = f[6].doubleValue, s.y = f[7].doubleValue, s.track = f[8].intValue;
        if (f.count > 9) s.kind = (unsigned)f[9].intValue;
        if (f.count > 11) s.off = f[11].doubleValue;
        out[s.name] = s;
    }
    return out;
}

std::string names(const std::map<std::string, Seen> &all) {
    std::string out;
    for (const auto &[name, s] : all) out += (out.empty() ? "" : " ") + name;
    return out;
}

NSPoint inWindow(const Seen &s) { return [mapView convertPoint:NSMakePoint(s.x, s.y) toView:nil]; }

// How often each picture layer was drawn, by name.
std::map<std::string, int> draws() {
    std::map<std::string, int> out;
    NSString *all = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"layerDrawsForTests"));
    for (NSString *one in [all componentsSeparatedByString:@", "]) {
        NSArray<NSString *> *f = [one componentsSeparatedByString:@" "];
        if (f.count == 2) out[f[0].UTF8String] = f[1].intValue;
    }
    return out;
}

NSString *text(NSString *ident) { return ((NSTextField *)viewWithIdentifier(mapw.contentView, ident)).stringValue ?: @""; }

// The Satellites list's row for a satellite, -1 when none; and a cell of it by its column.
NSInteger rowOf(const char *name) {
    NSTableView *t = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    const NSInteger column = [t columnWithIdentifier:@"name"];
    for (NSInteger row = 0; column >= 0 && row < t.numberOfRows; ++row)
        if ([((NSTextField *)[t viewAtColumn:column row:row makeIfNecessary:YES]).stringValue isEqualToString:@(name)]) return row;
    return -1;
}

NSString *cell(const char *name, NSString *ident) {
    NSTableView *t = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    const NSInteger row = rowOf(name), column = [t columnWithIdentifier:ident];
    return row < 0 || column < 0 ? @"" : ((NSTextField *)[t viewAtColumn:column row:row makeIfNecessary:YES]).stringValue;
}

NSEvent *dragged(int dx, int dy) {
    CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, dx);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, dy);
    NSEvent *n = [NSEvent eventWithCGEvent:e];
    CFRelease(e);
    return n;
}

// The legend as VoiceOver reads it: the elements of its section with that name, drawn as things are now.
NSArray *legendSection(NSString *name) {
    [mapView displayIfNeeded];
    for (id c in NSAccessibilityUnignoredChildren([mapView accessibilityChildren] ?: @[]))
        if ([[c accessibilityLabel] isEqualToString:@"Legend"])
            for (id section in [c accessibilityChildren])
                if ([[section accessibilityLabel] isEqualToString:name]) return [section accessibilityChildren];
    return nil;
}

// The section's lines, " | " between.
std::string legendLines(NSString *name) {
    std::string all;
    for (id row in legendSection(name)) {
        NSString *said = [[row accessibilityLabel] length] ? [row accessibilityLabel] : [[row accessibilityValue] description];
        all += std::string(all.empty() ? "" : " | ") + said.UTF8String;
    }
    return all;
}

// The satellite chosen: its section of the legend, a line for each frequency and its orbit; the six elements opened and closed by a
// click on their row. The legend's own box, in the sidebar and in the map's right-click.
void legendChecks() {
    pump(0.2);
    const std::string closed = legendLines(@"ISS");
    CHECK(closed.find("Status: Active | Reports to AMSAT, last 3 days: heard 5, not heard 1. | Last heard: 2026-12-28 02:10 UTC | AMSAT, "
                          "status.amsat.org, CC BY 4.0 | Uplink: 145.800 FM") == 0 && closed.find("Downlink: 437.800 FM") != std::string::npos &&
              closed.find("SatNOGS DB, CC BY-SA 4.0") != std::string::npos && closed.find("Period: 92.9 min") != std::string::npos &&
              closed.find("Inclination: 51.6°") != std::string::npos && closed.find("Launched: 1998-11-20") != std::string::npos && closed.find("The six elements") != std::string::npos &&
              labelContaining(mapw.contentView, @"12-28 02:10 UTC").length &&
              closed.find("RAAN") == std::string::npos,
          "the legend's section for the ISS, its elements closed: %s", closed.c_str());
    auto press = [] {  // a click on the row, where the legend drew it
        id row = nil;
        for (id one in legendSection(@"ISS"))
            if ([[one accessibilityRole] isEqualToString:NSAccessibilityDisclosureTriangleRole]) row = one;
        if (!row) return false;
        const NSRect f = [row accessibilityFrame];
        const NSPoint at = [mapw convertPointFromScreen:NSMakePoint(NSMidX(f), NSMidY(f))];
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
        pump(0.2);
        return true;
    };
    const bool opened = press();
    const std::string open = legendLines(@"ISS");
    snapshot(mapw, "map-satellites-legend");
    const bool shut = press();
    CHECK(opened && shut && open.find("RAAN: 67.3895°") != std::string::npos && open.find("Eccentricity: 0.0006566") != std::string::npos &&
              open.find("Mean motion: 15.50007816 a day") != std::string::npos && open.find("Epoch: 2026-12-26 16:04:21 UTC") != std::string::npos &&
              open.find("Catalog number: 25544") != std::string::npos && legendLines(@"ISS").find("RAAN") == std::string::npos &&
              [text(@"map.contact.title") hasSuffix:@"ISS"],
          "its six elements opened and closed by a click, the ISS still chosen: %s", open.c_str());

    NSButton *box = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.legend");
    const bool on = box && box.state == NSControlStateValueOn;
    // The Map's own menu, from a place along its bottom edge with no marker under it: the satellites are where they are now, and a
    // right-click on one of them has that satellite's menu.
    NSMenu *menu = nil;
    NSMenuItem *item = nil;
    for (const double across : {0.5, 0.4, 0.6, 0.3, 0.7}) {
        if (item) break;
        const NSRect b = mapView.bounds;
        const NSPoint at = [mapView convertPoint:NSMakePoint(NSMinX(b) + NSWidth(b) * across, NSMinY(b) + 12) toView:nil];
        menu = [mapView menuForEvent:mouse(NSEventTypeRightMouseDown, at, 1)];
        for (NSMenuItem *mi in menu.itemArray)
            if ([mi.identifier isEqualToString:@"map.menu.layer.legend"]) item = mi;
    }
    const bool ticked = item && item.state == NSControlStateValueOn;
    if (item) [menu performActionForItemAtIndex:[menu indexOfItem:item]];
    pump(0.3);
    const bool off = iniValue("mapLegend") == "0" && box.state == NSControlStateValueOff && !legendSection(@"ISS");
    if (box) setBox(box, true);
    pump(0.3);
    CHECK(on && ticked && off && iniValue("mapLegend") != "0" && legendSection(@"ISS").count,
          "the legend's box in Layers (%d) and its item in the right-click (%d): off by the item, the box with it (%d); on again by the box", on,
          ticked, off);
}

// The coverage of all, on the flat map: each one's footprint shaded, in its type's colour; the types' names in the legend. Then the
// right-click's Map Views: Satellites sets the layers and is ticked, My Contacts turns the satellites off; the layers back as they were.
void coverageChecks() {
    [mapView keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                       context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53]];  // none chosen
    pump(0.3);
    NSButton *box = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.satellites.coverage");
    std::map<std::string, Seen> all = shown();
    const bool kinds = all["SO-50"].kind == 1 && all["RS-44"].kind == 2;
    // Four places round RS-44, 1,200 km up and more: well inside its footprint, clear of its marker. The clearest of them counts, as
    // on ground near its colour the shade hardly shows.
    const Seen rs = all["RS-44"];
    NSBitmapImageRep *plain = mapImage();
    const bool off = box && box.state == NSControlStateValueOff;
    setBox(box, true);
    pump(0.3);
    NSBitmapImageRep *with = mapImage();
    double shade = 0;
    for (const double north : {-6.0, 6.0})
        for (const double east : {-6.0, 6.0}) {
            const double lon = std::remainder(rs.lon + east, 360), lat = rs.lat + (rs.lat > 0 ? north - 7 : north + 7);
            shade = std::max(shade, colourGap(colourAt(plain, pointFor(lon, lat)), colourAt(with, pointFor(lon, lat))));
        }
    const std::string legend = legendLines(@"Satellites");
    snapshot(mapw, "map-satellites-coverage");
    CHECK(off && kinds && shade > 0.03 && iniValue("mapSatelliteCoverage") == "1" && legend.find("linear (SSB, CW)") != std::string::npos &&
              legend.find("FM") != std::string::npos && legend.find("coverage") != std::string::npos,
          "Coverage areas: RS-44's shaded without being chosen (%.3f), SO-50 FM and RS-44 linear (%d); the legend: %s", shade, kinds, legend.c_str());
    pick(proj, [proj itemAtIndex:3].title);
    pump(0.3);
    snapshot(mapw, "map-satellites-coverage-globe");
    pick(proj, @"Equirectangular");
    setBox(box, false);

    NSArray<NSString *> *sets = @[
        @"map.show.grid", @"map.overlay.grid", @"map.show.countries", @"map.overlay.countries", @"map.show.states", @"map.overlay.states",
        @"map.show.counties", @"map.overlay.counties", @"map.show.cq", @"map.overlay.cq", @"map.show.itu", @"map.overlay.itu", @"map.show.pota",
        @"map.overlay.pota", @"map.show.iota", @"map.overlay.iota", @"map.labels.grid", @"map.labels.countries", @"map.labels.pota", @"map.contacts",
        @"map.lines", @"map.greyline", @"map.daynight", @"map.aurora", @"map.beacons", @"map.spotheat", @"map.satellites.coverage"
    ];
    std::map<std::string, bool> was;
    for (NSString *i in sets) was[i.UTF8String] = ((NSButton *)viewWithIdentifier(mapw.contentView, i)).state == NSControlStateValueOn;
    const std::string quickWas = iniValue("mapQuickView");
    auto views = [] {
        const NSPoint corner = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMinY(mapView.bounds) + 12) toView:nil];
        for (NSMenuItem *mi in [mapView menuForEvent:mouse(NSEventTypeRightMouseDown, corner, 1)].itemArray)
            if ([mi.identifier isEqualToString:@"map.menu.views"]) return mi.submenu;
        return (NSMenu *)nil;
    };
    auto item = [](NSMenu *m, NSString *ident) {
        for (NSMenuItem *mi in m.itemArray)
            if ([mi.identifier isEqualToString:ident]) return mi;
        return (NSMenuItem *)nil;
    };
    auto choose = [&](NSString *ident) {
        NSMenu *m = views();
        NSMenuItem *mi = item(m, ident);
        if (mi) [m performActionForItemAtIndex:[m indexOfItem:mi]];
        pump(0.4);
        return mi != nil && item(views(), ident).state == NSControlStateValueOn;
    };
    const bool pota = choose(@"map.menu.view.pota") && iniValue("mapShowPota") == "1" && iniValue("mapSquares") == "0" && iniValue("mapSatellites") == "0" &&
                      shown().empty();
    const bool sats = choose(@"map.menu.view.satellites") && iniValue("mapSatellites") == "1" && iniValue("mapSatelliteCoverage") == "1" &&
                      iniValue("mapShowPota") == "0" && iniValue("mapDayNight") == "1" && waitUntil([] { return shown().size() == 5; });
    const bool potaLeft = item(views(), @"map.menu.view.pota").state == NSControlStateValueOff;
    CHECK(pota && sats && potaLeft, "the right-click's Map Views: POTA sets its layers and turns the satellites off (%d), Satellites brings them with their "
          "coverage (%d), the one in force alone ticked (%d)", pota, sats, potaLeft);
    for (NSString *i in sets) setBox((NSButton *)viewWithIdentifier(mapw.contentView, i), was[i.UTF8String]);
    if (!quickWas.empty() && std::atoi(quickWas.c_str()) >= 0) {
        NSTableView *quick = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
        if (quick) [quick selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)std::atoi(quickWas.c_str())] byExtendingSelection:NO];
    }
    pump(0.3);
}

}  // namespace

bool chooseSatellite(const char *name) {
    NSSegmentedControl *tabs = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
    if (tabs.segmentCount < 8) return false;
    tabs.selectedSegment = 7;
    [tabs sendAction:tabs.action to:tabs.target];
    if (!waitUntil([&] { return rowOf(name) >= 0; }, 5)) return false;
    NSTableView *table = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)rowOf(name)] byExtendingSelection:NO];
    pump(0.2);
    return [text(@"map.contact.title") hasSuffix:@(name)];
}

void satellites() {
    openPanel(@"map");
    pick(proj, @"Equirectangular");
    [findButton(mapw.contentView, @"World") performClick:nil];
    NSButton *box = mapBox(@"show", @"satellites");
    NSView *own = viewWithIdentifier(mapw.contentView, @"map.satellites.boxes");
    CHECK(box && box.state == NSControlStateValueOff && own && own.hidden && shown().empty(), "Satellites: off at first, its own boxes away");
    if (!box) return;

    // Fetched from the fixtures: those with a transmitter heard, kept in the config folder, each source asked again only when due.
    setBox(box, true);
    waitUntil([] { return shown().size() == 5; });
    std::map<std::string, Seen> first = shown();
    CHECK(names(first) == "AO-7 ISS QO-100 RS-44 SO-50", "Satellites on: those with a transmitter heard, not AO-85 (%s)", names(first).c_str());
    CHECK(!own.hidden, "Satellites on: its own boxes under its row");
    NSFileManager *fm = NSFileManager.defaultManager;
    const long long now = (long long)time(nullptr);
    const long long orbits = std::atoll(iniValue("satelliteElementsNextAt").c_str()) - now,
                    transmitters = std::atoll(iniValue("satelliteTransmittersNextAt").c_str()) - now;
    CHECK([fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-satellites.csv"]] &&
              [fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-satnogs.json"]] && orbits > 7000 && orbits <= 7200 &&
              transmitters > 86000 && transmitters <= 86400,
          "both kept in the config folder; CelesTrak asked again in 2 hours (%lld s), SatNOGS in a day (%lld s)", orbits, transmitters);
    const long long reports = std::atoll(iniValue("satelliteReportsNextAt").c_str()) - now;
    CHECK([fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-amsat-reports.json"]] && reports > 3400 && reports <= 3600,
          "AMSAT's reports kept too, asked for again in an hour (%lld s)", reports);
    NSString *more = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-satellites-more.csv"]
                                               encoding:NSUTF8StringEncoding
                                                  error:nil];
    CHECK([more containsString:@",101101,"] && ![more containsString:@",7530,"] && std::atoll(iniValue("satelliteMoreNextAt").c_str()) - now > 86000,
          "SO-131, on AMSAT's list and not in CelesTrak's amateur group, asked for by its number and kept (%zu characters)", (size_t)more.length);
    const Seen iss = first["ISS"], qo = first["QO-100"];
    CHECK(iss.height > 380 && iss.height < 450 && std::fabs(iss.lat) < 52 && qo.height > 35600 && qo.height < 35950 && std::fabs(qo.lat) < 1,
          "their places: the ISS %.0f km up at %.1f, QO-100 %.0f km up over the equator (%.2f)", iss.height, iss.lat, qo.height, qo.lat);

    // Moving: each second, in their own layer and no other.
    pump(0.3);
    [mapView displayIfNeeded];
    std::map<std::string, int> before = draws();
    std::map<std::string, Seen> from = shown();
    pump(2.3);
    [mapView displayIfNeeded];
    std::map<std::string, int> after = draws();
    std::map<std::string, Seen> to = shown();
    std::string others;
    for (const auto &[layer, n] : after)
        if (layer != "satellites" && n != before[layer]) others += " " + layer;
    const double moved = std::hypot(std::remainder(to["ISS"].lon - from["ISS"].lon, 360) * std::cos(iss.lat * M_PI / 180), to["ISS"].lat - from["ISS"].lat);
    CHECK(moved > 0.05 && moved < 0.4 && after["satellites"] - before["satellites"] >= 2 && others.empty(),
          "moving: the ISS %.3f degrees in about 2 s; its layer drawn %d times, no other (%s)", moved, after["satellites"] - before["satellites"],
          others.empty() ? "none" : others.c_str());

    // One chosen: found under the pointer, its facts, its footprint shaded. Zoomed in with it in the middle first: wherever it is
    // now, on the whole world it could be behind the zoom buttons, where the map has nothing under the pointer.
    zoomMap(3);
    ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, NSSelectorFromString(@"centerOnLon:lat:"), shown()["ISS"].lon, shown()["ISS"].lat);
    pump(0.3);
    NSBitmapImageRep *plain = mapImage();
    SEL hitSel = NSSelectorFromString(@"hitForTests:");
    NSPoint at = inWindow(shown()["ISS"]);
    NSString *hit = ((NSString * (*)(id, SEL, NSPoint)) objc_msgSend)(mapView, hitSel, at);
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, at, 0)];
    NSString *said = hoverText();
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
    CHECK([hit isEqualToString:@"satellite satellites"] && [said hasPrefix:@"ISS, a satellite "] && [text(@"map.chosen.kind") containsString:@"SATELLITE"] &&
              [text(@"map.contact.title") hasSuffix:@"ISS"] && labelContaining(mapw.contentView, @"Now over").length,
          "a click on the ISS: %s; %s; %s, %s", hit.UTF8String, said.UTF8String, text(@"map.chosen.kind").UTF8String,
          text(@"map.contact.title").UTF8String);
    NSSegmentedControl *kinds = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
    NSTableView *listed = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    CHECK(kinds.selectedSegment == 7 && rowOf("ISS") >= 0 && listed.selectedRow == rowOf("ISS"),
          "a click on the ISS turned the list to Satellites (%ld), its row chosen (%ld of %ld)", (long)kinds.selectedSegment, (long)listed.selectedRow,
          (long)rowOf("ISS"));
    kinds.selectedSegment = 0;
    [kinds sendAction:kinds.action to:kinds.target];
    pump(1.2);
    CHECK(kinds.selectedSegment == 0, "another tab chosen stays, the ISS still chosen on the map (%ld)", (long)kinds.selectedSegment);
    const Seen chosen = shown()["ISS"];
    // Round it, 8 to 10 degrees off: inside its footprint of about 20, clear of its marker. The middle one of eight, since the ground under
    // any one of them, wherever the ISS is now, can be near the shading's own colour. Not shaded, nearly all of them stay as they were.
    NSBitmapImageRep *with = mapImage();
    std::vector<double> shades;
    for (int i = 0; i < 8; ++i) {
        const double turn = (i + 0.5) * M_PI / 4, lat = chosen.lat + 8 * std::sin(turn);
        const double lon = std::remainder(chosen.lon + 8 * std::cos(turn) / std::cos(chosen.lat * M_PI / 180), 360);
        shades.push_back(colourGap(colourAt(plain, pointFor(lon, lat)), colourAt(with, pointFor(lon, lat))));
    }
    std::sort(shades.begin(), shades.end());
    CHECK(shades[4] > 0.015, "chosen: its footprint shaded round it (%.3f; %.3f to %.3f)", shades[4], shades.front(), shades.back());
    [findButton(mapw.contentView, @"World") performClick:nil];
    pump(0.3);
    snapshot(mapw, "map-satellites");
    pick(proj, @"Equal Earth");
    pump(0.3);
    snapshot(mapw, "map-satellites-equal-earth");

    // On the globe zoomed out, in orbit: at their height; QO-100 an arrow at the edge.
    pick(proj, [proj itemAtIndex:3].title);
    [findButton(mapw.contentView, @"World") performClick:nil];
    pump(1.2);
    {
        // At the whole globe already above the ground: as far from the middle as its place on the ground, times the distance its height is
        // drawn at (adif::liftedPoint). Turned until the ISS is well off the middle, so that its height shows sideways.
        ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, NSSelectorFromString(@"centerOnLon:lat:"), std::remainder(shown()["ISS"].lon + 50, 360), 0);
        pump(0.3);
        const Seen s = shown()["ISS"];
        const NSPoint mid = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)),
                      ground = [mapView convertPoint:pointFor(s.lon, s.lat) fromView:nil];
        const double ratio = std::hypot(s.x - mid.x, s.y - mid.y) / std::hypot(ground.x - mid.x, ground.y - mid.y);
        CHECK(s.how == "here" && std::fabs(ratio - (1 + 3 * s.height / 6371)) < 0.01, "the ISS %.0f km up stands %.3f radii out over its place (%s, zoom %s)",
              s.height, ratio, s.how.c_str(), zoomShown().c_str());
        snapshot(mapw, "map-satellites-height");
        // Its track goes through it, up there and not over the ground.
        const double high = std::hypot(s.x - ground.x, s.y - ground.y);
        CHECK(s.off >= 0 && s.off < 2 && high > 10, "the ISS's track passes %.1f points from it, %.0f points over the ground", s.off, high);
        // Zoomed with the pointer off to the side while it is chosen: straight in and out, the globe not turned.
        SEL zoomAt = NSSelectorFromString(@"zoomBy:at:");
        const NSPoint aside = NSMakePoint(mid.x + 0.3 * NSHeight(mapView.bounds), mid.y + 0.2 * NSHeight(mapView.bounds));
        ((void (*)(id, SEL, double, NSPoint))objc_msgSend)(mapView, zoomAt, 1.25, aside);
        const NSPoint closer = [mapView convertPoint:pointFor(s.lon, s.lat) fromView:nil];
        ((void (*)(id, SEL, double, NSPoint))objc_msgSend)(mapView, zoomAt, 0.8, aside);
        const NSPoint again = [mapView convertPoint:pointFor(s.lon, s.lat) fromView:nil];
        const double turned = std::hypot(closer.x - mid.x - 1.25 * (ground.x - mid.x), closer.y - mid.y - 1.25 * (ground.y - mid.y));
        CHECK(turned < 0.5 && std::hypot(again.x - ground.x, again.y - ground.y) < 0.5,
              "a zoom beside the chosen ISS keeps the globe as it is turned (%.2f points off)", turned);
        // Map Display's tracks: one colour for all, and the line ahead never the line behind.
        pump(0.3);
        // On a dark map and on a light one, each with its own red, whichever the tests before left.
        auto reds = [&](unsigned hex) {  // pixels of that red
            NSBitmapImageRep *rep = mapImage();
            NSColor *red = [NSColor colorWithSRGBRed:(hex >> 16) / 255.0 green:(hex >> 8 & 0xFF) / 255.0 blue:(hex & 0xFF) / 255.0 alpha:1];
            int n = 0;
            for (NSInteger y = 0; y < rep.pixelsHigh; y += 2)
                for (NSInteger x = 0; x < rep.pixelsWide; x += 2) n += colourGap([rep colorAtX:x y:y], red) < 0.06;
            return n;
        };
        NSString *paletteWas = ((NSPopUpButton *)mapDisplayControl(@"palette")).titleOfSelectedItem;
        const bool wide = mapDisplayPick(@"trackwidth", @"Thick");
        for (const auto &[palette, hex] : {std::pair<NSString *, unsigned>{@"Standard", 0xFF6B61}, {@"Light (for printing)", 0xC4241A}}) {
            const bool on = mapDisplayPick(@"palette", palette);
            pump(0.3);
            const int none = reds(hex);
            const bool picked = mapDisplayPick(@"trackcolour", @"Red");
            pump(0.3);
            const int dashedReds = reds(hex);
            const bool solid = mapDisplayPick(@"trackstyle", @"Solid");
            pump(0.3);
            const int solidReds = reds(hex);
            snapshot(mapw, hex == 0xFF6B61 ? "map-satellites-track-red-solid" : "map-satellites-track-red-light");
            CHECK(wide && on && picked && solid && dashedReds > none + 50 && solidReds - none > 1.2 * (dashedReds - none),
                  "Map Display's tracks in red, palette %s: %d of its pixels before, %d dashed, %d solid", palette.UTF8String, none, dashedReds, solidReds);
            mapDisplayPick(@"trackstyle", @"Dashed");
            mapDisplayPick(@"trackcolour", @"By type");
        }
        mapDisplayPick(@"palette", paletteWas);
        const bool thin = mapDisplayPick(@"trackwidth", @"Thin");
        pump(0.3);
        snapshot(mapw, "map-satellites-track-thin");
        CHECK(thin && mapDisplayPick(@"trackwidth", @"Medium"), "Map Display's tracks thin, then medium again");
        // Map Display's Height over the globe, True to scale: at its height over the Earth's radius; Representative puts it back.
        auto ratioNow = [&] {
            const Seen i = shown()["ISS"];
            const NSPoint under = [mapView convertPoint:pointFor(i.lon, i.lat) fromView:nil];
            return std::hypot(i.x - mid.x, i.y - mid.y) / std::hypot(under.x - mid.x, under.y - mid.y);
        };
        const bool chose = mapDisplayPick(@"satelliteheight", @"True to scale");
        pump(0.3);
        const double real = ratioNow();
        snapshot(mapw, "map-satellites-true-height");
        const std::string kept = iniValue("mapSatelliteHeight");
        mapDisplayPick(@"satelliteheight", @"Representative");
        pump(0.3);
        CHECK(chose && kept == "1" && std::fabs(real - (1 + s.height / 6371)) < 0.01 && std::fabs(ratioNow() - ratio) < 0.01,
              "Map Display, Height over the globe: the ISS %.3f radii out true to scale, %.3f again representative", real, ratioNow());
        // From the side, the ISS 80 degrees off the middle: a cone from it to its footprint, seen past the Earth's edge; none without it.
        ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, NSSelectorFromString(@"centerOnLon:lat:"), std::remainder(shown()["ISS"].lon + 80, 360), 0);
        pump(0.5);
        const Seen side = shown()["ISS"];
        const double r = std::min(NSWidth(mapView.bounds), NSHeight(mapView.bounds)) / 2, out = std::hypot(side.x - mid.x, side.y - mid.y);
        const double ux = (side.x - mid.x) / out, uy = (side.y - mid.y) / out;
        const NSPoint within = [mapView convertPoint:NSMakePoint(mid.x + 1.06 * r * ux - 0.04 * r * uy, mid.y + 1.06 * r * uy + 0.04 * r * ux) toView:nil];
        NSColor *lit = colourAt(mapImage(), within);
        snapshot(mapw, "map-satellites-cone");
        const bool grounded = mapDisplayPick(@"satelliteheight", @"On the ground");
        pump(0.5);
        NSColor *dark = colourAt(mapImage(), within);
        const std::string how = shown()["QO-100"].how;
        mapDisplayPick(@"satelliteheight", @"Representative");
        pump(0.3);
        CHECK(grounded && how != "edge" && iniValue("mapSatelliteHeight") != "2" && out > 1.1 * r && colourGap(lit, dark) > 0.03, "the chosen satellite's cone down to its footprint (%.3f; the ISS %.2f radii off the middle)",
              colourGap(lit, dark), out / r);
    }
    {  // Turned until QO-100 is a quarter of the way round, on the ISS's side: seen in line with the Earth, it would need no arrow.
        const double qo = shown()["QO-100"].lon, side = std::remainder(shown()["ISS"].lon - qo, 360) > 0 ? 90 : -90;
        ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, NSSelectorFromString(@"centerOnLon:lat:"), std::remainder(qo + side, 360), 0);
    }
    zoomMap(0.6);
    pump(1.2);
    std::map<std::string, Seen> orbit = shown();
    const NSPoint middle = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds));
    const double radius = std::min(NSWidth(mapView.bounds), NSHeight(mapView.bounds)) / 2 * std::atof(zoomShown().c_str());
    const double issOut = std::hypot(orbit["ISS"].x - middle.x, orbit["ISS"].y - middle.y) / radius;
    int tracks = 0, placed = 0;
    for (const auto &[name, s] : orbit) tracks += s.track > 80, placed += s.how == "here" || s.how == "behind" || s.how == "edge";
    CHECK(orbit.size() == 5 && tracks == 1 && orbit["ISS"].track > 80 && placed == 5 && orbit["QO-100"].how == "edge" && issOut < 1.22,
          "in orbit at %s: %d track (the chosen ISS's, no rings), %d placed, QO-100 at the %s, the ISS %.2f radii from the middle", zoomShown().c_str(), tracks, placed,
          orbit["QO-100"].how.c_str(), issOut);
    const NSRect legend = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue;
    CHECK(!NSIsEmptyRect(legend) && !NSPointInRect(NSMakePoint(orbit["QO-100"].x, orbit["QO-100"].y), legend),
          "QO-100's arrow is clear of the legend (%.0f, %.0f)", orbit["QO-100"].x, orbit["QO-100"].y);
    snapshot(mapw, "map-satellites-orbit");
    {  // Tracks: every satellite's, at this zoom too, drawn; as far ahead as Map Display says; off, the chosen one's alone.
        NSButton *box = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.satellites.track");
        setBox(box, true);
        pump(0.3);
        int all = 0;
        for (const auto &[name, s] : shown()) all += s.track > 80;
        const int one = shown()["ISS"].track;
        snapshot(mapw, "map-satellites-tracks");
        const bool longer = mapDisplayPick(@"tracklength", @"Next 24 hours");
        pump(1.2);
        const int day = shown()["ISS"].track;
        snapshot(mapw, "map-satellites-tracks-day");
        mapDisplayPick(@"tracklength", @"Next orbit");
        setBox(box, false);
        pump(1.2);
        int left = 0;
        for (const auto &[name, s] : shown()) left += s.track > 0;
        CHECK(box && all == 5 && longer && day > 10 * one && left == 1,
              "Tracks: %d of 5 at %s, the ISS's %d points for an orbit, %d for a day; off, %d", all, zoomShown().c_str(), one, day, left);
    }
    {   // Zoomed out as far as it goes: QO-100's whole orbit in view, no arrow for any.
        for (int i = 0; i < 8; ++i) zoomMap(0.6);
        pump(1.2);
        const std::map<std::string, Seen> far = shown();
        const double least = std::atof(zoomShown().c_str());
        const double out = std::hypot(far.at("QO-100").x - middle.x, far.at("QO-100").y - middle.y);
        const double ringRadius = (1 + 3 * far.at("QO-100").height / 6371) * least * std::min(NSWidth(mapView.bounds), NSHeight(mapView.bounds)) / 2;
        int edge = 0;
        for (const auto &[name, s] : far) edge += s.how == "edge";
        CHECK(std::fabs(least - 0.05) < 1e-6 && edge == 0 && out < ringRadius + 2 && ringRadius < NSHeight(mapView.bounds) / 2 - 20,
              "the globe at its least zoom (%s): %d arrows, QO-100's orbit %.0f points out in a view %.0f high", zoomShown().c_str(), edge, ringRadius,
              NSHeight(mapView.bounds));
        snapshot(mapw, "map-satellites-far");
        [findButton(mapw.contentView, @"World") performClick:nil];
        pump(0.5);
        zoomMap(0.6);
        pump(0.5);
    }

    // Turned with the globe: their layer drawn at each step of a drag, over the turn, while the marks are hidden.
    [mapView displayIfNeeded];
    const NSPoint start = [mapView convertPoint:middle toView:nil];
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, start, 1)];
    std::map<std::string, Seen> held = shown();
    const int drawnBefore = draws()["satellites"];
    int steps = 0;
    for (int i = 0; i < 6; ++i) {
        [mapView mouseDragged:dragged(12, 0)];
        const int was = draws()["satellites"];
        [mapView displayIfNeeded];
        steps += draws()["satellites"] > was;
    }
    std::map<std::string, Seen> turned = shown();
    double most = 0;
    for (const auto &[name, s] : turned)
        if (name != "QO-100") most = std::max(most, std::hypot(s.x - held[name].x, s.y - held[name].y));
    NSView *layer = viewWithIdentifier(mapView, @"map.layer.satellites");
    const bool visible = layer && !layer.hidden && layer.alphaValue == 1;
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, start, 1)];
    CHECK(steps >= 5 && most > 5 && visible, "the globe turned: they turn with it (%.0f points at most), drawn at %d of 6 steps (%d in all)", most,
          steps, draws()["satellites"] - drawnBefore);

    {  // Found by name, as amateurs write it: chosen, in the middle, though a filter left it out.
        NSSearchField *find = (NSSearchField *)mapControl(@"map.find");
        auto lookFor = [&](NSString *name) {
            find.stringValue = name;
            [find sendAction:find.action to:find.target];
            pump(0.4);
        };
        lookFor(@"rs-44");
        const Seen rs = shown()["RS-44"];
        double lon = 0, lat = 0;
        const NSPoint mid = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds));
        ((BOOL(*)(id, SEL, NSPoint, double *, double *))objc_msgSend)(mapView, NSSelectorFromString(@"lonLatAt:lon:lat:"), mid, &lon, &lat);
        const bool there = [text(@"map.contact.title") hasSuffix:@"RS-44"] && std::fabs(std::remainder(lon - rs.lon, 360)) < 2 && std::fabs(lat - rs.lat) < 2;
        NSPopUpButton *state = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.satellitestate");
        const bool hidden = !shown().count("AO-85");
        lookFor(@"AO-85");
        const bool brought = shown().count("AO-85") && [text(@"map.contact.title") hasSuffix:@"AO-85"];
        pick(state, @"Working satellites");
        lookFor(@"ISS");
        find.stringValue = @"";
        CHECK(there && hidden && brought && [text(@"map.contact.title") hasSuffix:@"ISS"],
              "Find: RS-44 chosen and in the middle (%d: %.1f, %.1f), AO-85, which the status filter left out, brought (%d)", there, lon, lat, brought);
    }

    // Offline Mode: placed from what is kept.
    run("Offline Mode");
    pump(1.2);
    const size_t offline = shown().size();
    run("Offline Mode");
    CHECK(offline == 5, "Offline Mode: the satellites still placed from what is kept (%zu)", offline);

    // The list's tab: each with now, its next pass and its frequencies; QO-100 is never up from Wisconsin.
    NSSegmentedControl *tabs = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
    const NSInteger tabWas = tabs.selectedSegment;
    CHECK(tabs.segmentCount == 8 && [[tabs labelForSegment:7] isEqualToString:@"Satellites (5)"], "the list's Satellites tab: %ld tabs, %s",
          (long)tabs.segmentCount, [tabs labelForSegment:tabs.segmentCount - 1].UTF8String);
    tabs.selectedSegment = 7;
    [tabs sendAction:tabs.action to:tabs.target];
    waitUntil([] { return cell("ISS", @"next").length > 0; });
    CHECK(cell("ISS", @"next").length && [cell("ISS", @"highest") hasSuffix:@"°"] && [cell("ISS", @"downlink") isEqualToString:@"437.800"] &&
              [cell("RS-44", @"mode") isEqualToString:@"Linear"] && [cell("RS-44", @"downlink") isEqualToString:@"435.610–435.670"] &&
              [cell("QO-100", @"now") isEqualToString:@"down"] && !cell("QO-100", @"next").length,
          "their rows: ISS %s, %s, %s; RS-44 %s %s; QO-100 %s", cell("ISS", @"next").UTF8String, cell("ISS", @"highest").UTF8String,
          cell("ISS", @"downlink").UTF8String, cell("RS-44", @"mode").UTF8String, cell("RS-44", @"downlink").UTF8String,
          cell("QO-100", @"now").UTF8String);
    snapshot(mapw, "map-satellites-list");

    // A row chosen: Selected has its passes and frequencies; Show Its Passes; the list stays.
    NSTableView *table = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    const NSInteger issRow = rowOf("ISS");
    if (issRow >= 0) [table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)issRow] byExtendingSelection:NO];
    NSButton *passes = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.passes"),
             *follow = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.follow");
    CHECK(issRow >= 0 && [text(@"map.contact.title") hasSuffix:@"ISS"] && labelContaining(mapw.contentView, @"Pass (UTC)").length &&
              labelContaining(mapw.contentView, @"145.800 FM").length && [labelContaining(mapw.contentView, @"old") hasSuffix:@" old"] &&
              !passes.hidden && !follow.hidden && tabs.selectedSegment == 7,
          "ISS chosen in the list: its pass, uplink, the elements' age, Show Its Passes and Follow; the list still Satellites (%ld)",
          (long)tabs.selectedSegment);
    snapshot(mapw, "map-satellites-chosen");
    legendChecks();
    [passes performClick:nil];
    pump(0.3);
    NSGridView *times = nil;
    for (NSWindow *w in NSApp.windows)
        if (w.visible && !times) times = (NSGridView *)viewWithIdentifier(w.contentView, @"map.passes.list");
    CHECK(times && times.numberOfRows >= 3 && times.numberOfRows <= 12, "Show Its Passes: %ld passes of the ISS in 24 hours",
          (long)times.numberOfRows - 1);
    if (times) snapshot(times.window, "map-satellites-passes");
    const NSRect grid = [times convertRect:times.bounds toView:nil], room = times.window.contentView.frame;
    const NSPoint station = pointFor(-88.1, 42.0);
    CHECK(times && NSMaxX(grid) <= NSMaxX(room) - 8 && NSPointInRect(station, [mapView convertRect:mapView.bounds toView:nil]),
          "the passes' list clear of its window's edge (%.0f of %.0f), your station in the map's view", NSMaxX(grid), NSMaxX(room));
    // Each pass marked on the map: its path, with the time it rises; and Lasts in the list.
    SEL each = NSSelectorFromString(@"satellitesForTests");
    auto marks = [&](const char *name) {
        for (NSString *line in [((NSString * (*)(id, SEL)) objc_msgSend)(mapView, each) componentsSeparatedByString:@"\n"]) {
            NSArray<NSString *> *f = [line componentsSeparatedByString:@"\t"];
            if (f.count > 10 && [f[1] isEqualToString:@(name)]) return f[10].intValue;
        }
        return -1;
    };
    NSTextField *lasts = times.numberOfRows > 1 ? (NSTextField *)[times cellAtColumnIndex:3 rowIndex:1].contentView : nil;
    const int marked = marks("ISS");
    [times.window close];
    snapshot(mapw, "map-satellites-pass-paths");
    CHECK(marked == (int)times.numberOfRows - 1 && [lasts.stringValue hasSuffix:@" min"], "the map marks the ISS's %d passes; the first lasts %s", marked,
          lasts.stringValue.UTF8String);

    // Selected: speed, how it moves from here, how long the pass is; Details as pairs; Situation's next passes; Watch.
    NSTextField *details = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.details");
    NSString *pairs = details.stringValue, *line = text(@"map.situation.passes");
    CHECK(labelContaining(mapw.contentView, @"km/s").length && labelContaining(mapw.contentView, @"Relative to you").length &&
              labelContaining(mapw.contentView, @"Pass lasts").length && [pairs containsString:@"Uplink\t145.800 MHz"] &&
              [pairs containsString:@"Period\t92.9 min"] && [pairs containsString:@"Listed as\tISS (ZARYA)"],
          "ISS chosen: its speed, the pass's length; Details in pairs: %s", pairs.UTF8String);
    CHECK([line hasPrefix:@"Next satellite passes (UTC):"] && [line containsString:@"ISS"], "Situation: %s", line.UTF8String);
    NSButton *watch = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch");
    const bool offered = watch && !watch.hidden && [watch.title isEqualToString:@"Watch"];
    [watch performClick:nil];
    const bool on = [watch.title isEqualToString:@"Watching"] && iniValue("mapWatchSatellites") == "25544";
    [watch performClick:nil];
    CHECK(offered && on && [watch.title isEqualToString:@"Watch"] && iniValue("mapWatchSatellites").empty(), "Watch on the ISS: offered (%d), kept (%d), stopped",
          offered, on);
    [viewWithIdentifier(mapw.contentView, @"map.details.section") setValue:@YES forKey:@"open"];
    pump(0.3);
    snapshot(mapw, "map-satellites-details");

    // Follow: in the middle, after it as it moves; moving the map ends it.
    pick(proj, @"Equirectangular");
    zoomMap(200);
    follow = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.follow");
    [follow performClick:nil];
    const Seen put = shown()["ISS"];
    pump(3.2);
    const Seen kept = shown()["ISS"];
    CHECK(follow.state == NSControlStateValueOn && std::hypot(kept.x - put.x, kept.y - put.y) < 12 && std::fabs(kept.lon - put.lon) + std::fabs(kept.lat - put.lat) > 0.05,
          "Follow: the ISS kept in the middle (%.1f points off after moving %.2f degrees)", std::hypot(kept.x - put.x, kept.y - put.y),
          std::fabs(kept.lon - put.lon) + std::fabs(kept.lat - put.lat));
    zoomMap(3);  // not so far that a second of its way takes it out of the middle
    pump(1.2);
    const bool zoomedOn = follow.state == NSControlStateValueOn;
    auto moveTo = [](double lon) {
        ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, NSSelectorFromString(@"centerOnLon:lat:"), lon, 0);
    };
    moveTo(std::remainder(kept.lon + 90, 360));
    pump(1.2);
    const bool movedOff = follow.state == NSControlStateValueOff;
    [follow performClick:nil];
    const bool again = follow.state == NSControlStateValueOn;
    zoomMap(50);  // and a zoom with a move, within the same second
    moveTo(std::remainder(kept.lon + 90, 360));
    pump(1.2);
    CHECK(zoomedOn && movedOff && again && follow.state == NSControlStateValueOff,
          "Follow goes on after a zoom (%d), ends once the map is moved (%d), and with a zoom and a move at once (%d)", zoomedOn, movedOff,
          follow.state == NSControlStateValueOff);
    [findButton(mapw.contentView, @"World") performClick:nil];

    // The filter bar's satellite: On the Air the kinds, the horizon and each by name; in Log History the log's satellite QSOs.
    NSSegmentedControl *flow = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow");
    if (!flow) flow = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView.superview, @"map.workflow");
    NSPopUpButton *by = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.satellite");
    NSString *history = [by.itemTitles componentsJoinedByString:@"|"];
    pick(by, @"Satellite QSOs");
    const std::string kept1 = iniValue("mapFilterSatellite");
    const size_t still = shown().size();
    CHECK([history isEqualToString:@"All satellites|Satellite QSOs"] && kept1 == "*" && still == 5 &&
              [text(@"map.contact.title") hasSuffix:@"ISS"],
          "Log History: %s; the satellite QSOs alone, the satellites as they were (%zu), the chosen one kept", history.UTF8String, still);
    pick(by, @"All satellites");
    if (flow) {
        flow.selectedSegment = 1;
        [flow sendAction:flow.action to:flow.target];
        pump(0.3);
        NSString *air = [by.itemTitles componentsJoinedByString:@"|"];
        setBox(mapBox(@"show", @"satellites"), true);
        waitUntil([] { return shown().size() == 5; });
        pick(by, @"FM satellites");
        const std::string fm = names(shown());
        pick(by, @"Linear satellites");
        const std::string linear = names(shown());
        pick(by, @"AO-7");
        const std::string one = names(shown());
        pump(0.2);
        const std::string byName = legendLines(@"AO-7");  // the filter's one: in hand without being chosen
        CHECK(byName.find("Status: Partly working | Reports to AMSAT, last 3 days: heard 4, not heard 6.") == 0 && byName.find("Downlink: 145.900 CW") != std::string::npos && byName.find("Period: 114.9 min") != std::string::npos && !legendSection(@"ISS"),
              "the filter names AO-7: the legend has its section (%s)", byName.c_str());
        NSButton *clear = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear");
        const bool on = clear.enabled;
        [clear performClick:nil];
        CHECK([air hasPrefix:@"All satellites|Above my horizon now|FM satellites|Linear satellites|APRS satellites|Digital satellites|"] && [air hasSuffix:@"SO-50"] &&
                  fm == "ISS SO-50" && linear == "RS-44" && one == "AO-7" && on && shown().size() == 5 && iniValue("mapFilterSatellite").empty(),
              "On the Air: %s; FM %s; linear %s; by name %s; Clear brings all back (%zu)", air.UTF8String, fm.c_str(), linear.c_str(), one.c_str(),
              shown().size());
        // The state, with the kinds: AO-7 is partly working, AO-85 has no transmitter that works.
        NSPopUpButton *state = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.satellitestate");
        NSString *states = [state.itemTitles componentsJoinedByString:@"|"];
        const bool there = state && !state.hidden;
        pick(state, @"Active");
        const std::string active = names(shown());
        pick(by, @"FM satellites");
        const std::string activeFm = names(shown());
        pick(by, @"All satellites");
        pick(state, @"Not heard lately");
        const std::string unheard = names(shown());
        pick(state, @"Partly working");
        const std::string partly = names(shown());
        pick(by, @"AO-7");
        pick(state, @"Not active");  // AO-7's name gives way
        const std::string silent = names(shown());
        SEL choose = NSSelectorFromString(@"centerOnLon:lat:");
        ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, choose, shown()["AO-85"].lon, shown()["AO-85"].lat);
        pump(0.3);
        const NSPoint on85 = inWindow(shown()["AO-85"]);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, on85, 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, on85, 1)];
        pump(0.3);
        waitUntil([] { return rowOf("AO-85") >= 0; });
        const std::string listed = cell("AO-85", @"status").UTF8String;
        const std::string said = legendLines(@"AO-85");
        const bool fact = labelContaining(mapw.contentView, @"Not active").length > 0 && [text(@"map.contact.title") hasSuffix:@"AO-85"];
        snapshot(mapw, "map-satellites-inactive");
        pick(state, @"Any status");
        const size_t any = shown().size();
        // AMSAT's name for CelesTrak's RADFXSAT; a filter that kept the old one still finds it.
        [by.menu addItemWithTitle:@"RADFXSAT" action:nil keyEquivalent:@""].representedObject = @"RADFXSAT";
        pick(by, @"RADFXSAT");
        pump(0.3);
        const std::string old = names(shown()), oldChosen = by.titleOfSelectedItem.UTF8String;
        const bool canClear = clear.enabled;
        [clear performClick:nil];
        CHECK(there && [states hasPrefix:@"Working satellites|"] && active == "ISS QO-100 RS-44" && activeFm == "ISS" && unheard == "SO-50" && partly == "AO-7" &&
                  silent == "AO-85 AO-91 SO-131" && any == 8 && old == "AO-91" && oldChosen == "AO-91" && canClear && shown().size() == 5 && iniValue("mapFilterSatelliteState").empty(),
              "the state filter (%s): active %s, of them FM %s; not heard %s; partly %s; not active %s; any %zu; by the old name %s, chosen as %s; Clear, the working ones (%zu)", states.UTF8String,
              active.c_str(), activeFm.c_str(), unheard.c_str(), partly.c_str(), silent.c_str(), any, old.c_str(), oldChosen.c_str(), shown().size());
        CHECK(listed == "Not active" && fact && said.find("Status: Not active | SatNOGS DB lists no working transmitter.") == 0,
              "AO-85 chosen says it is not active: the list (%s), the selected panel (%d), the legend (%s)", listed.c_str(), fact, said.c_str());
        NSSegmentedControl *list = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        list.selectedSegment = 3;  // On the Air's list as it first was, the spots: a satellite clicked above turned it
        [list sendAction:list.action to:list.target];
        flow.selectedSegment = 0;
        [flow sendAction:flow.action to:flow.target];
        pump(0.3);
    } else {
        CHECK(false, "the workflows' control found");
    }

    coverageChecks();

    // Off: gone, and the one chosen let go.
    setBox(box, false);
    CHECK(shown().empty() && own.hidden && ![text(@"map.contact.title") hasSuffix:@"ISS"] && (!layer || layer.hidden),
          "Satellites off: none on the map, none chosen");
    waitUntil([&] { return tabs.segmentCount == 7; });
    CHECK(tabs.segmentCount == 7 && tabs.selectedSegment == 0 && passes.hidden && follow.hidden,
          "Satellites off: its tab gone (%ld), the list on Selected (%ld); no Show Its Passes (%d) or Follow (%d)", (long)tabs.segmentCount,
          (long)tabs.selectedSegment, passes.hidden, follow.hidden);
    tabs.selectedSegment = tabWas < 7 ? tabWas : 0;
    [tabs sendAction:tabs.action to:tabs.target];
    pick(proj, @"Equirectangular");
    [findButton(mapw.contentView, @"World") performClick:nil];
}

}  // namespace interactivemap
