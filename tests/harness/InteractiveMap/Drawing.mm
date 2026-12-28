// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's drawing checks: each projection draws and still finds its square; lines to contacts in their markers'
// colours; Map Display's page in Settings' look, its Shape popup and Reset to Defaults; Fit Log; the globe turned by keys and
// brought home; Region; the layers' rows and the zones on the globe; the palettes, day and night, Night (red); terrain on every
// projection, and its kept grey images; space weather, the aurora and the NCDXF beacons.
//
// Needs:    the Map open on the map log (opening), for drawing(); terrain() and propagation() follow it.
// Never:    the network: space weather and the aurora come from the lookup fixtures' NOAA SWPC files.

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

NSButton *linesBox;
NSButton *cqBox, *ituBox, *statesBox;

NSBitmapImageRep *mapImage() {
    return drawnImage(mapView, mapView.window.backingScaleFactor);  // at the screen's scale, as it shows
}

NSColor *colourAt(NSBitmapImageRep *rep, NSPoint at) {
    return drawnColour(rep, mapView, [mapView convertPoint:at fromView:nil]);
}

double colourGap(NSColor *a, NSColor *b) {
    if (!a || !b) return 9.0;
    return (double)std::max({std::fabs(a.redComponent - b.redComponent), std::fabs(a.greenComponent - b.greenComponent),
                             std::fabs(a.blueComponent - b.blueComponent)});
}

// On the globe, what the floating controls leave clear is centred on the view's middle (MapView.mm's clearRect).
double regionMiddle(double lon, double lat) {
    [mapw.contentView layoutSubtreeIfNeeded];  // laid out first: the status line can change its height
    NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
    NSPoint p = pointFor(lon, lat), m = [mapView convertPoint:NSMakePoint(NSMidX(clear), NSMidY(clear)) toView:nil];
    return std::hypot(p.x - m.x, p.y - m.y);
}

#pragma mark - Projections, colours, lines, the globe, regions

