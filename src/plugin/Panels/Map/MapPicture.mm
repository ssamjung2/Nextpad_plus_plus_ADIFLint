// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's picture as layers (MapLayerTable.h): a view for each, drawn by its drawRect: only when it is marked (what it shows
// changed), the surface's and the marks' in the picture's frame (the marks' in their mover), hover and the chrome above it; under them
// the ground, a layer of the Map's own drawn asynchronously over the view and a margin round it. Its parts: the Night palette's
// filters, the layer views and the ground's layer, making and showing the views, the ground, marks, each layer's drawing and the
// picture as one, Night, the tests' hooks, and the pictures let go while the Map is closed (interface in MapView.h, the category
// Picture).
//
// Hosting:  ADIFMapView's subviews; the pointer passes through them to the view.
// See:      Panels/Map/MapLayerTable.h; Panels/Map/MapGesture.mm for a gesture.

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/MainThread.h"

#import <CoreImage/CoreImage.h>
#import <QuartzCore/QuartzCore.h>

#include <cmath>

using namespace mapview;

namespace {

// How far the ground reaches past each edge of the view, at least, in points: what a pan uncovers already drawn. Its memory grows with
// the square (the ground is the view and twice this, and a cell, each way).
constexpr CGFloat kMargin = 256;
// The ground's corner is a plane point on a lattice this many points apart: a pan that keeps it (less than this, about) moves the
// ground by whole pixels instead of drawing it again, and a ground drawn afresh for the same view is drawn from the same point, so
// the same picture.
constexpr CGFloat kCell = 256;

// By Night through a parent the map layer draws the rest of the picture's frame too, into its one picture (the screen's filter
// recolours the frame's layers as one).
constexpr PictureLayers kDrawnByMapAtNight = kFrameLayers & ~layerBit(PictureLayer::Ground) & ~layerBit(PictureLayer::Map);

#pragma mark - The Night filters

// By Night every layer is drawn as by day, in the Night palette's colours, and recoloured on the GPU as the window server composites
// it: one filter on the picture's frame (the surface's and the marks' layers, and the globe's turn), one on hover's view and one on
// the chrome's (nightFilters). Drawn through a parent (a picture of the view, Export PNG, Copy Map), which no filter reaches, the
// same three are drawn each as one picture and recoloured by the same filters through Core Image (drawNight:over:), so the picture
// is the one the screen shows.

CIFilter *colourMatrix(const double m[3][3]) {
    CIFilter *f = [CIFilter filterWithName:@"CIColorMatrix"];
    [f setDefaults];
    [f setValue:[CIVector vectorWithX:m[0][0] Y:m[0][1] Z:m[0][2] W:0] forKey:@"inputRVector"];
    [f setValue:[CIVector vectorWithX:m[1][0] Y:m[1][1] Z:m[1][2] W:0] forKey:@"inputGVector"];
    [f setValue:[CIVector vectorWithX:m[2][0] Y:m[2][1] Z:m[2][2] W:0] forKey:@"inputBVector"];
    return f;
}

// The Night palette as Core Image filters, for a window whose colour space is `screen`: each colour the red of its brightness (the luma
// by Rec. 709's weights; red 1.15 of it, green 0.10, blue 0.06), worked on sRGB's encoded values and shown as the screen's own (its
// red the screen's red, no green or blue added by a conversion). Core Image works in extended linear sRGB, matching what it is given
// into it and its result back to the window's space (Apple, CIContextOption workingColorSpace, read 2026-12-01): so sRGB's tone
// curve, the matrix, back to linear, then the screen's primaries into linear sRGB's. The layers are composited in the window's space
// before it (as the window server composites them), not in sRGB, so a translucent fill's red is a few levels off its sRGB blend's
// brightness (up to some 40). Every filter here is macOS 10.4's.
NSArray<CIFilter *> *nightFilters(CGColorSpaceRef screen) {
    if (!screen || CGColorSpaceGetModel(screen) != kCGColorSpaceModelRGB) return @[];
    const double night[3][3] = {{0.2126 * 1.15, 0.7152 * 1.15, 0.0722 * 1.15},
                                {0.2126 * 0.10, 0.7152 * 0.10, 0.0722 * 0.10},
                                {0.2126 * 0.06, 0.7152 * 0.06, 0.0722 * 0.06}};
    // The screen's red, green and blue as linear sRGB (extended: outside sRGB's gamut too), a column each.
    double primaries[3][3] = {};
    CGColorSpaceRef linear = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
    for (int k = 0; k < 3; ++k) {
        CGFloat c[4] = {k == 0 ? 1.0 : 0.0, k == 1 ? 1.0 : 0.0, k == 2 ? 1.0 : 0.0, 1};
        CGColorRef in = CGColorCreate(screen, c);
        CGColorRef out = in ? CGColorCreateCopyByMatchingToColorSpace(linear, kCGRenderingIntentDefault, in, nullptr) : nullptr;
        if (out && CGColorGetNumberOfComponents(out) >= 3)
            for (int j = 0; j < 3; ++j) primaries[j][k] = CGColorGetComponents(out)[j];
        else
            primaries[k][k] = 1;
        if (in) CGColorRelease(in);
        if (out) CGColorRelease(out);
    }
    CGColorSpaceRelease(linear);
    return @[ [CIFilter filterWithName:@"CILinearToSRGBToneCurve"], colourMatrix(night), [CIFilter filterWithName:@"CISRGBToneCurveToLinear"],
              colourMatrix(primaries) ];
}

// The Core Image context the pictures through a parent are recoloured in (the main thread's; Core Image's default working space, as
// the window server's filters have).
CIContext *nightContext() {
    static CIContext *context = [CIContext contextWithOptions:nil];
    return context;
}

}  // namespace

