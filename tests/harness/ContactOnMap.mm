// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The checks of New QSO's contact on the maps: where it is as its details come in (its country, the callbook's grid, a park, a grid,
// or a LAT and LON typed), the same on every map that shows it, and kept, marked Logged, until the next call or another log; its
// marker on the Interactive Map (Panels/Map/ContactInHand.mm): drawn alone as a key is typed, read by the pointer, a click and
// VoiceOver, in every palette, gone when the QSO is logged; the Map moved to it, at its zoom, once its place has settled out of view;
// the Map's line for today; the Static Map's menu.
//
// Modes:    the contact mode alone (ADIFLINT_TEST_CONTACT_ON_MAP, the test host_harness_contact_on_map), its ini seeded (seedIni).
// Never:    the network: W0TEST (made up) is at home in Denver in the lookup fixtures' stand-in QRZ.com; POTA's test parks are
//           copied in as if downloaded.

#import "Harness.h"
#import "Parts.h"

#include <array>
#include <cmath>

namespace contactonmap {

void seedIni() {
    // A station in Illinois.
    [@"stationGrid=EN52wa\nstationCall=W9BEN\nqsoLookup=qrz\n"
        writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [NSFileManager.defaultManager copyItemAtPath:[@(argv[2]) stringByAppendingPathComponent:@"pota/all_parks_ext.csv"]
                                          toPath:[tmp stringByAppendingPathComponent:@"ADIFLint-pota-parks.csv"]
                                           error:nil];
}

#pragma mark - New QSO, typed in

// A log whose last record has the fields that say where a contact is, so New QSO has a row for each.
static const char *const kLog = "log\n<ADIF_VER:5>3.1.8\n<EOH>\n"
                                "<CALL:5>K1ABC <QSO_DATE:8>20261010 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN42aa <LAT:11>N042 01.000 "
                                "<LON:11>W071 57.000 <SIG:4>POTA <SIG_INFO:7>US-2001 <EOR>\n";

static NSWindow *qw;  // New QSO

// New QSO on that log, its rows empty.
static void openNewQso() {
    H.doc = kLog;
    H.path = std::string(tmp.UTF8String) + "/contact.adi";
    H.pos = (intptr_t)H.doc.size();
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("New QSO...");
    qw = qsoWindow();
}

// A field's whole value, as after its last key.
static void enter(NSString *field, NSString *value) {
    NSTextField *f = qsoControl(qw, field);
    f.stringValue = value;
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:f];
}

// What the Static Map says of the contact now, drawn: its caption up to the way there.
static std::string staticMapSays(NSWindow *w) {
    [w.contentView display];
    NSString *caption = w.contentView.toolTip ?: @"";
    NSArray<NSString *> *parts = [caption componentsSeparatedByString:@"  ·  "];
    if (parts.count > 1 && [parts.lastObject containsString:@" at "]) parts = [parts subarrayWithRange:NSMakeRange(0, parts.count - 1)];
    return [parts componentsJoinedByString:@" · "].UTF8String;
}

#pragma mark - The Static Map

void staticMap() {
    openNewQso();
    NSWindow *map = showPanel(@"contactmap", @"Static Map");
    CHECK(qw && map && qsoControl(qw, @"SIG_INFO") && qsoControl(qw, @"LAT"),
          "New QSO with the fields that place a contact, and the Static Map");
    if (!qw || !map) return;
    auto waitFor = [&](const std::string &said) { return waitUntil([&] { return staticMapSays(map) == said; }, 5); };

    enter(@"CALL", @"W0TEST");
    const std::string country = staticMapSays(map);
    CHECK(country == "Approximate home location: United States", "a call typed: its country, roughly, at once: %s", country.c_str());
    CHECK(waitFor("W0TEST · DM79ms") || staticMapSays(map) == "W0TEST · 39.75°, -104.96°",
          "looked up: the callbook's place: %s", staticMapSays(map).c_str());
    const std::string gridHeld = qsoControl(qw, @"GRIDSQUARE").stringValue.UTF8String, latHeld = qsoControl(qw, @"LAT").stringValue.UTF8String;
    enter(@"SIG_INFO", @"US-1234");
    CHECK(gridHeld == "DM79ms" && !latHeld.empty() && staticMapSays(map) == "W0TEST · US-1234",
          "a park typed: the contact is there, though the lookup filled GRIDSQUARE (%s) and LAT (%s) with its home: %s", gridHeld.c_str(),
          latHeld.c_str(), staticMapSays(map).c_str());
    enter(@"SIG_INFO", @"US-2005");
    CHECK(staticMapSays(map).rfind("W0TEST · 39.75", 0) == 0, "a park its list has no place for: the callbook's place: %s",
          staticMapSays(map).c_str());
    enter(@"SIG_INFO", @"US-1234");
    enter(@"GRIDSQUARE", @"EM28");
    CHECK(staticMapSays(map) == "W0TEST · EM28", "a grid typed over the callbook's: there, the park or not: %s", staticMapSays(map).c_str());
    {  // Its surroundings: near your station too, a few states across, both in view.
        auto shown = [&] {
            [map.contentView display];
            return ((NSRect(*)(id, SEL))objc_msgSend)(panelView(map), NSSelectorFromString(@"degreesShown"));
        };
        const NSRect far = shown();
        enter(@"GRIDSQUARE", @"EN52xa");
        const NSRect near = shown();
        snapshot(map, "static-map-near");
        enter(@"GRIDSQUARE", @"KP99xx");
        const NSRect north = shown();
        snapshot(map, "static-map-north");
        enter(@"GRIDSQUARE", @"EM28");
        const double across = NSWidth(near) * std::cos(NSMidY(near) * M_PI / 180);
        CHECK(NSHeight(far) >= 21.9 && NSHeight(near) >= 21.9 && across >= 21.9 && NSHeight(near) < 60 &&
                  NSPointInRect(NSMakePoint(-88.1, 42), near) && NSMaxY(north) <= 85.01 && NSPointInRect(NSMakePoint(39.96, 69.98), north),
              "a contact 10 km away: the map still shows its surroundings (%.0f by %.0f degrees, %.0f as wide on the ground)", NSWidth(near),
              NSHeight(near), across);
    }
    enter(@"LAT", @"N034 14.074");
    enter(@"LON", @"W112 20.614");
    CHECK(staticMapSays(map) == "W0TEST · 34.23°, -112.34°", "LAT and LON typed, the grid there too: where they say: %s", staticMapSays(map).c_str());

    // Another call: what the lookup filled for the last one, which the form holds until the next lookup, isn't this one's home.
    for (NSString *f in @[ @"SIG_INFO", @"GRIDSQUARE", @"LAT", @"LON", @"CALL" ]) enter(f, @"");
    pump(0.8);
    enter(@"CALL", @"W0TEST");
    waitUntil([&] { return staticMapSays(map).rfind("W0TEST", 0) == 0; }, 5);
    enter(@"CALL", @"DL2XYZ");
    CHECK([qsoControl(qw, @"GRIDSQUARE").stringValue isEqualToString:@"DM79ms"] &&
              staticMapSays(map) == "Approximate home location: Fed. Rep. of Germany",
          "another call typed: its country, not the last call's home: %s", staticMapSays(map).c_str());
    enter(@"CALL", @"");
    pump(0.8);
    CHECK(staticMapSays(map) == "A grid square (or LAT and LON) places the contact", "no call: nowhere: %s", staticMapSays(map).c_str());

    // Logged: the Static Map and QSO Details keep the contact, marked Logged, until the next call. QSO Details drops the verdict the
    // log has made untrue: once logged, a new DXCC is in the log.
    NSWindow *details = showPanel(@"qsodetails", @"QSO Details");
    auto detailsCall = [&] {
        NSTextField *call = (NSTextField *)viewWithIdentifier(panelView(details), @"qsodetails.call");
        return std::string(call.stringValue.UTF8String ?: "");
    };
    auto detailsHas = [&](NSString *ident) { return viewWithIdentifier(panelView(details), ident) != nil; };
    // VoiceOver: each field named by its label; Log QSO refused, said.
    NSTextField *callTitle = (NSTextField *)qsoControl(qw, @"CALL").accessibilityTitleUIElement;
    NSTextField *gridTitle = (NSTextField *)qsoControl(qw, @"GRIDSQUARE").accessibilityTitleUIElement;
    [findButton(qw.contentView, @"Log QSO") performClick:nil];
    const std::string refused = lastAnnounced();
    CHECK([callTitle isKindOfClass:NSTextField.class] && [callTitle.stringValue isEqualToString:@"CALL"] &&
              [gridTitle.stringValue isEqualToString:@"GRIDSQUARE"] && refused == "Fix the fields marked in red, then log.",
          "VoiceOver: New QSO's fields named by their labels (%s, %s); Log QSO with no call refused, and said: %s", callTitle.stringValue.UTF8String,
          gridTitle.stringValue.UTF8String, refused.c_str());
    enter(@"BAND", @"20m"), enter(@"MODE", @"CW"), enter(@"GRIDSQUARE", @"JO62");
    enter(@"CALL", @"DL2XYZ");
    waitUntil([&] { return detailsCall() == "DL2XYZ" && detailsHas(@"qsodetails.why.3"); }, 5);  // adif::InterestKind::NewDxcc
    const bool newDxcc = detailsCall() == "DL2XYZ" && detailsHas(@"qsodetails.why.3");
    {  // VoiceOver: the Static Map one element, its caption its label; QSO Details' reason marks left out (the text says the reason)
        NSView *mapView = map.contentView;
        [mapView display];
        NSView *mark = ((NSStackView *)viewWithIdentifier(panelView(details), @"qsodetails.why.3")).arrangedSubviews.firstObject;
        CHECK(mapView.isAccessibilityElement && [mapView.accessibilityLabel hasPrefix:mapView.toolTip ?: @"-"] &&
                  [mapView.accessibilityLabel containsString:@"DL2XYZ"] && [mark isKindOfClass:NSImageView.class] && !mark.isAccessibilityElement,
              "VoiceOver: the Static Map says its caption (%s: %s); QSO Details' reason mark left out (%d)",
              mapView.isAccessibilityElement ? "an element" : "no element", mapView.accessibilityLabel.UTF8String,
              mark && !mark.isAccessibilityElement);
    }
    [findButton(qw.contentView, @"Log QSO") performClick:nil];
    pump(0.6);
    CHECK(lastAnnounced().rfind("Logged DL2XYZ as record ", 0) == 0, "VoiceOver: Log QSO's result said: %s", lastAnnounced().c_str());
    [map.contentView display];
    const std::string said = (map.contentView.toolTip ?: @"").UTF8String;
    CHECK(details && newDxcc && H.doc.find("<CALL:6>DL2XYZ") != std::string::npos && qsoControl(qw, @"CALL").stringValue.length == 0 &&
              detailsCall() == "DL2XYZ" && detailsHas(@"qsodetails.logged") && !detailsHas(@"qsodetails.why.3") &&
              said.find("Logged") != std::string::npos && said.find("DL2XYZ") != std::string::npos,
          "logged, the form empty: QSO Details keeps the call (%s), marked Logged (%d), its new DXCC gone (%d, was %d); the Static Map "
          "too: %s",
          detailsCall().c_str(), detailsHas(@"qsodetails.logged"), !detailsHas(@"qsodetails.why.3"), newDxcc, said.c_str());
    enter(@"BAND", @"40m");
    pump(0.3);
    CHECK(detailsCall() == "DL2XYZ" && detailsHas(@"qsodetails.logged") && staticMapSays(map).find("Logged") != std::string::npos,
          "a key in another field: both keep it (%s, %s)", detailsCall().c_str(), staticMapSays(map).c_str());
    {  // Another document made active: a text file keeps the hold, another log ends it; back on the log, nothing comes back.
        const intptr_t logBuffer = H.bufferId;
        const std::string logPath = H.path;
        auto activate = [&](intptr_t buffer, const std::string &path) {
            H.bufferId = buffer, H.path = path;
            notify(NPPN_BUFFERACTIVATED);
            pump(0.3);
        };
        activate(logBuffer + 21, std::string(tmp.UTF8String) + "/notes.txt");
        CHECK(detailsCall() == "DL2XYZ" && detailsHas(@"qsodetails.logged") && staticMapSays(map).find("Logged") != std::string::npos,
              "a text file made active: both keep it (%s, %s)", detailsCall().c_str(), staticMapSays(map).c_str());
        activate(logBuffer, logPath);
        CHECK(detailsCall() == "DL2XYZ" && detailsHas(@"qsodetails.logged") && staticMapSays(map).find("Logged") != std::string::npos,
              "the log made active again: both keep it (%s, %s)", detailsCall().c_str(), staticMapSays(map).c_str());
        activate(logBuffer + 22, std::string(tmp.UTF8String) + "/other.adi");
        CHECK(detailsCall().empty() && !detailsHas(@"qsodetails.logged") && staticMapSays(map).find("Logged") == std::string::npos &&
                  staticMapSays(map).find("DL2XYZ") == std::string::npos,
              "another log made active: both let it go (%s, %s)", detailsCall().c_str(), staticMapSays(map).c_str());
        activate(logBuffer, logPath);
        CHECK(detailsCall().empty() && staticMapSays(map).find("DL2XYZ") == std::string::npos,
              "the log made active again: the QSO stays let go (%s, %s)", detailsCall().c_str(), staticMapSays(map).c_str());
    }
    enter(@"CALL", @"W0TEST");
    pump(0.3);
    CHECK(detailsCall() == "W0TEST" && !detailsHas(@"qsodetails.logged") && staticMapSays(map).find("Logged") == std::string::npos,
          "the next call: both take it (%s, %s)", detailsCall().c_str(), staticMapSays(map).c_str());
    for (NSString *f in @[ @"GRIDSQUARE", @"CALL" ]) enter(f, @"");
    [details performClose:nil];
    [map performClose:nil];
    [qw performClose:nil];
}

// The Static Map's menu, in its own window: Size (its window's height), Show, Overlays and Region kept as chosen; Choose Region…
// keeps a box dragged as My Region, Esc leaving it; Copy Map puts a picture on the clipboard.
void staticMapMenu() {
    openNewQso();
    NSWindow *map = showPanel(@"contactmap", @"Static Map");
    NSView *v = map.contentView;
    CHECK(qw && map && [NSStringFromClass(v.class) isEqualToString:@"ADIFStaticMapView"], "the Static Map in its own window");
    if (!qw || !map) return;
    enter(@"GRIDSQUARE", @"EM28");
    enter(@"CALL", @"W0TEST");
    pump(0.4);
    auto menu = [&] {
        NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:NSMakePoint(40, 40) modifierFlags:0 timestamp:0
                                        windowNumber:map.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
        return [v menuForEvent:click];
    };
    std::function<NSMenuItem *(NSMenu *, NSString *)> find = [&](NSMenu *m, NSString *ident) -> NSMenuItem * {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:ident]) return mi;
            if (mi.submenu)
                if (NSMenuItem *in = find(mi.submenu, ident)) return in;
        }
        return nil;
    };
    auto on = [&](NSString *ident) { return find(menu(), ident).state == NSControlStateValueOn; };
    auto choose = [&](NSString *ident) {
        NSMenu *held = menu();  // its items name their menu without keeping it
        NSMenuItem *mi = find(held, ident);
        if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
        pump(0.3);
        return mi != nil;
    };
    NSMenu *m = menu();
    bool all = true;
    for (NSString *ident in @[ @"staticmap.size.small", @"staticmap.size.medium", @"staticmap.size.large", @"staticmap.size.fill",
                               @"staticmap.show.contact", @"staticmap.show.spots", @"staticmap.show.history", @"staticmap.overlay.grids",
                               @"staticmap.overlay.countries", @"staticmap.overlay.states", @"staticmap.overlay.cqzones",
                               @"staticmap.overlay.ituzones", @"staticmap.overlay.daynight", @"staticmap.region.contact",
                               @"staticmap.region.world", @"staticmap.region.eu", @"staticmap.region.oc", @"staticmap.region.choose",
                               @"staticmap.copy" ])
        all = all && find(m, ident);
    CHECK(all && on(@"staticmap.size.fill") && on(@"staticmap.show.contact") && !on(@"staticmap.show.spots") &&
              on(@"staticmap.region.contact") && !find(m, @"staticmap.region.mine"),
          "a right-click: Size (Fill the Frame), Show (The Contact), Overlays, Region (Follow the Contact) and Copy Map");

    // Show: each a tick, kept; with none, nothing but a hint.
    choose(@"staticmap.show.spots");
    choose(@"staticmap.show.history");
    const std::string both = staticMapSays(map);
    CHECK(on(@"staticmap.show.spots") && on(@"staticmap.show.history") && both.find("W0TEST · EM28") == 0 &&
              both.find("spots") != std::string::npos && both.find("Log History") != std::string::npos,
          "Spots and Log History ticked, kept, said with the contact: %s (%s)", both.c_str(), iniValue("staticMapShow").c_str());
    for (NSString *what in @[ @"contact", @"spots", @"history" ]) choose([@"staticmap.show." stringByAppendingString:what]);
    const std::string none = staticMapSays(map), kept = iniValue("staticMapShow");
    choose(@"staticmap.show.contact");
    CHECK(none == "Right-click to choose what the map shows" && kept == "none" && iniValue("staticMapShow") == "contact",
          "nothing ticked: a hint (%s), kept as %s; The Contact again: %s", none.c_str(), kept.c_str(),
          iniValue("staticMapShow").c_str());

    // The dots' colours: each its own, kept; Standard keeps nothing.
    for (NSString *c in @[ @"spots.teal", @"chosen.yellow", @"history.purple" ]) choose([@"staticmap.colour." stringByAppendingString:c]);
    const std::string dots = iniValue("staticMapSpotsColour") + " " + iniValue("staticMapChosenColour") + " " + iniValue("staticMapHistoryColour");
    const bool ticked = on(@"staticmap.colour.spots.teal") && !on(@"staticmap.colour.spots.standard");
    for (NSString *c in @[ @"spots.standard", @"chosen.standard", @"history.standard" ]) choose([@"staticmap.colour." stringByAppendingString:c]);
    CHECK(dots == "teal yellow purple" && ticked && iniValue("staticMapSpotsColour").empty() && on(@"staticmap.colour.history.standard"),
          "a colour for the spots, the chosen spot and Log History: kept (%s); Standard again", dots.c_str());

    // Overlays: each kept, each drawn.
    for (NSString *o in @[ @"grids", @"countries", @"states", @"cqzones", @"ituzones", @"daynight" ])
        choose([@"staticmap.overlay." stringByAppendingString:o]);
    [v display];
    const std::string overlays = iniValue("staticMapOverlays");
    CHECK(overlays == "grids,countries,states,cqzones,ituzones,daynight" && on(@"staticmap.overlay.daynight"),
          "every overlay ticked, kept and drawn: %s", overlays.c_str());
    for (NSString *o in @[ @"grids", @"countries", @"states", @"cqzones", @"ituzones", @"daynight" ])
        choose([@"staticmap.overlay." stringByAppendingString:o]);

    // Region: a continent, named while the contact isn't shown; Choose Region… a box, Esc leaving it.
    choose(@"staticmap.region.eu");
    choose(@"staticmap.show.contact");
    const std::string europe = staticMapSays(map);
    choose(@"staticmap.show.contact");
    CHECK(iniValue("staticMapRegion") == "eu" && on(@"staticmap.region.eu") && europe == "Europe",
          "Region ▸ Europe: kept, named with the contact hidden: %s", europe.c_str());
    choose(@"staticmap.region.choose");
    const std::string asked = staticMapSays(map);
    [v keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                            windowNumber:map.windowNumber context:nil characters:@"\033" charactersIgnoringModifiers:@"\033"
                               isARepeat:NO keyCode:53]];
    const std::string left = staticMapSays(map);
    choose(@"staticmap.region.choose");
    auto mouse = [&](NSEventType type, NSPoint at) {
        NSPoint inWindow = [v convertPoint:at toView:nil];
        return [NSEvent mouseEventWithType:type location:inWindow modifierFlags:0 timestamp:0 windowNumber:map.windowNumber context:nil
                               eventNumber:0 clickCount:1 pressure:1];
    };
    const NSRect b = v.bounds;
    [v mouseDown:mouse(NSEventTypeLeftMouseDown, NSMakePoint(NSMidX(b) - 40, NSMidY(b) - 20))];
    [v mouseDragged:mouse(NSEventTypeLeftMouseDragged, NSMakePoint(NSMidX(b) + 10, NSMidY(b)))];
    [v mouseUp:mouse(NSEventTypeLeftMouseUp, NSMakePoint(NSMidX(b) + 40, NSMidY(b) + 20))];
    pump(0.2);
    double w = 0, s = 0, e = 0, n = 0;
    const std::string mine = iniValue("staticMapMyRegion");
    const bool read = std::sscanf(mine.c_str(), "%lf,%lf,%lf,%lf", &w, &s, &e, &n) == 4;
    CHECK(asked == "Drag a box round the region to show; Esc cancels." && left.find("W0TEST") == 0 && read && w < e && s < n &&
              e - w < 40 && iniValue("staticMapRegion") == "mine" && on(@"staticmap.region.mine"),
          "Choose Region…: asked (%s), Esc left it (%s); a box dragged kept as My Region (%s) and chosen", asked.c_str(), left.c_str(),
          mine.c_str());
    choose(@"staticmap.region.contact");

    // Size: its window's height; Fill the Frame leaves it.
    choose(@"staticmap.size.small");
    const CGFloat small = NSHeight(v.bounds);
    choose(@"staticmap.size.medium");
    const CGFloat medium = NSHeight(v.bounds);
    choose(@"staticmap.size.fill");
    CHECK(std::abs(small - 180) < 1.5 && std::abs(medium - 280) < 1.5 && std::abs(NSHeight(v.bounds) - 280) < 1.5 &&
              iniValue("staticMapSize") != "small" && iniValue("staticMapSize") != "medium" && on(@"staticmap.size.fill"),
          "Size: Small and Medium make its window's map 180 and 280 high (%.0f, %.0f); Fill the Frame leaves it (%.0f)", small, medium,
          NSHeight(v.bounds));

    [gClipboard clearContents];
    choose(@"staticmap.copy");
    NSData *png = [gClipboard dataForType:NSPasteboardTypePNG];
    NSImage *picture = png ? [[NSImage alloc] initWithData:png] : nil;
    CHECK(picture && picture.size.width >= NSWidth(v.bounds) - 1, "Copy Map: a picture of the map on the clipboard (%.0f wide)",
          picture.size.width);
    for (NSString *f in @[ @"GRIDSQUARE", @"CALL" ]) enter(f, @"");
    [map performClose:nil];
    [qw performClose:nil];
}

