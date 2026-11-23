// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's picture and its gestures: the canvas the map is drawn in, inside a view whose layer's transform moves and scales the
// picture already drawn while a gesture is under way (a drag, a trackpad's pan and its momentum, a pinch, a wheel's turns, a held
// key's repeats), inside a frame that clips it to the map view; the
// layers that show the map's background and its world where the moved picture doesn't reach and keep the globe's disc where it is,
// and a gesture's state from its first step to its end, when the map is drawn once, sharp, at the view the gesture left.
//
// Hosting:  ADIFMapView's own subviews (MapView.h, the category Gesture); the pointer passes through them to the view.
// See:      docs/WINDOWING_ARCHITECTURE.md, G5; Panels/Map/MapSignposts.h for the gesture's intervals.

#import "Panels/Map/MapView.h"

#import <QuartzCore/QuartzCore.h>

#include <cmath>
#include <limits>

using namespace mapview;
using Kind = mapview::Gesture::Kind;

namespace {

// A wheel's turns, and any scroll without phases, have no end of their own: the gesture ends this long after the last.
constexpr double kQuietTime = 0.15;
// A trackpad's fingers lifted (its phase ended): its momentum, when it has one, begins within this. Apple doesn't say how soon;
// Chromium waits 100 ms for it (MouseWheelPhaseHandler, content/browser/renderer_host/input/mouse_wheel_phase_handler.h, read
// 2026-11-22).
constexpr double kMomentumWait = 0.1;

// The layer properties the gesture changes, none of them animated: the picture follows each step, it doesn't glide.
void stillLayer(CALayer *l) {
    l.actions = @{
        @"path" : NSNull.null, @"fillColor" : NSNull.null, @"backgroundColor" : NSNull.null, @"hidden" : NSNull.null, @"bounds" : NSNull.null,
        @"position" : NSNull.null, @"frame" : NSNull.null, @"transform" : NSNull.null, @"contents" : NSNull.null, @"mask" : NSNull.null
    };
}

CAShapeLayer *shapeLayer(NSString *name) {
    CAShapeLayer *l = [CAShapeLayer layer];
    l.name = name;
    stillLayer(l);
    return l;
}

// A disc in the view, as a path (released by the caller).
CGPathRef discPath(NSPoint centre, double radius) {
    return CGPathCreateWithEllipseInRect(CGRectMake(centre.x - radius, centre.y - radius, 2 * radius, 2 * radius), nullptr);
}

}  // namespace

// The view the map is drawn in: all of ADIFMapView, under its other subviews. It clips to its bounds, so AppKit keeps its picture
// whole while its frame moves it (measured on macOS 27: unclipped, as views are from macOS 14, a move redrew the strips newly in view).
@interface ADIFMapCanvas : NSView
@property(nonatomic, weak) ADIFMapView *map;
@end

@implementation ADIFMapCanvas
- (NSView *)hitTest:(NSPoint)point {
    return nil;  // the pointer's events are the map view's
}
- (void)drawRect:(NSRect)dirty {
    [self.map drawPicture:dirty];
}
// AppKit's marks as well as the map's: held while a gesture is under way, so the picture it moves stays the one drawn.
- (void)setNeedsDisplay:(BOOL)flag {
    if (flag && self.map.gesturing) return [self.map markPicture];
    [super setNeedsDisplay:flag];
}
- (void)setNeedsDisplayInRect:(NSRect)rect {
    if (self.map.gesturing) return [self.map markPicture];
    [super setNeedsDisplayInRect:rect];
}
@end

// What moves the canvas's picture: a view that draws nothing, whose layer's transform is its placement (the identity but while a
// gesture is under way). Core Animation then scales and moves the picture already rasterized: a step's commit under a millisecond
// whatever the picture (measured: a picture of 20,000 shapes, 0.5 ms a scaled step, against 34 ms for the same scale through a
// view's bounds, which make the commit rasterize the recorded drawing again). AppKit's rule for a layer-backed view's layer: change
// it only in updateLayer, the view's wantsUpdateLayer YES (NSView's wantsLayer, read 2026-11-22).
@interface ADIFMapPictureMove : NSView
@property(nonatomic) CGAffineTransform placement;
@end

