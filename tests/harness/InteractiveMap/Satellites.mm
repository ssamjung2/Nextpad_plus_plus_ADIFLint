// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's satellites: their data fetched and kept, the markers moving each second in a layer of their own, one chosen
// (its facts, footprint and track), the globe zoomed out with the satellites in orbit and turned with it, and Offline Mode.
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
    int ring = 0;  // its orbit's points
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
        s.how = f[5].UTF8String, s.x = f[6].doubleValue, s.y = f[7].doubleValue, s.ring = f[8].intValue;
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

NSEvent *dragged(int dx, int dy) {
    CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, dx);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, dy);
    NSEvent *n = [NSEvent eventWithCGEvent:e];
    CFRelease(e);
    return n;
}

}  // namespace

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
    CHECK(!own.hidden, "Satellites on: Footprint, Track and In orbit under its row");
    NSFileManager *fm = NSFileManager.defaultManager;
    const long long now = (long long)time(nullptr);
    const long long orbits = std::atoll(iniValue("satelliteElementsNextAt").c_str()) - now,
                    transmitters = std::atoll(iniValue("satelliteTransmittersNextAt").c_str()) - now;
    CHECK([fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-satellites.csv"]] &&
              [fm fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-satnogs.json"]] && orbits > 7000 && orbits <= 7200 &&
              transmitters > 86000 && transmitters <= 86400,
          "both kept in the config folder; CelesTrak asked again in 2 hours (%lld s), SatNOGS in a day (%lld s)", orbits, transmitters);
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

    // One chosen: found under the pointer, its facts, its footprint shaded.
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
    pump(1.2);
    const Seen chosen = shown()["ISS"];
    // Eight degrees north or south of it (whichever stays on the map): inside its footprint of about 20 degrees, clear of its marker.
    const double inside = chosen.lat > 0 ? chosen.lat - 8 : chosen.lat + 8;
    NSBitmapImageRep *with = mapImage();
    const double shade = colourGap(colourAt(plain, pointFor(chosen.lon, inside)), colourAt(with, pointFor(chosen.lon, inside)));
    CHECK(shade > 0.03, "chosen: its footprint shaded round it (%.3f)", shade);
    snapshot(mapw, "map-satellites");
    pick(proj, @"Equal Earth");
    pump(0.3);
    snapshot(mapw, "map-satellites-equal-earth");

    // On the globe zoomed out, in orbit: at their height, with rings; QO-100 an arrow at the edge.
    pick(proj, [proj itemAtIndex:3].title);
    [findButton(mapw.contentView, @"World") performClick:nil];
    pump(1.2);
    const std::string onGround = shown()["QO-100"].how;
    zoomMap(0.6);
    pump(1.2);
    std::map<std::string, Seen> orbit = shown();
    const NSPoint middle = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds));
    const double radius = std::min(NSWidth(mapView.bounds), NSHeight(mapView.bounds)) / 2 * std::atof(zoomShown().c_str());
    const double issOut = std::hypot(orbit["ISS"].x - middle.x, orbit["ISS"].y - middle.y) / radius;
    int ringed = 0, placed = 0;
    for (const auto &[name, s] : orbit) ringed += s.ring > 100, placed += s.how == "here" || s.how == "behind" || s.how == "edge";
    CHECK(orbit.size() == 5 && ringed == 5 && placed == 5 && onGround != "edge" && orbit["QO-100"].how == "edge" && issOut < 1.08,
          "in orbit at %s: %d rings, %d placed, QO-100 at the %s, the ISS %.2f radii from the middle", zoomShown().c_str(), ringed, placed,
          orbit["QO-100"].how.c_str(), issOut);
    const NSRect legend = ((NSRect(*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"legendFrame"));
    CHECK(!NSIsEmptyRect(legend) && !NSPointInRect(NSMakePoint(orbit["QO-100"].x, orbit["QO-100"].y), legend),
          "QO-100's arrow is clear of the legend (%.0f, %.0f)", orbit["QO-100"].x, orbit["QO-100"].y);
    snapshot(mapw, "map-satellites-orbit");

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

    // Its box off: on the ground at any zoom.
    NSButton *orbitBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.satellites.orbit");
    setBox(orbitBox, false);
    std::map<std::string, Seen> ground = shown();
    CHECK(orbitBox && iniValue("mapSatellitesInOrbit") == "0" && ground["ISS"].ring == 0 && ground["QO-100"].how != "edge",
          "In orbit off: over the ground, no rings");
    setBox(orbitBox, true);

    // Offline Mode: placed from what is kept.
    run("Offline Mode");
    pump(1.2);
    const size_t offline = shown().size();
    run("Offline Mode");
    CHECK(offline == 5, "Offline Mode: the satellites still placed from what is kept (%zu)", offline);

    // Off: gone, and the one chosen let go.
    setBox(box, false);
    CHECK(shown().empty() && own.hidden && ![text(@"map.contact.title") hasSuffix:@"ISS"] && (!layer || layer.hidden),
          "Satellites off: none on the map, none chosen");
    pick(proj, @"Equirectangular");
    [findButton(mapw.contentView, @"World") performClick:nil];
}

}  // namespace interactivemap