#pragma mark - The Interactive Map

using interactivemap::mapView;
using interactivemap::mapw;
using interactivemap::pointFor;

namespace {

std::map<std::string, int> gDraws;  // the Map's intervals ended since the last reset, by name
void counting(const char *name, uint64_t, uint64_t) { ++gDraws[name]; }
using HookFn = void (*)(const char *, uint64_t, uint64_t);
void setHook(HookFn f) {
    ((void (*)(id, SEL, HookFn))objc_msgSend)(NSClassFromString(@"ADIFMapView"), NSSelectorFromString(@"setTimingHook:"), f);
}

// The map's picture layers drawn since the last reset, by name.
std::string layersDrawn() {
    std::string out;
    for (const auto &[name, n] : gDraws)
        if (n && name.rfind("layer.", 0) == 0) out += (out.empty() ? "" : " ") + name.substr(6);
    return out.empty() ? "none" : out;
}

// The map drawn as the run loop draws it: what is marked, then committed.
void settle() {
    pump(0.05);
    [mapView displayIfNeeded];
    [NSClassFromString(@"CATransaction") flush];
}

// The Map as a person opens it, in its own window; sets what the Map's helpers in Parts.h read (mapw, mapView, proj, contactsBox,
// wfBar). False when it has no map.
bool openMap() {
    openPanel(@"map");
    pump(0.3);
    mapw = windowIdentified(@"map.window");
    NSMutableArray *views = [NSMutableArray array];
    if (mapw) collect(mapw.contentView, NSClassFromString(@"ADIFMapView"), views);
    mapView = views.firstObject;
    if (!mapView) return false;
    interactivemap::proj = findPopupWith(mapw.contentView, @"Equal Earth");
    interactivemap::contactsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.contacts");
    interactivemap::wfBar = (NSSegmentedControl *)mapControl(@"map.workflow");
    return true;
}

// The marker as VoiceOver finds it among the map's elements (a button labelled "New QSO: …"); nil when it isn't there.
id markerElement() {
    for (id e in NSAccessibilityUnignoredChildren([mapView accessibilityChildren] ?: @[]))
        if ([[e accessibilityRole] isEqualToString:NSAccessibilityButtonRole] && [[e accessibilityLabel] hasPrefix:@"New QSO: "]) return e;
    return nil;
}
// What the marker says after its layer's name; "none" when it isn't there.
std::string markerSays() {
    NSString *said = [markerElement() accessibilityLabel];
    return said ? [said substringFromIndex:9].UTF8String : "none";
}

// What is at a place of the map, `dx` and `dy` points from it, as the pointer finds it ("inhand newqso").
std::string hitAt(double lon, double lat, CGFloat dx = 0, CGFloat dy = 0) {
    NSPoint p = pointFor(lon, lat);
    p.x += dx, p.y += dy;
    return ((NSString * (*)(id, SEL, NSPoint)) objc_msgSend)(mapView, NSSelectorFromString(@"hitForTests:"), p).UTF8String;
}

// The map's middle and zoom.
std::string mapPlace() {
    double lon = 0, lat = 0, zoom = 0, *l = &lon, *a = &lat, *z = &zoom;
    SEL sel = NSSelectorFromString(@"viewLon:lat:zoom:");
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
    inv.target = mapView;
    inv.selector = sel;
    [inv setArgument:&l atIndex:2];
    [inv setArgument:&a atIndex:3];
    [inv setArgument:&z atIndex:4];
    [inv invoke];
    char b[64];
    std::snprintf(b, sizeof b, "%.4f, %.4f at %.3fx", lon, lat, zoom);
    return b;
}

// The layers the legend has rows of.
std::string legendLayers() {
    [mapView display];
    return ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"legendLayersForTests")).UTF8String;
}

