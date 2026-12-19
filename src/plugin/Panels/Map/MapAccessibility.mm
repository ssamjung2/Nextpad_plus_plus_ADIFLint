// SPDX-License-Identifier: GPL-3.0-or-later

// VoiceOver on the map: what the view draws, as elements VoiceOver can read and press (HIG VoiceOver: "Add labels to any custom
// elements your app defines"; "Support the VoiceOver rotor when possible"). The view is a group named the map, its value the
// information box. Its children: the legend, a group of sections (each a layer's, from its entry's title, or a heading's), whose
// rows are text or, those a click turns off or on, checkboxes a press turns as the click does; the contact in hand while its marker
// shows; the selection, named by the layer whose part it is; then the view's own subviews. A point VoiceOver asks about is named the
// same way, by the layer whose hit test part finds something there; a rotor goes through the spots, the best opportunities first, and a
// press chooses one as a click does.
// The elements are made only when VoiceOver asks, from what the drawing kept (each legend row's text and place), so neither a gesture
// nor the spots' tick makes any. The view keeps those it gave out (ADIFMapSpoken): whoever vends an element owns it, and a rotor's
// result holds its own weakly. A spot's element knows its spot by its station and band, as the selection does, so a refresh of the
// spots leaves it on the same one.
//
// See:  docs/WINDOWING_ARCHITECTURE.md G12; the HIG's VoiceOver page and NSAccessibilityElement (macOS 10.10: "the vendor of
//       NSAccessibilityElements must maintain ownership"), NSAccessibilityCustomRotor (10.13: an item result's targetElement is
//       weak) in the macOS 27.2 SDK's headers, read 2026-12-13.

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Strings.h"

#include <algorithm>
#include <string>
#include <vector>

#pragma mark - The elements

/// One of the map's VoiceOver elements: where it is (a legend row's place or a spot's, read as they are now, or a place of its own,
/// in the view's coordinates), and what a press does. Main thread only.
@interface ADIFMapElement : NSAccessibilityElement
@property(nonatomic, weak) ADIFMapView *map;
@property(nonatomic) NSInteger row;  // its legend row, or -1
@property(nonatomic) NSRect area;    // else where it is
@property(nonatomic, copy) NSString *spot;  // the spot it names (spotName: its station and band), or nil
@property(nonatomic, copy) BOOL (^press)(void);
@end

@interface ADIFMapView (AccessibilityRows)
- (NSRect)spokenRowRect:(NSInteger)row;
- (NSRect)spokenSpotRect:(NSString *)spot;
@end

@implementation ADIFMapElement

- (instancetype)init {
    if ((self = [super init])) _row = -1;
    return self;
}