#pragma mark - The layer views and the ground layer

// A picture layer: drawn by the Map in its drawRect:, the pointer passing through. It clips to its bounds (makeLayers), so that a
// move by its frame redraws nothing (measured on macOS 27).
@interface ADIFMapLayerView : NSView
@property(nonatomic, weak) ADIFMapView *map;
@property(nonatomic) PictureLayer pictureLayer;
@end

// NSView draws its layer as the layer's delegate (CALayerDelegate's drawLayer:inContext:), which it doesn't declare.
@interface NSView (LayerDelegate)
- (void)drawLayer:(CALayer *)layer inContext:(CGContextRef)ctx;
@end

@implementation ADIFMapLayerView
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
// The screen's drawing: Core Animation displaying the layer calls its delegate's drawLayer:inContext: (CALayer's display and
// drawInContext:, Apple, read 2026-12-01), and AppKit's view then its drawRect:. A drawing through a parent (the view's or an
// ancestor's displayRectIgnoringOpacity:inContext: or cacheDisplayInRect:toBitmapImageRep:) calls drawRect: alone (measured on macOS 27).
- (void)drawLayer:(CALayer *)layer inContext:(CGContextRef)ctx {
    [self.map drawForScreen:^{ [super drawLayer:layer inContext:ctx]; }];
}
- (void)drawRect:(NSRect)dirty {
    [self.map drawPictureLayer:self.pictureLayer];
}
// AppKit's marks as well as the Map's: held while a gesture is under way, drawn at its end (but for its steps' surface, and the
// marks at a pause). Hidden, none: a hidden layer that is marked is drawn all the same, its store made again (seen in the harness's
// InteractiveMap/Picture.mm); showLayers marks it when it shows.
- (void)setNeedsDisplay:(BOOL)flag {
    if (flag && self.hidden) return;
    if (flag && self.map.holdsMarks) return [self.map markLayers:layerBit(self.pictureLayer)];
    [super setNeedsDisplay:flag];
}
- (void)setNeedsDisplayInRect:(NSRect)rect {
    if (self.hidden) return;
    if (self.map.holdsMarks) return [self.map markLayers:layerBit(self.pictureLayer)];
    [super setNeedsDisplayInRect:rect];
}
// Hidden, updated by its layer and not drawn: AppKit still displays a hidden layer it marked itself (NSViewBackingLayer's display from
// Core Animation's commit, drawRect: never called), and a drawn one gets a store the size of the view, empty. AppKit asks a dirty view
// at each update which way it updates (wantsUpdateLayer, Apple); updateLayer lets the store go. Shown again, it is drawn (showLayers).
- (BOOL)wantsUpdateLayer {
    return self.hidden;
}
- (void)updateLayer {
    self.layer.contents = nil;
}
@end

// The ground's layer: the base map over the view and a margin round it, drawn by Core Animation asynchronously (it draws all of its
// bounds, where AppKit draws only what of a view shows: measured), in the format AppKit's views have on this screen (its default:
// the same bytes on screen as an AppKit view's).
@interface ADIFMapGroundLayer : CALayer
@property(nonatomic, weak) ADIFMapView *map;
@end

@implementation ADIFMapGroundLayer
- (void)drawInContext:(CGContextRef)ctx {
    [self.map drawGround:ctx];
}
// Drawn through a parent (displayRectIgnoringOpacity:inContext:, a picture of the view): as the view shows it at rest, the terrain's
// whole base map drawn again, the same as it holds; a margin nothing (the map layer covers it).
- (void)renderInContext:(CGContextRef)ctx {
    [self.map renderGround:ctx];
}
- (id<CAAction>)actionForKey:(NSString *)event {
    return nil;  // it follows the view at once: no fade, no glide
}
@end

// The ground's view: a layer-hosting view (its layer set before wantsLayer), the pointer passing through.
@interface ADIFMapGroundView : NSView
@end

