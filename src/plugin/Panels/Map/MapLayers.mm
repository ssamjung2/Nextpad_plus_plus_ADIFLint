// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's drawing: each part of the map a method of ADIFMapView, drawn into a picture layer's view by that layer's
// run of them (MapPicture.mm's drawParts:, in MapLayerTable.h's order). Its parts: the sun, the worked areas, the base map and the
// grid, the worked land and the shapes kept for the globe's turn, the overlays, IOTA and the cities, the lines to contacts, the
// markers, what is chosen and a search's find, POTA's parks, and the spots (interface in MapView.h, the category Layers).
//
// Drawing:   each drawing method opens with MAP_INTERVAL (MapSignposts.h); what the parts keep between frames is in MapCaches.h.
// Threading: the main thread (the drawing).
// See:       docs/design/WINDOWING_ARCHITECTURE.md, 10.6 "Adding a surface" (a map layer).

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapCaches.h"
#import "UI/Theme.h"
#import "Foundation/L10n.h"

#import "Services/IotaGroups.h"
#import "Foundation/PluginHost.h"
#import "Services/ParkOutlines.h"
#import "Services/PotaParks.h"
#import "Foundation/Strings.h"
#import <QuartzCore/QuartzCore.h>
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_regions.h"
#include "adif_sun.h"
#import "Services/Country.h"
#include "adif_spec.h"

#include <algorithm>
#include <cmath>
#include <ctime>
#include <dlfcn.h>
#include <fstream>
#include <set>
#include <sstream>
#include <tuple>
#include <unordered_map>

using namespace adifhost;
using namespace mapview;

namespace {

constexpr double kDetailZoom = 12;  // from here the 1:10m detail (map-detail.bin) replaces the 1:50m maps

// A path as it can be seen: a vertex less than `tolerance` points from the one kept before is left
// out, and so is a ring that never gets that far. A park outline of thousands of vertices, a few
// points across on the map, would otherwise take CoreGraphics seconds to fill and stroke.
NSBezierPath *thinned(NSBezierPath *src, CGFloat tolerance) {
    NSBezierPath *out = [NSBezierPath bezierPath], *ring = nil;
    NSPoint pts[3], last = NSZeroPoint, pending = NSZeroPoint;
    bool skipped = false, drew = false;
    auto flush = [&](bool close) {
        if (ring && drew) {
            if (skipped) [ring lineToPoint:pending];  // the ring ends where it did
            if (close) [ring closePath];
            [out appendBezierPath:ring];
        }
        ring = nil;
    };
    for (NSInteger i = 0; i < src.elementCount; ++i) {
        switch ([src elementAtIndex:i associatedPoints:pts]) {
            case NSBezierPathElementMoveTo:
                flush(false);
                ring = [NSBezierPath bezierPath];
                [ring moveToPoint:pts[0]];
                last = pending = pts[0];
                skipped = drew = false;
                break;
            case NSBezierPathElementLineTo:
                if (!ring) break;
                if (std::hypot(pts[0].x - last.x, pts[0].y - last.y) >= tolerance) {
                    [ring lineToPoint:pts[0]];
                    last = pts[0];
                    skipped = false, drew = true;
                } else {
                    pending = pts[0], skipped = true;
                }
                break;
            case NSBezierPathElementClosePath: flush(true); break;
            default:  // curves are not in what viewPath makes
                if (ring) [ring curveToPoint:pts[2] controlPoint1:pts[0] controlPoint2:pts[1]], last = pts[2], skipped = false, drew = true;
                break;
        }
    }
    flush(false);
    return out;
}

// Whether two boxes meet, edges included: a box of no width (a line due north) still meets what it crosses, as its stroke does.
bool boxesMeet(NSRect a, NSRect b) {
    return NSMinX(a) <= NSMaxX(b) && NSMinX(b) <= NSMaxX(a) && NSMinY(a) <= NSMaxY(b) && NSMinY(b) <= NSMaxY(a);
}

}  // namespace

// A view the pointer passes through: the turning ring over the map (placeHoverRings).
@interface ADIFPassThroughView : NSView
@end
@implementation ADIFPassThroughView
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
@end

@implementation ADIFMapView (Layers)

#pragma mark - The sun

- (double)sunSeconds {
    double t = [self qsoSunSeconds];
    return t >= 0 ? t : [[NSDate date] timeIntervalSince1970];
}

// For a square or an entity, its first QSO's time.
- (double)qsoSunSeconds {
    const double now = -1;
    if (_look.sunTime != 1) return now;
    const ADIFMapHit &h = _selected;
    std::vector<size_t> qsos;
    if (h.kind == ADIFMapHit::Contact && h.index < _contacts.size()) qsos = _contacts[h.index].qsos;
    else if (h.kind == ADIFMapHit::Square && h.index < _data.squares.size()) qsos = _data.squares[h.index].qsoIndex;
    else if (h.kind == ADIFMapHit::Dxcc && h.index < _entities.size()) qsos = _entities[h.index].qsos;
    else if (h.kind == ADIFMapHit::Park && h.index < _data.parks.size()) qsos = {_data.parks[h.index].qso};
    if (qsos.empty() || qsos[0] >= _data.qsos.size()) return now;
    const adif::MapQso &q = _data.qsos[qsos[0]];
    std::string t;
    for (char c : q.time)
        if (c >= '0' && c <= '9') t += c;
    if (q.date8.size() != 8 || t.size() < 4) return now;
    struct tm tm{};
    tm.tm_year = std::atoi(q.date8.substr(0, 4).c_str()) - 1900, tm.tm_mon = std::atoi(q.date8.substr(4, 2).c_str()) - 1;
    tm.tm_mday = std::atoi(q.date8.substr(6, 2).c_str()),
        tm.tm_hour = std::atoi(t.substr(0, 2).c_str()), tm.tm_min = std::atoi(t.substr(2, 2).c_str());
    return (double)timegm(&tm);
}

// Day and night: the night side shaded, deeper towards astronomical twilight (the sun 18
// degrees below the horizon), and the grey line, a band of gold along the border between them, as wide
// on either side of it (adif::kGreyLineDegrees) and strongest on it. Drawn as an image of the view at a quarter of its
// size, each pixel by the sun's height there (adif_sun), so it fits every projection.
- (void)drawDayNight:(MapDrawCtx &)d {
    MAP_INTERVAL("drawDayNight");
    if (!_look.dayNight && !_look.greyLine) return;
    NSRect b = d.b;
    double t = [self sunSeconds];
    adif::SunPosition sun = adif::sunAt(t);
    const int step = 4;
    size_t w = (size_t)std::ceil(b.size.width / step), h = (size_t)std::ceil(b.size.height / step);
    std::vector<uint8_t> px(w * h * 4, 0);
    for (size_t y = 0; y < h; ++y)
        for (size_t x = 0; x < w; ++x) {
            double lon, lat;
            NSPoint p = NSMakePoint(NSMinX(b) + (x + 0.5) * step, NSMaxY(b) - (y + 0.5) * step);
            if (![self lonLatAt:p lon:&lon lat:&lat]) continue;
            double e = adif::solarElevation(sun, lat, lon);
            double dark = 0, gold = 0;
            if (_look.dayNight && e < 0) dark = 0.65 * std::min(1.0, -e / 18.0);  // black, up to 65% at 18 degrees down
            if (_look.greyLine) gold = std::max(0.0, 0.32 * (1 - std::fabs(e) / adif::kGreyLineDegrees));
            // Premultiplied RGBA: black for the night, gold (0xFFB340) for the grey line, over each other.
            double a = gold + dark * (1 - gold);
            uint8_t *o = &px[(y * w + x) * 4];
            o[0] = (uint8_t)std::lround(255 * gold * 1.0), o[1] = (uint8_t)std::lround(255 * gold * 0.70),
                o[2] = (uint8_t)std::lround(255 * gold * 0.25);
            o[3] = (uint8_t)std::lround(255 * std::min(1.0, a));
        }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(px.data(), w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast);
    CGImageRef image = bitmap ? CGBitmapContextCreateImage(bitmap) : nullptr;
    if (image) {
        CGContextSetInterpolationQuality(d.ctx, kCGInterpolationHigh);
        CGContextDrawImage(d.ctx, CGRectMake(NSMinX(b), NSMaxY(b) - h * step, w * step, h * step), image);
        CGImageRelease(image);
    }
    if (bitmap) CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    // The terminator, and the sun where it is overhead.
    if (_look.dayNight) {
        std::vector<std::pair<double, double>> edge = adif::sunCircle(sun, 0, 2);
        edge.push_back(edge.front());
        NSBezierPath *line = [self viewPath:edge close:NO wraps:YES];
        line.lineWidth = 1;
        [[NSColor colorWithCalibratedWhite:d.ink alpha:0.4] setStroke];
        [line stroke];
    }
    NSPoint s = [self viewPointForLon:sun.subLon lat:sun.subLat];
    if (NSPointInRect(s, NSInsetRect(b, -10, -10))) {
        NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(s.x - 5, s.y - 5, 10, 10)];
        NSBezierPath *rays = [NSBezierPath bezierPath];
        for (int k = 0; k < 8; ++k) {
            double a = k * M_PI / 4;
            [rays moveToPoint:NSMakePoint(s.x + 7 * std::cos(a), s.y + 7 * std::sin(a))];
            [rays lineToPoint:NSMakePoint(s.x + 11 * std::cos(a), s.y + 11 * std::sin(a))];
        }
        [rgb(0xFFC83D) setFill];
        [disc fill];
        rays.lineWidth = 1.5;
        [rgb(0xFFC83D) setStroke];
        [rays stroke];
    }
}

#pragma mark - The worked areas

// The areas worked: each CQ and ITU zone, US state and county in the log, shaded in the map's
// colours, the most particular on top (zones, then states, then counties).
- (void)drawWorkedAreas:(MapDrawCtx &)d {
    MAP_INTERVAL("drawWorkedAreas");
    NSRect b = d.b;
    // Each worked area's region on the plane, kept for the projection; out of view, its path isn't made.
    KeptOnPlane<uint64_t> &kept = [self caches].areas;
    kept.use(_pr);
    ViewTransform xf = [self viewTransform];
    for (MapLayerId l : {kLayerCq, kLayerItu, kLayerStates, kLayerCounties}) {
        if (!_look[l].show) continue;
        const adif::AreaIndex &index = adif::areaIndex(layerOverlay(l));
        auto id = [&](size_t i) { return (uint64_t)layerOverlay(l) << 32 | (uint64_t)i; };
        bool missing = false;
        for (const auto &[name, qsos] : _areaQsos[l])
            if (size_t i = index.byName(name); i != adif::AreaIndex::npos && !kept.shapes.count(id(i))) {
                missing = true;
                break;
            }
        if (missing) {
            MAP_INTERVAL("areasProjected");
            for (const auto &[name, qsos] : _areaQsos[l])
                if (size_t i = index.byName(name); i != adif::AreaIndex::npos)
                    if (auto [it, fresh] = kept.shapes.try_emplace(id(i)); fresh)
                        for (const auto &ring : index.area(i).rings)
                            it->second.add(thinnedPieces(adif::projectShape(_pr, ring, true, false), [self caches].thin));
        }
        for (const auto &[name, qsos] : _areaQsos[l]) {
            size_t i = index.byName(name);
            if (i == adif::AreaIndex::npos) continue;
            const PlaneShape &shape = kept.shapes.find(id(i))->second;
            if (!shape.hasPoints || !NSIntersectsRect(shape.boundsIn(xf), b)) continue;  // behind the globe, or out of view
            bool lit = false;
            for (const ADIFMapHit *h : {&_litHover, &_litSelected}) lit = lit || (h->kind == ADIFMapHit::Area && h->layer == l && h->index == i);
            if (_litOnly && !lit) continue;
            NSBezierPath *region = [NSBezierPath bezierPath];
            [self appendPieces:shape.pieces to:region transform:xf];
            NSColor *c = [self colorFor:_areaAgg[l][name] entity:NO];
            if (_litOnly) {  // picked out over the layer's own: its outline (its fill stays, so what is over it isn't covered)
                region.lineWidth = 2;
                region.lineJoinStyle = NSLineJoinStyleRound;
                [[c colorWithAlphaComponent:0.9] setStroke];
                [region stroke];
                continue;
            }
            region.windingRule = NSWindingRuleEvenOdd;
            static const CGFloat kShade[] = {0.22, 0.38, 0.55};
            [[c colorWithAlphaComponent:lit ? 0.62 : kShade[std::clamp(_look.areaShade, 0, 2)]] setFill];
            [region fill];
            if (_look.hatch && !_areaAgg[l][name].confirmed) [self hatch:region within:_drawingTurn ? shape.boundsIn(xf) : region.bounds];
            region.lineWidth = lit ? 2 : 0.8;
            region.lineJoinStyle = NSLineJoinStyleRound;
            [[c colorWithAlphaComponent:0.9] setStroke];
            [region stroke];
        }
    }
}

- (size_t)workedAreaAt:(MapLayerId)layer lon:(double)lon lat:(double)lat {
    const adif::AreaIndex &index = adif::areaIndex(layerOverlay(layer));
    size_t i = index.at(lon, lat);
    if (i == adif::AreaIndex::npos || !_areaQsos[layer].count(index.area(i).name)) return adif::AreaIndex::npos;
    return i;
}

#pragma mark - The base map and the grid

// What MapDrawCtx carries for the parts: the palette, the world's outline in the view, the longitudes and latitudes in it, a square's
// and a field's width at the view's middle, the reference layers' strength.
- (BOOL)prepareFrame:(MapDrawCtx &)d in:(NSRect)area {
    _frameArea = area;
    static const CGFloat kReference[] = {1.0, 0.6, 0.35};  // strong, subtle, faint
    d.ref = kReference[std::clamp(_look.reference, 0, 2)];
    NSRect b = area;
    const MapPalette &pal = paletteAt(_look.palette);
    d.ctx = NSGraphicsContext.currentContext.CGContext, d.b = b, d.pal = &pal;
    double ppu = [self viewTransform].ppu;  // the frame's (the view's; the ground's own)
    NSPoint origin = [self planeToView:0 y:0];
    if (!(ppu > 0) || !std::isfinite(ppu) || !std::isfinite(origin.x) || !std::isfinite(origin.y)) return NO;
    NSBezierPath *world = [NSBezierPath bezierPath];
    std::vector<std::pair<double, double>> outline = _pr.outline();
    for (size_t i = 0; i < outline.size(); ++i) {
        NSPoint v = [self planeToView:outline[i].first y:outline[i].second];
        if (i == 0) [world moveToPoint:v];
        else [world lineToPoint:v];
    }
    [world closePath];
    double west, south, east, north;  // the longitudes and latitudes in view
    [self visibleWest:&west south:&south east:&east north:&north in:b];
    d.ink = pal.dark ? 1 : 0, d.ppu = ppu, d.world = world, d.globe = [self globe];
    d.west = west, d.south = south, d.east = east, d.north = north;
    double clon = 0, clat = 0;
    [self lonLatAt:NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds)) lon:&clon lat:&clat];
    d.squareW = [self pixelsForLon:clon lat:clat span:2], d.fieldW = d.squareW * 10;
    d.curved = _pr.kind() != adif::Projection::Equirectangular;
    // City names come before county names (Milwaukee the city, not the county, by its dot): with both shown, the counties' names
    // wait for the cities and go only where they're clear of them.
    d.countiesAfterCities = _look[kLayerCities].overlay && _look[kLayerCities].labels && !mapDetail().empty();
    return YES;
}

