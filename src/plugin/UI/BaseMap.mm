// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The world under a small flat map: see BaseMap.h. Its parts: the 1:10m detail, the 1:50m shapes decoded once, a shape's path, and
// the last frames' paths kept, so a redraw (at each key typed) only paints them.
#import "UI/BaseMap.h"

#import "Foundation/MainThread.h"
#import "UI/Theme.h"
#include "adif_world.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <deque>
#include <dlfcn.h>
#include <fstream>
#include <map>
#include <sstream>
#include <string>

namespace basemap {

#pragma mark - The shapes

// map-detail.bin is found beside the plugin's own binary (dladdr).
const adif::MapDetail &detail() {
    static adif::MapDetail detail;
    static bool tried = false;
    if (!tried) {
        tried = true;
        Dl_info info{};
        if (dladdr((const void *)&basemap::detail, &info) && info.dli_fname) {
            std::string path = info.dli_fname;
            path = path.substr(0, path.find_last_of('/')) + "/map-detail.bin";
            std::ifstream in(path, std::ios::binary);
            std::stringstream bytes;
            bytes << in.rdbuf();
            detail.load(bytes.str());
        }
    }
    return detail;
}

namespace {
using Shape = std::vector<std::pair<double, double>>;

constexpr double kDetailScale = 0.04;  // degrees a point: closer in, the 1:50m's corners show, so the 1:10m
constexpr double kStatesScale = 0.25;  // closer in, the states and provinces: about a continent across a small map

double scaleOf(const Frame &f) { return (f.east - f.west) / std::max<CGFloat>(1, NSWidth(f.map)); }

const std::vector<Shape> &shapesOf(adif::MapLayer l) {
    static std::map<int, std::vector<Shape>> kept;
    auto found = kept.find((int)l);
    if (found != kept.end()) return found->second;
    std::vector<Shape> shapes;
    for (size_t i = 0; i < adif::layerShapeCount(l); ++i) shapes.push_back(adif::layerShape(l, i));
    return kept.emplace((int)l, std::move(shapes)).first->second;
}

// Adds a shape at each turn of the world where its box meets the map, leaving out the points too close to the last to be seen.
void add(NSBezierPath *path, const Frame &f, const Shape &shape, bool closed) {
    if (shape.size() < 2) return;
    double w = 999, s = 999, e = -999, n = -999;
    for (const auto &[lon, lat] : shape) w = std::min(w, lon), e = std::max(e, lon), s = std::min(s, lat), n = std::max(n, lat);
    if (n < f.south || s > f.north) return;
    const double kx = NSWidth(f.map) / std::max(1e-6, f.east - f.west), ky = NSHeight(f.map) / std::max(1e-6, f.north - f.south);
    for (double turn = std::ceil((f.west - e) / 360) * 360; w + turn <= f.east; turn += 360) {
        NSPoint last = NSZeroPoint;
        for (size_t i = 0; i < shape.size(); ++i) {
            const double up = (shape[i].second - f.south) * ky;
            const NSPoint at = NSMakePoint(NSMinX(f.map) + (shape[i].first + turn - f.west) * kx,
                                           f.flipped ? NSMaxY(f.map) - up : NSMinY(f.map) + up);
            if (i == 0) [path moveToPoint:at];
            else if (i + 1 < shape.size() && std::abs(at.x - last.x) + std::abs(at.y - last.y) < 0.4) continue;
            else [path lineToPoint:at];
            last = at;
        }
        if (closed) [path closePath];
    }
}

// The frame's paths.
struct Kept {
    Frame frame;
    NSBezierPath *land, *lakes, *borders, *states;
};

const Kept &pathsFor(const Frame &f) {
    static std::deque<Kept> kept;  // the newest first: two maps at most show at once
    for (const Kept &k : kept)
        if (NSEqualRects(k.frame.map, f.map) && k.frame.west == f.west && k.frame.south == f.south && k.frame.east == f.east &&
            k.frame.north == f.north && k.frame.flipped == f.flipped)
            return k;
    Kept k{f, [NSBezierPath bezierPath], [NSBezierPath bezierPath], [NSBezierPath bezierPath], [NSBezierPath bezierPath]};
    k.land.windingRule = k.lakes.windingRule = NSWindingRuleEvenOdd;  // holes are rings of their own
    const double scale = scaleOf(f);
    if (scale < kDetailScale && !detail().empty()) {
        const double web = std::log2(360 / (scale * 256));  // the web map zoom Natural Earth ranks the state lines by
        auto from = [&](NSBezierPath *path, adif::DetailLayer l, bool closed, int most) {
            std::vector<std::vector<size_t>> found;
            for (double turn : {-360.0, 0.0, 360.0}) found.push_back(detail().within(l, f.west + turn, f.south, f.east + turn, f.north));
            std::vector<size_t> all;
            for (const auto &some : found) all.insert(all.end(), some.begin(), some.end());
            std::sort(all.begin(), all.end());
            all.erase(std::unique(all.begin(), all.end()), all.end());
            for (size_t i : all) {
                const adif::DetailShape &shape = detail().shapes(l)[i];
                if (shape.rank <= most) add(path, f, detail().points(l, shape), closed);
            }
        };
        from(k.land, adif::DetailLayer::Land, true, 999);
        from(k.lakes, adif::DetailLayer::Lakes, true, 999);
        from(k.borders, adif::DetailLayer::Borders, false, 999);
        from(k.states, adif::DetailLayer::States, false, (int)((web + 1.5) * 10));
    } else {
        for (const Shape &s : shapesOf(adif::MapLayer::Land50)) add(k.land, f, s, true);
        for (const Shape &s : shapesOf(adif::MapLayer::Lakes50)) add(k.lakes, f, s, true);
        for (const Shape &s : shapesOf(adif::MapLayer::Borders50)) add(k.borders, f, s, false);
        if (scale < kStatesScale)
            for (const Shape &s : shapesOf(adif::MapLayer::States50)) add(k.states, f, s, false);
    }
    for (NSBezierPath *p : {k.land, k.lakes, k.borders, k.states}) p.lineJoinStyle = NSLineJoinStyleRound;
    kept.push_front(k);
    if (kept.size() > 2) kept.pop_back();
    return kept.front();
}
}  // namespace

#pragma mark - Drawing

NSBezierPath *path(const Frame &f, const Shape &shape, bool closed) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    add(path, f, shape, closed);
    return path;
}

void draw(const Frame &f) {
    ADIF_ASSERT_MAIN("a small map's world drawn (basemap::draw)");
    const Kept &k = pathsFor(f);
    NSColor *water = [NSColor.systemBlueColor colorWithAlphaComponent:0.10];
    [water setFill];
    NSRectFillUsingOperation(f.map, NSCompositingOperationSourceOver);
    [NSColor.controlBackgroundColor setFill];  // land and lakes each over the plain ground, not over one another's colour
    [k.land fill];
    [[theme::mapLand() colorWithAlphaComponent:0.28] setFill];
    [k.land fill];
    [NSColor.controlBackgroundColor setFill];
    [k.lakes fill];
    [water setFill];
    [k.lakes fill];
    [[NSColor.labelColor colorWithAlphaComponent:0.35] setStroke];
    k.land.lineWidth = k.lakes.lineWidth = 0.5;
    [k.land stroke];
    [k.lakes stroke];
    [[NSColor.labelColor colorWithAlphaComponent:0.22] setStroke];
    k.states.lineWidth = 0.5;
    [k.states stroke];
    [[NSColor.labelColor colorWithAlphaComponent:0.6] setStroke];
    k.borders.lineWidth = 0.9;
    [k.borders stroke];
}

}  // namespace basemap