- (NSRect)accessibilityFrame {
    ADIFMapView *map = self.map;
    if (!map) return NSZeroRect;
    NSRect r = self.row >= 0 ? [map spokenRowRect:self.row] : self.spot ? [map spokenSpotRect:self.spot] : self.area;
    if (NSIsEmptyRect(r))  // a group: round its children
        for (id child in self.accessibilityChildren)
            if ([child isKindOfClass:ADIFMapElement.class]) {
                ADIFMapElement *e = child;
                r = NSUnionRect(r, e.row >= 0 ? [map spokenRowRect:e.row] : e.area);
            }
    return NSAccessibilityFrameInView(map, r);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (BOOL)accessibilityPerformPress {
    return self.press ? self.press() : NO;
}

@end

#pragma mark - The view's

// The elements the view keeps: the legend's, with what it read when they were made; the contact in hand's and the selection's; the
// spots' that the rotor or a point gave, by the spot's name; the other points' parts, the last asked for at the end.
@interface ADIFMapSpoken : NSObject
@property(nonatomic) NSString *said;
@property(nonatomic) ADIFMapElement *legend, *inHand, *selection;
@property(nonatomic, readonly) NSMutableDictionary<NSString *, ADIFMapElement *> *spots;
@property(nonatomic, readonly) NSMutableArray<ADIFMapElement *> *points;
@end
@implementation ADIFMapSpoken
- (instancetype)init {
    if ((self = [super init])) _spots = [NSMutableDictionary dictionary], _points = [NSMutableArray array];
    return self;
}
@end

namespace {

constexpr NSUInteger kPointsKept = 32;  // more than VoiceOver holds at a time; the oldest goes first

// A spot's name among the view's: its station and band, by which a refresh keeps the one chosen (setSpots:now:maxAge:).
NSString *spotName(const adif::Spot &s) { return ADIFString(s.activator + '|' + s.band); }

// The layer that a hit's part belongs to, by the hit's kind (Area says its own); -1 the view's own (contacts, other programs, beacons).
int layerOf(const ADIFMapHit &h) {
    switch (h.kind) {
        case ADIFMapHit::Square: return kLayerSquares;
        case ADIFMapHit::Dxcc: return kLayerCountries;
        case ADIFMapHit::Area: return h.layer;
        case ADIFMapHit::Pota: return kLayerPota;
        case ADIFMapHit::Iota: return kLayerIota;
        case ADIFMapHit::Spot:
        case ADIFMapHit::Spotter: return kLayerSpots;
        case ADIFMapHit::InHand: return kLayerInHand;
        default: return -1;
    }
}

}  // namespace

@implementation ADIFMapView (Accessibility)

- (ADIFMapSpoken *)keptElements {
    if (!_spoken) _spoken = [[ADIFMapSpoken alloc] init];
    return _spoken;
}

#pragma mark - The legend, as drawn

- (void)forgetSpokenLegend {
    _legendSpoken.clear();
}

- (void)speakLegendRow:(const ADIFLegendRow &)row at:(NSRect)rect {
    _legendSpoken.push_back({row.text, rect, row.layer, row.toggle, row.off, row.mark == LegendMark::Heading});
}

- (NSRect)spokenRowRect:(NSInteger)row {
    return row >= 0 && (size_t)row < _legendSpoken.size() ? _legendSpoken[(size_t)row].rect : NSZeroRect;
}

// The legend's elements, made again only when it reads otherwise: a group of its sections, each a heading's (its text) or a layer's
// (its entry's title), the rows in it.
- (ADIFMapElement *)spokenLegend {
    ADIF_ASSERT_MAIN("the map's legend read by VoiceOver");
    if (_legendSpoken.empty()) return nil;
    std::string reads;
    for (const ADIFLegendSpoken &r : _legendSpoken)
        reads += r.text + '|' + std::to_string(r.layer) + '|' + r.toggle + '|' + (r.off ? '1' : '0') + (r.heading ? '1' : '0') + '\n';
    NSString *said = ADIFString(reads);
    ADIFMapSpoken *kept = [self keptElements];
    if ([kept.said isEqualToString:said]) return kept.legend;
    ADIFMapElement *legend = [[ADIFMapElement alloc] init];
    legend.map = self, legend.area = NSZeroRect;
    legend.accessibilityRole = NSAccessibilityGroupRole;
    legend.accessibilityLabel = T(@"Legend");
    legend.accessibilityParent = self;
    NSMutableArray *sections = [NSMutableArray array];
    ADIFMapElement *section = nil;
    NSMutableArray *rows = nil;
    int sectionLayer = -2;
    auto close = [&] {
        if (section) section.accessibilityChildren = rows;
    };
    for (size_t i = 0; i < _legendSpoken.size(); ++i) {
        const ADIFLegendSpoken &r = _legendSpoken[i];
        if (r.heading || !section || r.layer != sectionLayer) {  // a section: a heading's, or a layer's rows after another's
            close();
            section = [[ADIFMapElement alloc] init];
            section.map = self, section.area = NSZeroRect;
            section.accessibilityRole = NSAccessibilityGroupRole;
            section.accessibilityLabel = r.heading ? ADIFString(r.text)
                                         : r.layer >= 0 && r.layer < kLayerCount ? T(mapview::mapLayer((MapLayerId)r.layer).title)
                                                                                 : T(@"Legend");
            section.accessibilityParent = legend;
            [sections addObject:section];
            rows = [NSMutableArray array];
            sectionLayer = r.layer;
            if (r.heading) continue;
        }
        ADIFMapElement *e = [[ADIFMapElement alloc] init];
        e.map = self, e.row = (NSInteger)i;
        e.accessibilityParent = section;
        if (r.toggle.empty()) {
            e.accessibilityRole = NSAccessibilityStaticTextRole;
            e.accessibilityValue = ADIFString(r.text);
        } else {  // a checkbox: on while the entry shows; a press turns it as a click does
            e.accessibilityRole = NSAccessibilityCheckBoxRole;
            e.accessibilityLabel = ADIFString(r.text);
            e.accessibilityValue = @(r.off ? 0 : 1);
            std::string key = r.toggle;
            __weak ADIFMapView *weakSelf = self;
            e.press = ^BOOL {
                if (!weakSelf.onLegendToggle) return NO;
                weakSelf.onLegendToggle(key);
                return YES;
            };
        }
        [rows addObject:e];
    }
    close();
    legend.accessibilityChildren = sections;
    kept.said = said, kept.legend = legend;
    return legend;
}

#pragma mark - Hits

- (NSString *)spokenHit:(const ADIFMapHit &)hit {
    NSString *what = self.describeHit ? self.describeHit(hit) : nil;
    if (!what.length) what = ADIFString(hit.square);
    int layer = layerOf(hit);
    NSString *entry = layer >= 0 && layer < kLayerCount ? T(mapview::mapLayer((MapLayerId)layer).title)
                      : hit.kind == ADIFMapHit::Contact ? T(@"Contacts")
                      : hit.kind == ADIFMapHit::Park    ? T(@"Other programs")
                      : hit.kind == ADIFMapHit::Beacon  ? T(@"NCDXF beacons")
                                                        : nil;
    return entry ? TF(@"{layer}: {what}", @{@"layer" : entry, @"what" : what ?: @""}) : what;
}

- (ADIFMapElement *)elementOfRole:(NSAccessibilityRole)role {
    ADIFMapElement *e = [[ADIFMapElement alloc] init];
    e.map = self;
    e.accessibilityRole = role;
    e.accessibilityParent = self;
    return e;
}

- (ADIFMapHit)hitForSpot:(size_t)k {
    ADIFMapHit h;
    h.kind = ADIFMapHit::Spot, h.index = k, h.square = adif::squareAt(_spots[k].lon, _spots[k].lat);
    return h;
}

// Where the spot of that name is among the spots now, or npos.
- (size_t)spotNamed:(NSString *)name {
    for (size_t k = 0; k < _spots.size(); ++k)
        if ([spotName(_spots[k].spot) isEqualToString:name]) return k;
    return std::string::npos;
}

- (NSRect)spokenSpotRect:(NSString *)spot {
    const size_t k = [self spotNamed:spot];
    if (k == std::string::npos) return NSZeroRect;
    const NSPoint p = [self viewPointForLon:_spots[k].lon lat:_spots[k].lat];
    return NSMakeRect(p.x - 8, p.y - 8, 16, 16);
}

// The element for a spot, the one kept for it if VoiceOver had it before; a press chooses the spot, as a click does.
- (ADIFMapElement *)elementForSpot:(size_t)k {
    NSMutableDictionary<NSString *, ADIFMapElement *> *kept = [self keptElements].spots;
    NSString *name = spotName(_spots[k].spot);
    ADIFMapElement *e = kept[name];
    if (!e) {
        if (kept.count >= _spots.size())  // those of spots no longer here go
            for (NSString *was in kept.allKeys)
                if ([self spotNamed:was] == std::string::npos) [kept removeObjectForKey:was];
        e = kept[name] = [self elementOfRole:NSAccessibilityButtonRole];
        e.spot = name;
        __weak ADIFMapView *weakSelf = self;
        e.press = ^BOOL {
            ADIFMapView *map = weakSelf;
            const size_t now = map ? [map spotNamed:name] : std::string::npos;
            if (now == std::string::npos) return NO;
            [map selectHit:[map hitForSpot:now]];
            return YES;
        };
    }
    e.accessibilityLabel = [self spokenHit:[self hitForSpot:k]];  // its age, as it is now
    return e;
}

// The element for a hit at a point of the view, named by its layer, the one kept for that part if VoiceOver had it before; a press
// chooses the part, as a click there does.
- (ADIFMapElement *)elementFor:(const ADIFMapHit &)hit at:(NSPoint)p {
    if (hit.kind == ADIFMapHit::Spot && hit.index < _spots.size()) return [self elementForSpot:hit.index];
    NSMutableArray<ADIFMapElement *> *points = [self keptElements].points;
    NSString *label = [self spokenHit:hit];
    ADIFMapElement *e = nil;
    for (ADIFMapElement *k in points)
        if ([k.accessibilityLabel isEqualToString:label]) e = k;
    if (e) {
        [points removeObject:e];
    } else {
        e = [self elementOfRole:NSAccessibilityButtonRole];
        e.accessibilityLabel = label;
        __weak ADIFMapElement *weakElement = e;
        // What is there now, while it is still what the element names: the things a hit's index counts may have changed since.
        e.press = ^BOOL {
            ADIFMapElement *pressed = weakElement;
            ADIFMapView *map = pressed.map;
            if (!map) return NO;
            ADIFMapHit now = [map hitAt:NSMakePoint(NSMidX(pressed.area), NSMidY(pressed.area))];
            if (now.kind == ADIFMapHit::None || now.kind == ADIFMapHit::Empty) return NO;
            if (![[map spokenHit:now] isEqualToString:pressed.accessibilityLabel]) return NO;
            [map selectHit:now];
            return YES;
        };
    }
    e.area = NSMakeRect(p.x - 8, p.y - 8, 16, 16);
    [points addObject:e];
    if (points.count > kPointsKept) [points removeObjectAtIndex:0];
    return e;
}

// The contact in hand's marker while it shows in the view: what the pointer's description says of it, and a press chooses it, as a
// click does. One element for as long as it shows, so that VoiceOver stays on it while the place gets better.
- (ADIFMapElement *)spokenInHand {
    ADIFMapSpoken *kept = [self keptElements];
    NSPoint at;
    double r = 0;
    if (![self inHandAt:&at radius:&r] || !NSPointInRect(at, self.bounds)) return kept.inHand = nil;
    ADIFMapHit h;
    h.kind = ADIFMapHit::InHand, h.square = adif::squareAt(_inHand.place.lon, _inHand.place.lat);
    if (!kept.inHand) {
        kept.inHand = [self elementOfRole:NSAccessibilityButtonRole];
        __weak ADIFMapView *weakSelf = self;
        kept.inHand.press = ^BOOL {
            ADIFMapView *map = weakSelf;
            NSPoint p;
            double radius = 0;
            if (![map inHandAt:&p radius:&radius]) return NO;
            [map selectHit:h];
            return YES;
        };
    }
    kept.inHand.area = NSMakeRect(at.x - r, at.y - r, 2 * r, 2 * r);
    kept.inHand.accessibilityLabel = [self spokenHit:h];
    return kept.inHand;
}

// Where the selection is: its marker, else the place it names, else nowhere (NO).
- (BOOL)selectionPoint:(NSPoint *)p {
    double r = 0;
    if ([self selectionAt:p radius:&r]) return YES;
    double lat = 0, lon = 0;
    std::string name;
    [self selectedPlace:&lat lon:&lon name:&name];
    if (name.empty()) return NO;
    *p = [self viewPointForLon:lon lat:lat];
    return NSPointInRect(*p, self.bounds);
}

#pragma mark - NSAccessibility

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}

