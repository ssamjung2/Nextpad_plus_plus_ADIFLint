// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's picture as layers (Panels/Map/MapPicture.mm, MapLayerTable.h): each a view of its own, drawn only when what
// it shows changes. Hover draws hover's layer and no map layer; a change draws the layers that show it and no other (Map Detail's
// regions the layers that draw its paths, the ground too); a hidden layer keeps no picture; the legend and the scale bar (the chrome) stay where they are while a gesture moves the
// map under them, and are where they were after; a pan within the margin shows the land the map draws there, not the ocean alone (the
// ground, only a margin with the terrain off, hidden); after each change the screen shows what drawing every layer again shows (no
// layer left stale), read from the window server's own picture of the window; the band counts, the parks' filter and park places
// set again unchanged draw nothing. By Night the layers are the day's, drawn as by day for the screen and recoloured by the filters on
// the picture's frame, hover's and the chrome's views: a drag's step and hover recolour nothing on the CPU; the filters follow the
// palette. Night Mode reddens the Map window's title bar and toolbar as it does its content (UI/Night.mm), read from the window
// server's picture of the title bar.
//
// Needs:    the Map open (after gestures).
// Leaves:   the document, the boxes, the palette, the projection and the view as they were.
// Reads:    the Map's signposts through its timing hook (Panels/Map/MapSignposts.h: each layer's "layer.NAME" counted); the window's
//           picture from the window server (CGWindowListCreateImage of this process's own window, looked up at run time).

#import "Harness.h"
#import "Parts.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

#include <dlfcn.h>
#include <map>
#include <set>
#include <vector>

#include "adif_world.h"
#include "adif_worked.h"

namespace interactivemap {

namespace {

std::map<std::string, int> gDraws;  // the Map's intervals ended since the last reset, by name
void counting(const char *name, uint64_t, uint64_t) { ++gDraws[name]; }
using HookFn = void (*)(const char *, uint64_t, uint64_t);
void setHook(HookFn f) { ((void (*)(id, SEL, HookFn))objc_msgSend)(NSClassFromString(@"ADIFMapView"), NSSelectorFromString(@"setTimingHook:"), f); }

const char *const kLayers[] = {"ground", "map", "sky", "lines", "spotlines", "markers", "live", "selection", "inhand", "hover", "chrome"};

// The layers drawn since the last reset, by name ("map chrome"), and how many of the map's own (all but hover and the chrome).
std::string drawnLayers() {
    std::string out;
    for (const char *l : kLayers)
        if (gDraws["layer." + std::string(l)]) out += (out.empty() ? "" : " ") + std::string(l);
    return out.empty() ? "none" : out;
}
int mapLayersDrawn() {
    int n = 0;
    for (const char *l : kLayers)
        if (strcmp(l, "hover") && strcmp(l, "chrome")) n += gDraws["layer." + std::string(l)];
    return n;
}

// The map drawn as the run loop draws it: what is marked, then committed.
void settle() {
    pump(0.05);
    [mapView displayIfNeeded];
    [NSClassFromString(@"CATransaction") flush];
}

NSView *layerView(const char *name) { return viewWithIdentifier(mapView, [@"map.layer." stringByAppendingString:@(name)]); }

// The pixels of two such pictures that differ by more than `levels` in a sample, and how many bytes differ at all.
size_t pixelsPast(NSData *a, NSData *b, int levels, size_t *bytes) {
    *bytes = bytesDiffering(a, b);
    if (a.length != b.length) return SIZE_MAX;
    const uint8_t *x = (const uint8_t *)a.bytes, *y = (const uint8_t *)b.bytes;
    size_t n = 0;
    for (NSUInteger i = 0; i + 3 < a.length; i += 4)
        for (int k = 0; k < 4; ++k)
            if (std::abs((int)x[i + k] - (int)y[i + k]) > levels) {
                ++n;
                break;
            }
    return n;
}

// After a change, the screen as every layer drawn again would show it: the layers held are none of them stale. When it isn't, each
// layer drawn again alone, in order, says which held a stale picture: the screen changed when it was drawn, by more than the window
// server's own rounding of a translucent layer over others (a level or two in a few samples: a merged tree's run once saw the chrome
// 2 to 6 bytes apart after every change, a stale layer's picture differs by far more).
std::string heldIsWhole() {
    settle();
    NSData *held = mapShown();
    if (!held.length) return "(no picture from the window server)";
    std::string stale;
    for (const char *l : kLayers) {
        NSView *v = layerView(l);
        if (!v || v.hidden) continue;
        if ([v isKindOfClass:NSClassFromString(@"ADIFMapLayerView")]) [v display];
        else [v.layer setNeedsDisplay], [v.layer displayIfNeeded];
        [NSClassFromString(@"CATransaction") flush];
        NSData *now = mapShown();
        size_t bytes = 0, pixels = pixelsPast(held, now, 2, &bytes);
        if (pixels)
            stale += (stale.empty() ? "" : ", ") + std::string(l) + " (" + std::to_string(pixels) + " pixels past 2 levels, " + std::to_string(bytes) +
                     " bytes)";
        held = now;
    }
    return stale.empty() ? "" : "stale: " + stale;
}

// A pixel of the window server's picture of the map view at a point of the view (y up): its bytes.
std::array<int, 4> shownPixel(NSData *picture, NSPoint at) {
    std::array<int, 4> out{-1, -1, -1, -1};
    CGFloat s = mapView.window.backingScaleFactor;
    NSInteger w = (NSInteger)std::lround(NSWidth(mapView.bounds) * s), h = (NSInteger)std::lround(NSHeight(mapView.bounds) * s);
    if (!w || picture.length != (NSUInteger)(w * h * 4)) return out;  // mapShown's: its rows from the top, 4 bytes a pixel
    NSInteger x = (NSInteger)std::floor(at.x * s), y = h - 1 - (NSInteger)std::floor(at.y * s);
    if (x < 0 || y < 0 || x >= w || y >= h) return out;
    const uint8_t *p = (const uint8_t *)picture.bytes + (NSUInteger)(y * w + x) * 4;
    for (int i = 0; i < 4; ++i) out[(size_t)i] = p[i];
    return out;
}
int pixelGap(const std::array<int, 4> &a, const std::array<int, 4> &b) {
    int g = 0;
    for (size_t i = 0; i < 4; ++i) g = std::max(g, std::abs(a[i] - b[i]));
    return g;
}

NSEvent *dragBy(int dx, int dy) {  // deltas in points, as the mouse moved (down is +y)
    CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, dx);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, dy);
    NSEvent *n = [NSEvent eventWithCGEvent:e];
    CFRelease(e);
    return n;
}