// The text of the Map's field with that identifier.
std::string mapText(NSString *ident) {
    return ((NSTextField *)viewWithIdentifier(mapw.contentView, ident)).stringValue.UTF8String ?: "";
}

// Nothing chosen on the map, as Escape leaves it.
void escape() {
    NSString *esc = [NSString stringWithFormat:@"%C", (unichar)27];
    [mapView keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                       context:nil characters:esc charactersIgnoringModifiers:esc isARepeat:NO keyCode:53]];
}

// The map as the window server shows it (this process's window alone), as a PNG: with ADIFLINT_SNAPSHOT_DIR only.
void picture(const char *name) {
    const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR");
    if (!dir) return;
    settle();
    NSData *shown = interactivemap::mapShown();
    const CGFloat s = mapw.backingScaleFactor;
    const NSInteger w = std::lround(NSWidth(mapView.bounds) * s), h = std::lround(NSHeight(mapView.bounds) * s);
    if (!w || shown.length != (NSUInteger)(w * h * 4)) return;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4
                                                                      hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:w * 4 bitsPerPixel:32];
    std::memcpy(rep.bitmapData, shown.bytes, shown.length);
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"%s/%s.png", dir, name]
                                                                            atomically:YES];
}

}  // namespace

void marker() {
    openNewQso();
    enter(@"CALL", @"DL2XYZ");
    if (!openMap() || ![mapView respondsToSelector:NSSelectorFromString(@"hitForTests:")]) {
        CHECK(false, "the Interactive Map open");
        return;
    }
    settle();
    CHECK(markerSays().rfind("DL2XYZ, not logged yet: about here, only its country is known, Fed. Rep. of Germany.", 0) == 0,
          "the Map opened with a call in New QSO already: marked at its country: %s", markerSays().c_str());
    enter(@"CALL", @"");
    pump(0.8);
    CHECK(markerSays() == "none", "no call: no marker (%s)", markerSays().c_str());
    picture("marker-none");

    // Typed key by key: the marker is at the country from the first letters on, its own layer drawn and no other, the map where it was.
    const std::string place = mapPlace();
    setHook(counting);
    std::string seen;
    bool alone = true;
    for (NSString *typed in @[ @"W", @"W0", @"W0T", @"W0TE", @"W0TES", @"W0TEST" ]) {
        settle();
        gDraws.clear();
        enter(@"CALL", typed);
        settle();
        const std::string drawn = layersDrawn(), says = markerSays();
        seen += (seen.empty() ? "" : "; ") + std::string(typed.UTF8String) + ": " + drawn;
        alone = alone && drawn == "inhand" && says.rfind(std::string(typed.UTF8String) + ", not logged yet: about here", 0) == 0;
    }
    CHECK(alone && mapPlace() == place, "a call typed key by key: only the marker's layer is drawn (%s), and the map stays (%s, was %s)",
          seen.c_str(), mapPlace().c_str(), place.c_str());
    gDraws.clear();  // from here on: the callbook may answer at any moment
    picture("marker-country");

    // As its place gets better: what the marker says of it, where it is, and the Static Map saying the same; the map stays where it was,
    // and only the marker's layer is drawn.
    NSWindow *staticMapw = showPanel(@"contactmap", @"Static Map");
    struct Step {
        // The step, its picture's name, what the marker and the Static Map say, and what is at the place itself (a park's own badge
        // stays in reach there).
        const char *what, *name, *says, *staticSays, *middle;
        double lon, lat;
        std::function<void()> make;
    };
    const std::vector<Step> steps = {
        {"looked up", "callbook", "where the callbook puts it, 39.7500 N, 104.9583 W.", "W0TEST · 39.75°, -104.96°", "inhand newqso", -104.9583,
         39.75, [] { waitUntil([] { return markerSays().find("callbook") != std::string::npos; }, 5); }},
        {"its park typed", "park", "at its park, US-1234 Test Park Hunted.", "W0TEST · US-1234", "pota pota", -74.40, 40.70,
         [] { enter(@"SIG_INFO", @"US-1234"); }},
        {"its grid typed", "grid", "at its grid square, EM28.", "W0TEST · EM28", "inhand newqso", -95, 38.5, [] { enter(@"GRIDSQUARE", @"EM28"); }},
        {"its LAT and LON typed", "latlon", "at its LAT and LON, 34.2346 N, 112.3436 W.", "W0TEST · 34.23°, -112.34°", "inhand newqso", -112.3436,
         34.2346, [] { enter(@"LAT", @"N034 14.074"), enter(@"LON", @"W112 20.614"); }},
    };
    for (const Step &s : steps) {
        s.make();
        settle();
        const std::string drawn = layersDrawn(), says = markerSays(), ring = hitAt(s.lon, s.lat, 14), middle = hitAt(s.lon, s.lat),
                          other = staticMapw ? staticMapSays(staticMapw) : "";
        CHECK(says.rfind(std::string("W0TEST, not logged yet: ") + s.says, 0) == 0 && ring == "inhand newqso" && middle == s.middle &&
                  other == s.staticSays && drawn == "inhand" && mapPlace() == place,
              "%s: the marker says where and how it is known (%s), is there (%s, in its ring %s), the Static Map the same (%s), its layer alone drawn "
              "(%s), the map where it was (%s)",
              s.what, says.c_str(), middle.c_str(), ring.c_str(), other.c_str(), drawn.c_str(), mapPlace().c_str());
        picture((std::string("marker-") + s.name).c_str());
        settle();
        gDraws.clear();
    }
    [staticMapw performClose:nil];

    {  // The pointer, a click and VoiceOver: its ring and its card are it; its description; chosen, the selected panel names it.
        const NSPoint at = pointFor(-112.3436, 34.2346);
        [mapView mouseMoved:interactivemap::mouse(NSEventTypeMouseMoved, at, 0)];
        const std::string hover = interactivemap::hoverText().UTF8String;
        settle();
        picture("marker-hover");
        [mapView mouseDown:interactivemap::mouse(NSEventTypeLeftMouseDown, at, 1)];
        [mapView mouseUp:interactivemap::mouse(NSEventTypeLeftMouseUp, at, 1)];
        pump(0.1);
        const std::string title = mapText(@"map.contact.title"), badge = mapText(@"map.chosen.kind");
        const std::string ring = hitAt(-112.3436, 34.2346, 14), card = hitAt(-112.3436, 34.2346, 40), past = hitAt(-112.3436, 34.2346, 0, 40);
        CHECK(hover.rfind("W0TEST, not logged yet: at its LAT and LON", 0) == 0 && title.find("W0TEST") != std::string::npos &&
                  badge.find("NEW QSO") != std::string::npos && ring == "inhand newqso" && card == "inhand newqso" && past != "inhand newqso",
              "the pointer on the marker says what it is (%s); a click chooses it (%s,%s); its ring (%s) and its card (%s) are it, not what is past "
              "them (%s)",
              hover.c_str(), title.c_str(), badge.c_str(), ring.c_str(), card.c_str(), past.c_str());
        enter(@"LAT", @""), enter(@"LON", @"");
        pump(0.1);
        escape();
        const id element = markerElement();
        const NSRect f = element ? [element accessibilityFrame] : NSZeroRect;
        const NSPoint middle = NSMakePoint(NSMidX(f), NSMidY(f)), shown = [mapw convertPointToScreen:pointFor(-95, 38.5)];
        const bool there = std::hypot(middle.x - shown.x, middle.y - shown.y) < 2, pressed = [element accessibilityPerformPress];
        const bool asked = [[mapView accessibilityHitTest:shown] isEqual:element];
        pump(0.1);
        CHECK(element && there && asked && pressed && mapText(@"map.contact.title").find("W0TEST") != std::string::npos,
              "VoiceOver: the marker among the map's elements, where it is drawn (%d), found there (%d), its press choosing it (%d, %s)", there,
              asked, pressed, mapText(@"map.contact.title").c_str());
        escape();
    }

    {  // Logged: the marker goes, and the log has the contact; New QSO closed: gone too, with its legend, until a call is typed again.
        for (NSString *f in @[ @"SIG_INFO", @"LAT", @"LON" ]) enter(f, @"");
        enter(@"GRIDSQUARE", @"DM79lr"), enter(@"BAND", @"20m"), enter(@"MODE", @"CW");
        settle();
        const std::string before = markerSays(), unworked = hitAt(-105.5, 39.3);
        [findButton(qw.contentView, @"Log QSO") performClick:nil];
        pump(0.1);
        settle();
        const std::string after = markerSays();
        pump(0.6);
        settle();
        CHECK(before.find("at its grid square, DM79lr.") != std::string::npos && H.doc.find("<CALL:6>W0TEST") != std::string::npos &&
                  after == "none" && markerSays() == "none" && hitAt(-105.5, 39.3) != unworked && hitAt(-105.5, 39.3).rfind("square", 0) == 0,
              "the QSO logged: its marker (%s) goes (%s, %s), and the log's own is there (%s, was %s)", before.c_str(), after.c_str(),
              markerSays().c_str(), hitAt(-105.5, 39.3).c_str(), unworked.c_str());
        enter(@"CALL", @"DL2XYZ");
        settle();
        const std::string next = markerSays();
        [qw performClose:nil];
        pump(0.3);
        const std::string closed = markerSays(), legend = legendLayers();
        run("New QSO...");
        pump(0.3);
        const std::string open = legendLayers(), empty = markerSays();
        enter(@"CALL", @"DL2XYZ");
        settle();
        CHECK(next.rfind("DL2XYZ, ", 0) == 0 && closed == "none" && legend.find("newqso") == std::string::npos &&
                  open.find("newqso") != std::string::npos && empty == "none" && markerSays().rfind("DL2XYZ, ", 0) == 0,
              "the next call is marked (%s); New QSO closed, no marker (%s) nor its legend (%s); open again, its legend (%s) and no marker (%s) "
              "until a call is typed (%s)",
              next.c_str(), closed.c_str(), legend.c_str(), open.c_str(), empty.c_str(), markerSays().c_str());
        enter(@"CALL", @"W0TEST");
        waitUntil([] { return markerSays().find("callbook") != std::string::npos; }, 5);
        enter(@"GRIDSQUARE", @"EM28");
        settle();
    }

    {  // The layer: its row in the Layers section; off, no marker, no legend, nothing for VoiceOver, and a key typed draws nothing.
        NSButton *box = interactivemap::mapBox(@"show", @"newqso");
        const std::string legend = legendLayers();
        const bool on = box && box.state == NSControlStateValueOn;
        interactivemap::setBox(box, false);
        settle();
        const std::string off = markerSays(), legendOff = legendLayers(), hit = hitAt(-95, 38.5);
        settle();
        gDraws.clear();
        enter(@"GRIDSQUARE", @"EM38");
        settle();
        const std::string drawn = layersDrawn();
        interactivemap::setBox(box, true);
        settle();
        CHECK(on && legend.find("newqso") != std::string::npos && off == "none" && legendOff.find("newqso") == std::string::npos &&
                  hit != "inhand newqso" && drawn == "none" && markerSays().find("at its grid square, EM38.") != std::string::npos &&
                  iniValue("mapShowNewQso") == "1",
              "its layer on at first (%d), in the legend (%s); off, no marker (%s), not in the legend (%s) nor under the pointer (%s), a key typed draws "
              "%s; on again: %s",
              on, legend.c_str(), off.c_str(), legendOff.c_str(), hit.c_str(), drawn.c_str(), markerSays().c_str());
        // A workflow, a Quick View and Night Mode know nothing of it: each leaves it as it is, off or on, and the map where it was.
        std::string changed;
        for (bool want : {false, true}) {
            interactivemap::setBox(box, want);
            const std::string before = mapPlace();
            auto check = [&](const char *what) {
                settle();
                if ((box.state == NSControlStateValueOn) != want || (markerSays() != "none") != want ||
                    iniValue("mapShowNewQso") != (want ? "1" : "0"))
                    changed += std::string(" ") + what + " changed it;";
                if (mapPlace() != before) changed += std::string(" ") + what + " moved the map (" + mapPlace() + ", was " + before + ");";
            };
            for (NSInteger w : {1, 0}) {
                interactivemap::wfBar.selectedSegment = w;
                [interactivemap::wfBar sendAction:interactivemap::wfBar.action to:interactivemap::wfBar.target];
                pump(0.2);
                check("a workflow");
            }
            NSTableView *quick = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
            for (NSInteger r = 0; r < std::min<NSInteger>(quick.numberOfRows, 4); ++r) {
                [quick selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
                [quick sendAction:quick.action to:quick.target];
                pump(0.2);
                check("a Quick View");
            }
            for (int k = 0; k < 2; ++k) {  // on, then off again
                run("Night Mode");
                check("Night Mode");
            }
            pump(0.3);
        }
        CHECK(changed.empty(), "a workflow, a Quick View and Night Mode each leave its layer as it is and the map where it was (%s)",
              changed.empty() ? "each" : changed.c_str());
    }

    {  // In every palette, on a flat map and the globe: the ring and the card stand out from the map under them; by Night (the last
       // palette), in red alone.
        enter(@"CALL", @"W0TEST"), enter(@"GRIDSQUARE", @"DM79ms");
        NSSegmentedControl *palettes = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
        NSButton *box = interactivemap::mapBox(@"show", @"newqso");
        auto pixels = [&](NSData *d, NSPoint at, int dx, int dy) {  // a pixel of the map as the window server shows it, by the view's points
            std::array<int, 3> out{-1, -1, -1};
            const CGFloat s = mapw.backingScaleFactor;
            const NSInteger w = std::lround(NSWidth(mapView.bounds) * s), h = std::lround(NSHeight(mapView.bounds) * s);
            const NSInteger x = (NSInteger)((at.x + dx) * s), y = h - 1 - (NSInteger)((at.y + dy) * s);
            if (d.length != (NSUInteger)(w * h * 4) || x < 0 || y < 0 || x >= w || y >= h) return out;
            const uint8_t *p = (const uint8_t *)d.bytes + (y * w + x) * 4;
            return std::array<int, 3>{p[0], p[1], p[2]};
        };
        std::string weak, tried;
        for (NSInteger globe : {0, 1}) {  // the Globe's item names the station's square
            interactivemap::pick(interactivemap::proj, globe ? [interactivemap::proj itemAtIndex:3].title : @"Equirectangular");
            interactivemap::showBox(-125, 25, -70, 50);
            for (NSInteger palette = 0; palette < palettes.segmentCount; ++palette) {
                palettes.selectedSegment = palette;
                [palettes sendAction:palettes.action to:palettes.target];
                interactivemap::setBox(box, false);
                settle();
                NSData *without = interactivemap::mapShown();
                interactivemap::setBox(box, true);
                settle();
                NSData *with = interactivemap::mapShown();
                const NSPoint at = [mapView convertPoint:pointFor(-104.9583, 39.75) fromView:nil];
                const std::string name = std::string(globe ? "globe " : "flat ") + std::to_string(palette);
                int least = 999;
                for (const auto &[dx, dy] : std::vector<std::pair<int, int>>{{0, 0}, {14, 0}, {-14, 0}, {0, 14}, {0, -14}, {23, 0}}) {
                    const std::array<int, 3> a = pixels(with, at, dx, dy), b = pixels(without, at, dx, dy);
                    least = std::min(least, std::max({std::abs(a[0] - b[0]), std::abs(a[1] - b[1]), std::abs(a[2] - b[2])}));
                }
                tried += (tried.empty() ? "" : ", ") + name + ": " + std::to_string(least);
                if (least < 60) weak += " " + name + " (" + std::to_string(least) + ");";
                if (palette == 4) {  // Night: red alone, all over the marker
                    int other = 0;
                    for (int dx = -18; dx <= 90; ++dx)
                        for (int dy = -18; dy <= 18; ++dy) {
                            const std::array<int, 3> a = pixels(with, at, dx, dy);
                            if (std::max(a[1], a[2]) > 8 && std::max(a[1], a[2]) > 0.6 * a[0]) ++other;
                        }
                    if (other) weak += " by Night " + std::to_string(other) + " pixels not red;";
                }
                picture(("marker-palette-" + std::to_string(palette) + (globe ? "-globe" : "")).c_str());
            }
        }
        CHECK(weak.empty(),
              "the marker stands out in every palette, flat and on the globe, by Night in red alone (its least change of the map under it, "
              "of 255: %s;%s)",
              tried.c_str(), weak.c_str());
        palettes.selectedSegment = 0;
        [palettes sendAction:palettes.action to:palettes.target];
        interactivemap::pick(interactivemap::proj, @"Equirectangular");
    }
    setHook(nullptr);
    enter(@"CALL", @""), enter(@"GRIDSQUARE", @"");
    [mapw performClose:nil];
    [qw performClose:nil];
}

#pragma mark - The Map moved to the contact

// A field of New QSO's left, as by Tab.
static void leave(NSString *field) {
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidEndEditingNotification object:qsoControl(qw, field)];
}

