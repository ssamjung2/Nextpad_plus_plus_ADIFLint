// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The amateur satellites on the Map: each where it is now, moving every second, in its type's colour (linear, FM, digital, none to
// work); every one's footprint as coverage; the chosen one's footprint and track; and on the globe each in space at its height (representative or true, mapSatelliteHeight), a
// line down to the place under it, zoomed out its orbit as a ring. Its parts: the markers, the shapes, the legend and the hit
// test (MapView.h, the category Satellites); then what the Map follows: the timer and the places it works out (MapInternal.h).
//
// Drawing:  a picture layer of its own (MapLayerTable.h's Satellites), over the marks and the globe's turn, drawn at each step.
// Settings: mapSatellites, mapSatelliteLabels, mapSatelliteFootprint, mapSatelliteTrack, mapSatelliteCoverage,
//           mapSatellitesInOrbit, mapSatelliteHeight (Settings, Map Display).
// See:      Services/Satellites.h (the data); src/core/adif_satellites.h (SGP4 and the frames).

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Observe.h"
#import "Foundation/Strings.h"
#import "Foundation/Timers.h"
#import "Services/Satellites.h"
#import "UI/Theme.h"

#include "adif_geo.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <string>

using namespace mapview;

namespace {

constexpr double kOrbitZoom = 0.65;      // the globe at this zoom and less shows every orbit as a ring
constexpr double kArrowZoom = 1;         // and at this zoom and less an arrow to each one past the edge; closer, to the chosen one alone
constexpr double kEarthKm = 6371;        // the globe's radius, for heights over it
constexpr double kMarker = 4.5;          // a marker's half-width, times the look's marker size
constexpr CGFloat kInactive = 0.45;     // one that doesn't work, faint
constexpr CGFloat kEdge = 14;            // a satellite too far out to fit: its arrow this far inside the view
constexpr CGFloat kBehind = 0.3;         // behind the globe: this faint

NSColor *ink(const MapPalette &pal, CGFloat alpha = 1) { return [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:alpha]; }
NSColor *paper(const MapPalette &pal, CGFloat alpha = 1) { return [NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:alpha]; }
// The chosen one's: yellow on a dark map, a dark amber on a light one.
NSColor *chosenInk(const MapPalette &pal, CGFloat alpha = 1) { return rgb(pal.dark ? 0xFFD60A : 0x8A5A00, alpha); }

// The types in the legend's order; a satellite's own is its main transmitter's.
constexpr unsigned kTypes[] = {adif::sat::kLinear, adif::sat::kFm, adif::sat::kDigital, 0};
// A type's colour: told apart by their lightness too, and none the chosen one's yellow.
NSColor *typeInk(const MapPalette &pal, unsigned kind) {
    switch (kind) {
        case adif::sat::kLinear: return rgb(pal.dark ? 0x5AB4FF : 0x005FB8);
        case adif::sat::kFm: return rgb(pal.dark ? 0x4BE08A : 0x0A7A3C);
        case adif::sat::kDigital: return rgb(pal.dark ? 0xF08CFF : 0x9A1FB0);
        default: return rgb(pal.dark ? 0xC8CDD2 : 0x5A6068);
    }
}
std::string typeName(unsigned kind) {
    switch (kind) {
        case adif::sat::kLinear: return tr("linear (SSB, CW)");
        case adif::sat::kFm: return tr("FM");
        case adif::sat::kDigital: return tr("digital, APRS");
        default: return tr("beacon or telemetry only");
    }
}
double footprintDegrees(const ADIFMapSatellite &s) { return s.footprintKm / kEarthKm * 180 / M_PI; }

}  // namespace

@implementation ADIFMapView (Satellites)

#pragma mark - The satellites

- (void)setSatellites:(std::vector<ADIFMapSatellite>)list track:(ADIFMapSatelliteTrack)track {
    ADIF_ASSERT_MAIN("the Map's satellites set");
    if (list.empty() && _satellites.empty()) return;
    auto types = [](const std::vector<ADIFMapSatellite> &all) {  // those the legend names
        unsigned seen = 0;
        for (const ADIFMapSatellite &s : all) seen |= s.kind ? s.kind : 1u << 31;
        return seen;
    };
    const bool legend = types(list) != types(_satellites);
    // The one under the pointer and the one chosen stay so, by their catalog numbers.
    auto follow = [&](ADIFMapHit &h) {
        if (h.kind != ADIFMapHit::Satellite) return true;
        const long long was = h.index < _satellites.size() ? _satellites[h.index].catalog : -1;
        for (size_t i = 0; i < list.size(); ++i)
            if (list[i].catalog == was) return h.index = i, true;
        return false;
    };
    const bool hoverKept = follow(_hover), chosenKept = follow(_selected);
    _satellites = std::move(list), _satelliteTrack = std::move(track);
    [self markChanges:kChangeSatellites | (legend ? kChangeChrome : 0)];
    if (!hoverKept) [self hoverCleared];
    if (!chosenKept) [self selectHit:ADIFMapHit()];
}

