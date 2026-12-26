// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map's content: see StaticMapView.h. Its parts: where your station and the contact are (New QSO's, or the QSOs chosen
// in the Log Table), the caption, a country's bounds (kept), and ADIFStaticMapView (the map, VoiceOver, Spot Info's card).
#import "Panels/StaticMap/StaticMapView.h"

#import "Services/ChosenQso.h"

#import "Services/Country.h"
#import "Foundation/L10n.h"
#import "Services/Opportunities.h"
#import "Services/CurrentQso.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "Foundation/Observe.h"
#include "adif_geo.h"
#include "adif_parks.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <string>
#include <utility>
#include <vector>

#pragma mark - Places and the caption

namespace {
std::string fieldValue(const char *name) {
    for (const auto &field : currentqso::fields())
        if (field.first == name) return field.second;
    return {};
}

// Your station: where it is now (MY_LAT and MY_LON), else its grid (MY_GRIDSQUARE), else Your Station's, else the log's (the
// Map's home: its most used MY_GRIDSQUARE).
bool homeOf(double *lat, double *lon) {
    return (adif::locationToDegrees(fieldValue("MY_LAT"), true, lat) && adif::locationToDegrees(fieldValue("MY_LON"), false, lon)) ||
           adif::gridToLatLon(fieldValue("MY_GRIDSQUARE"), lat, lon) || adif::gridToLatLon(settings::stationGrid.get(), lat, lon) ||
           adif::gridToLatLon(opportunities::stationHome(), lat, lon);
}

// What the map shows: New QSO's contact, or the first QSO chosen in the Log Table (and where the others chosen are), and your
// station then.
struct Shown {
    std::string call;
    adif::ContactPlace place;
    bool home = false;
    double hlat = 0, hlon = 0;
    std::vector<adif::ContactPlace> others;  // the other QSOs chosen, placed
    bool chosen = false;
};

Shown shownNow() {
    Shown s;
    const std::vector<adif::Record> &chosen = chosenqso::chosen();
    if (chosen.empty()) {
        s.call = fieldValue("CALL");
        s.place = currentqso::place();  // where every map of the contact shows it
        s.home = homeOf(&s.hlat, &s.hlon);
        return s;
    }
    s.chosen = true;
    s.call = chosen[0].get("CALL");
    s.place = chosenqso::placeOf(chosen[0]);
    s.home = chosenqso::homeOf(chosen[0], &s.hlat, &s.hlon);
    for (size_t i = 1; i < chosen.size(); ++i)
        if (adif::ContactPlace p = chosenqso::placeOf(chosen[i])) s.others.push_back(p);
    return s;
}

// What the map says under it: the contact, where it is, and the way there from your station; marked when it is the QSO just logged,
// or named first when it is one chosen in the Log Table.
NSString *captionOf(const std::string &call, const adif::ContactPlace &place, bool home, double hlat, double hlon, bool chosen = false) {
    const bool located = (bool)place;
    NSString *caption = place.approximate ? [NSString stringWithFormat:T(@"Approximate home location: %@"), ADIFString(place.name)]
                        : located         ? [NSString stringWithFormat:@"%@  ·  %@", ADIFString(call),
                                                               place.name.empty() ? [NSString stringWithFormat:@"%.2f°, %.2f°", place.lat, place.lon]
                                                                                  : ADIFString(place.name)]
                                          : T(@"A grid square (or LAT and LON) places the contact");
    if (located && home) {
        double km = adif::greatCircleKm(hlat, hlon, place.lat, place.lon);
        long bearing = std::lround(adif::initialBearing(hlat, hlon, place.lat, place.lon)) % 360;
        caption = [caption stringByAppendingFormat:@"  ·  %@",
                                                   ADIFString(trf("{distance} at {bearing}°",
                                                                  {{"distance", adif::distanceText(km, settings::mapListUnits.get() == "mi")},
                                                                   {"bearing", std::to_string(bearing)}}))];
    }
    if (chosen) return [NSString stringWithFormat:@"%@  ·  %@", ADIFString(chosenqso::heading()), caption];
    if (currentqso::logged() && !call.empty()) caption = [NSString stringWithFormat:@"%@  ·  %@", T(@"Logged"), caption];  // held until the next call
    return caption;
}

bool countryBounds(const std::string &call, double *west, double *south, double *east, double *north) {
    const adif::CountryTable &countries = ADIFCountries();
    adif::CountryInfo entity;
    if (countries.empty() || !countries.lookup(call, &entity) || !entity.dxcc) return false;
    // An entity's bounds worked out when it is first drawn, its areas decoded once each, and kept: a draw is a lookup. All again when
    // the country table changes.
    struct Bounds {
        bool found = false;
        double west = 999, south = 999, east = -999, north = -999;
    };
    static size_t cachedEntities = 0;
    static std::map<int, std::vector<adif::RingRef>> ringsByEntity;
    static std::map<int, Bounds> boundsByEntity;
    if (cachedEntities != countries.entities()) {
        std::vector<adif::EntityPlace> places;
        for (const adif::CountryInfo &country : countries.all())
            places.push_back({country.dxcc, country.lat, country.lon, country.name});
        ringsByEntity = adif::dxccRings(places);
        boundsByEntity.clear();
        cachedEntities = countries.entities();
    }
    auto known = boundsByEntity.find(entity.dxcc);
    if (known == boundsByEntity.end()) {
        Bounds b;
        if (auto found = ringsByEntity.find(entity.dxcc); found != ringsByEntity.end()) {
            std::map<size_t, adif::OverlayArea> areas;
            for (const adif::RingRef &ref : found->second) {
                auto decoded = areas.find(ref.area);
                if (decoded == areas.end()) decoded = areas.emplace(ref.area, adif::overlayArea(adif::Overlay::Subunits, ref.area)).first;
                if (ref.ring >= decoded->second.rings.size()) continue;
                for (const auto &point : decoded->second.rings[ref.ring]) {
                    b.west = std::min(b.west, point.first); b.south = std::min(b.south, point.second);
                    b.east = std::max(b.east, point.first); b.north = std::max(b.north, point.second);
                }
                b.found = true;
            }
        }
        known = boundsByEntity.emplace(entity.dxcc, b).first;
    }
    if (!known->second.found) return false;
    *west = known->second.west, *south = known->second.south, *east = known->second.east, *north = known->second.north;
    return true;
}
}  // namespace

