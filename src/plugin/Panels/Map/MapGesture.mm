// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's picture and its gestures (a drag, a trackpad's pan and its momentum, a pinch, a wheel's turns, a held key's repeats): the
// picture's frame, which clips its layers (MapPicture.mm) to the map view, and a gesture's state from its first step to its end: the
// surface drawn again at each step (on the globe turned on the GPU instead, MapTurn.mm), the marks moved and scaled by their mover,
// and the layers left behind drawn sharp at its end. Its parts: the marks' mover and the picture's frame, the picture, a gesture's
// steps and quiet time, and its end (MapView.h, the category Gesture).
//
// Hosting:  ADIFMapView's own subviews; the pointer passes through them to the view.
// See:      Panels/Map/MapLayerTable.h (how each layer follows a gesture); Panels/Map/MapSignposts.h (the gesture's intervals).

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapLayerTable.h"

#import <QuartzCore/QuartzCore.h>

#include <cmath>
#include <limits>

using namespace mapview;
using Kind = mapview::Gesture::Kind;

namespace {

// A wheel's turns, and any scroll without phases, have no end of their own: the gesture ends this long after the last.
constexpr double kQuietTime = 0.15;
// The marks are hidden while scaled this much (either way) from what they were drawn for: nothing shown blown up more than this. A
// zoom paused this long, the fingers still down, draws them for the view then if they are scaled past the factor's square root.
constexpr double kMarksFactor = 2;
constexpr double kZoomPause = 0.25;
// A globe's gesture drawn at its steps (its turn's pictures didn't cover the view) goes back to the turn when they cover it with this
// much to spare: not back and forth at the line.
constexpr double kTurnAgain = 1.1;
// A trackpad's fingers lifted (its phase ended): its momentum, when it has one, begins within this. Apple doesn't say how soon;
// Chromium waits 100 ms for it (MouseWheelPhaseHandler, content/browser/renderer_host/input/mouse_wheel_phase_handler.h, read
// 2026-11-22).
constexpr double kMomentumWait = 0.1;

// The layer properties the gesture changes, none of them animated: what it shows follows each step, it doesn't glide.
void stillLayer(CALayer *l) {
    l.actions = @{
        @"path" : NSNull.null, @"fillColor" : NSNull.null, @"backgroundColor" : NSNull.null, @"hidden" : NSNull.null, @"bounds" : NSNull.null,
        @"position" : NSNull.null, @"frame" : NSNull.null, @"transform" : NSNull.null, @"contents" : NSNull.null, @"mask" : NSNull.null
    };
}

}  // namespace

#pragma mark - The mover of the marks, and the frame

// What moves the marks: a view that draws nothing, whose layer's transform is its placement (the identity but while a gesture is
// under way). Core Animation then scales and moves the picture already rasterized: a step's commit under a millisecond whatever the
// picture (measured: a picture of 20,000 shapes, 0.5 ms a scaled step, against 34 ms for the same scale through a view's bounds, which
// make the commit rasterize the recorded drawing again). AppKit's rule for a layer-backed view's layer: change it only in updateLayer,
// the view's wantsUpdateLayer YES (NSView's wantsLayer, read 2026-11-22).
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

// The picture's frame: the map view's bounds, clipping the picture's layers inside it (the surface's, the marks' mover, the turn).
@interface ADIFMapPictureFrame : NSView
@end

@implementation ADIFMapPictureFrame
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
    frame.identifier = @"map.pictureframe";
    if (@available(macOS 14.0, *)) frame.clipsToBounds = YES;  // before 14, views clip to their bounds
    ADIFMapPictureMove *marks = [[ADIFMapPictureMove alloc] initWithFrame:frame.bounds];
    marks.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    marks.identifier = @"map.marksmove";
    [frame addSubview:marks];
    [self addSubview:frame];
    _pictureFrame = frame, _marksMove = marks;
    [self makeLayers];
}

// The marks' layers scaled by `k` about the view's middle and moved by `offset` (points), placed at the next display: a point p of the
// picture is to show at mid + k (p - mid) + offset; Core Animation shows it at a + T (p - a), `a` the layer's anchor point (the mover
// filling the frame from its origin), so T scales by k and moves by (1 - k) (mid - a) + offset.
- (void)placeMarks:(double)k offset:(NSPoint)offset {
    ADIFMapPictureMove *move = (ADIFMapPictureMove *)_marksMove;
    NSSize size = move.frame.size;
    NSPoint mid = NSMakePoint(size.width / 2, size.height / 2);
    CGPoint anchor = move.layer ? move.layer.anchorPoint : CGPointZero;
    NSPoint a = NSMakePoint(anchor.x * size.width, anchor.y * size.height);
    CGAffineTransform t = CGAffineTransformMake(k, 0, 0, k, (1 - k) * (mid.x - a.x) + offset.x, (1 - k) * (mid.y - a.y) + offset.y);
    if (CGAffineTransformEqualToTransform(t, move.placement)) return;
    move.placement = t;
    move.needsDisplay = YES;
}