- (BOOL)satellitesFiltered {
    return _satellitesFiltered;
}

- (void)setSatellitesFiltered:(BOOL)filtered {
    if (_satellitesFiltered == filtered) return;
    _satellitesFiltered = filtered;
    if (_satellites.empty()) [self markChanges:kChangeChrome];
}

- (void)setSatelliteNotes:(ADIFMapSatelliteNotes)notes {
    if (notes == _satelliteNotes) return;
    _satelliteNotes = std::move(notes);
    [self markChanges:kChangeChrome];
}

- (const std::vector<ADIFMapSatellite> &)satellites {
    return _satellites;
}

- (BOOL)satellitesInOrbit {
    return _look.satelliteOrbits && [self globe];
}

- (BOOL)satellitesRinged {
    return [self satellitesInOrbit] && _zoom <= kOrbitZoom + 1e-6;
}

- (NSPoint)satellitePoint:(const ADIFMapSatellite &)s seen:(SatelliteSeen *)seen turned:(double *)turned {
    const NSPoint nowhere = NSMakePoint(-1e6, -1e6);
    if (![self satellitesInOrbit]) {
        const NSPoint p = [self viewPointForLon:s.lon lat:s.lat];
        *seen = NSPointInRect(p, NSInsetRect(self.bounds, -10, -10)) ? SatelliteSeen::Here : SatelliteSeen::No;
        return p;
    }
    double x = 0, y = 0;
    const bool front = adif::projectSpacePoint(_pr, s.at, &x, &y);
    const NSPoint p = [self planeToView:x y:y];
    const NSRect room = NSInsetRect([self clearRect], kEdge, kEdge);
    const bool chosen = _selected.kind == ADIFMapHit::Satellite && _selected.index < _satellites.size() &&
                        _satellites[_selected.index].catalog == s.catalog;
    // Closer in, one behind the globe would look as if it were in front of it: only the chosen one shows through.
    if (!front && !chosen && ![self satellitesRinged]) return *seen = SatelliteSeen::No, p;
    const NSRect b = self.bounds;
    const NSSize corner = self.controlsCorner;
    const bool atControls = p.x < NSMinX(b) + corner.width && (self.isFlipped ? p.y - NSMinY(b) : NSMaxY(b) - p.y) < corner.height;
    if (NSPointInRect(p, room) || (NSPointInRect(p, NSInsetRect(b, kEdge, kEdge)) && !atControls)) {
        *seen = front ? SatelliteSeen::Here : SatelliteSeen::Behind;
        return p;
    }
    if (_zoom > kArrowZoom + 1e-6 && !chosen) return *seen = SatelliteSeen::No, p;
    // Too far out to fit: where the line to it from the globe's middle leaves the view.
    const NSPoint mid = [self planeToView:0 y:0];
    const double dx = p.x - mid.x, dy = p.y - mid.y;
    if (!NSPointInRect(mid, room)) return *seen = SatelliteSeen::No, nowhere;
    const double kx = dx > 0 ? (NSMaxX(room) - mid.x) / dx : dx < 0 ? (NSMinX(room) - mid.x) / dx : INFINITY;
    const double ky = dy > 0 ? (NSMaxY(room) - mid.y) / dy : dy < 0 ? (NSMinY(room) - mid.y) / dy : INFINITY;
    double k = std::min(kx, ky);
    // The legend over that place: where the line comes to the legend.
    const NSRect legend = NSInsetRect(_legendFrame, -kEdge, -kEdge);
    if (!NSIsEmptyRect(_legendFrame) && NSPointInRect(NSMakePoint(mid.x + k * dx, mid.y + k * dy), legend) && !NSPointInRect(mid, legend)) {
        const double toX = dx > 0 ? (NSMinX(legend) - mid.x) / dx : dx < 0 ? (NSMaxX(legend) - mid.x) / dx : -INFINITY;
        const double toY = dy > 0 ? (NSMinY(legend) - mid.y) / dy : dy < 0 ? (NSMaxY(legend) - mid.y) / dy : -INFINITY;
        k = std::min(k, std::max(toX, toY));
    }
    *seen = SatelliteSeen::PastEdge, *turned = std::atan2(dy, dx);
    return NSMakePoint(mid.x + k * dx, mid.y + k * dy);
}

#pragma mark - Drawing

