// SPDX-License-Identifier: GPL-3.0-or-later

// What the Interactive Map's drawing keeps between frames, so a frame works out again only what changed: shapes kept on the plane
// once a projection (the worked entities' land, the worked areas, the overlays' outlines, the worked squares, the lines to
// contacts), the lines' ends and colours, Map Detail's paths, the park labels' texts and places, the overlays' names, the legend's
// sums over the log's parks and the program markers' places. Each kept thing is drawn exactly as it was made before (the same
// numbers, in the same order), so the pictures stay the same bytes.
//
// Staleness: each cache's key is written beside it; a cache holds only what can't change without its key changing. The harness
//            checks each (InteractiveMap/Caches.mm: after each change, the picture equals the one drawn with nothing kept).
// Memory:    bounded by the log and the Map's own data: the plane caches hold one projection at a time; Map Detail's paths are an
//            LRU of kDetailPaths.
// Threading: the main thread (the drawing).
#pragma once

#import "Panels/Map/MapView.h"

#include <cstdint>
#include <list>
#include <map>
#include <set>
#include <string>
#include <tuple>
#include <unordered_map>
#include <vector>

namespace mapview {

/// A shape's pieces on the plane (adif::projectShape's, in its order) and the box round their points.
struct PlaneShape {
    std::vector<adif::ShapePiece> pieces;
    double minX = 0, minY = 0, maxX = 0, maxY = 0;
    bool hasPoints = false;
    /// Pieces added after those kept, the box grown round their points.
    void add(std::vector<adif::ShapePiece> &&more) {
        for (adif::ShapePiece &p : more) {
            for (const auto &[x, y] : p.pts) {
                if (!hasPoints) minX = maxX = x, minY = maxY = y, hasPoints = true;
                minX = std::min(minX, x), maxX = std::max(maxX, x), minY = std::min(minY, y), maxY = std::max(maxY, y);
            }
            pieces.push_back(std::move(p));
        }
    }
    /// The box in the view: what a path made of the pieces gives as its bounds (NSZeroRect without points).
    NSRect boundsIn(const ViewTransform &xf) const { return hasPoints ? xf.toView(minX, minY, maxX, maxY) : NSZeroRect; }
    size_t bytes() const {
        size_t n = sizeof *this + pieces.capacity() * sizeof(adif::ShapePiece);
        for (const adif::ShapePiece &p : pieces) n += p.pts.capacity() * sizeof(p.pts[0]);
        return n;
    }
};

/// Pieces thinned for a picture whose texels are `tolerance` apart on the plane, at most (the globe's turn's pictures, MapTurn.mm:
/// half a texel): a point nearer than that to the one kept before it is left out, each piece's last point kept, and a closed piece
/// left with fewer than three left out. 0: the pieces as they are (every frame of the view's own).
inline std::vector<adif::ShapePiece> thinnedPieces(std::vector<adif::ShapePiece> &&pieces, double tolerance) {
    if (!(tolerance > 0)) return std::move(pieces);
    std::vector<adif::ShapePiece> out;
    out.reserve(pieces.size());
    for (adif::ShapePiece &p : pieces) {
        adif::ShapePiece kept;
        kept.closed = p.closed;
        for (size_t i = 0; i < p.pts.size(); ++i) {
            const auto &[x, y] = p.pts[i];
            bool last = i + 1 == p.pts.size();
            if (kept.pts.empty() || last || std::hypot(x - kept.pts.back().first, y - kept.pts.back().second) >= tolerance)
                kept.pts.push_back(p.pts[i]);
        }
        if (kept.pts.size() >= (kept.closed ? 3u : 2u)) out.push_back(std::move(kept));
    }
    return out;
}

/// Pieces cut to a box (minX, minY, maxX, maxY): a closed piece to the part of it inside (Sutherland and Hodgman's clip, edge by
/// edge), an open one to its runs inside (each segment cut to the box, Liang and Barsky's). For the globe's turn's pictures, drawn a
/// tile at a time (MapTurn.mm), so a tile draws the points it shows and not every point of each shape that reaches it: the box is the
/// tile and a margin past what the strokes and their anti-aliasing reach, so the edges the cut makes are never seen.
inline std::vector<adif::ShapePiece> cutPieces(const std::vector<adif::ShapePiece> &pieces, double minX, double minY, double maxX, double maxY) {
    using P = std::pair<double, double>;
    std::vector<adif::ShapePiece> out;
    for (const adif::ShapePiece &p : pieces) {
        if (p.pts.empty()) continue;
        double lo[2] = {p.pts[0].first, p.pts[0].second}, hi[2] = {lo[0], lo[1]};
        for (const P &q : p.pts)
            lo[0] = std::min(lo[0], q.first), hi[0] = std::max(hi[0], q.first), lo[1] = std::min(lo[1], q.second), hi[1] = std::max(hi[1], q.second);
        if (hi[0] < minX || lo[0] > maxX || hi[1] < minY || lo[1] > maxY) continue;  // wholly outside
        if (lo[0] >= minX && hi[0] <= maxX && lo[1] >= minY && hi[1] <= maxY) {  // wholly inside
            out.push_back(p);
            continue;
        }
        if (p.closed) {
            std::vector<P> poly = p.pts, next;
            for (int edge = 0; edge < 4 && !poly.empty(); ++edge) {
                auto inside = [&](const P &q) {
                    return edge == 0 ? q.first >= minX : edge == 1 ? q.first <= maxX : edge == 2 ? q.second >= minY : q.second <= maxY;
                };
                auto cross = [&](const P &a, const P &b) {
                    double t = edge < 2 ? ((edge == 0 ? minX : maxX) - a.first) / (b.first - a.first)
                                        : ((edge == 2 ? minY : maxY) - a.second) / (b.second - a.second);
                    return P{a.first + (b.first - a.first) * t, a.second + (b.second - a.second) * t};
                };
                next.clear();
                for (size_t i = 0; i < poly.size(); ++i) {
                    const P &a = poly[i], &b = poly[(i + 1) % poly.size()];
                    bool ia = inside(a), ib = inside(b);
                    if (ia) next.push_back(a);
                    if (ia != ib) next.push_back(cross(a, b));
                }
                poly.swap(next);
            }
            if (poly.size() >= 3) out.push_back({std::move(poly), true});
            continue;
        }
        adif::ShapePiece run;
        for (size_t i = 0; i + 1 < p.pts.size(); ++i) {
            P a = p.pts[i], b = p.pts[i + 1];
            double t0 = 0, t1 = 1, dx = b.first - a.first, dy = b.second - a.second;
            bool keep = true;
            for (auto [pp, qq] :
                 {std::pair{-dx, a.first - minX}, std::pair{dx, maxX - a.first}, std::pair{-dy, a.second - minY}, std::pair{dy, maxY - a.second}}) {
                if (pp == 0) {
                    if (qq < 0) keep = false;
                    continue;
                }
                double r = qq / pp;
                if (pp < 0) t0 = std::max(t0, r);
                else t1 = std::min(t1, r);
            }
            if (!keep || t0 > t1) {
                if (run.pts.size() > 1) out.push_back(std::move(run));
                run = {};
                continue;
            }
            P s{a.first + dx * t0, a.second + dy * t0}, e{a.first + dx * t1, a.second + dy * t1};
            if (run.pts.empty() || run.pts.back() != s) {
                if (run.pts.size() > 1) out.push_back(std::move(run));
                run = {};
                run.pts.push_back(s);
            }
            run.pts.push_back(e);
            if (t1 < 1) {
                out.push_back(std::move(run));
                run = {};
            }
        }
        if (run.pts.size() > 1) out.push_back(std::move(run));
    }
    return out;
}

/// What shapes kept on the plane were projected with: the projection and, on the globe, where it is turned (a flat map's centre
/// changes nothing, but it is kept too: it changes only with home).
struct ProjectionKey {
    int kind = -1;
    double lat = 0, lon = 0;
    bool operator==(const ProjectionKey &o) const { return kind == o.kind && lat == o.lat && lon == o.lon; }
    bool operator!=(const ProjectionKey &o) const { return !(*this == o); }
};
inline ProjectionKey projectionKey(const adif::Projector &pr) { return {(int)pr.kind(), pr.centerLat(), pr.centerLon()}; }

/// Shapes kept on the plane by an id, for one projection at a time. Stale: the projection (a new one drops them all); the shapes
/// themselves are the Map's own data (the overlays, the map subunits, a square's grid), which never change.
template <typename Id> struct KeptOnPlane {
    ProjectionKey key;
    std::unordered_map<Id, PlaneShape> shapes;
    /// The shapes for this projection: all of them dropped when it isn't the one they were made for.
    void use(const adif::Projector &pr) {
        if (ProjectionKey k = projectionKey(pr); k != key) shapes.clear(), key = k;
    }
    size_t bytes() const {
        size_t n = sizeof *this + shapes.bucket_count() * sizeof(void *);
        for (const auto &[id, s] : shapes) n += sizeof(id) + s.bytes() + 2 * sizeof(void *);
        return n;
    }
};

/// A line to a contact: its ends and its colour (drawLines).
struct KeptLine {
    double fromLat = 0, fromLon = 0, toLat = 0, toLon = 0;
    NSColor *colour = nil;
    NSColor *stroke = nil;  // the colour at the lines' strength (KeptLines::strokeStrength)
};

/// The lines to contacts. `lines` stale: the log (setData's count: the filters and the workflow come through it), home, Colour by,
/// the palette (the Night palette is one), the log's band counts (the colour-blind safe palette's band colours). `shapes` (the
/// flat maps only: on the globe every turn changes them) stale: `lines`, and the projection.
struct KeptLines {
    std::tuple<int, bool, double, double, int, int, size_t> key{-1, false, 0, 0, 0, 0, 0};
    bool made = false;
    std::vector<KeptLine> lines;
    CGFloat strokeStrength = -1;  // the strength (Map Display's line opacity) the strokes' colours are for
    ProjectionKey projectedFor;
    bool projected = false;
    std::vector<PlaneShape> shapes;  // lines[i]'s great circle on the plane
    size_t bytes() const {
        size_t n = sizeof *this + lines.capacity() * sizeof(KeptLine) + shapes.capacity() * sizeof(PlaneShape);
        for (const PlaneShape &s : shapes) n += s.bytes() - sizeof s;
        return n;
    }
};

/// A Map Detail path (detailPath's, on the plane), by what it was made from: the projection, the layer, polygons or lines, and
/// the shapes in it (the shapes in view that the zoom keeps, in the file's order). Stale: any of those; Map Detail itself is read
/// once and never changes.
struct KeptDetailPath {
    ProjectionKey projection;
    int layer = 0;
    bool polygons = false;
    std::vector<size_t> shapes;
    CGPathRef path = nullptr;
    size_t points = 0;
};
constexpr size_t kDetailPaths = 12;  // two frames' worth (six layers each): the frame before and this one

/// A park label's text and its size (drawParkLabelsIn). Stale: the park list (its texts) and the text size (the fonts).
struct ParkLabelText {
    NSString *ref = nil, *name = nil;  // the name cut to 34 characters; nil until a label needs it
    NSSize refSize = NSZeroSize, nameSize = NSZeroSize;
};
/// A label placed: its box and its park (an index in the park list), the name under the reference or not.
struct PlacedLabel {
    NSRect box = NSZeroRect;
    size_t park = 0;
    bool named = false;
};
/// The park labels. `texts` stale: the park list, the text size. `placed` stale: the parks' placement (placeParks: the view, the
/// log, the list, the outlines, the layer's boxes, the marker size), the view's bounds and the text size.
struct KeptParkLabels {
    std::tuple<uintptr_t, size_t, double> textsFor{0, 0, 0};
    std::unordered_map<size_t, ParkLabelText> texts;
    std::tuple<size_t, double, double, double, double, double> placedFor{(size_t)-1, 0, 0, 0, 0, 0};
    std::vector<PlacedLabel> placed;
    size_t bytes() const {
        size_t n = sizeof *this + placed.capacity() * sizeof(PlacedLabel) + texts.bucket_count() * sizeof(void *);
        for (const auto &[i, t] : texts) n += sizeof(i) + sizeof t + 2 * sizeof(void *) + 2 * 48 + (t.ref.length + t.name.length) * 2;
        return n;
    }
};

/// An overlay area's name as its label shows it, and its size (drawOverlays). Stale: the text size (by the overlay's font size, in
/// the key); the names are the overlays' own data and are not translated.
struct OverlayName {
    NSString *text = nil;
    NSSize size = NSZeroSize;
};

/// The legend's sums over the log's parks (drawLegend): the other programs in the log, whether a POTA park shows as a triangle, and
/// the parks hunted and activated. Stale: the log, the POTA layer's Show (a park on its badge isn't a triangle), the park list.
struct KeptLegendSums {
    std::tuple<int, bool, uintptr_t, size_t> key{-1, false, 0, 0};
    std::set<std::string> programs;
    bool parks = false;
    bool counted = false;  // hunted and activated worked out (only while the POTA layer shows)
    size_t hunted = 0, activated = 0;
};

/// The log's park and program references' places and whether the POTA layer marks them on its badge instead (drawPrograms). Stale:
/// the log, the POTA layer's Show, the park list.
struct KeptProgramPlace {
    bool placed = false, pinned = false;
    double lat = 0, lon = 0;
};
struct KeptPrograms {
    std::tuple<int, bool, uintptr_t, size_t> key{-1, false, 0, 0};
    std::vector<KeptProgramPlace> places;  // by MapData::parks' index
};

/// Everything kept, one set for each Map view (a newly opened Map starts with none).
struct MapCaches {
    KeptOnPlane<uint64_t> land;      // the map subunits' rings: (area << 32) | ring (drawDxccLand)
    KeptOnPlane<uint64_t> areas;     // the worked areas' regions: (overlay << 32) | area (drawWorkedAreas)
    KeptOnPlane<uint64_t> outlines;  // the overlays' outlines: the area's address (outlineShape)
    KeptOnPlane<std::string> squares;  // a 4-character square's outline (squarePath)
    KeptLines lines;
    std::list<KeptDetailPath> detail;  // the newest first
    KeptParkLabels parkLabels;
    double overlayNamesFor = 0;  // the text size
    std::unordered_map<uint64_t, OverlayName> overlayNames;  // (overlay << 32) | area
    KeptLegendSums legend;
    KeptPrograms programs;
    /// The plane units its shapes on the plane are thinned to (thinnedPieces): 0, the view's own; the globe's turn's pictures, half
    /// their texel (a set of their own for each).
    double thin = 0;
    /// The base map's layers' pieces (projectedLayer's, thinned), by layer and rank, for one projection: the globe's turn's pictures'
    /// own, cut to each tile (cutPieces) where the view's frames draw projectedLayer's whole paths.
    ProjectionKey baseFor;
    std::map<std::pair<int, int>, std::vector<adif::ShapePiece>> base;
    std::map<std::pair<int, int>, size_t> baseNext;  // the next of a layer's shapes to project (all: its count)
    MapCaches() = default;
    MapCaches(const MapCaches &) = delete;  // it owns Map Detail's paths
    MapCaches &operator=(const MapCaches &) = delete;
    ~MapCaches() {
        for (KeptDetailPath &d : detail) CGPathRelease(d.path);
    }
};

}  // namespace mapview