@implementation ADIFMapPictureMove
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) _placement = CGAffineTransformIdentity;
    return self;
}
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
- (BOOL)wantsUpdateLayer {
    return YES;
}
- (void)updateLayer {
    self.layer.affineTransform = self.placement;  // AppKit's layers have no implicit actions (measured): it doesn't glide
}
@end

// The picture's frame: the map view's bounds, clipping the picture moved and scaled inside it.
@interface ADIFMapPictureFrame : NSView
@end

@implementation ADIFMapPictureFrame
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
@end

// Layers of its own (a layer-hosting view: its layer set before wantsLayer, Core Animation drawing it), the pointer passing through.
@interface ADIFMapGestureLayers : NSView
@end

@implementation ADIFMapGestureLayers
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
@end

@implementation ADIFMapView (Gesture)

#pragma mark - The picture

- (void)makePicture {
    _pointer = NSMakePoint(NAN, NAN);
    ADIFMapPictureFrame *frame = [[ADIFMapPictureFrame alloc] initWithFrame:self.bounds];
    frame.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    frame.identifier = @"map.pictureFrame";
    ADIFMapPictureMove *move = [[ADIFMapPictureMove alloc] initWithFrame:frame.bounds];
    move.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    move.identifier = @"map.pictureMove";
    ADIFMapCanvas *canvas = [[ADIFMapCanvas alloc] initWithFrame:move.bounds];
    canvas.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    canvas.identifier = @"map.canvas";
    canvas.map = self;
    if (@available(macOS 14.0, *)) frame.clipsToBounds = canvas.clipsToBounds = YES;  // before 14, views clip to their bounds
    [move addSubview:canvas];
    [frame addSubview:move];
    [self addSubview:frame];
    _pictureFrame = frame, _pictureMove = move, _canvas = canvas;
}

- (void)markPicture {
    if (_gesture.kind != Kind::None) {
        _gesture.held = true;
        return;
    }
    [_canvas setNeedsDisplay:YES];
}

// The canvas's picture scaled by `k` about the view's middle and moved by `offset` (points), placed at the next display: a point p of
// the picture is to show at mid + k (p - mid) + offset; Core Animation shows it at a + T (p - a), `a` the layer's anchor point (the
// mover filling the frame from its origin), so T scales by k and moves by (1 - k) (mid - a) + offset.
- (void)placePicture:(double)k offset:(NSPoint)offset {
    ADIFMapPictureMove *move = (ADIFMapPictureMove *)_pictureMove;
    NSSize size = move.frame.size;
    NSPoint mid = NSMakePoint(size.width / 2, size.height / 2);
    CGPoint anchor = move.layer ? move.layer.anchorPoint : CGPointZero;
    NSPoint a = NSMakePoint(anchor.x * size.width, anchor.y * size.height);
    CGAffineTransform t = CGAffineTransformMake(k, 0, 0, k, (1 - k) * (mid.x - a.x) + offset.x, (1 - k) * (mid.y - a.y) + offset.y);
    if (CGAffineTransformEqualToTransform(t, move.placement)) return;
    move.placement = t;
    move.needsDisplay = YES;
}

