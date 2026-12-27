// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's opening checks and the helpers its checks share: the Map on the map log in its own window, made from its
// parts and given to its host (its status, Export PNG, the band filter, History at first), its cards moved every way and put back,
// zoom, a click on a square, a hover, the list to the record, Contacts' pins; the Map closed at the end of the full run's Map checks.
//
// Shares:   the Map's window, view and controls, and its helpers (Parts.h), with the rest of InteractiveMap/ and the parts of other
//           surfaces the Map's checks hold (Map Display, the Operating view, Operating Aids).
// Needs:    Settings' country file (the fixture's partial table, which the map log's calls are placed by).

#import "Harness.h"
#import "Parts.h"

#include <dlfcn.h>

namespace interactivemap {

NSWindow *mapw;
NSView *mapView;
NSTableView *qsoList;
NSButton *contactsBox;
NSPopUpButton *proj, *colour, *programsMenu, *regionMenu;
NSString *mapSummary() {
    return ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.situation")).stringValue;
}

bool shown(NSString *ident) {
    NSView *c = mapControl(ident);
    return c && !c.hidden;
}

bool layersMarked() {
    NSMutableArray *views = [NSMutableArray array];
    collect(mapView, NSView.class, views);
    for (NSView *v in views)
        if (([v.identifier hasPrefix:@"map.layer."] || [v.identifier isEqualToString:@"map.canvas"]) && !v.hidden && v.layer.needsDisplay)
            return true;
    return false;
}

NSData *mapShown() {
    using CaptureFn = CGImageRef (*)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);
    static CaptureFn capture = (CaptureFn)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    NSWindow *w = mapView.window;  // the Map's host's window
    if (!capture || !w.windowNumber) return [NSData data];
    auto once = [&]() -> NSData * {
        CGImageRef img = capture(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID)w.windowNumber,
                                 kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution);
        if (!img) return [NSData data];
        // The window's picture is its frame's (its title bar included): the map view's place in it, from its top left, in its pixels.
        NSRect inWindow = [mapView convertRect:mapView.bounds toView:nil];
        CGFloat s = (CGFloat)CGImageGetWidth(img) / NSWidth(w.frame), frameH = NSHeight(w.frame);
        size_t width = (size_t)std::lround(NSWidth(inWindow) * s), height = (size_t)std::lround(NSHeight(inWindow) * s);
        CGRect crop = CGRectMake(std::round(NSMinX(inWindow) * s), std::round((frameH - NSMaxY(inWindow)) * s), (CGFloat)width,
                                 (CGFloat)height);
        CGImageRef part = CGImageCreateWithImageInRect(img, crop);
        CGImageRelease(img);
        if (!part || !width || !height) return [NSData data];
        // Its pixels drawn into a bitmap of their own (a cut image shares its whole window's bytes), 8 bits RGBA in sRGB.
        NSMutableData *out = [NSMutableData dataWithLength:width * height * 4];
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(out.mutableBytes, width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
        if (ctx) {
            CGContextSetBlendMode(ctx, kCGBlendModeCopy);
            CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)width, (CGFloat)height), part);
            CGContextRelease(ctx);
        }
        CGColorSpaceRelease(space);
        CGImageRelease(part);
        return out;
    };
    NSData *last = once();
    for (int i = 0; i < 40; ++i) {
        pump(0.03);
        NSData *now = once();
        if ([now isEqualToData:last]) return now;
        last = now;
    }
    return last;
}

size_t bytesDiffering(NSData *a, NSData *b) {
    if (a.length != b.length) return std::max(a.length, b.length);
    const uint8_t *x = (const uint8_t *)a.bytes, *y = (const uint8_t *)b.bytes;
    size_t n = 0;
    for (NSUInteger i = 0; i < a.length; ++i) n += x[i] != y[i];
    return n;
}

size_t pixelsApart(NSData *a, NSData *b, NSRect part, int levels) {
    if (!a.length || a.length != b.length) return SIZE_MAX;
    CGFloat s = mapw.backingScaleFactor;
    size_t w = (size_t)std::lround(NSWidth(mapView.bounds) * s), h = a.length / 4 / w;
    size_t x0 = (size_t)std::max(0.0, NSMinX(part) * s), x1 = std::min(w, (size_t)(NSMaxX(part) * s));
    size_t y0 = (size_t)std::max(0.0, (NSHeight(mapView.bounds) - NSMaxY(part)) * s),
           y1 = std::min(h, (size_t)((NSHeight(mapView.bounds) - NSMinY(part)) * s));
    const uint8_t *x = (const uint8_t *)a.bytes, *y = (const uint8_t *)b.bytes;
    size_t n = 0;
    for (size_t row = y0; row < y1; ++row)
        for (size_t col = x0; col < x1; ++col)
            for (size_t k = 0, i = (row * w + col) * 4; k < 4; ++k)
                if (std::abs((int)x[i + k] - (int)y[i + k]) > levels) {
                    ++n;
                    break;
                }
    return n;
}

NSRect inWindow(NSString *ident) {
    NSView *c = mapControl(ident);
    return c ? [c convertRect:c.bounds toView:nil] : NSZeroRect;
}

NSButton *mapBox(NSString *kind, NSString *layer) {
    return (NSButton *)viewWithIdentifier(mapw.contentView, [NSString stringWithFormat:@"map.%@.%@", kind, layer]);
}

void setBox(NSButton *bx, bool on) {
    bx.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [bx sendAction:bx.action to:bx.target];
}

std::string zoomShown() {
    NSMutableArray *labels = [NSMutableArray array];
    collect(mapw.contentView, NSTextField.class, labels);
    for (NSTextField *f in labels)
        if ([f.stringValue hasSuffix:@"×"]) return std::string(f.stringValue.UTF8String);
    return std::string();
}