// A satellite: its body, a square, between two solar panels; edged with the map's paper so that it reads on land and sea.
- (void)drawSatelliteAt:(NSPoint)p size:(double)r colour:(NSColor *)colour alpha:(CGFloat)alpha {
    const MapPalette &pal = paletteAt(_look.palette);
    NSBezierPath *m = [NSBezierPath bezierPath];
    [m appendBezierPathWithRect:NSMakeRect(p.x - 0.36 * r, p.y - 0.45 * r, 0.72 * r, 0.9 * r)];
    [m appendBezierPathWithRect:NSMakeRect(p.x - 1.35 * r, p.y - 0.3 * r, 0.8 * r, 0.6 * r)];
    [m appendBezierPathWithRect:NSMakeRect(p.x + 0.55 * r, p.y - 0.3 * r, 0.8 * r, 0.6 * r)];
    [m moveToPoint:NSMakePoint(p.x - 0.55 * r, p.y)];
    [m lineToPoint:NSMakePoint(p.x + 0.55 * r, p.y)];
    m.lineWidth = 2.4;
    [paper(pal, 0.75 * alpha) setStroke];
    [m stroke];
    [[colour colorWithAlphaComponent:alpha] setFill];
    [m fill];
    m.lineWidth = 0.8;
    [[colour colorWithAlphaComponent:alpha] setStroke];
    [m stroke];
}

// How high it stands: a line from it down to the place under it, marked by a dot.
- (void)drawSatelliteHeight:(const ADIFMapSatellite &)s from:(NSPoint)p colour:(NSColor *)colour {
    const NSPoint under = [self viewPointForLon:s.lon lat:s.lat];
    if (under.x < -1e5) return;  // that place is behind the globe
    NSBezierPath *line = [NSBezierPath bezierPath];
    [line moveToPoint:p];
    [line lineToPoint:under];
    line.lineWidth = 1;
    [[colour colorWithAlphaComponent:0.7] setStroke];
    [line stroke];
    [[colour colorWithAlphaComponent:0.9] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(under.x - 1.5, under.y - 1.5, 3, 3)] fill];
}

// How its height makes its coverage: a cone of light from it down to its footprint's edge, as far as that is on this side of the globe:
// eight spokes, which show it from any side, and from the side its outline.
- (void)drawSatelliteCone:(const ADIFMapSatellite &)s from:(NSPoint)p colour:(NSColor *)colour {
    const double radius = footprintDegrees(s);
    if (!(radius > 0)) return;
    std::vector<NSPoint> all = {p};
    const auto edge = adif::capCircle(s.lat, s.lon, radius);  // the first point again at the end
    NSBezierPath *spokes = [NSBezierPath bezierPath];
    for (size_t k = 0; k + 1 < edge.size(); ++k) {
        const NSPoint at = [self viewPointForLon:edge[k].first lat:edge[k].second];
        if (!(at.x > -1e5)) continue;
        all.push_back(at);
        if (k % std::max<size_t>(1, (edge.size() - 1) / 8)) continue;
        [spokes moveToPoint:p];
        [spokes lineToPoint:at];
    }
    if (all.size() < 4) return;
    spokes.lineWidth = 1;
    [[colour colorWithAlphaComponent:0.4] setStroke];
    [spokes stroke];
    // The outline round the footprint and the satellite (Andrew's monotone chain), the satellite's two sides in it lined.
    std::sort(all.begin(), all.end(), [](NSPoint a, NSPoint b) { return a.x < b.x || (a.x == b.x && a.y < b.y); });
    auto turns = [](NSPoint o, NSPoint a, NSPoint b) { return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x); };
    std::vector<NSPoint> hull;
    for (int side = 0; side < 2; ++side) {
        const size_t from = hull.size();
        for (const NSPoint &at : all) {
            while (hull.size() >= from + 2 && turns(hull[hull.size() - 2], hull.back(), at) <= 0) hull.pop_back();
            hull.push_back(at);
        }
        hull.pop_back();
        std::reverse(all.begin(), all.end());
    }
    const auto top = std::find_if(hull.begin(), hull.end(), [&](NSPoint at) { return NSEqualPoints(at, p); });
    if (hull.size() < 3 || top == hull.end()) return;  // over its own footprint: you look down the cone, the spokes show it
    const size_t i = (size_t)(top - hull.begin()), n = hull.size();
    NSBezierPath *cone = [NSBezierPath bezierPath], *sides = [NSBezierPath bezierPath];
    [cone moveToPoint:hull[0]];
    for (size_t k = 1; k < n; ++k) [cone lineToPoint:hull[k]];
    [cone closePath];
    [[colour colorWithAlphaComponent:0.12] setFill];
    [cone fill];
    [sides moveToPoint:hull[(i + n - 1) % n]];
    [sides lineToPoint:p];
    [sides lineToPoint:hull[(i + 1) % n]];
    sides.lineWidth = 1;
    [[colour colorWithAlphaComponent:0.6] setStroke];
    [sides stroke];
}

// An arrow at the view's edge, toward a satellite too far out to show.
- (void)drawSatelliteArrowAt:(NSPoint)p size:(double)r turned:(double)a colour:(NSColor *)colour {
    auto at = [&](double along, double across) {
        return NSMakePoint(p.x + along * std::cos(a) - across * std::sin(a), p.y + along * std::sin(a) + across * std::cos(a));
    };
    NSBezierPath *m = [NSBezierPath bezierPath];
    [m moveToPoint:at(1.5 * r, 0)];
    [m lineToPoint:at(-0.9 * r, 1.1 * r)];
    [m lineToPoint:at(-0.3 * r, 0)];
    [m lineToPoint:at(-0.9 * r, -1.1 * r)];
    [m closePath];
    m.lineWidth = 2.4;
    [paper(paletteAt(_look.palette), 0.75) setStroke];
    [m stroke];
    [colour setFill];
    [m fill];
}