// The world: ocean, clipped to its outline; then land, lakes, rivers and borders on the plane. The two states it leaves saved (the
// area's bounds and the world's outline) are restored by endParts:.
- (void)drawBase:(MapDrawCtx &)d {
    MAP_INTERVAL("drawBase");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    CGContextRef ctx = d.ctx;
    // Views don't clip their drawing to their bounds by default from macOS 14 (clipsToBounds): zoomed in, the world would paint
    // over the controls above and the list below.
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, NSRectToCGRect(b));
    // The globe's turn (MapTurn.mm) has the background and the lit ocean drawn under its picture by its shader: they stay clear.
    if (!_drawingTurn) {
        setFill(ctx, pal.background);
        CGContextFillRect(ctx, NSRectToCGRect(b));
    }
    double ppu = d.ppu;
    if (!d.world) {  // no room yet, or no view to fit: nothing to draw
        CGContextRestoreGState(ctx);
        d.ctx = nullptr;
        return;
    }
    NSBezierPath *world = d.world;
    CGContextSaveGState(ctx);
    bool globe = d.globe;
    NSPoint middle = [self planeToView:0 y:0];
    double radius = 180 / M_PI * ppu;  // the globe's, in points
    if (globe && !_drawingTurn) {  // a thin glow of air round it (the turn's shader draws its own)
        NSGradient *air = [[NSGradient alloc] initWithColors:@[ rgb(pal.river, pal.dark ? 0.45 : 0.35), rgb(pal.river, 0) ]];
        [air drawFromCenter:middle radius:radius toCenter:middle radius:radius * 1.07 options:0];
    }
    [rgb(pal.ocean) setFill];
    if (!_drawingTurn) [world fill];
    [world addClip];
    if (globe && !_drawingTurn) {  // lit from the upper left (the turn's shader lights its own: it stays where the view puts it)
        NSColor *sea = rgb(pal.ocean);
        NSGradient *light = [[NSGradient alloc] initWithColors:@[ [sea blendedColorWithFraction:0.22 ofColor:NSColor.whiteColor], sea,
                                                                  [sea blendedColorWithFraction:0.3 ofColor:NSColor.blackColor] ]];
        [light drawFromCenter:NSMakePoint(middle.x - radius * 0.35, middle.y + radius * 0.35) radius:0 toCenter:middle radius:radius options:0];
    }
    double west = d.west, south = d.south, east = d.east, north = d.north;
    CGContextSaveGState(ctx);
    ViewTransform xf = [self viewTransform];  // the frame's: the view's, or the ground's own (MapPicture.mm)
    CGContextTranslateCTM(ctx, xf.midX - xf.cx * ppu, xf.midY - xf.cy * ppu);
    CGContextScaleCTM(ctx, ppu, ppu);
    if (_zoom >= kDetailZoom && !mapDetail().empty()) {
        // Zoomed in: the 1:10m detail, only the shapes in view (with a margin).
        double w = west - 1, s = south - 1, e = east + 1, n = north + 1, web = webZoom(_zoom);
        auto all = [](int) { return true; };
        MapCaches &caches = [self caches];  // the paths kept while the shapes in view stay the same
        auto draw = [&](adif::DetailLayer l, bool polygons, const std::function<bool(int)> &keep) {
            CGContextAddPath(ctx, keptDetailPath(caches, _pr, l, polygons, w, s, e, n, keep));
        };
        setFill(ctx, pal.land);
        CGPathRef land = keptDetailPath(caches, _pr, adif::DetailLayer::Land, true, w, s, e, n, all);
        CGContextAddPath(ctx, land);
        CGContextEOFillPath(ctx);
        if (!d.margin) [self drawRelief:ctx land:land];
        // Towns and cities, a little lighter than the land around them.
        CGContextSetFillColorWithColor(ctx,
            [rgb(pal.land) blendedColorWithFraction:pal.dark ? 0.14 : 0.18 ofColor:pal.dark ? NSColor.whiteColor : NSColor.grayColor].CGColor);
        draw(adif::DetailLayer::Urban, true, all);
        CGContextFillPath(ctx);
        setFill(ctx, pal.ocean);
        draw(adif::DetailLayer::Lakes, true, all);
        CGContextEOFillPath(ctx);
        setStroke(ctx, pal.river, 0.85);
        CGContextSetLineWidth(ctx, 1.0 / ppu);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        draw(adif::DetailLayer::Rivers, false, [&](int rank) { return rank <= (web < 6 ? 6 : 12); });
        CGContextStrokePath(ctx);
        CGFloat dash[] = {(CGFloat)(3 / ppu), (CGFloat)(2 / ppu)};
        CGContextSetLineDash(ctx, 0, dash, 2);
        setStroke(ctx, pal.border, 0.45);
        CGContextSetLineWidth(ctx, 0.6 / ppu);
        draw(adif::DetailLayer::States, false, [&](int rank) { return rank <= (web + 1.5) * 10; });
        CGContextStrokePath(ctx);
        CGContextSetLineDash(ctx, 0, nullptr, 0);
        setStroke(ctx, pal.border, 0.7);
        CGContextSetLineWidth(ctx, 1.0 / ppu);
        draw(adif::DetailLayer::Borders, false, all);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);
    } else {  // the 1:110m and 1:50m maps
        bool fine = _zoom >= 3;
        // The view's frames: projectedLayer's whole paths. A tile of the globe's turn's pictures: its own pieces, thinned to half its
        // texel and cut to the tile (turnBasePath), so it strokes the borders it shows and not every border of the world.
        std::vector<CGPathRef> cut;
        double x0, y0, x1, y1;
        xf.toPlane(NSMakePoint(NSMinX(b) - 4, NSMinY(b) - 4), &x0, &y0);
        xf.toPlane(NSMakePoint(NSMaxX(b) + 4, NSMaxY(b) + 4), &x1, &y1);
        auto base = [&](adif::MapLayer l, int rank) {
            if (!_drawingTurn) return projectedLayer(_pr, l, rank);
            cut.push_back(turnBasePath([self caches], _pr, l, rank, x0, y0, x1, y1));
            return (CGPathRef)cut.back();
        };
        setFill(ctx, pal.land);
        CGPathRef land = base(fine ? adif::MapLayer::Land50 : adif::MapLayer::Land110, 99);
        CGContextAddPath(ctx, land);
        CGContextEOFillPath(ctx);
        if (!d.margin) [self drawRelief:ctx land:land];
        setFill(ctx, pal.ocean);  // lakes: the ocean's colour; their islands stay land
        CGContextAddPath(ctx, base(fine ? adif::MapLayer::Lakes50 : adif::MapLayer::Lakes110, 99));
        CGContextEOFillPath(ctx);
        setStroke(ctx, pal.river, 0.85);
        CGContextSetLineWidth(ctx, (_zoom >= 8 ? 1.0 : 0.7) / ppu);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        CGContextAddPath(ctx, base(adif::MapLayer::Rivers50, _zoom < 2 ? 2 : _zoom < 4 ? 4 : 6));
        CGContextStrokePath(ctx);
        if (_zoom >= 2.5) {  // states and provinces: US, Canada, Australia, Russia...
            CGFloat dash[] = {(CGFloat)(3 / ppu), (CGFloat)(2 / ppu)};
            CGContextSetLineDash(ctx, 0, dash, 2);
            setStroke(ctx, pal.border, 0.4);
            CGContextSetLineWidth(ctx, 0.5 / ppu);
            CGContextAddPath(ctx, base(adif::MapLayer::States50, 99));
            CGContextStrokePath(ctx);
            CGContextSetLineDash(ctx, 0, nullptr, 0);
        }
        setStroke(ctx, pal.border, _zoom >= 2 ? 0.6 : 0.35);
        CGContextSetLineWidth(ctx, (_zoom >= 4 ? 0.9 : 0.6) / ppu);
        CGContextAddPath(ctx, base(adif::MapLayer::Borders50, 99));
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);
        for (CGPathRef p : cut) CGPathRelease(p);
    }
    if (globe && !_drawingTurn) {  // the edge turns away into shadow, so the globe looks round (the turn's shader shades its own)
        NSGradient *edge = [[NSGradient alloc] initWithColors:@[ [NSColor colorWithCalibratedWhite:0 alpha:0],
                                                                 [NSColor colorWithCalibratedWhite:0 alpha:pal.dark ? 0.38 : 0.18] ]];
        [edge drawFromCenter:middle radius:radius * 0.72 toCenter:middle radius:radius options:0];
    }
}

// Maidenhead fields (20 x 10 degrees), and squares (2 x 1) when they are big enough to see.
- (void)drawGridLines:(MapDrawCtx &)d {
    MAP_INTERVAL("drawGridLines");
    CGFloat ink = d.ink;
    bool curved = d.curved;
    double west = d.west, south = d.south, east = d.east, north = d.north;
    double squareW = d.squareW;
    if (_look[kLayerSquares].overlay) {
        NSBezierPath *grid = [NSBezierPath bezierPath];
        double step = curved ? 2 : 180;
        for (int lon = -180; lon <= 180; lon += 20) {
            std::vector<std::pair<double, double>> line;
            for (double lat = -90; lat <= 90 + 1e-9; lat += step) line.emplace_back(lon, lat);
            [grid appendBezierPath:[self viewPath:line close:NO wraps:NO]];
        }
        for (int lat = -90; lat <= 90; lat += 10) {
            std::vector<std::pair<double, double>> line;
            for (double lon = -180; lon <= 180 + 1e-9; lon += curved ? 2 : 360) line.emplace_back(lon, lat);
            [grid appendBezierPath:[self viewPath:line close:NO wraps:NO]];
        }
        grid.lineWidth = 0.6;
        [[NSColor colorWithCalibratedWhite:ink alpha:0.18 * d.ref] setStroke];
        [grid stroke];
        if (squareW >= 12) {
            NSBezierPath *fineGrid = [NSBezierPath bezierPath];
            for (double lon = std::floor(west / 2) * 2; lon <= east; lon += 2) {
                std::vector<std::pair<double, double>> line;
                for (double lat = south; lat <= north + 1e-9; lat += curved ? 0.5 : north - south) line.emplace_back(lon, lat);
                [fineGrid appendBezierPath:[self viewPath:line close:NO wraps:NO]];
            }
            for (double lat = std::floor(south); lat <= north; lat += 1) {
                std::vector<std::pair<double, double>> line;
                for (double lon = west; lon <= east + 1e-9; lon += curved ? 1 : east - west) line.emplace_back(lon, lat);
                [fineGrid appendBezierPath:[self viewPath:line close:NO wraps:NO]];
            }
            fineGrid.lineWidth = 0.4;
            [[NSColor colorWithCalibratedWhite:ink alpha:0.08 * d.ref] setStroke];
            [fineGrid stroke];
        }
    }
}

#pragma mark - The worked land and the shapes kept

// DXCC: each worked entity's own land, shaded (Alaska and Hawaii apart from the United
// States, Sardinia from Italy: adif::dxccRings). One with no land at this scale, or whose
// land is too small on screen to see, is a dot instead (drawDxccDots, in the markers layer).
- (void)drawDxccLand:(MapDrawCtx &)d {
    MAP_INTERVAL("drawDxccLand");
    NSRect b = d.b;
    if (!_litOnly) _entityDot.assign(_entities.size(), true);  // what hover's and the selection's layers read: the map layer's
    if (_look[kLayerCountries].show) {
        const OverlayCache &land = overlay(adif::Overlay::Subunits);
        auto ring = [&](const adif::RingRef &ref) {
            return ref.area < land.areas.size() && ref.ring < land.areas[ref.area].rings.size() ? &land.areas[ref.area].rings[ref.ring] : nullptr;
        };
        // Each ring on the plane, kept for the projection. An entity's region's bounds are its rings' boxes in the view, so a speck
        // and a region out of view are known before its path is made.
        KeptOnPlane<uint64_t> &kept = [self caches].land;
        kept.use(_pr);
        auto id = [](const adif::RingRef &ref) { return (uint64_t)ref.area << 32 | (uint64_t)ref.ring; };
        bool missing = false;
        for (const ADIFMapEntity &e : _entities)
            for (const adif::RingRef &ref : e.land) missing = missing || (ring(ref) && !kept.shapes.count(id(ref)));
        if (missing) {
            MAP_INTERVAL("landProjected");
            for (const ADIFMapEntity &e : _entities)
                for (const adif::RingRef &ref : e.land)
                    if (const auto *pts = ring(ref))
                        if (auto [it, fresh] = kept.shapes.try_emplace(id(ref)); fresh)
                            it->second.add(thinnedPieces(adif::projectShape(_pr, *pts, true, false), [self caches].thin));
        }
        ViewTransform xf = [self viewTransform];
        for (size_t i = 0; i < _entities.size(); ++i) {
            const ADIFMapEntity &e = _entities[i];
            if (e.land.empty()) continue;
            bool lit = [self lit:ADIFMapHit::Dxcc index:i];
            if (_litOnly && !lit) continue;
            PlaneShape box;  // the region's points' box on the plane
            for (const adif::RingRef &ref : e.land)
                if (ring(ref))
                    if (const PlaneShape &s = kept.shapes.find(id(ref))->second; s.hasPoints) {
                        if (!box.hasPoints) box.minX = s.minX, box.maxX = s.maxX, box.minY = s.minY, box.maxY = s.maxY, box.hasPoints = true;
                        box.minX = std::min(box.minX, s.minX), box.maxX = std::max(box.maxX, s.maxX);
                        box.minY = std::min(box.minY, s.minY), box.maxY = std::max(box.maxY, s.maxY);
                    }
            if (!box.hasPoints) continue;  // behind the globe
            NSRect r = box.boundsIn(xf);
            if (std::max(r.size.width, r.size.height) < 9) continue;  // a speck: the dot shows it
            if (!_litOnly) _entityDot[i] = false;
            if (!NSIntersectsRect(r, b)) continue;
            NSBezierPath *region = [NSBezierPath bezierPath];
            // A tile of the globe's turn's pictures (MapTurn.mm): only the rings that reach it (an entity's islands each moved, cut
            // and appended at every tile took 30 to 110 ms a tile at 0.25x, measured). A ring away from the tile changes nothing in
            // it: its box holds none of the tile's points, so neither their even-odd count.
            NSRect reach = NSInsetRect(b, -4, -4);
            for (const adif::RingRef &ref : e.land) {
                if (!ring(ref)) continue;
                const PlaneShape &s = kept.shapes.find(id(ref))->second;
                if (!_drawingTurn || (s.hasPoints && boxesMeet(s.boundsIn(xf), reach))) [self appendPieces:s.pieces to:region transform:xf];
            }
            if (_drawingTurn && region.isEmpty) continue;
            NSColor *c = [self colorFor:_entityAgg[i] entity:YES];
            if (_litOnly) {  // picked out over the layer's own: its outline
                region.lineWidth = 2;
                region.lineJoinStyle = NSLineJoinStyleRound;
                [[c colorWithAlphaComponent:0.95] setStroke];
                [region stroke];
                continue;
            }
            region.windingRule = NSWindingRuleEvenOdd;  // a country inside another (Lesotho) stays out
            static const CGFloat kShade[] = {0.25, 0.42, 0.6};
            [[c colorWithAlphaComponent:lit ? 0.62 : kShade[std::clamp(_look.areaShade, 0, 2)]] setFill];
            [region fill];
            if (_look.hatch && !_entityAgg[i].confirmed) [self hatch:region within:_drawingTurn ? r : region.bounds];
            region.lineWidth = lit ? 2 : 1;
            region.lineJoinStyle = NSLineJoinStyleRound;
            [[c colorWithAlphaComponent:0.95] setStroke];
            [region stroke];
        }
    }
}

// In the parts' order (drawDxccLand's rings, drawWorkedAreas' regions, drawOverlays' outlines). A part projects them all at once
// when one is missing: on the heavy layers over a second for a projection the view hasn't drawn (the globe's turn's pictures,
// MapTurn.mm, which call this first, a few at a time).
- (BOOL)keepShapesUntil:(double)deadline {
    MapCaches &caches = [self caches];
    auto late = [&] { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9 >= deadline; };
    if (_look[kLayerCountries].show) {
        const OverlayCache &land = overlay(adif::Overlay::Subunits);
        KeptOnPlane<uint64_t> &kept = caches.land;
        kept.use(_pr);
        for (const ADIFMapEntity &e : _entities)
            for (const adif::RingRef &ref : e.land) {
                if (ref.area >= land.areas.size() || ref.ring >= land.areas[ref.area].rings.size()) continue;
                auto [it, fresh] = kept.shapes.try_emplace((uint64_t)ref.area << 32 | (uint64_t)ref.ring);
                if (!fresh) continue;
                it->second.add(thinnedPieces(adif::projectShape(_pr, land.areas[ref.area].rings[ref.ring], true, false), caches.thin));
                if (late()) return NO;
            }
    }
    KeptOnPlane<uint64_t> &areas = caches.areas;
    areas.use(_pr);
    for (MapLayerId l : {kLayerCq, kLayerItu, kLayerStates, kLayerCounties}) {
        if (!_look[l].show) continue;
        const adif::AreaIndex &index = adif::areaIndex(layerOverlay(l));
        for (const auto &[name, qsos] : _areaQsos[l])
            if (size_t i = index.byName(name); i != adif::AreaIndex::npos)
                if (auto [it, fresh] = areas.shapes.try_emplace((uint64_t)layerOverlay(l) << 32 | (uint64_t)i); fresh) {
                    for (const auto &ring : index.area(i).rings)
                        it->second.add(thinnedPieces(adif::projectShape(_pr, ring, true, false), caches.thin));
                    if (late()) return NO;
                }
    }
    // The base map's layers as drawBase draws them at this zoom (a turn's picture's own: turnBasePath).
    if (_drawingTurn && !(_zoom >= kDetailZoom && !mapDetail().empty())) {
        bool fine = _zoom >= 3;
        std::vector<std::pair<adif::MapLayer, int>> base = {{fine ? adif::MapLayer::Land50 : adif::MapLayer::Land110, 99},
                                                           {fine ? adif::MapLayer::Lakes50 : adif::MapLayer::Lakes110, 99},
                                                           {adif::MapLayer::Rivers50, _zoom < 2 ? 2 : _zoom < 4 ? 4 : 6},
                                                           {adif::MapLayer::Borders50, 99}};
        if (_zoom >= 2.5) base.emplace_back(adif::MapLayer::States50, 99);
        for (const auto &[l, rank] : base)
            if (!keepTurnBase(caches, _pr, l, rank, deadline)) return NO;
    }
    caches.outlines.use(_pr);
    for (adif::Overlay o : {adif::Overlay::Countries, adif::Overlay::UsStates, adif::Overlay::ItuZones,
                            adif::Overlay::CqZones, adif::Overlay::UsCounties}) {
        if (![self outlines:o]) continue;
        for (const adif::OverlayArea &a : overlay(o).areas) {
            bool kept = caches.outlines.shapes.count((uint64_t)(uintptr_t)&a) > 0;
            [self outlineShape:a];
            if (!kept && late()) return NO;
        }
    }
    return YES;
}

