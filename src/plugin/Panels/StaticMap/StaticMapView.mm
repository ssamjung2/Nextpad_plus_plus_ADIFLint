// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map's content: see StaticMapView.h. Its parts: where your station and the contact are (New QSO's, or the QSOs chosen
// in the Log Table), the caption, a country's bounds (kept), and ADIFStaticMapView (the map and its layers, VoiceOver, its menu,
// Choose Region's box, Spot Info's card).
#import "Panels/StaticMap/StaticMapView.h"

#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Panels/StaticMap/StaticMap.h"
#import "Panels/StaticMap/StaticMapInternal.h"
#import "Services/ChosenQso.h"
#import "Services/Country.h"
#import "Services/CurrentQso.h"
#import "Services/Hunt.h"
#import "Services/Opportunities.h"
#import "UI/BaseMap.h"
#import "UI/Controls.h"
#import "UI/Theme.h"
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

namespace {
// Following a contact, the least the map shows across and down, in degrees of latitude (about 2,400 km): a few states or countries.
constexpr double kLeastSpan = 22;

// How much narrower a degree of longitude is than one of latitude.
double cosOf(double lat) { return std::max(0.2, std::cos(lat * M_PI / 180)); }

// The region's name in the menu and the caption, by its kept value.
NSString *regionTitle(const std::string &id) {
    return id == "world" ? T(@"Whole World") : id == "na" ? T(@"North America") : id == "sa" ? T(@"South America")
           : id == "eu"  ? T(@"Europe")      : id == "af" ? T(@"Africa")        : id == "as" ? T(@"Asia")
           : id == "oc"  ? T(@"Oceania")     : id == "mine" ? T(@"My Region")   : T(@"Follow the Contact");
}
}  // namespace