void drawing() {
    auto brightness = [&](NSBitmapImageRep *rep, NSPoint at) {  // the mean over 5 by 5 points
        double sum = 0;
        int n = 0;
        for (int dx = -2; dx <= 2; ++dx)
            for (int dy = -2; dy <= 2; ++dy)
                if (NSColor *c = colourAt(rep, NSMakePoint(at.x + dx, at.y + dy)))
                    sum += (c.redComponent + c.greenComponent + c.blueComponent) / 3, ++n;
        return n ? sum / n : -1;
    };
    auto clickFn31 = [&]() {
        [findButton(mapw.contentView, @"Fit Log") performClick:nil];
        NSPoint at = pointFor(-72.4, 41.8);  // FN31's north-east, clear of W2CD's park badge (US-1234, New Jersey)
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
        return [qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"K1AB"];
    };
    pick(proj, @"Equal Earth");
    CHECK(clickFn31(), "Equal Earth: a click on FN31 lists K1AB");
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-equal-earth");
    {  // the zones on a flat world map: those across the 180th meridian end at the map's edges
        NSButton *cq = findButton(mapw.contentView, @"CQ zones");
        cq.state = NSControlStateValueOn;
        [cq sendAction:cq.action to:cq.target];
        snapshot(mapw, "map-equal-earth-zones");
        cq.state = NSControlStateValueOff;
        [cq sendAction:cq.action to:cq.target];
    }
    pick(proj, @"Mercator");
    CHECK(clickFn31(), "Mercator: a click on FN31 lists K1AB");
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-mercator");
    pick(proj, [proj itemAtIndex:3].title);
    linesBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines");
    CHECK(!mapDisplayControl(@"line").enabled && linesBox.state == NSControlStateValueOff && (setBox(linesBox, true), true) &&
              mapDisplayControl(@"line").enabled && mapDisplayPick(@"line", @"Dashed") && mapDisplayPick(@"width", @"Thick") &&
              mapDisplayControl(@"arcs").enabled &&
              ((NSSwitch *)mapDisplayControl(@"arcs")).state == NSControlStateValueOn,
          "Lines to contacts (Markers), then their style and width (Style Options); arching over the globe starts on");
    CHECK(mapDisplaySet(@"rings", true), "distance rings on");
    if (NSView *sp = mapDisplayPage()) {
        NSView *page = viewWithIdentifier(mapDisplayWindow().contentView, @"settings.page.map-display");
        [mapDisplayWindow().contentView layoutSubtreeIfNeeded];
        NSRect within = [page convertRect:page.bounds toView:nil];
        std::string outside;
        for (NSString *g in @[ @"colours", @"markers", @"areas", @"lines", @"spots", @"parks", @"sun", @"satellites", @"satellitetracks", @"map" ]) {
            NSView *group = viewWithIdentifier(sp, [@"settings.mapdisplay." stringByAppendingString:g]);
            NSRect at = [group convertRect:group.bounds toView:nil];
            if (!group || NSMinX(at) < NSMinX(within) - 0.5 || NSMaxX(at) > NSMaxX(within) + 0.5) outside += std::string(" ") + g.UTF8String;
        }
        CHECK(overlaps(sp) == 0 && mapDisplayControl(@"palette") && mapDisplayControl(@"daynight") && mapDisplayControl(@"reset") &&
                  outside.empty(),
              "Map Display: Settings' page, its groups within it (outside:%s), with no overlaps (%d)", outside.c_str(), overlaps(sp));
        {  // Settings' own look: each group open, its heading summing up its popups' choices; each popup in a row beside its name
           // at Settings' 260 points, each switch a mini switch at a row's end beside its name; Reset at the page's foot, after them.
            std::string said, off;
            bool summed = groupsSaid(page, &said);
            NSMutableArray *popups = [NSMutableArray array], *switches = [NSMutableArray array];
            collect(page, NSPopUpButton.class, popups);
            collect(page, NSSwitch.class, switches);
            auto inRow = [&](NSControl *c) {
                NSStackView *row = [c.superview isKindOfClass:NSStackView.class] ? (NSStackView *)c.superview : nil;
                NSTextField *name = settingRowName(row);  // Settings' row: its name over its note
                NSRect n = [name convertRect:name.bounds toView:nil], at = [c convertRect:c.bounds toView:nil];
                NSRect whole = [row convertRect:row.bounds toView:nil];
                bool ok = row && row.orientation == NSUserInterfaceLayoutOrientationHorizontal && name.stringValue.length &&
                          NSMaxX(n) <= NSMinX(at) && std::fabs(NSMidY(whole) - NSMidY(at)) < 2 && std::fabs(NSMaxX(at) - NSMaxX(whole)) < 1 &&
                          ([c isKindOfClass:NSSwitch.class] ? c.controlSize == NSControlSizeMini : std::fabs(NSWidth(at) - 260) < 0.5);
                if (!ok) off += std::string(" ") + (c.identifier.UTF8String ?: "?");
            };
            for (NSControl *c in popups) inRow(c);
            for (NSControl *c in switches) inRow(c);
            NSView *reset = viewWithIdentifier(page, @"settings.mapdisplay.reset"),
                   *last = viewWithIdentifier(page, @"settings.mapdisplay.map");
            bool foot = reset && last && NSMaxY([reset convertRect:reset.bounds toView:nil]) < NSMinY([last convertRect:last.bounds toView:nil]);
            CHECK(summed && popups.count == 23 && switches.count == 14 && off.empty() && foot,
                  "Map Display in Settings' look: its 10 groups open, each heading its popups' choices (%s); %zu popups and %zu mini switches, "
                  "each in a row beside its name (not:%s); Reset at the foot (%d)",
                  said.c_str(), (size_t)popups.count, (size_t)switches.count, off.c_str(), foot);
        }
        snapshotView(page, "settings-map-display");
        {  // The Shape popup: "By layer" first, the shapes it gives each layer in its tooltip, as the Map
           // draws them (MapView.mm's marker:at:size:); each choice kept as its index, as the Map reads mapMarkerShape. By layer after.
            NSPopUpButton *shape = (NSPopUpButton *)mapDisplayControl(@"shape");
            NSArray *items = [shape isKindOfClass:NSPopUpButton.class] ? shape.itemTitles : @[];
            NSString *tip = @"By layer: DXCC entities as dots, POTA parks (at the QSO's grid) as triangles, the other programs (WWFF, SOTA, "
                            @"IOTA and the rest) as diamonds. With All squares, contacts shown as dots are squares too";
            NSString *heading = groupSummary(page, @"markers");
            std::string kept;
            for (NSString *t in @[ @"All circles", @"All squares", @"By layer" ])
                kept += std::string(kept.empty() ? "" : ", ") + t.UTF8String + (mapDisplayPick(@"shape", t) ? " " : " (not chosen) ") +
                        iniValue("mapMarkerShape");
            bool firstByLayer = [items isEqualToArray:@[ @"By layer", @"All circles", @"All squares" ]];
            CHECK(firstByLayer && [shape.toolTip isEqualToString:tip] && [heading isEqualToString:@"Medium · By layer · Pins"] &&
                      kept == "All circles 1, All squares 2, By layer 0",
                  "Map Display's Shape: %s; its tooltip the shapes by layer (%s); the Markers heading %s; each choice kept as its index (%s)",
                  [items componentsJoinedByString:@", "].UTF8String, shape.toolTip.UTF8String ?: "none", heading.UTF8String ?: "none",
                  kept.c_str());
        }
        {  // Reset to Defaults at the foot's trailing edge: its right edge on the groups' (their cards' edge), its left edge right of
           // its row's middle; as the page shows, and at Settings' least width. Settings' size put back after.
            NSWindow *sw = mapDisplayWindow();
            NSRect was = sw.frame;
            auto atFoot = [&](std::string *said) {
                [sw.contentView layoutSubtreeIfNeeded];
                NSView *reset = viewWithIdentifier(page, @"settings.mapdisplay.reset");
                NSRect at = [reset convertRect:reset.bounds toView:nil], row = [reset.superview convertRect:reset.superview.bounds toView:nil];
                CGFloat edge = -1;  // the groups' trailing edge, when the eight share it
                bool shared = true;
                for (NSString *g in @[ @"colours", @"markers", @"areas", @"lines", @"spots", @"parks", @"sun", @"satellites", @"satellitetracks", @"map" ]) {
                    NSView *group = viewWithIdentifier(page, [@"settings.mapdisplay." stringByAppendingString:g]);
                    CGFloat x = group ? NSMaxX([group convertRect:group.bounds toView:nil]) : -1;
                    if (edge < 0) edge = x;
                    else shared &= std::fabs(x - edge) < 0.5;
                }
                char text[200];
                std::snprintf(text, sizeof text, "%.0f wide: its right edge %.1f, the groups' %.1f%s; its left edge %.1f, its row's middle %.1f",
                              NSWidth(sw.contentView.frame), NSMaxX(at), edge, shared ? "" : " (not shared)", NSMinX(at), NSMidX(row));
                *said += std::string(said->empty() ? "" : "; at Settings' least width, ") + text;
                return reset && shared && std::fabs(NSMaxX(at) - edge) <= 1 && NSMinX(at) > NSMidX(row);
            };
            std::string said;
            bool shown = atFoot(&said);
            [sw setContentSize:NSMakeSize(sw.contentMinSize.width, NSHeight(sw.contentView.frame))];
            bool least = atFoot(&said);
            [sw setFrame:was display:NO];
            [sw.contentView layoutSubtreeIfNeeded];
            CHECK(shown && least, "Map Display: Reset to Defaults at the foot's trailing edge (%s)", said.c_str());
        }
    } else {
        CHECK(false, "Map Display opens");
    }
    {  // each line is its contact's marker colour: K1AB's pin, and the middle of the line to it from EN52wa
        setBox(contactsBox, true);
        pick(proj, @"Equirectangular");
        mapDisplayPick(@"line", @"Solid"), mapDisplayPick(@"strength", @"Solid");
        [findButton(mapw.contentView, @"Fit Log") performClick:nil];
        NSPoint head = pointFor(-72.7083, 41.7292);
        head.y += 8.8;
        NSColor *pin = colourAt(mapImage(), head);
        // The great circle's midpoint: the two places as unit vectors, averaged.
        double la1 = 42.0208 * M_PI / 180, lo1 = -88.125 * M_PI / 180, la2 = 41.7292 * M_PI / 180, lo2 = -72.7083 * M_PI / 180;
        double x = std::cos(la1) * std::cos(lo1) + std::cos(la2) * std::cos(lo2),
               y = std::cos(la1) * std::sin(lo1) + std::cos(la2) * std::sin(lo2), z = std::sin(la1) + std::sin(la2);
        double midLat = std::atan2(z, std::hypot(x, y)) * 180 / M_PI, midLon = std::atan2(y, x) * 180 / M_PI;
        for (int i = 0; i < 3; ++i) {
            NSPoint at = pointFor(midLon, midLat);
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
        }
        NSBitmapImageRep *img = mapImage();
        NSPoint mid = pointFor(midLon, midLat);
        double best = 9;
        for (int dx = -3; dx <= 3; ++dx)
            for (int dy = -3; dy <= 3; ++dy) best = std::min(best, colourGap(colourAt(img, NSMakePoint(mid.x + dx, mid.y + dy)), pin));
        CHECK(pin && best < 0.08, "the line to K1AB is its pin's colour (%.3f apart; pin %.2f %.2f %.2f)", best, pin.redComponent,
              pin.greenComponent, pin.blueComponent);
        snapshot(mapw, "map-line-colour");
        mapDisplayPick(@"line", @"Dashed"), mapDisplayPick(@"strength", @"Medium");
        setBox(contactsBox, false);
        pick(proj, [proj itemAtIndex:3].title);
    }
    // Fit Log fits the farthest QSO around home, where FN20's park sits beside FN31: zoom in on FN31 first (double-clicks turn the
    // globe toward the pointer, keeping FN31 under it).
    [findButton(mapw.contentView, @"Fit Log") performClick:nil];
    for (int i = 0; i < 2; ++i) {
        NSPoint at = pointFor(-73, 41.5);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
    }
    NSPoint fn31Now = pointFor(-73, 41.5);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, fn31Now, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, fn31Now, 1)];
    CHECK([qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"K1AB"],
          "globe: zoomed in on FN31, a click lists K1AB");
    CHECK([labelContaining(mapw.contentView, @"FN31:") containsString:@"from EN52WA"], "the status gives distance and bearing from home: %s",
          labelContaining(mapw.contentView, @"FN31:").UTF8String);
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-globe");
    // The globe turns: the arrow keys (as a drag) move the centre off home; World brings it back.
    NSPoint middle = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)) toView:nil];
    auto homeAtMiddle = [&]() {
        NSPoint h = pointFor(-88.125, 42.0208);  // EN52WA's centre, the log's MY_GRIDSQUARE
        return std::hypot(h.x - middle.x, h.y - middle.y) < 3;
    };
    NSString *right = [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                windowNumber:mapw.windowNumber context:nil characters:right charactersIgnoringModifiers:right
                                   isARepeat:NO keyCode:124];
    CHECK(homeAtMiddle(), "the globe starts on home");
    for (int i = 0; i < 6; ++i) [mapView keyDown:key];
    CHECK(!homeAtMiddle() && zoomShown() == "1.0×", "turned: home is no longer the centre");
    [findButton(mapw.contentView, @"+") performClick:nil];
    [findButton(mapw.contentView, @"+") performClick:nil];
    [mapw.contentView layoutSubtreeIfNeeded];
    snapshot(mapw, "map-globe-turned");
    [findButton(mapw.contentView, @"World") performClick:nil];
    CHECK(homeAtMiddle(), "World turns the globe back to home");
    // To the far side, over New Zealand: Eurasia wraps round behind, so only its south-east shows (filled on the right side of its
    // coast), and home is hidden.
    auto press = [&](unichar k, int times) {
        NSString *ch = [NSString stringWithFormat:@"%C", k];
        NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                  windowNumber:mapw.windowNumber context:nil characters:ch charactersIgnoringModifiers:ch isARepeat:NO keyCode:0];
        for (int i = 0; i < times; ++i) [mapView keyDown:e];
    };
    [findButton(mapw.contentView, @"+") performClick:nil];
    [findButton(mapw.contentView, @"+") performClick:nil];
    press(NSDownArrowFunctionKey, 20);
    press(NSLeftArrowFunctionKey, 17);
    [findButton(mapw.contentView, @"−") performClick:nil];
    [findButton(mapw.contentView, @"−") performClick:nil];
    NSPoint homeNow = pointFor(-88.125, 42.0208);
    CHECK(!homeAtMiddle() && homeNow.x < -1e5 && zoomShown() == "1.0×", "the far side: home is behind the globe");
    snapshot(mapw, "map-globe-far-side");
    [findButton(mapw.contentView, @"World") performClick:nil];
    CHECK(homeAtMiddle(), "World comes home from the far side");
    // Region: the globe turns to face Africa and zooms to it; on a flat map, Europe fills the view.
    CHECK(menuAction(regionMenu, @"Africa") && regionMiddle(16.5, 1) < 3 && std::atof(zoomShown().c_str()) > 1.2,
          "Region → Africa turns the globe to face it (%.1f px off, %s)", regionMiddle(16.5, 1), zoomShown().c_str());
    snapshot(mapw, "map-globe-africa");
    // Overlays: CQ and ITU zones on the globe, then US states on a flat map.
    cqBox = mapBox(@"overlay", @"cq"), ituBox = mapBox(@"overlay", @"itu"), statesBox = mapBox(@"overlay", @"states");
    CHECK(cqBox && ituBox && statesBox && cqBox.state == NSControlStateValueOff, "the overlay boxes, off at first");
    // A row per layer: its Show, Overlay and Labels boxes side by side, under their titles; a Labels box works while its layer shows.
    // Cities has no Show.
    NSButton *gridShow = mapBox(@"show", @"grid"), *gridBox = mapBox(@"overlay", @"grid");
    NSButton *gridLabels = mapBox(@"labels", @"grid"), *cqLabels = mapBox(@"labels", @"cq"), *cqShow = mapBox(@"show", @"cq");
    CHECK(gridShow && gridBox && gridLabels && cqLabels && cqShow && gridBox != gridLabels && gridLabels.enabled && !cqLabels.enabled &&
              cqLabels.state == NSControlStateValueOn && !mapBox(@"show", @"cities") && mapBox(@"overlay", @"cities") &&
              !findButton(mapw.contentView, @"Maidenhead grid") && !findButton(mapw.contentView, @"Worked squares") &&
              std::fabs(NSMidY(gridBox.frame) - NSMidY(gridLabels.frame)) < 1 &&
              std::fabs(NSMidY(gridShow.frame) - NSMidY(gridBox.frame)) < 1 &&
              NSMaxX(gridShow.frame) < NSMinX(gridBox.frame) && NSMaxX(gridBox.frame) < NSMinX(gridLabels.frame) &&
              std::fabs(NSMidX(cqBox.frame) - NSMidX(gridBox.frame)) < 1 &&
              std::fabs(NSMidX(cqLabels.frame) - NSMidX(gridLabels.frame)) < 1 &&
              std::fabs(NSMidY(cqShow.frame) - NSMidY(gridShow.frame)) > 10,
          "the layers: a row each with Show, Overlay and Labels side by side; Labels off while its layer is");
    for (NSButton *bx in @[ cqBox, ituBox ]) {
        bx.state = NSControlStateValueOn;
        [bx sendAction:bx.action to:bx.target];
    }
    CHECK(cqLabels.enabled, "CQ zones on: its Labels box works");
    [findButton(mapw.contentView, @"World") performClick:nil];
    snapshot(mapw, "map-globe-zones");
    [findButton(mapw.contentView, @"World") performClick:nil];
    pick(colour, @"Colour by band");
    {  // the colour-blind safe palette by band, with contacts
        NSButton *cb = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.contacts");
        cb.state = NSControlStateValueOn;
        [cb sendAction:cb.action to:cb.target];
        CHECK(mapDisplayPick(@"palette", @"Colour-blind safe"), "the colour-blind safe palette");
        snapshot(mapw, "map-colour-blind-bands");
        cb.state = NSControlStateValueOff;
        [cb sendAction:cb.action to:cb.target];
    }
    CHECK(mapDisplayPick(@"palette", @"Light (for printing)"), "the light palette");
    {  // Day and night at K1AB's QSO, 2026-10-09 12:00 UTC: the sun over about 6.3 S, 3 W, so night is deepest near 6.3 N, 177 E.
        pick(proj, @"Equirectangular");
        setBox(contactsBox, true);
        [findButton(mapw.contentView, @"Fit Log") performClick:nil];
        NSPoint head = pointFor(-72.7083, 41.7292);
        head.y += 8.8;
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, head, 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, head, 1)];
        [findButton(mapw.contentView, @"World") performClick:nil];
        NSPoint night = pointFor(177, 6.3), day = pointFor(-20, 30);
        NSBitmapImageRep *before = mapImage();
        bool timeOff = !mapDisplayControl(@"suntime").enabled;
        CHECK(timeOff && mapDisplaySet(@"daynight", true) && mapDisplaySet(@"greyline", true) &&
                  mapDisplayPick(@"suntime", @"The selected QSO's time"),
              "Style Options: day and night, the grey line, at the selected QSO's time (Sun at: off until one is on)");
        NSBitmapImageRep *after = mapImage();
        CHECK(brightness(after, night) < 0.75 * brightness(before, night) &&
                  std::fabs(brightness(after, day) - brightness(before, day)) < 0.02,
              "night shaded where the sun is down, day left alone (night %.3f to %.3f, day %.3f to %.3f)", brightness(before, night),
              brightness(after, night), brightness(before, day), brightness(after, day));
        snapshot(mapw, "map-day-night");
        {   // The grey line alone, where the border crosses the equator in the Pacific, clear of the legend (the sun over 3.2 W: at 93.2 W): strongest on
            // the border, as strong on either side of it, gone 5.5 degrees from it.
            mapDisplaySet(@"daynight", false);
            NSBitmapImageRep *gold = mapImage();
            auto tint = [&](double off) {
                const NSPoint p = pointFor(-93.2 + off, 0.6);
                return colourGap(colourAt(before, p), colourAt(gold, p));
            };
            snapshot(mapw, "map-grey-line");
            const double on = tint(0), dayside = tint(2), nightside = tint(-2);
            CHECK(on > 0.08 && dayside > 0.03 && dayside < on && nightside < on && std::fabs(dayside - nightside) < 0.25 * on && tint(-5.5) < 0.01 &&
                      tint(5.5) < 0.01,
                  "the grey line is on the border between day and night: %.3f there, %.3f 2 degrees into the day, %.3f into the night, %.3f and %.3f past "
                  "its edges", on, dayside, nightside, tint(-5.5), tint(5.5));
            mapDisplaySet(@"daynight", true);
        }
        CHECK(mapDisplayPick(@"palette", @"Night (red)"), "the Night (red) palette");
        NSBitmapImageRep *red = mapImage();
        int notRed = 0, lit = 0;
        for (NSInteger x = 0; x < red.pixelsWide; x += 5)  // as drawn
            for (NSInteger y = 0; y < red.pixelsHigh; y += 5) {
                NSColor *c = drawnPixel(red, x, y);
                if (c.greenComponent > 0.12 * c.redComponent + 0.02 || c.blueComponent > 0.12 * c.redComponent + 0.02) ++notRed;
                if (c.redComponent > 0.3) ++lit;
            }
        CHECK(notRed == 0 && lit > 100, "Night (red): every point of the map red or black (%d not, %d bright)", notRed, lit);
        snapshot(mapw, "map-night");
        mapDisplayPick(@"palette", @"Light (for printing)");
        mapDisplaySet(@"daynight", false), mapDisplaySet(@"greyline", false);
        setBox(contactsBox, false);
    }
}