// A colour of the map as its settled frame paints it: by day the palette's; on the Night palette its red, from drawPicture's own
// steps for one pixel (drawn into the same kind of bitmap, recoloured, then in the screen's colours).
- (NSColor *)shownColour:(unsigned)hex {
    const MapPalette &pal = paletteAt(_style.palette);
    if (!pal.night) return rgb(hex);
    NSBitmapImageRep *px = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
                                                                   pixelsWide:1
                                                                   pixelsHigh:1
                                                                bitsPerSample:8
                                                              samplesPerPixel:4
                                                                     hasAlpha:YES
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:0
                                                                 bitsPerPixel:0];
    px.size = NSMakeSize(1, 1);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:px];
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    setFill(ctx, hex);
    CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));
    [NSGraphicsContext restoreGraphicsState];
    unsigned char *p = px.bitmapData;
    nightPixel(p);
    NSColorSpace *screen = self.window.colorSpace;
    NSColorSpace *space = screen && screen.colorSpaceModel == NSColorSpaceModelRGB ? screen : NSColorSpace.deviceRGBColorSpace;
    CGFloat c[4] = {p[0] / 255.0, p[1] / 255.0, p[2] / 255.0, p[3] / 255.0};
    return [NSColor colorWithColorSpace:space components:c count:4];
}

// The world's outline in the view as it is now, as drawBase fills it with the ocean (released by the caller).
- (CGPathRef)worldPath {
    CGMutablePathRef m = CGPathCreateMutable();
    std::vector<std::pair<double, double>> outline = _pr.outline();
    for (size_t i = 0; i < outline.size(); ++i) {
        NSPoint v = [self planeToView:outline[i].first y:outline[i].second];
        if (i == 0) CGPathMoveToPoint(m, nullptr, v.x, v.y);
        else CGPathAddLineToPoint(m, nullptr, v.x, v.y);
    }
    CGPathCloseSubpath(m);
    return m;
}

// Below the picture: the map's background, and its world filled with the ocean (on the globe, its disc), as the settled frame paints
// them where nothing else is; above it, on the globe only, the disc kept: the ocean where the moved disc has left it, and the background
// where the moved disc has gone past it.
- (void)makeGestureLayers {
    ADIFMapGestureLayers *under = [[ADIFMapGestureLayers alloc] initWithFrame:self.bounds];
    under.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    under.identifier = @"map.gestureUnder";
    // Each view's layers in one layer under its root, shown and hidden by that layer, never by the root: AppKit shows a layer-hosting
    // view's root layer again when a view it is in is shown again (measured), and the Map's views stay as they are during a gesture.
    CALayer *background = [CALayer layer];
    background.name = @"background";
    stillLayer(background);
    background.hidden = YES;
    [background addSublayer:shapeLayer(@"world")];
    under.layer = [CALayer layer];
    under.wantsLayer = YES;
    [under.layer addSublayer:background];
    [self addSubview:under positioned:NSWindowBelow relativeTo:_pictureFrame];
    ADIFMapGestureLayers *over = [[ADIFMapGestureLayers alloc] initWithFrame:self.bounds];
    over.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    over.identifier = @"map.gestureOver";
    CALayer *disc = [CALayer layer];
    disc.name = @"disc";
    stillLayer(disc);
    for (NSString *name in @[ @"ocean", @"space" ]) {  // each the two discs' difference (even-odd), masked to one of them
        CAShapeLayer *lune = shapeLayer(name);
        lune.fillRule = kCAFillRuleEvenOdd;
        CAShapeLayer *mask = shapeLayer([name stringByAppendingString:@" mask"]);
        mask.fillColor = NSColor.blackColor.CGColor;
        lune.mask = mask;
        [disc addSublayer:lune];
    }
    disc.hidden = YES;
    over.layer = [CALayer layer];
    over.wantsLayer = YES;
    [over.layer addSublayer:disc];
    [self addSubview:over positioned:NSWindowAbove relativeTo:_pictureFrame];
    _gestureUnder = under, _gestureOver = over;
}

- (CALayer *)gestureBackground {
    return _gestureUnder.layer.sublayers.firstObject;
}

- (CALayer *)gestureDisc {
    return _gestureOver.layer.sublayers.firstObject;
}

// The hover ring (placeHoverRings') hidden while the picture moves: it marks where the spot was.
- (void)hideHoverRing {
    CALayer *ring = _hoverRingsView.layer.sublayers.firstObject;
    stillLayer(ring);
    ring.hidden = YES;
}