// Every working satellite's footprint but the chosen one's (drawn over them), in its type's colour: a type's are shaded as one, so that where
// many overlap the map still shows, and each one's edge is a line. While the map is moved, the edges alone and rougher: a hundred of
// them shaded take 40 ms, their edges so 8.
- (void)drawSatelliteCoverage:(size_t)chosen {
    MAP_INTERVAL("drawSatelliteCoverage");
    const MapPalette &pal = paletteAt(_look.palette);
    const bool globe = [self globe], moving = self.gesturing;
    NSGraphicsContext *context = NSGraphicsContext.currentContext;
    const BOOL smooth = context.shouldAntialias;
    context.shouldAntialias = !moving;
    for (const unsigned kind : kTypes) {
        NSBezierPath *area = [NSBezierPath bezierPath], *edges = [NSBezierPath bezierPath];
        area.windingRule = NSWindingRuleNonZero;
        for (size_t i = 0; i < _satellites.size(); ++i) {
            const ADIFMapSatellite &s = _satellites[i];
            const double radius = footprintDegrees(s);
            if (i == chosen || s.inactive || s.kind != kind || !(radius > 0)) continue;
            const auto edge = adif::capCircle(s.lat, s.lon, radius, moving ? 6 : 3);
            if (!moving && globe) [area appendBezierPath:[self viewPath:edge close:YES wraps:NO]];
            else if (!moving)
                for (const auto &shape : adif::capShapes(s.lat, s.lon, radius)) [area appendBezierPath:[self viewPath:shape close:YES wraps:NO]];
            [edges appendBezierPath:[self viewPath:edge close:NO wraps:YES]];
        }
        if (edges.empty) continue;
        NSColor *colour = typeInk(pal, kind);
        [[colour colorWithAlphaComponent:0.13] setFill];
        [area fill];
        edges.lineWidth = 1;
        [[colour colorWithAlphaComponent:0.75] setStroke];
        [edges stroke];
    }
    context.shouldAntialias = smooth;
}

// The chosen satellite's footprint (where it is above the horizon) and, on the ground, its track: the last ten minutes faint, the next
// orbit dashed.
- (void)drawSatelliteShapes:(const ADIFMapSatellite &)s {
    const MapPalette &pal = paletteAt(_look.palette);
    const double radius = footprintDegrees(s);
    if ((_look.satelliteFootprint || _look.satelliteCoverage) && radius > 0) {
        NSColor *colour = typeInk(pal, s.kind);
        const auto edge = adif::capCircle(s.lat, s.lon, radius);
        [[colour colorWithAlphaComponent:0.24] setFill];
        if ([self globe]) {
            [[self viewPath:edge close:YES wraps:NO] fill];
        } else {
            for (const auto &shape : adif::capShapes(s.lat, s.lon, radius)) [[self viewPath:shape close:YES wraps:NO] fill];
        }
        NSBezierPath *line = [self viewPath:edge close:NO wraps:YES];
        line.lineWidth = 2.5;
        [colour setStroke];
        [line stroke];
    }
    if (!_look.satelliteTrack || _satelliteTrack.catalog != s.catalog || [self satellitesRinged]) return;
    NSBezierPath *past = [self viewPath:_satelliteTrack.past close:NO wraps:YES], *next = [self viewPath:_satelliteTrack.next close:NO wraps:YES];
    past.lineWidth = next.lineWidth = 1.5;
    [chosenInk(pal, 0.4) setStroke];
    [past stroke];
    const CGFloat dash[] = {5, 4};
    [next setLineDash:dash count:2 phase:0];
    [chosenInk(pal, 0.9) setStroke];
    [next stroke];
}