@implementation ADIFMapGroundView
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
@end

@implementation ADIFMapView (Picture)

#pragma mark - The views

- (void)makeLayers {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    for (const PictureLayerSpec &spec : pictureLayers()) {
        NSView *v = nil;
        if (spec.layer == PictureLayer::Ground) {  // placed by placeGround, not by its size's following the view's
            ADIFMapGroundView *ground = [[ADIFMapGroundView alloc] initWithFrame:NSInsetRect(_pictureFrame.bounds, -kMargin, -kMargin)];
            ADIFMapGroundLayer *layer = [ADIFMapGroundLayer layer];
            layer.map = self;
            layer.drawsAsynchronously = YES;
            layer.needsDisplayOnBoundsChange = YES;
            ground.layer = layer;
            ground.wantsLayer = YES;
            v = ground;
        } else {
            ADIFMapLayerView *layerView = [[ADIFMapLayerView alloc] initWithFrame:_pictureFrame.bounds];
            layerView.map = self;
            layerView.pictureLayer = spec.layer;
            if (@available(macOS 14.0, *)) layerView.clipsToBounds = YES;  // before 14, views clip to their bounds
            v = layerView;
        }
        if (spec.layer != PictureLayer::Ground) v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        v.identifier = [@"map.layer." stringByAppendingString:@(spec.name)];
        if (spec.follows == Follows::Drawn) [_pictureFrame addSubview:v positioned:NSWindowBelow relativeTo:_marksMove];
        else if (spec.follows == Follows::Moved) [_marksMove addSubview:v];
        else [self addSubview:v positioned:NSWindowAbove relativeTo:views.lastObject.superview == self ? views.lastObject : _pictureFrame];
        [views addObject:v];
    }
    _pictureLayerViews = views;
}

- (NSView *)pictureLayerView:(PictureLayer)layer {
    return _pictureLayerViews[(NSUInteger)layer];
}

- (CALayer *)groundLayer {
    return [self pictureLayerView:PictureLayer::Ground].layer;
}

// Each layer shown or hidden by what it has to draw: hidden, it isn't drawn and its backing store is let go (its contents set to nil
// here, and by updateLayer for AppKit's own marks), so it holds no memory; it is marked to be drawn when it shows again. The ground
// shows only while it is the base map (the terrain on a flat map): else the map layer, opaque, covers it at rest and is drawn for the
// view at each of a gesture's steps, so its margin would never show.
- (void)showLayers {
    const ADIFMapLook &l = _look;
    auto hide = [&](PictureLayer layer, bool hidden) {
        NSView *v = [self pictureLayerView:layer];
        if (v.hidden == hidden) return;
        v.hidden = hidden;
        if (hidden) {  // its store let go: drawn again when it shows (below), so nothing is lost
            v.layer.contents = nil;
            if (layer == PictureLayer::Ground) _ground = GroundPlace();
            return;
        }
        if (layer == PictureLayer::Ground) _ground = GroundPlace(), [self placeGround];  // what it held is of another time: drawn now
        else [v setNeedsDisplay:YES];
    };
    hide(PictureLayer::Ground, ![self groundIsWhole]);
    hide(PictureLayer::Sky, !(l.dayNight || l.greyLine || l.aurora || (l.spotHeat && l[kLayerSpots].show)));
    hide(PictureLayer::Lines, !(l.paths || l[kLayerCities].overlay));
    hide(PictureLayer::SpotLines, !l[kLayerSpots].show);
    hide(PictureLayer::Markers, false);
    hide(PictureLayer::Live, !(l.beacons || l[kLayerSpots].show || (l.mine && !_data.mine.empty())));
    hide(PictureLayer::Selection, _selected.kind == ADIFMapHit::None && !self.hasFound);
    hide(PictureLayer::InHand, !_inHand || !l[kLayerInHand].show);
    hide(PictureLayer::Satellites, _satellites.empty() || !l[kLayerSatellites].show);
    hide(PictureLayer::Hover, _hover.kind == ADIFMapHit::None);
}

#pragma mark - The ground

// The terrain shows: the ground is then the whole base map, shown at rest (drawn once a zoom), and the map layer draws none of it.
// The terrain fades out by 48x (MapRelief.mm). Not on the globe: a pan turns it, so the ground is drawn again at every end anyway, and
// the globe's terrain is sampled for the area drawn (a larger one samples it otherwise).
- (BOOL)groundIsWhole {
    return _look.terrain > 0 && _zoom < 48 && _pr.kind() != adif::Projection::Globe;
}