#pragma mark - The view

@implementation ADIFStaticMapView
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    NSButton *info = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"info.circle" accessibilityDescription:nil] target:self
                                        action:@selector(spotInfoToggled:)];
    info.alternateImage = [NSImage imageWithSystemSymbolName:@"info.circle.fill" accessibilityDescription:nil];
    [info setButtonType:NSButtonTypePushOnPushOff];
    info.bordered = NO;
    info.state = !settings::contactMapSpotInfo.get() ? NSControlStateValueOff : NSControlStateValueOn;
    info.contentTintColor = theme::faint();
    info.identifier = @"contactmap.spotinfo";
    info.toolTip = T(@"Spot Info: when the station in New QSO is spotted, its spot in short (what to tune, why it's worth having, its park, "
                     @"how fresh)");
    info.accessibilityLabel = T(@"Spot Info");
    info.frame = NSMakeRect(NSWidth(frame) - 26, 3, 20, 20);
    info.autoresizingMask = NSViewMinXMargin | NSViewMaxYMargin;  // top right (flipped)
    [self addSubview:info];
    __weak ADIFStaticMapView *me = self;  // a new spot of the station: its card again
    ui::observe(ADIFOpportunitiesChangedNotification, nil, self, ^(NSNotification *) { [me setNeedsDisplay:YES]; });
    ui::observe(ADIFCurrentQsoChangedNotification, nil, self, ^(NSNotification *note) {  // New QSO's fields, or the lookup's grid: drawn again
        if (currentqso::partOf(note) != currentqso::Part::Details) [me setNeedsDisplay:YES];
    });
    ui::observe(ADIFChosenQsoChangedNotification, nil, self, ^(NSNotification *) { [me setNeedsDisplay:YES]; });
    return self;
}
- (void)spotInfoToggled:(NSButton *)sender {
    settings::contactMapSpotInfo.set(sender.state == NSControlStateValueOn);
    self.needsDisplay = YES;
}
- (BOOL)isFlipped { return YES; }
// VoiceOver: the map is one picture, said as its caption and its Spot Info card, worked out when asked rather than as it was last drawn.
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityImageRole; }
- (NSString *)accessibilityLabel {
    const Shown s = shownNow();
    const std::string &call = s.call;
    NSString *said = captionOf(call, s.place, s.home, s.hlat, s.hlon, s.chosen);
    const std::vector<std::pair<std::string, std::string>> rows = settings::contactMapSpotInfo.get() && !s.chosen
                                                                      ? opportunities::spotInfoFor(call, 6)
                                                                      : std::vector<std::pair<std::string, std::string>>();
    if (!rows.empty()) said = [said stringByAppendingFormat:@". %@", TF(@"{call} spotted", @{@"call" : ADIFString(call).uppercaseString})];
    for (const auto &[label, value] : rows) said = [said stringByAppendingFormat:@". %@: %@", ADIFString(label), ADIFString(value)];
    return said;
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect bounds = self.bounds;
    [[NSColor.controlBackgroundColor colorWithAlphaComponent:0.98] setFill];
    NSRectFill(bounds);

    const Shown shown = shownNow();
    const std::string &call = shown.call;
    const adif::ContactPlace &place = shown.place;
    const bool located = (bool)place, approximate = place.approximate;
    const double lat = place.lat, lon = place.lon;
    const double hlat = shown.hlat, hlon = shown.hlon;
    const bool home = shown.home;

    NSRect map = NSInsetRect(bounds, 12, 12);
    map.origin.y += 22;
    map.size.height -= 22;
    double west = -180, south = -82, east = 180, north = 85;
    // Placed roughly, the contact's whole country; else a little round it. Then your station too, the
    // contact's side of the date line taken nearest to it, and room round both.
    bool countryZoom = located && approximate && countryBounds(call, &west, &south, &east, &north);
    if (located) {
        if (!countryZoom) west = lon - 3, east = lon + 3, south = lat - 2, north = lat + 2;
        if (home) {
            double hl = hlon;
            while (hl - lon > 180) hl -= 360;
            while (hl - lon < -180) hl += 360;
            west = std::min(west, hl), east = std::max(east, hl), south = std::min(south, hlat), north = std::max(north, hlat);
        }
        for (const adif::ContactPlace &o : shown.others) {  // the other QSOs chosen, on the contact's side of the date line
            double ol = o.lon;
            while (ol - lon > 180) ol -= 360;
            while (ol - lon < -180) ol += 360;
            west = std::min(west, ol), east = std::max(east, ol), south = std::min(south, o.lat), north = std::max(north, o.lat);
        }
        double dx = std::max(8.0, east - west) * 0.14, dy = std::max(5.0, north - south) * 0.14;
        west -= dx, east += dx, south -= dy, north += dy;
    }
    south = std::max(-85.0, south); north = std::min(85.0, north);
    double centerLat = (south + north) / 2;
    double centerLon = (west + east) / 2;
    double cosLat = std::max(0.2, std::cos(centerLat * 3.14159265358979323846 / 180.0));
    double aspect = NSWidth(map) / std::max<CGFloat>(1, NSHeight(map));
    double lonSpan = std::max(1.0, east - west), latSpan = std::max(1.0, north - south);
    if (lonSpan * cosLat / latSpan > aspect)
        latSpan = lonSpan * cosLat / aspect;
    else
        lonSpan = latSpan * aspect / cosLat;
    west = centerLon - lonSpan / 2; east = centerLon + lonSpan / 2;
    south = std::max(-85.0, centerLat - latSpan / 2); north = std::min(85.0, centerLat + latSpan / 2);

    auto mapPoint = [&](double x, double y) {
        while (x - centerLon > 180) x -= 360;
        while (x - centerLon < -180) x += 360;
        return NSMakePoint(NSMinX(map) + (x - west) / std::max(1.0, east - west) * NSWidth(map),
                            NSMinY(map) + (north - y) / std::max(1.0, north - south) * NSHeight(map));
    };
    [[theme::fainter() colorWithAlphaComponent:0.25] setStroke];
    for (int i = 1; i < 6; ++i) {
        CGFloat x = NSMinX(map) + NSWidth(map) * i / 6.0;
        CGFloat y = NSMinY(map) + NSHeight(map) * i / 6.0;
        NSBezierPath *grid = [NSBezierPath bezierPath];
        [grid moveToPoint:NSMakePoint(x, NSMinY(map))]; [grid lineToPoint:NSMakePoint(x, NSMaxY(map))];
        [grid moveToPoint:NSMakePoint(NSMinX(map), y)]; [grid lineToPoint:NSMakePoint(NSMaxX(map), y)];
        [grid stroke];
    }
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(map);
    [[theme::mapLand() colorWithAlphaComponent:0.28] setFill];
    for (size_t i = 0; i < adif::layerShapeCount(adif::MapLayer::Land110); ++i) {
        auto points = adif::layerShape(adif::MapLayer::Land110, i);
        // Antarctica only when the contact is there: its outline runs round the date line, and closed
        // across the map it would draw a band over the southern ocean.
        if (!(located && lat < -60) &&
            std::all_of(points.begin(), points.end(), [](const std::pair<double, double> &pt) { return pt.second < -60; }))
            continue;
        NSBezierPath *land = [NSBezierPath bezierPath];
        bool started = false;
        double previous = 0;
        for (const auto &point : points) {
            // Broken where it crosses the map's seam (half the world from its middle), not drawn across the map.
            double x = point.first;
            while (x - centerLon > 180) x -= 360;
            while (x - centerLon < -180) x += 360;
            if (started && std::abs(x - previous) > 180) {
                [land closePath]; started = false;
            }
            NSPoint p = mapPoint(point.first, point.second);
            if (!started) [land moveToPoint:p], started = true;
            else [land lineToPoint:p];
            previous = x;
        }
        if (started) [land closePath];
        [land fill];
        [[theme::separator() colorWithAlphaComponent:0.35] setStroke];
        [land stroke];
    }
    if (home) {  // your station, and the way to the contact when both are in sight
        NSPoint h = mapPoint(hlon, hlat), p = located ? mapPoint(lon, lat) : h;
        if (NSPointInRect(h, map) && located) {
            NSBezierPath *line = [NSBezierPath bezierPath];
            [line moveToPoint:h];
            [line lineToPoint:p];
            line.lineWidth = 1.5;
            CGFloat dash[] = {4, 3};
            [line setLineDash:dash count:2 phase:0];
            [[theme::mapYourStation() colorWithAlphaComponent:0.85] setStroke];
            [line stroke];
        }
        if (NSPointInRect(h, map)) {
            [theme::mapYourStation() setFill];
            [[NSBezierPath bezierPathWithRect:NSMakeRect(h.x - 3.5, h.y - 3.5, 7, 7)] fill];
        }
    }
    for (const adif::ContactPlace &o : shown.others) {  // the other QSOs chosen: smaller, under the first
        NSPoint p = mapPoint(o.lon, o.lat);
        [[theme::mapContact() colorWithAlphaComponent:0.7] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - 3.5, p.y - 3.5, 7, 7)] fill];
    }
    if (located) {
        NSPoint p = mapPoint(lon, lat);
        [[NSColor.whiteColor colorWithAlphaComponent:0.95] setStroke];
        NSBezierPath *halo = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - 8, p.y - 8, 16, 16)];
        halo.lineWidth = 3; [halo stroke];
        [[theme::mapContact() colorWithAlphaComponent:0.95] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - 5.5, p.y - 5.5, 11, 11)] fill];
        NSBezierPath *marker = [NSBezierPath bezierPath];
        marker.lineWidth = 1.5;
        [marker appendBezierPathWithOvalInRect:NSMakeRect(p.x - 5.5, p.y - 5.5, 11, 11)];
        [NSColor.whiteColor setStroke]; [marker stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
    std::vector<NSPoint> marked;  // the card keeps clear of them
    if (located) marked.push_back(mapPoint(lon, lat));
    if (home) marked.push_back(mapPoint(hlon, hlat));
    if (!shown.chosen) [self drawSpotCardIn:map clearOf:marked];
    NSString *caption = captionOf(call, place, home, hlat, hlon, shown.chosen);
    NSMutableParagraphStyle *cut = [[NSMutableParagraphStyle alloc] init];
    cut.lineBreakMode = NSLineBreakByTruncatingTail;  // one line, ended with "..." in a narrow frame (its tooltip has it all)
    [caption drawInRect:NSMakeRect(theme::kMargin, 4, NSWidth(bounds) - 2 * theme::kMargin - 24, 18)
         withAttributes:@{NSFontAttributeName : theme::small(),
                          NSForegroundColorAttributeName : theme::faint(),
                          NSParagraphStyleAttributeName : cut}];
    self.toolTip = caption;
}