- (void)drawSatellites:(MapDrawCtx &)d {
    MAP_INTERVAL("drawSatellites");
    if (!_look[kLayerSatellites].show || _satellites.empty()) return;
    const MapPalette &pal = *d.pal;
    const size_t none = (size_t)-1;
    const size_t chosen = _selected.kind == ADIFMapHit::Satellite && _selected.index < _satellites.size() ? _selected.index : none;
    const size_t hovered = _hover.kind == ADIFMapHit::Satellite && _hover.index < _satellites.size() ? _hover.index : none;
    if (_look.satelliteCoverage) [self drawSatelliteCoverage:chosen];
    if (chosen != none) [self drawSatelliteShapes:_satellites[chosen]];
    CGContextRestoreGState(d.ctx);  // outside the world's clip: in space, and a marker or name at the world's edge
    const bool inOrbit = [self satellitesInOrbit], ringed = [self satellitesRinged];
    if (inOrbit)
        for (size_t i = 0; i < _satellites.size(); ++i) {
            const bool lit = i == chosen || i == hovered;
            if (!ringed && !lit) continue;  // closer in, a hundred rings would hide the map
            NSBezierPath *ring = [NSBezierPath bezierPath];
            [self appendPieces:adif::projectSpace(_pr, _satellites[i].orbit) to:ring transform:[self viewTransform]];
            ring.lineWidth = lit ? 1.6 : 0.7;
            [lit ? chosenInk(pal, i == chosen ? 0.95 : 0.6) : ink(pal, 0.16) setStroke];
            [ring stroke];
        }
    // The chosen one and the one under the pointer first in the names' order, so that theirs always show, and last drawn, on top.
    std::vector<size_t> order;
    for (size_t i : {chosen, hovered})
        if (i != none && (order.empty() || order[0] != i)) order.push_back(i);
    for (size_t i = 0; i < _satellites.size(); ++i)
        if (i != chosen && i != hovered) order.push_back(i);
    struct Name {
        size_t of;
        NSRect box;
    };
    const double r = kMarker * _look.marker;
    NSShadow *halo = [[NSShadow alloc] init];
    halo.shadowColor = paper(pal, 0.9);
    halo.shadowBlurRadius = 2;
    NSDictionary *plain = @{NSFontAttributeName : [NSFont systemFontOfSize:theme::footnote().pointSize * _look.textScale],
                            NSForegroundColorAttributeName : ink(pal, 0.9), NSShadowAttributeName : halo};
    NSDictionary *bold = @{NSFontAttributeName : [NSFont systemFontOfSize:11 * _look.textScale weight:NSFontWeightSemibold],
                           NSForegroundColorAttributeName : chosenInk(pal), NSShadowAttributeName : halo};
    std::vector<Name> names;
    for (size_t i : order) {
        SatelliteSeen seen = SatelliteSeen::No;
        double turned = 0;
        const NSPoint p = [self satellitePoint:_satellites[i] seen:&seen turned:&turned];
        const bool lit = i == chosen || i == hovered;
        if (seen == SatelliteSeen::No || (seen == SatelliteSeen::Behind && !lit) || (!lit && !_look[kLayerSatellites].labels)) continue;
        const NSSize size = [ADIFString(_satellites[i].name) sizeWithAttributes:lit ? bold : plain];
        NSRect box = NSMakeRect(p.x + 1.5 * r + 3, p.y - size.height / 2, size.width, size.height);
        if (NSMaxX(box) > NSMaxX(d.b) - 2 || (seen == SatelliteSeen::PastEdge && NSIntersectsRect(box, _legendFrame))) box.origin.x = p.x - 1.5 * r - 3 - size.width;  // the view or the legend is there
        const bool taken = std::any_of(names.begin(), names.end(), [&](const Name &n) { return NSIntersectsRect(NSInsetRect(n.box, -2, 0), box); });
        if (!taken || lit) names.push_back({i, box});
    }
    for (auto it = order.rbegin(); it != order.rend(); ++it) {
        SatelliteSeen seen = SatelliteSeen::No;
        double turned = 0;
        const NSPoint p = [self satellitePoint:_satellites[*it] seen:&seen turned:&turned];
        if (seen == SatelliteSeen::No) continue;
        const bool lit = *it == chosen || *it == hovered;
        NSColor *colour = lit ? chosenInk(pal) : typeInk(pal, _satellites[*it].kind);
        if (inOrbit && seen == SatelliteSeen::Here && *it == chosen && _look.satelliteFootprint) [self drawSatelliteCone:_satellites[*it] from:p colour:typeInk(pal, _satellites[*it].kind)];
        if (inOrbit && seen == SatelliteSeen::Here && (!ringed || lit)) [self drawSatelliteHeight:_satellites[*it] from:p colour:colour];
        if (seen == SatelliteSeen::PastEdge) [self drawSatelliteArrowAt:p size:r turned:turned colour:colour];
        else [self drawSatelliteAt:p size:lit ? 1.25 * r : r colour:colour alpha:seen == SatelliteSeen::Behind ? kBehind : _satellites[*it].inactive ? kInactive : 1];
    }
    for (const Name &n : names)
        [ADIFString(_satellites[n.of].name) drawAtPoint:n.box.origin withAttributes:n.of == chosen || n.of == hovered ? bold : plain];
    CGContextSaveGState(d.ctx);
    [d.world addClip];
}

#pragma mark - The legend and the hit test