// Each region and area counts whole (its fill and outline), as a piece of the globe's turn's pictures (MapTurn.mm) would draw it;
// from the shapes kept (keepShapesUntil: first).
- (size_t)turnedItemsIn:(NSRect)area transform:(const mapview::ViewTransform &)xf {
    MapCaches &caches = [self caches];
    size_t n = 0;
    if (_look[kLayerCountries].show)
        for (const ADIFMapEntity &e : _entities)
            for (const adif::RingRef &ref : e.land)
                if (auto it = caches.land.shapes.find((uint64_t)ref.area << 32 | (uint64_t)ref.ring); it != caches.land.shapes.end())
                    if (it->second.hasPoints && boxesMeet(it->second.boundsIn(xf), area)) {
                        ++n;
                        break;
                    }
    for (MapLayerId l : {kLayerCq, kLayerItu, kLayerStates, kLayerCounties}) {
        if (!_look[l].show) continue;
        const adif::AreaIndex &index = adif::areaIndex(layerOverlay(l));
        for (const auto &[name, qsos] : _areaQsos[l])
            if (size_t i = index.byName(name); i != adif::AreaIndex::npos)
                if (auto it = caches.areas.shapes.find((uint64_t)layerOverlay(l) << 32 | (uint64_t)i); it != caches.areas.shapes.end())
                    n += it->second.hasPoints && boxesMeet(it->second.boundsIn(xf), area);
    }
    return n;
}

#pragma mark - The overlays, IOTA and the cities

// The counties' from 2.5x: further out the whole world would be a grey mesh.
- (BOOL)outlines:(adif::Overlay)o {
    switch (o) {
        case adif::Overlay::Countries: return _look[kLayerCountries].overlay;
        case adif::Overlay::UsStates: return _look[kLayerStates].overlay;
        case adif::Overlay::ItuZones: return _look[kLayerItu].overlay;
        case adif::Overlay::CqZones: return _look[kLayerCq].overlay;
        case adif::Overlay::UsCounties: return _look[kLayerCounties].overlay && _zoom >= 2.5;
        default: return NO;
    }
}

// Overlays: countries, US states, ITU zones, CQ zones and (from 2.5x) US counties, outlined, each
// named (when its Labels box is ticked) where its name fits inside it on screen.
- (void)drawOverlays:(MapDrawCtx &)d {
    MAP_INTERVAL("drawOverlays");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    struct OverlayStyle {
        bool on, names;
        adif::Overlay which;
        NSColor *color;
        CGFloat width, labelSize, minPixels;
    };
    const OverlayStyle overlayStyles[] = {
        {(bool)[self outlines:adif::Overlay::Countries], _look[kLayerCountries].labels, adif::Overlay::Countries,
         [NSColor colorWithCalibratedWhite:ink alpha:0.6], 0.8, 10, 24},
        {(bool)[self outlines:adif::Overlay::UsStates], _look[kLayerStates].labels, adif::Overlay::UsStates,
         [NSColor colorWithCalibratedWhite:ink alpha:0.5], 0.7, 10, 26},
        {(bool)[self outlines:adif::Overlay::ItuZones], _look[kLayerItu].labels, adif::Overlay::ItuZones,
         pal.dark ? rgb(0x4FC3F7, 0.75) : rgb(0x0277BD, 0.8), 1.0, 12, 30},
        {(bool)[self outlines:adif::Overlay::CqZones], _look[kLayerCq].labels, adif::Overlay::CqZones,
         pal.dark ? rgb(0xFFB74D, 0.8) : rgb(0xE65100, 0.8), 1.4, 14, 30},
        // US counties from 2.5x (outlines:).
        {(bool)[self outlines:adif::Overlay::UsCounties], _look[kLayerCounties].labels, adif::Overlay::UsCounties,
         [NSColor colorWithCalibratedWhite:ink alpha:0.38], 0.5, 9, 34},
    };
    // City names come before county names (Milwaukee the city, not the county, by its dot): with
    // both shown, the counties' names wait for the cities and go only where they're clear of them.
    d.countiesAfterCities = _look[kLayerCities].overlay && _look[kLayerCities].labels && !mapDetail().empty();
    MapCaches &caches = [self caches];
    ViewTransform xf = [self viewTransform];
    // The names' texts and sizes, kept for the text size (the overlays' names are their own data, not translated).
    if (caches.overlayNamesFor != _look.textScale) caches.overlayNames.clear(), caches.overlayNamesFor = _look.textScale;
    for (const OverlayStyle &os : overlayStyles) {
        if (!os.on) continue;
        // Collecting the counties' names for the cities (MapDrawCtx::collectOnly): only their style's names, drawn by drawCities.
        if (d.collectOnly && !(os.which == adif::Overlay::UsCounties && os.names && d.countiesAfterCities)) continue;
        const OverlayCache &oc = overlay(os.which);
        // Each area's outline on the plane, kept for the projection (outlineShape). All of them go into the one path, out of view
        // too: leaving those out changes CoreGraphics' sums for the stroke, a pixel or two by one level (measured).
        if (!d.collectOnly) {
            caches.outlines.use(_pr);
            auto outlineKept = [&](const adif::OverlayArea &a) { return caches.outlines.shapes.count((uint64_t)(uintptr_t)&a) > 0; };
            if (!std::all_of(oc.areas.begin(), oc.areas.end(), outlineKept)) {
                MAP_INTERVAL("outlinesProjected");
                for (const adif::OverlayArea &a : oc.areas) [self outlineShape:a];
            }
            NSBezierPath *lines = [NSBezierPath bezierPath];
            // A tile of the globe's turn's pictures (MapTurn.mm): only the outlines that reach it (each cut to it: cutPieces), which it
            // shows within a level of the whole path's stroke (its picture is resampled for each step, never compared).
            NSRect reach = NSInsetRect(b, -2 * os.width, -2 * os.width);
            for (const adif::OverlayArea &a : oc.areas)
                if (const PlaneShape &shape = [self outlineShape:a]; !_drawingTurn || boxesMeet(shape.boundsIn(xf), reach))
                    [self appendPieces:shape.pieces to:lines transform:xf];
            lines.lineWidth = os.width;
            lines.lineJoinStyle = NSLineJoinStyleRound;
            [[os.color colorWithAlphaComponent:os.color.alphaComponent * d.ref] setStroke];
            [lines stroke];
        }
        if (!os.names) continue;
        NSDictionary *attrs = @{NSFontAttributeName : [NSFont systemFontOfSize:os.labelSize * _look.textScale weight:NSFontWeightSemibold],
                                NSForegroundColorAttributeName : [os.color colorWithAlphaComponent:0.95 * std::max(d.ref, (CGFloat)0.55)]};
        auto nameId = [&](size_t i) { return (uint64_t)os.which << 32 | (uint64_t)i; };
        std::vector<std::pair<size_t, NSPoint>> near;  // the areas whose name's place is in view, in order
        bool unmeasured = false;
        for (size_t i = 0; i < oc.areas.size(); ++i) {
            NSPoint p = [self viewPointForLon:oc.areas[i].labelLon lat:oc.areas[i].labelLat];
            if (!NSPointInRect(p, NSInsetRect(b, -20, -10))) continue;
            near.emplace_back(i, p);
            unmeasured = unmeasured || !caches.overlayNames.count(nameId(i));
        }
        if (unmeasured) {
            MAP_INTERVAL("overlayNamesMeasured");
            for (const auto &[i, p] : near)
                if (auto [it, fresh] = caches.overlayNames.try_emplace(nameId(i)); fresh) {
                    // A county is named "WI,Dane" (as CNTY writes it); its label is the name.
                    const std::string &full = oc.areas[i].name;
                    it->second.text = ADIFString(os.which == adif::Overlay::UsCounties ? full.substr(full.find(',') + 1) : full);
                    it->second.size = [it->second.text sizeWithAttributes:attrs];
                }
        }
        for (const auto &[i, p] : near) {
            const adif::OverlayArea &a = oc.areas[i];
            double wide = [self pixelsForLon:a.labelLon lat:a.labelLat span:std::min(oc.span[i].first, 60.0)];
            const OverlayName &kept = caches.overlayNames.find(nameId(i))->second;
            NSString *name = kept.text;
            NSSize sz = kept.size;
            if (wide < std::max((double)os.minPixels, sz.width + 6)) continue;  // too small on screen for its name
            NSRect r = NSMakeRect(p.x - sz.width / 2, p.y - sz.height / 2, sz.width, sz.height);
            if (os.which == adif::Overlay::UsCounties && d.countiesAfterCities) {
                d.countyNames.emplace_back(name, r);
                d.countyAttrs = attrs;
                continue;
            }
            if (!d.collectOnly) [name drawAtPoint:r.origin withAttributes:attrs];
        }
    }
}

// IOTA: IOTA's island groups (downloaded in Settings, Reference Data), each the box of longitude and latitude
// IOTA gives it. Show: the groups in the log, filled (more strongly when confirmed). Overlay: the
// rest, dashed. Each named by its reference where there's room, the log's groups first, and with
// its name too where the box is wide enough.
- (void)drawIota:(MapDrawCtx &)d {
    MAP_INTERVAL("drawIota");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    double south = d.south, north = d.north;
    bool showWorked = _look[kLayerIota].show, showOthers = _look[kLayerIota].overlay;
    if (showWorked || showOthers) {
        const std::vector<adif::IotaGroup> &groups = ADIFIotaGroups();
        NSColor *tint = pal.dark ? rgb(0x4DD0E1) : rgb(0x00838F);
        NSBezierPath *unworked = [NSBezierPath bezierPath];
        std::vector<std::pair<size_t, NSRect>> shown;  // group, where its name goes (its larger box in view): worked first
        size_t worked = 0;
        for (size_t i = 0; i < groups.size(); ++i) {
            const adif::IotaGroup &g = groups[i];
            if (g.north < south || g.south > north) continue;
            auto it = _iotaQsos.find(g.ref);
            if (!(it == _iotaQsos.end() ? showOthers : showWorked)) continue;
            bool lit = [self lit:ADIFMapHit::Iota index:i];
            if (_litOnly && (!lit || it == _iotaQsos.end())) continue;  // only a group of the log's is picked out
            NSBezierPath *box = [NSBezierPath bezierPath];
            NSRect named = NSZeroRect;  // across the 180th meridian a group is two boxes, at the map's two edges
            for (const std::array<double, 4> &piece : adif::iotaBoxes(g)) {
                NSBezierPath *p = [self iotaBoxPath:piece];
                if (p.isEmpty) continue;
                [box appendBezierPath:p];
                NSRect r = NSIntersectionRect(p.bounds, b);
                if (r.size.width * r.size.height > named.size.width * named.size.height) named = r;
            }
            if (NSIsEmptyRect(named)) continue;
            if (it == _iotaQsos.end()) {
                [unworked appendBezierPath:box];
                shown.emplace_back(i, named);
                continue;
            }
            if (_litOnly) {  // picked out over the layer's own: its outline
                box.lineWidth = 2;
                [[tint colorWithAlphaComponent:0.95] setStroke];
                [box stroke];
                continue;
            }
            bool confirmed = false;
            for (size_t qi : it->second) confirmed |= _data.qsos[qi].confirmed;
            [[tint colorWithAlphaComponent:(confirmed ? 0.42 : 0.22) + (lit ? 0.15 : 0)] setFill];
            [box fill];
            box.lineWidth = lit ? 2 : 1.2;
            [[tint colorWithAlphaComponent:0.95] setStroke];
            [box stroke];
            shown.insert(shown.begin() + (long)worked++, {i, named});
        }
        if (_litOnly) return;
        unworked.lineWidth = 0.8;
        CGFloat dash[] = {4, 3};
        [unworked setLineDash:dash count:2 phase:0];
        [[tint colorWithAlphaComponent:0.75] setStroke];
        [unworked stroke];
        if (_look[kLayerIota].labels) {
            NSShadow *halo = [[NSShadow alloc] init];
            halo.shadowColor = [NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.9];
            halo.shadowBlurRadius = 2;
            NSDictionary *attrs = @{NSFontAttributeName : [NSFont systemFontOfSize:10 * _look.textScale weight:NSFontWeightSemibold],
                                    NSForegroundColorAttributeName : [tint colorWithAlphaComponent:0.95], NSShadowAttributeName : halo};
            std::vector<NSRect> taken;
            for (size_t k = 0; k < shown.size(); ++k) {
                const adif::IotaGroup &g = groups[shown[k].first];
                NSRect box = shown[k].second;
                NSString *ref = ADIFString(g.ref), *full = ADIFString(g.ref + " " + g.name);
                NSSize sz = [full sizeWithAttributes:attrs];
                NSString *text = sz.width + 6 <= box.size.width ? full : ref;
                sz = [text sizeWithAttributes:attrs];
                if (k >= worked && sz.width + 6 > box.size.width) continue;  // an unworked group too small on screen for its name
                NSRect r = NSMakeRect(NSMidX(box) - sz.width / 2, NSMidY(box) - sz.height / 2, sz.width, sz.height);
                bool clear = true;
                for (const NSRect &t : taken) clear &= !NSIntersectsRect(NSInsetRect(t, -3, -1), r);
                if (!clear) continue;
                [text drawAtPoint:r.origin withAttributes:attrs];
                taken.push_back(r);
            }
        }
    }
}

// Cities: Natural Earth's 7,300, more as you zoom in (each from its own zoom), the most
// populous first, some 800 at most in view, each name only where it doesn't run into another.
- (void)drawCities:(MapDrawCtx &)d {
    MAP_INTERVAL("drawCities");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    double south = d.south, north = d.north;
    if (_look[kLayerCities].overlay && !mapDetail().empty()) {
        double web = webZoom(_zoom);
        NSShadow *halo = [[NSShadow alloc] init];
        halo.shadowColor = [NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.9];
        halo.shadowBlurRadius = 2.5;
        NSDictionary *attrs = @{NSFontAttributeName : [NSFont systemFontOfSize:10.5 * _look.textScale weight:NSFontWeightMedium],
                                NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:ink alpha:0.92], NSShadowAttributeName : halo};
        size_t shown = 0;
        for (const adif::DetailCity &c : mapDetail().cities()) {
            if (c.minZoom > web + 0.5 || c.lat < south - 1 || c.lat > north + 1) continue;
            NSPoint p = [self viewPointForLon:c.lon lat:c.lat];
            if (!NSPointInRect(p, NSInsetRect(b, -4, -4))) continue;
            NSRect dotRect = NSMakeRect(p.x - 2.2, p.y - 2.2, 4.4, 4.4);
            if (!d.collectOnly) {
                NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:dotRect];
                [[NSColor colorWithCalibratedWhite:ink alpha:0.9] setFill];
                [dot fill];
                [[NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.8] setStroke];
                dot.lineWidth = 0.8;
                [dot stroke];
            }
            if (_look[kLayerCities].labels) {
                NSString *name = ADIFString(c.name);
                NSSize sz = [name sizeWithAttributes:attrs];
                NSRect r = NSMakeRect(p.x + 4, p.y - sz.height / 2, sz.width, sz.height);
                bool clear = true;
                for (const NSRect &t : d.taken) clear &= !NSIntersectsRect(NSInsetRect(t, -2, -1), r);
                if (clear) {
                    if (!d.collectOnly) [name drawAtPoint:r.origin withAttributes:attrs];
                    d.taken.push_back(r);
                }
            }
            if (d.countiesAfterCities) d.taken.push_back(dotRect);
            if (++shown > 800) break;
        }
    }
    if (d.collectOnly) return;  // the cities' places only (MapDrawCtx::collectOnly)
    for (const auto &[name, r] : d.countyNames) {
        bool clear = true;
        for (const NSRect &t : d.taken) clear &= !NSIntersectsRect(NSInsetRect(t, -2, -1), r);
        if (clear) [name drawAtPoint:r.origin withAttributes:d.countyAttrs];
    }
}

#pragma mark - The lines to contacts