#pragma mark - Spot Info

// Spot Info: the contact's spot in short, on a card in the first corner (top left, top right, bottom
// left, bottom right) that covers neither station.
- (void)drawSpotCardIn:(NSRect)map clearOf:(const std::vector<NSPoint> &)marked {
    if (!settings::contactMapSpotInfo.get()) return;
    std::string call = fieldValue("CALL");
    std::vector<std::pair<std::string, std::string>> rows = opportunities::spotInfoFor(call, 6);
    if (rows.empty()) return;
    NSDictionary *head = @{NSFontAttributeName : theme::small(NSFontWeightSemibold), NSForegroundColorAttributeName : NSColor.labelColor};
    NSDictionary *label = @{NSFontAttributeName : theme::small(), NSForegroundColorAttributeName : theme::faint()};
    NSMutableParagraphStyle *cut = [[NSMutableParagraphStyle alloc] init];
    cut.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *value = @{NSFontAttributeName : theme::small(), NSForegroundColorAttributeName : NSColor.labelColor,
                            NSParagraphStyleAttributeName : cut};
    CGFloat labels = 0, values = 0, line = 15;
    for (const auto &[l, v] : rows) {
        labels = std::max(labels, [ADIFString(l) sizeWithAttributes:label].width);
        values = std::max(values, [ADIFString(v) sizeWithAttributes:value].width);
    }
    NSString *title = TF(@"{call} spotted", @{@"call" : ADIFString(call).uppercaseString});
    CGFloat width = std::min<CGFloat>(std::max<CGFloat>(labels + 8 + values, [title sizeWithAttributes:head].width) + 16, NSWidth(map) - 16);
    CGFloat height = (rows.size() + 1) * line + 10;
    NSRect corners[] = {NSMakeRect(NSMinX(map) + 8, NSMinY(map) + 8, width, height),
                        NSMakeRect(NSMaxX(map) - 8 - width, NSMinY(map) + 8, width, height),
                        NSMakeRect(NSMinX(map) + 8, NSMaxY(map) - 8 - height, width, height),
                        NSMakeRect(NSMaxX(map) - 8 - width, NSMaxY(map) - 8 - height, width, height)};
    NSRect card = corners[0];
    for (const NSRect &c : corners)
        if (std::none_of(marked.begin(), marked.end(), [&](NSPoint p) { return NSPointInRect(p, NSInsetRect(c, -10, -10)); })) {
            card = c;
            break;
        }
    NSBezierPath *back = [NSBezierPath bezierPathWithRoundedRect:card xRadius:6 yRadius:6];
    [[NSColor.windowBackgroundColor colorWithAlphaComponent:0.9] setFill];
    [back fill];
    [[theme::separator() colorWithAlphaComponent:0.8] setStroke];
    [back stroke];
    [title drawAtPoint:NSMakePoint(NSMinX(card) + 8, NSMinY(card) + 5) withAttributes:head];
    CGFloat y = NSMinY(card) + 5 + line;
    for (const auto &[l, v] : rows) {
        [ADIFString(l) drawAtPoint:NSMakePoint(NSMinX(card) + 8, y) withAttributes:label];
        CGFloat x = NSMinX(card) + 8 + labels + 8;
        [ADIFString(v) drawInRect:NSMakeRect(x, y, NSMaxX(card) - 8 - x, line) withAttributes:value];
        y += line;
    }
}
@end