NSPoint pointFor(double lon, double lat) {
    SEL sel = NSSelectorFromString(@"viewPointForLon:lat:");
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
    inv.target = mapView;
    inv.selector = sel;
    [inv setArgument:&lon atIndex:2];
    [inv setArgument:&lat atIndex:3];
    [inv invoke];
    NSPoint p;
    [inv getReturnValue:&p];
    return [mapView convertPoint:p toView:nil];
}

NSEvent *mouse(NSEventType type, NSPoint at, NSInteger clicks) {
    return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber context:nil
                           eventNumber:0 clickCount:clicks pressure:1];
}

void pick(NSPopUpButton *p, NSString *title) {
    [p selectItemWithTitle:title];
    [p sendAction:p.action to:p.target];
}

bool menuAction(NSPopUpButton *p, NSString *prefix) {
    for (NSMenuItem *i in p.menu.itemArray)
        if ([i.title hasPrefix:prefix] && i.action) return (bool)[NSApp sendAction:i.action to:i.target from:i];
    return false;
}

bool menuState(NSPopUpButton *p, NSString *prefix) {
    for (NSMenuItem *i in p.menu.itemArray)
        if ([i.title hasPrefix:prefix]) return i.state == NSControlStateValueOn;
    return false;
}

#pragma mark - Opening