- (void)satellitesLegend:(std::vector<ADIFLegendRow> &)rows {
    if (!_look[kLayerSatellites].show) return;
    rows.push_back({LegendMark::Heading, nil, _satellites.empty() ? self.satellitesFiltered ? tr("Satellites: none now") : tr("Satellites: not fetched yet") : tr("Satellites")});
    if (_satellites.empty()) return;
    const MapPalette &pal = paletteAt(_look.palette);
    for (const unsigned kind : kTypes)
        if (std::any_of(_satellites.begin(), _satellites.end(), [&](const ADIFMapSatellite &s) { return s.kind == kind && !s.inactive; }))
            rows.push_back({LegendMark::Satellite, typeInk(pal, kind), typeName(kind)});
    if (std::any_of(_satellites.begin(), _satellites.end(), [](const ADIFMapSatellite &s) { return s.inactive; }))
        rows.push_back({LegendMark::Satellite, [typeInk(pal, 0) colorWithAlphaComponent:kInactive], tr("not active")});
    if (_look.satelliteCoverage) rows.push_back({LegendMark::SatelliteFootprint, ink(pal, 0.75), tr("coverage: where each is up")});
    else if (_look.satelliteFootprint) rows.push_back({LegendMark::SatelliteFootprint, nil, tr("chosen: its footprint")});
    if (_look.satelliteTrack) rows.push_back({LegendMark::SatelliteTrack, nil, tr("chosen: its next orbit")});
    const ADIFMapSatelliteNotes &n = _satelliteNotes;
    if (n.name.empty()) return;
    rows.push_back({LegendMark::Heading, nil, n.name});
    for (const std::string &line : n.lines) rows.push_back({LegendMark::Text, nil, line});
    if (n.elements.empty()) return;
    rows.push_back({LegendMark::Disclosure, ink(paletteAt(_look.palette), 0.75), tr("The six elements"), "satellite.elements", !n.open});
    if (n.open)
        for (const std::string &line : n.elements) rows.push_back({LegendMark::Text, nil, line});
}

- (void)drawSatelliteLegendMark:(LegendMark)mark colour:(NSColor *)colour at:(NSPoint)p {
    const MapPalette &pal = paletteAt(_look.palette);
    if (mark == LegendMark::Satellite) return [self drawSatelliteAt:p size:3.8 colour:colour ?: ink(pal) alpha:1];
    NSBezierPath *m = [NSBezierPath bezierPath];
    m.lineWidth = 1.5;
    if (mark == LegendMark::SatelliteFootprint) {
        [m appendBezierPathWithOvalInRect:NSMakeRect(p.x - 5, p.y - 5, 10, 10)];
        [[colour ?: chosenInk(pal) colorWithAlphaComponent:0.13] setFill];
        [m fill];
    } else {
        [m moveToPoint:NSMakePoint(p.x - 6, p.y)];
        [m lineToPoint:NSMakePoint(p.x + 6, p.y)];
        const CGFloat dash[] = {3, 2};
        [m setLineDash:dash count:2 phase:0];
    }
    [colour ?: chosenInk(pal, 0.9) setStroke];
    [m stroke];
}

- (BOOL)hitSatellite:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    if (!_look[kLayerSatellites].show) return NO;
    double best = 9 * std::max(1.0, _look.marker);
    bool found = false;
    for (size_t i = 0; i < _satellites.size(); ++i) {
        SatelliteSeen seen = SatelliteSeen::No;
        double turned = 0;
        const NSPoint at = [self satellitePoint:_satellites[i] seen:&seen turned:&turned];
        if (seen != SatelliteSeen::Here && seen != SatelliteSeen::PastEdge) continue;  // behind the globe: what is in front of it
        const double from = std::hypot(at.x - p.x, at.y - p.y);
        if (from < best) best = from, found = true, h.kind = ADIFMapHit::Satellite, h.index = i;
    }
    return found;
}

// Each satellite drawn: its catalog number, name, place, height, how it is seen ("here", "behind", "edge", "no"), where in the view, its
// orbit's points and its type.
- (NSString *)satellitesForTests {
    static const char *const kSeen[] = {"no", "here", "behind", "edge"};
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (const ADIFMapSatellite &s : _satellites) {
        SatelliteSeen seen = SatelliteSeen::No;
        double turned = 0;
        const NSPoint p = [self satellitePoint:s seen:&seen turned:&turned];
        [out addObject:[NSString stringWithFormat:@"%lld\t%s\t%.5f\t%.5f\t%.1f\t%s\t%.2f\t%.2f\t%zu\t%u", s.catalog, s.name.c_str(), s.lon, s.lat,
                                                  s.heightKm, kSeen[(int)seen], p.x, p.y, s.orbit.size(), s.kind]];
    }
    return [out componentsJoinedByString:@"\n"];
}

@end

#pragma mark - What the Map follows

