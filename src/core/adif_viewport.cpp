// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The map's view and the least move that brings a place into it: see adif_viewport.h. Its parts: the ranges a view can
// reach, a flat map slid, the globe turned, and the three entry points.
#include "adif_viewport.h"

#include <algorithm>
#include <cmath>

namespace adif {
namespace {

constexpr double kDeg = 3.14159265358979323846 / 180;
constexpr double kRim = 78;  // on the globe, no further than this from its middle: past it the surface is seen almost edge on

struct Range {
    double low, high;
};

double nearestIn(Range r, double at) { return std::clamp(at, r.low, r.high); }

// The part of `wanted` that can be reached; none: the point that can be reached nearest to it.
Range reachable(Range wanted, Range reach) {
    Range r{std::max(wanted.low, reach.low), std::min(wanted.high, reach.high)};
    if (r.low <= r.high) return r;
    const double at = reach.high < wanted.low ? reach.high : reach.low;
    return {at, at};
}

// The view's inside `margin` from its edges; a view too small for that: its middle.
Range inset(double size, double margin) { return margin * 2 <= size ? Range{margin, size - margin} : Range{size / 2, size / 2}; }

bool isCovered(const std::vector<ViewRect> &covered, double x, double y, double room) {
    return std::any_of(covered.begin(), covered.end(), [&](const ViewRect &c) {
        return x > c.left - room && x < c.right + room && y > c.bottom - room && y < c.top + room;
    });
}

// How far the middle can go on an axis: the world's edge stays at the view's, or past it when the world is the smaller.
Range middleReach(double worldLow, double worldHigh, double half, double middle) {
    return 2 * half >= worldHigh - worldLow ? Range{middle, middle} : Range{worldLow + half, worldHigh - half};
}

Viewport slid(const Viewport &v, double lat, double lon, double radius, double margin) {
    double x = 0, y = 0;
    if (!placeInView(v, lat, lon, &x, &y)) return v;
    double minX, minY, maxX, maxY;
    v.pr.bounds(&minX, &minY, &maxX, &maxY);
    const Range cx = middleReach(minX, maxX, v.width / 2 / v.scale, v.cx), cy = middleReach(minY, maxY, v.height / 2 / v.scale, v.cy);
    // Where the place can come to in the view: the middle going east takes it west.
    const Range reachX{x - (cx.high - v.cx) * v.scale, x - (cx.low - v.cx) * v.scale};
    const Range reachY{y - (cy.high - v.cy) * v.scale, y - (cy.low - v.cy) * v.scale};
    const Range inX = reachable(inset(v.width, margin), reachX), inY = reachable(inset(v.height, margin), reachY);
    double toX = nearestIn(inX, x), toY = nearestIn(inY, y);
    // The nearest point clear of what covers the view is straight in, or beside a cover's edge on one axis or both.
    for (double room : {margin / 2 + radius, radius + 1}) {
        std::vector<double> xs{nearestIn(inX, x)}, ys{nearestIn(inY, y)};
        for (const ViewRect &c : v.covered) {
            for (double e : {c.left - room, c.right + room})
                if (e >= inX.low && e <= inX.high) xs.push_back(e);
            for (double e : {c.bottom - room, c.top + room})
                if (e >= inY.low && e <= inY.high) ys.push_back(e);
        }
        double best = HUGE_VAL;
        for (double tx : xs)
            for (double ty : ys)
                if (const double d = std::hypot(tx - x, ty - y); d < best && !isCovered(v.covered, tx, ty, room)) best = d, toX = tx, toY = ty;
        if (best < HUGE_VAL) break;
    }
    Viewport out = v;
    out.cx = nearestIn(cx, v.cx - (toX - x) / v.scale), out.cy = nearestIn(cy, v.cy - (toY - y) / v.scale);
    return out;
}

Viewport turned(const Viewport &v, double lat, double toLon, double radius, double margin) {
    const double lat0 = v.pr.centerLat(), lon0 = v.pr.centerLon();
    auto angleTo = [&](double lon) {
        return std::acos(std::clamp(std::sin(lat0 * kDeg) * std::sin(lat * kDeg) +
                                        std::cos(lat0 * kDeg) * std::cos(lat * kDeg) * std::cos((lon - lon0) * kDeg),
                                    -1.0, 1.0));
    };
    // Right behind, every way is as short and none is the great circle: one a hair off it.
    const double lon = 180 * kDeg - angleTo(toLon) < 1e-6 ? toLon + 1e-3 : toLon, away = angleTo(lon);
    // The globe's middle `t` of the way along the great circle to the place.
    auto at = [&](double t) {
        Viewport out = v;
        const double s = std::sin(away);
        if (t >= 1 || s < 1e-9) {
            out.pr = Projector(Projection::Globe, lat, toLon);
            return out;
        }
        const double a = std::sin((1 - t) * away) / s, b = std::sin(t * away) / s;
        const double x = a * std::cos(lat0 * kDeg) * std::cos(lon0 * kDeg) + b * std::cos(lat * kDeg) * std::cos(lon * kDeg);
        const double y = a * std::cos(lat0 * kDeg) * std::sin(lon0 * kDeg) + b * std::cos(lat * kDeg) * std::sin(lon * kDeg);
        const double z = a * std::sin(lat0 * kDeg) + b * std::sin(lat * kDeg);
        out.pr = Projector(Projection::Globe, std::atan2(z, std::hypot(x, y)) / kDeg, std::atan2(y, x) / kDeg);
        return out;
    };
    const Range inX = inset(v.width, margin), inY = inset(v.height, margin);
    auto good = [&](double t) {
        if ((1 - t) * away > kRim * kDeg) return false;
        const Viewport w = at(t);
        double x = 0, y = 0;
        return placeInView(w, lat, toLon, &x, &y) && x >= inX.low && x <= inX.high && y >= inY.low && y <= inY.high &&
               !isCovered(w.covered, x, y, margin / 2 + radius);
    };
    // The first place along the way that will do: looked for a quarter of a degree at a time, then closed in on.
    const int steps = std::max(1, (int)std::ceil(away / kDeg * 4));
    for (int i = 1; i <= steps; ++i) {
        double high = (double)i / steps, low = (double)(i - 1) / steps;
        if (!good(high)) continue;
        for (int k = 0; k < 24; ++k) (good((low + high) / 2) ? high : low) = (low + high) / 2;
        return at(high);
    }
    return at(1);  // a view too small, or its middle covered: the place in the middle
}

}  // namespace

bool placeInView(const Viewport &v, double lat, double lon, double *x, double *y) {
    double px = 0, py = 0;
    if (!v.pr.forward(lon, lat, &px, &py)) return false;
    *x = v.width / 2 + (px - v.cx) * v.scale, *y = v.height / 2 + (py - v.cy) * v.scale;
    return true;
}

bool inView(const Viewport &v, double lat, double lon, double radius) {
    double x = 0, y = 0;
    return placeInView(v, lat, lon, &x, &y) && x >= radius && x <= v.width - radius && y >= radius && y <= v.height - radius &&
           !isCovered(v.covered, x, y, radius);
}

Viewport broughtIn(const Viewport &v, double lat, double lon, double radius, double margin) {
    if (!(v.scale > 0) || !(v.width > 0) || !(v.height > 0) || inView(v, lat, lon, radius)) return v;
    return v.pr.kind() == Projection::Globe ? turned(v, lat, lon, radius, margin) : slid(v, lat, lon, radius, margin);
}

}  // namespace adif