// Whether the marker at that place is wholly in the map view (its ring, 32 points across), clear of the legend and the zoom bar, and
// 16 points or more from each edge; `fromEdge`: how far its middle is from the nearest edge, in points.
static bool markerShows(double lon, double lat, double *fromEdge) {
    const NSPoint at = [mapView convertPoint:pointFor(lon, lat) fromView:nil];
    const NSRect b = mapView.bounds;
    *fromEdge = std::min({at.x - NSMinX(b), NSMaxX(b) - at.x, at.y - NSMinY(b), NSMaxY(b) - at.y});
    NSView *nav = viewWithIdentifier(mapw.contentView, @"map.nav");
    const NSRect bar = [mapView convertRect:nav.bounds fromView:nav], legend = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue;
    const NSRect ring = NSMakeRect(at.x - 16, at.y - 16, 32, 32);
    return *fromEdge >= 16 && !NSIntersectsRect(ring, bar) && !NSIntersectsRect(ring, legend);
}

// The map's zoom alone, as mapPlace() ends ("at 8.000x").
static std::string zoomOf(const std::string &place) { return place.substr(place.find(" at ")); }

void moves() {
    openNewQso();
    if (!openMap()) {
        CHECK(false, "the Interactive Map open");
        return;
    }
    setHook(counting);
    interactivemap::pick(interactivemap::proj, @"Equirectangular");
    const double home[] = {-104.9583, 39.75}, park[] = {-74.40, 40.70};  // W0TEST's home (the callbook's); US-1234
    double edge = 0;
    auto europe = [] { interactivemap::showBox(0, 40, 25, 56), settle(); };  // close in, all of it far from the US
    auto answered = [] { return waitUntil([] { return markerSays().find("callbook") != std::string::npos; }, 5); };  // and in view
    auto filled = [] {  // the lookup's answer, whether or not the marker is in view
        return waitUntil([] { return [qsoControl(qw, @"GRIDSQUARE").stringValue isEqualToString:@"DM79ms"]; }, 5);
    };
    auto empty = [] {
        for (NSString *f in @[ @"SIG_INFO", @"GRIDSQUARE", @"LAT", @"LON", @"CALL" ]) enter(f, @"");
        pump(0.8);  // the lookup of no call: what it filled taken back
    };

    {  // Out of view: each key moves nothing; the lookup's answer moves the map once, at once, by no more than it must, at its zoom.
        europe();
        const std::string before = mapPlace();
        gDraws.clear();
        std::string moved;
        for (NSString *typed in @[ @"W", @"W0", @"W0T", @"W0TE", @"W0TES", @"W0TEST" ]) {
            enter(@"CALL", typed);
            settle();
            if (mapPlace() != before) moved += std::string(" ") + typed.UTF8String + ": " + mapPlace() + ";";
        }
        leave(@"CALL");  // at once, with the callbook still to answer: its answer is waited for, not a first move to the country
        const std::string left = mapPlace();
        const int changes = gDraws["viewChanged"];
        const bool came = answered();
        const std::string after = mapPlace();  // in the turn the answer came: no animation
        const int once = gDraws["viewChanged"] - changes;
        settle();
        const bool shows = markerShows(home[0], home[1], &edge);
        CHECK(moved.empty() && left == before && came && after != before && after == mapPlace() && once == 1 &&
                  zoomOf(after) == zoomOf(before) && shows && edge >= 47.5 && edge < 110,
              "a call typed with its contact out of view: no key moves the map (%s), nor its field left while the callbook is asked; its answer does, "
              "once (%d) and at once, at its zoom (%s; was %s), until the marker is in by the margin and clear of the legend and the zoom bar (%d, "
              "%.0f points from the edge)",
              moved.empty() ? "none" : moved.c_str(), once, after.c_str(), before.c_str(), shows, edge);
        picture("move-after");
    }
    {  // In view: it stays. Moved away by the operator: it isn't pulled back for the same place, whichever field is left.
        const std::string there = mapPlace();
        enter(@"GRIDSQUARE", @"DM79lr");
        leave(@"GRIDSQUARE");
        const std::string near = mapPlace(), says = markerSays();
        europe();
        const std::string away = mapPlace();
        leave(@"GRIDSQUARE"), leave(@"CALL"), leave(@"MODE");
        pump(0.8);
        const std::string still = mapPlace();
        CHECK(near == there && still == away && away != there && says.find("at its grid square, DM79lr.") != std::string::npos,
              "a place in view moves nothing (%s); the map moved away by hand isn't pulled back for the same place (%s)", near.c_str(),
              still.c_str());
    }
    {  // Another place: a park typed key by key, then its field left.
        const std::string before = mapPlace();
        enter(@"GRIDSQUARE", @"");
        std::string moved;
        for (NSString *typed in @[ @"US-1", @"US-12", @"US-123", @"US-1234" ]) {
            enter(@"SIG_INFO", typed);
            settle();
            if (mapPlace() != before) moved += std::string(" ") + typed.UTF8String + ";";
        }
        leave(@"SIG_INFO");
        const std::string after = mapPlace();
        settle();
        const bool shows = markerShows(park[0], park[1], &edge);
        CHECK(moved.empty() && after != before && zoomOf(after) == zoomOf(before) && shows && edge >= 47.5,
              "a park typed key by key moves nothing (%s); its field left, the map goes there at its zoom (%s; %.0f points from the edge)",
              moved.empty() ? "none" : moved.c_str(), after.c_str(), edge);
    }
    {  // A drag under way when the answer comes: left alone, and not moved after it either. The same with the pointer pressed on the map.
        empty();
        europe();
        enter(@"CALL", @"W0TEST");
        const NSPoint mid = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)) toView:nil];
        [mapView mouseDown:interactivemap::mouse(NSEventTypeLeftMouseDown, mid, 1)];
        CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
        CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, 30);
        [mapView mouseDragged:[NSEvent eventWithCGEvent:e]];
        CFRelease(e);
        const std::string dragged = mapPlace();
        const bool came = filled();
        pump(0.1);
        const std::string during = mapPlace();
        [mapView mouseUp:interactivemap::mouse(NSEventTypeLeftMouseUp, mid, 1)];
        pump(0.3);
        const std::string after = mapPlace();
        // A field left by a click on the map: the press is the map's.
        enter(@"GRIDSQUARE", @"EM28");
        static NSEvent *press;
        press = interactivemap::mouse(NSEventTypeLeftMouseDown, mid, 1);
        Method m = class_getInstanceMethod(NSApplication.class, @selector(currentEvent));
        IMP was = method_setImplementation(m, imp_implementationWithBlock(^NSEvent *(id) { return press; }));
        leave(@"GRIDSQUARE");
        method_setImplementation(m, was);
        press = nil;
        const std::string pressed = mapPlace();
        CHECK(came && during == dragged && after == dragged && pressed == after,
              "a drag under way as the answer comes isn't interrupted (%s), nor is the map moved after it (%s), nor when a field is left by a press on the "
              "map (%s)",
              during.c_str(), after.c_str(), pressed.c_str());
    }
    {  // Night Mode, a workflow and the layer turned on choose nothing of where the map is.
        europe();
        const std::string before = mapPlace();
        std::string moved;
        for (const char *night : {"on", "off"}) {
            run("Night Mode");
            if (mapPlace() != before) moved += std::string(" Night Mode ") + night + " (" + mapPlace() + ");";
        }
        pump(0.3);
        NSButton *box = interactivemap::mapBox(@"show", @"newqso");
        interactivemap::setBox(box, false);
        enter(@"GRIDSQUARE", @"EM38");
        leave(@"GRIDSQUARE");
        const std::string off = mapPlace();
        interactivemap::setBox(box, true);
        settle();
        const std::string on = mapPlace();
        interactivemap::showBox(-125, 24, -62, 52), settle();
        CHECK(moved.empty() && off == before && on == before && markerSays().find("EM38") != std::string::npos,
              "Night Mode with a contact in hand moves nothing (%s); nor does anything while the layer is off (%s), nor turning it on "
              "(%s), though its marker shows again where the map has it in view (%s)",
              moved.empty() ? "each" : moved.c_str(), off.c_str(), on.c_str(), markerSays().c_str());
    }
    {  // Look up Off: a call typed with its contact out of view (its grid typed too), not left: the map goes to it at the pause (0.6 s
       // after the last key), when the call has settled for the Map as for the Operating Aids; no key moves it before.
        empty();
        NSStackView *row = lookupRow(qw);
        NSPopUpButton *look = row.arrangedSubviews.count > 1 ? (NSPopUpButton *)row.arrangedSubviews[1] : nil;
        auto lookUp = [&](NSInteger tag) {
            [look selectItemAtIndex:[look indexOfItemWithTag:tag]];
            [look sendAction:look.action to:look.target];
            pump(0.2);
        };
        lookUp(0);
        europe();
        const std::string before = mapPlace();
        enter(@"GRIDSQUARE", @"DM79ms");
        std::string moved;
        for (NSString *typed in @[ @"W", @"W0", @"W0T", @"W0TE", @"W0TES", @"W0TEST" ]) {
            enter(@"CALL", typed);
            settle();
            if (mapPlace() != before) moved += std::string(" ") + typed.UTF8String + ";";
        }
        const bool went = waitUntil([&] { return mapPlace() != before; }, 2);
        settle();
        const bool shows = markerShows(home[0], home[1], &edge);
        const std::string after = mapPlace();
        lookUp(2);  // QRZ.com again, as the run's ini has it
        empty();
        CHECK(look && moved.empty() && went && shows,
              "Look up Off, a call typed with its contact out of view and its field not left: no key moves the map (%s); at the pause it goes "
              "there (%s; was %s), the marker in view (%d)",
              moved.empty() ? "none" : moved.c_str(), after.c_str(), before.c_str(), shows);
    }
    {  // The globe: turned to it, at its zoom. The call logged and typed again is another contact: the map goes to it again.
        empty();
        interactivemap::pick(interactivemap::proj, [interactivemap::proj itemAtIndex:3].title);
        auto turnAway = [] {  // over the Indian Ocean: the US behind it
            SEL sel = NSSelectorFromString(@"centerOnLon:lat:");
            ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, sel, 80, -20);
            settle();
        };
        turnAway();
        const std::string before = mapPlace();
        enter(@"CALL", @"W0TEST");
        settle();
        const bool hidden = markerSays() == "none" && mapPlace() == before;  // behind the globe: not among the map's elements
        answered();
        const std::string after = mapPlace();
        settle();
        const bool shows = markerShows(home[0], home[1], &edge) && markerSays().find("callbook") != std::string::npos;
        picture("move-globe");
        turnAway();
        enter(@"BAND", @"20m"), enter(@"MODE", @"CW");
        [findButton(qw.contentView, @"Log QSO") performClick:nil];
        pump(0.8);
        const bool logged = H.doc.find("<CALL:6>W0TEST") != std::string::npos && mapPlace() == before;
        enter(@"CALL", @"W0TEST");
        const bool back = answered() && markerShows(home[0], home[1], &edge) && zoomOf(mapPlace()) == zoomOf(before);
        CHECK(hidden && after != before && zoomOf(after) == zoomOf(before) && shows && logged && back,
              "the globe: the marker behind it (%d) comes round as the callbook answers, at its zoom (%s; was %s; shows %d); logged, the map stays (%d); the "
              "same call again goes there again (%s)",
              hidden, after.c_str(), before.c_str(), shows, logged, mapPlace().c_str());
        interactivemap::pick(interactivemap::proj, @"Equirectangular");
    }
    {  // The Map opened with a contact in hand that has settled: there at once.
        empty();
        europe();
        [mapw performClose:nil];
        pump(0.3);
        const std::string closed = mapPlace();
        enter(@"CALL", @"W0TEST");
        waitUntil([] { return [qsoControl(qw, @"GRIDSQUARE").stringValue isEqualToString:@"DM79ms"]; }, 5);
        pump(0.1);
        const std::string meanwhile = mapPlace();
        gDraws.clear();
        openMap();
        settle();
        const bool shows = markerShows(home[0], home[1], &edge);
        CHECK(meanwhile == closed && shows && zoomOf(mapPlace()) == zoomOf(closed) && markerSays().find("callbook") != std::string::npos,
              "the Map closed, nothing is done for the contact; opened, it shows it (%d, %s): %s", shows, mapPlace().c_str(), markerSays().c_str());
    }
    {  // The Map's line for today: the last QSO's time as the Map writes times, its colon in its place. Today's QSOs the mode logged
       // (W0TEST, at the time it ran) are left out of the log meanwhile, so K2TOD, at a fixed time, is the last whatever the clock says.
        NSDateFormatter *utc = [[NSDateFormatter alloc] init];
        utc.dateFormat = @"yyyyMMdd";
        utc.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        utc.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        const std::string was = H.doc, day = [utc stringFromDate:NSDate.date].UTF8String;
        std::string log;  // the log without today's QSOs: each record kept unless dated today
        for (size_t at = 0, end; at < was.size(); at = end) {
            end = was.find("<EOR>", at);
            end = end == std::string::npos ? was.size() : end + 5;
            if (was.substr(at, end - at).find("<QSO_DATE:8>" + day) == std::string::npos) log += was.substr(at, end - at);
        }
        H.doc = log + "\n<CALL:5>K2TOD <QSO_DATE:8>" + day + " <TIME_ON:4>0854 <BAND:3>20m <MODE:2>CW <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        NSTextField *today = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.today");
        waitUntil([&] { return [today.stringValue containsString:@"K2TOD"]; }, 5);
        CHECK([today.stringValue containsString:@"the last at 08:54, K2TOD."], "the Map's line for today: %s", today.stringValue.UTF8String);
        H.doc = was;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }
    setHook(nullptr);
    empty();
    [mapw performClose:nil];
    [qw performClose:nil];
}

}  // namespace contactonmap