- (NSString *)accessibilityLabel {
    return T(@"Map");
}

- (NSArray *)accessibilityChildren {
    NSMutableArray *out = [NSMutableArray array];
    if (ADIFMapElement *legend = [self spokenLegend]) [out addObject:legend];
    if (ADIFMapElement *inHand = [self spokenInHand]) [out addObject:inHand];
    ADIFMapHit chosen = self.selectedHit;
    ADIFMapSpoken *kept = [self keptElements];
    NSPoint at;
    if (chosen.kind != ADIFMapHit::None && chosen.kind != ADIFMapHit::Empty && [self selectionPoint:&at]) {
        if (!kept.selection) kept.selection = [self elementOfRole:NSAccessibilityStaticTextRole];
        kept.selection.area = NSMakeRect(at.x - 8, at.y - 8, 16, 16);
        kept.selection.accessibilityValue = TF(@"Selected: {what}", @{@"what" : [self spokenHit:chosen] ?: @""});
        [out addObject:kept.selection];
    } else {
        kept.selection = nil;
    }
    [out addObjectsFromArray:[super accessibilityChildren] ?: @[]];
    return out;
}

// What is at a point: a legend row, else what the map's hit test finds there, named by its layer; else the map.
- (id)accessibilityHitTest:(NSPoint)point {
    NSPoint inWindow = [self.window convertPointFromScreen:point];
    NSPoint p = [self convertPoint:inWindow fromView:nil];
    for (NSView *v in self.subviews.reverseObjectEnumerator) {
        const bool spoken = [v isKindOfClass:NSControl.class] || v.isAccessibilityElement;
        if (!v.hidden && spoken && NSPointInRect([v convertPoint:p fromView:self], v.bounds)) return [v accessibilityHitTest:point];
    }
    if (ADIFMapElement *legend = [self spokenLegend]; legend && NSPointInRect(p, _legendFrame))
        for (ADIFMapElement *section in legend.accessibilityChildren)
            for (ADIFMapElement *row in section.accessibilityChildren)
                if (NSPointInRect(p, [self spokenRowRect:row.row])) return row;
    ADIFMapHit h = [self hitAt:p];
    if (h.kind == ADIFMapHit::None || h.kind == ADIFMapHit::Empty) return self;
    if (h.kind == ADIFMapHit::InHand)
        if (ADIFMapElement *inHand = [self spokenInHand]) return inHand;
    return [self elementFor:h at:p];
}