namespace map {

namespace {

constexpr double kRingsFor = 600;     // an orbit's ring, still in space, is worked out again this often (it turns by under 0.1 degrees)
constexpr double kPastMinutes = 10;   // the track behind the chosen satellite
constexpr int kRingSteps = 120, kPastSteps = 20;
constexpr int kFactsEvery = 5;        // the selected panel's facts, in seconds

// An orbit as it lies in space (TEME, km), once round from when it was worked out.
struct Ring {
    double at = 0;     // Unix seconds
    double epoch = 0;  // of the elements it was made from
    std::vector<std::array<double, 3>> points;
};
std::map<long long, Ring> rings;
int factsIn = 0;

double unixNow() { return [[NSDate date] timeIntervalSince1970]; }

const std::vector<std::array<double, 3>> &ringOf(const satellites::Satellite &s, double now) {
    Ring &ring = rings[s.elements.catalog];
    if (!ring.points.empty() && ring.epoch == s.elements.epochJd && std::fabs(now - ring.at) < kRingsFor) return ring.points;
    ring = {now, s.elements.epochJd, {}};
    const double from = adif::sat::julianOfUnix(now), period = s.orbit.periodMinutes() / 1440;
    for (int i = 0; i <= kRingSteps; ++i) {
        std::array<double, 3> r;
        double v[3];
        if (s.orbit.teme(from + period * i / kRingSteps, r.data(), v)) ring.points.push_back(r);
    }
    return ring.points;
}

// Where one is drawn in space: at its true height, or at a representative one (adif::liftedPoint).
adif::SpacePoint inSpace(const double teme[3], double jd, bool toScale) {
    double f[3];
    adif::sat::earthFixed(teme, jd, f);
    const adif::SpacePoint at{f[0] / kEarthKm, f[1] / kEarthKm, f[2] / kEarthKm};
    return toScale ? at : adif::liftedPoint(at);
}

std::vector<std::pair<double, double>> pathOf(const adif::sat::Orbit &orbit, double from, double to, int steps) {
    std::vector<std::pair<double, double>> out;
    for (int i = 0; i <= steps; ++i) {
        adif::sat::Geo g;
        if (orbit.where(from + (to - from) * i / steps, &g)) out.emplace_back(g.lon, g.lat);
    }
    return out;
}

// Every satellite the filters keep, where it is now: at first those that work (all, until SatNOGS's list is known).
void placeSatellites() {
    const double now = unixNow(), jd = adif::sat::julianOfUnix(now);
    adif::sat::Geo station;
    const bool home = !mw.home.empty() && adif::gridToLatLon(mw.home, &station.lat, &station.lon);
    const bool rounds = mw.view.look.satelliteOrbits && settings::mapProjection.get() == 3;
    const bool toScale = settings::mapSatelliteHeight.get() == 1;
    const long long chosen = chosenSatellite();
    bool left = false;  // the filter left one out
    std::vector<ADIFMapSatellite> list;
    ADIFMapSatelliteTrack track;
    for (const satellites::Satellite &s : satellites::all()) {
        if (!satelliteStatePasses(s)) {
            left = true;
            continue;
        }
        double r[3], v[3];
        if (!s.orbit.teme(jd, r, v)) continue;  // decayed, or its elements too old to place it
        const adif::sat::Geo at = adif::sat::subPoint(r, jd);
        if (!std::isfinite(at.lat) || !std::isfinite(at.lon) || !(at.heightKm > 0)) continue;
        ADIFMapSatellite m;
        m.catalog = s.elements.catalog, m.name = s.name;
        m.lat = at.lat, m.lon = at.lon, m.heightKm = at.heightKm, m.footprintKm = adif::sat::footprintKm(at.heightKm);
        m.at = inSpace(r, jd, toScale);
        if (const adif::sat::Transmitter *main = adif::sat::mainTransmitter(s.transmitters)) m.kind = adif::sat::kindOf(*main);
        m.inactive = satellites::stateOf(s) == adif::sat::State::Inactive;
        if (home) m.fromStation = true, m.look = adif::sat::lookFrom(station, r, v, jd);
        // One chosen stays when it sets: "above my horizon" says which come, not that the one you follow goes.
        if (!satellitePasses(s, m.look.elevation, home) && !(m.catalog == chosen && satelliteFilter() == "above")) {
            left = true;
            continue;
        }
        if (rounds)
            for (const std::array<double, 3> &p : ringOf(s, now)) m.orbit.push_back(inSpace(p.data(), jd, toScale));  // turned as the Earth is now
        if (m.catalog == chosen && mw.view.look.satelliteTrack) {
            const double period = s.orbit.periodMinutes();
            track.catalog = chosen;
            track.past = pathOf(s.orbit, jd - kPastMinutes / 1440, jd, kPastSteps);
            track.next = pathOf(s.orbit, jd, jd + period / 1440, 180);
        }
        list.push_back(std::move(m));
    }
    mw.view.satellitesFiltered = left;
    std::vector<long long> were, are;
    for (const ADIFMapSatellite &s : mw.view.satellites) were.push_back(s.catalog);
    for (const ADIFMapSatellite &s : list) are.push_back(s.catalog);
    [mw.view setSatellites:std::move(list) track:std::move(track)];
    if (were != are) queueViewList();  // the list's rows and its tab's count
    satelliteInHand();
}

void tick() {
    placeSatellites();
    followStep();
    if (++factsIn < kFactsEvery) return;
    factsIn = 0;
    workOutPasses();
    satelliteFactsChanged();
    refreshSatelliteCells();
}

}  // namespace

long long chosenSatellite() {
    const ADIFMapHit &hit = mw.view.selectedHit;
    return hit.kind == ADIFMapHit::Satellite && hit.index < mw.view.satellites.size() ? mw.view.satellites[hit.index].catalog : -1;
}

void chooseSatellite(long long catalog) {
    const bool was = mw.choosingFromList;
    mw.choosingFromList = true;  // chosen again, not by a click: the list stays as it is
    for (size_t i = 0; i < mw.view.satellites.size(); ++i) {
        if (mw.view.satellites[i].catalog != catalog) continue;
        ADIFMapHit h;
        h.kind = ADIFMapHit::Satellite, h.index = i;
        [mw.view selectHit:h];
        break;
    }
    mw.choosingFromList = was;
}

void satelliteFactsChanged() {
    if (chosenSatellite() < 0) return;
    mw.chosen = describe(mw.view.selectedHit);
    showContact(mw.view.selectedHit, mw.chosen);
}

void updateSatellites() {
    ADIF_ASSERT_MAIN("the Map's satellites");
    if (!mapShown() || !settings::mapSatellites.get()) return stopSatellites();
    satellites::setWanted(satellites::Client::Map, true);
    if (!mw.satelliteTimer) mw.satelliteTimer = ui::every(1, nil, ^(NSTimer *) { tick(); });
    placeSatellites();
    workOutPasses();
}

void stopSatellites() {
    satellites::setWanted(satellites::Client::Map, false);
    [mw.satelliteTimer invalidate];
    mw.satelliteTimer = nil;
    rings.clear();
    [mw.view setSatellites:{} track:{}];
    satelliteInHand();
}

void observeSatellites() {
    ui::observeOnMain(ADIFSatellitesChangedNotification, nil, nil, ^(NSNotification *) {
        if (!mw.satelliteTimer) return;
        const bool none = mw.view.satellites.empty();
        placeSatellites();
        workOutPasses();
        fillSatellitePopup();
        if (none) setStatus(satellites::status());  // they came, or why they didn't
    });
}

NSView *satelliteBoxes() {
    auto box = [](NSString *title, const settings::Flag *setting, NSString *tip, NSString *ident) {
        NSButton *b = ADIFCheckbox(title, setting->get());
        b.toolTip = T(tip);
        b.identifier = ident;
        __weak NSButton *weak = b;
        ADIFOnAction(b, ^{
            setting->set(weak.state == NSControlStateValueOn);
            applyLook();
        });
        return b;
    };
    mw.satelliteFootprintBox = box(@"Footprint", &settings::mapSatelliteFootprint,
                                   N(@"The chosen satellite's footprint: where on the Earth it is above the horizon now. With your station in it, "
                                     @"the satellite is up for you"),
                                   @"map.satellites.footprint");
    mw.satelliteTrackBox = box(@"Track", &settings::mapSatelliteTrack,
                               N(@"The chosen satellite's path over the ground: its next orbit dashed, its last ten minutes faint"),
                               @"map.satellites.track");
    mw.satelliteCoverageBox = box(@"Coverage of all", &settings::mapSatelliteCoverage,
                                  N(@"The footprint of every satellite shown, in its type's colour (linear, FM, digital): where on the Earth each is above "
                                    @"the horizon now"),
                                  @"map.satellites.coverage");
    mw.satelliteOrbitBox = box(@"At their height on the globe", &settings::mapSatellitesInOrbit,
                               N(@"On the globe: the satellites above the Earth, the higher the farther out, a line down to the place under each. Settings "
                                 @"(Map Display) has the heights: representative, or true to scale. At 0.65× and less, their orbits as rings. An arrow at "
                                 @"the edge points to one too far out to fit"),
                               @"map.satellites.orbit");
    NSStackView *rows = controlRows(@[ mw.satelliteFootprintBox, mw.satelliteTrackBox, mw.satelliteCoverageBox, mw.satelliteOrbitBox ], 4);
    rows.edgeInsets = NSEdgeInsetsMake(0, 14, 0, 0);  // under Satellites, the row above
    rows.identifier = @"map.satellites.boxes";
    mw.satelliteBoxes = rows;
    satelliteBoxesFollow();
    return rows;
}

void satelliteBoxesFollow() {
    if (!mw.satelliteBoxes) return;
    mw.satelliteBoxes.hidden = !settings::mapSatellites.get();  // they say nothing while no satellite shows
    mw.satelliteFootprintBox.state = settings::mapSatelliteFootprint.get() ? NSControlStateValueOn : NSControlStateValueOff;
    mw.satelliteTrackBox.state = settings::mapSatelliteTrack.get() ? NSControlStateValueOn : NSControlStateValueOff;
    mw.satelliteCoverageBox.state = settings::mapSatelliteCoverage.get() ? NSControlStateValueOn : NSControlStateValueOff;
    mw.satelliteOrbitBox.state = settings::mapSatellitesInOrbit.get() ? NSControlStateValueOn : NSControlStateValueOff;
}

}  // namespace map