// The arch rises with the distance and leans to one side (see drawLines); the lines to the spots and the chosen one's path arch the
// same way. `middle` is the middle of the longest piece shown, where a label goes.
- (NSBezierPath *)archedViewPathFromLat:(double)lat1 lon:(double)lon1 toLat:(double)lat2 lon:(double)lon2 middle:(NSPoint *)middle {
    double arc = adif::greatCircleKm(lat1, lon1, lat2, lon2) / 6371.0;  // radians
    NSBezierPath *path = [NSBezierPath bezierPath];
    if (middle) *middle = NSMakePoint(NAN, NAN);
    size_t longest = 0;
    for (const adif::ShapePiece &piece : adif::projectSpace(_pr, adif::archedPath(lat1, lon1, lat2, lon2, std::min(0.28, 0.2 * arc), 30, 2))) {
        for (size_t k = 0; k < piece.pts.size(); ++k) {
            NSPoint v = [self planeToView:piece.pts[k].first y:piece.pts[k].second];
            if (k == 0) [path moveToPoint:v];
            else [path lineToPoint:v];
        }
        if (middle && piece.pts.size() > longest) {
            longest = piece.pts.size();
            const auto &m = piece.pts[longest / 2];
            *middle = [self planeToView:m.first y:m.second];
        }
    }
    return path;
}

// Lines to contacts: from your station (the QSO's MY_GRIDSQUARE, else home) to the contact
// (its LAT and LON, else its GRIDSQUARE, else its DXCC entity's centre), along great
// circles; each pair once, coloured as the map colours. On the globe they can arch over
// it: an arch rises with the distance and leans to one side, so it reads as an arch from
// above your station too, where a great circle is a straight line. Arches show past the
// globe's edge, so they are drawn outside the world's clip.
- (void)drawLines:(MapDrawCtx &)d {
    MAP_INTERVAL("drawLines");
    CGContextRef ctx = d.ctx;
    bool globe = d.globe;
    bool arched = globe && _look.arcs;
    if (_look.paths && arched) CGContextRestoreGState(ctx);
    // The lines' ends and colours, kept until the log, home or the colours change (KeptLines in MapCaches.h).
    KeptLines &kept = [self caches].lines;
    decltype(kept.key) key{_dataGeneration, _hasHome, _homeLat, _homeLon, _look.colorBy, _look.palette, _qsosPerBandGeneration};
    if (_look.paths && (!kept.made || kept.key != key)) {
        MAP_INTERVAL("linesMade");
        kept = KeptLines();
        kept.key = key, kept.made = true;
        std::map<size_t, size_t> entityOf, squareOf, contactOf;  // QSO -> entity, square, contact
        for (size_t e = 0; e < _entities.size(); ++e)
            for (size_t qi : _entities[e].qsos) entityOf[qi] = e;
        for (size_t c = 0; c < _contacts.size(); ++c)
            for (size_t qi : _contacts[c].qsos) contactOf[qi] = c;
        for (size_t s = 0; s < _data.squares.size(); ++s)
            for (size_t qi : _data.squares[s].qsoIndex) squareOf.emplace(qi, s);
        std::set<std::tuple<long, long, long, long>> drawn;
        for (size_t qi = 0; qi < _data.qsos.size(); ++qi) {
            const adif::MapQso &q = _data.qsos[qi];
            double flat = _homeLat, flon = _homeLon, tlat = 0, tlon = 0;
            if (q.myGrid.size() >= 4 && !adif::isPlaceholderGrid(q.myGrid)) {
                if (!adif::gridToLatLon(q.myGrid, &flat, &flon)) continue;
            } else if (!_hasHome) {
                continue;
            }
            if (q.located) {
                tlat = q.lat, tlon = q.lon;
            } else if (adif::isPlaceholderGrid(q.grid) || !adif::gridToLatLon(q.grid, &tlat, &tlon)) {
                auto e = entityOf.find(qi);
                if (e == entityOf.end()) continue;
                tlat = _entities[e->second].lat, tlon = _entities[e->second].lon;
            }
            if (!drawn.insert({std::lround(flat * 100), std::lround(flon * 100), std::lround(tlat * 100), std::lround(tlon * 100)}).second) continue;
            // The line takes the colour of the marker at its far end: the contact's pin, else its
            // square, else its entity's dot.
            NSColor *colour = nil;
            if (auto c = contactOf.find(qi); q.located && c != contactOf.end()) colour = [self colorFor:_contactAgg[c->second] entity:NO];
            else if (auto sq = squareOf.find(qi); sq != squareOf.end()) colour = [self colorFor:_squareAgg[sq->second] entity:NO];
            else if (auto e = entityOf.find(qi); e != entityOf.end()) colour = [self colorFor:_entityAgg[e->second] entity:YES];
            else colour = [self colorFor:[self aggregate:{qi}] entity:NO];
            kept.lines.push_back({flat, flon, tlat, tlon, colour});
        }
    }
    if (_look.paths) {
        static const CGFloat kStrength[] = {0.35, 0.65, 0.95};
        CGFloat strength = kStrength[std::clamp(_look.lineOpacity, 0, 2)];
        if (kept.strokeStrength != strength) {
            for (KeptLine &l : kept.lines) l.stroke = [l.colour colorWithAlphaComponent:strength];
            kept.strokeStrength = strength;
        }
        auto stroke = [&](NSBezierPath *path, NSColor *colour) {
            [self styleLine:path];
            path.lineJoinStyle = NSLineJoinStyleRound;
            [colour setStroke];
            [path stroke];
        };
        if (globe) {  // every turn changes them: made each frame
            for (const KeptLine &l : kept.lines)
                stroke(arched ? [self archedViewPathFromLat:l.fromLat lon:l.fromLon toLat:l.toLat lon:l.toLon middle:nil]
                              : [self viewPath:adif::greatCirclePath(l.fromLat, l.fromLon, l.toLat, l.toLon, 3) close:NO wraps:YES],
                       l.stroke);
        } else {
            // On a flat map each great circle on the plane, kept for the projection; one whose stroke can't reach the view isn't made.
            if (ProjectionKey pk = projectionKey(_pr); !kept.projected || kept.projectedFor != pk) {
                MAP_INTERVAL("linesProjected");
                kept.shapes.assign(kept.lines.size(), PlaneShape());
                for (size_t k = 0; k < kept.lines.size(); ++k) {
                    const KeptLine &l = kept.lines[k];
                    kept.shapes[k].add(adif::projectShape(_pr, adif::greatCirclePath(l.fromLat, l.fromLon, l.toLat, l.toLon, 3), false, true));
                }
                kept.projectedFor = pk, kept.projected = true;
            }
            ViewTransform xf = [self viewTransform];
            NSRect reach = NSInsetRect(d.b, -4, -4);  // the widest line's half and its edge's smoothing, and to spare
            for (size_t k = 0; k < kept.lines.size(); ++k) {
                const PlaneShape &shape = kept.shapes[k];
                if (!shape.hasPoints || !boxesMeet(shape.boundsIn(xf), reach)) continue;
                NSBezierPath *path = [NSBezierPath bezierPath];
                [self appendPieces:shape.pieces to:path transform:xf];
                stroke(path, kept.lines[k].stroke);
            }
        }
    }
    if (_look.paths && arched) {  // back inside the world for the rest
        CGContextSaveGState(ctx);
        [d.world addClip];
    }
}

#pragma mark - The markers

// Worked squares.
- (void)drawSquares:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSquares");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    if (_look[kLayerSquares].show) {
        CGFloat alpha = _look.fill == 1 ? 0.45 : 0.85;
        // Each square's outline on the plane, kept for the projection by its grid; out of view, its path isn't made.
        KeptOnPlane<std::string> &kept = [self caches].squares;
        kept.use(_pr);
        if (std::any_of(_data.squares.begin(), _data.squares.end(), [&](const adif::MapSquare &sq) { return !kept.shapes.count(sq.grid); })) {
            MAP_INTERVAL("squaresProjected");
            for (const adif::MapSquare &sq : _data.squares)
                if (auto [it, fresh] = kept.shapes.try_emplace(sq.grid); fresh) {
                    std::vector<std::pair<double, double>> pts;
                    if ([self squareOutline:sq.grid points:&pts]) it->second.add(adif::projectShape(_pr, pts, true, false));
                }
        }
        ViewTransform xf = [self viewTransform];
        for (size_t i = 0; i < _data.squares.size(); ++i) {
            const PlaneShape &shape = kept.shapes.find(_data.squares[i].grid)->second;
            if (!shape.hasPoints) continue;  // not a square, or behind the globe
            NSRect r = shape.boundsIn(xf);
            if (!NSIntersectsRect(NSInsetRect(r, -2, -2), b)) continue;
            NSBezierPath *cell = [NSBezierPath bezierPath];
            [self appendPieces:shape.pieces to:cell transform:xf];
            NSColor *c = [self colorFor:_squareAgg[i] entity:NO];
            if (r.size.width < 2) {  // the whole world: at least a dot
                [[c colorWithAlphaComponent:alpha] setFill];
                NSRectFill(NSMakeRect(NSMidX(r) - 1, NSMidY(r) - 1, 2, 2));
            } else if (_look.fill == 2) {
                cell.lineWidth = 1.5;
                [c setStroke];
                [cell stroke];
            } else {
                [[c colorWithAlphaComponent:alpha] setFill];
                [cell fill];
                if (_look.hatch && !_squareAgg[i].confirmed) [self hatch:cell within:cell.bounds];
                // A light edge where the fill alone doesn't stand out: a dark square (60m's navy) on a dark map, and by Night every
                // square (Night's fills mostly under 2:1 against its land; the edge 4:1).
                if (lightEdge(c, pal)) {
                    cell.lineWidth = 1;
                    [[NSColor colorWithCalibratedWhite:1 alpha:pal.night ? kNightEdge : 0.5] setStroke];
                    [cell stroke];
                }
            }
        }
    }
}

// Field and square names, once there is room for them.
- (void)drawGridLabels:(MapDrawCtx &)d {
    MAP_INTERVAL("drawGridLabels");
    NSRect b = d.b;
    bool curved = d.curved;
    double west = d.west, south = d.south, east = d.east, north = d.north;
    double squareW = d.squareW;
    double fieldW = d.fieldW;
    if (_look[kLayerSquares].overlay && _look[kLayerSquares].labels) {
        if (fieldW >= 44 && squareW < 36)
            for (int fx = 0; fx < 18; ++fx)
                for (int fy = 0; fy < 18; ++fy) {
                    double lon = -180 + fx * 20 + 10, lat = -90 + fy * 10 + 5;
                    if (lon + 10 < west || lon - 10 > east || lat + 5 < south || lat - 5 > north) continue;
                    NSPoint p = [self viewPointForLon:lon lat:lat];
                    double w = curved ? [self pixelsForLon:lon lat:lat span:20] : fieldW;
                    NSPoint top = [self viewPointForLon:lon lat:lat + 5], bottom = [self viewPointForLon:lon lat:lat - 5];
                    double tall = std::hypot(top.x - bottom.x, top.y - bottom.y);  // fields near Equal Earth's poles get thin
                    if (!NSPointInRect(p, NSInsetRect(b, -40, -20)) || w < 30 || tall < 16) continue;
                    [self drawLabel:[NSString stringWithFormat:@"%c%c", 'A' + fx, 'A' + fy] at:p size:std::min(16.0, w / 6)
                        alpha:0.35 * std::max(d.ref, (CGFloat)0.5)];
                }
        if (squareW >= 36)
            for (double lon = std::floor(west / 2) * 2; lon < east; lon += 2)
                for (double lat = std::floor(south); lat < north; lat += 1) {
                    std::string sq = adif::squareAt(lon + 1, lat + 0.5);
                    NSPoint p = [self viewPointForLon:lon + 1 lat:lat + 0.5];
                    if (sq.empty() || !NSPointInRect(p, NSInsetRect(b, -30, -15))) continue;
                    [self drawLabel:@(sq.c_str()) at:p size:std::min(13.0, squareW / 6) alpha:0.32 * std::max(d.ref, (CGFloat)0.5)];
                }
    }
}

// Distance rings around home (and bearings on the globe, when it is centred there).
- (void)drawRings:(MapDrawCtx &)d {
    MAP_INTERVAL("drawRings");
    NSRect b = d.b;
    CGFloat ink = d.ink;
    bool globe = d.globe;
    double ppu = d.ppu;
    if (_look.rings && _hasHome) {
        double step = _zoom < 3 ? 2500 : _zoom < 8 ? 1000 : 500;
        NSBezierPath *rings = [NSBezierPath bezierPath];
        for (double km = step; km < 20000; km += step) {
            std::vector<std::pair<double, double>> ring;
            for (int a = 0; a <= 360; a += 2) {
                double la, lo;
                adif::destinationPoint(_homeLat, _homeLon, a, km, &la, &lo);
                ring.emplace_back(lo, la);
            }
            [rings appendBezierPath:[self viewPath:ring close:NO wraps:YES]];
            // The distance where the ring crosses north of home, beside the N spoke rather than on it.
            double la, lo, x, y;
            adif::destinationPoint(_homeLat, _homeLon, 0, km, &la, &lo);
            if (!_pr.forward(lo, la, &x, &y) || (globe && std::hypot(x, y) > 180 / M_PI - 30 / ppu)) continue;  // behind, or cut by the rim
            NSPoint p = [self planeToView:x y:y];
            if (NSPointInRect(p, b))
                [self drawLabel:[NSString stringWithFormat:T(@"%.0f km"), km] at:NSMakePoint(p.x + 30, p.y + 7) size:10
                    alpha:0.55 * std::max(d.ref, (CGFloat)0.6)];
        }
        CGFloat dash[] = {4, 3};
        [rings setLineDash:dash count:2 phase:0];
        rings.lineWidth = 0.8;
        [[NSColor colorWithCalibratedWhite:ink alpha:0.35 * d.ref] setStroke];
        [rings stroke];
        if (globe && [self atHome]) {  // great circles through the centre are straight lines on the globe
            NSBezierPath *spokes = [NSBezierPath bezierPath];
            double rim = 180 / M_PI;
            for (int a = 0; a < 360; a += 30) {
                double s = std::sin(a * M_PI / 180), c = std::cos(a * M_PI / 180);
                [spokes moveToPoint:[self planeToView:0 y:0]];
                [spokes lineToPoint:[self planeToView:rim * s y:rim * c]];
                NSString *name = a == 0 ? @"N" : a == 90 ? @"E" : a == 180 ? @"S" : a == 270 ? @"W" : [NSString stringWithFormat:@"%d°", a];
                NSPoint p = [self planeToView:rim * 0.93 * s y:rim * 0.93 * c];
                if (NSPointInRect(p, b)) [self drawLabel:name at:p size:11 alpha:0.6];
            }
            spokes.lineWidth = 0.5;
            [[NSColor colorWithCalibratedWhite:ink alpha:0.22] setStroke];
            [spokes stroke];
        }
    }
}

// DXCC dots, for the entities whose land isn't shaded.
- (void)drawDxccDots:(MapDrawCtx &)d {
    MAP_INTERVAL("drawDxccDots");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    if (_look[kLayerCountries].show)
        for (size_t i = 0; i < _entities.size(); ++i) {
            if (i < _entityDot.size() && !_entityDot[i]) continue;
            bool lit = [self lit:ADIFMapHit::Dxcc index:i];
            if (_litOnly && !lit) continue;
            const ADIFMapEntity &e = _entities[i];
            NSPoint p = [self viewPointForLon:e.lon lat:e.lat];
            if (!NSPointInRect(p, NSInsetRect(b, -10, -10))) continue;
            NSBezierPath *dot = [self marker:0 at:p size:[self dotRadius:e.qsos.size()]];
            [[self colorFor:_entityAgg[i] entity:YES] setFill];
            [dot fill];
            [[NSColor colorWithCalibratedWhite:ink alpha:lit ? 1 : pal.night ? kNightEdge : 0.6] setStroke];  // by Night 4:1, not 2.8:1
            dot.lineWidth = lit ? 2 : 1;
            [dot stroke];
        }
}

// Contacts: a marker at each QSO's own place (LAT and LON, else a 6 or 8 character grid).
- (void)drawContacts:(MapDrawCtx &)d {
    MAP_INTERVAL("drawContacts");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    if (_showContacts)
        for (size_t i = 0; i < _contacts.size(); ++i) {
            bool lit = [self lit:ADIFMapHit::Contact index:i];
            if (_litOnly && !lit) continue;
            NSPoint p = [self viewPointForLon:_contacts[i].lon lat:_contacts[i].lat];
            if (!NSPointInRect(p, NSInsetRect(b, -12, -12))) continue;
            // In the map's colours, outlined dark so a marker shows on a square of its own colour.
            NSBezierPath *m = [self contactMarkerAt:p];
            NSColor *c = [self colorFor:_contactAgg[i] entity:NO];
            NSColor *edge = lit ? [NSColor colorWithCalibratedWhite:ink alpha:1]
                                : [NSColor colorWithCalibratedWhite:lightEdge(c, pal) ? 1 : 0 alpha:0.85];
            if (_look.contact == 2) {  // crosshairs: a dark halo under the coloured lines
                m.lineWidth = 3.2;
                [edge setStroke];
                [m stroke];
                m.lineWidth = lit ? 1.8 : 1.4;
                [c setStroke];
                [m stroke];
                continue;
            }
            [c setFill];
            [m fill];
            [edge setStroke];
            m.lineWidth = lit ? 1.6 : 1;
            [m stroke];
        }
}