// Where the ground is drawn from for the view as it is: the lattice's plane point at or beyond the margin past the view's lower left
// corner.
- (GroundPlace)groundPlaceNow {
    GroundPlace g;
    double ppu = [self ppu];
    if (!(ppu > 0) || !std::isfinite(ppu) || !self.window) return g;
    double cell = kCell / ppu, x = 0, y = 0;
    [self viewToPlane:NSMakePoint(NSMinX(self.bounds) - kMargin, NSMinY(self.bounds) - kMargin) x:&x y:&y];
    if (!std::isfinite(x) || !std::isfinite(y)) return g;
    g.ax = std::floor(x / cell) * cell, g.ay = std::floor(y / cell) * cell, g.ppu = ppu;
    g.kind = (int)_pr.kind(), g.lat = _pr.centerLat(), g.lon = _pr.centerLon();
    g.palette = _look.palette, g.terrain = _look.terrain, g.full = [self groundIsWhole];
    g.width = NSWidth(self.bounds), g.height = NSHeight(self.bounds), g.scale = self.window.backingScaleFactor;
    NSPoint at = [self planeToView:g.ax y:g.ay];
    CGFloat px = g.scale > 0 ? g.scale : 1;
    g.phaseX = (at.x * px - std::floor(at.x * px)) / px, g.phaseY = (at.y * px - std::floor(at.y * px)) / px;
    g.drawn = true;
    return g;
}

- (NSSize)groundSize {
    return NSMakeSize(_ground.width + 2 * kMargin + kCell, _ground.height + 2 * kMargin + kCell);
}

// The ground placed for the view as it is: where its plane point is the one it was drawn from, moved by whole pixels to where the
// view now puts that point (a pan's end draws none of it: exact for a pan by whole pixels, else under half a pixel off); else, or when
// what it draws changed (_groundMarked: Map Detail's regions, a mark of the whole map), drawn again from the new one.
- (void)placeGround {
    NSView *v = [self pictureLayerView:PictureLayer::Ground];
    if (v.hidden) return;
    GroundPlace now = [self groundPlaceNow];
    if (!now.drawn) return;
    if (!(now == _ground) || _groundMarked) {
        _ground = now, _groundMarked = NO;
        if (v.layer.contentsScale != now.scale) v.layer.contentsScale = now.scale;  // a layer of the Map's own: AppKit sets only its views'
        [v.layer setNeedsDisplay];
    }
    NSPoint at = [self planeToView:_ground.ax y:_ground.ay];  // its corner the whole pixel that puts the point where it was drawn in it
    CGFloat px = _ground.scale > 0 ? _ground.scale : 1;
    NSPoint corner = NSMakePoint(std::round((at.x - _ground.phaseX) * px) / px, std::round((at.y - _ground.phaseY) * px) / px);
    NSRect frame = {corner, [self groundSize]};
    if (!NSEqualRects(v.frame, frame)) v.frame = frame;
}