// A log of its own: the north-east of the US, a contact's exact place, two states, a line to each.
const char *const kLog =
    "picture\n<ADIF_VER:5>3.1.7\n<EOH>\n"
    "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN31pr <MY_GRIDSQUARE:6>EN52wa <STATE:2>CT "
    "<LOTW_QSL_RCVD:1>Y <EOR>\n"
    "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:6>FN20sq <MY_GRIDSQUARE:6>EN52wa <STATE:2>NJ "
    "<LAT:11>N040 50.000 <LON:11>W074 30.000 <EOR>\n"
    "<CALL:5>N3XYZ <QSO_DATE:8>20261010 <TIME_ON:4>0100 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:6>FN10ab <MY_GRIDSQUARE:6>EN52wa <STATE:2>PA "
    "<QSL_RCVD:1>Y <EOR>\n";

// The display woken and kept awake while it lives: asleep, the window server's picture of the window isn't the screen's (read at
// another scale, or not at all). As caffeinate -u -d does for tools/map-benchmark.sh: IOKit's user activity, looked up at run time.
struct DisplayAwake {
    uint32_t activity = 0, awake = 0;
    DisplayAwake() {
        auto declare = (int (*)(CFStringRef, int, uint32_t *))dlsym(RTLD_DEFAULT, "IOPMAssertionDeclareUserActivity");
        auto create = (int (*)(CFStringRef, uint32_t, CFStringRef, uint32_t *))dlsym(RTLD_DEFAULT, "IOPMAssertionCreateWithName");
        if (declare) declare(CFSTR("ADIF Lint's harness reads the window server's picture"), 0 /* kIOPMUserActiveLocal */, &activity);
        if (create)
            create(CFSTR("PreventUserIdleDisplaySleep"), 255 /* kIOPMAssertionLevelOn */, CFSTR("ADIF Lint's harness reads the window server's picture"),
                   &awake);
    }
    ~DisplayAwake() {
        auto release = (int (*)(uint32_t))dlsym(RTLD_DEFAULT, "IOPMAssertionRelease");
        if (!release) return;
        if (activity) release(activity);
        if (awake) release(awake);
    }
};

// The window server's picture of a window's title bar (its toolbar's too: above its content's layout rect), drawn into 8-bit sRGB as
// mapShown does (the picture's own pixels may be wider): how many of its pixels are not red (green or blue above 0.6 of their red, and
// 8 of 255: the filter's pure red keeps a little green and blue in sRGB), and how many are lit red (above 24), each as a share of them
// all.
struct TitleBarSays {
    double coloured = -1, lit = -1;
};
TitleBarSays titleBarShown(NSWindow *w) {
    using CaptureFn = CGImageRef (*)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);
    static CaptureFn capture = (CaptureFn)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    TitleBarSays says;
    if (!capture || !w.windowNumber) return says;
    CGImageRef img = capture(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID)w.windowNumber,
                             kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution);
    if (!img) return says;
    size_t width = CGImageGetWidth(img), height = CGImageGetHeight(img);
    size_t bar = std::min(height, (size_t)std::lround((NSHeight(w.frame) - NSMaxY(w.contentLayoutRect)) * (CGFloat)width / NSWidth(w.frame)));
    std::vector<uint8_t> px(width * height * 4);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(px.data(), width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
    if (ctx) {
        CGContextSetBlendMode(ctx, kCGBlendModeCopy);
        CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)width, (CGFloat)height), img);
        CGContextRelease(ctx);
    }
    CGColorSpaceRelease(space);
    CGImageRelease(img);
    if (!ctx) return says;
    long n = 0, coloured = 0, lit = 0;
    for (size_t y = 2; y + 2 < bar; y += 2)  // the bitmap's rows from the top
        for (size_t x = 4; x + 4 < width; x += 2) {
            const uint8_t *p = &px[(y * width + x) * 4];
            ++n;
            coloured += std::max(p[1], p[2]) > 0.6 * p[0] + 8;
            lit += p[0] > 24;
        }
    if (n) says = {(double)coloured / (double)n, (double)lit / (double)n};
    return says;
}

}  // namespace

