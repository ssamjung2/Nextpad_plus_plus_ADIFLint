// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's gesture checks (Panels/Map/MapGesture.mm): during a drag, a trackpad's pan and its momentum, a pinch, a wheel's
// turns and a held key's repeats, the map's features are drawn for the view at each step (on the globe, turned on the GPU while its
// pictures cover the view: Panels/Map/MapTurn.mm), the marks drawn already move where the steps put them, hover isn't worked out and
// the list isn't filled; at each way a gesture ends, the marks are drawn once, sharp, the picture one drawn with nothing kept would
// be, and hover and the list follow once.
//
// Needs:    the Map on the map log, as caches leaves it.
// Leaves:   the projection, the palette and the view as they were (Equirectangular, by day, the world).
// Reads:    the Map's intervals through its timing hook (Panels/Map/MapSignposts.h), counted by name: the layers' drawings,
//           turnStep, viewChanged, fillViewList and hitAt.

#import "Harness.h"
#import "Parts.h"

#import <QuartzCore/QuartzCore.h>

#include <map>

// A made event the Map asks only for what it carries (its location in the window, its phases, a pinch's magnification); the rest
// (deltas, precision, modifiers) from a real one.
@interface ADIFGestureEvent : NSObject
@property NSPoint locationInWindow;
@property NSEventPhase phase, momentumPhase;
@property CGFloat magnification;
@property(strong) NSEvent *real;
@end
@implementation ADIFGestureEvent
- (id)forwardingTargetForSelector:(SEL)sel {
    return self.real;
}
@end

namespace interactivemap {

namespace {

std::map<std::string, int> gCounts;  // the Map's intervals ended since the last reset, by name
void counting(const char *name, uint64_t, uint64_t) { ++gCounts[name]; }
using HookFn = void (*)(const char *, uint64_t, uint64_t);
void setHook(HookFn f) {
    ((void (*)(id, SEL, HookFn))objc_msgSend)(NSClassFromString(@"ADIFMapView"), NSSelectorFromString(@"setTimingHook:"), f);
}
int count(const char *name) { return gCounts.count(name) ? gCounts[name] : 0; }

bool gesturing() { return ((BOOL (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"gesturing")); }
NSView *pictureFrame() { return viewWithIdentifier(mapView, @"map.pictureframe"); }
NSView *marksMove() { return viewWithIdentifier(mapView, @"map.marksmove"); }
// Whether one of the surface's layers (the ground, the map, the sky) is marked and not drawn yet: after a display, none, each drawn for
// the view as it is.
bool surfaceMarked() {
    for (NSString *name in @[ @"ground", @"map", @"sky" ]) {
        NSView *v = viewWithIdentifier(mapView, [@"map.layer." stringByAppendingString:name]);
        if (v && !v.hidden && v.layer.needsDisplay) return true;
    }
    return false;
}

// A place's point in the map view (pointFor's is in the window).
NSPoint at(double lon, double lat) { return [mapView convertPoint:pointFor(lon, lat) fromView:nil]; }
NSPoint mid() { return NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)); }

// Where the moved marks show a point drawn at `p`: Core Animation's own mapping from the markers layer's layer to the map view's, the
// marks placed first (as the run loop's display places them).
NSPoint shownAt(NSPoint p) {
    [mapView displayIfNeeded];
    NSView *markers = viewWithIdentifier(mapView, @"map.layer.markers");
    return NSPointFromCGPoint([mapView.layer convertPoint:NSPointToCGPoint(p) fromLayer:markers.layer]);
}
double gap(NSPoint a, NSPoint b) { return std::hypot(a.x - b.x, a.y - b.y); }
// The marks unmoved: their mover's placement the identity, and (the Map shown) its layer's transform, once displayed; the frame the view's.
bool identity() {
    NSView *f = pictureFrame(), *m = marksMove();
    if (!f || !m || f.hidden || !NSEqualRects(f.bounds, NSMakeRect(0, 0, f.frame.size.width, f.frame.size.height))) return false;
    CGAffineTransform placed{};
    [[m valueForKey:@"placement"] getValue:&placed size:sizeof placed];
    if (!CGAffineTransformIsIdentity(placed)) return false;
    if (mapView.isHiddenOrHasHiddenAncestor || !mapView.window) return true;
    [mapView displayIfNeeded];
    return CGAffineTransformIsIdentity(m.layer.affineTransform) && NSEqualRects(m.frame, f.bounds);
}

id dragAt(int dx, int dy, NSPoint inWindow) {  // a drag's step with the pointer at a point of the window (the globe keeps the place under it)
    CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, dx);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, dy);
    ADIFGestureEvent *g = [[ADIFGestureEvent alloc] init];
    g.real = [NSEvent eventWithCGEvent:e];
    g.locationInWindow = inWindow;
    CFRelease(e);
    return g;
}

NSEvent *drag(int dx, int dy) {  // deltas in points, as the mouse moved (down is +y)
    CGEventRef e = CGEventCreateMouseEvent(nullptr, kCGEventLeftMouseDragged, CGPointMake(400, 400), kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, dx);
    CGEventSetIntegerValueField(e, kCGMouseEventDeltaY, dy);
    NSEvent *n = [NSEvent eventWithCGEvent:e];
    CFRelease(e);
    return n;
}

// A trackpad's scroll (pixels, so precise) with its phase and its momentum's (CGEvent's fields: began 1, changed 2, ended 4,
// cancelled 8, mayBegin 128; momentum began 1, changed 2, ended 3), at a point of the window.
id scroll(int dx, int dy, int phase, int momentum, NSPoint inWindow, bool option = false) {
    CGEventRef e = CGEventCreateScrollWheelEvent2(nullptr, kCGScrollEventUnitPixel, 2, dy, dx, 0);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, momentum);
    if (option) CGEventSetFlags(e, kCGEventFlagMaskAlternate);
    ADIFGestureEvent *g = [[ADIFGestureEvent alloc] init];
    g.real = [NSEvent eventWithCGEvent:e];
    g.phase = g.real.phase, g.momentumPhase = g.real.momentumPhase;
    g.locationInWindow = inWindow;
    CFRelease(e);
    return g;
}
id wheel(int lines, NSPoint inWindow) {  // a mouse's wheel: lines, no phases
    CGEventRef e = CGEventCreateScrollWheelEvent2(nullptr, kCGScrollEventUnitLine, 1, lines, 0, 0);
    ADIFGestureEvent *g = [[ADIFGestureEvent alloc] init];
    g.real = [NSEvent eventWithCGEvent:e];
    g.locationInWindow = inWindow;
    CFRelease(e);
    return g;
}
id pinch(double magnification, NSEventPhase phase, NSPoint inWindow) {  // AppKit makes no magnify events: one with what the Map asks
    ADIFGestureEvent *g = [[ADIFGestureEvent alloc] init];
    g.magnification = magnification, g.phase = phase;
    g.locationInWindow = inWindow;
    return g;
}
NSEvent *key(unichar k, bool repeat, NSEventType type = NSEventTypeKeyDown) {
    NSString *chars = [NSString stringWithCharacters:&k length:1];
    unsigned short code = k == NSRightArrowFunctionKey ? 124 : k == NSLeftArrowFunctionKey ? 123 : k == NSUpArrowFunctionKey ? 126 : 125;
    return [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber context:nil
                          characters:chars charactersIgnoringModifiers:chars isARepeat:repeat keyCode:code];
}