@implementation ADIFStaticMapView {
    staticmap::Projection _drawn;  // the map as last drawn: Choose Region's box read through it
    BOOL _choosing;                // Choose Region…: a box being dragged
    NSPoint _from, _to;
    NSButton *_info;
    NSTimer *_minute;  // Day and Night, drawn again each minute
}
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
    _info = info;
    __weak ADIFStaticMapView *me = self;  // a new spot of the station: its card again
    ui::observe(ADIFOpportunitiesChangedNotification, nil, self, ^(NSNotification *) { [me setNeedsDisplay:YES]; });
    ui::observe(ADIFCurrentQsoChangedNotification, nil, self, ^(NSNotification *note) {  // New QSO's fields, or the lookup's grid: drawn again
        if (currentqso::partOf(note) != currentqso::Part::Details) [me setNeedsDisplay:YES];
    });
    ui::observe(ADIFChosenQsoChangedNotification, nil, self, ^(NSNotification *) { [me setNeedsDisplay:YES]; });
    ui::observe(ADIFHuntShownNotification, nil, self, ^(NSNotification *) {  // the hunt's spots, or the one chosen
        if (staticmap::showing("spots")) [me setNeedsDisplay:YES];
    });
    ui::observe(ADIFDocumentChangedNotification, nil, self, ^(NSNotification *) {  // your QSOs
        if (staticmap::showing("history")) [me setNeedsDisplay:YES];
    });
    settings::observe({&settings::staticMapSize.spec, &settings::staticMapShow.spec, &settings::staticMapOverlays.spec,
                       &settings::staticMapRegion.spec, &settings::staticMapMyRegion.spec, &settings::staticMapSpotsColour.spec,
                       &settings::staticMapChosenColour.spec, &settings::staticMapHistoryColour.spec},
                      self, ^(NSNotification *) { [me setNeedsDisplay:YES]; });
    _minute = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *timer) {
        if (!me) return [timer invalidate];
        if (me.window && staticmap::overlayOn("daynight")) [me setNeedsDisplay:YES];
    }];
    return self;
}
- (NSRect)degreesShown {
    return NSMakeRect(_drawn.west, _drawn.south, _drawn.east - _drawn.west, _drawn.north - _drawn.south);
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
    NSString *said = [self captionFor:s];
    const bool card = settings::contactMapSpotInfo.get() && !s.chosen && staticmap::showing("contact");
    const std::vector<std::pair<std::string, std::string>> rows =
        card ? opportunities::spotInfoFor(call, 6) : std::vector<std::pair<std::string, std::string>>();
    if (!rows.empty()) said = [said stringByAppendingFormat:@". %@", TF(@"{call} spotted", @{@"call" : ADIFString(call).uppercaseString})];
    for (const auto &[label, value] : rows) said = [said stringByAppendingFormat:@". %@: %@", ADIFString(label), ADIFString(value)];
    return said;
}
// What it says under the map: the contact (when The Contact is ticked), else the region and the layers' counts; while a region is
// being chosen, how.
- (NSString *)captionFor:(const Shown &)s {
    if (_choosing) return T(@"Drag a box round the region to show; Esc cancels.");
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (staticmap::showing("contact")) [parts addObject:captionOf(s.call, s.place, s.home, s.hlat, s.hlon, s.chosen)];
    else if (!settings::staticMapRegion.get().empty()) [parts addObject:regionTitle(settings::staticMapRegion.get())];
    if (staticmap::showing("spots")) [parts addObject:TP(@"{n} spot", @"{n} spots", (long long)hunt::placed().size())];
    if (staticmap::showing("history")) [parts addObject:T(@"Log History")];
    return parts.count ? [parts componentsJoinedByString:@"  ·  "] : T(@"Right-click to choose what the map shows");
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect bounds = self.bounds;
    [[NSColor.controlBackgroundColor colorWithAlphaComponent:0.98] setFill];
    NSRectFill(bounds);
    // Small, Medium or Large: the map that high at the top, however tall the frame or window is.
    if (const double held = staticmap::sizeHeight(settings::staticMapSize.get()); held > 0)
        bounds.size.height = std::min<CGFloat>(NSHeight(bounds), held);

    const Shown shown = shownNow();
    const bool contact = staticmap::showing("contact");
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
    if (staticmap::regionBox(&west, &south, &east, &north)) {
        // A region chosen: as it is, whatever the contact.
    } else if (located) {
        // Placed roughly, the contact's whole country; else a little round it. Then your station too, the
        // contact's side of the date line taken nearest to it, and room round both.
        if (!(approximate && countryBounds(call, &west, &south, &east, &north)))
            west = lon - 3, east = lon + 3, south = lat - 2, north = lat + 2;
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
        // Never closer than its surroundings: coasts, borders and states round it say where it is.
        const double shortLat = kLeastSpan - (north - south), shortLon = kLeastSpan / cosOf((south + north) / 2) - (east - west);
        if (shortLat > 0) south -= shortLat / 2, north += shortLat / 2;
        if (shortLon > 0) west -= shortLon / 2, east += shortLon / 2;
        if (north > 85) south -= north - 85, north = 85;  // near a pole: the map moved, not squeezed
        if (south < -85) north += -85 - south, south = -85;
    }
    south = std::max(-85.0, south); north = std::min(85.0, north);
    double centerLat = (south + north) / 2;
    double centerLon = (west + east) / 2;
    double cosLat = cosOf(centerLat);
    double aspect = NSWidth(map) / std::max<CGFloat>(1, NSHeight(map));
    double lonSpan = std::max(1.0, east - west), latSpan = std::max(1.0, north - south);
    if (lonSpan * cosLat / latSpan > aspect)
        latSpan = lonSpan * cosLat / aspect;
    else
        lonSpan = latSpan * aspect / cosLat;
    west = centerLon - lonSpan / 2; east = centerLon + lonSpan / 2;
    south = std::max(-85.0, centerLat - latSpan / 2); north = std::min(85.0, centerLat + latSpan / 2);
    staticmap::Projection p;
    p.map = map, p.west = west, p.south = south, p.east = east, p.north = north;
    _drawn = p;
    auto mapPoint = [&](double x, double y) { return p.point(x, y); };

    [NSGraphicsContext saveGraphicsState];
    NSRectClip(map);
    basemap::draw(p.frame());
    [[theme::fainter() colorWithAlphaComponent:0.25] setStroke];
    for (int i = 1; i < 6 && !staticmap::overlayOn("grids"); ++i) {  // a plain grid, unless the Maidenhead grid is drawn
        CGFloat x = NSMinX(map) + NSWidth(map) * i / 6.0;
        CGFloat y = NSMinY(map) + NSHeight(map) * i / 6.0;
        NSBezierPath *grid = [NSBezierPath bezierPath];
        [grid moveToPoint:NSMakePoint(x, NSMinY(map))]; [grid lineToPoint:NSMakePoint(x, NSMaxY(map))];
        [grid moveToPoint:NSMakePoint(NSMinX(map), y)]; [grid lineToPoint:NSMakePoint(NSMaxX(map), y)];
        [grid stroke];
    }
    staticmap::drawOverlays(p);
    if (staticmap::showing("history")) staticmap::drawHistory(p);
    if (staticmap::showing("spots")) staticmap::drawSpots(p);
    if (contact && home) {  // your station, and the way to the contact when both are in sight
        NSPoint h = mapPoint(hlon, hlat), at = located ? mapPoint(lon, lat) : h;
        if (NSPointInRect(h, map) && located) {
            NSBezierPath *line = [NSBezierPath bezierPath];
            [line moveToPoint:h];
            [line lineToPoint:at];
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
    for (const adif::ContactPlace &o : contact ? shown.others : std::vector<adif::ContactPlace>()) {  // the other QSOs chosen
        NSPoint at = mapPoint(o.lon, o.lat);
        [[theme::mapContact() colorWithAlphaComponent:0.7] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(at.x - 3.5, at.y - 3.5, 7, 7)] fill];
    }
    if (contact && located) {
        NSPoint at = mapPoint(lon, lat);
        [[NSColor.whiteColor colorWithAlphaComponent:0.95] setStroke];
        NSBezierPath *halo = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(at.x - 8, at.y - 8, 16, 16)];
        halo.lineWidth = 3; [halo stroke];
        [[theme::mapContact() colorWithAlphaComponent:0.95] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(at.x - 5.5, at.y - 5.5, 11, 11)] fill];
        NSBezierPath *marker = [NSBezierPath bezierPath];
        marker.lineWidth = 1.5;
        [marker appendBezierPathWithOvalInRect:NSMakeRect(at.x - 5.5, at.y - 5.5, 11, 11)];
        [NSColor.whiteColor setStroke]; [marker stroke];
        const NSPoint h = mapPoint(hlon, hlat);
        if (home && std::hypot(h.x - at.x, h.y - at.y) < 9) {  // close by: your station's square on the contact, not under it
            [theme::mapYourStation() setFill];
            NSRectFill(NSMakeRect(h.x - 2.5, h.y - 2.5, 5, 5));
        }
    }
    if (_choosing && !NSEqualPoints(_from, _to)) {  // Choose Region's box
        NSBezierPath *box = [NSBezierPath bezierPathWithRect:NSIntersectionRect(map, [self boxRect])];
        [[NSColor.controlAccentColor colorWithAlphaComponent:0.15] setFill];
        [box fill];
        [NSColor.controlAccentColor setStroke];
        [box stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
    std::vector<NSPoint> marked;  // the card keeps clear of them
    if (located) marked.push_back(mapPoint(lon, lat));
    if (home) marked.push_back(mapPoint(hlon, hlat));
    if (!shown.chosen && contact) [self drawSpotCardIn:map clearOf:marked];
    NSString *caption = [self captionFor:shown];
    NSMutableParagraphStyle *cut = [[NSMutableParagraphStyle alloc] init];
    cut.lineBreakMode = NSLineBreakByTruncatingTail;  // one line, ended with "..." in a narrow frame (its tooltip has it all)
    [caption drawInRect:NSMakeRect(theme::kMargin, 4, NSWidth(bounds) - 2 * theme::kMargin - 24, 18)
         withAttributes:@{NSFontAttributeName : theme::small(),
                          NSForegroundColorAttributeName : theme::faint(),
                          NSParagraphStyleAttributeName : cut}];
    self.toolTip = caption;
}

#pragma mark - Its menu

// The menu's items: Size and Show as ticked groups under their headings (right-click), or as submenus (`compact`, the frame's ⋯);
// then Overlays and Region as submenus, and Copy Map. Each item's target is this view; its tick set as the menu is made.
- (void)addOptionsTo:(NSMenu *)menu compact:(BOOL)compact {
    auto item = [&](NSMenu *in, NSString *title, SEL action, NSString *ident, BOOL on, NSString *value) {
        NSMenuItem *mi = [in addItemWithTitle:T(title) action:action keyEquivalent:@""];
        mi.target = self;
        mi.identifier = ident;
        mi.representedObject = value;
        mi.state = on ? NSControlStateValueOn : NSControlStateValueOff;
        return mi;
    };
    auto group = [&](NSString *heading) -> NSMenu * {
        if (!compact) {
            [menu addItem:ui::menuHeading(T(heading))];
            return menu;
        }
        NSMenuItem *holder = [menu addItemWithTitle:T(heading) action:nil keyEquivalent:@""];
        holder.submenu = [[NSMenu alloc] initWithTitle:T(heading)];
        return holder.submenu;
    };
    const std::string size = settings::staticMapSize.get();
    NSMenu *sizes = group(N(@"Size"));
    for (NSString *s in @[ @"small", @"medium", @"large", @"fill" ])
        item(sizes,
             [s isEqualToString:@"small"]    ? N(@"Small")
             : [s isEqualToString:@"medium"] ? N(@"Medium##size")
             : [s isEqualToString:@"large"]  ? N(@"Large")
                                             : N(@"Fill the Frame"),
             @selector(sizeChosen:), [@"staticmap.size." stringByAppendingString:s], size == s.UTF8String, s);
    NSMenu *show = group(N(@"Show"));
    item(show, N(@"The Contact"), @selector(showToggled:), @"staticmap.show.contact", staticmap::showing("contact"), @"contact");
    item(show, N(@"Spots (the Hunt's)"), @selector(showToggled:), @"staticmap.show.spots", staticmap::showing("spots"), @"spots");
    item(show, N(@"Log History (Your QSOs)"), @selector(showToggled:), @"staticmap.show.history", staticmap::showing("history"),
         @"history");
    // The colours of its dots, each with its swatch.
    static const std::pair<const char *, NSString *> kColours[] = {
        {"", N(@"Standard")},   {"red", N(@"Red")},   {"orange", N(@"Orange##colour")}, {"yellow", N(@"Yellow")},
        {"green", N(@"Green")}, {"mint", N(@"Mint")}, {"teal", N(@"Teal")},             {"blue", N(@"Blue")},
        {"purple", N(@"Purple")}, {"pink", N(@"Pink")}, {"brown", N(@"Brown")},         {"gray", N(@"Grey")}};
    auto colours = [&](NSString *title, const char *what, const settings::Text &kept) {
        NSMenuItem *holder = [show addItemWithTitle:T(title) action:nil keyEquivalent:@""];
        holder.submenu = [[NSMenu alloc] initWithTitle:T(title)];
        for (const auto &[key, name] : kColours) {
            NSMenuItem *mi = item(holder.submenu, name, @selector(colourChosen:),
                                  [NSString stringWithFormat:@"staticmap.colour.%s.%s", what, *key ? key : "standard"], kept.get() == key,
                                  [NSString stringWithFormat:@"%s %s", what, key]);
            if (NSColor *colour = staticmap::dotColour(key))
                mi.image = [NSImage imageWithSize:NSMakeSize(12, 12) flipped:NO drawingHandler:^BOOL(NSRect r) {
                    [colour setFill];
                    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 1, 1)] fill];
                    return YES;
                }];
        }
    };
    colours(N(@"Spots' Colour"), "spots", settings::staticMapSpotsColour);
    colours(N(@"Chosen Spot's Colour"), "chosen", settings::staticMapChosenColour);
    colours(N(@"Log History's Colour"), "history", settings::staticMapHistoryColour);
    if (!compact) [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *overlays = [menu addItemWithTitle:T(@"Overlays") action:nil keyEquivalent:@""];
    overlays.submenu = [[NSMenu alloc] initWithTitle:T(@"Overlays")];
    const std::pair<const char *, NSString *> kOverlays[] = {{"grids", N(@"Grid Squares")}, {"countries", N(@"Countries")},
                                                             {"states", N(@"US States")},    {"cqzones", N(@"CQ Zones")},
                                                             {"ituzones", N(@"ITU Zones")},  {"daynight", N(@"Day and Night")}};
    for (const auto &[key, title] : kOverlays)
        item(overlays.submenu, title, @selector(overlayToggled:), [@"staticmap.overlay." stringByAppendingString:@(key)],
             staticmap::overlayOn(key), @(key));
    NSMenuItem *regions = [menu addItemWithTitle:T(@"Region") action:nil keyEquivalent:@""];
    regions.submenu = [[NSMenu alloc] initWithTitle:T(@"Region")];
    const std::string region = settings::staticMapRegion.get();
    auto regionItem = [&](const char *key) {
        item(regions.submenu, regionTitle(key), @selector(regionChosen:),
             [@"staticmap.region." stringByAppendingString:@(*key ? key : "contact")], region == key, @(key));
    };
    regionItem("");
    regionItem("world");
    [regions.submenu addItem:NSMenuItem.separatorItem];
    for (const char *key : {"na", "sa", "eu", "af", "as", "oc"}) regionItem(key);
    [regions.submenu addItem:NSMenuItem.separatorItem];
    if (!settings::staticMapMyRegion.get().empty()) regionItem("mine");
    item(regions.submenu, N(@"Choose Region…"), @selector(chooseRegion:), @"staticmap.region.choose", NO, nil);
    [menu addItem:NSMenuItem.separatorItem];
    item(menu, N(@"Copy Map"), @selector(copyMap:), @"staticmap.copy", NO, nil);
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:T(@"Static Map")];
    [self addOptionsTo:menu compact:NO];
    return menu;
}
- (void)sizeChosen:(NSMenuItem *)sender {
    const std::string size = [sender.representedObject UTF8String];
    settings::staticMapSize.set(size);
    if (const double held = staticmap::sizeHeight(size); held > 0) staticmap::growContent(held - NSHeight(self.bounds));
    self.needsDisplay = YES;
}
- (void)showToggled:(NSMenuItem *)sender {
    staticmap::toggleShow([sender.representedObject UTF8String]);
    self.needsDisplay = YES;
}
- (void)colourChosen:(NSMenuItem *)sender {  // "spots red"; "spots " the standard one
    NSArray<NSString *> *part = [sender.representedObject componentsSeparatedByString:@" "];
    const settings::Text &kept = [part[0] isEqualToString:@"spots"]    ? settings::staticMapSpotsColour
                                 : [part[0] isEqualToString:@"chosen"] ? settings::staticMapChosenColour
                                                                       : settings::staticMapHistoryColour;
    kept.set(part[1].UTF8String);
    self.needsDisplay = YES;
}
- (void)overlayToggled:(NSMenuItem *)sender {
    staticmap::toggleOverlay([sender.representedObject UTF8String]);
    self.needsDisplay = YES;
}
- (void)regionChosen:(NSMenuItem *)sender {
    settings::staticMapRegion.set([sender.representedObject UTF8String]);
    self.needsDisplay = YES;
}
- (void)copyMap:(id)sender {
    _info.hidden = YES;  // the map and its caption, not the button
    NSBitmapImageRep *picture = [self bitmapImageRepForCachingDisplayInRect:self.bounds];
    [self cacheDisplayInRect:self.bounds toBitmapImageRep:picture];
    _info.hidden = NO;
    NSPasteboard *board = clipboard::pasteboard();
    [board clearContents];
    [board setData:[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] forType:NSPasteboardTypePNG];
    [board setData:picture.TIFFRepresentation forType:NSPasteboardTypeTIFF];
}