#pragma mark - Terrain

void terrain() {
    auto change = [&](NSBitmapImageRep *a, NSBitmapImageRep *b, NSPoint at) {  // the mean change over 21 by 21 points
        double sum = 0;
        int n = 0;
        for (int dx = -10; dx <= 10; ++dx)
            for (int dy = -10; dy <= 10; ++dy) {
                NSColor *p = colourAt(a, NSMakePoint(at.x + dx, at.y + dy)), *q = colourAt(b, NSMakePoint(at.x + dx, at.y + dy));
                if (p && q) sum += colourGap(p, q), ++n;
            }
        return n ? sum / n : -1;
    };
    NSButton *terrainBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.terrain");
    NSPopUpButton *terrainStrength = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.terrain.strength");
    CHECK(terrainBox && terrainStrength && terrainBox.state == NSControlStateValueOff && !terrainStrength.enabled &&
              !mapDisplayControl(@"terrain") && [terrainBox isDescendantOf:viewWithIdentifier(mapw.contentView, @"map.group.layers")],
          "Terrain: a layer (Layers, Base map), off at first, its strength dimmed; no longer in Style Options");
    mapDisplayPick(@"legend", @"Off");  // on a flat world map the legend (top right) covers part of the Himalaya
    for (NSString *projection in @[ @"Equirectangular", @"Mercator", @"Equal Earth", @"Globe" ]) {
        if ([projection isEqualToString:@"Globe"]) {
            pick(proj, [proj itemAtIndex:3].title);
            menuAction(regionMenu, @"Asia");
        } else {
            pick(proj, projection);
            [findButton(mapw.contentView, @"World") performClick:nil];
        }
        NSBitmapImageRep *flat = mapImage();
        [terrainStrength selectItemWithTitle:@"Strong"];
        [terrainStrength sendAction:terrainStrength.action to:terrainStrength.target];
        setBox(terrainBox, true);
        NSBitmapImageRep *shaded = mapImage();
        double hills = change(flat, shaded, pointFor(84, 30)), sea = change(flat, shaded, pointFor(70, -30));
        CHECK(hills > 0.03 && sea >= 0 && sea < 0.002, "Terrain on %s: the Himalaya shaded (%.3f), the sea unchanged (%.4f)",
              projection.UTF8String, hills, sea);
        if ([projection isEqualToString:@"Equirectangular"]) snapshot(mapw, "map-terrain");
        if ([projection isEqualToString:@"Globe"]) snapshot(mapw, "map-terrain-globe");
        setBox(terrainBox, false);
    }
    CHECK(!terrainStrength.enabled && [terrainStrength.titleOfSelectedItem isEqualToString:@"Strong"],
          "Terrain off: its strength dimmed, and kept for next time");
    // Its shadows and light kept as grey images: made the first time the screen draws the terrain and let go when it is turned off.
    // For the screen they are drawn where Core Animation enlarges the terrain, and the indexed images where it shrinks it (it shrinks
    // the kept ones on the GPU, otherwise): so the window server's picture, shrunk (the world) and enlarged (the Himalaya), is the one
    // the indexed images alone give, in the middle of the view (clear of the chrome's translucent parts, which the window server
    // rounds a level or two otherwise from one picture to the next). Drawn through a parent, from the indexed images.
    pick(proj, @"Equirectangular");
    [findButton(mapw.contentView, @"World") performClick:nil];
    auto said = [](NSString *hook) {
        SEL sel = NSSelectorFromString(hook);
        if (![mapView respondsToSelector:sel]) return std::string("none");
        return std::string((((NSString * (*)(id, SEL)) objc_msgSend)(mapView, sel) ?: @"").UTF8String);
    };
    auto count = [&](const char *what) {  // a number reliefDrawsForTests says after `what`
        std::string all = said(@"reliefDrawsForTests");
        size_t at = all.find(what);
        return at == std::string::npos ? -1L : std::atol(all.c_str() + at + std::strlen(what));
    };
    // The terrain drawn again after a change (its layer displayed by Core Animation's commit): waited for by its drawings' count.
    auto drawnAgain = [&](const std::function<void()> &change) {
        long was = count("drawn kept ") + count("indexed ");
        change();
        waitUntil([&] {
            [mapView displayIfNeeded];
            [NSClassFromString(@"CATransaction") flush];
            return count("drawn kept ") + count("indexed ") > was;
        });
    };
    SEL indexedSel = NSSelectorFromString(@"setReliefIndexedForTests:");
    bool canIndex = [mapView respondsToSelector:indexedSel];
    auto indexedOnly = [&](BOOL on) { ((void (*)(id, SEL, BOOL))objc_msgSend)(mapView, indexedSel, on); };
    auto apartFromIndexed = [&](int levels) {  // the window server's picture against the same view drawn from the indexed images alone
        NSData *own = mapShown();
        if (!canIndex || !own.length) return SIZE_MAX;
        drawnAgain([&] { indexedOnly(YES); });
        NSData *indexed = mapShown();
        drawnAgain([&] { indexedOnly(NO); });
        return pixelsApart(own, indexed, NSInsetRect(mapView.bounds, NSWidth(mapView.bounds) / 4, NSHeight(mapView.bounds) / 4), levels);
    };
    long made0 = count("made "), freed0 = count("let go "), kept0 = count("drawn kept "), indexed0 = count("indexed ");
    drawnAgain([&] { setBox(terrainBox, true); });
    long kept1 = count("drawn kept "), indexed1 = count("indexed ");
    size_t worldApart = apartFromIndexed(2);
    long kept1b = count("drawn kept "), indexed1b = count("indexed ");
    drawnAgain([&] { showBox(70, 20, 100, 40); });  // the Himalaya, about 12x
    long kept2 = count("drawn kept "), indexed2 = count("indexed ");
    // Enlarged, a pixel or two of the half million round 3 levels apart, by where the window lies: 4 allowed.
    size_t closeApart = apartFromIndexed(4);
    // Drawn through a parent (a picture of the view, Export): from the indexed images alone.
    long kept3 = count("drawn kept "), indexed3 = count("indexed ");
    drawnImage(mapView, mapw.backingScaleFactor);
    bool parentIndexed = count("indexed ") > indexed3 && count("drawn kept ") == kept3;
    [findButton(mapw.contentView, @"World") performClick:nil];
    std::string held = said(@"reliefDrawsForTests"), stores = said(@"reliefStoresForTests");
    CHECK(indexed1 > indexed0 && kept1 == kept0 && kept2 > kept1b && indexed2 == indexed1b,
          "Terrain on the screen: the world (shrunk) drawn from the indexed images (%s), the Himalaya (enlarged) from the kept ones (%s)",
          indexed1 > indexed0 && kept1 == kept0 ? "yes" : "no", kept2 > kept1b && indexed2 == indexed1b ? "yes" : "no");
    CHECK(parentIndexed, "Terrain drawn through a parent (a picture, Export): from the indexed images, as before (%s)",
          parentIndexed ? "yes" : "no");
    CHECK(worldApart == 0 && closeApart == 0,
          "Terrain on the screen: the indexed images' picture, the world %zu of the window server's pixels past 2 levels apart and the "
          "Himalaya %zu past 4",
          worldApart, closeApart);
    CHECK(count("made ") - made0 == 1 && held.find("held yes") != std::string::npos && stores.find("relief.kept 64.0") != std::string::npos,
          "Terrain on: its grey images made once (%ld), held (%s)", count("made ") - made0,
          stores.find("relief.kept") != std::string::npos ? stores.substr(stores.find("relief.kept")).c_str() : stores.c_str());
    setBox(terrainBox, false);  // let go at once (setLook:); their bytes given back once Core Animation's drawings let go too
    waitUntil([&] {
        [mapView displayIfNeeded];
        [NSClassFromString(@"CATransaction") flush];
        return said(@"reliefStoresForTests").find("relief.kept 0.0") != std::string::npos;
    });
    stores = said(@"reliefStoresForTests");
    CHECK(count("let go ") - freed0 == 1 && said(@"reliefDrawsForTests").find("held no") != std::string::npos &&
              stores.find("relief.kept 0.0") != std::string::npos,
          "Terrain off: its grey images let go (%ld; %s)", count("let go ") - freed0,
          stores.find("relief.kept") != std::string::npos ? stores.substr(stores.find("relief.kept")).c_str() : stores.c_str());
    mapDisplayPick(@"legend", @"Top right");
    pick(proj, @"Equirectangular");
}

