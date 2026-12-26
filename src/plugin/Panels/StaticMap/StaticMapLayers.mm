// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map's layers: see StaticMapInternal.h. Its parts: the projection, what the menu has chosen, the overlays (each
// overlay's rings decoded once and kept), your QSOs (placed again only when the log changes) and the hunt's spots.
#import "Panels/StaticMap/StaticMapInternal.h"

#import "Foundation/PluginHost.h"
#import "Services/Country.h"
#import "Services/Hunt.h"
#import "UI/Theme.h"
#include "adif_geo.h"
#include "adif_settings.h"
#include "adif_sun.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <string>
#include <vector>

namespace staticmap {

#pragma mark - The projection

namespace {
double centreOf(const Projection &p) { return (p.west + p.east) / 2; }
double near(double lon, double centre) {  // a longitude on the map's side of the date line
    while (lon - centre > 180) lon -= 360;
    while (lon - centre < -180) lon += 360;
    return lon;
}
}  // namespace

NSPoint Projection::point(double lon, double lat) const {
    const double x = near(lon, centreOf(*this));
    return NSMakePoint(NSMinX(map) + (x - west) / std::max(1e-6, east - west) * NSWidth(map),
                       NSMinY(map) + (north - lat) / std::max(1e-6, north - south) * NSHeight(map));
}

void Projection::place(NSPoint p, double *lon, double *lat) const {
    *lon = west + (p.x - NSMinX(map)) / std::max<CGFloat>(1, NSWidth(map)) * (east - west);
    *lat = north - (p.y - NSMinY(map)) / std::max<CGFloat>(1, NSHeight(map)) * (north - south);
}

NSBezierPath *Projection::path(const std::vector<std::pair<double, double>> &ring, bool closed) const {
    NSBezierPath *path = [NSBezierPath bezierPath];
    bool started = false;
    double previous = 0;
    const double centre = centreOf(*this);
    for (const auto &[lon, lat] : ring) {
        const double x = near(lon, centre);
        if (started && std::abs(x - previous) > 180) {  // across the seam: a new piece
            if (closed) [path closePath];
            started = false;
        }
        NSPoint at = point(lon, lat);
        if (!started) [path moveToPoint:at], started = true;
        else [path lineToPoint:at];
        previous = x;
    }
    if (started && closed) [path closePath];
    return path;
}

#pragma mark - What the menu has chosen

namespace {
// A list's items as get() reads it: its default when nothing is kept (items() reads only what is kept).
std::vector<std::string> itemsOf(const settings::Text &key) { return settings::splitItems(key.get(), ','); }

bool listHas(const settings::Text &key, const char *what) {
    const std::vector<std::string> items = itemsOf(key);
    return std::find(items.begin(), items.end(), what) != items.end();
}

void toggle(const settings::Text &key, const char *what, bool keepNone) {
    std::vector<std::string> items = itemsOf(key);
    items.erase(std::remove(items.begin(), items.end(), std::string("none")), items.end());
    auto at = std::find(items.begin(), items.end(), what);
    if (at != items.end()) items.erase(at);
    else items.push_back(what);
    if (items.empty() && keepNone) items.push_back("none");  // empty would read as its default
    key.setItems(items);
}
}  // namespace

bool showing(const char *what) { return listHas(settings::staticMapShow, what); }
bool overlayOn(const char *what) { return listHas(settings::staticMapOverlays, what); }
void toggleShow(const char *what) { toggle(settings::staticMapShow, what, true); }
void toggleOverlay(const char *what) { toggle(settings::staticMapOverlays, what, false); }

bool regionBox(double *west, double *south, double *east, double *north) {
    struct Box {
        const char *id;
        double w, s, e, n;
    };
    // Each continent as the DXCC lists draw it (Greenland in North America, Hawaii in Oceania: past 180 east).
    static const Box boxes[] = {{"world", -180, -60, 180, 80}, {"na", -170, 5, -15, 75},  {"sa", -85, -57, -32, 13},
                                {"eu", -25, 34, 45, 72},        {"af", -20, -36, 55, 38},  {"as", 26, -11, 180, 77},
                                {"oc", 110, -50, 205, 22}};
    const std::string region = settings::staticMapRegion.get();
    if (region == "mine") {
        double w, s, e, n;
        if (std::sscanf(settings::staticMapMyRegion.get().c_str(), "%lf,%lf,%lf,%lf", &w, &s, &e, &n) == 4 && e > w && n > s)
            return *west = w, *south = s, *east = e, *north = n, true;
        return false;
    }
    for (const Box &b : boxes)
        if (region == b.id) return *west = b.w, *south = b.s, *east = b.e, *north = b.n, true;
    return false;
}

double sizeHeight(const std::string &size) { return size == "small" ? 180 : size == "medium" ? 280 : size == "large" ? 420 : 0; }

#pragma mark - The overlays

namespace {
// An overlay's rings, decoded the first time it is drawn and kept.
const std::vector<std::vector<std::pair<double, double>>> &ringsOf(adif::Overlay o) {
    static std::map<int, std::vector<std::vector<std::pair<double, double>>>> kept;
    auto found = kept.find((int)o);
    if (found != kept.end()) return found->second;
    std::vector<std::vector<std::pair<double, double>>> rings;
    for (size_t i = 0; i < adif::overlayCount(o); ++i)
        for (auto &ring : adif::overlayArea(o, i).rings) rings.push_back(std::move(ring));
    return kept.emplace((int)o, std::move(rings)).first->second;
}

void strokeOverlay(const Projection &p, adif::Overlay o, NSColor *colour, CGFloat width, bool dashed) {
    [colour setStroke];
    for (const auto &ring : ringsOf(o)) {
        NSBezierPath *path = p.path(ring, true);
        path.lineWidth = width;
        if (dashed) {
            CGFloat dash[] = {3, 2};
            [path setLineDash:dash count:2 phase:0];
        }
        [path stroke];
    }
}

// The Maidenhead grid: its fields (20° by 10°) while much of the world shows, its squares (2° by 1°) closer in.
void strokeGrid(const Projection &p) {
    const bool squares = p.east - p.west <= 50;
    const double dx = squares ? 2 : 20, dy = squares ? 1 : 10;
    NSBezierPath *lines = [NSBezierPath bezierPath];
    for (double lon = std::floor(p.west / dx) * dx; lon <= p.east; lon += dx) {
        [lines moveToPoint:NSMakePoint(p.point(lon, 0).x, NSMinY(p.map))];
        [lines lineToPoint:NSMakePoint(p.point(lon, 0).x, NSMaxY(p.map))];
    }
    for (double lat = std::floor(p.south / dy) * dy; lat <= p.north; lat += dy) {
        [lines moveToPoint:NSMakePoint(NSMinX(p.map), p.point(p.west, lat).y)];
        [lines lineToPoint:NSMakePoint(NSMaxX(p.map), p.point(p.west, lat).y)];
    }
    lines.lineWidth = 0.5;
    [[theme::faint() colorWithAlphaComponent:0.45] setStroke];
    [lines stroke];
}

// Night now: the map shaded in small cells where the sun is below the horizon.
void shadeNight(const Projection &p) {
    const adif::SunPosition sun = adif::sunAt(NSDate.date.timeIntervalSince1970);
    const CGFloat cell = 6;
    NSBezierPath *night = [NSBezierPath bezierPath];
    for (CGFloat y = NSMinY(p.map); y < NSMaxY(p.map); y += cell)
        for (CGFloat x = NSMinX(p.map); x < NSMaxX(p.map); x += cell) {
            double lon, lat;
            p.place(NSMakePoint(x + cell / 2, y + cell / 2), &lon, &lat);
            if (adif::solarElevation(sun, lat, near(lon, 0)) < 0) [night appendBezierPathWithRect:NSMakeRect(x, y, cell, cell)];
        }
    [[NSColor.blackColor colorWithAlphaComponent:0.2] setFill];
    [night fill];
}
}  // namespace

void drawOverlays(const Projection &p) {
    if (overlayOn("daynight")) shadeNight(p);
    if (overlayOn("grids")) strokeGrid(p);
    if (overlayOn("countries")) strokeOverlay(p, adif::Overlay::Countries, [theme::separator() colorWithAlphaComponent:0.9], 0.6, false);
    if (overlayOn("states")) strokeOverlay(p, adif::Overlay::UsStates, [theme::separator() colorWithAlphaComponent:0.7], 0.5, false);
    if (overlayOn("cqzones")) strokeOverlay(p, adif::Overlay::CqZones, [NSColor.systemPurpleColor colorWithAlphaComponent:0.6], 0.7, true);
    if (overlayOn("ituzones")) strokeOverlay(p, adif::Overlay::ItuZones, [NSColor.systemTealColor colorWithAlphaComponent:0.6], 0.7, true);
}

#pragma mark - Your QSOs and the hunt's spots

namespace {
struct Dot {
    double lat = 0, lon = 0;
    bool confirmed = false;
};

// The active log's QSOs, each where the record says (LAT and LON, a grid square of 6 characters), else at its grid square, else in
// its country; placed again only when the log changes.
const std::vector<Dot> &logDots() {
    static intptr_t buffer = 0;
    static uint64_t edit = UINT64_MAX;
    static std::vector<Dot> dots;
    try {
        NppHandle h = adifhost::scintilla();
        if (buffer == adifhost::buffer() && edit == adifhost::editCount()) return dots;
        buffer = adifhost::buffer(), edit = adifhost::editCount();
        dots.clear();
        const adif::LintResult &lint = adifhost::lint(h);
        if (!adifhost::hasRecords(lint)) return dots;
        const adif::CountryTable &countries = ADIFCountries();
        for (const adif::MapQso &q : adif::mapData(adifhost::text(h), lint.model, adif::MapFilter()).qsos) {
            Dot d;
            d.confirmed = q.confirmed;
            adif::CountryInfo entity;
            if (q.located) d.lat = q.lat, d.lon = q.lon;
            else if (q.grid.size() >= 4 && adif::gridToLatLon(q.grid, &d.lat, &d.lon)) {
            } else if (!countries.empty() && countries.lookup(q.call, &entity) && entity.dxcc) d.lat = entity.lat, d.lon = entity.lon;
            else continue;
            dots.push_back(d);
        }
    } catch (...) {
    }
    return dots;
}
}  // namespace

size_t drawHistory(const Projection &p) {
    const std::vector<Dot> &dots = logDots();
    NSBezierPath *solid = [NSBezierPath bezierPath], *open = [NSBezierPath bezierPath];
    for (const Dot &d : dots) {
        NSPoint at = p.point(d.lon, d.lat);
        if (!NSPointInRect(at, p.map)) continue;
        NSRect r = NSMakeRect(at.x - 2.5, at.y - 2.5, 5, 5);
        if (d.confirmed) [solid appendBezierPathWithOvalInRect:r];
        else [open appendBezierPathWithOvalInRect:NSInsetRect(r, 0.5, 0.5)];
    }
    NSColor *colour = [NSColor.systemOrangeColor colorWithAlphaComponent:0.85];
    [colour setFill];
    [solid fill];
    [colour setStroke];
    open.lineWidth = 1;
    [open stroke];
    return dots.size();
}

size_t drawSpots(const Projection &p) {
    const std::vector<hunt::Placed> &spots = hunt::placed();
    const std::string chosen = hunt::chosen();
    NSBezierPath *needed = [NSBezierPath bezierPath], *others = [NSBezierPath bezierPath];
    NSPoint ringed = NSMakePoint(NAN, NAN);
    for (const hunt::Placed &s : spots) {
        NSPoint at = p.point(s.lon, s.lat);
        if (!NSPointInRect(at, p.map)) continue;
        [(s.needed ? needed : others) appendBezierPathWithOvalInRect:NSMakeRect(at.x - 2.5, at.y - 2.5, 5, 5)];
        if (!chosen.empty() && s.call == chosen) ringed = at;
    }
    [[theme::faint() colorWithAlphaComponent:0.8] setFill];
    [others fill];
    [theme::fine() setFill];
    [needed fill];
    if (!std::isnan(ringed.x)) {
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(ringed.x - 5.5, ringed.y - 5.5, 11, 11)];
        ring.lineWidth = 1.5;
        [NSColor.labelColor setStroke];
        [ring stroke];
    }
    return spots.size();
}

}  // namespace staticmap