// Parks (triangles) and other programs' references (diamonds, a colour each).
- (void)drawPrograms:(MapDrawCtx &)d {
    MAP_INTERVAL("drawPrograms");
    NSRect b = d.b;
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    // Each reference's place, and whether the POTA layer marks it on its badge, kept until the log, the POTA layer's Show or the
    // park list change (KeptPrograms).
    KeptPrograms &kept = [self caches].programs;
    if (decltype(kept.key) key{_dataGeneration, _look[kLayerPota].show, (uintptr_t)ADIFPotaParks().parks().data(), ADIFPotaParks().size()};
        kept.key != key) {
        MAP_INTERVAL("programsPlaced");
        kept.key = key;
        kept.places.assign(_data.parks.size(), KeptProgramPlace());
        for (size_t i = 0; i < _data.parks.size(); ++i) {
            KeptProgramPlace &k = kept.places[i];
            k.pinned = [self parkPinned:_data.parks[i]];
            k.placed = adif::gridToLatLon(_data.parks[i].grid, &k.lat, &k.lon);
        }
    }
    for (size_t i = 0; i < _data.parks.size(); ++i) {
        const adif::MapPark &pk = _data.parks[i];
        const KeptProgramPlace &k = kept.places[i];
        bool lit = [self lit:ADIFMapHit::Park index:i];
        if (_litOnly && !lit) continue;
        if (![self programShown:pk] || k.pinned) continue;
        if (!k.placed) continue;
        double lat = k.lat, lon = k.lon;
        NSPoint p = [self viewPointForLon:lon lat:lat];
        if (!NSPointInRect(p, NSInsetRect(b, -10, -10))) continue;
        bool pota = pk.program == "POTA";
        NSBezierPath *m = [self marker:pota ? 1 : 2 at:p size:(pota ? 5.5 : 5) * _look.marker];
        [(pota ? rgb(pal.park) : [self programColor:pk.program]) setFill];
        [m fill];
        // By Night a light edge as the contacts' (its fill under 2:1 against the land; the edge 4:1 or more, not 1.8:1).
        [[NSColor colorWithCalibratedWhite:ink alpha:lit ? 1 : pal.night ? kNightEdge : 0.35] setStroke];
        m.lineWidth = lit ? 1.5 : pal.night ? 1 : 0.6;
        [m stroke];
    }
}

// Your station: a star at each MY_GRIDSQUARE.
- (void)drawMine:(MapDrawCtx &)d {
    MAP_INTERVAL("drawMine");
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    if (_look.mine)
        for (const std::string &g : _data.mine) {
            double lat = 0, lon = 0;
            if (!adif::gridToLatLon(g, &lat, &lon)) continue;
            NSBezierPath *star = [self marker:3 at:[self viewPointForLon:lon lat:lat] size:7.5 * _look.marker];
            [rgb(pal.me) setFill];
            [star fill];
            [[NSColor colorWithCalibratedWhite:ink alpha:1] setStroke];
            [star stroke];
        }
}

// The square under the pointer and the one chosen, outlined.
- (void)drawSelection:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSelection");
    CGFloat ink = d.ink;
    for (const ADIFMapHit *h : {&_litHover, &_litSelected}) {
        if (h->square.empty() || (h->kind != ADIFMapHit::Square && h->kind != ADIFMapHit::Empty)) continue;
        NSBezierPath *box = [self squarePath:h->square];
        if (!box || box.isEmpty || box.bounds.size.width < 3) continue;  // behind the globe, or too small to see
        box.lineWidth = h == &_litSelected ? 2 : 1;
        [[NSColor colorWithCalibratedWhite:ink alpha:h == &_litSelected ? 0.95 : 0.6] setStroke];
        [box stroke];
    }
}

#pragma mark - What is chosen and what a search found

- (bool)selectionAt:(NSPoint *)p radius:(double *)r {
    const ADIFMapHit &h = _selected;
    double lat = 0, lon = 0;
    switch (h.kind) {
        case ADIFMapHit::Spot:
            if (h.index >= _spots.size()) return false;
            lat = _spots[h.index].lat, lon = _spots[h.index].lon, *r = [self spotRadius:_spots[h.index]];
            break;
        case ADIFMapHit::Spotter:
            if (h.index >= _spotters.size()) return false;
            lat = _spotters[h.index].lat, lon = _spotters[h.index].lon, *r = [self spotterRadius:true];
            break;
        case ADIFMapHit::Pota: {
            const adif::PotaParks &list = ADIFPotaParks();
            if (h.index >= list.size() || !list.parks()[h.index].placed) return false;
            lat = list.parks()[h.index].lat, lon = list.parks()[h.index].lon, *r = 9 * _look.marker;
            for (const ADIFParkSpot &sp : _potaSpots)
                if (sp.park == h.index) {
                    if (sp.outlined) return false;  // its outline is the marker
                    *r = sp.dot ? 3 : [self parkBadgeRadius:sp];
                }
            break;
        }
        case ADIFMapHit::Contact: {
            if (h.index >= _contacts.size()) return false;
            lat = _contacts[h.index].lat, lon = _contacts[h.index].lon, *r = kPin * _look.marker + 2;
            *p = [self viewPointForLon:lon lat:lat];
            if (_look.contact == 0) p->y += 2.2 * kPin * _look.marker;  // a pin: round its head
            return NSPointInRect(*p, NSInsetRect(self.bounds, -20, -20));
        }
        case ADIFMapHit::Dxcc:
            if (h.index >= _entities.size() || (h.index < _entityDot.size() && !_entityDot[h.index])) return false;  // its land shows it
            lat = _entities[h.index].lat, lon = _entities[h.index].lon, *r = [self dotRadius:_entities[h.index].qsos.size()];
            break;
        case ADIFMapHit::Park:
            if (h.index >= _data.parks.size() || !adif::gridToLatLon(_data.parks[h.index].grid, &lat, &lon)) return false;
            *r = 6 * _look.marker;
            break;
        case ADIFMapHit::InHand: return [self inHandAt:p radius:r] && NSPointInRect(*p, NSInsetRect(self.bounds, -20, -20));
        default: return false;
    }
    *p = [self viewPointForLon:lon lat:lat];
    return NSPointInRect(*p, NSInsetRect(self.bounds, -20, -20));
}

- (NSBezierPath *)selectionShape {
    const ADIFMapHit &h = _selected;
    switch (h.kind) {
        case ADIFMapHit::Square:
        case ADIFMapHit::Empty: return h.square.empty() ? nil : [self squarePath:h.square];
        case ADIFMapHit::Area: {
            const adif::AreaIndex &index = adif::areaIndex(layerOverlay(h.layer));
            return h.index < index.size() ? [self outlineOf:index.area(h.index)] : nil;
        }
        case ADIFMapHit::Iota: {
            const std::vector<adif::IotaGroup> &groups = ADIFIotaGroups();
            if (h.index >= groups.size()) return nil;
            NSBezierPath *box = [NSBezierPath bezierPath];
            for (const std::array<double, 4> &piece : adif::iotaBoxes(groups[h.index])) [box appendBezierPath:[self iotaBoxPath:piece]];
            return box;
        }
        case ADIFMapHit::Pota: {
            const adif::PotaParks &list = ADIFPotaParks();
            if (h.index >= list.size()) return nil;
            const adif::ParkOutline *o = parkoutlines::find(list.parks()[h.index].ref);
            if (!o) return nil;
            NSPoint a = [self viewPointForLon:o->west lat:o->south], c = [self viewPointForLon:o->east lat:o->north];
            if (std::max(std::fabs(c.x - a.x), std::fabs(c.y - a.y)) < 24) return nil;  // too small: its badge is the place
            NSBezierPath *path = [NSBezierPath bezierPath];
            for (const adif::OutlineRing &ring : o->rings) [path appendBezierPath:[self viewPath:ring close:YES wraps:NO]];
            return path;
        }
        default: return nil;
    }
}

// A search's find, over everything: a grid square (2 to 8 characters) in a bold outline with a faint
// fill, or a station as a map pin; each with a card of what is known.
- (void)drawFound:(MapDrawCtx &)d {
    MAP_INTERVAL("drawFound");
    NSColor *accent = NSColor.systemPinkColor;
    if (!_foundGrid.empty()) {
        NSBezierPath *box = [self gridPath:_foundGrid];
        if (!box || box.isEmpty) return;
        [[accent colorWithAlphaComponent:0.18] setFill];
        [box fill];
        box.lineWidth = 3;
        [accent setStroke];
        [box stroke];
        NSRect r = box.bounds;
        [self drawFoundCard:NSMakePoint(NSMidX(r), NSMinY(r) - 6) in:d.b];  // under the box
        return;
    }
    if (!_foundPlace) return;
    NSPoint p = [self viewPointForLon:_foundLon lat:_foundLat];
    if (!NSPointInRect(p, NSInsetRect(d.b, -40, -40))) return;
    // A pin: a teardrop whose point is the place, a white dot in its head.
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.55];
    shadow.shadowBlurRadius = 5;
    shadow.shadowOffset = NSMakeSize(0, 2);
    [shadow set];
    CGFloat head = 10, tip = 26;  // the head's radius; its height above the point
    NSPoint c = NSMakePoint(p.x, p.y - tip + head);  // flipped view: up is smaller y
    NSBezierPath *pin = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - head, c.y - head, 2 * head, 2 * head)];
    [pin moveToPoint:p];
    [pin lineToPoint:NSMakePoint(c.x - head * 0.87, c.y + head * 0.5)];
    [pin lineToPoint:NSMakePoint(c.x + head * 0.87, c.y + head * 0.5)];
    [pin closePath];
    [accent setFill];
    [pin fill];
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor whiteColor] setStroke];
    NSBezierPath *outline = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - head, c.y - head, 2 * head, 2 * head)];
    outline.lineWidth = 1.5;
    [outline stroke];
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - 3.5, c.y - 3.5, 7, 7)] fill];
    [self drawFoundCard:NSMakePoint(p.x + head + 6, c.y - head) in:d.b];  // beside the head
}

// The find's card: its heading (the call or locator) in bold, a line each under it, on a rounded
// panel kept inside the map. `anchor` is where its top-left (or, for a locator, top-centre) goes.
- (void)drawFoundCard:(NSPoint)anchor in:(NSRect)bounds {
    if (_foundLabel.empty() && !_foundLines.count) return;
    NSMutableParagraphStyle *para = [[NSMutableParagraphStyle alloc] init];
    para.lineBreakMode = NSLineBreakByClipping;
    NSDictionary *head = @{NSFontAttributeName : [NSFont boldSystemFontOfSize:13], NSForegroundColorAttributeName : NSColor.whiteColor};
    NSDictionary *body = @{NSFontAttributeName : [NSFont systemFontOfSize:11],
                           NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:1 alpha:0.92]};
    NSString *title = ADIFString(_foundLabel);  // never nil: a callbook's name that isn't UTF-8 is read as Latin-1
    NSSize ts = [title sizeWithAttributes:head];
    CGFloat w = ts.width, h = ts.height;
    for (NSString *line in _foundLines) {
        NSSize ls = [line sizeWithAttributes:body];
        w = std::max(w, ls.width), h += ls.height + 1;
    }
    CGFloat pad = 8;
    NSRect card = NSMakeRect(anchor.x, anchor.y, w + 2 * pad, h + 2 * pad - 1);
    if (!_foundPlace) card.origin.x -= card.size.width / 2;
    NSRect room = NSInsetRect(bounds, 6, 6);
    card.origin.x = std::clamp(card.origin.x, NSMinX(room), std::max(NSMinX(room), NSMaxX(room) - card.size.width));
    card.origin.y = std::clamp(card.origin.y, NSMinY(room), std::max(NSMinY(room), NSMaxY(room) - card.size.height));
    NSBezierPath *panel = [NSBezierPath bezierPathWithRoundedRect:card xRadius:7 yRadius:7];
    [[NSColor colorWithCalibratedRed:0.55 green:0.08 blue:0.25 alpha:0.92] setFill];
    [panel fill];
    [[NSColor whiteColor] setStroke];
    panel.lineWidth = 1;
    [panel stroke];
    CGFloat y = card.origin.y + pad - 1;
    [title drawAtPoint:NSMakePoint(card.origin.x + pad, y) withAttributes:head];
    y += ts.height;
    for (NSString *line in _foundLines) {
        [line drawAtPoint:NSMakePoint(card.origin.x + pad, y + 1) withAttributes:body];
        y += [line sizeWithAttributes:body].height + 1;
    }
}

// A ring in the system's accent colour, softly glowing, round the chosen marker: what is chosen
// stands out from everything else on the map.
- (void)drawSelectionHalo {
    MAP_INTERVAL("drawSelectionHalo");
    NSPoint p;
    double r = 0;
    if (![self selectionAt:&p radius:&r]) return;
    NSColor *accent = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: NSColor.systemBlueColor;
    [NSGraphicsContext saveGraphicsState];
    NSShadow *glow = [[NSShadow alloc] init];
    glow.shadowColor = [accent colorWithAlphaComponent:0.9];
    glow.shadowBlurRadius = 6;
    glow.shadowOffset = NSZeroSize;
    [glow set];
    double ring = r + 5;
    NSBezierPath *halo = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - ring, p.y - ring, 2 * ring, 2 * ring)];
    halo.lineWidth = 2.5;
    [accent setStroke];
    [halo stroke];
    [NSGraphicsContext restoreGraphicsState];
}

// Map Display's spotlight: with something chosen, the rest of the map dimmed, the chosen thing
// (and a little round it, or its own square, area, outline or box) left clear.
- (void)drawSpotlight:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSpotlight");
    NSBezierPath *hole = [self selectionShape];
    NSPoint p;
    double r = 0;
    if (!hole && [self selectionAt:&p radius:&r]) {
        double clear = r + 16;
        hole = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - clear, p.y - clear, 2 * clear, 2 * clear)];
    }
    if (!hole || hole.isEmpty) return;
    NSBezierPath *veil = [NSBezierPath bezierPathWithRect:d.b];
    [veil appendBezierPath:hole];
    veil.windingRule = NSWindingRuleEvenOdd;
    [[rgb(d.pal->background) colorWithAlphaComponent:0.62] setFill];
    [veil fill];
    hole.lineWidth = 1.5;
    [[NSColor colorWithCalibratedWhite:d.ink alpha:0.7] setStroke];
    [hole stroke];
}

#pragma mark - POTA

// A conifer, as on POTA's own map: three tiers over a trunk, h tall, its middle at c.
NSBezierPath *mapview::ADIFTreePath(NSPoint c, double h) {
    NSBezierPath *t = [NSBezierPath bezierPath];
    auto tier = [&](double base, double top, double half) {
        [t moveToPoint:NSMakePoint(c.x - half * h, c.y + base * h)];
        [t lineToPoint:NSMakePoint(c.x + half * h, c.y + base * h)];
        [t lineToPoint:NSMakePoint(c.x, c.y + top * h)];
        [t closePath];
    };
    tier(-0.30, 0.12, 0.40);
    tier(-0.08, 0.33, 0.31);
    tier(0.14, 0.50, 0.21);
    [t appendBezierPathWithRect:NSMakeRect(c.x - 0.07 * h, c.y - 0.50 * h, 0.14 * h, 0.21 * h)];
    return t;
}

bool mapview::potaSpot(const adif::Spot &s) { return s.program == "POTA"; }

- (NSBezierPath *)treeAt:(NSPoint)c size:(double)h {
    return ADIFTreePath(c, h);
}

// A park's badge's radius: larger for a park you worked, smaller where many show.
- (double)parkBadgeRadius:(const ADIFParkSpot &)sp {
    return (sp.pin ? 10.0 : sp.small ? 6.0 : 9.0) * _look.marker;
}