// Hover's layer and the hover ring (placeHoverRings') hidden while the view moves: they mark where things were. Hover's layer by its
// opacity (an AppKit view's own property, which changes no view's geometry and draws nothing); shown again at the end.
- (void)hideHoverRing {
    CALayer *ring = _hoverRingsView.layer.sublayers.firstObject;
    stillLayer(ring);
    ring.hidden = YES;
    [self pictureLayerView:PictureLayer::Hover].alphaValue = 0;
}

#pragma mark - A gesture

- (BOOL)gestureCanBegin {
    double ppu = [self ppu];
    return self.window && !self.isHiddenOrHasHiddenAncestor && !NSIsEmptyRect(self.bounds) && ppu > 0 && std::isfinite(ppu);
}

// The first step's: the view as the picture shown was drawn for; on the globe the marks hidden and the turn shown if its pictures cover
// the view.
- (void)beginGesture {
    MAP_INTERVAL("gestureBegin");
    Gesture g;
    g.settling = _gesture.settling, g.settleStart = _gesture.settleStart;
    g.began = g.surface = g.marks = [self drawnNow];
    g.globe = [self globe];
    _gesture = g;
    if (_gesture.globe) {
        _marksMove.alphaValue = 0;  // a 2D transform can't follow a turn: back with the end's frame
        if ([self turnCovers] && [self beginTurn]) _gesture.turned = true;
    }
    [self hideHoverRing];  // back with the end (its frame places it)
    MAP_INTERVAL_BEGIN("gesture", _gesture.start);
}

- (void)gestureStepBegins:(Kind)kind at:(NSPoint)p {
    if (std::isfinite(p.x)) _pointer = p;
    if (_gesture.kind == Kind::None) {
        // The picture a gesture follows must be the view as it is: while a layer in the picture's frame is marked (a step or a change
        // not drawn yet: a gesture begun in the run loop's turn that ends another), the step is drawn as any change is, and the
        // gesture begins with a later step. A layer-backed view's mark is its layer's (its own needsDisplay reads NO: measured):
        // read here, never set.
        if (![self gestureCanBegin] || (self.layersMarked & kFrameLayers)) return;
        [self beginGesture];
    }
    _gesture.kind = kind;
    _gestureStep = YES;
}

