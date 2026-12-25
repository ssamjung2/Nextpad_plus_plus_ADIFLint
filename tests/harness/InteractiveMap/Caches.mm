// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks of its kept drawing (Panels/Map/MapCaches.h: shapes kept on the plane, the lines' ends and colours,
// Map Detail's paths, the park labels' texts and places, the overlays' names): after each change that should make something it keeps
// stale (the workflow, a QSO added, a grid edited, a filter, Colour by, the palette, Night, the text size, Night Mode, a pan,
// a resize, the backing scale, the projection, the language, Map Detail there and gone), the Map's picture is, byte for byte, the
// one it draws with nothing kept, as a newly opened Map draws it. Each change shows in the picture, so a cache that missed it would not.
//
// Needs:    POTA's park list (pota).
// Leaves:   the document, the layers, the view, the workflow and the language as they were.

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

namespace {

// The map as drawn now, at `scale` pixels a point (the window's by default), as bytes.
NSData *picture(CGFloat scale = 0) {
    NSBitmapImageRep *rep = drawnImage(mapView, scale > 0 ? scale : mapw.backingScaleFactor);
    return rep ? [NSData dataWithBytes:rep.bitmapData length:(NSUInteger)(rep.bytesPerRow * rep.pixelsHigh)] : [NSData data];
}

// The map as drawn with nothing kept: what a newly opened Map draws.
NSData *pictureAfresh(CGFloat scale = 0) {
    ((void (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"dropCachesForTests"));
    return picture(scale);
}

void segment(NSString *ident, NSInteger i) {
    NSSegmentedControl *bar = (NSSegmentedControl *)mapControl(ident);
    if (!bar || bar.selectedSegment == i) return;
    bar.selectedSegment = i;
    [bar sendAction:bar.action to:bar.target];
    pump(0.2);
}

NSInteger segmentNow(NSString *ident) { return ((NSSegmentedControl *)mapControl(ident)).selectedSegment; }

// The document changed as the editor would tell of it, and the Map followed (its picture changed, up to a few seconds).
void edited(const std::string &doc, NSData *was) {
    H.doc = doc;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    waitUntil([&] { return ![picture() isEqualToData:was]; }, 5);
    pump(0.2);
}

// A log for these checks: from EN52wa to the north-east of the US and Ontario, with states and counties, a park hunted (US-1234,
// in the fixtures' park list), an activation (US-2004), three Caribbean entities the fixtures' country file has (Jamaica and
// Trinidad, their land shaded; Barbados, a dot), and a line to each.
const char *const kLog =
    "caches\n<ADIF_VER:5>3.1.7\n<EOH>\n"
    "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN31pr <MY_GRIDSQUARE:6>EN52wa <STATE:2>CT "
    "<LOTW_QSL_RCVD:1>Y <EOR>\n"
    "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:6>FN20sq <MY_GRIDSQUARE:6>EN52wa <STATE:2>NJ "
    "<CNTY:8>NJ,Morris <POTA_REF:7>US-1234 <EOR>\n"
    "<CALL:5>N3XYZ <QSO_DATE:8>20261010 <TIME_ON:4>0100 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:6>FN10ab <MY_GRIDSQUARE:6>EN52wa <STATE:2>PA "
    "<CNTY:12>PA,Lancaster <QSL_RCVD:1>Y <EOR>\n"
    "<CALL:6>KA2ABC <QSO_DATE:8>20261010 <TIME_ON:4>0130 <BAND:3>15m <MODE:2>CW <GRIDSQUARE:4>FN30 <MY_GRIDSQUARE:6>EN52wa <STATE:2>NY "
    "<CNTY:9>NY,Suffolk <EOR>\n"
    "<CALL:6>VE3XYZ <QSO_DATE:8>20261011 <TIME_ON:4>1500 <BAND:3>40m <MODE:3>SSB <GRIDSQUARE:6>FN03hp <MY_GRIDSQUARE:6>EN52wa <EOR>\n"
    "<CALL:4>W8AA <QSO_DATE:8>20261011 <TIME_ON:4>1600 <BAND:3>20m <MODE:3>FT8 <GRIDSQUARE:4>EN91 <MY_GRIDSQUARE:6>EN52wa <STATE:2>OH "
    "<EQSL_QSL_RCVD:1>Y <EOR>\n"
    "<CALL:5>W9ACT <QSO_DATE:8>20261012 <TIME_ON:4>1300 <BAND:3>40m <MODE:2>CW <GRIDSQUARE:4>FN21 <MY_GRIDSQUARE:6>EN52vc "
    "<MY_POTA_REF:7>US-2004 <EOR>\n"
    "<CALL:5>6Y5AB <QSO_DATE:8>20261012 <TIME_ON:4>1400 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:6>FK18ab <MY_GRIDSQUARE:6>EN52wa "
    "<LOTW_QSL_RCVD:1>Y <EOR>\n"
    "<CALL:5>8P6AA <QSO_DATE:8>20261012 <TIME_ON:4>1410 <BAND:3>15m <MODE:2>CW <GRIDSQUARE:4>FK93 <MY_GRIDSQUARE:6>EN52wa <EOR>\n"
    "<CALL:5>9Y4AA <QSO_DATE:8>20261012 <TIME_ON:4>1420 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:4>FK90 <MY_GRIDSQUARE:6>EN52wa <EOR>\n";

}  // namespace

#pragma mark - The kept drawing made stale

void caches() {
    openPanel(@"map");
    pump(0.2);
    if (!mapw || ![mapView respondsToSelector:NSSelectorFromString(@"dropCachesForTests")]) {
        CHECK(false, "the Map's view can drop what it keeps (dropCachesForTests)");
        return;
    }
    // Each check: the picture (everything kept from drawing it), the change, the picture again, then with nothing kept.
    auto follows = [&](const char *what, const std::function<void()> &change, CGFloat scale = 0) {
        NSData *before = picture(scale);
        change();
        waitUntil([&] { return ![picture(scale) isEqualToData:before]; }, 3);  // a change the Map takes up a moment later
        NSData *kept = picture(scale), *fresh = pictureAfresh(scale);
        bool changed = ![kept isEqualToData:before], same = [kept isEqualToData:fresh];
        CHECK(changed && same, "the Map's kept drawing follows %s: the picture changed (%d) and is the one drawn with nothing kept (%d)", what,
              changed, same);
    };
    NSInteger workflowWas = segmentNow(@"map.workflow");
    if (workflowWas != 0) follows("the workflow (History)", [] { segment(@"map.workflow", 0); });  // the log, no spots
    // The map on a log of its own, with what keeps something shown: the lines, the worked squares, entities, states and counties,
    // the CQ zones and US states outlined and named, the parks and their labels.
    std::string docWas = H.doc, pathWas = H.path;
    H.doc = kLog;
    H.path = std::string(tmp.UTF8String) + "/caches.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    waitUntil([] { return [mapSummary() hasPrefix:@"10 grid squares"]; }, 10);
    std::vector<std::pair<NSButton *, NSControlStateValue>> boxesWas;
    for (NSString *ident in @[ @"map.lines", @"map.show.grid", @"map.show.countries", @"map.show.states", @"map.show.counties",
                               @"map.overlay.cq", @"map.labels.cq", @"map.overlay.states", @"map.labels.states", @"map.show.pota",
                               @"map.overlay.pota", @"map.labels.pota", @"map.show.spots", @"map.contacts", @"map.greyline", @"map.daynight",
                               @"map.aurora", @"map.beacons", @"map.spotheat" ]) {
        NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, ident);
        if (!b) continue;
        boxesWas.emplace_back(b, b.state);
        // Off: what follows the clock (the spots' ages, the sun, the aurora's fetch, the beacons' turns), which two pictures a moment
        // apart could draw differently.
        bool off = [@[ @"map.show.spots", @"map.contacts", @"map.greyline", @"map.daynight", @"map.aurora", @"map.beacons", @"map.spotheat" ]
            containsObject:ident];
        setBox(b, !off);
    }
    NSPopUpButton *bandPopup = findPopupWith(mapw.contentView, @"All bands");
    NSString *colourWas = colour.titleOfSelectedItem, *projWas = proj.titleOfSelectedItem;
    NSInteger paletteWas = segmentNow(@"map.palette");
    segment(@"map.palette", 0);
    pick(proj, @"Equirectangular");
    auto east = [] { showBox(-84, 9, -58, 46); };  // the east of North America and the Caribbean, at about 6x
    east();
    CHECK([mapSummary() hasPrefix:@"10 grid squares"] && [mapSummary() containsString:@"3 DXCC"],
          "the kept drawing's checks: the Map on their own log (%s)", mapSummary().UTF8String);
    {  // On the Air, its own layers (the clock's off: the sun's shading moves between two pictures; put back before History again)
        std::vector<std::pair<NSButton *, NSControlStateValue>> liveWas;
        follows("the workflow (On the Air)", [&] {
            segment(@"map.workflow", 1);
            for (NSString *ident in @[ @"map.greyline", @"map.daynight", @"map.labels.spots" ])
                if (NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, ident)) liveWas.emplace_back(b, b.state), setBox(b, false);
        });
        follows("the workflow (History)", [&] {
            for (const auto &[b, state] : liveWas) setBox(b, state == NSControlStateValue(NSControlStateValueOn));
            segment(@"map.workflow", 0);
        });
        east();
    }

    std::string log = kLog;
    follows("a QSO added", [&] {
        edited(log + "<CALL:5>K2NEW <QSO_DATE:8>20261013 <TIME_ON:4>1700 <BAND:3>40m <MODE:2>CW <GRIDSQUARE:6>FN12ab <MY_GRIDSQUARE:6>EN52wa "
                     "<STATE:2>NY <EOR>\n",
               picture());
    });
    follows("a grid edited", [&] {
        std::string edit = H.doc;
        edit.replace(edit.find("FN31pr"), 6, "FN42hn");
        edited(edit, picture());
    });
    follows("a filter (40m)", [&] { pick(bandPopup, @"40m"); });
    follows("a filter cleared", [&] { [bandPopup selectItemAtIndex:0], [bandPopup sendAction:bandPopup.action to:bandPopup.target]; });
    follows("Colour by (band)", [&] { pick(colour, @"Colour by band"); });
    follows("the palette (colour-blind safe)", [] { segment(@"map.palette", 1); });
    follows("the palette (Night)", [] { segment(@"map.palette", 4); });
    follows("the palette (standard)", [] { segment(@"map.palette", 0); });
    {  // the text size: the other one, then back
        NSString *textWas = [((NSPopUpButton *)mapDisplayControl(@"textsize")).titleOfSelectedItem copy] ?: @"Standard";
        NSString *other = [textWas isEqualToString:@"Large"] ? @"Standard" : @"Large";
        follows([NSString stringWithFormat:@"the text size (%@)", other].UTF8String, [&] { mapDisplayPick(@"textsize", other); });
        follows([NSString stringWithFormat:@"the text size (%@)", textWas].UTF8String, [&] { mapDisplayPick(@"textsize", textWas); });
        closeMapDisplay();
    }
    follows("Night Mode on (its Night palette)", [] { run("Night Mode"); });
    follows("Night Mode off", [] { run("Night Mode"); });
    showBox(-81, 38.5, -70, 45);  // the north-east, past 12x: Map Detail's paths too
    follows("the view panned (past 12x)", [] {
        SEL sel = NSSelectorFromString(@"mouseDragged:");
        CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
        CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, 140);
        CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, -60);
        ((void (*)(id, SEL, NSEvent *))objc_msgSend)(mapView, sel, [NSEvent eventWithCGEvent:e]);
        CFRelease(e);
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, NSMakePoint(400, 400), 1)];
    });
    east();
    follows("the view resized", [] {
        NSSize s = mapw.contentView.frame.size;
        [mapw setContentSize:NSMakeSize(s.width + 120, s.height + 80)];
        [mapw.contentView layoutSubtreeIfNeeded];
    });
    follows("the view resized back", [] {
        NSSize s = mapw.contentView.frame.size;
        [mapw setContentSize:NSMakeSize(s.width - 120, s.height - 80)];
        [mapw.contentView layoutSubtreeIfNeeded];
    });
    {  // the backing scale: a picture at 1x after the window's, then the window's again
        NSData *kept = picture(1), *fresh = pictureAfresh(1);
        picture();
        NSData *back = picture(), *backFresh = pictureAfresh();
        CHECK([kept isEqualToData:fresh] && [back isEqualToData:backFresh],
              "the Map's kept drawing follows the backing scale: at 1x after 2x (%d) and back (%d), the pictures drawn with nothing kept",
              [kept isEqualToData:fresh], [back isEqualToData:backFresh]);
    }
    follows("the projection (Mercator)", [] { pick(proj, @"Mercator"); });
    follows("the projection (the globe)", [] { pick(proj, [proj itemAtIndex:3].title); });
    follows("the globe turned", [] { showBox(-81, 38.5, -70, 45); });
    follows("the projection (Equirectangular)", [] { pick(proj, @"Equirectangular"); });
    east();
    follows("the language (German)", [] {
        setenv("ADIFLINT_TEST_HOST_LANGUAGE", "de", 1);
        [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
        pump(0.3);
    });
    follows("the language (English)", [] {
        unsetenv("ADIFLINT_TEST_HOST_LANGUAGE");
        [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
        pump(0.3);
    });
    {  // Map Detail: a region as a download leaves it, a build's file in the settings folder's maps (the fixtures' made-up build,
       // Testville), which the Map finds when it draws (Services/MapDetail.h: regions()); drawn over the 1:10m land; then gone.
        showBox(-89.43, 43.05, -89.35, 43.09);  // Testville (a region's view is 8 degrees across at least), then a town's worth
        zoomMap(16);
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *maps = [tmp stringByAppendingPathComponent:@"maps"];
        NSString *kept = [maps stringByAppendingPathComponent:@"Wisconsin z15 20261018.pmtiles"];
        NSString *build = [@(argv[2]) stringByAppendingPathComponent:@"mapdetail/20261018.pmtiles"];
        [fm createDirectoryAtPath:maps withIntermediateDirectories:YES attributes:nil error:nil];
        follows("Map Detail downloaded", [&] { [fm copyItemAtPath:build toPath:kept error:nil]; });
        follows("Map Detail removed", [&] { [fm removeItemAtPath:kept error:nil]; });
    }

    // As it was: the document, the boxes, the popups, the palette, the workflow, the view.
    H.doc = docWas, H.path = pathWas;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    for (const auto &[b, state] : boxesWas)
        if (b.state != state) setBox(b, state == NSControlStateValueOn);
    if (colourWas) pick(colour, colourWas);
    if (projWas) pick(proj, projWas);
    segment(@"map.palette", paletteWas);
    if (workflowWas != 0) {  // the clock's layers off for its two pictures, as On the Air's above (the sun moves between them); put back
        std::vector<std::pair<NSButton *, NSControlStateValue>> liveWas;
        follows("the workflow (back)", [&] {
            segment(@"map.workflow", workflowWas);
            for (NSString *ident in @[ @"map.greyline", @"map.daynight", @"map.labels.spots" ])
                if (NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, ident))
                    liveWas.emplace_back(b, b.state), setBox(b, false);
        });
        for (const auto &[b, state] : liveWas) setBox(b, state == NSControlStateValue(NSControlStateValueOn));
    }
    [findButton(mapw.contentView, @"World") performClick:nil];
}

}  // namespace interactivemap