// The layers round the picture for the view as it is now: the world (or disc) where the numbers put it; on the globe, the disc kept and
// the moved one, whose centre is `moved` (the old disc's, moved with the picture), or (not `shown`: the old middle turned out of sight)
// the disc kept all ocean, the picture left where it was under it.
- (void)placeGestureLayers:(NSPoint)moved shown:(BOOL)shown {
    NSRect b = self.bounds;
    CALayer *background = [self gestureBackground], *disc = [self gestureDisc];
    CAShapeLayer *world = (CAShapeLayer *)background.sublayers.firstObject;
    background.frame = b;
    world.frame = b;
    CGPathRef w = [self worldPath];
    world.path = w;
    CGPathRelease(w);
    disc.hidden = !_gesture.globe;
    if (disc.hidden) return;
    double radius = 180 / M_PI * [self ppu];  // the globe's, in points, as drawBase draws it
    NSPoint centre = [self planeToView:0 y:0];
    CGPathRef kept = discPath(centre, radius), now = discPath(moved, radius);
    CGMutablePathRef both = CGPathCreateMutable();
    CGPathAddPath(both, nullptr, kept);
    CGPathAddPath(both, nullptr, now);
    disc.frame = b;
    for (CAShapeLayer *lune in disc.sublayers) {
        bool ocean = [lune.name isEqualToString:@"ocean"];
        lune.frame = b;
        lune.path = shown ? both : ocean ? kept : nullptr;
        CAShapeLayer *mask = (CAShapeLayer *)lune.mask;
        mask.frame = b;
        mask.path = ocean ? kept : now;  // in the disc kept, out of the moved one; and the other way
    }
    CGPathRelease(both);
    CGPathRelease(kept);
    CGPathRelease(now);
}

#pragma mark - A gesture

- (BOOL)gestureCanBegin {
    double ppu = [self ppu];
    return self.window && !self.isHiddenOrHasHiddenAncestor && !NSIsEmptyRect(self.bounds) && ppu > 0 && std::isfinite(ppu);
}

// The first step's: the view as the picture shown was drawn, and the layers round it shown.
- (void)beginGesture {
    MAP_INTERVAL("gestureBegin");
    if (!_gestureUnder) [self makeGestureLayers];
    Gesture g;
    g.settling = _gesture.settling, g.settleStart = _gesture.settleStart;
    g.cx = _cx, g.cy = _cy, g.ppu = [self ppu], g.zoom = _zoom, g.globe = [self globe], g.lat = _pr.centerLat(), g.lon = _pr.centerLon();
    _gesture = g;
    const MapPalette &pal = paletteAt(_style.palette);
    NSColor *space = [self shownColour:pal.background], *ocean = [self shownColour:pal.ocean];
    [self gestureBackground].backgroundColor = space.CGColor;
    ((CAShapeLayer *)[self gestureBackground].sublayers.firstObject).fillColor = ocean.CGColor;
    for (CAShapeLayer *lune in [self gestureDisc].sublayers) lune.fillColor = ([lune.name isEqualToString:@"ocean"] ? ocean : space).CGColor;
    [self placeGestureLayers:[self planeToView:0 y:0] shown:YES];
    [self gestureBackground].hidden = NO;
    [self hideHoverRing];  // back with the end (the sharp frame places it)
    MAP_INTERVAL_BEGIN("gesture", _gesture.start);
}

- (void)gestureStepBegins:(Kind)kind at:(NSPoint)p {
    if (std::isfinite(p.x)) _pointer = p;
    if (_gesture.kind == Kind::None) {
        // The picture moved must be the view as it is: while the canvas is marked (a step or a change not drawn yet: a gesture begun in
        // the run loop's turn that ends another), the step is drawn as one always was, and the gesture begins with a later step. A
        // layer-backed view's mark is its layer's (its own needsDisplay reads NO: measured): read here, never set.
        if (![self gestureCanBegin] || _canvas.layer.needsDisplay) return;
        [self beginGesture];
    }
    _gesture.kind = kind;
    _gestureStep = YES;
}