// A park's badge, as on POTA's own map. A park you haven't worked: a pale disc (dark on the
// Night palette, to keep night vision) with a tree in the park colour, ringed in it. A park you
// worked: the disc in its colour (the map's Colour by: band, mode, confirmation...) with a white
// tree, or a dark one on a light colour; a star at its shoulder, in your station's colour, for a
// park you activated. The one under the pointer or chosen is ringed in ink.
- (void)drawParkBadgeAt:(NSPoint)c radius:(double)r color:(NSColor *)color worked:(BOOL)worked activated:(BOOL)activated lit:(BOOL)lit {
    const MapPalette &pal = paletteAt(_look.palette);
    NSColor *srgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    bool light = srgb && 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent > 0.45;
    NSColor *edge = light ? [color blendedColorWithFraction:0.45 ofColor:NSColor.blackColor] : color;  // to stand out on a pale disc or map
    NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - r, c.y - r, 2 * r, 2 * r)];
    if (worked && !lit) {  // a white halo, so it shows on an area shaded in its own colour
        NSBezierPath *halo = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - r - 1.6, c.y - r - 1.6, 2 * r + 3.2, 2 * r + 3.2)];
        [[NSColor colorWithCalibratedWhite:pal.night ? 0.85 : 1 alpha:0.9] setFill];  // by Night 3.4:1 or more against the ground
        [halo fill];
    }
    NSColor *fill = worked ? [color colorWithAlphaComponent:0.96]
                    : pal.night ? [NSColor colorWithCalibratedWhite:0.12 alpha:0.9]
                                : [NSColor colorWithCalibratedRed:0.965 green:0.925 blue:0.85 alpha:0.92];
    [fill setFill];
    [disc fill];
    disc.lineWidth = lit ? 2.2 : worked ? 1.4 : r < 7 ? 0.9 : 1.2;
    [(lit ? [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:1] : [edge colorWithAlphaComponent:0.95]) setStroke];
    [disc stroke];
    NSBezierPath *glyph = [self treeAt:c size:r * 1.5];
    NSColor *tree = worked ? [NSColor colorWithCalibratedWhite:light ? 0.12 : 1 alpha:0.95] : color;
    [tree setFill];
    [glyph fill];
    if (!worked && light && r >= 5) {
        glyph.lineWidth = 0.6;
        glyph.lineJoinStyle = NSLineJoinStyleRound;
        [[edge colorWithAlphaComponent:0.9] setStroke];
        [glyph stroke];
    }
    if (activated) {
        NSBezierPath *star = [self marker:3 at:NSMakePoint(c.x + r * 0.8, c.y + r * 0.8) size:std::max(3.5, r * 0.55)];
        [rgb(pal.me) setFill];
        [star fill];
        star.lineWidth = 0.8;
        [[NSColor colorWithCalibratedWhite:pal.dark ? 0 : 0.2 alpha:0.8] setStroke];
        [star stroke];
    }
}

- (NSColor *)parkColor:(const ADIFParkSpot &)sp {
    const MapPalette &pal = paletteAt(_look.palette);
    return sp.activated ? rgb(pal.me) : sp.pin ? [self colorFor:sp.agg entity:NO] : rgb(pal.park);
}

// Where the POTA layer's markers go in the view as it is now. Show: a badge at each park you
// worked (hunted first, then the ones you activated, on top). Overlay: a badge at each other
// active park, smaller where more than 250 show, a small dot each where more than 1,500 would
// (the Filters limit them). With Map Display's outline only, a park whose outline is big enough
// to see is drawn as that instead. Worked out again only when its key changes (the view, the log,
// the park list, the outlines, the layer's boxes, the marker size); the pointer and the list of
// parks in view find them here.
- (void)placeParks {
    MAP_INTERVAL("placeParks");
    NSRect b = self.bounds;
    const adif::PotaParks &list = ADIFPotaParks();
    bool show = _look[kLayerPota].show, open = _look[kLayerPota].overlay;
    auto key = std::make_tuple(_cx, _cy, _zoom, _pr.centerLat(), _pr.centerLon(), (int)_pr.kind(), b.size.width, b.size.height, _look.marker,
                               (int)show * 2 + (int)open + 4 * (int)_look.parkOutlineOnly, (uintptr_t)list.parks().data(), list.size(),
                               _dataGeneration, (uintptr_t)parkoutlines::generation(), parkoutlines::all().size());
    if (key == _parksPlacedFor) return;
    _parksPlacedFor = key;
    ++_parksPlacedCount;
    _potaSpots.clear();
    if ((!show && !open) || !list.size()) return;
    double west, south, east, north;
    [self visibleWest:&west south:&south east:&east north:&north];
    std::map<size_t, ADIFParkWork> byPark;  // an old K- reference and its US- park are one park
    for (const auto &[ref, work] : _potaWork) {
        const adif::PotaPark *p = list.find(ref);
        if (!p || !p->placed) continue;
        ADIFParkWork &w = byPark[list.indexOf(p)];
        w.hunted.insert(w.hunted.end(), work.hunted.begin(), work.hunted.end());
        w.activated.insert(w.activated.end(), work.activated.begin(), work.activated.end());
    }
    if (open) {
        std::vector<std::pair<size_t, NSPoint>> notWorked;
        for (size_t i = 0; i < list.parks().size(); ++i) {
            const adif::PotaPark &p = list.parks()[i];
            if (!p.active || !p.placed || p.lat < south - 1 || p.lat > north + 1 || byPark.count(i) || ![self parkFiltered:p]) continue;
            NSPoint q = [self viewPointForLon:p.lon lat:p.lat];
            if (NSPointInRect(q, NSInsetRect(b, -8, -8))) notWorked.emplace_back(i, q);
        }
        bool dots = notWorked.size() > 1500, small = notWorked.size() > 250;
        for (const auto &[i, q] : notWorked) {
            ADIFParkSpot sp;
            sp.park = i, sp.at = q, sp.small = small, sp.dot = dots;
            _potaSpots.push_back(sp);
        }
    }
    if (show)
        for (int pass = 0; pass < 2; ++pass)
            for (const auto &[i, w] : byPark) {
                bool activated = !w.activated.empty();
                if (activated != (pass == 1)) continue;
                const adif::PotaPark &p = list.parks()[i];
                NSPoint q = [self viewPointForLon:p.lon lat:p.lat];
                if (!NSPointInRect(q, NSInsetRect(b, -12, -12))) continue;
                ADIFParkSpot sp;
                sp.park = i, sp.at = q, sp.pin = true, sp.activated = activated, sp.agg = [self aggregate:w.hunted];
                _potaSpots.push_back(sp);
            }
    if (_look.parkOutlineOnly)
        for (ADIFParkSpot &sp : _potaSpots) {
            const adif::ParkOutline *o = parkoutlines::find(list.parks()[sp.park].ref);
            if (!o) continue;
            NSPoint a = [self viewPointForLon:o->west lat:o->south], c = [self viewPointForLon:o->east lat:o->north];
            sp.outlined = std::max(std::fabs(c.x - a.x), std::fabs(c.y - a.y)) >= 2 * [self parkBadgeRadius:sp] + 8;
        }
}

- (std::vector<ADIFParkSpot>)parksInView {
    [self placeParks];
    std::vector<ADIFParkSpot> out;
    for (const ADIFParkSpot &sp : _potaSpots)
        if (NSPointInRect(sp.at, self.bounds)) out.push_back(sp);
    return out;
}

// Whether a park (one you haven't worked) may show: in the park filter's places (Parks in...),
// and in the Filters' places (its locations, its state and region, its entity and continent)
// when "Also limit the POTA parks you haven't worked" is on.
- (BOOL)parkFiltered:(const adif::PotaPark &)p {
    if (_parkPlaces.any()) {
        const adif::PotaParks &list = ADIFPotaParks();
        if ((uintptr_t)list.parks().data() != _parkCountiesFor) _parkCounties.clear(), _parkCountiesFor = (uintptr_t)list.parks().data();
        std::string county;
        if (!_parkPlaces.counties.empty()) {  // only then: a county is a search of the outlines
            size_t i = list.indexOf(&p);
            auto it = _parkCounties.find(i);
            if (it == _parkCounties.end()) it = _parkCounties.emplace(i, adif::parkCounty(p)).first;
            county = it->second;
        }
        if (!adif::parkInPlaces(p, _parkPlaces, county)) return NO;
    }
    const adif::MapFilter &f = _parkFilter;
    if (!_filterParks || !f.any()) return YES;
    if (f.withinKm > 0 && (!p.placed || adif::greatCircleKm(f.homeLat, f.homeLon, p.lat, p.lon) > f.withinKm)) return NO;
    std::vector<std::string> locs;
    for (size_t b = 0; b <= p.location.size();) {
        size_t e = p.location.find(',', b);
        if (e == std::string::npos) e = p.location.size();
        if (e > b) locs.push_back(p.location.substr(b, e - b));
        b = e + 1;
    }
    auto anyLoc = [&](const std::function<bool(const std::string &)> &ok) {
        for (const std::string &l : locs)
            if (ok(l)) return true;
        return false;
    };
    auto usState = [](const std::string &loc) { return loc.size() == 5 && loc.compare(0, 3, "US-") == 0 ? loc.substr(3) : std::string(); };
    if (!f.potaLocations.empty() && !anyLoc([&](const std::string &l) { return f.potaLocations.count(l) > 0; })) return NO;
    if (!f.states.empty() && !anyLoc([&](const std::string &l) { return f.states.count(usState(l)) > 0; })) return NO;
    if (!f.regions.empty() && !anyLoc([&](const std::string &l) {
            for (const std::string &id : f.regions)
                if (const adif::UsRegion *r = adif::usRegion(id); r && adif::inUsRegion(*r, usState(l), "")) return true;
            return false;
        }))
        return NO;
    if (!f.dxcc.empty() && !f.dxcc.count(p.entity)) return NO;
    if (!f.continents.empty()) {
        std::string cont;
        for (const adif::CountryInfo &c : ADIFCountries().all())
            if (c.dxcc == p.entity) {
                cont = c.continent;
                break;
            }
        if (!f.continents.count(cont)) return NO;
    }
    return YES;
}

// Whether a park's outline is drawn: POTA's Show for a park you worked (filled in its badge's
// colours), Overlay for the others the Filters let show (outlined in the park colour); not when
// it would be under a few points across, where its badge or dot says it all.
- (bool)outlineDrawn:(const adif::ParkOutline &)o park:(const adif::PotaPark *)p worked:(bool)worked {
    if (!p || !(worked ? _look[kLayerPota].show : _look[kLayerPota].overlay && [self parkFiltered:*p])) return false;
    NSPoint a = [self viewPointForLon:o.west lat:o.south], b = [self viewPointForLon:o.east lat:o.north];
    return std::max(std::fabs(b.x - a.x), std::fabs(b.y - a.y)) >= 4;
}

// POTA parks' outlines (Settings → Reference Data → Park outlines), under the rings and pins.
- (void)drawParkOutlines {
    MAP_INTERVAL("drawParkOutlines");
    if (!parkoutlines::shown()) return;
    if (!_litOnly) _outlineCredit = 0;  // the credit line's: what the markers layer drew
    if (!_look[kLayerPota].show && !_look[kLayerPota].overlay) return;
    const std::vector<adif::ParkOutline> &outlines = parkoutlines::all();
    if (outlines.empty()) return;
    const MapPalette &pal = paletteAt(_look.palette);
    const adif::PotaParks &list = ADIFPotaParks();
    double west, south, east, north;
    [self visibleWest:&west south:&south east:&east north:&north];
    std::map<size_t, const ADIFParkSpot *> pins;  // the parks you worked (their badges), with their colours
    for (const ADIFParkSpot &sp : _potaSpots)
        if (sp.pin) pins[sp.park] = &sp;
    for (const adif::ParkOutline &o : outlines) {
        if (o.north < south || o.south > north || ((o.east < west || o.west > east) && west < east)) continue;
        const adif::PotaPark *p = list.find(o.ref);
        size_t index = list.indexOf(p);
        auto pin = pins.find(index);
        bool worked = pin != pins.end();
        bool lit = [self lit:ADIFMapHit::Pota index:index];
        if (_litOnly && !lit) continue;
        if (![self outlineDrawn:o park:p worked:worked]) continue;
        NSBezierPath *path = [NSBezierPath bezierPath];
        for (const adif::OutlineRing &r : o.rings) [path appendBezierPath:thinned([self viewPath:r close:YES wraps:NO], 0.6)];
        path.windingRule = NSWindingRuleEvenOdd;
        NSColor *c = worked ? (pin->second->activated ? rgb(pal.me) : [self colorFor:pin->second->agg entity:NO]) : rgb(pal.park);
        if (!_litOnly) {  // picked out, only its edge is drawn over the layer's own
            [[c colorWithAlphaComponent:worked ? 0.32 : 0.10] setFill];
            [path fill];
        }
        path.lineWidth = lit ? 2.2 : worked ? 1.3 : 0.9;
        NSColor *srgb = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];  // a light colour's edge darker, as on its badge
        if (srgb && 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent > 0.45)
            c = [c blendedColorWithFraction:0.45 ofColor:NSColor.blackColor];
        [(lit ? [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:1] : [c colorWithAlphaComponent:worked ? 0.9 : 0.75]) setStroke];
        if (o.matched) {  // matched by name: dashed, so it reads as less certain
            CGFloat dash[] = {4, 2};
            [path setLineDash:dash count:2 phase:0];
        }
        [path stroke];
        if (!_litOnly) _outlineCredit |= o.source == "OSM" ? 1 : o.source == "PAD-US" ? 2 : 4;
    }
}

- (size_t)parkOutlineAt:(double)lon lat:(double)lat {
    if (!parkoutlines::shown()) return (size_t)-1;
    if (!_look[kLayerPota].show && !_look[kLayerPota].overlay) return (size_t)-1;
    const adif::PotaParks &list = ADIFPotaParks();
    std::set<size_t> worked;
    for (const ADIFParkSpot &sp : _potaSpots)
        if (sp.pin) worked.insert(sp.park);
    for (const adif::ParkOutline &o : parkoutlines::all()) {
        if (!adif::inOutline(o, lon, lat)) continue;
        const adif::PotaPark *p = list.find(o.ref);
        size_t index = list.indexOf(p);
        if ([self outlineDrawn:o park:p worked:worked.count(index) > 0]) return index;
    }
    return (size_t)-1;
}

// The parks' badges: those you haven't worked (badges, or dots where they are many), or those you
// worked; not where the outline is drawn instead.
- (void)drawParkBadges:(BOOL)worked {
    MAP_INTERVAL("drawParkBadges");
    const MapPalette &pal = paletteAt(_look.palette);
    NSColor *tint = rgb(pal.park);
    std::vector<CGRect> dots;
    for (const ADIFParkSpot &sp : _potaSpots) {
        if (sp.pin != (bool)worked || sp.outlined) continue;
        bool lit = [self lit:ADIFMapHit::Pota index:sp.park];
        if (_litOnly && !lit) continue;
        if (sp.dot && !lit) {
            double r = 1.7 * _look.marker;
            dots.push_back(CGRectMake(sp.at.x - r, sp.at.y - r, 2 * r, 2 * r));
            continue;
        }
        ADIFParkSpot big = sp;
        big.dot = false;
        if (lit) big.small = false;
        [self drawParkBadgeAt:sp.at radius:[self parkBadgeRadius:big] color:[self parkColor:sp] worked:sp.pin activated:sp.activated lit:lit];
    }
    if (dots.empty()) return;
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    NSColor *srgb = [tint colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    // Every unworked park of a big place can be a dot (a hundred thousand for "everywhere"): given to
    // CoreGraphics as shapes, in one path or one by one, they stall the main thread for minutes. Past
    // a few thousand they are plotted into a bitmap here instead, where they overlap as one colour.
    NSRect b = self.bounds;
    CGFloat scale = std::min<CGFloat>(self.window ? self.window.backingScaleFactor : 2, 2);
    size_t w = (size_t)std::ceil(b.size.width * scale), h = (size_t)std::ceil(b.size.height * scale);
    if (dots.size() <= 3000 || !srgb || w == 0 || h == 0 || w * h > 64u << 20) {
        CGContextSaveGState(ctx);
        CGContextSetAlpha(ctx, 0.85);
        CGContextBeginTransparencyLayer(ctx, nullptr);
        CGContextSetFillColorWithColor(ctx, tint.CGColor);
        for (const CGRect &r : dots) CGContextFillEllipseInRect(ctx, r);
        CGContextEndTransparencyLayer(ctx);
        CGContextRestoreGState(ctx);
        return;
    }
    const double alpha = 0.85;
    const uint8_t pixel[4] = {(uint8_t)std::lround(srgb.redComponent * alpha * 255), (uint8_t)std::lround(srgb.greenComponent * alpha * 255),
                              (uint8_t)std::lround(srgb.blueComponent * alpha * 255), (uint8_t)std::lround(alpha * 255)};  // premultiplied
    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    uint8_t *bits = (uint8_t *)pixels.mutableBytes;
    for (const CGRect &r : dots) {
        double cx = (CGRectGetMidX(r) - b.origin.x) * scale, cy = (CGRectGetMidY(r) - b.origin.y) * scale, rad = r.size.width / 2 * scale;
        long y0 = std::max(0L, (long)std::floor(cy - rad)), y1 = std::min((long)h - 1, (long)std::ceil(cy + rad));
        for (long y = y0; y <= y1; ++y) {
            double dy = y + 0.5 - cy, span = rad * rad - dy * dy;
            if (span < 0) continue;
            double dx = std::sqrt(span);
            long x0 = std::max(0L, (long)std::ceil(cx - dx - 0.5)), x1 = std::min((long)w - 1, (long)std::floor(cx + dx - 0.5));
            uint8_t *row = bits + (h - 1 - (size_t)y) * w * 4;  // the bitmap's first row is the top
            for (long x = x0; x <= x1; ++x) std::memcpy(row + x * 4, pixel, 4);
        }
    }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
    CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast,
                                     provider, nullptr, false, kCGRenderingIntentDefault);
    if (image) CGContextDrawImage(ctx, NSRectToCGRect(b), image);
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
}