void opening() {
    H.doc = "map\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN31pr <MY_GRIDSQUARE:6>EN52wa "
            "<LOTW_QSL_RCVD:1>Y <NAME:3>Ann <EOR>\n"
            "<CALL:5>G4ABC <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:4>IO91 <IOTA:6>EU-005 <EOR>\n"
            "<CALL:5>JA1XY <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:3>15m <MODE:3>FT8 <GRIDSQUARE:4>PM95 <EOR>\n"
            "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:4>FN20 <POTA_REF:7>US-1234 <EOR>\n"
            "<CALL:4>1A0C <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <QSL_RCVD:1>Y <EOR>\n";  // in the test country file
    H.path = std::string(tmp.UTF8String) + "/map.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    // The Map in its own window, as these tests measure it: not in a frame an activation layout left free in the console (its size is
    // the layout's, not the Map's).
    if (NSWindow *console = windowIdentified(@"console.window")) {
        [console performClose:nil];
        pump(0.2);
    }
    openPanel(@"map");
    mapw = windowIdentified(@"map.window");
    {  // The window made from its parts (Panels/Map/MapWindow.mm), each in it; given to its host, which shows it and which the
       // Map asks whether it is made and shown (the Panels menu's title is the Map's answer).
        NSMutableArray<NSString *> *missing = [NSMutableArray array];
        for (NSString *part in @[ @"map.frame.bar", @"map.toolbar", @"map.sidebar", @"map.host", @"map.nav", @"map.list.kind",
                                  @"map.list.table", @"map.selected", @"map.footer", @"map.body.split", @"map.middle.split" ])
            if (!viewWithIdentifier(mapw.contentView, part)) [missing addObject:part];
        CHECK(mapw && missing.count == 0,
              "the Map's window made from its parts, each in it: the frame's row (empty in its window) and the filter bar, the sidebar, the map with its floating controls, "
              "the list, the selected panel, the footer, the panes (missing: %s)",
              missing.count ? [missing componentsJoinedByString:@", "].UTF8String : "none");
        NSUInteger windows = 0;
        for (NSWindow *w in NSApp.windows)
            if ([w.identifier isEqualToString:@"map.window"]) ++windows;
        NSMenu *panels = nil;
        for (NSMenuItem *mi in pluginMenu.itemArray)
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.panels"]) panels = mi.submenu;
        [panels.delegate menuNeedsUpdate:panels];  // as when it opens
        NSString *said = nil;
        for (NSMenuItem *mi in panels.itemArray)
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.map"]) said = mi.title;
        CHECK(mapw.visible && windows == 1 && [said isEqualToString:@"Hide Interactive Map"],
              "the Map's window given to its host: shown by it (%d), one window (%lu), and the Map, asking its host, says it is shown "
              "(the Panels menu: %s)",
              mapw.visible, (unsigned long)windows, said.UTF8String ?: "none");
    }
    NSString *mapStatus = mapw ? mapSummary() : nil;
    // The Others pull-down, in the Programs card.
    NSButton *othersPullDown = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.programs");
    CHECK(mapw.visible && [mapStatus hasPrefix:@"4 grid squares (1 confirmed"] && [mapStatus containsString:@"1 POTA park"] &&
              [mapStatus containsString:@"1 other reference (WWFF, IOTA"] && othersPullDown &&
              othersPullDown.state == NSControlStateValueOff &&
              [mapStatus containsString:@"1 DXCC (1 confirmed"] && [mapStatus containsString:@"1 QSO without GRIDSQUARE"] &&
              [mapStatus containsString:@"1 QSO with an exact place (Contacts)"],
          "the map's summary: %s", mapStatus.UTF8String);
    NSString *mapDir = [tmp stringByAppendingPathComponent:@"mapout"];
    [[NSFileManager defaultManager] createDirectoryAtPath:mapDir withIntermediateDirectories:YES attributes:nil error:nil];
    setenv("ADIFLINT_TEST_SAVE_DIR", mapDir.UTF8String, 1);
    chooseMore(@"map.toolbar.export");  // More's Export PNG...
    unsetenv("ADIFLINT_TEST_SAVE_DIR");
    NSData *png = [NSData dataWithContentsOfFile:[mapDir stringByAppendingPathComponent:@"map map.png"]];
    CHECK(png.length > 1000 && ((const unsigned char *)png.bytes)[1] == 'P', "the map exported as PNG (%lu bytes)",
          (unsigned long)png.length);
    if (const char *snap = getenv("ADIFLINT_SNAPSHOT_DIR"))
        [png writeToFile:[@(snap) stringByAppendingPathComponent:@"map-export.png"] atomically:YES];
    NSPopUpButton *bandPopup = findPopupWith(mapw.contentView, @"All bands");
    [bandPopup selectItemWithTitle:@"15m"];
    [bandPopup sendAction:bandPopup.action to:bandPopup.target];
    CHECK([mapSummary() hasPrefix:@"1 grid square"], "the band filter");
    [bandPopup selectItemAtIndex:0];
    [bandPopup sendAction:bandPopup.action to:bandPopup.target];
    if (mapw) {
        [mapw.contentView layoutSubtreeIfNeeded];
        NSSegmentedControl *workflowSwitch = (NSSegmentedControl *)mapControl(@"map.workflow");
        CHECK(!shown(@"map.filter.age") && !shown(@"map.hunt"), "History at first: no On the Air menus in the toolbar, no hunt");
        CHECK(workflowSwitch.selectedSegment == 0 && shown(@"map.sidebar") && shown(@"map.list") && shown(@"map.selected") &&
                  !shown(@"map.group.spots") && overlaps(mapw.contentView) == 0,
              "Map does not overlap (%d); History at first (%ld), with the sidebar (%d; no Spots section: %d), the list (%d) and the selected panel (%d)",
              overlaps(mapw.contentView), (long)workflowSwitch.selectedSegment, shown(@"map.sidebar"), !shown(@"map.group.spots"),
              shown(@"map.list"), shown(@"map.selected"));
        snapshot(mapw, "map");
    }

    // Cards that move: the sidebar's and the selected panel's, by a card's menu, the Option-arrow keys and VoiceOver's actions, and by a
    // drag (as its destination is told of one: the window server isn't here to run a real one). The order is kept in the settings;
    // Reset Card Order is the way back to the first.
    if (mapw) {
        NSStackView *side = (NSStackView *)viewWithIdentifier(mapw.contentView, @"map.group.views").superview;
        NSStackView *panel = (NSStackView *)viewWithIdentifier(mapw.contentView, @"map.group.selected").superview;
        auto card = [&](NSString *name) { return viewWithIdentifier(mapw.contentView, [@"map.group." stringByAppendingString:name]); };
        auto header = [&](NSString *name) { return (NSControl *)[card(name) valueForKey:@"header"]; };
        auto order = [&](NSStackView *column) -> NSString * {  // the cards' names, top to bottom; (those not showing)
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            for (NSView *v in column.arrangedSubviews) {
                NSString *name = [v.identifier substringFromIndex:@"map.group.".length];
                [names addObject:v.hidden ? [NSString stringWithFormat:@"(%@)", name] : name];
            }
            return [names componentsJoinedByString:@","];
        };
        auto saved = [&](NSString *key) -> NSString * { return @(iniValue(key.UTF8String).c_str()); };  // as ADIFLint.ini has it
        // Which of a card's menu items work (up, down, top, bottom, reset), as 1s and 0s.
        auto working = [&](NSString *name) -> NSString * {
            NSMenu *menu = header(name).menu;
            [menu update];
            NSMutableString *s = [NSMutableString string];
            for (NSMenuItem *i in menu.itemArray)
                if (!i.isSeparatorItem) [s appendString:i.enabled ? @"1" : @"0"];
            return s;
        };
        auto choose = [&](NSString *name, NSString *title) -> bool {  // an item of a card's menu, as a click on it; the cards slide
            NSMenu *menu = header(name).menu;
            [menu update];
            for (NSMenuItem *i in menu.itemArray)
                if ([i.title isEqualToString:title] && i.enabled && [NSApp sendAction:i.action to:i.target from:i]) {
                    pump(0.4);
                    return true;
                }
            return false;
        };
        auto press = [&](NSString *name, unichar arrow, NSEventModifierFlags flags) {  // an arrow key, at a card's header
            NSString *chars = [NSString stringWithCharacters:&arrow length:1];
            NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0
                                      windowNumber:mapw.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars
                                         isARepeat:NO keyCode:arrow == NSUpArrowFunctionKey ? 126 : 125];
            [header(name) keyDown:e];
            pump(0.4);
        };
        auto click = [&](NSControl *h, CGFloat moved) {  // a press and release on a header, the pointer moving that far between
            NSRect r = [h convertRect:h.bounds toView:nil];
            NSPoint down = NSMakePoint(NSMinX(r) + 40, NSMidY(r)), up = NSMakePoint(down.x + moved, down.y);
            auto event = [&](NSEventType type, NSPoint at) {
                return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                           context:nil eventNumber:0 clickCount:1 pressure:1];
            };
            [h mouseDown:event(NSEventTypeLeftMouseDown, down)];
            if (moved) [h mouseDragged:event(NSEventTypeLeftMouseDragged, up)];
            [h mouseUp:event(NSEventTypeLeftMouseUp, up)];
        };
        auto stacked = [&](NSStackView *column) -> bool {  // the cards showing are laid out one under another, in that order
            [mapw.contentView layoutSubtreeIfNeeded];
            bool ok = true;
            NSRect above = NSZeroRect;
            for (NSView *v in column.arrangedSubviews) {
                if (v.hidden) continue;
                NSRect r = [v convertRect:v.bounds toView:nil];
                if (NSHeight(r) < 20 || (!NSIsEmptyRect(above) && NSMaxY(r) > NSMinY(above) + 0.5)) ok = false;
                above = r;
            }
            return ok;
        };
        auto actionNames = [&](NSString *name) -> NSString * {  // what VoiceOver can do with a card, besides open it
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            for (NSAccessibilityCustomAction *a in header(name).accessibilityCustomActions) [names addObject:a.name];
            return [names componentsJoinedByString:@","];
        };
        std::function<NSView *(NSView *)> gripIn = [&](NSView *v) -> NSView * {
            if ([v.toolTip isEqualToString:@"Drag to move this card"]) return v;
            for (NSView *sub in v.subviews)
                if (NSView *found = gripIn(sub)) return found;
            return nil;
        };
        NSString *awards = card(@"awards").hidden ? @"(awards)" : @"awards";  // not showing without a log, or On the Air
        NSString *sideFirst = @"views,(spots),layers,map", *panelFirst = [NSString stringWithFormat:@"selected,situation,%@", awards];

        CHECK(side && panel && [NSStringFromClass(side.class) isEqualToString:@"ADIFCardColumn"] &&
                  [NSStringFromClass(panel.class) isEqualToString:@"ADIFCardColumn"] && [order(side) isEqualToString:sideFirst] &&
                  [order(panel) isEqualToString:panelFirst] && saved(@"mapSidebarOrder").length == 0 &&
                  saved(@"mapPanelOrder").length == 0 && stacked(side) && stacked(panel),
              "Cards at first: the sidebar's (%s) and the selected panel's (%s) in the order they were made, laid out, nothing saved",
              order(side).UTF8String, order(panel).UTF8String);
        NSMutableArray<NSString *> *titles = [NSMutableArray array];
        NSMenu *cardMenu = header(@"map").menu;
        for (NSMenuItem *i in cardMenu.itemArray) [titles addObject:i.title];
        NSMenuItem *upItem = cardMenu.itemArray.firstObject;
        NSArray<NSString *> *menuTitles = @[ @"Move Up", @"Move Down", @"Move to Top", @"Move to Bottom", @"", @"Reset Card Order" ];
        CHECK([titles isEqualToArray:menuTitles] && upItem.keyEquivalent.length == 0 &&
                  [working(@"views") isEqualToString:@"01010"] && [working(@"layers") isEqualToString:@"11110"] &&
                  [working(@"map") isEqualToString:@"10100"],
              "A card's menu: %s, no keys shown in it (HIG, Context menus; Option-Up and Option-Down are the header's: '%s'); what works for "
              "the first card (%s), one between (%s) and the last (%s)", [titles componentsJoinedByString:@" | "].UTF8String,
              upItem.keyEquivalent.UTF8String, working(@"views").UTF8String, working(@"layers").UTF8String, working(@"map").UTF8String);

        {  // The Map card above the Layers card, from the Map card's menu, its new place said to VoiceOver; Reset puts everything
           // back (and nothing is saved).
            bool moved = choose(@"map", @"Move Up");
            NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
            NSString *said = [NSClassFromString(@"ADIFCardColumn") valueForKey:@"lastMoveSaid"] ?: @"";
            NSString *mapTitle = ((NSTextField *)[header(@"map") valueForKey:@"titleField"]).stringValue;
            NSString *place = [NSString stringWithFormat:@"%@, position 2 of 3", mapTitle];  // among the cards showing
            snapshot(mapw, "map-reordered");
            CHECK(moved && [now isEqualToString:@"views,(spots),map,layers"] && [keep isEqualToString:@"views,spots,map,layers"] &&
                      saved(@"mapPanelOrder").length == 0 && stacked(side) && [working(@"map") isEqualToString:@"11111"] &&
                      [said isEqualToString:place],
                  "Move Up: the Map card is above Layers (%s), kept (%s), laid out in that order, VoiceOver told '%s'", now.UTF8String,
                  keep.UTF8String, said.UTF8String);
            bool reset = choose(@"map", @"Reset Card Order");
            CHECK(reset && [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(side) &&
                      [working(@"map") isEqualToString:@"10100"],
                  "Reset Card Order: the cards as they were (%s), nothing kept (%s)", order(side).UTF8String,
                  saved(@"mapSidebarOrder").UTF8String);
        }
        {  // A card that isn't showing (Spots, in History) goes with the one above it, and is in its place when it shows.
            bool down = choose(@"views", @"Move Down");
            NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
            card(@"spots").hidden = NO;  // as On the Air shows it
            bool under = stacked(side) && fabs(NSMinY(inWindow(@"map.group.views")) - NSMaxY(inWindow(@"map.group.spots")) - 8) < 1.5;
            NSString *showing = order(side);
            card(@"spots").hidden = YES;
            bool back = choose(@"views", @"Move Up");
            CHECK(down && [now isEqualToString:@"layers,views,(spots),map"] && [keep isEqualToString:@"layers,views,spots,map"] &&
                      [showing isEqualToString:@"layers,views,spots,map"] && under && back && [order(side) isEqualToString:sideFirst] &&
                      saved(@"mapSidebarOrder").length == 0,
                  "A card not showing goes with the one above it: %s (kept %s); showing: %s, under Quick Views (%d); and back: %s",
                  now.UTF8String, keep.UTF8String, showing.UTF8String, under, order(side).UTF8String);
        }
        {  // The keyboard: Option-Down Arrow moves the card down, Option-Up Arrow up; at the end of the column nothing moves.
            // As an arrow key reports it.
            NSEventModifierFlags option = NSEventModifierFlagOption | NSEventModifierFlagNumericPad | NSEventModifierFlagFunction;
            press(@"views", NSUpArrowFunctionKey, option);
            bool first = [order(side) isEqualToString:sideFirst];
            press(@"views", NSDownArrowFunctionKey, option);
            NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
            press(@"views", NSUpArrowFunctionKey, option);
            CHECK(first && [now isEqualToString:@"layers,views,(spots),map"] && [keep isEqualToString:@"layers,views,spots,map"] &&
                      [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(side),
                  "Option-Up Arrow at the top does nothing; Option-Down Arrow: %s (kept %s); Option-Up Arrow: back to %s", now.UTF8String,
                  keep.UTF8String, order(side).UTF8String);
        }
        {  // VoiceOver's actions: those that work for the card, and they move it.
            NSAccessibilityCustomAction *toTop = nil;
            for (NSAccessibilityCustomAction *a in header(@"layers").accessibilityCustomActions)
                if ([a.name isEqualToString:@"Move to Top"]) toTop = a;
            CHECK([actionNames(@"layers") isEqualToString:@"Move Up,Move Down,Move to Top,Move to Bottom"] &&
                      [actionNames(@"views") isEqualToString:@"Move Down,Move to Bottom"] &&
                      [actionNames(@"map") isEqualToString:@"Move Up,Move to Top"] &&
                      [header(@"layers").accessibilityHelp isEqualToString:@"Option-Up Arrow and Option-Down Arrow move this card"] && toTop &&
                      toTop.handler,
                  "VoiceOver: the card's moves that work (layers: %s; first card: %s; last: %s)", actionNames(@"layers").UTF8String,
                  actionNames(@"views").UTF8String, actionNames(@"map").UTF8String);
            bool did = toTop && toTop.handler && toTop.handler();
            pump(0.4);
            CHECK(did && [order(side) isEqualToString:@"layers,views,(spots),map"] && stacked(side), "VoiceOver: Move to Top (%s)",
                  order(side).UTF8String);
            choose(@"layers", @"Reset Card Order");
            NSControl *sub = (NSControl *)viewWithIdentifier(mapw.contentView, @"map.layergroup.areas.header");
            CHECK(sub && !sub.menu && sub.accessibilityCustomActions.count == 0 && !gripIn(sub) && [order(side) isEqualToString:sideFirst],
                  "A card in a card (a Layers group) has no moves of its own, and the order is back as it was (%s)", order(side).UTF8String);
        }
        {  // The grip is there for a pointer over the header to see; a click or a few points' movement still opens and closes a card.
            NSControl *h = header(@"layers");
            NSView *grip = gripIn(h);
            bool hidden = grip && grip.alphaValue == 0;
            auto pointer = [&](NSEventType type) {  // the pointer entering or leaving the header
                return [NSEvent enterExitEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0
                                          windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:NULL];
            };
            [h mouseEntered:pointer(NSEventTypeMouseEntered)];
            bool seen = grip.alphaValue == 1;
            [h mouseExited:pointer(NSEventTypeMouseExited)];
            bool gone = grip.alphaValue == 0;
            bool open0 = [[h valueForKey:@"open"] boolValue];
            click(h, 0);
            bool open1 = [[h valueForKey:@"open"] boolValue];
            click(h, 2);
            bool open2 = [[h valueForKey:@"open"] boolValue];
            CHECK(hidden && seen && gone && open1 != open0 && open2 == open0 && [order(side) isEqualToString:sideFirst],
                  "A card's header: the grip shows for the pointer (%d, %d, %d); a click opens or closes it (%d, then %d), as before", hidden,
                  seen, gone, open1 != open0, open2 == open0);
        }

        // A drag, as its destination is told of it: the pointer's place in the window and the card on the pasteboard.
        FakeDrag *fake = [[FakeDrag alloc] init];
        fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
        id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)fake;
        NSPasteboardType cardType = side.registeredDraggedTypes.firstObject;
        NSScrollView *sideScroll = side.enclosingScrollView, *panelScroll = panel.enclosingScrollView;
        auto pickUp = [&](NSString *name) {
            [fake.draggingPasteboard clearContents];
            [fake.draggingPasteboard setString:[@"map.group." stringByAppendingString:name] forType:cardType];
        };
        auto where = [&](NSString *name, CGFloat fromTop) {  // that far down a card (0 to 1), in the window
            NSRect r = inWindow([@"map.group." stringByAppendingString:name]);
            return NSMakePoint(NSMidX(r), NSMaxY(r) - NSHeight(r) * fromTop);
        };
        auto over = [&](id target, NSPoint at) -> NSDragOperation {
            fake.draggingLocation = at;
            return [(id<NSDraggingDestination>)target draggingUpdated:info];
        };
        auto leave = [&](id target) { [(id<NSDraggingDestination>)target draggingExited:info]; };
        auto drop = [&](id target) -> bool { return [(id<NSDraggingDestination>)target performDragOperation:info]; };
        auto lineOf = [&](NSView *column) -> NSView * {  // the line that shows where the card would go, if it is showing
            for (NSView *v in column.subviews)
                if ([NSStringFromClass(v.class) isEqualToString:@"ADIFDropLine"] && !v.hidden) return v;
            return nil;
        };
        // The line between those cards (top to bottom), not touching them.
        auto inGap = [&](NSView *line, NSString *above, NSString *below) {
            if (!line) return false;
            NSRect l = [line convertRect:line.bounds toView:nil];
            NSRect a = inWindow([@"map.group." stringByAppendingString:above]),
                   b = inWindow([@"map.group." stringByAppendingString:below]);
            return NSMinY(l) >= NSMaxY(b) - 0.5 && NSMaxY(l) <= NSMinY(a) + 0.5 && NSWidth(l) > 100;
        };
        CHECK(cardType && [side.registeredDraggedTypes isEqualToArray:panel.registeredDraggedTypes] &&
                  [sideScroll.registeredDraggedTypes containsObject:cardType] && [panelScroll.registeredDraggedTypes containsObject:cardType],
              "The columns, and the scroll views round them, take a dragged card");
        {  // Over a place that changes the order a line shows between the cards; over the card's own place, none; leaving takes it away.
            pickUp(@"map");
            NSDragOperation toLayers = over(side, where(@"layers", 0.25));
            bool line = inGap(lineOf(side), @"views", @"layers");
            snapshot(mapw, "map-dragging");
            leave(side);
            bool lineGone = !lineOf(side);
            pickUp(@"views");
            NSDragOperation own = over(side, where(@"layers", 0.25));
            bool none = !lineOf(side);
            bool noOp = !drop(side);
            CHECK(toLayers == NSDragOperationMove && line && lineGone && own == NSDragOperationMove && none && noOp &&
                      [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0,
                  "Dragging the Map card over Layers' upper half: a line between Quick Views and Layers (%d), gone when it leaves (%d); a card over its own "
                  "place: no line (%d), a drop there changes nothing (%d)",
                  line, lineGone, none, noOp);
        }
        {  // A drop moves the card (a hidden card with it), and is kept.
            pickUp(@"views");
            NSDragOperation op = over(side, where(@"layers", 0.75));
            bool line = inGap(lineOf(side), @"layers", @"map");
            bool ok = drop(side);
            pump(0.4);
            NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
            CHECK(op == NSDragOperationMove && line && ok && [now isEqualToString:@"layers,views,(spots),map"] &&
                      [keep isEqualToString:@"layers,views,spots,map"] && !lineOf(side) && stacked(side),
                  "Quick Views dragged to Layers' lower half: a line between Layers and Map (%d), dropped (%d): %s (kept %s), no line left, laid out",
                  line, ok, now.UTF8String, keep.UTF8String);
            choose(@"views", @"Move Up");
            CHECK([order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0,
                  "Quick Views moved up again: back to the first order (%s)", order(side).UTF8String);
        }
        {  // Below the last card is the end of the column; the scroll view round the column hands a drop on to it.
            pickUp(@"views");
            NSRect last = inWindow(@"map.group.map");
            NSDragOperation op = over(side, NSMakePoint(NSMidX(last), NSMinY(last) - 300));
            NSRect l = lineOf(side) ? [lineOf(side) convertRect:lineOf(side).bounds toView:nil] : NSZeroRect;
            bool below = !NSIsEmptyRect(l) && NSMaxY(l) <= NSMinY(last) + 0.5;
            bool ok = drop(side);
            pump(0.4);
            NSString *now = order(side);
            pickUp(@"views");  // the last card after that drop; the first place is above Layers
            NSDragOperation scrollOp = over(sideScroll, where(@"layers", 0.25));
            bool scrollLine = lineOf(side) != nil;
            bool viaScroll = [(id<NSDraggingDestination>)sideScroll prepareForDragOperation:info] && drop(sideScroll);
            pump(0.4);
            CHECK(op == NSDragOperationMove && below && ok && [now isEqualToString:@"layers,map,views,(spots)"] &&
                      scrollOp == NSDragOperationMove && scrollLine && viaScroll && [order(side) isEqualToString:sideFirst] &&
                      saved(@"mapSidebarOrder").length == 0 && stacked(side),
                  "Below the cards: the end (%d, %d: %s); the scroll view hands a drop on (%d, %d), which brings back the first order (%s, kept %s)",
                  below, ok, now.UTF8String, scrollLine, viaScroll, order(side).UTF8String, saved(@"mapSidebarOrder").UTF8String);
        }
        {  // A card of the other column, or anything else, is not taken: no drop, no line; the panel takes its own.
            pickUp(@"situation");
            NSDragOperation other = over(side, where(@"layers", 0.75));
            bool noLine = !lineOf(side);
            bool refused = ![(id<NSDraggingDestination>)side prepareForDragOperation:info] && !drop(side);
            [fake.draggingPasteboard clearContents];
            [fake.draggingPasteboard setString:@"map.group.nothing" forType:cardType];
            NSDragOperation nothing = over(side, where(@"layers", 0.75));
            [fake.draggingPasteboard clearContents];
            NSDragOperation empty = over(side, where(@"layers", 0.75));
            pickUp(@"situation");
            NSDragOperation own = over(panel, where(@"selected", 0.25));
            bool line = lineOf(panel) != nil;
            bool ok = drop(panel);
            pump(0.4);
            NSString *now = order(panel), *keep = saved(@"mapPanelOrder");
            NSString *expected = [NSString stringWithFormat:@"situation,selected,%@", awards];
            CHECK(other == NSDragOperationNone && noLine && refused && nothing == NSDragOperationNone && empty == NSDragOperationNone &&
                      own == NSDragOperationMove && line && ok && [now isEqualToString:expected] &&
                      [keep isEqualToString:@"situation,selected,awards"] &&
                      [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(panel),
                  "The sidebar takes only its own cards (%ld, %d, %d, %ld, %ld); Situation dragged above Selected: line (%d), dropped (%d): %s (kept %s)",
                  (long)other, noLine, refused, (long)nothing, (long)empty, line, ok, now.UTF8String, keep.UTF8String);
            choose(@"situation", @"Reset Card Order");
            bool top = choose(@"situation", @"Move to Top");
            NSString *topNow = order(panel), *topKeep = saved(@"mapPanelOrder");
            NSString *topFirst = [NSString stringWithFormat:@"situation,selected,%@", awards];
            bool reset = choose(@"situation", @"Reset Card Order");
            CHECK(top && [topNow isEqualToString:topFirst] &&
                      [topKeep isEqualToString:@"situation,selected,awards"] && reset && [order(panel) isEqualToString:panelFirst] &&
                      saved(@"mapPanelOrder").length == 0 && stacked(panel),
                  "The panel: Situation moved to the top (%s, kept %s), and Reset Card Order (%s)", topNow.UTF8String, topKeep.UTF8String,
                  order(panel).UTF8String);
            [fake.draggingPasteboard releaseGlobally];
        }
        {  // A drag held near the bottom of what shows scrolls the panel down, near the top up; neither once it has moved away or ended.
            NSClipView *clip = panelScroll.contentView;
            NSRect wasFrame = mapw.frame;
            NSSize least = mapw.contentMinSize;
            // Short enough for the panel's cards to scroll: with the toolbar in the title bar, the content at its least size holds them
            // all, so the window is made shorter than that for this check.
            mapw.contentMinSize = NSMakeSize(least.width, least.height - 160);
            [mapw setContentSize:mapw.contentMinSize];
            pump(0.3);
            [clip scrollToPoint:NSZeroPoint];
            [panelScroll reflectScrolledClipView:clip];
            [mapw.contentView layoutSubtreeIfNeeded];
            NSRect visible = clip.bounds;
            CGFloat room = NSHeight(panelScroll.documentView.frame) - NSHeight(visible);
            fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
            pickUp(@"situation");
            over(panelScroll,
                 [clip convertPoint:NSMakePoint(NSMidX(visible), clip.isFlipped ? NSMaxY(visible) - 4 : NSMinY(visible) + 4) toView:nil]);
            pump(0.3);
            CGFloat down = fabs(clip.bounds.origin.y);
            leave(panelScroll);
            CGFloat parked = clip.bounds.origin.y;
            pump(0.2);
            bool stopped = clip.bounds.origin.y == parked && !lineOf(panel);
            visible = clip.bounds;
            over(panelScroll,
                 [clip convertPoint:NSMakePoint(NSMidX(visible), clip.isFlipped ? NSMinY(visible) + 4 : NSMaxY(visible) - 4) toView:nil]);
            pump(0.3);
            CGFloat up = fabs(clip.bounds.origin.y);
            leave(panelScroll);
            CHECK(room > 40 && down > 20 && stopped && up < down - 20,
                  "A drag near the bottom of the panel scrolls it down (%.0f of %.0f points), stops when it leaves (%d), near the top scrolls it up (to %.0f)",
                  down, room, stopped, up);
            [clip scrollToPoint:NSZeroPoint];
            [panelScroll reflectScrolledClipView:clip];
            [mapw setFrame:wasFrame display:YES];
            mapw.contentMinSize = least;
            pump(0.2);
            [fake.draggingPasteboard releaseGlobally];
        }
        pump(0.2);  // what opened scrolled itself into sight; the panes are back at their tops, as they began
        for (NSScrollView *s in @[ sideScroll, panelScroll ]) {
            [s.contentView scrollToPoint:NSZeroPoint];
            [s reflectScrolledClipView:s.contentView];
        }
        CHECK([order(side) isEqualToString:sideFirst] && [order(panel) isEqualToString:panelFirst] &&
                  saved(@"mapSidebarOrder").length == 0 && saved(@"mapPanelOrder").length == 0 && overlaps(mapw.contentView) == 0,
              "After moving cards about: the cards in their first order, nothing kept, nothing overlapping (%d)", overlaps(mapw.contentView));
    }

    // Interacting: zoom, a click on a square lists its QSOs, a hover names a DXCC, the list goes to the record.
    mapView = nil;  // inside the split views
    std::function<void(NSView *)> findMap = [&](NSView *v) {
        if ([NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) mapView = v;
        for (NSView *sub in v.subviews)
            if (!mapView) findMap(sub);
    };
    findMap(mapw.contentView);
    [findButton(mapw.contentView, @"+") performClick:nil];
    [findButton(mapw.contentView, @"+") performClick:nil];
    CHECK(zoomShown() == "2.2×", "zoomed in twice: %s", zoomShown().c_str());
    [findButton(mapw.contentView, @"World") performClick:nil];
    CHECK(zoomShown() == "1.0×", "back to the world: %s", zoomShown().c_str());
    [findButton(mapw.contentView, @"Fit Log") performClick:nil];
    CHECK(std::atof(zoomShown().c_str()) > 1.2, "Fit Log zooms to the QSOs: %s", zoomShown().c_str());
    for (int i = 0; i < 2; ++i) {  // closer, clear of US-1234's badge in FN20 next door
        NSPoint at = pointFor(-73, 41.5);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
    }
    NSPoint fn31 = pointFor(-73, 41.5);  // inside FN31, K1AB's square
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, fn31, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, fn31, 1)];
    qsoList = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    CHECK(qsoList && [qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"K1AB"] &&
              [labelContaining(mapw.contentView, @"FN31:") hasPrefix:@"FN31: 1 QSO, confirmed (K1AB)"],
          "a click on FN31 lists its QSO: %s [%s] zoom %s", labelContaining(mapw.contentView, @"FN31").UTF8String,
          ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.status")).stringValue.UTF8String, zoomShown().c_str());
    H.pos = 0;
    [qsoList selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    [NSApp sendAction:qsoList.doubleAction to:qsoList.target from:qsoList];
    CHECK(H.pos == (intptr_t)H.doc.find("<CALL:4>K1AB"), "double-clicking the QSO goes to its record (%ld)", (long)H.pos);
    {  // one QSO chosen: View QSO in the selected panel goes to it too
        NSButton *viewQso = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.viewqso");
        H.pos = 0;
        [viewQso performClick:nil];
        CHECK(viewQso && !viewQso.hidden && H.pos == (intptr_t)H.doc.find("<CALL:4>K1AB"), "View QSO goes to the record (%ld)", (long)H.pos);
    }
    {  // clicking off, on the open sea, or Escape, chooses nothing; a click on what is chosen keeps it
        NSView *badge = viewWithIdentifier(mapw.contentView, @"map.chosen.kind");
        auto click = [&](NSPoint at) {
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
        };
        bool chosen = badge && !badge.hidden;
        click(pointFor(-70, 40));  // the Atlantic south of Cape Cod, in FN50
        bool sea = badge.hidden;
        click(fn31);
        bool back = !badge.hidden;
        click(fn31);
        bool again = !badge.hidden;
        NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:mapw.windowNumber context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b"
                                       isARepeat:NO keyCode:53];
        [mapView keyDown:esc];
        CHECK(chosen && sea && back && again && badge.hidden, "clicking off chooses nothing: the sea %d, FN31 again %d %d, Escape %d", sea,
              back, again, badge.hidden);
        click(fn31);
    }
    {  // a Recent row's own menu: Zoom to It zooms to the QSO, where a double-click goes to its record (a Selected row, already
       // chosen on the map, has no Center or Zoom to It)
        NSSegmentedControl *kinds = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        const NSInteger kindWas = kinds.selectedSegment;
        kinds.selectedSegment = 4;  // Recent
        [kinds sendAction:kinds.action to:kinds.target];
        pump(0.2);
        NSInteger k1ab = -1;
        for (NSInteger row = 0; row < [qsoList.dataSource numberOfRowsInTableView:qsoList]; ++row)
            if ([cell(qsoList, row, @"call") isEqualToString:@"K1AB"]) k1ab = row;
        NSInteger zoomItem = -1;
        NSMenu *rowMenu = qsoList.menu;
        if (k1ab >= 0) {
            [qsoList selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)k1ab] byExtendingSelection:NO];
            [rowMenu.delegate menuNeedsUpdate:rowMenu];
            zoomItem = [rowMenu indexOfItemWithTitle:@"Zoom to It"];
        }
        const std::string zoomWas = zoomShown();
        H.pos = 0;
        if (zoomItem >= 0) [rowMenu performActionForItemAtIndex:zoomItem];
        pump(0.2);
        CHECK(k1ab >= 0 && zoomItem >= 0 && H.pos == 0 && std::atof(zoomShown().c_str()) > std::atof(zoomWas.c_str()),
              "Zoom to It on K1AB's Recent row (%ld, item %ld) zooms to it (%s to %s) and stays on the map (record at %ld)", (long)k1ab,
              (long)zoomItem, zoomWas.c_str(), zoomShown().c_str(), (long)H.pos);
        kinds.selectedSegment = kindWas;
        [kinds sendAction:kinds.action to:kinds.target];
        pump(0.2);
    }
    [findButton(mapw.contentView, @"World") performClick:nil];
    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(12.43, 41.90), 0)];  // 1A's centre in the test country file
    CHECK([labelContaining(mapw.contentView, @"DXCC 246") containsString:@"(DXCC 246): 1 QSO, confirmed (1A0C)"],
          "hovering a DXCC dot names it: %s", labelContaining(mapw.contentView, @"DXCC").UTF8String);
    [findButton(mapw.contentView, @"World") performClick:nil];
    for (int i = 0; i < 4; ++i) {  // double-clicks zoom in where they land
        NSPoint at = pointFor(-73, 41.5);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
    }
    CHECK(zoomShown() == "16×", "four double-clicks: %s", zoomShown().c_str());
    if (mapw) snapshot(mapw, "map-zoomed");
    [findButton(mapw.contentView, @"World") performClick:nil];
    for (int i = 0; i < 3; ++i) {  // the Great Lakes at 8x: lakes, rivers, state lines
        NSPoint at = pointFor(-84, 44);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
    }
    if (mapw) snapshot(mapw, "map-great-lakes");

    // Contacts: a pin at K1AB's own place (its 6-character grid, FN31pr); a click on the pin's head lists the QSO and says where the
    // place came from.
    contactsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.contacts");
    CHECK(contactsBox && contactsBox.state == NSControlStateValueOff, "Contacts starts off");
    contactsBox.state = NSControlStateValueOn;
    [contactsBox sendAction:contactsBox.action to:contactsBox.target];
    [findButton(mapw.contentView, @"Fit Log") performClick:nil];
    for (int i = 0; i < 2; ++i) {
        NSPoint at = pointFor(-72.7083, 41.7292);
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
    }
    NSPoint pinHead = pointFor(-72.7083, 41.7292);
    pinHead.y += 8.8;  // the head sits above the point
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pinHead, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pinHead, 1)];
    NSTableView *contactList = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
    CHECK([contactList.dataSource numberOfRowsInTableView:contactList] == 1 && [cell(contactList, 0, @"call") isEqualToString:@"K1AB"] &&
              [labelContaining(mapw.contentView, @"K1AB:") hasPrefix:@"K1AB: 1 QSO at 41.7292 N, 72.7083 W (from FN31pr)."] &&
              [labelContaining(mapw.contentView, @"K1AB:") containsString:@"from EN52WA."],
          "a click on the contact's pin: %s", labelContaining(mapw.contentView, @"K1AB:").UTF8String);
    {
        NSMutableArray *labels = [NSMutableArray array];
        collect(viewWithIdentifier(mapw.contentView, @"map.chosen.facts"), NSTextField.class, labels);
        NSMutableArray *texts = [NSMutableArray array];
        for (NSTextField *f in labels) [texts addObject:f.stringValue];
        NSString *facts = [texts componentsJoinedByString:@"|"];
        CHECK([facts containsString:@"Name|Ann|"], "the contact's operator, from the QSO's NAME: %s", facts.UTF8String);
    }
    snapshot(mapw, "map-contacts");
    contactsBox.state = NSControlStateValueOff;
    [contactsBox sendAction:contactsBox.action to:contactsBox.target];

    // The projection, Colour by, Other programs and Region popups, which the parts after this one use.
    proj = findPopupWith(mapw.contentView, @"Equal Earth");
    colour = findPopupWith(mapw.contentView, @"Colour by band");
    programsMenu = findPopupWith(mapw.contentView, @"Show All");
    regionMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.region");
    CHECK(proj && colour && [moreItem(@"map.display.open").title isEqualToString:@"Map Display…"] &&
              !findPopupWith(mapw.contentView, @"Legend") &&
              programsMenu && regionMenu && (NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines") &&
              [proj itemAtIndex:3].enabled &&
              [[proj itemAtIndex:3].title isEqualToString:@"Globe from EN52WA"],
          "projection, colour, Style and Other programs controls; the globe from the log's grid: %s",
          proj ? [proj itemAtIndex:3].title.UTF8String : "");
}

#pragma mark - Closed

void closing() {
    [mapw orderOut:nil];
}

}  // namespace interactivemap