- (void)gestureStepEnded:(NSEventPhase)phase momentum:(NSEventPhase)momentum {
    if (!_gestureStep) return;
    _gestureStep = NO;
    switch (_gesture.kind) {
        case Kind::Scroll:
            if ((phase & NSEventPhaseCancelled) || (momentum & NSEventPhaseEnded)) return [self endGesture];
            _gesture.momentumAwaited = (phase & NSEventPhaseEnded) != 0;
            if (_gesture.momentumAwaited) [self quietAfterTurn:kMomentumWait];
            else if (phase == NSEventPhaseNone && momentum == NSEventPhaseNone) [self quietAfterTurn:kQuietTime];  // a scroll without phases
            else [self quietFor:0];
            return;
        case Kind::Pinch:
            if (phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) return [self endGesture];
            if (phase == NSEventPhaseNone) [self quietAfterTurn:kQuietTime];
            else [self quietFor:0];
            return;
        case Kind::Wheel: return [self quietAfterTurn:kQuietTime];
        case Kind::Keys: return [self quietAfterTurn:NSEvent.keyRepeatInterval + kQuietTime];  // keyUp ends it sooner
        case Kind::Drag:
        case Kind::None: return [self quietFor:0];
    }
}

// The quiet time after a step, counted from when the run loop is next about to wait: after the turn's commit, which for a zoom's
// step on a large log can take longer than the quiet time itself (measured: 0.2 to 0.7 s on the 100k log's heavy set), and would
// otherwise end the gesture before its next step could arrive. A run loop sleeps only once it has nothing left to do (Apple's
// "The Run Loop Sequence of Events"); an observer ordered last runs after the turn's other work there.
- (void)quietAfterTurn:(double)seconds {
    if (seconds <= 0) return [self quietFor:0];
    _quietPending = seconds;
    if (_gestureQuiet.valid) _gestureQuiet.fireDate = NSDate.distantFuture;  // not while the step's turn is still under way
    if (_gestureIdle) return;
    __weak ADIFMapView *weakSelf = self;
    _gestureIdle = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, kCFRunLoopBeforeWaiting, true, std::numeric_limits<CFIndex>::max(),
                                                      ^(CFRunLoopObserverRef, CFRunLoopActivity) {
                                                          ADIFMapView *view = weakSelf;
                                                          if (!view || !(view->_quietPending > 0)) return;
                                                          double wait = view->_quietPending;
                                                          view->_quietPending = 0;
                                                          [view quietFor:wait];
                                                      });
    CFRunLoopAddObserver(CFRunLoopGetMain(), _gestureIdle, kCFRunLoopCommonModes);  // in a menu's or a resize's tracking too
}

// The gesture's quiet time: it ends `seconds` from now (0: no quiet time, its own end awaited).
- (void)quietFor:(double)seconds {
    if (seconds <= 0) {
        [_gestureQuiet invalidate];
        _gestureQuiet = nil;
        _quietPending = 0;
        return;
    }
    NSDate *at = [NSDate dateWithTimeIntervalSinceNow:seconds];
    if (_gestureQuiet.valid) {
        _gestureQuiet.fireDate = at;
        return;
    }
    __weak ADIFMapView *weakSelf = self;
    _gestureQuiet = [NSTimer timerWithTimeInterval:seconds
                                           repeats:NO
                                             block:^(NSTimer *) {
                                                 ADIFMapView *view = weakSelf;
                                                 if (!view) return;
                                                 view->_gestureQuiet = nil;
                                                 [view endGesture];
                                             }];
    [NSRunLoop.currentRunLoop addTimer:_gestureQuiet forMode:NSRunLoopCommonModes];  // in a menu's or a resize's tracking too
}