// The ground's picture into a context whose origin is its corner: the plane drawn from its plane point, where in its pixel the view
// put it (a transform of the ground's own, the same whatever the view's middle), the terrain's whole base map or (a margin, shown
// only past the view during a gesture) the base map without the terrain.
- (void)drawGroundPicture:(CGContextRef)ctx {
    GroundPlace g = _ground;
    if (!g.drawn) return;
    NSSize size = [self groundSize];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
    mapview::ViewTransform xf{g.phaseX, g.phaseY, g.ax, g.ay, g.ppu};
    [self inFrame:^{
        MapDrawCtx d;
        [self prepareFrame:d in:NSMakeRect(0, 0, size.width, size.height)];
        d.margin = !g.full;
        [self drawBase:d];
        if (d.ctx) [self endParts:d];
    }
        transform:xf
         litHover:ADIFMapHit()
      litSelected:ADIFMapHit()];
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawGround:(CGContextRef)ctx {
    MAP_INTERVAL("layer.ground");
    [self drawForScreen:^{ [self drawGroundPicture:ctx]; }];
    ++_layerDraws[(size_t)PictureLayer::Ground];
}

// By Night the map layer's picture through a parent holds the base map, recoloured with the rest (drawPictureLayer:).
- (void)renderGround:(CGContextRef)ctx {
    if (paletteAt(_look.palette).night) return;
    if (_ground.full && ![self pictureLayerView:PictureLayer::Ground].hidden) [self drawGroundPicture:ctx];
}

#pragma mark - Marks

- (BOOL)holdsMarks {
    return self.gesturing && !_markNow;
}

- (void)markChanges:(uint32_t)changes {
    if (changes & kChangeDetail) _groundMarked = YES;  // Map Detail's paths in the base map: the ground drawn again, not only placed
    // The globe's turn draws the map's and the sky's parts for any view: the log, Map Detail and IOTA's list leave its picture a little
    // behind (MapTurn.mm; the sky's clock by its own ten minutes; the spots' heat and the aurora as they were when it was drawn).
    if (changes & (kChangeLog | kChangeDetail)) ++_turnLogGeneration;
    [self markLayers:layersShowing(changes)];
}

- (void)markLayers:(PictureLayers)layers {
    ADIF_ASSERT_MAIN("the Map's picture marked");
    if (!layers || !_pictureLayerViews) return;
    if (self.holdsMarks) {  // held: drawn when the gesture ends
        _gesture.held |= layers;
        return;
    }
    [self showLayers];
    for (const PictureLayerSpec &spec : pictureLayers()) {
        if (!(layers & layerBit(spec.layer))) continue;
        if (spec.layer == PictureLayer::Ground) [self placeGround];
        else
            [[self pictureLayerView:spec.layer] setNeedsDisplay:YES];
    }
}

- (PictureLayers)layersMarked {
    PictureLayers out = 0;
    for (const PictureLayerSpec &spec : pictureLayers()) {
        NSView *v = [self pictureLayerView:spec.layer];
        if (!v.hidden && v.layer.needsDisplay) out |= layerBit(spec.layer);
    }
    return out;
}

- (void)displayLayers:(BOOL)always {
    for (const PictureLayerSpec &spec : pictureLayers()) {
        NSView *v = [self pictureLayerView:spec.layer];
        if (v.hidden) continue;
        if (spec.layer == PictureLayer::Ground) {
            if (always) [v.layer setNeedsDisplay];
            [v.layer displayIfNeeded];
        } else if (always) {
            [v display];
        } else {
            [v displayIfNeeded];
        }
    }
}

#pragma mark - Drawing

// The frame every layer draws in: the plane as it shows for the whole frame (planeToView's numbers worked out once), set for the
// layer's drawing and put back after it, and which of hover and the selection it picks out (lit).
- (void)inFrame:(void (^)(void))draw litHover:(const ADIFMapHit &)hover litSelected:(const ADIFMapHit &)selected {
    [self inFrame:draw transform:[self viewTransform] litHover:hover litSelected:selected];
}

// The same with the plane drawn by a transform of its own (the ground's).
- (void)inFrame:(void (^)(void))draw
      transform:(const mapview::ViewTransform &)xf
       litHover:(const ADIFMapHit &)hover
    litSelected:(const ADIFMapHit &)selected {
    BOOL was = _inFrame;
    mapview::ViewTransform xfWas = _frameTransform;
    ADIFMapHit hoverWas = _litHover, selectedWas = _litSelected;
    BOOL onlyWas = _litOnly;
    _frameTransform = xf;
    _inFrame = YES;
    _litHover = hover, _litSelected = selected;
    _litOnly = hover.kind != ADIFMapHit::None || selected.kind != ADIFMapHit::None;
    draw();
    _litHover = hoverWas, _litSelected = selectedWas, _litOnly = onlyWas;
    _frameTransform = xfWas;
    _inFrame = was;
}

// The state drawBase leaves for the parts after it, without drawing it: the context's two clips (the view's bounds, then the world's
// outline) and what MapDrawCtx carries. NO (nothing saved) when the view can't show the map yet.
- (BOOL)beginParts:(MapDrawCtx &)d {
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    if (![self prepareFrame:d in:[self partsArea]]) return NO;
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, NSRectToCGRect(d.b));
    CGContextSaveGState(ctx);
    [d.world addClip];
    return YES;
}

- (void)endParts:(MapDrawCtx &)d {
    CGContextRestoreGState(d.ctx);
    CGContextRestoreGState(d.ctx);
}