// Each park's reference in a box under its badge, as on POTA's own map (at the park's place where
// its outline is drawn instead), where it doesn't run into another: the parks you worked always,
// the others once the view is down to 250 of them, and their names too once it is down to 60.
// Placed again only when the parks are (placeParks), the view's bounds or the text size change; each text measured once.
- (void)drawParkLabelsIn:(NSRect)b {
    MAP_INTERVAL("drawParkLabelsIn");
    const adif::PotaParks &list = ADIFPotaParks();
    const MapPalette &pal = paletteAt(_look.palette);
    NSColor *ink = pal.night ? [NSColor colorWithCalibratedWhite:1 alpha:0.9] : [NSColor colorWithCalibratedWhite:0.08 alpha:0.92];
    NSDictionary *refAttrs = @{NSFontAttributeName : [NSFont systemFontOfSize:10 * _look.textScale weight:NSFontWeightSemibold],
                               NSForegroundColorAttributeName : ink};
    // The name under its reference in Footnote's size (10 at the default text scale: no text under 10 points).
    NSDictionary *nameAttrs = @{NSFontAttributeName : [NSFont systemFontOfSize:theme::footnote().pointSize * _look.textScale],
                                NSForegroundColorAttributeName : ink};
    KeptParkLabels &kept = [self caches].parkLabels;
    if (decltype(kept.textsFor) textsFor{(uintptr_t)list.parks().data(), list.size(), _look.textScale}; kept.textsFor != textsFor)
        kept.texts.clear(), kept.textsFor = textsFor;
    if (decltype(kept.placedFor) placedFor{_parksPlacedCount, _look.textScale, b.origin.x, b.origin.y, b.size.width, b.size.height};
        kept.placedFor != placedFor) {
        MAP_INTERVAL("parkLabelsPlaced");
        kept.placedFor = placedFor;
        [self placeParkLabelsIn:b refAttrs:refAttrs nameAttrs:nameAttrs];
    }
    for (const PlacedLabel &l : kept.placed) {
        const ParkLabelText &t = kept.texts.find(l.park)->second;
        NSRect r = l.box;
        NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:r xRadius:3 yRadius:3];
        [(pal.night ? [NSColor colorWithCalibratedWhite:0 alpha:0.8] : [NSColor colorWithCalibratedWhite:1 alpha:0.92]) setFill];
        [box fill];
        box.lineWidth = 0.6;
        [[NSColor colorWithCalibratedWhite:pal.night ? 0.5 : 0.55 alpha:0.8] setStroke];
        [box stroke];
        [t.ref drawAtPoint:NSMakePoint(NSMidX(r) - t.refSize.width / 2, NSMaxY(r) - 1 - t.refSize.height) withAttributes:refAttrs];
        if (l.named) [t.name drawAtPoint:NSMakePoint(NSMidX(r) - t.nameSize.width / 2, NSMinY(r) + 1) withAttributes:nameAttrs];
    }
}

// The park labels' places (the cache's `placed`, in the order they are drawn). Each label's box is tested against the labels
// placed before it and the badges, but only those listed in the grid's cells the box reaches: the same tests in the same order as
// testing every one, so the same places, without testing every label against every other.
- (void)placeParkLabelsIn:(NSRect)b refAttrs:(NSDictionary *)refAttrs nameAttrs:(NSDictionary *)nameAttrs {
    const adif::PotaParks &list = ADIFPotaParks();
    KeptParkLabels &kept = [self caches].parkLabels;
    kept.placed.clear();
    size_t others = (size_t)std::count_if(_potaSpots.begin(), _potaSpots.end(), [](const ADIFParkSpot &sp) { return !sp.pin; });
    bool otherLabels = others <= 250, names = _potaSpots.size() <= 60;
    std::vector<NSRect> taken, badges;  // the labels placed (grown 2 by 1, as each test grows it), and every badge (shrunk 1)
    // The grid: 32-point cells, each listing the labels (takenAt) and badges (badgeAt) whose box reaches it. A box a candidate meets
    // shares a cell with it, so testing those listed in the candidate's cells tests every box it could meet.
    constexpr double kCell = 32;
    std::unordered_map<int64_t, std::vector<size_t>> takenAt, badgeAt;
    auto cells = [&](NSRect r, const std::function<void(int64_t)> &f) {
        int64_t x0 = (int64_t)std::floor(NSMinX(r) / kCell), x1 = (int64_t)std::floor(NSMaxX(r) / kCell);
        int64_t y0 = (int64_t)std::floor(NSMinY(r) / kCell), y1 = (int64_t)std::floor(NSMaxY(r) / kCell);
        for (int64_t x = x0; x <= x1; ++x)
            for (int64_t y = y0; y <= y1; ++y) f(x * 0x100000000LL + y);
    };
    std::vector<NSRect> badgeBoxes;  // as placed: the badge itself (a label's own badge is not in its way)
    for (const ADIFParkSpot &sp : _potaSpots)
        if (!sp.dot && !sp.outlined) {
            double r = [self parkBadgeRadius:sp];
            badgeBoxes.push_back(NSMakeRect(sp.at.x - r, sp.at.y - r, 2 * r, 2 * r));
            badges.push_back(NSInsetRect(badgeBoxes.back(), 1, 1));
            cells(badges.back(), [&](int64_t c) { badgeAt[c].push_back(badges.size() - 1); });
        }
    std::vector<unsigned> seenLabel, seenBadge(badges.size(), 0);  // each box tested once a candidate, however many cells it shares
    unsigned stamp = 0;
    for (int pass = 0; pass < 2; ++pass)
        for (const ADIFParkSpot &sp : _potaSpots) {
            if (sp.pin != (pass == 0) || sp.park >= list.size() || (!sp.pin && !otherLabels)) continue;
            auto [it, fresh] = kept.texts.try_emplace(sp.park);
            ParkLabelText &t = it->second;
            const adif::PotaPark &p = list.parks()[sp.park];
            if (fresh) t.ref = ADIFString(p.ref), t.refSize = [t.ref sizeWithAttributes:refAttrs];
            if (names && !t.name) {
                std::string n = p.name;
                if (n.size() > 34) {  // cut at a character's start, then an ellipsis
                    size_t cut = 33;
                    while (cut > 0 && ((unsigned char)n[cut] & 0xC0) == 0x80) --cut;
                    n = n.substr(0, cut) + "\u2026";
                }
                t.name = ADIFString(n);
                t.nameSize = [t.name sizeWithAttributes:nameAttrs];
            }
            NSSize rs = t.refSize, ns = names ? t.nameSize : NSZeroSize;
            CGFloat w = std::max(rs.width, ns.width) + 8, h = rs.height + ns.height + 2;
            // Under the badge (on the park's place where its outline is drawn instead), else over it, else
            // beside it, wherever it covers no other label or badge.
            double radius = sp.outlined ? 0 : [self parkBadgeRadius:sp], gap = sp.outlined ? 0 : radius + 2;
            NSRect own = NSMakeRect(sp.at.x - radius, sp.at.y - radius, 2 * radius, 2 * radius);
            std::vector<NSPoint> places = {NSMakePoint(sp.at.x - w / 2, sp.at.y - gap - h)};
            if (sp.outlined) places[0].y = sp.at.y - h / 2;
            else
                places.insert(places.end(), {NSMakePoint(sp.at.x - w / 2, sp.at.y + gap), NSMakePoint(sp.at.x + gap, sp.at.y - h / 2),
                                             NSMakePoint(sp.at.x - gap - w, sp.at.y - h / 2)});
            NSRect r = NSZeroRect;
            for (NSPoint o : places) {
                NSRect c = NSMakeRect(std::round(o.x), std::round(o.y), w, h);
                if (!NSIntersectsRect(c, b)) continue;
                bool clear = true;
                ++stamp;
                seenLabel.resize(taken.size(), 0);
                cells(c, [&](int64_t cell) {
                    if (!clear) return;
                    if (auto at = takenAt.find(cell); at != takenAt.end())
                        for (size_t i : at->second)
                            if (seenLabel[i] != stamp && (seenLabel[i] = stamp) && NSIntersectsRect(taken[i], c)) clear = false;
                    if (auto at = badgeAt.find(cell); at != badgeAt.end())
                        for (size_t i : at->second)
                            if (seenBadge[i] != stamp && (seenBadge[i] = stamp) &&
                                !NSEqualRects(badgeBoxes[i], own) && NSIntersectsRect(badges[i], c))
                                clear = false;
                });
                if (clear) {
                    r = c;
                    break;
                }
            }
            if (NSIsEmptyRect(r)) continue;
            kept.placed.push_back({r, sp.park, names});
            taken.push_back(NSInsetRect(r, -2, -1));
            cells(taken.back(), [&](int64_t c) { takenAt[c].push_back(taken.size() - 1); });
        }
}

#pragma mark - Spots

// A spot: a dot inside a ring, in its colour (spotColor: Colour by), like a station calling.
- (NSBezierPath *)spotMarkerAt:(NSPoint)p {
    double r = 3 * _look.marker, ring = 6 * _look.marker;
    NSBezierPath *m = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - r, p.y - r, 2 * r, 2 * r)];
    [m appendBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - ring, p.y - ring, 2 * ring, 2 * ring)]];
    return m;
}

// A POTA activator's spot: the park badge (a pale disc with a tree, here in the spot's colour: a
// park you haven't hunted or one you have) with the spot's ring round it, a station calling from a
// park; its DXCC's need in the ring's shape, as the other spots'. Fainter as it ages, like the rest.
// Under the pointer its ring turns instead (placeHoverRings).
- (void)drawPotaSpotAt:(NSPoint)p radius:(double)r color:(NSColor *)c alpha:(CGFloat)alpha
                   lit:(BOOL)lit spot:(const ADIFMapSpot &)s hovered:(BOOL)hovered {
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, alpha);
    double ring = r * 1.6;
    [self strokeSpotRings:s at:p radius:ring color:c lit:lit hovered:hovered];
    [self drawParkBadgeAt:p radius:r color:c worked:NO activated:NO lit:lit];
    CGContextRestoreGState(ctx);
}

// A spot's ring, its shape saying what it means for the log: a new DXCC two rings, a new band or
// mode a dashed one. Hovered, the ring itself is the turning one (placeHoverRings); a second
// ring stays.
- (void)strokeSpotRings:(const ADIFMapSpot &)s at:(NSPoint)p radius:(double)ring color:(NSColor *)c lit:(BOOL)lit hovered:(BOOL)hovered {
    [c setStroke];
    if (!hovered) {
        NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - ring, p.y - ring, 2 * ring, 2 * ring)];
        circle.lineWidth = lit ? 2.2 : 1.4;
        bool newBandOrMode = !s.spot.heardMe && (s.status.need == adif::SpotNeed::NewBand || s.status.need == adif::SpotNeed::NewMode);
        if (newBandOrMode) {
            const CGFloat dash[] = {2.6, 1.8};
            [circle setLineDash:dash count:2 phase:0];
        }
        [circle stroke];
    }
    if (!s.spot.heardMe && s.status.need == adif::SpotNeed::NewDxcc) {
        double outer = ring + 2.6 * _look.marker;
        NSBezierPath *second = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - outer, p.y - outer, 2 * outer, 2 * outer)];
        second.lineWidth = 1.1;
        [second stroke];
    }
}

// The spot under the pointer: its own ring as two long dashes, turning (held still with Reduce
// Motion), on a layer over the map so that the map isn't drawn again to turn it.
- (void)placeHoverRings {
    MAP_INTERVAL("placeHoverRings");
    bool on = _hover.kind == ADIFMapHit::Spot && _hover.index < _spots.size() && _look[kLayerSpots].show;
    if (!on && !_hoverRingsView) return;
    if (!_hoverRingsView) {
        _hoverRingsView = [[ADIFPassThroughView alloc] initWithFrame:self.bounds];
        _hoverRingsView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        _hoverRingsView.layer = [CALayer layer];  // its own layers (layer-hosting)
        _hoverRingsView.wantsLayer = YES;
        _hoverRingsView.identifier = @"map.hoverrings";
        CAShapeLayer *ring = [CAShapeLayer layer];
        ring.fillColor = nil;
        ring.lineWidth = 2.2;  // as a lit spot's ring
        ring.hidden = YES;
        [_hoverRingsView.layer addSublayer:ring];
        [self addSubview:_hoverRingsView];
    }
    CAShapeLayer *ring = (CAShapeLayer *)_hoverRingsView.layer.sublayers.firstObject;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    ring.hidden = !on;
    if (!on) return [CATransaction commit];
    const ADIFMapSpot &s = _spots[_hover.index];
    NSPoint p = [self viewPointForLon:s.lon lat:s.lat];
    NSColor *c = paletteAt(_look.palette).night ? NSColor.systemRedColor : [self spotColor:s];
    double rad = [self spotRadius:s], circumference = 2 * M_PI * rad;
    ring.frame = CGRectMake(p.x - rad - 2, p.y - rad - 2, 2 * rad + 4, 2 * rad + 4);
    CGPathRef path = CGPathCreateWithEllipseInRect(CGRectMake(2, 2, 2 * rad, 2 * rad), nullptr);
    ring.path = path;
    CGPathRelease(path);
    ring.strokeColor = c.CGColor;
    ring.lineDashPattern = @[ @(circumference * 0.4), @(circumference * 0.1) ];  // two dashes, two gaps
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [ring removeAnimationForKey:@"turn"];
    } else {
        CABasicAnimation *turn = (CABasicAnimation *)[ring animationForKey:@"turn"];
        double period = circumference / 2;  // one dash and its gap: the pattern comes round to itself
        if (!turn || fabs([turn.toValue doubleValue] - period) > 0.01) {
            turn = [CABasicAnimation animationWithKeyPath:@"lineDashPhase"];
            turn.fromValue = @0;
            turn.toValue = @(period);
            turn.duration = 1.2;
            turn.repeatCount = HUGE_VALF;
            [ring addAnimation:turn forKey:@"turn"];
        }
    }
    [CATransaction commit];
}

- (double)spotRadius:(const ADIFMapSpot &)s {
    return (potaSpot(s.spot) ? 6.5 * 1.6 : 6) * _look.marker;
}

// Newer spots solid, older ones fainter (unless Map Display turns fading off): full for the
// first 10 minutes, then down to 0.45 at the Spots filter's age (or an hour).
- (CGFloat)spotAlpha:(const ADIFMapSpot &)s {
    if (!_look.spotFade || s.spot.epoch <= 0 || _spotsNow <= 0) return 1;
    double age = (double)(_spotsNow - s.spot.epoch), span = _spotMaxAge > 600 ? (double)_spotMaxAge : 3600;
    if (age <= 600) return 1;
    return (CGFloat)std::max(0.45, 1 - 0.55 * (age - 600) / std::max(1.0, span - 600));
}

// Whether the item of this kind and index is picked out in the layer being drawn (hover's or the selection's; none in the others).
- (bool)lit:(ADIFMapHit::Kind)kind index:(size_t)i {
    return (_litHover.kind == kind && _litHover.index == i) || (_litSelected.kind == kind && _litSelected.index == i);
}

// The spot and the spotter under the pointer or chosen.
- (bool)spotLit:(size_t)k {
    return [self lit:ADIFMapHit::Spot index:k];
}
- (bool)spotterLit:(size_t)j {
    if ([self lit:ADIFMapHit::Spotter index:j])
        return true;
    if (j >= _spotters.size()) return false;
    for (size_t k : _spotters[j].spots)  // a spotter of the spot under the pointer
        if ([self spotLit:k]) return true;
    return false;
}

// Diagonal lines across a worked area not yet confirmed: its confirmation told by more than colour.
// The lines from the corner of `whole` (the path's bounds; for a tile of the globe's turn's pictures, the whole shape's, its path cut
// to the tile: the same lines in every tile).
- (void)hatch:(NSBezierPath *)path within:(NSRect)whole {
    NSRect r = whole;
    if (r.size.width < 4 || r.size.height < 3) return;  // too small for a line through it
    // Nothing of the area here (a tile of the turn's pictures its box reaches and its outline doesn't): an empty clip clips nothing,
    // so the lines would cross the whole tile.
    if (path.isEmpty) return;
    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    NSBezierPath *lines = [NSBezierPath bezierPath];
    for (CGFloat x = NSMinX(r) - NSHeight(r); x < NSMaxX(r); x += 6) {
        [lines moveToPoint:NSMakePoint(x, NSMinY(r))];
        [lines lineToPoint:NSMakePoint(x + NSHeight(r), NSMaxY(r))];
    }
    lines.lineWidth = 1;
    [[NSColor colorWithCalibratedWhite:paletteAt(_look.palette).dark ? 1 : 0 alpha:0.35] setStroke];
    [lines stroke];
    [NSGraphicsContext restoreGraphicsState];
}