- (void)moveGesturePicture {
    MAP_INTERVAL("gestureStep");
    if (_gesture.kind == Kind::None) return;
    double ppu = [self ppu];
    if (!(ppu > 0) || !std::isfinite(ppu)) return;
    double k = ppu / _gesture.ppu;
    NSRect b = self.bounds;
    NSPoint mid = NSMakePoint(NSMidX(b), NSMidY(b)), offset = NSZeroPoint;
    BOOL shown = YES;
    if (_gesture.globe) {  // the surface turned: the picture moved as the place at its middle moved (soft, past a few degrees)
        double x = 0, y = 0;
        shown = [self globe] && _pr.forward(_gesture.lon, _gesture.lat, &x, &y);
        NSPoint v = [self planeToView:x y:y];
        if (shown) offset = NSMakePoint(v.x - mid.x, v.y - mid.y);
    } else {  // a plane point p was drawn at mid + (p - c0) * ppu0; it is now at mid + (p - c) * ppu
        offset = NSMakePoint((_gesture.cx - _cx) * ppu, (_gesture.cy - _cy) * ppu);
    }
    // A move lands on whole pixels, so that the picture moved shows its pixels as drawn (off them, filtered between pixels). Off by
    // half a pixel at most.
    CGFloat px = self.window.backingScaleFactor > 0 ? self.window.backingScaleFactor : 1;
    if (k == 1) offset = NSMakePoint(std::round(offset.x * px) / px, std::round(offset.y * px) / px);
    // The old middle turned out of sight: the picture stays where it last was, under a disc all ocean until the end.
    if (shown) [self placePicture:k offset:offset];
    [self placeGestureLayers:NSMakePoint(mid.x + offset.x, mid.y + offset.y) shown:shown];
}

- (void)gestureEndedBy:(Kind)kind {
    if (_gesture.kind == kind) [self endGesture];
}

- (void)endGesture {
    [self endGestureSettling:YES];
}

- (void)putAwayGesture {
    [self endGestureSettling:NO];
}

// The moved picture taken away and the map marked for its sharp frame, both in the run loop's one commit (no transaction of its own),
// so the screen goes from the one to the other; then (settling) hover for where the pointer is, and onViewSettled.
- (void)endGestureSettling:(BOOL)settle {
    if (_gesture.kind == Kind::None) return;
    MAP_INTERVAL("gestureEnd");
    bool moved = _cx != _gesture.cx || _cy != _gesture.cy || _zoom != _gesture.zoom || [self ppu] != _gesture.ppu ||
                 _pr.centerLat() != _gesture.lat || _pr.centerLon() != _gesture.lon || (bool)[self globe] != _gesture.globe;
    bool draw = moved || _gesture.held;
    uint64_t start = _gesture.start;
    Gesture ended;
    ended.settling = _gesture.settling, ended.settleStart = _gesture.settleStart;
    _gesture = ended;
    _gestureStep = NO;
    [self quietFor:0];
    if (_gestureIdle) {
        CFRunLoopObserverInvalidate(_gestureIdle);  // taken out of the run loop
        CFRelease(_gestureIdle);
        _gestureIdle = nullptr;
    }
    [self placePicture:1 offset:NSZeroPoint];
    [self gestureBackground].hidden = YES;
    [self gestureDisc].hidden = YES;
    [self placeHoverRings];
    MAP_INTERVAL_END("gesture", start);
    if (draw) [_canvas setNeedsDisplay:YES];
    if (!settle) return;
    if (draw && !_gesture.settling) {
        _gesture.settling = true;
        MAP_INTERVAL_BEGIN("gestureSettle", _gesture.settleStart);
    }
    if (std::isfinite(_pointer.x) && NSPointInRect(_pointer, self.bounds) && self.window)
        [self hoverAtWindowPoint:[self convertPoint:_pointer toView:nil]];
    if (self.onViewSettled) self.onViewSettled();
}

@end