NSData *bytes(NSBitmapImageRep *rep) {
    return rep ? [NSData dataWithBytes:rep.bitmapData length:(NSUInteger)(rep.bytesPerRow * rep.pixelsHigh)] : [NSData data];
}
// The map drawn as the run loop draws it: what is marked, then committed.
void settle() {
    pump(0.05);
    [mapView displayIfNeeded];
    [NSClassFromString(@"CATransaction") flush];
}

NSData *drawn() {
    NSBitmapImageRep *rep = drawnImage(mapView, mapw.backingScaleFactor);
    return bytes(rep);
}
NSData *drawnAfresh() {
    ((void (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"dropCachesForTests"));
    return drawn();
}
// The end's picture: the picture back in place (unmoved), the map layer drawn since the gesture ended (`draws`: its drawings since then)
// with no layer marked left, so at the view as it is, and that drawing the one drawn with nothing kept, as a newly opened Map draws it.
std::string sharpAtEnd(int draws) {
    bool back = identity(), drawnNow = draws >= 1 && viewWithIdentifier(mapView, @"map.layer.map") && !interactivemap::layersMarked();
    NSData *kept = drawn(), *fresh = drawnAfresh();
    bool same = [kept isEqualToData:fresh];
    return back && drawnNow && same ? ""
                                    : std::string("unmoved ") + (back ? "1" : "0") + ", drawn " + (drawnNow ? "1" : "0") + ", fresh " +
                                          (same ? "1" : "0");
}

void segment(NSString *ident, NSInteger i) {
    NSSegmentedControl *bar = (NSSegmentedControl *)mapControl(ident);
    if (!bar || bar.selectedSegment == i) return;
    bar.selectedSegment = i;
    [bar sendAction:bar.action to:bar.target];
    pump(0.2);
}

}  // namespace

#pragma mark - Gestures