#pragma mark - The picture's layers

void pictureLayers() {
    DisplayAwake awake;
    run("Map & Explorer...");
    pump(0.2);
    if (!mapw || !layerView("map") || ![mapView respondsToSelector:NSSelectorFromString(@"layerDrawsForTests")]) {
        CHECK(false, "the Map's picture is drawn in layers (map.layer.map, layerDrawsForTests)");
        return;
    }
    {  // The views, in the table's order: in the picture's frame the surface's (drawn again at a gesture's steps), then the marks' mover
       // with the marks' (moved), then the globe's turn when made; hover and the chrome above the frame.
        NSView *marks = viewWithIdentifier(mapView, @"map.marksmove"), *frame = viewWithIdentifier(mapView, @"map.pictureframe");
        std::string surface, marked, above, after;
        bool pastMarks = false;
        for (NSView *v in frame.subviews) {
            if (v == marks) pastMarks = true;
            else if (!pastMarks && [v.identifier hasPrefix:@"map.layer."])
                surface += (surface.empty() ? "" : " ") + std::string([v.identifier substringFromIndex:10].UTF8String);
            else if (pastMarks) after += (after.empty() ? "" : " ") + std::string(v.identifier.UTF8String ?: "?");
        }
        for (NSView *v in marks.subviews) marked += (marked.empty() ? "" : " ") + std::string([v.identifier substringFromIndex:10].UTF8String);
        NSUInteger frameAt = [mapView.subviews indexOfObject:frame];
        for (NSUInteger i = frameAt + 1; i < mapView.subviews.count; ++i)
            if ([mapView.subviews[i].identifier hasPrefix:@"map.layer."])
                above += (above.empty() ? "" : " ") + std::string([mapView.subviews[i].identifier substringFromIndex:10].UTF8String);
        CHECK(surface == "ground map sky" && marked == "lines spotlines markers live selection inhand" && (after.empty() || after == "map.turn") &&
                  above == "hover chrome",
              "the picture's layers: in its frame the surface's (%s), then the marks' mover's (%s), then %s; above its frame, not moved (%s)",
              surface.c_str(), marked.c_str(), after.empty() ? "nothing" : after.c_str(), above.c_str());
    }
    std::string docWas = H.doc, pathWas = H.path;
    H.doc = kLog;
    H.path = std::string(tmp.UTF8String) + "/picture.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    waitUntil([] { return [mapSummary() hasPrefix:@"3 grid squares"]; }, 10);
    std::vector<std::pair<NSButton *, NSControlStateValue>> boxesWas;
    // On: the lines, the worked squares, states, the contacts. Off: what follows the clock (the spots' ages, the sun, the aurora, the
    // beacons' turns), which two pictures a moment apart could draw differently.
    for (NSString *ident in @[ @"map.lines", @"map.show.grid", @"map.show.states", @"map.contacts", @"map.show.spots", @"map.greyline",
                               @"map.daynight", @"map.aurora", @"map.beacons", @"map.spotheat" ]) {
        NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, ident);
        if (!b) continue;
        boxesWas.emplace_back(b, b.state);
        setBox(b, [@[ @"map.lines", @"map.show.grid", @"map.show.states", @"map.contacts" ] containsObject:ident]);
    }
    NSString *projWas = proj.titleOfSelectedItem;
    NSSegmentedControl *paletteBar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
    NSInteger paletteWas = paletteBar.selectedSegment;
    if (paletteBar.selectedSegment != 0) {
        paletteBar.selectedSegment = 0;
        [paletteBar sendAction:paletteBar.action to:paletteBar.target];
    }
    pick(proj, @"Equirectangular");
    auto east = [] {  // the north-east of the US and the Atlantic, at about 8x
        showBox(-80, 37, -66, 45);
        settle();
    };
    east();
    [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                            windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
    settle();
    setHook(counting);
    auto reset = [] { gDraws.clear(); };

    {  // Hover: the pointer over a worked square, then a contact, then away; each time hover's layer drawn and no map layer.
        std::string seen;
        bool none = true;
        for (const auto &[lon, lat] : std::vector<std::pair<double, double>>{{-72.7, 41.7}, {-74.5, 40.8333}, {-60, 30}}) {
            reset();
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(lon, lat), 0)];
            settle();
            seen += (seen.empty() ? "" : "; ") + std::string(hoverText().UTF8String ?: "") + ": " + drawnLayers();
            none = none && mapLayersDrawn() == 0 && gDraws["layer.hover"] >= 1;
        }
        CHECK(none, "hover draws hover's own layer and no map layer (%s)", seen.c_str());
    }
    {  // A change draws the layers that show it, and only those (the pointer away: hover draws from every one of the look's fields).
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                                windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
        struct Change {
            const char *what, *wanted;
            std::function<void()> make;
        };
        NSSegmentedControl *units = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.units");
        NSInteger unitsWas = units.selectedSegment;
        std::vector<Change> changes = {
            {"the scale's unit", "chrome", [&] {
                 units.selectedSegment = 1 - units.selectedSegment;
                 [units sendAction:units.action to:units.target];
             }},
            // Off, the lines' layer is hidden (nothing of it drawn or kept); the legend loses their entry.
            {"the lines off", "chrome", [] { setBox((NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines"), false); }},
            {"the lines on", "lines chrome", [] { setBox((NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines"), true); }},
            {"a square chosen", "selection", [] {
                 NSPoint at = pointFor(-72.7, 41.7);
                 [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                 [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
             }},
            {"nothing chosen (Escape)", "none", [] {  // the selection's layer hidden: nothing to draw
                 unichar esc = 27;
                 NSString *e = [NSString stringWithCharacters:&esc length:1];
                 [mapView keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                               windowNumber:mapw.windowNumber context:nil characters:e charactersIgnoringModifiers:e
                                                  isARepeat:NO keyCode:53]];
             }},
        };
        std::string seen;
        bool only = true;
        for (const Change &c : changes) {
            settle();
            reset();
            c.make();
            settle();
            pump(0.3);  // what the change queues (the list's refill)
            settle();
            std::string drawn = drawnLayers();
            seen += (seen.empty() ? "" : "; ") + std::string(c.what) + ": " + drawn;
            only = only && drawn == c.wanted;
        }
        if (units.selectedSegment != unitsWas) {
            units.selectedSegment = unitsWas;
            [units sendAction:units.action to:units.target];
        }
        CHECK(only, "a change draws the layers that show it and no other (%s)", seen.c_str());
    }
    {  // Map Detail's regions downloaded or removed (none here): the layers that show its paths and are shown are drawn again, as for
       // IOTA's list, the ground with them when it shows (its base map takes Map Detail's paths from 12x: drawn again where it is, not
       // only placed; with the terrain off, hidden); the others (the markers, always shown) are not.
        settle();
        reset();
        ((void (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"osmChanged"));
        settle();
        const std::set<std::string> detail = {"ground", "map", "lines", "selection", "hover", "chrome"};  // MapLayerTable.h's kChangeDetail
        std::string shown, wanted;
        for (const char *l : kLayers)
            if (!layerView(l).hidden) {
                shown += (shown.empty() ? "" : " ") + std::string(l);
                if (detail.count(l)) wanted += (wanted.empty() ? "" : " ") + std::string(l);
            }
        std::string drawn = drawnLayers();
        bool ground = layerView("ground").hidden ? gDraws["layer.ground"] == 0 : gDraws["layer.ground"] == 1;
        CHECK(drawn == wanted && ground && gDraws["layer.markers"] == 0,
              "Map Detail's regions changed: the layers shown that draw its paths drawn again (%s; wanted %s; shown: %s), the ground too when "
              "it shows, not the markers",
              drawn.c_str(), wanted.c_str(), shown.c_str());
    }
    {  // The chrome stays where it is during a gesture, under which the map moves (the marks moved with it); after it, where it was.
        settle();
        NSView *chrome = layerView("chrome"), *frame = viewWithIdentifier(mapView, @"map.pictureframe");
        NSRect legend = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue;
        NSPoint corner = NSMakePoint(NSMinX(legend), NSMinY(legend));
        auto shownAt = [&](NSView *v, NSPoint p) {  // where Core Animation shows a point of the view's layer, in the map view's
            [mapView displayIfNeeded];
            return NSPointFromCGPoint([mapView.layer convertPoint:NSPointToCGPoint(p) fromLayer:v.layer]);
        };
        NSPoint mid = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds));
        NSPoint inside = [mapView convertPoint:mid toView:nil];
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        settle();  // a click can make the map first responder (its focus marks it): drawn before the drag, as between a person's events
        reset();
        [mapView mouseDragged:dragBy(60, 20)];
        [mapView mouseDragged:dragBy(40, 10)];
        bool under = ((BOOL (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"gesturing"));
        NSPoint legendShown = shownAt(chrome, corner), mapShown = shownAt(layerView("markers"), mid);
        bool outside = ![chrome isDescendantOf:frame] && NSEqualRects(chrome.frame, mapView.bounds);
        int during = gDraws["layer.chrome"];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        NSRect legendAfter = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue;
        double stayed = std::hypot(legendShown.x - corner.x, legendShown.y - corner.y), moved = std::hypot(mapShown.x - mid.x, mapShown.y - mid.y);
        CHECK(under && outside && stayed < 1e-6 && moved > 99 && during == 0 && !NSIsEmptyRect(legend) && NSEqualRects(legend, legendAfter) &&
                  gDraws["layer.chrome"] >= 1,
              "the legend and the scale bar stay where they are while a drag moves the map (under way %d; the chrome outside the "
              "picture's frame %d; the legend's corner shown %.2f points from where it was, the marks' middle %.1f); the chrome not drawn "
              "meanwhile (%d); after it the legend where it was (%d), the chrome drawn again (%d)",
              under, outside, stayed, moved, during, NSEqualRects(legend, legendAfter), gDraws["layer.chrome"]);
        east();
    }
    {  // A hidden layer keeps no picture: its backing store let go when it is hidden (the selection's, drawn when a square was chosen,
       // hidden by Escape before; each other layer hidden), drawn again when it shows.
        settle();
        NSString *stores = ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, NSSelectorFromString(@"pictureStoresForTests"));
        // The spot lines' and the contact in hand's layers are counted apart: they still keep theirs while hidden, cause not found.
        int hidden = 0, kept = 0, apart = 0;
        for (NSString *part in [stores componentsSeparatedByString:@", "]) {
            if (![part containsString:@".hidden "]) continue;
            const bool holds = ![part hasSuffix:@" 0.0"];
            if ([part hasPrefix:@"spotlines."] || [part hasPrefix:@"inhand."]) apart += holds;
            else ++hidden, kept += holds;
        }
        CHECK(layerView("selection").hidden && [stores containsString:@"selection.hidden 0.0"] && hidden >= 1 && kept == 0,
              "a hidden layer keeps no picture: its store let go (%d of %d hidden kept; the spot lines' and in hand's apart, %d kept: %s)",
              kept, hidden, apart, stores.UTF8String);
    }
    {  // The margin: a drag that uncovers the view's west edge shows the land there (the map drawn for the view at the step; the ground,
       // with the terrain off only a margin the map covers, hidden and holding nothing), not the ocean.
        settle();
        NSPoint mid = NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds));
        NSPoint inside = [mapView convertPoint:mid toView:nil];
        NSPoint edge = NSMakePoint(40, NSMidY(mapView.bounds));  // over Ohio's and West Virginia's land after the drag, west of the log's
        NSView *ground = layerView("ground");
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        settle();
        reset();
        [mapView mouseDragged:dragBy(150, 0)];  // the picture 150 points east: its west edge uncovered
        [mapView displayIfNeeded];
        [NSClassFromString(@"CATransaction") flush];
        std::array<int, 4> uncovered = shownPixel(mapShown(), edge);
        bool reached = ground.hidden && ground.layer.contents == nil && gDraws["layer.map"] >= 1;
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        NSData *after = mapShown();  // the same place, now drawn sharp where the drag left the view
        std::array<int, 4> land = shownPixel(after, edge);
        std::array<int, 4> ocean = shownPixel(after, [mapView convertPoint:pointFor(-72.5, 38.2) fromView:nil]);  // off Delaware
        CHECK(reached && ocean[0] >= 0 && pixelGap(uncovered, land) <= 4 && pixelGap(uncovered, ocean) > 20,
              "a drag within the margin: the west edge it uncovers shows the land, the map drawn for the view there, the ground hidden (%d), "
              "as the settled map shows it (%d %d %d against %d %d %d), not the ocean (%d %d %d)",
              reached, uncovered[0], uncovered[1], uncovered[2], land[0], land[1], land[2], ocean[0], ocean[1], ocean[2]);
        east();
    }
    {  // No layer left stale: after each change, the screen shows what drawing every layer again shows.
        struct Change {
            const char *what;
            std::function<void()> make;
        };
        std::vector<Change> changes = {
            {"a QSO added", [] {
                 H.doc = std::string(kLog) + "<CALL:4>W1EE <QSO_DATE:8>20261013 <TIME_ON:4>1700 <BAND:3>40m <MODE:2>CW <GRIDSQUARE:6>FN42ab "
                                             "<MY_GRIDSQUARE:6>EN52wa <STATE:2>MA <EOR>\n";
                 notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                 waitUntil([] { return [mapSummary() hasPrefix:@"4 grid squares"]; }, 10);
             }},
            {"the colour-blind safe palette", [] {
                 NSSegmentedControl *bar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
                 bar.selectedSegment = 1;
                 [bar sendAction:bar.action to:bar.target];
             }},
            {"the standard palette", [] {
                 NSSegmentedControl *bar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
                 bar.selectedSegment = 0;
                 [bar sendAction:bar.action to:bar.target];
             }},
            {"the lines off", [] { setBox((NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines"), false); }},
            {"the states' worked areas off", [] { setBox((NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.states"), false); }},
            {"a square chosen", [] {
                 NSPoint at = pointFor(-72.7, 41.7);
                 [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                 [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
             }},
            {"the pointer over the contact", [] { [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.5, 40.8333), 0)]; }},
            {"a key pressed once (a pan)", [] {
                 unichar k = NSRightArrowFunctionKey;
                 NSString *c = [NSString stringWithCharacters:&k length:1];
                 [mapView keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                               windowNumber:mapw.windowNumber context:nil characters:c charactersIgnoringModifiers:c
                                                  isARepeat:NO keyCode:124]];
             }},
            {"a drag", [] {
                 NSPoint inside = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)) toView:nil];
                 [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
                 settle();
                 [mapView mouseDragged:dragBy(-30, 12)];
                 [mapView mouseDragged:dragBy(-25, 9)];
                 [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
             }},
            {"the document back", [] {
                 H.doc = kLog;
                 notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                 waitUntil([] { return [mapSummary() hasPrefix:@"3 grid squares"]; }, 10);
             }},
        };
        std::string seen;
        bool whole = true;
        for (const Change &c : changes) {
            c.make();
            std::string held = heldIsWhole();
            if (!held.empty()) whole = false, seen += (seen.empty() ? "" : "; ") + std::string(c.what) + ": " + held;
        }
        CHECK(whole, "after each change (a QSO added, the palettes, a box, a square chosen, hover, a pan, a drag, the document back), "
                     "the screen shows what drawing every layer again shows, to within 2 levels a sample (%s)",
              seen.empty() ? "each the same" : seen.c_str());
    }
    {  // Set again unchanged, the log's band counts, the parks' filter and park places mark nothing; set changed, their layers.
        using Counts = std::map<std::string, size_t>;
        auto counts = [] { return ((Counts (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"qsosPerBand")); };
        auto setCounts = [](const Counts &c) { ((void (*)(id, SEL, Counts))objc_msgSend)(mapView, NSSelectorFromString(@"setQsosPerBand:"), c); };
        auto setFilter = [](const adif::MapFilter &f) {
            ((void (*)(id, SEL, const adif::MapFilter &, BOOL))objc_msgSend)(mapView, NSSelectorFromString(@"setParkFilter:on:"), f, NO);
        };
        auto setPlaces = [](const adif::ParkPlaces &p, const std::string &name) {
            ((void (*)(id, SEL, const adif::ParkPlaces &, const std::string &))objc_msgSend)(mapView, NSSelectorFromString(@"setParkPlaces:named:"), p,
                                                                                            name);
        };
        auto drawsAfter = [&](const std::function<void()> &set) {
            settle();
            reset();
            set();
            settle();
            return drawnLayers();
        };
        Counts was = counts(), more = was;
        more["2190m"] += 1;
        adif::MapFilter filter;
        filter.potaLocations = {"US-ZZ"};
        adif::ParkPlaces places;
        places.locations = {"US-ZZ"};
        std::string sameCounts = drawsAfter([&] { setCounts(was); }), changedCounts = drawsAfter([&] { setCounts(more); });
        drawsAfter([&] { setCounts(was); });
        std::string changedFilter = drawsAfter([&] { setFilter(filter); }), sameFilter = drawsAfter([&] { setFilter(filter); });
        std::string changedPlaces = drawsAfter([&] { setPlaces(places, "US-ZZ"); }), samePlaces = drawsAfter([&] { setPlaces(places, "US-ZZ"); });
        drawsAfter([&] { setPlaces(adif::ParkPlaces(), ""); });  // as Parks left them: everywhere
        CHECK(sameCounts == "none" && sameFilter == "none" && samePlaces == "none" && changedCounts.find("markers") != std::string::npos &&
                  changedFilter.find("markers") != std::string::npos && changedPlaces.find("markers") != std::string::npos,
              "set again unchanged, the band counts, the parks' filter and the park places draw nothing (%s; %s; %s); changed, their layers "
              "(%s; %s; %s)",
              sameCounts.c_str(), sameFilter.c_str(), samePlaces.c_str(), changedCounts.c_str(), changedFilter.c_str(), changedPlaces.c_str());
    }
    {  // Copy Map (and Export PNG, the same picture) is the map as the view draws it, every layer it shows and no other (hover's and the
       // selection's with nothing lit would draw every part again), by day and by Night (the screen's groups, recoloured as the screen's
       // filters recolour them): each pixel of the copied PNG against the view drawn at the copy's scale.
        NSSegmentedControl *bar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                                windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
        auto copiedApart = [&](NSInteger palette, size_t *of) {
            bar.selectedSegment = palette;
            [bar sendAction:bar.action to:bar.target];
            settle();
            NSPasteboard *pb = gClipboard;
            [pb clearContents];
            chooseMore(@"map.toolbar.copy");
            NSData *png = [pb dataForType:NSPasteboardTypePNG];
            NSBitmapImageRep *copied = png ? [NSBitmapImageRep imageRepWithData:png] : nil, *view = drawnImage(mapView, 2);
            *of = 0;
            if (!copied || !view || copied.pixelsWide != view.pixelsWide || copied.pixelsHigh != view.pixelsHigh) return SIZE_MAX;
            size_t apart = 0;
            for (NSInteger y = 0; y < view.pixelsHigh; y += 2)
                for (NSInteger x = 0; x < view.pixelsWide; x += 2) {
                    NSUInteger a[4] = {0, 0, 0, 0}, b[4] = {0, 0, 0, 0};
                    [copied getPixel:a atX:x y:y];
                    [view getPixel:b atX:x y:y];
                    int d = 0;
                    for (int k = 0; k < 3; ++k) d = std::max(d, std::abs((int)a[k] - (int)b[k]));
                    apart += d > 2, ++*of;
                }
            return apart;
        };
        size_t dayOf = 0, nightOf = 0, day = copiedApart(0, &dayOf), night = copiedApart(4, &nightOf);
        copiedApart(0, &dayOf);
        CHECK(day == 0 && night == 0,
              "Copy Map's picture is the map as the view draws it: %zu of %zu pixels (every other one) past 2 levels, by Night %zu of %zu", day,
              dayOf, night, nightOf);
    }
    {  // Night: the layers as by day (the moved ones layers, not the map layer's), each drawn as by day for the screen and recoloured by
       // the filters on the picture's frame, hover's and the chrome's views (none recoloured on the CPU: nightRecolour); a drag's step
       // draws the surface's layers alone; hover draws hover's layer alone; the filters taken off by day and set again by Night.
        NSSegmentedControl *bar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
        auto palette = [&](NSInteger i) {
            bar.selectedSegment = i;
            [bar sendAction:bar.action to:bar.target];
            settle();
        };
        auto shownLayers = [] {
            std::string out;
            for (const char *l : kLayers)
                if (!layerView(l).hidden) out += (out.empty() ? "" : " ") + std::string(l);
            return out;
        };
        auto filters = [] {  // how many filters each of the three views has
            std::string out;
            for (NSString *ident in @[ @"map.pictureframe", @"map.layer.hover", @"map.layer.chrome" ])
                out += (out.empty() ? "" : " ") + std::to_string(viewWithIdentifier(mapView, ident).contentFilters.count);
            return out;
        };
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                                windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
        palette(0);
        std::string dayShown = shownLayers(), dayFilters = filters();
        reset();
        palette(4);
        std::string nightShown = shownLayers(), nightFilters = filters(), nightDrawn = drawnLayers();
        int recoloured = gDraws["nightRecolour"];
        CHECK(nightShown == dayShown && nightDrawn == nightShown && recoloured == 0 && dayFilters == "0 0 0" && nightFilters == "4 4 4",
              "Night on: the layers shown as by day (%s; by day %s), each drawn for the screen (%s), none recoloured on the CPU (%d); the "
              "Night filters on the picture's frame, hover's and the chrome's views (%s; by day %s)",
              nightShown.c_str(), dayShown.c_str(), nightDrawn.c_str(), recoloured, nightFilters.c_str(), dayFilters.c_str());
        {  // A worked square by Night has a light edge, 3:1 or more against the land beside it (WCAG 2's contrast ratio, of relative
           // luminance), its fill as it was (under 3:1): FN20 (W2CD, worked, not confirmed), its south edge at 75.7 W, FM29 below it
           // not worked (FN10 west of it is confirmed, as bright as the edge by Night). Shown large (a square some 80 points wide), the
           // squares shown and every other layer's box off (the lines, the states, the zones' outlines…), so the land beside it is the
           // land. Read from the picture as Copy Map has it (the Night filters' recolouring, done on the CPU): the edge's brightest half
           // point within 1.5 of it, the fill (along 40.3 N) and the land (along 39.8 N) each a mean between 75.95 and 75.7 W.
            SEL viewSel = NSSelectorFromString(@"viewLon:lat:zoom:"), showSel = NSSelectorFromString(@"showLon:lat:zoom:");
            double wasLon = 0, wasLat = 0, wasZoom = 1;
            ((BOOL (*)(id, SEL, double *, double *, double *))objc_msgSend)(mapView, viewSel, &wasLon, &wasLat, &wasZoom);
            ((void (*)(id, SEL, double, double, double))objc_msgSend)(mapView, showSel, -75.7, 40.0, 16.0);
            NSButton *squares = mapBox(@"show", @"grid");
            std::vector<std::pair<NSButton *, NSControlStateValue>> was;
            NSMutableArray<NSButton *> *boxes = [NSMutableArray array];
            std::function<void(NSView *)> collect = [&](NSView *v) {
                if ([v isKindOfClass:NSButton.class] && ([v.identifier hasPrefix:@"map.show."] || [v.identifier hasPrefix:@"map.overlay."] ||
                                                         [v.identifier isEqualToString:@"map.lines"]))
                    [boxes addObject:(NSButton *)v];
                for (NSView *sub in v.subviews) collect(sub);
            };
            collect(mapw.contentView);
            for (NSButton *b in boxes) was.emplace_back(b, b.state), setBox(b, b == squares);
            settle();
            NSBitmapImageRep *rep = drawnImage(mapView, 2);
            auto luminance = [](NSColor *c) {
                auto lin = [](double v) { return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
                return c ? 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent) : -1.0;
            };
            auto at = [&](double lon, double lat) { return [mapView convertPoint:pointFor(lon, lat) fromView:nil]; };
            NSPoint edge = at(-75.7, 40);
            CGFloat degree = std::fabs(at(-75.7, 41).y - edge.y);  // points
            auto mean = [&](double lat) {  // along `lat`, between 75.95 and 75.7 W
                double sum = 0;
                int n = 0;
                for (CGFloat x = at(-75.95, lat).x; x <= at(-75.7, lat).x; x += 0.5)
                    sum += luminance(drawnColour(rep, mapView, NSMakePoint(x, at(-75.8, lat).y))), ++n;
                return n ? sum / n : -1.0;
            };
            double land = mean(39.8), fill = mean(40.3), brightest = 0;
            std::string across;  // the luminances across the edge, for the message
            for (CGFloat dy = -1.5; dy <= 1.5; dy += 0.5) {
                double l = luminance(drawnColour(rep, mapView, NSMakePoint(edge.x, edge.y + dy)));
                brightest = std::max(brightest, l);
                char one[16];
                std::snprintf(one, sizeof one, "%s%.3f", across.empty() ? "" : " ", l);
                across += one;
            }
            double edgeContrast = (std::max(brightest, land) + 0.05) / (std::min(brightest, land) + 0.05),
                   fillContrast = (std::max(fill, land) + 0.05) / (std::min(fill, land) + 0.05);
            for (auto &[b, state] : was) setBox(b, state == NSControlStateValueOn);
            ((void (*)(id, SEL, double, double, double))objc_msgSend)(mapView, showSel, wasLon, wasLat, wasZoom);
            settle();
            CHECK(rep && squares && degree > 30 && land >= 0 && fill >= 0 && edgeContrast >= 3 && fillContrast > 1.2 && fillContrast < 3,
                  "by Night a worked square's edge %.2f:1 against the land beside it (3:1 or more), its fill as it was (%.2f:1; a degree %.0f "
                  "points; land %.3f, fill %.3f, across the edge %s)",
                  edgeContrast, fillContrast, degree, land, fill, across.c_str());
        }
        NSPoint inside = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)) toView:nil];
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        settle();
        reset();
        [mapView mouseDragged:dragBy(50, 15)];
        settle();
        std::string stepDrawn = drawnLayers();
        int stepRecoloured = gDraws["nightRecolour"];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        CHECK((stepDrawn == "map" || stepDrawn == "ground map" || stepDrawn == "map sky" || stepDrawn == "ground map sky") && stepRecoloured == 0,
              "a drag's step by Night: the surface's layers drawn for the view (%s), the marks moved, not drawn, no map-layer bitmap recoloured "
              "on the CPU (%d)",
              stepDrawn.c_str(), stepRecoloured);
        east();
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                                windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
        settle();  // nothing lit (the drag's end lit what was under the pointer)
        std::string seen;
        bool hoverOnly = true;
        for (const auto &[lon, lat] : std::vector<std::pair<double, double>>{{-72.7, 41.7}, {-74.5, 40.8333}, {-60, 30}}) {
            reset();
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(lon, lat), 0)];
            settle();
            seen += (seen.empty() ? "" : "; ") + std::string(hoverText().UTF8String ?: "") + ": " + drawnLayers();
            hoverOnly = hoverOnly && mapLayersDrawn() == 0 && gDraws["layer.hover"] >= 1 && gDraws["nightRecolour"] == 0;
        }
        CHECK(hoverOnly, "hover by Night draws hover's own layer and no map layer, nothing recoloured on the CPU (%s)", seen.c_str());
        [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                                windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
        palette(0);
        std::string offAgain = filters();
        palette(4);
        std::string onAgain = filters();
        palette(0);
        std::string offAtLast = filters();
        CHECK(offAgain == "0 0 0" && onAgain == "4 4 4" && offAtLast == "0 0 0",
              "the Night filters follow the palette: by day none (%s), by Night again on each view (%s), by day again none left (%s)",
              offAgain.c_str(), onAgain.c_str(), offAtLast.c_str());
    }
    setHook(nullptr);
    [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                            windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
    for (const auto &[b, state] : boxesWas) setBox(b, state == NSControlStateValue(NSControlStateValueOn));
    if (paletteBar.selectedSegment != paletteWas) {
        paletteBar.selectedSegment = paletteWas;
        [paletteBar sendAction:paletteBar.action to:paletteBar.target];
    }
    pick(proj, projWas);
    H.doc = docWas, H.path = pathWas;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    [findButton(mapw.contentView, @"World") performClick:nil];
    settle();

    // Night Mode: the Map's own window red on black in its title bar and toolbar as in its content, one filter's behaviour for the
    // whole window; by day again, the title bar as it was.
    [mapw makeKeyAndOrderFront:nil];
    pump(0.5);
    TitleBarSays day = titleBarShown(mapw);
    run("Night Mode");
    pump(0.8);
    TitleBarSays night = titleBarShown(mapw);
    run("Night Mode");
    pump(0.8);
    TitleBarSays dayAgain = titleBarShown(mapw);
    CHECK(day.coloured > 0.5 && night.coloured >= 0 && night.coloured < 0.01 && night.lit > 0.001 && dayAgain.coloured > 0.5,
          "Night Mode: the Map window's title bar and toolbar red on black (%.1f%% of their pixels not red, %.1f%% lit red; by day %.1f%% "
          "not red, and %.1f%% again after)",
          100 * night.coloured, 100 * night.lit, 100 * day.coloured, 100 * dayAgain.coloured);
}

}  // namespace interactivemap