// The great-circle path from your station to the spot or contact chosen, dashed in the accent
// colour (arched over the globe, as the contacts' lines are), with its distance and bearing at
// its middle: where to point the antenna.
- (void)drawChosenPath:(MapDrawCtx &)d {
    MAP_INTERVAL("drawChosenPath");
    if (!_hasHome) return;
    const ADIFMapHit &h = _selected;
    double lat = 0, lon = 0;
    if (h.kind == ADIFMapHit::Spot && h.index < _spots.size() && !_spots[h.index].spot.heardMe) lat = _spots[h.index].lat, lon = _spots[h.index].lon;
    else if (h.kind == ADIFMapHit::Contact && h.index < _contacts.size()) lat = _contacts[h.index].lat, lon = _contacts[h.index].lon;
    else return;
    double km = adif::greatCircleKm(_homeLat, _homeLon, lat, lon);
    if (km < 1) return;
    bool arched = d.globe && _look.arcs;
    std::vector<std::pair<double, double>> pts = adif::greatCirclePath(_homeLat, _homeLon, lat, lon, 2);
    NSPoint m = NSMakePoint(NAN, NAN);
    NSBezierPath *path = nil;
    if (arched) {
        path = [self archedViewPathFromLat:_homeLat lon:_homeLon toLat:lat lon:lon middle:&m];
    } else {
        path = [self viewPath:pts close:NO wraps:YES];
        const std::pair<double, double> &mid = pts[pts.size() / 2];  // (lon, lat)
        m = [self viewPointForLon:mid.first lat:mid.second];
    }
    NSColor *accent = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: NSColor.systemBlueColor;
    path.lineWidth = 2;
    path.lineJoinStyle = NSLineJoinStyleRound;
    const CGFloat dash[] = {7, 4};
    [path setLineDash:dash count:2 phase:0];
    [[accent colorWithAlphaComponent:0.9] setStroke];
    if (arched) CGContextRestoreGState(d.ctx);  // its arch shows past the globe's edge: outside the world's clip, as the contacts' do
    [path stroke];
    if (arched) {
        CGContextSaveGState(d.ctx);
        [d.world addClip];
    }
    if (!NSPointInRect(m, NSInsetRect(d.b, 30, 12))) return;
    char bearing[16];
    snprintf(bearing, sizeof bearing, "%.0f\u00B0", adif::initialBearing(_homeLat, _homeLon, lat, lon));
    NSString *text = ADIFString(adif::distanceText(km, self.scaleInMiles) + "  \u00B7  " + bearing);
    NSDictionary *a = @{NSFontAttributeName : theme::digits(10 * _look.textScale, NSFontWeightSemibold),
                        NSForegroundColorAttributeName : NSColor.whiteColor};
    NSSize sz = [text sizeWithAttributes:a];
    NSRect card = NSMakeRect(m.x - sz.width / 2 - 5, m.y - sz.height / 2 - 2, sz.width + 10, sz.height + 4);
    [[accent colorWithAlphaComponent:0.92] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:card xRadius:card.size.height / 2 yRadius:card.size.height / 2] fill];
    [text drawAtPoint:NSMakePoint(NSMinX(card) + 5, NSMinY(card) + 2) withAttributes:a];
}

// Overlay: a line from each spotter to the station it heard, in the spot's colour, fainter, or
// faint grey (Map Display). The lines of the spot or spotter under the pointer or chosen show
// in the spot's colour while Show is on, Overlay or not, on top.
- (void)drawSpotLines:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSpotLines");
    if (!_look[kLayerSpots].show) return;
    bool arched = d.globe && _look.arcs;
    if (arched) CGContextRestoreGState(d.ctx);  // arches show past the globe's edge: outside the world's clip, as the contacts' do
    std::set<std::string> litSpotters;
    for (const ADIFMapHit *h : {&_litHover, &_litSelected})
        if (h->kind == ADIFMapHit::Spotter && h->index < _spotters.size()) litSpotters.insert(adif::spotterCall(_spotters[h->index].call));
    std::set<std::tuple<long, long, long, long>> drawn;
    for (int pass = _litOnly ? 1 : 0; pass < 2; ++pass)  // the others, then the lit ones over them
        for (size_t k = 0; k < _spots.size(); ++k) {
            const ADIFMapSpot &s = _spots[k];
            bool spotLit = [self spotLit:k];
            for (const ADIFSpotHeard &h : s.heard) {
                bool lit = spotLit || litSpotters.count(adif::spotterCall(h.call));
                if (lit != (pass == 1) || (!lit && !_look[kLayerSpots].overlay)) continue;
                if (!lit && !drawn.insert({std::lround(h.lat * 10), std::lround(h.lon * 10),
                                           std::lround(s.lat * 10), std::lround(s.lon * 10)}).second)
                    continue;
                NSBezierPath *path = arched ? [self archedViewPathFromLat:h.lat lon:h.lon toLat:s.lat lon:s.lon middle:nil]
                                            : [self viewPath:adif::greatCirclePath(h.lat, h.lon, s.lat, s.lon, 3) close:NO wraps:YES];
                path.lineWidth = lit ? 1.8 : _look.spotLines == 0 ? 0.8 : 0.7;
                path.lineJoinStyle = NSLineJoinStyleRound;
                NSColor *colour = lit                      ? [[self spotColor:s] colorWithAlphaComponent:0.9]
                                  : _look.spotLines == 2 ? [NSColor colorWithCalibratedWhite:d.ink alpha:0.22]
                                  : [[self spotColor:s] colorWithAlphaComponent:(_look.spotLines == 1 ? 0.2 : 0.45) * [self spotAlpha:s]];
                [colour setStroke];
                [path stroke];
            }
        }
    if (arched) {  // back inside the world for the rest
        CGContextSaveGState(d.ctx);
        [d.world addClip];
    }
}

// A spotter's marker, a triangle like a listening antenna, centred on p with radius r. The spots
// are what matter, so it is see-through: a faint fill of the map's background colour inside a
// faint outline in its ink, or (faint) only a pale grey outline; solid ink when lit (a spotter of
// the spot under the pointer).
- (void)drawSpotterAt:(NSPoint)p radius:(double)r lit:(BOOL)lit dark:(BOOL)dark faint:(BOOL)faint {
    NSBezierPath *tri = [NSBezierPath bezierPath];
    [tri moveToPoint:NSMakePoint(p.x, p.y + r)];
    [tri lineToPoint:NSMakePoint(p.x - 0.87 * r, p.y - 0.5 * r)];
    [tri lineToPoint:NSMakePoint(p.x + 0.87 * r, p.y - 0.5 * r)];
    [tri closePath];
    tri.lineJoinStyle = NSLineJoinStyleRound;
    CGFloat ink = dark ? 1 : 0, paper = dark ? 0 : 1;
    if (faint && !lit) {
        [[NSColor colorWithCalibratedWhite:0.5 alpha:0.12] setFill];
        [tri fill];
        tri.lineWidth = 0.8;
        [[NSColor colorWithCalibratedWhite:0.55 alpha:0.4] setStroke];
        [tri stroke];
        return;
    }
    [[NSColor colorWithCalibratedWhite:lit ? ink : paper alpha:lit ? 0.9 : 0.35] setFill];
    [tri fill];
    tri.lineWidth = lit ? 1.3 : 1.0;
    [[NSColor colorWithCalibratedWhite:lit ? paper : ink alpha:lit ? 0.9 : 0.55] setStroke];
    [tri stroke];
}

- (double)spotterRadius:(bool)lit {
    return (lit ? 6.5 : _look.spotters == 1 ? 4.5 : 5.0) * _look.marker;
}

// The stations that heard the spots (Map Display → Spotters), bigger and solid for the spot or
// spotter under the pointer or chosen.
- (void)drawSpotters:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSpotters");
    if (!_look[kLayerSpots].show || _look.spotters == 0) return;
    for (size_t j = 0; j < _spotters.size(); ++j) {
        bool lit = [self spotterLit:j];
        if (_litOnly && !lit) continue;
        NSPoint p = [self viewPointForLon:_spotters[j].lon lat:_spotters[j].lat];
        if (!NSPointInRect(p, NSInsetRect(d.b, -12, -12))) continue;
        [self drawSpotterAt:p radius:[self spotterRadius:lit] lit:lit dark:d.pal->dark faint:_look.spotters == 1];
    }
}

// Show: a marker at each station spotted. Labels: its call beside it, where there's room, with
// what Map Display chooses under it (mode, frequency, age, report); then the spotters' calls.
- (void)drawSpots:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSpots");
    if (!_look[kLayerSpots].show) return;
    const MapPalette &pal = *d.pal;
    CGFloat ink = d.ink;
    NSShadow *halo = [[NSShadow alloc] init];
    halo.shadowColor = [NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.9];
    halo.shadowBlurRadius = 2;
    NSColor *textColor = [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.9];
    NSDictionary *attrs = @{NSFontAttributeName : [NSFont monospacedSystemFontOfSize:10 * _look.textScale weight:NSFontWeightSemibold],
                            NSForegroundColorAttributeName : textColor, NSShadowAttributeName : halo};
    // The detail under a call, and a spotter's call, in Footnote's size (10 at the default text scale: no text under 10 points); a
    // spotter's call fainter, but by Night as bright as the rest (at 0.7 it is 3.7:1 against its halo there, WCAG 2 wanting 4.5).
    const CGFloat footnote = theme::footnote().pointSize * _look.textScale;
    NSDictionary *small = @{NSFontAttributeName : [NSFont systemFontOfSize:footnote], NSForegroundColorAttributeName : textColor,
                            NSShadowAttributeName : halo};
    NSDictionary *spotterAttrs = @{NSFontAttributeName : [NSFont monospacedSystemFontOfSize:footnote weight:NSFontWeightRegular],
                                   NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:pal.night ? 0.9 : 0.7],
                                   NSShadowAttributeName : halo};
    std::vector<NSRect> taken = d.taken;
    // The oldest first, so the newest are on top.
    for (size_t k = _spots.size(); k-- > 0;) {
        const ADIFMapSpot &s = _spots[k];
        bool lit = [self spotLit:k], hovered = _litHover.kind == ADIFMapHit::Spot && _litHover.index == k;  // hovered: its rings turn instead
        if (_litOnly && !lit) continue;
        NSPoint p = [self viewPointForLon:s.lon lat:s.lat];
        if (!NSPointInRect(p, NSInsetRect(d.b, -12, -12))) continue;
        CGFloat alpha = [self spotAlpha:s];
        if (potaSpot(s.spot)) {  // from a park: POTA's badge, calling
            [self drawPotaSpotAt:p radius:6.5 * _look.marker color:[self spotColor:s] alpha:alpha lit:lit spot:s hovered:hovered];
            continue;
        }
        NSColor *c = [[self spotColor:s] colorWithAlphaComponent:alpha];
        double r = 3 * _look.marker, ring = 6 * _look.marker;
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - r, p.y - r, 2 * r, 2 * r)];
        [c setFill];
        [dot fill];
        [self strokeSpotRings:s at:p radius:ring color:c lit:lit hovered:hovered];
        [[NSColor colorWithCalibratedWhite:lit ? ink : (lightEdge(c, pal) ? 1 : 0) alpha:lit ? 1 : 0.7 * alpha] setStroke];
        dot.lineWidth = lit ? 1.4 : 0.8;
        [dot stroke];
    }
    // Each label a tag beside its marker: the call, then the details Map Display chooses, on a card of the map's own colour edged in
    // the spot's; the chosen spot's always shows (labels on or off), edged in the accent colour, over the rest. On the globe they are
    // drawn outside the world's clip, so that a spot at the horizon has its label floating past the edge, not cut off. (Hover's and
    // the selection's layers draw no labels: the live layer's are placed against each other, the chosen spot's among them.)
    if (_litOnly) return;
    if (d.globe) CGContextRestoreGState(d.ctx);
    long long now = (long long)time(nullptr);
    NSDictionary *tagCall = @{NSFontAttributeName : attrs[NSFontAttributeName], NSForegroundColorAttributeName : textColor};
    NSDictionary *tagSmall = @{NSFontAttributeName : small[NSFontAttributeName], NSForegroundColorAttributeName : textColor};
    NSColor *accent = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: NSColor.systemBlueColor;
    auto callout = [&](size_t k, bool chosen) {
        const ADIFMapSpot &s = _spots[k];
        NSPoint p = [self viewPointForLon:s.lon lat:s.lat];
        NSString *call = ADIFString((s.watched.empty() ? "" : "\u2605 ") + s.spot.activator);  // a star: on your watch list
        NSString *details = ADIFString(adif::spotLabelDetails(s.spot, _look.spotLabel, now));
        NSSize cs = [call sizeWithAttributes:tagCall];
        NSSize ds = details.length ? [details sizeWithAttributes:tagSmall] : NSZeroSize;
        double gap = [self spotRadius:s] + (chosen ? 9 : 5);  // the chosen one clears its halo
        NSRect text = NSMakeRect(p.x + gap + 4, p.y - (cs.height + ds.height) / 2, std::max(cs.width, ds.width), cs.height + ds.height);
        NSRect card = NSInsetRect(text, -4, -1.5);
        if (!NSIntersectsRect(card, d.b)) return;
        if (!chosen) {
            for (const NSRect &t : taken)
                if (NSIntersectsRect(NSInsetRect(t, -2, -1), card)) return;
        }
        NSColor *edge = chosen ? accent : [[self spotColor:s] colorWithAlphaComponent:0.85 * [self spotAlpha:s]];
        NSBezierPath *leader = [NSBezierPath bezierPath];  // from the marker to the card
        [leader moveToPoint:NSMakePoint(p.x + gap - 4, p.y)];
        [leader lineToPoint:NSMakePoint(NSMinX(card), p.y)];
        leader.lineWidth = chosen ? 1.6 : 1;
        [edge setStroke];
        [leader stroke];
        NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:card xRadius:3 yRadius:3];
        [[rgb(pal.background) colorWithAlphaComponent:0.85] setFill];
        [bg fill];
        bg.lineWidth = chosen ? 1.6 : 0.8;
        [bg stroke];
        [call drawAtPoint:NSMakePoint(text.origin.x, text.origin.y + ds.height) withAttributes:tagCall];
        if (details.length) [details drawAtPoint:text.origin withAttributes:tagSmall];
        taken.push_back(card);
    };
    size_t chosen = _selected.kind == ADIFMapHit::Spot && _selected.index < _spots.size() ? _selected.index : (size_t)-1;
    if (_look[kLayerSpots].labels)
        for (size_t k = 0; k < _spots.size() && k < 400; ++k)  // the newest first get the room
            if (k != chosen) callout(k, false);
    if (chosen != (size_t)-1) callout(chosen, true);
    if (_look.spotters == 3)  // the spotters' calls last: they give way to everything else
        for (size_t j = 0; j < _spotters.size(); ++j) {
            NSPoint p = [self viewPointForLon:_spotters[j].lon lat:_spotters[j].lat];
            NSString *text = ADIFString(_spotters[j].call);
            NSSize sz = [text sizeWithAttributes:spotterAttrs];
            double gap = [self spotterRadius:false] + 2;
            NSRect r = NSMakeRect(p.x + gap, p.y - sz.height / 2, sz.width, sz.height);
            if (!NSIntersectsRect(r, d.b)) continue;
            bool clear = true;
            for (const NSRect &t : taken) clear &= !NSIntersectsRect(NSInsetRect(t, -2, -1), r);
            if (!clear) continue;
            [text drawAtPoint:r.origin withAttributes:spotterAttrs];
            taken.push_back(r);
        }
    if (d.globe) {  // back inside the world for the rest
        CGContextSaveGState(d.ctx);
        [d.world addClip];
    }
}

- (size_t)spotAt:(NSPoint)p {
    if (!_look[kLayerSpots].show) return (size_t)-1;
    size_t best = (size_t)-1;
    double bestDistance = 1e9;
    for (size_t k = 0; k < _spots.size(); ++k) {  // newest first: on top
        NSPoint q = [self viewPointForLon:_spots[k].lon lat:_spots[k].lat];
        double dist = std::hypot(q.x - p.x, q.y - p.y);
        if (dist <= [self spotRadius:_spots[k]] + 2 && dist < bestDistance) best = k, bestDistance = dist - 0.01;
    }
    return best;
}

- (size_t)spotterAt:(NSPoint)p {
    if (!_look[kLayerSpots].show || _look.spotters == 0) return (size_t)-1;
    size_t best = (size_t)-1;
    double bestDistance = [self spotterRadius:false] + 2;
    for (size_t j = 0; j < _spotters.size(); ++j) {
        NSPoint q = [self viewPointForLon:_spotters[j].lon lat:_spotters[j].lat];
        double dist = std::hypot(q.x - p.x, q.y - p.y);
        if (dist < bestDistance) best = j, bestDistance = dist - 0.01;
    }
    return best;
}

@end