// A layer's parts, by day, into the current context in the view's coordinates (its view's drawRect:, or the one picture of them all).
- (void)drawParts:(PictureLayer)layer {
    MapDrawCtx d;
    ADIFMapHit none;
    switch (layer) {
        case PictureLayer::Ground: return;  // the ground's own layer draws it (drawGround:)
        case PictureLayer::Map:
            return [self inFrame:^{
                MAP_INTERVAL("layer.map");
                MapDrawCtx m;
                if ([self groundIsWhole] && !_drawingOne && !_drawingTurn) {  // the ground has the base map, terrain and all
                    if (![self beginParts:m]) return;
                } else {
                    [self prepareFrame:m in:[self partsArea]];
                    [self drawBase:m];
                    if (!m.ctx) return;  // no room yet: the background only
                }
                [self drawOsm:m];  // Map Detail, where downloaded
                [self drawGridLines:m];
                [self drawDxccLand:m];
                [self drawWorkedAreas:m];
                [self drawOverlays:m];
                [self drawIota:m];
                [self endParts:m];
                [self creditChanged];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Sky:
            return [self inFrame:^{
                MAP_INTERVAL("layer.sky");
                MapDrawCtx s;
                if (![self beginParts:s]) return;
                [self drawDayNight:s];  // over the land and areas, under the markers and labels
                [self drawAurora:s];
                [self drawSpotHeat:s];
                [self endParts:s];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Lines:
            return [self inFrame:^{
                MAP_INTERVAL("layer.lines");
                MapDrawCtx l;
                if (![self beginParts:l]) return;
                l.collectOnly = true;  // the counties' names, which wait for the cities' (drawOverlays placed them)
                [self drawOverlays:l];
                l.collectOnly = false;
                [self drawCities:l];
                [self drawLines:l];
                [self endParts:l];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::SpotLines:
            return [self inFrame:^{
                MAP_INTERVAL("layer.spotlines");
                MapDrawCtx s;
                if (![self beginParts:s]) return;
                [self drawSpotLines:s];
                [self endParts:s];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Markers:
            return [self inFrame:^{
                MAP_INTERVAL("layer.markers");
                MapDrawCtx m;
                if (![self beginParts:m]) return;
                [self drawSquares:m];
                [self drawGridLabels:m];
                // POTA: the parks' outlines and the badges of those you haven't worked (dots when there are many), over the
                // worked squares; the worked ones' badges go on top, with the markers.
                [self placeParks];
                [self drawParkOutlines];
                [self drawParkBadges:NO];
                [self drawRings:m];
                [self drawDxccDots:m];
                [self drawContacts:m];
                [self drawPrograms:m];
                [self drawParkBadges:YES];
                if (_look[kLayerPota].labels) [self drawParkLabelsIn:m.b];
                [self endParts:m];
                [self creditChanged];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Live:
            return [self inFrame:^{
                MAP_INTERVAL("layer.live");
                MapDrawCtx l;
                if (![self beginParts:l]) return;
                l.collectOnly = true;  // the cities' names and dots, which the spots' labels keep clear of (drawCities placed them)
                [self drawCities:l];
                l.collectOnly = false;
                [self drawBeacons:l];
                [self drawSpotters:l];
                [self drawSpots:l];
                [self drawMine:l];
                [self endParts:l];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Selection:
            return [self inFrame:^{
                MAP_INTERVAL("layer.selection");
                MapDrawCtx s;
                if (![self beginParts:s]) return;
                [self drawChosenPath:s];
                [self drawLit:s];
                [self drawSelection:s];
                if (_look.spotlight) [self drawSpotlight:s];
                [self drawSelectionHalo];
                [self drawFound:s];
                [self endParts:s];
            }
                         litHover:none
                      litSelected:_selected];
        case PictureLayer::InHand:
            return [self inFrame:^{
                MAP_INTERVAL("layer.inhand");
                MapDrawCtx h;
                if (![self beginParts:h]) return;
                [self drawInHand:h lit:NO];
                [self endParts:h];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Satellites:
            return [self inFrame:^{
                MAP_INTERVAL("layer.satellites");
                MapDrawCtx s;
                if (![self beginParts:s]) return;
                [self drawSatellites:s];
                [self endParts:s];
            }
                         litHover:none
                      litSelected:none];
        case PictureLayer::Hover:
            return [self inFrame:^{
                MAP_INTERVAL("layer.hover");
                MapDrawCtx h;
                if (![self beginParts:h]) return;
                [self drawLit:h];
                [self drawSelection:h];
                if (_litHover.kind == ADIFMapHit::InHand) [self drawInHand:h lit:YES];
                [self endParts:h];
            }
                         litHover:_hover
                      litSelected:none];
        case PictureLayer::Chrome:
            return [self inFrame:^{
                MAP_INTERVAL("layer.chrome");
                CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
                NSRect b = self.bounds;
                CGContextSaveGState(ctx);  // inside the view's bounds, as the map's own parts are
                CGContextClipToRect(ctx, NSRectToCGRect(b));
                if (_look.spotRate && _look[kLayerSpots].show) [self drawSpotRate];
                else _rateFrame = NSZeroRect;
                if (_look.legend) [self drawLegend];
                else _legendKeys.clear(), _legendNames.clear(), [self forgetSpokenLegend], _legendDragging = NO, [self legendAt:NSZeroRect];
                if (!_info.empty() && !self.infoHidden) [self drawInfoBox];
                else _infoFrame = NSZeroRect;
                [self drawScaleBar];
                [self drawOsmCredit];
                _creditDrawn = [self creditLine];
                CGContextRestoreGState(ctx);
            }
                         litHover:none
                      litSelected:none];
    }
}

// The item hover or the selection picks out (lit), drawn over the layers that drew it unlit: each part's lit items in the drawing's
// order; an area, an entity's land, an IOTA box and a park's outline by their outline (their fill stays the layer's, so what is drawn
// over them isn't covered), a marker whole.
- (void)drawLit:(MapDrawCtx &)d {
    [self drawDxccLand:d];
    [self drawWorkedAreas:d];
    [self drawIota:d];
    [self drawSpotLines:d];
    [self placeParks];
    [self drawParkOutlines];
    [self drawParkBadges:NO];
    [self drawDxccDots:d];
    [self drawContacts:d];
    [self drawPrograms:d];
    [self drawParkBadges:YES];
    [self drawSpotters:d];
    [self drawSpots:d];
}

// The credit line follows what the map and markers layers drew (Map Detail's tiles, the parks' outlines): the chrome is marked when
// it changes. Not for the globe's turn's pictures (MapTurn.mm), which aren't what the view shows.
- (void)creditChanged {
    if (_drawingTurn) return;
    if (![[self creditLine] isEqualToString:_creditDrawn ?: @""]) [self markLayers:layerBit(PictureLayer::Chrome)];
}

// In a pool of its own: what a layer's drawing made (a path for each mark, colours, the labels' lines) is let go before the next
// layer's, not when the run loop's turn ends (a gesture's end draws every held layer in one commit).
- (void)drawForScreen:(void (NS_NOESCAPE ^)(void))draw {
    BOOL was = _drawingForScreen;
    _drawingForScreen = YES;
    @autoreleasepool {
        draw();
    }
    _drawingForScreen = was;
}

// Through a parent by Night the layers are grouped as the screen's filters group them: the map layer draws the picture's frame's
// layers as one picture, the base map with them (the ground draws nothing then), and hover and the chrome each one of their own, each
// recoloured as the screen's filters recolour it.
- (void)drawPictureLayer:(PictureLayer)layer {
    MAP_INTERVAL("drawRect");
    if (paletteAt(_look.palette).night && !_drawingForScreen) {
        if (kDrawnByMapAtNight & layerBit(layer)) return;  // the map layer drew it
        BOOL was = _drawingOne;
        _drawingOne = YES;  // the map layer draws the base map, as one drawing of it all does
        [self drawNight:^{
            if (layer != PictureLayer::Map) return [self drawParts:layer];
            [self drawShownParts:layerBit(PictureLayer::Map) | kDrawnByMapAtNight];
        }
                   over:layer != PictureLayer::Map];
        _drawingOne = was;
    } else {
        [self drawParts:layer];
    }
    ++_layerDraws[(size_t)layer];
    if (_gesture.settling && !(self.layersMarked & kFrameLayers)) {  // the sharp frame a gesture's end asked for
        _gesture.settling = false;
        MAP_INTERVAL_END("gestureSettle", _gesture.settleStart);
    }
    if (layer == PictureLayer::Hover || layer == PictureLayer::Live) [self placeHoverRings];  // where the spot is now
    if (layer == PictureLayer::Map) [self gestureWillComeLater];  // what the next gesture needs, made while the Map is still
}

// The ground's margin aside. By Night grouped as the screen's filters group them: the picture's frame's layers as one, hover and the
// chrome each on its own. A hidden layer's parts are left out (drawShownParts:).
- (void)drawPicture:(NSRect)dirty {
    MAP_INTERVAL("drawRect");
    BOOL was = _drawingOne;
    _drawingOne = YES;  // the map layer draws the base map, as one drawing of it all does
    if (paletteAt(_look.palette).night) {
        [self drawNight:^{ [self drawShownParts:kFrameLayers]; } over:NO];
        for (PictureLayer l : {PictureLayer::Satellites, PictureLayer::Hover, PictureLayer::Chrome})
            if (![self pictureLayerView:l].hidden) [self drawNight:^{ [self drawShownParts:layerBit(l)]; } over:YES];
    } else {
        [self drawShownParts:kAllPictureLayers];
    }
    _drawingOne = was;
}

// The parts of `layers` the view shows, bottom first by the table: the map layer's always (it holds the base map), a hidden layer's
// not (hover's and the selection's with nothing lit would draw every part again, unlit).
- (void)drawShownParts:(PictureLayers)layers {
    for (const PictureLayerSpec &spec : pictureLayers())
        if ((layers & layerBit(spec.layer)) && (spec.layer == PictureLayer::Map || ![self pictureLayerView:spec.layer].hidden))
            [self drawParts:spec.layer];
}

// Through a parent and in an exported PNG by Night, which the screen's filters don't reach: `draw` drawn off screen as by day, in the
// window's colour space (the layers composited there, as the window server composites them), then recoloured on the GPU by the same
// filters (nightFilters) through Core Image, the legend and labels too: the picture the screen shows. `over`: a group with nothing
// under it in its picture (hover, the chrome), laid over what is drawn already; else copied in its place, clear pixels and all.
- (void)drawNight:(void (^)(void))draw over:(BOOL)over {
    NSRect b = self.bounds;
    CGFloat scale = self.window ? self.window.backingScaleFactor : 2;
    size_t w = (size_t)std::ceil(b.size.width * scale), h = (size_t)std::ceil(b.size.height * scale);
    if (!w || !h) return;
    static CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef space = self.window.colorSpace.CGColorSpace;
    if (!space || CGColorSpaceGetModel(space) != kCGColorSpaceModelRGB) space = srgb;
    CGContextRef off = CGBitmapContextCreate(nullptr, w, h, 8, 0, space, kCGImageAlphaPremultipliedLast);
    if (!off) return;
    CGContextScaleCTM(off, scale, scale);
    CGContextTranslateCTM(off, -NSMinX(b), -NSMinY(b));
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:off flipped:NO];
    {
        MAP_INTERVAL("drawMap");
        draw();
    }
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef drawn = CGBitmapContextCreateImage(off);
    CGContextRelease(off);
    if (!drawn) return;
    CGImageRef shown = nullptr;
    {
        MAP_INTERVAL("nightRecolour");
        CIImage *image = [CIImage imageWithCGImage:drawn];
        for (CIFilter *f in nightFilters(space)) {
            [f setValue:image forKey:kCIInputImageKey];
            image = f.outputImage;
        }
        shown = [nightContext() createCGImage:image fromRect:CGRectMake(0, 0, w, h) format:kCIFormatRGBA8 colorSpace:space];
    }
    CGImageRelease(drawn);
    if (!shown) return;
    MAP_INTERVAL("nightShow");
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(ctx);
    if (!over) CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGContextDrawImage(ctx, NSRectToCGRect(b), shown);
    CGContextRestoreGState(ctx);
    CGImageRelease(shown);
}

- (void)drawLayers:(PictureLayers)layers in:(NSRect)area transform:(const mapview::ViewTransform &)xf {
    [self inFrame:^{
        for (const PictureLayerSpec &spec : pictureLayers())
            if (layers & layerBit(spec.layer)) [self drawParts:spec.layer];
    }
        transform:xf
         litHover:ADIFMapHit()
      litSelected:ADIFMapHit()];
}

#pragma mark - Night

// The views the Night filters are on: the picture's frame (the surface's and the marks' layers, and the globe's turn, composited first
// and recoloured as one), and the satellites', hover's and the chrome's, above it (their translucent marks recoloured on their own, as the CPU's are).
// Not the hover ring's: it is drawn red by Night (placeHoverRings).
- (NSArray<NSView *> *)nightFilteredViews {
    if (!_pictureLayerViews) return @[];
    return @[
        _pictureFrame, [self pictureLayerView:PictureLayer::Satellites], [self pictureLayerView:PictureLayer::Hover],
        [self pictureLayerView:PictureLayer::Chrome]
    ];
}

- (void)updateNightFilters {
    ADIF_ASSERT_MAIN("the Map's Night filters");
    bool night = paletteAt(_look.palette).night;
    CGColorSpaceRef screen = self.window.colorSpace.CGColorSpace;
    NSArray<CIFilter *> *filters = night && screen ? nightFilters(screen) : @[];
    for (NSView *v in [self nightFilteredViews])
        if (filters.count || v.contentFilters.count) v.contentFilters = filters;  // a view by day keeps none, never set
}

#pragma mark - For the tests

- (NSString *)layerDrawsForTests {
    NSMutableArray *out = [NSMutableArray array];
    for (const PictureLayerSpec &spec : pictureLayers())
        [out addObject:[NSString stringWithFormat:@"%s %lu", spec.name, (unsigned long)_layerDraws[(size_t)spec.layer]]];
    return [out componentsJoinedByString:@", "];
}

#pragma mark - Closed and shown again

- (void)letGoOfPictures {
    ADIF_ASSERT_MAIN("the Map's pictures let go");
    [self letGoOfTurn];
    [self letGoOfRelief];
    // Not marked: a layer marked while its window is closed is drawn in the next commit all the same, its store made again.
    for (NSView *v in _pictureLayerViews) v.layer.contents = nil;
    _ground = GroundPlace();
    _picturesLetGo = YES;
}

- (void)drawPicturesAgain {
    if (!_picturesLetGo) return;
    _picturesLetGo = NO;
    [self setNeedsDisplay:YES];  // every layer, the ground drawn again (not only placed), the turn's picture behind
}

// Its bounds in device pixels at 4 bytes a pixel: the AppKit layers' contents read RGBA8, and the ground's is its default format.
- (NSString *)pictureStoresForTests {
    NSMutableArray *out = [NSMutableArray array];
    CGFloat s = self.window.backingScaleFactor > 0 ? self.window.backingScaleFactor : 2;
    for (const PictureLayerSpec &spec : pictureLayers()) {
        NSView *v = [self pictureLayerView:spec.layer];
        double pixels = std::ceil(NSWidth(v.bounds) * s) * std::ceil(NSHeight(v.bounds) * s);
        double mb = v.layer.contents ? pixels * 4 / 1048576.0 : 0;
        [out addObject:[NSString stringWithFormat:@"%s%s %.1f", spec.name, v.hidden ? ".hidden" : "", mb]];
    }
    return [out componentsJoinedByString:@", "];
}

@end