#pragma mark - Propagation

void propagation() {
    closeMapDisplay();
    NSButton *tile = (NSButton *)mapControl(@"map.solar");
    auto inPopover = [&](NSString *ident) -> NSView * {
        for (NSWindow *w in NSApp.windows)
            if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
        return nil;
    };
    bool offer = [tile.title isEqualToString:@"Space weather"];
    [tile performClick:nil];
    pump(0.2);
    setBox((NSButton *)inPopover(@"map.solar.on"), true);
    pump(0.6);
    waitUntil([&] { return [tile.title containsString:@"SFI 101"]; });
    NSString *summary = tile.title;
    NSView *facts = inPopover(@"map.solar.facts");
    bool shown = facts && labelContaining(facts, @"B3.7") && labelContaining(facts, @"G1 minor") && labelContaining(facts, @"101 sfu") &&
                 labelContaining(facts, @"11  (2026 10 23)");
    CHECK(offer && [summary containsString:@"SFI 101"] && [summary containsString:@"K 2-"] && [summary containsString:@"A 11"] && shown &&
              [tile.contentTintColor isEqual:NSColor.systemOrangeColor],
          "space weather: offered (%d), then SFI, K and A in the header (%s), orange for G1; the popover's facts (%d)", offer,
          summary.UTF8String, shown);
    snapshot(mapw, "map-solar");
    setBox((NSButton *)inPopover(@"map.solar.on"), false);
    for (NSWindow *w in [NSApp.windows copy])
        if (viewWithIdentifier(w.contentView, @"map.solar.on")) [w orderOut:nil];
    CHECK([tile.title isEqualToString:@"Space weather"], "space weather off again: %s", tile.title.UTF8String);

    [findButton(mapw.contentView, @"World") performClick:nil];
    NSButton *auroraBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.aurora");
    NSBitmapImageRep *before = mapImage();
    setBox(auroraBox, true);
    pump(0.6);
    waitUntil([&] { return colourGap(colourAt(before, pointFor(20, 66)), colourAt(mapImage(), pointFor(20, 66))) > 0.05; });
    NSBitmapImageRep *after = mapImage();
    double ring = colourGap(colourAt(before, pointFor(20, 66)), colourAt(after, pointFor(20, 66)));
    double south = colourGap(colourAt(before, pointFor(20, 20)), colourAt(after, pointFor(20, 20)));
    CHECK(ring > 0.05 && south < 0.002, "Aurora: the fixture's ring at 66 N shaded (%.3f), the Sahara not (%.4f)", ring, south);

    NSButton *beaconsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.beacons");
    setBox(beaconsBox, true);
    NSPoint un = pointFor(-73.958, 40.771);  // 4U1UN, FN30as
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, un, 0)];
    NSString *hover = labelContaining(mapw.contentView, @"NCDXF beacon");
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, un, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, un, 1)];
    NSString *badge = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.chosen.kind")).stringValue;
    NSString *named = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
    CHECK([hover hasPrefix:@"NCDXF beacon 4U1UN, United Nations, New York (FN30as): "] && [badge containsString:@"NCDXF BEACON"] &&
              [named hasSuffix:@"4U1UN"],
          "a click on a beacon: %s; %s, %s", hover.UTF8String, badge.UTF8String, named.UTF8String);
    snapshot(mapw, "map-propagation");
    NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                windowNumber:mapw.windowNumber context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b"
                                   isARepeat:NO keyCode:53];
    [mapView keyDown:esc];
    setBox(auroraBox, false), setBox(beaconsBox, false);
}

}  // namespace interactivemap