void gestures() {
    openPanel(@"map");
    pump(0.2);
    if (!mapw || ![mapView respondsToSelector:NSSelectorFromString(@"gesturing")] || !pictureFrame()) {
        CHECK(false, "the Map's view has gestures (gesturing, its picture's frame)");
        return;
    }
    NSString *projWas = proj.titleOfSelectedItem;
    NSSegmentedControl *paletteBar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
    NSInteger paletteWas = paletteBar.selectedSegment;
    segment(@"map.palette", 0);
    pick(proj, @"Equirectangular");
    if (!shown(@"map.list")) [(NSButton *)mapControl(@"map.list.toggle") performClick:nil];
    // Off: what follows the clock (the spots' ages, the sun's shading, the aurora, the beacons' 10-second turns), which would draw the
    // map between the counts and tint the ocean the edges are compared with; put back at the end.
    std::vector<std::pair<NSButton *, NSControlStateValue>> boxesWas;
    for (NSString *ident in @[ @"map.show.spots", @"map.greyline", @"map.daynight", @"map.aurora", @"map.beacons", @"map.spotheat" ])
        if (NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, ident)) boxesWas.emplace_back(b, b.state), setBox(b, false);
    auto east = [] {  // the eastern US and the Atlantic, at about 6x
        showBox(-84, 30, -64, 46);
        settle();
    };
    east();
    setHook(counting);
    auto reset = [] { gCounts.clear(); };
    NSPoint inside = [mapView convertPoint:mid() toView:nil];  // the pointer, in the window: the map's middle

    // A drag: the map's features drawn for the view at each display, the marks moved where the steps put them, no hover, no list during
    // it; at its mouseUp the marks drawn once, the features not again.
    {
        NSPoint a0 = at(-75, 40), b0 = at(-70, 35);
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(40, 10)];
        [mapView mouseDragged:drag(30, -25)];
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, inside, 0)];  // what a mouseUp gone elsewhere would look like: ends it
        bool endedByMove = !gesturing();
        settle();
        reset();
        a0 = at(-75, 40), b0 = at(-70, 35);
        NSString *hoverWas = [hoverText() copy];
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(40, 10)];
        pump(0.35);  // the spots' and the list's timers, the run loop's display: none of them draws or fills during the gesture
        [mapView mouseDragged:drag(30, -25)];
        [mapView mouseDragged:drag(-12, 4)];
        pump(0.35);
        NSPoint a1 = at(-75, 40), b1 = at(-70, 35);
        double off = std::max(gap(shownAt(a0), a1), gap(shownAt(b0), b1));
        NSPoint expect = NSMakePoint(a0.x + 58, a0.y + 11);  // the deltas' sum: (40 + 30 - 12, -(10 - 25 + 4))
        int mapDuring = count("layer.map"), marksDuring = count("layer.markers");
        bool drawnForView = mapDuring >= 2 && !surfaceMarked();  // a display after each pump: the steps' views, the last two as one
        CHECK(gesturing() && drawnForView && marksDuring == 0 && count("fillViewList") == 0 && count("hitAt") == 0 &&
                  [hoverText() isEqualToString:hoverWas],
              "a drag: under way (%d), the map's features drawn for the view at each display (%d times, none left marked: %d), the marks "
              "not drawn (%d), the list not filled (%d), no hover worked out (%d) or changed (%d)",
              gesturing(), mapDuring, !surfaceMarked(), marksDuring, count("fillViewList"), count("hitAt"), [hoverText() isEqualToString:hoverWas]);
        CHECK(off < 1e-6 && gap(a1, expect) < 1e-6,
              "a drag: the marks moved where the steps put them (a place %.2f points from where the moved marks show it; moved %.1f, %.1f)",
              off, a1.x - a0.x, a1.y - a0.y);
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        bool ended = !gesturing() && identity();
        settle();
        int marksAtEnd = count("layer.markers"), mapAtEnd = count("layer.map") - mapDuring, hovered = count("hitAt");
        waitUntil([] { return count("fillViewList") > 0; }, 2);
        pump(0.3);
        CHECK(endedByMove && ended && marksAtEnd == 1 && mapAtEnd == 0 && count("fillViewList") == 1 && hovered >= 1,
              "a drag: ended by its mouseUp (%d; by the pointer moving with no button, %d), the marks drawn once at its end (%d), the map's "
              "features not again (%d), the list filled once after it (%d), hover worked out again (%d)",
              ended, endedByMove, marksAtEnd, mapAtEnd, count("fillViewList"), hovered);
        std::string end = sharpAtEnd(marksAtEnd);
        CHECK(end.empty(), "a drag's end: the picture shown unmoved, drawn at the view as it is, the one drawn with nothing kept (%s)",
              end.empty() ? "yes" : end.c_str());
    }

    // The edge a drag uncovers (by day and by Night): the map's features drawn there for the view, as the end's frame shows them (the
    // marks aside: their mover hidden for both pictures).
    for (NSInteger palette : {0, 4}) {
        segment(@"map.palette", palette);
        east();
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(200, 0)];
        settle();
        marksMove().hidden = YES;
        NSData *during = mapShown();
        int drawnThen = count("layer.map");
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        NSData *after = mapShown();
        marksMove().hidden = NO;
        settle();
        // Left of where the view began before the drag.
        NSRect strip = NSMakeRect(NSMinX(mapView.bounds) + 8, NSMidY(mapView.bounds) - 100, 180, 200);
        size_t apart = pixelsApart(during, after, strip);
        CHECK(drawnThen >= 1 && apart == 0,
              "the edge a drag uncovers (%s): the map's features drawn there for the view during it (the map layer drawn %d), as the end's "
              "frame shows them (%zu pixels apart past 2 levels)",
              palette ? "Night" : "day", drawnThen, apart);
    }
    segment(@"map.palette", 0);

    // A pinch about the pointer: scaled about it, the place under it kept; ended by its phase.
    {
        east();
        NSPoint p = at(-77, 39), a0 = at(-75, 40), b0 = at(-70, 35);
        NSPoint pw = [mapView convertPoint:p toView:nil];
        reset();
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseBegan, pw)];
        [(id)mapView magnifyWithEvent:pinch(0.1, NSEventPhaseChanged, pw)];
        [(id)mapView magnifyWithEvent:pinch(0.15, NSEventPhaseChanged, pw)];
        pump(0.3);
        NSPoint a1 = at(-75, 40), b1 = at(-70, 35), p1 = at(-77, 39);
        double off = std::max(gap(shownAt(a0), a1), gap(shownAt(b0), b1)), k = gap(a1, b1) / gap(a0, b0);
        int mapDuring = count("layer.map");
        CHECK(gesturing() && mapDuring >= 1 && !surfaceMarked() && count("layer.markers") == 0 && off < 1e-6 && std::fabs(k - 1.1 * 1.15) < 1e-9 &&
                  gap(p1, p) < 1e-6,
              "a pinch: the map's features drawn for the view (%d, none left marked: %d), the marks not drawn (%d) but scaled %.4f about the "
              "pointer (the place under it %.2f points away), where the steps put them (%.2f)",
              mapDuring, !surfaceMarked(), count("layer.markers"), k, gap(p1, p), off);
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseEnded, pw)];
        bool ended = !gesturing();
        settle();
        CHECK(ended && count("layer.markers") == 1 && count("layer.map") == mapDuring,
              "a pinch: ended by its phase (%d), the marks drawn once (%d), the map's features not again (%d)", ended, count("layer.markers"),
              count("layer.map") - mapDuring);
        std::string end = sharpAtEnd(count("layer.markers"));
        CHECK(end.empty(), "a pinch's end: the picture shown unmoved, drawn at the view as it is, the one drawn with nothing kept (%s)",
              end.empty() ? "yes" : end.c_str());
    }

    // A mouse's wheel: no phases, ended by a quiet time after its last turn.
    {
        east();
        NSPoint p = at(-72, 41), a0 = at(-75, 40);
        NSPoint pw = [mapView convertPoint:p toView:nil];
        reset();
        [(id)mapView scrollWheel:wheel(1, pw)];
        [(id)mapView scrollWheel:wheel(1, pw)];
        pump(0.05);
        bool waiting = gesturing();
        double off = gap(shownAt(a0), at(-75, 40));
        waitUntil([] { return !gesturing(); }, 1);
        bool ended = !gesturing();
        settle();
        CHECK(waiting && ended && count("layer.markers") == 1 && off < 1e-6,
              "a wheel: under way between its turns (%d), ended by the quiet time (%d), the marks drawn once at its end (%d), where the turns "
              "put them (%.2f)",
              waiting, ended, count("layer.markers"), off);
    }

    // A turn whose run loop turn outlasts the quiet time (a zoom's commit on a large log can): the quiet time counts from when the
    // run loop is free again, so the next turn, held up meanwhile, still finds the gesture under way.
    {
        east();
        NSPoint pw = [mapView convertPoint:at(-72, 41) toView:nil];
        reset();
        [(id)mapView scrollWheel:wheel(1, pw)];
        [NSThread sleepForTimeInterval:0.25];  // the turn busy past the quiet time (0.15 s)
        pump(0.05);
        bool first = gesturing();
        [(id)mapView scrollWheel:wheel(1, pw)];
        [NSThread sleepForTimeInterval:0.25];
        pump(0.05);
        bool second = gesturing();
        waitUntil([] { return !gesturing(); }, 1);
        bool ended = !gesturing();
        settle();
        CHECK(first && second && ended && count("layer.markers") == 1,
              "a wheel's turns each busy past the quiet time: under way after the first (%d) and the second (%d), the quiet time counted "
              "from when the run loop was free; ended by it (%d), the marks drawn once (%d)",
              first, second, ended, count("layer.markers"));
    }

    // A trackpad's pan: its phases, the fingers lifted, its momentum, and the momentum's end.
    {
        east();
        NSPoint a0 = at(-75, 40);
        reset();
        [(id)mapView scrollWheel:scroll(0, 0, 128, 0, inside)];  // fingers down (mayBegin): nothing begins
        bool notYet = !gesturing();
        [(id)mapView scrollWheel:scroll(0, 0, 1, 0, inside)];
        [(id)mapView scrollWheel:scroll(-20, 6, 2, 0, inside)];
        [(id)mapView scrollWheel:scroll(-15, 0, 2, 0, inside)];
        [(id)mapView scrollWheel:scroll(0, 0, 4, 0, inside)];  // the fingers lifted: its momentum may follow
        pump(0.03);
        bool awaiting = gesturing();
        [(id)mapView scrollWheel:scroll(-10, 2, 0, 1, inside)];
        [(id)mapView scrollWheel:scroll(-5, 1, 0, 2, inside)];
        pump(0.25);  // longer than the wait for a momentum, shorter than nothing: still under way
        bool coasting = gesturing();
        NSPoint a1 = at(-75, 40);
        double off = gap(shownAt(a0), a1);
        [(id)mapView scrollWheel:scroll(0, 0, 0, 3, inside)];  // the momentum's end
        bool ended = !gesturing();
        settle();
        CHECK(notYet && awaiting && coasting && ended && count("layer.markers") == 1 && off < 1e-6 && a1.x - a0.x < -49,
              "a trackpad's pan: not begun by the fingers down (%d), waiting for its momentum when lifted (%d), under way through it (%d), "
              "ended by its end (%d), the marks drawn once (%d), where the steps put them (%.2f; moved %.1f)",
              notYet, awaiting, coasting, ended, count("layer.markers"), off, a1.x - a0.x);
        reset();
        [(id)mapView scrollWheel:scroll(-20, 0, 1, 0, inside)];
        [(id)mapView scrollWheel:scroll(0, 0, 4, 0, inside)];  // lifted, no momentum
        bool lifted = gesturing();
        waitUntil([] { return !gesturing(); }, 1);
        bool noMomentum = !gesturing();
        settle();
        reset();
        [(id)mapView scrollWheel:scroll(-20, 0, 1, 0, inside)];
        [(id)mapView scrollWheel:scroll(0, 0, 8, 0, inside)];  // cancelled
        bool cancelled = !gesturing();
        settle();
        CHECK(lifted && noMomentum && cancelled && count("layer.markers") == 1,
              "a trackpad's pan lifted with no momentum: ended after the wait for one (%d, %d); cancelled: ended at once (%d), the marks drawn "
              "once (%d)",
              lifted, noMomentum, cancelled, count("layer.markers"));
        reset();
        NSPoint z0 = at(-75, 40), zb = at(-70, 35);
        [(id)mapView scrollWheel:scroll(0, 40, 1, 0, inside, true)];  // Option: the trackpad zooms
        [(id)mapView scrollWheel:scroll(0, 0, 4, 0, inside, true)];
        bool zooming = gesturing();
        NSPoint z1 = at(-75, 40), zb1 = at(-70, 35);
        double zoff = std::max(gap(shownAt(z0), z1), gap(shownAt(zb), zb1));
        waitUntil([] { return !gesturing(); }, 1);
        settle();
        CHECK(zooming && !gesturing() && count("layer.markers") == 1 && zoff < 1e-6 && gap(z1, zb1) > gap(z0, zb) * 1.2,
              "a trackpad's scroll with Option: zoomed as a gesture (%d), the marks where it put them (%.2f), drawn once at its end (%d)",
              zooming, zoff, count("layer.markers"));
    }

    // A held key: its first press drawn at once, its repeats a gesture ended by its keyUp.
    {
        east();
        reset();
        [mapView keyDown:key(NSRightArrowFunctionKey, false)];
        bool first = !gesturing();
        settle();
        int once = count("layer.map");
        NSPoint a0 = at(-75, 40);
        reset();
        for (int i = 0; i < 4; ++i) [mapView keyDown:key(NSRightArrowFunctionKey, true)];
        pump(0.05);
        bool held = gesturing() && count("layer.markers") == 0 && count("layer.map") >= 1 && !surfaceMarked();
        double off = gap(shownAt(a0), at(-75, 40));
        [mapView keyUp:key(NSRightArrowFunctionKey, false, NSEventTypeKeyUp)];
        bool ended = !gesturing();
        settle();
        CHECK(first && once == 1 && held && ended && count("layer.markers") == 1 && off < 1e-6 && std::fabs(at(-75, 40).x - a0.x + 240) < 1e-6,
              "a held arrow key: its first press drawn at once (%d, %d), its repeats under way, the map's features drawn for the view, the "
              "marks not (%d), the marks where they put them (%.2f), ended by its keyUp (%d), the marks drawn once (%d)",
              first, once, held, off, ended, count("layer.markers"));
    }

    // What can't wait: a command, the projection changed, a resize, the Map put away; and what arrives meanwhile, drawn once at the end.
    {
        east();
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(30, 0)];
        [findButton(mapw.contentView, @"World") performClick:nil];  // Show World, a single step
        bool command = !gesturing() && identity();
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        int commandDraws = count("layer.map");
        east();
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(30, 0)];
        pick(proj, @"Mercator");
        bool projection = !gesturing() && identity();
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        int projectionDraws = count("layer.map");
        pick(proj, @"Equirectangular");
        east();
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(30, 0)];
        NSSize size = mapw.contentView.frame.size;
        [mapw setContentSize:NSMakeSize(size.width + 60, size.height + 40)];
        [mapw.contentView layoutSubtreeIfNeeded];
        bool resized = !gesturing() && identity();
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        int resizeDraws = count("layer.map");
        [mapw setContentSize:size];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(command && commandDraws == 1 && projection && projectionDraws == 1 && resized && resizeDraws >= 1,
              "a gesture ended and drawn sharp by what can't wait: a command (Show World: %d, drawn %d), the projection changed (%d, drawn %d), a "
              "resize (%d, drawn %d)",
              command, commandDraws, projection, projectionDraws, resized, resizeDraws);
    }
    {  // the Map hidden mid-gesture (a wheel's, its quiet time's timer pending): put away at once; nothing drawn after, no timer left
        east();
        reset();
        [(id)mapView scrollWheel:wheel(1, inside)];
        bool began = gesturing();
        mapView.hidden = YES;
        bool putAway = !gesturing();
        pump(0.35);  // past the quiet time
        int awayDraws = count("layer.map");
        mapView.hidden = NO;
        bool back = identity(), marksShown = marksMove().alphaValue == 1;
        settle();
        CHECK(began && putAway && back && marksShown && awayDraws == 0 && count("layer.map") >= 1 && !gesturing(),
              "the Map hidden mid-gesture (begun %d): put away at once (%d), its marks back in place (%d) and shown (%d), nothing drawn while "
              "hidden (%d); shown again, drawn (%d)",
              began, putAway, back, marksShown, awayDraws, count("layer.map"));
    }
    {  // its window closed mid-drag: put away (no mouseUp comes); opened again, drawn
        east();
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(30, 0)];
        [mapw performClose:nil];
        bool away = !gesturing() && identity() && marksMove().alphaValue == 1;
        pump(0.3);
        int awayDraws = count("layer.map");
        openPanel(@"map");
        waitUntil([] { return mapw.visible; }, 5);
        settle();
        bool stillAway = !gesturing();  // no timer or step left to end it again
        CHECK(away && stillAway && count("layer.map") >= 1 && !gesturing(),
              "the Map closed mid-drag: put away, its marks back in place and shown (%d), nothing left to end it (%d; drawn %d "
              "while closed: its layers are drawn in the commit whether its window shows or not); opened again, drawn at its view (%d)",
              away, stillAway, awayDraws, count("layer.map"));
    }
    {
        east();
        std::string docWas = H.doc;
        NSButton *spotsBox = mapBox(@"show", @"spots"), *spotLabels = mapBox(@"labels", @"spots");
        NSControlStateValue spotsWas = spotsBox.state, labelsWas = spotLabels.state;
        setBox(spotLabels, false);  // their ages follow the clock: a minute could turn between the two pictures compared
        setBox(spotsBox, true);  // the spots shown, as On the Air has them: their tick marks the map
        settle();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        settle();  // the click made the map first responder (its focus marks it), drawn before the drag, as between a person's events
        reset();
        [mapView mouseDragged:drag(25, 5)];
        reset();  // from here, what the QSO's and the spots' arrival do
        NSString *before = [mapSummary() copy];
        NSSize sizeWas = mapView.frame.size;
        H.doc = docWas + "<CALL:5>K2GST <QSO_DATE:8>20261013 <TIME_ON:4>1700 <BAND:3>40m <MODE:2>CW <GRIDSQUARE:6>FN12ab <EOR>\n";
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        waitUntil([&] { return ![mapSummary() isEqualToString:before]; }, 5);
        [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFSpotsChanged" object:nil];  // the spots' tick
        pump(0.3);
        bool under = gesturing(), arrived = ![mapSummary() isEqualToString:before], resized = !NSEqualSizes(sizeWas, mapView.frame.size);
        int singleSteps = count("viewChanged");  // a view change outside a step (none is one: the steps' are before the reset)
        int during = count("layer.map");
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        // The end's frame, counted before the run loop turns: what is queued after the end (the list's refill a sixth of a second
        // later, the layout it can change) is drawn in a later frame of its own, which a run loop turn here could fold into this count.
        [mapView displayIfNeeded];
        [NSClassFromString(@"CATransaction") flush];
        int draws = count("layer.map") - during;
        settle();
        pump(0.2);
        std::string end = sharpAtEnd(draws);
        CHECK(under && arrived && during <= 1 && draws == 1 && end.empty() && singleSteps == 0,
              "a QSO added and the spots' tick mid-gesture: the gesture still under way (%d; the map resized %d, the view changed %d times) as "
              "the QSO arrived (%d), the map drawn meanwhile only for its step (%d), drawn once at the end (%d), with both (%s)",
              under, resized, singleSteps, arrived, during, draws, end.empty() ? "yes" : end.c_str());
        H.doc = docWas;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        // The Map back on the log as it was before the next check: the editor's validation, scheduled a moment later, reloads the
        // Map (a frame of its own), which would otherwise land in the next check's counts.
        waitUntil([&] { return [mapSummary() isEqualToString:before]; }, 5);
        setBox(spotLabels, labelsWas == NSControlStateValueOn);
        setBox(spotsBox, spotsWas == NSControlStateValueOn);
        pump(0.3);
    }
    {  // A second gesture before the first's sharp frame (in the same turn of the run loop): its first step drawn with that frame, as a
       // single step; the gesture begins with its next step, moving that picture.
        east();
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(30, 0)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(20, 0)];
        bool single = !gesturing() && count("layer.map") == 0;
        settle();
        int first = count("layer.map");
        NSPoint a0 = at(-75, 40);
        [mapView mouseDragged:drag(15, 0)];
        bool second = gesturing();
        double off = gap(shownAt(a0), at(-75, 40));
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        int more = count("layer.map") - first;
        std::string end = sharpAtEnd(more);
        CHECK(single && first >= 1 && second && off < 1e-6 && end.empty(),
              "a second gesture before the first's sharp frame: its first step drawn with that frame (%d, drawn %d), the gesture begun with "
              "its next step (%d), moving that picture (%.2f), drawn at its end (%d), sharp (%s)",
              single, first, second, off, more, end.empty() ? "yes" : end.c_str());
    }

    // The globe: a drag turns it on the GPU (Panels/Map/MapTurn.mm) once its pictures are made (a moment after the Map is still, a slice
    // at a time), each step's frame the turned globe for the view's numbers, the place under the pointer kept under it, the marks hidden;
    // before they are made (its look just changed) a drag's steps draw the map's features for the view instead; a pinch zooms it on the
    // GPU.
    {
        pick(proj, [proj itemAtIndex:3].title);
        settle();
        auto behind = [] { return ((BOOL (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"gesturePartsBehind")); };
        bool made = waitUntil([&] { return !behind(); }, 30);
        auto turned = [] {  // the turn's state (a build without the turn: none)
            if (![mapView respondsToSelector:NSSelectorFromString(@"turnForTests")]) return std::string("none");
            return std::string(((NSString *)[mapView valueForKey:@"turnForTests"]).UTF8String ?: "");
        };
        auto turnRadius = [&] {
            std::string t = turned();
            size_t at = t.find("radius ");
            return at == std::string::npos ? NAN : std::atof(t.c_str() + at + 7);
        };
        // The pointer on a place up and left of the disc's middle (North America at 1x), then moved by a drag's steps.
        NSPoint p = NSMakePoint(NSMidX(mapView.bounds) - 110, NSMidY(mapView.bounds) + 70);
        double lon = 0, lat = 0;
        ((BOOL (*)(id, SEL, NSPoint, double *, double *))objc_msgSend)(mapView, NSSelectorFromString(@"lonLatAt:lon:lat:"), p, &lon, &lat);
        reset();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, [mapView convertPoint:p toView:nil], 1)];
        double off = 0, moved = 0;
        bool everyStep = true;
        NSPoint p0 = p;
        for (auto [dx, dy] : std::vector<std::pair<int, int>>{{25, 10}, {15, -5}, {-30, 20}, {40, 0}}) {
            p = NSMakePoint(p.x + dx, p.y - dy);  // the mouse's deltas: down is +y
            [(id)mapView mouseDragged:dragAt(dx, dy, [mapView convertPoint:p toView:nil])];
            off = std::max(off, gap(at(lon, lat), p));
            // This step's frame: the globe turned where the view's numbers turn it after the step (the place at the disc's middle).
            char want[96];
            double clat = 0, clon = 0;
            ((BOOL (*)(id, SEL, NSPoint, double *, double *))objc_msgSend)(mapView, NSSelectorFromString(@"lonLatAt:lon:lat:"), mid(), &clon, &clat);
            std::snprintf(want, sizeof want, "turned to %.6f %.6f", clat, clon);
            everyStep = everyStep && turned().find("shown 1") == 0 && turned().find(want) != std::string::npos &&
                        turned().find("region 1;") != std::string::npos;
        }
        moved = gap(p, p0);
        int frames = count("turnStep");
        bool marksHidden = marksMove().alphaValue == 0;
        CHECK(made && gesturing() && count("layer.map") == 0 && everyStep && frames >= 4 && marksHidden && off < 0.5 && moved > 50,
              "the globe dragged: its pictures made ahead (%d), turned on the GPU, each step's frame the globe turned where the view's numbers "
              "turn it, from the region's picture (%d frames, %s), nothing drawn (%d), the marks hidden (%d); the place under the pointer kept "
              "under it (%.3f points off at most, the pointer moved %.0f points)",
              made, frames, everyStep ? "each" : turned().c_str(), count("layer.map"), marksHidden, off, moved);
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, [mapView convertPoint:p toView:nil], 1)];
        settle();
        int draws = count("layer.map");
        std::string end = sharpAtEnd(draws);
        CHECK(draws == 1 && turned().find("shown 0") == 0 && marksMove().alphaValue == 1 && end.empty(),
              "the globe dragged, ended: drawn once (%d), the turn hidden (%s), the marks shown, the picture at the view as it is, the one "
              "drawn with nothing kept (%s)",
              draws, turned().substr(0, 7).c_str(), end.empty() ? "yes" : end.c_str());
        // Its look changed (Night) and dragged at once: its pictures behind, the steps draw the map's features for the view (the turn
        // hidden), never the picture made before the change moved. Behind for both steps: each slice of the new pictures slowed (the
        // turn's slice hook), so that how fast this map's pictures are made doesn't decide whether the second step finds them made.
        auto sliceHook = [](void (^hook)(void)) {
            ((void (*)(id, SEL, void (^)(void)))objc_msgSend)(mapView, NSSelectorFromString(@"setTurnSliceHookForTests:"), hook);
        };
        sliceHook(^{ usleep(100000); });
        segment(@"map.palette", 4);
        reset();
        bool behindNow = behind();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [(id)mapView mouseDragged:dragAt(20, 10, inside)];
        settle();
        [(id)mapView mouseDragged:dragAt(-30, 5, inside)];
        settle();
        int drawnSteps = count("layer.map");
        bool notTurned = turned().find("shown 0") == 0 && count("turnStep") == 0 && !surfaceMarked();
        sliceHook(nil);
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        std::string endNight = sharpAtEnd(count("layer.map"));
        CHECK(behindNow && drawnSteps >= 2 && notTurned && endNight.empty(),
              "the globe dragged while its pictures are behind (%d): each step's map drawn for the view (%d), the turn not shown (%d); its "
              "end sharp (%s)",
              behindNow, drawnSteps, notTurned, endNight.empty() ? "yes" : endNight.c_str());
        segment(@"map.palette", 0);
        settle();
        waitUntil([&] { return !behind(); }, 30);
        reset();
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseBegan, inside)];
        double r0 = turnRadius();
        [(id)mapView magnifyWithEvent:pinch(0.2, NSEventPhaseChanged, inside)];
        double r1 = turnRadius();
        std::string t = turned();
        NSPoint centre = mid();
        char at[64];
        std::snprintf(at, sizeof at, "centre %.4f %.4f", centre.x, centre.y);
        CHECK(std::fabs(r1 / r0 - 1.2) < 1e-9 && t.find(at) != std::string::npos && count("layer.map") == 0,
              "the globe pinched: zoomed on the GPU, the disc's radius %.4f times, its centre the view's middle (%s), nothing drawn", r1 / r0,
              t.find(at) != std::string::npos ? "yes" : t.c_str());
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseEnded, inside)];
        settle();
        draws = count("layer.map");
        end = sharpAtEnd(draws);
        CHECK(draws == 1 && end.empty(), "the globe pinched, ended: drawn once (%d), the picture shown unmoved, at the view as it is, the one "
              "drawn with nothing kept (%s)", draws, end.empty() ? "yes" : end.c_str());

        // By Night the turn draws the Night palette's colours and the picture's frame's filter, over the turn as over the layers,
        // recolours them: Night applied once, so the turned frame is the end's sharp one but for the turn's resampling, as by day (applied
        // twice, the disc would show a darker red: a flash at the turn's start and end). Read from the window server's pictures over the
        // disc's middle (half its radius each way), the marks, hover and the chrome hidden for both: the largest of red, green and blue's
        // differences, its mean and the share of pixels past 32 levels, by day and by Night.
        {
            struct Apart {
                bool made = false, underFilter = false, turned = false;
                double mean = NAN, share = NAN;
            };
            auto turnedAgainstSharp = [&](NSInteger palette, int sign) {
                Apart a;
                segment(@"map.palette", palette);
                settle();
                a.made = waitUntil([&] { return !behind(); }, 30);
                NSView *turnView = viewWithIdentifier(mapView, @"map.turn");
                a.underFilter = turnView && [turnView isDescendantOf:pictureFrame()] && pictureFrame().contentFilters.count > 0;
                std::vector<NSView *> hidden;
                for (NSString *ident : @[ @"map.marksmove", @"map.layer.hover", @"map.layer.chrome", @"map.hoverrings" ])
                    if (NSView *v = viewWithIdentifier(mapView, ident); v && !v.hidden) v.hidden = YES, hidden.push_back(v);
                settle();
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
                [(id)mapView mouseDragged:dragAt(12 * sign, 4 * sign, inside)];
                [(id)mapView mouseDragged:dragAt(10 * sign, 3 * sign, inside)];
                a.turned = turned().find("shown 1") == 0;
                NSData *during = mapShown();
                double radius = turnRadius();
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
                settle();
                for (NSView *v : hidden) v.hidden = YES;  // the end shows them again
                settle();
                NSData *sharp = mapShown();
                for (NSView *v : hidden) v.hidden = NO;
                [mapView mouseExited:[NSEvent enterExitEventWithType:NSEventTypeMouseExited location:NSZeroPoint modifierFlags:0 timestamp:0
                                                        windowNumber:mapw.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:nullptr]];
                CGFloat s = mapw.backingScaleFactor;
                size_t w = (size_t)std::lround(NSWidth(mapView.bounds) * s), h = w ? during.length / 4 / w : 0;
                double sum = 0, n = 0, past32 = 0;
                if (during.length && during.length == sharp.length && std::isfinite(radius)) {
                    const uint8_t *x = (const uint8_t *)during.bytes, *y = (const uint8_t *)sharp.bytes;
                    double cx = NSMidX(mapView.bounds) * s, cy = (NSHeight(mapView.bounds) - NSMidY(mapView.bounds)) * s, r = radius * s / 2;
                    for (size_t row = (size_t)std::max(0.0, cy - r); row < std::min((double)h, cy + r); ++row)
                        for (size_t col = (size_t)std::max(0.0, cx - r); col < std::min((double)w, cx + r); ++col) {
                            size_t i = (row * w + col) * 4;
                            int m = 0;
                            for (int k = 0; k < 3; ++k) m = std::max(m, std::abs((int)x[i + k] - (int)y[i + k]));
                            sum += m, n += 1, past32 += m > 32;
                        }
                }
                if (n) a.mean = sum / n, a.share = 100 * past32 / n;
                return a;
            };
            Apart day = turnedAgainstSharp(0, 1), night = turnedAgainstSharp(4, -1);
            CHECK(day.made && night.made && night.underFilter && day.turned && night.turned && night.mean < day.mean + 3 &&
                      night.share < day.share + 2,
                  "the globe turned by Night: its pictures made (%d), the turn in the picture's frame, under its Night filter (%d), shown "
                  "(%d); its frame against the end's sharp one over the disc's middle as by day (Night applied once): a mean of %.2f levels "
                  "(by day %.2f), %.2f%% of the pixels past 32 (by day %.2f%%)",
                  night.made, night.underFilter, night.turned, night.mean, day.mean, night.share, day.share);
            segment(@"map.palette", 0);
            settle();
            waitUntil([&] { return !behind(); }, 30);
        }

        // Held arrow keys at 1x: each repeat turns the globe some 8 to 14 degrees, past what one region's picture covers within a
        // few; between the repeats (the region begun at each step finished, as the run loop's time between two repeats would) the
        // region is made again where the turn is heading, and most repeats are turned, not drawn (one the region made ahead doesn't
        // cover yet is drawn: how far ahead it is made depends on the time the last one took). Repeats with no time between them run
        // past it and are drawn, sharp, as the threshold asks.
        auto finishAhead = [] { ((BOOL (*)(id, SEL))objc_msgSend)(mapView, NSSelectorFromString(@"finishTurnAheadForTests")); };
        auto aheadMade = [&] {
            std::string s = turned();
            size_t at = s.find("ahead: made ");
            return at == std::string::npos ? -1L : std::atol(s.c_str() + at + 12);
        };
        [findButton(mapw.contentView, @"World") performClick:nil];
        settle();
        bool madeAtRest = waitUntil([&] { return !behind(); }, 30);
        [mapView keyDown:key(NSRightArrowFunctionKey, false)];  // its first press, drawn at once
        settle();
        madeAtRest = madeAtRest && waitUntil([&] { return !behind(); }, 30);
        reset();
        long made0 = aheadMade();
        int repeats = 12, turnedRepeats = 0, drawnRepeats = 0;
        for (int i = 0; i < repeats; ++i) {
            int turns = count("turnStep"), maps = count("layer.map");
            [mapView keyDown:key(NSRightArrowFunctionKey, true)];
            settle();
            turnedRepeats += count("turnStep") > turns, drawnRepeats += count("layer.map") > maps;
            finishAhead();  // between the repeats: the region made ahead, if one is under way
        }
        long madeDuring = aheadMade() - made0;
        // Eight more with nothing between them (some 60 to 110 degrees): the turn runs past its pictures, and a step is drawn.
        int mapsBefore = count("layer.map");
        for (int i = 0; i < 8; ++i) [mapView keyDown:key(NSRightArrowFunctionKey, true)];
        settle();
        int drawnPast = count("layer.map") - mapsBefore;
        [mapView keyUp:key(NSRightArrowFunctionKey, false, NSEventTypeKeyUp)];
        settle();
        CHECK(madeAtRest && turnedRepeats > drawnRepeats && madeDuring >= 2 && drawnPast >= 1,
              "held arrow keys on the globe: the region made again between the repeats (%ld times), %d of %d repeats turned on the GPU, "
              "%d drawn; eight with no time between them run past it, %d drawn sharp",
              madeDuring, turnedRepeats, repeats, drawnRepeats, drawnPast);

        // The world's picture made in slices (Mercator, then the globe: its first after the globe is chosen), each a turn of the run
        // loop, what the run loop has to do handled between two of them (a block on the main queue queued in the first slice).
        pick(proj, @"Mercator");
        settle();
        pump(0.5);  // a moment after the flat map is drawn: the globe's pictures let go
        __block int slices = 0, slicesWhenRun = -1;
        __block bool queued = false;
        ((void (*)(id, SEL, void (^)(void)))objc_msgSend)(mapView, NSSelectorFromString(@"setTurnSliceHookForTests:"), ^{
            ++slices;
            if (queued || turned().find("drawing world") == std::string::npos) return;  // the world's under way, after its first slice
            queued = true;
            int queuedAt = slices;
            dispatch_async(dispatch_get_main_queue(), ^{ slicesWhenRun = slices - queuedAt; });
        });
        pick(proj, [proj itemAtIndex:3].title);
        settle();
        int slicesAtStart = slices;
        bool worldMade = waitUntil([&] { return !behind(); }, 60) && turned().find("picture none") == std::string::npos;
        ((void (*)(id, SEL, void (^)(void)))objc_msgSend)(mapView, NSSelectorFromString(@"setTurnSliceHookForTests:"), nil);
        CHECK(worldMade && slices - slicesAtStart >= 4 && queued && slicesWhenRun == 0,
              "the globe chosen: its pictures made in slices (%d), a block queued during the world's handled before its next slice (%d slices "
              "between)", slices - slicesAtStart, slicesWhenRun);

        // The terrain over the open sea: the globe over the North Pacific, the turn's pictures made with the terrain off and on. A
        // tile with no land in it (its land path cut to nothing) keeps its ocean as it was, clear for the shader; the land beside it
        // (Hawaii's) is drawn, opaque. (Quartz clips nothing to an empty path: unguarded, the terrain would lay the flat sea's white over
        // such tiles, grey blocks over the ocean while the globe turns.)
        NSButton *terrainBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.terrain");
        NSControlStateValue terrainWas = terrainBox.state;
        auto texelsAt = [](double lon, double lat) {
            NSString *s = ((NSString * (*)(id, SEL, double, double)) objc_msgSend)(mapView, NSSelectorFromString(@"turnTexelsForTests:lat:"),
                                                                                  lon, lat);
            return std::string(s.UTF8String ?: "");
        };
        auto picturesWith = [&](bool terrain) {
            setBox(terrainBox, terrain);
            showBox(-165, 25, -135, 45);
            settle();
            [mapView valueForKey:@"makeTurnForTests"];
            return std::make_pair(texelsAt(-147.3, 33.7), texelsAt(-155.5, 19.6));  // the open sea; Hawaii's Big Island
        };
        auto [seaOff, landOff] = picturesWith(false);
        auto [seaOn, landOn] = picturesWith(true);
        CHECK(terrainBox && seaOn == seaOff && seaOn.rfind("region ", 0) == 0 && seaOn.find("region none") == std::string::npos &&
                  landOn.rfind("region 255 ", 0) == 0,
              "the globe's turn's pictures over the open sea: the terrain leaves the ocean as it was (off: %s; on: %s), the land beside it "
              "drawn (%s)",
              seaOff.c_str(), seaOn.c_str(), landOn.c_str());

        // Closed, the Map keeps none of its drawing (the globe's turn's pictures, the terrain's kept images, each picture layer's
        // store); opened again, drawn at once, its turn's pictures made again a moment after.
        auto said = [](NSString *hook) { return std::string(((NSString *)[mapView valueForKey:hook]).UTF8String ?: ""); };
        auto megabytes = [](const std::string &stores) {  // the sum of "NAME MB" parts
            double sum = 0;
            for (NSString *part in [@(stores.c_str()) componentsSeparatedByString:@", "])
                sum += [[part componentsSeparatedByString:@" "].lastObject doubleValue];
            return sum;
        };
        std::string turnOpen = said(@"turnStoresForTests"), reliefOpen = said(@"reliefDrawsForTests"), layersOpen = said(@"pictureStoresForTests");
        [mapw performClose:nil];
        pump(0.3);
        std::string turnClosed = said(@"turnStoresForTests"), reliefClosed = said(@"reliefDrawsForTests"),
                    layersClosed = said(@"pictureStoresForTests");
        reset();
        openPanel(@"map");
        waitUntil([] { return mapw.visible; }, 5);
        settle();
        int drawnAgain = count("layer.map");
        bool madeAgain = waitUntil([&] { return !behind() && megabytes(said(@"turnStoresForTests")) > 0; }, 60);
        CHECK(megabytes(turnOpen) > 0 && megabytes(layersOpen) > 0 && megabytes(turnClosed) == 0 && megabytes(layersClosed) == 0 &&
                  reliefClosed.find("held no") != std::string::npos && drawnAgain >= 1 && madeAgain,
              "the Map closed keeps none of its drawing: the turn's pictures (%s; open: %s), the terrain's kept images (%s; open: %s), the "
              "layers' stores (%.1f MB; open: %.1f MB); opened again, drawn (%d) and its turn's pictures made again (%d)",
              turnClosed.c_str(), turnOpen.c_str(), reliefClosed.substr(reliefClosed.find("held")).c_str(),
              reliefOpen.substr(reliefOpen.find("held")).c_str(), megabytes(layersClosed), megabytes(layersOpen), drawnAgain, madeAgain);
        setBox(terrainBox, terrainWas == NSControlStateValueOn);
        settle();
    }

    // A large zoom on a flat map: the map's features drawn for the view at each step (never scaled); the marks scaled with the picture,
    // hidden past twice their scale, drawn for the view when the zoom pauses, and at its end; zooming out shows the map's features
    // where the view reaches once zoomed out, drawn for it. (A flat map chosen here: the globe's checks above leave the globe shown.)
    {
        pick(proj, @"Equirectangular");
        east();
        NSPoint pw = [mapView convertPoint:mid() toView:nil];
        NSView *marks = marksMove();
        auto placed = [](NSView *mover) {
            CGAffineTransform t{};
            [[mover valueForKey:@"placement"] getValue:&t size:sizeof t];
            return t.a;
        };
        reset();
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseBegan, pw)];
        [(id)mapView magnifyWithEvent:pinch(0.3, NSEventPhaseChanged, pw)];
        [(id)mapView magnifyWithEvent:pinch(0.3, NSEventPhaseChanged, pw)];
        [mapView displayIfNeeded];
        bool scaled = marks.alphaValue == 1 && std::fabs(placed(marks) - 1.69) < 1e-9 && count("layer.map") >= 1 && !surfaceMarked();
        [(id)mapView magnifyWithEvent:pinch(0.3, NSEventPhaseChanged, pw)];  // 2.197 times: past the factor
        [mapView displayIfNeeded];
        bool marksHidden = marks.alphaValue == 0 && std::fabs(placed(marks) - 2.197) < 1e-9 && count("layer.markers") == 0;
        pump(0.45);  // a pause past the zoom's (0.25 s), the fingers still down
        bool paused = gesturing() && marks.alphaValue == 1 && placed(marks) == 1 && count("layer.markers") == 1;
        NSPoint a0 = at(-75, 40);
        [(id)mapView magnifyWithEvent:pinch(0.3, NSEventPhaseChanged, pw)];
        double after = placed(marks);
        double off = gap(shownAt(a0), at(-75, 40));
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseEnded, pw)];
        settle();
        int markersDrawn = count("layer.markers");  // (the end's picture's check below draws them again)
        std::string end = sharpAtEnd(markersDrawn);
        CHECK(scaled && marksHidden && paused && std::fabs(after - 1.3) < 1e-9 && off < 1e-6 && markersDrawn == 2 && marks.alphaValue == 1 &&
                  end.empty(),
              "a large pinch on a flat map: the map's features drawn for the view at each step, the marks scaled (%d), hidden past twice "
              "(%d), drawn for the view at a pause (%d), then scaled again (%.4f, where the step puts them: %.2f points off); drawn at its "
              "end (%d in all), shown, sharp (%s)",
              scaled, marksHidden, paused, after, off, markersDrawn, end.empty() ? "yes" : end.c_str());

        east();
        reset();
        // About the view's east edge: 0.512 times, the view reaching far west of where it was.
        NSPoint east = [mapView convertPoint:NSMakePoint(NSMaxX(mapView.bounds) - 5, NSMidY(mapView.bounds)) toView:nil];
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseBegan, east)];
        for (int i = 0; i < 3; ++i) [(id)mapView magnifyWithEvent:pinch(-0.2, NSEventPhaseChanged, east)];
        settle();
        marks.hidden = YES;
        NSData *during = mapShown();
        [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseEnded, east)];
        settle();
        NSData *after2 = mapShown();
        marks.hidden = NO;
        settle();
        NSRect west = NSMakeRect(NSMinX(mapView.bounds) + 8, NSMidY(mapView.bounds) - 100, 300, 200);
        size_t apart = pixelsApart(during, after2, west);
        CHECK(apart == 0, "zooming out on a flat map: the map's features drawn where the view now reaches, as its end's frame shows them "
                          "(%zu pixels apart past 2 levels)",
              apart);
    }

    // Each projection and the Night palette: a drag (and on the flat maps a pinch) moves the marks where its steps put them, the map's
    // features drawn for the view; its end shows a fresh Map's picture at that view.
    {
        std::string results, placed;
        bool all = true, allPlaced = true;
        for (NSInteger night : {0, 4})
            for (NSInteger p = 0; p < 4; ++p) {
                segment(@"map.palette", night);
                pick(proj, [proj itemAtIndex:p].title);
                if (p < 3) east();
                settle();
                std::string name = std::string(night ? "Night " : "") + [proj itemAtIndex:p].title.UTF8String;
                NSPoint a0 = at(-75, 40), b0 = at(-70, 35);
                reset();
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
                [mapView mouseDragged:drag(30, 12)];
                [mapView mouseDragged:drag(-8, 20)];
                // (the globe's turn moves its picture only roughly, as allowed: its geometry is checked above)
                double off = p == 3 ? 0 : std::max(gap(shownAt(a0), at(-75, 40)), gap(shownAt(b0), at(-70, 35)));
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
                settle();
                if (p < 3) {  // a pinch too, on the flat maps
                    NSPoint pw = [mapView convertPoint:at(-77, 39) toView:nil];
                    a0 = at(-75, 40), b0 = at(-70, 35);
                    [(id)mapView magnifyWithEvent:pinch(0.25, NSEventPhaseBegan, pw)];
                    off = std::max({off, gap(shownAt(a0), at(-75, 40)), gap(shownAt(b0), at(-70, 35))});
                    [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseEnded, pw)];
                    settle();
                }
                bool ok = off < 1e-6 && !surfaceMarked();
                allPlaced &= ok;
                if (!ok)
                    placed += (placed.empty() ? "" : ", ") + name + " (" + std::to_string(off) + ", marked " + std::to_string(surfaceMarked()) + ")";
                bool same = sharpAtEnd(count("layer.map")).empty();
                all &= same;
                if (!same) results += (results.empty() ? "" : ", ") + name;
            }
        CHECK(allPlaced, "a drag and a pinch on each projection, by day and by Night: the marks where the steps put them, the map's "
                         "features drawn for the view (not: %s)",
              placed.empty() ? "none" : placed.c_str());
        CHECK(all, "a drag's end on each projection, by day and by Night: the picture shown unmoved, drawn at the view as it is, the one "
                   "drawn with nothing kept (not: %s)",
              results.empty() ? "none" : results.c_str());
    }

    // VoiceOver: what it reads of the map, the same during and after a gesture.
    {
        segment(@"map.palette", 0);
        pick(proj, @"Equirectangular");
        east();
        auto said = [] {
            NSMutableArray *parts = [NSMutableArray arrayWithObject:mapView.accessibilityRole ?: @""];
            [parts addObject:[NSString stringWithFormat:@"%@", mapView.accessibilityValue ?: @""]];
            for (id child in NSAccessibilityUnignoredChildren(mapView.accessibilityChildren ?: @[]))
                [parts addObject:[child respondsToSelector:@selector(accessibilityRole)] ? [child accessibilityRole] ?: @"" : @"?"];
            return [parts componentsJoinedByString:@" | "];
        };
        NSString *before = said();
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, inside, 1)];
        [mapView mouseDragged:drag(30, 0)];
        NSString *during = said();
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, inside, 1)];
        settle();
        NSString *after = said();
        CHECK([before isEqualToString:during] && [before isEqualToString:after],
              "VoiceOver reads the map the same during a gesture and after it (%s)", before.UTF8String);
    }

    // The globe zooms out to 0.05 (the zoom shown so, in its label's room), and no further; the flat maps to 1. A Home view set at 0.05
    // on the globe comes back at 0.05 there and at 1 on a flat map; a projection chosen from the globe at 0.05 shows the world at 1.
    {
        NSTextField *label = nil;
        NSMutableArray *labels = [NSMutableArray array];
        collect(mapw.contentView, NSTextField.class, labels);
        for (NSTextField *f in labels)
            if ([f.stringValue hasSuffix:@"×"]) label = f;
        auto zoomOut = [&](int pinches) {
            [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseBegan, inside)];
            for (int i = 0; i < pinches; ++i) [(id)mapView magnifyWithEvent:pinch(-0.5, NSEventPhaseChanged, inside)];
            [(id)mapView magnifyWithEvent:pinch(0, NSEventPhaseEnded, inside)];
            settle();
            return ((NSNumber *)[mapView valueForKey:@"zoom"]).doubleValue;
        };
        pick(proj, [proj itemAtIndex:3].title);
        settle();
        double globe = zoomOut(6), globeAgain = zoomOut(2);
        std::string shownGlobe = zoomShown();
        bool fits = label && label.intrinsicContentSize.width <= NSWidth(label.frame) + 0.5;
        NSButton *homeButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.home");
        NSMenu *homeMenu = homeButton.menu;
        [homeMenu.delegate menuNeedsUpdate:homeMenu];
        [homeMenu performActionForItemAtIndex:0];  // Set Home View to This
        [findButton(mapw.contentView, @"World") performClick:nil];
        settle();
        std::string world = zoomShown();
        [homeButton performClick:nil];
        settle();
        std::string homeGlobe = zoomShown();
        pick(proj, @"Equirectangular");
        settle();
        std::string fromGlobe = zoomShown();
        [homeButton performClick:nil];
        settle();
        std::string homeFlat = zoomShown();
        double flat = zoomOut(4);
        [homeMenu.delegate menuNeedsUpdate:homeMenu];
        [homeMenu performActionForItemAtIndex:1];  // Forget Home View
        CHECK(globe == 0.05 && globeAgain == 0.05 && shownGlobe == "0.05×" && fits && world == "1.0×" && homeGlobe == "0.05×" &&
                  fromGlobe == "1.0×" && homeFlat == "1.0×" && flat == 1,
              "the globe zooms out to 0.05 (%g, again %g; shown %s, in its label's room %d) and no further; the World button 1 (%s); a Home "
              "view set at 0.05 back at %s on the globe; Equirectangular chosen from there at %s, the Home view there at %s; the flat map "
              "out to %g",
              globe, globeAgain, shownGlobe.c_str(), fits, world.c_str(), homeGlobe.c_str(), fromGlobe.c_str(), homeFlat.c_str(), flat);
    }

    setHook(nullptr);
    for (const auto &[b, state] : boxesWas)
        if (b.state != state) setBox(b, state == NSControlStateValueOn);
    segment(@"map.palette", paletteWas);
    if (projWas) pick(proj, projWas);
    [findButton(mapw.contentView, @"World") performClick:nil];
    settle();
}

}  // namespace interactivemap