#pragma mark - Choose Region

// Choose Region…: the next drag on the map draws a box, kept as My Region and shown; Esc, or a click without a drag, leaves it.
- (void)chooseRegion:(id)sender {
    _choosing = YES;
    _from = _to = NSZeroPoint;
    [self.window makeFirstResponder:self];
    [self.window invalidateCursorRectsForView:self];
    self.needsDisplay = YES;
}
- (BOOL)acceptsFirstResponder { return _choosing; }
- (void)resetCursorRects {
    if (_choosing) [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor];
}
- (NSRect)boxRect {
    return NSMakeRect(std::min(_from.x, _to.x), std::min(_from.y, _to.y), std::abs(_to.x - _from.x), std::abs(_to.y - _from.y));
}
- (void)endChoosing {
    _choosing = NO;
    [self.window invalidateCursorRectsForView:self];
    self.needsDisplay = YES;
}
- (void)mouseDown:(NSEvent *)event {
    if (!_choosing) return [super mouseDown:event];
    _from = _to = [self convertPoint:event.locationInWindow fromView:nil];
}
- (void)mouseDragged:(NSEvent *)event {
    if (!_choosing) return [super mouseDragged:event];
    _to = [self convertPoint:event.locationInWindow fromView:nil];
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)event {
    if (!_choosing) return [super mouseUp:event];
    _to = [self convertPoint:event.locationInWindow fromView:nil];
    [self keepBox:NSIntersectionRect(_drawn.map, [self boxRect])];
}
// The box, in the view's points, kept as My Region and shown: too small a box (a click) chooses nothing.
- (void)keepBox:(NSRect)box {
    [self endChoosing];
    if (NSWidth(box) < 8 || NSHeight(box) < 8) return;
    double w, n, e, s;
    _drawn.place(box.origin, &w, &n);
    _drawn.place(NSMakePoint(NSMaxX(box), NSMaxY(box)), &e, &s);
    settings::staticMapMyRegion.set([NSString stringWithFormat:@"%.2f,%.2f,%.2f,%.2f", w, s, e, n].UTF8String);
    settings::staticMapRegion.set("mine");
}
- (void)keyDown:(NSEvent *)event {
    if (_choosing && event.keyCode == 53) return [self endChoosing];  // Esc
    [super keyDown:event];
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