// A rotor over the spots (VoiceOver's rotor lists them, and goes to one), while the Spots layer shows some.
- (NSArray<NSAccessibilityCustomRotor *> *)accessibilityCustomRotors {
    if (!_look[kLayerSpots].show || _spots.empty()) return @[];
    return @[ [[NSAccessibilityCustomRotor alloc] initWithLabel:T(@"Spots") itemSearchDelegate:self] ];
}

// The spots in the rotor's order: the opportunities in their order, then the rest newest first; those placed in the view.
- (std::vector<size_t>)spokenSpots {
    std::vector<size_t> order;
    for (size_t k = 0; k < _spots.size(); ++k)
        if (NSPointInRect([self viewPointForLon:_spots[k].lon lat:_spots[k].lat], self.bounds)) order.push_back(k);
    std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) {
        size_t ra = _spots[a].rank ? _spots[a].rank : SIZE_MAX, rb = _spots[b].rank ? _spots[b].rank : SIZE_MAX;
        return ra < rb;
    });
    return order;
}

- (NSAccessibilityCustomRotorItemResult *)rotor:(NSAccessibilityCustomRotor *)rotor
                      resultForSearchParameters:(NSAccessibilityCustomRotorSearchParameters *)search {
    ADIF_ASSERT_MAIN("the map's spots' rotor");
    std::vector<size_t> order = [self spokenSpots];
    NSString *filter = search.filterString;
    if (filter.length) {
        auto unmatched = [&](size_t k) {
            return [ADIFString(_spots[k].spot.activator) rangeOfString:filter options:NSCaseInsensitiveSearch].location == NSNotFound;
        };
        order.erase(std::remove_if(order.begin(), order.end(), unmatched), order.end());
    }
    if (order.empty()) return nil;
    // From the item VoiceOver is on (a spot's element knows its spot), the next or the one before; else the first or last.
    NSInteger from = -1;
    id currentElement = search.currentItem.targetElement;
    ADIFMapElement *current = [currentElement isKindOfClass:ADIFMapElement.class] ? (ADIFMapElement *)currentElement : nil;
    if (const size_t on = current.spot ? [self spotNamed:current.spot] : std::string::npos; on != std::string::npos)
        for (size_t i = 0; i < order.size(); ++i)
            if (order[i] == on) from = (NSInteger)i;
    const bool next = search.searchDirection == NSAccessibilityCustomRotorSearchDirectionNext;
    NSInteger at = from < 0 ? (next ? 0 : (NSInteger)order.size() - 1) : from + (next ? 1 : -1);
    if (at < 0 || at >= (NSInteger)order.size()) return nil;
    ADIFMapElement *e = [self elementForSpot:order[(size_t)at]];
    // NSAccessibilityElement (the class) has the protocol's methods, though its interface doesn't name the protocol.
    auto *result = [[NSAccessibilityCustomRotorItemResult alloc] initWithTargetElement:(id<NSAccessibilityElement>)e];
    result.customLabel = e.accessibilityLabel;
    return result;
}

@end