- (void)gestureStepEnded:(NSEventPhase)phase momentum:(NSEventPhase)momentum {
    if (!_gestureStep) return;
    _gestureStep = NO;
    // A zoom paused part-way on a flat map (the fingers still down): the marks drawn for the view then, if they are scaled past the
    // factor's square root (or hidden).
    if (_gesture.zoomed && !_gesture.globe && (_gesture.kind == Kind::Pinch || _gesture.kind == Kind::Scroll)) {
        __weak ADIFMapView *weakSelf = self;
        if (_gesturePause.valid) _gesturePause.fireDate = [NSDate dateWithTimeIntervalSinceNow:kZoomPause];
        else {
            _gesturePause = [NSTimer timerWithTimeInterval:kZoomPause
                                                   repeats:NO
                                                     block:^(NSTimer *) {
                                                         ADIFMapView *view = weakSelf;
                                                         if (!view) return;
                                                         view->_gesturePause = nil;
                                                         if (view.gesturing && [view marksScaledPast:std::sqrt(kMarksFactor)])
                                                             [view drawForStep:kMarksLayers];
                                                     }];
            [NSRunLoop.currentRunLoop addTimer:_gesturePause forMode:NSRunLoopCommonModes];
        }
    }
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

#pragma mark - The quiet time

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

#pragma mark - A step drawn

- (DrawnView)drawnNow {
    DrawnView v;
    v.kind = (int)_pr.kind(), v.cx = _cx, v.cy = _cy, v.ppu = [self ppu], v.zoom = _zoom, v.lat = _pr.centerLat(), v.lon = _pr.centerLon();
    return v;
}

// Where the marks drawn for `drawn` show now on a flat map: scaled by `k` about the view's middle and moved by `offset` (a plane point
// p was drawn at mid + (p - c0) ppu0; it is now at mid + (p - c) ppu). A move lands on whole pixels, so that the marks moved show
// their pixels as drawn (off them, filtered between pixels): off by half a pixel at most.
- (void)marksOf:(const DrawnView &)drawn k:(double *)k offset:(NSPoint *)offset {
    double ppu = [self ppu];
    *k = ppu / drawn.ppu;
    *offset = NSMakePoint((drawn.cx - _cx) * ppu, (drawn.cy - _cy) * ppu);
    CGFloat px = self.window.backingScaleFactor > 0 ? self.window.backingScaleFactor : 1;
    if (*k == 1) *offset = NSMakePoint(std::round(offset->x * px) / px, std::round(offset->y * px) / px);
}

// Whether the marks are scaled past `factor` (either way) from what they were drawn for, or hidden.
- (BOOL)marksScaledPast:(double)factor {
    double k = [self ppu] / _gesture.marks.ppu;
    return k >= factor || k <= 1 / factor || _marksMove.alphaValue < 1;
}

- (void)drawForStep:(PictureLayers)layers {
    MAP_INTERVAL("gestureDraw");
    DrawnView now = [self drawnNow];
    if (_gesture.surface == now && !(_gesture.held & kSurfaceLayers)) layers &= ~kSurfaceLayers;
    if (_gesture.marks == now) layers &= ~kMarksLayers;
    if (!layers) return;
    _markNow = YES;
    [self markLayers:layers & (layersShowing(kChangeView) | _gesture.held)];
    _markNow = NO;
    _gesture.held &= ~layers;
    if (layers & kSurfaceLayers) _gesture.surface = now, ++_gesture.drawn;
    if (layers & kMarksLayers) _gesture.marks = now, [self placeMarks:1 offset:NSZeroPoint], _marksMove.alphaValue = 1;
}

// The surface (the ground, the map and the sky layers: the map's features, the terrain, day and night, the grey line, the aurora)
// follows each step drawn again for the view as it is (marked at the step, drawn in the run loop's turn: one drawing a display frame
// however many events came). On the globe the turn (MapTurn.mm) shows it instead, turned on the GPU, while its pictures cover the view
// at the sharpness kept; a step they don't cover draws the surface; meanwhile the region's picture is made again, between the steps,
// where the turn is heading. The marks (the lines, the spot lines, the markers, live, the selection) are moved and scaled by their
// mover's transform with the picture on the flat maps, hidden while scaled past twice and drawn for the view when a zoom pauses; on
// the globe hidden.
- (void)moveGesturePicture {
    MAP_INTERVAL("gestureStep");
    if (_gesture.kind == Kind::None) return;
    double ppu = [self ppu];
    if (!(ppu > 0) || !std::isfinite(ppu)) return;
    if (_zoom != _gesture.began.zoom) _gesture.zoomed = true;
    _markNow = YES;  // the satellites, on the globe turned with it: a few shapes, drawn for the view as it is
    [self markLayers:kSteppedLayers];
    _markNow = NO;
    if (_gesture.globe) {
        // Turned on the GPU while its pictures cover the view; a step they don't (zoomed past them, or the region's left behind) draws
        // the surface, and the turn comes back when they cover it again. The marks stay hidden.
        [self takeTurnAhead];  // the region made ahead, once it suits the view better than the one shown
        if (_gesture.turned && ![self turnCovers]) [self endTurn], _gesture.turned = false;
        else if (!_gesture.turned && [self turnCoversBy:kTurnAgain] && [self beginTurn]) _gesture.turned = true;
        if (_gesture.turned) {
            ++_gesture.turnedSteps;
            [self showTurn];
        } else {
            [self drawForStep:kSurfaceLayers];
        }
        return [self turnStepTaken];  // the region's picture made again where the turn is heading, between the steps
    }
    [self drawForStep:kSurfaceLayers];
    // The marks where the view's numbers now put them, hidden while scaled past the factor.
    double k = 1;
    NSPoint offset;
    [self marksOf:_gesture.marks k:&k offset:&offset];
    [self placeMarks:k offset:offset];
    CGFloat shown = k >= kMarksFactor || k <= 1 / kMarksFactor ? 0 : 1;
    if (_marksMove.alphaValue != shown) _marksMove.alphaValue = shown;
}

#pragma mark - The end

- (void)gestureEndedBy:(Kind)kind {
    if (_gesture.kind == kind) [self endGesture];
}

- (void)endGesture {
    [self endGestureSettling:YES];
}

- (void)putAwayGesture {
    [self endGestureSettling:NO];
}

// The gesture's state let go and the layers it left behind the view marked for its sharp frame (the marks, if the view moved since
// they were drawn; the surface, if it did since it was drawn (a turn showed it) or a frame cut its terrain; hover and the chrome if the
// view moved at all; and those marked meanwhile), in the run loop's one commit (no transaction of its own), so the screen goes from
// the one to the other; then (settling) hover for where the pointer is, and onViewSettled.
- (void)endGestureSettling:(BOOL)settle {
    if (_gesture.kind == Kind::None) return;
    MAP_INTERVAL("gestureEnd");
    DrawnView now = [self drawnNow];
    PictureLayers changed = _gesture.held;
    bool projection = (bool)[self globe] != _gesture.globe;
    if (_gesture.surface != now || projection || _gesture.cut) changed |= kSurfaceLayers & layersShowing(kChangeView);
    if (_gesture.marks != now || projection) changed |= kMarksLayers & layersShowing(kChangeView);
    if (_gesture.began != now || projection) changed |= layersShowing(kChangeView) & ~kFrameLayers;
    if (_gesture.cut) _groundMarked = YES;  // the ground drawn again from the whole image, wherever it is placed
    bool draw = changed != 0;
    if (_gesture.turned) [self endTurn];  // hidden in the commit that shows the sharp frame
    if (_gesture.globe) [self turnGestureEnded];
    [_gesturePause invalidate];
    _gesturePause = nil;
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
    [self placeMarks:1 offset:NSZeroPoint];
    if (_marksMove.alphaValue != 1) _marksMove.alphaValue = 1;
    [self pictureLayerView:PictureLayer::Hover].alphaValue = 1;
    [self placeHoverRings];
    MAP_INTERVAL_END("gesture", start);
    if (draw) [self markLayers:changed];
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
