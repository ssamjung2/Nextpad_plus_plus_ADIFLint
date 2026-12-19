// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The contact in hand on the Map: the one New QSO holds, not logged yet, marked where its details put it (currentqso::place(), the
// same answer the Static Map shows), as the New QSO layer: a ring about the place, with the call on a card beside it. Shown while
// the Map, New QSO and the layer are, from a call typed until it is logged, cleared or New QSO is closed. Its parts: the marker, the
// move, the legend and the hit test (MapView.h, the category InHand); what the Map follows (interface in MapInternal.h).
//
// Drawing:    a picture layer of its own (MapLayerTable.h's InHand), over the other marks; a key typed in New QSO draws only it again.
// Threading:  the main thread.
// See:        Services/CurrentQso.h; src/core/adif_place.h for the order the details count in.

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Observe.h"
#import "Foundation/Strings.h"
#import "Services/CurrentQso.h"
#import "Services/Opportunities.h"
#import "Windowing/Panels.h"

#include "adif_layout.h"
#include "adif_viewport.h"

#include <algorithm>
#include <cmath>
#include <string>

using namespace mapview;

namespace {

constexpr CGFloat kCardGap = 5, kCardPad = 6, kEdge = 6;  // between the ring and its card; inside the card; the card and the view's edge
constexpr double kMargin = 48;                            // the map moved to it: its place at least this far inside the view's edges

// The marker in the map's ink edged with its paper, so that it reads on every palette and by Night. A place known only by its
// country is told by its shape (the ring dashed and empty, the card hollow) and by "about" before the call, not by a colour.
NSColor *ink(const MapPalette &pal, CGFloat alpha = 1) { return [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:alpha]; }
NSColor *paper(const MapPalette &pal, CGFloat alpha = 1) { return [NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:alpha]; }

}  // namespace

@implementation ADIFMapView (InHand)

#pragma mark - The contact

- (void)setInHand:(const ADIFMapInHand &)contact {
    ADIF_ASSERT_MAIN("the Map's contact in hand set");
    if (contact == _inHand) return;
    _inHand = contact;
    [self markChanges:kChangeInHand];
    if (_hover.kind == ADIFMapHit::InHand) [self hoverCleared];  // it may have moved from under the pointer
    if (_selected.kind == ADIFMapHit::InHand) [self selectHit:contact ? _selected : ADIFMapHit()];
}

- (const ADIFMapInHand &)inHand {
    return _inHand;
}

#pragma mark - Its marker

- (BOOL)inHandAt:(NSPoint *)p radius:(double *)r {
    if (!_inHand || !_look[kLayerInHand].show) return NO;
    *p = [self viewPointForLon:_inHand.place.lon lat:_inHand.place.lat];
    *r = 7 + 7 * _look.marker;  // round a spot or a park's badge there, which stays in sight inside it
    return p->x > -1e5;         // off the projection (behind the globe): far outside the view
}

- (NSString *)inHandText {
    return ADIFString(_inHand.place.approximate ? trf("about {call}", {{"call", _inHand.call}}) : _inHand.call);
}

- (NSDictionary *)inHandTextLook {
    const MapPalette &pal = paletteAt(_look.palette);
    return @{NSFontAttributeName : [NSFont systemFontOfSize:12 * _look.textScale weight:NSFontWeightBold],
             NSForegroundColorAttributeName : _inHand.place.approximate ? ink(pal) : paper(pal)};
}

// The card with its call, right of the ring; left of it where the view ends first.
- (NSRect)inHandCardAt:(NSPoint)p radius:(double)r {
    NSSize text = [[self inHandText] sizeWithAttributes:[self inHandTextLook]];
    NSSize size = NSMakeSize(std::ceil(text.width) + 2 * kCardPad, std::ceil(text.height) + 4);
    NSRect card = NSMakeRect(p.x + r + kCardGap, std::round(p.y - size.height / 2), size.width, size.height);
    if (NSMaxX(card) > NSMaxX(self.bounds) - kEdge && p.x - r - kCardGap - size.width > NSMinX(self.bounds) + kEdge)
        card.origin.x = p.x - r - kCardGap - size.width;
    return card;
}

- (void)drawInHandRingAt:(NSPoint)p radius:(double)r approximate:(BOOL)approximate lit:(BOOL)lit {
    const MapPalette &pal = paletteAt(_look.palette);
    const bool small = r < 7;  // the legend's
    const CGFloat width = (small ? 1.6 : 2.6) + (lit ? 1.2 : 0);
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - r, p.y - r, 2 * r, 2 * r)];
    ring.lineWidth = width + (small ? 1.4 : 3);
    [paper(pal, 0.7) setStroke];  // its edge, on land and sea of any shade
    [ring stroke];
    ring.lineWidth = width;
    if (approximate) {  // whole dashes and gaps round it
        const CGFloat step = 2 * M_PI * r / (small ? 6 : 10), dash[] = {step * 0.6, step * 0.4};
        [ring setLineDash:dash count:2 phase:0];
    }
    [ink(pal) setStroke];
    [ring stroke];
    if (approximate) return;  // empty: the place isn't known
    const CGFloat dot = small ? 1.5 : 2.4;
    NSBezierPath *middle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - dot, p.y - dot, 2 * dot, 2 * dot)];
    middle.lineWidth = small ? 1 : 2;
    [paper(pal, 0.7) setStroke];
    [middle stroke];
    [ink(pal) setFill];
    [middle fill];
}

- (void)drawInHand:(MapDrawCtx &)d lit:(BOOL)lit {
    MAP_INTERVAL("drawInHand");
    NSPoint p;
    double r = 0;
    if (![self inHandAt:&p radius:&r]) return;
    const MapPalette &pal = *d.pal;
    CGContextRestoreGState(d.ctx);  // outside the world's clip: the ring and the card reach past its edge
    [self drawInHandRingAt:p radius:r approximate:_inHand.place.approximate lit:lit];
    const NSRect card = [self inHandCardAt:p radius:r];
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:card xRadius:NSHeight(card) / 2 yRadius:NSHeight(card) / 2];
    const bool hollow = _inHand.place.approximate;
    box.lineWidth = lit ? 3 : 1.5;
    [hollow ? paper(pal, 0.85) : ink(pal) setFill];
    [box fill];
    [hollow || lit ? ink(pal) : paper(pal, 0.7) setStroke];
    [box stroke];
    [[self inHandText] drawAtPoint:NSMakePoint(NSMinX(card) + kCardPad, NSMinY(card) + 2) withAttributes:[self inHandTextLook]];
    CGContextSaveGState(d.ctx);
    [d.world addClip];
}

#pragma mark - The move

// When the contact settles (its lookup answers, or a field of New QSO's is left: currentqso::settle) with its marker out of view, the
// map goes there: no further than it must (adif_viewport.h), at the zoom it has, with no animation; on the globe by turning. Once for
// each place, so the operator can move the map away. Nothing else here moves the map: not a key typed, the layer turned on, a Quick
// View, a workflow or an operating style.

// Whether the pointer went down on the map and hasn't come up. A drag's first step may be no gesture yet (gestureStepBegins:); and
// leaving a field by a click on the map settles the contact before the map has the click, which is for the map as it is.
- (BOOL)pressedHere {
    if (_held) return YES;
    NSEvent *e = NSApp.currentEvent;
    return e.type == NSEventTypeLeftMouseDown && e.window == self.window &&
           NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds);
}

- (void)bringInHandInClearOf:(const std::vector<NSRect> &)covers {
    if (!_inHand || !_look[kLayerInHand].show || self.gesturing || [self pressedHere]) return;
    const NSRect b = self.bounds;
    adif::Viewport now;
    now.pr = _pr, now.cx = _cx, now.cy = _cy, now.scale = [self ppu], now.width = NSWidth(b), now.height = NSHeight(b);
    auto cover = [&](NSRect r) {
        if (!NSIsEmptyRect(r)) now.covered.push_back({NSMinX(r) - NSMinX(b), NSMinY(r) - NSMinY(b), NSMaxX(r) - NSMinX(b), NSMaxY(r) - NSMinY(b)});
    };
    cover(_legendFrame), cover(_rateFrame), cover(_infoFrame);
    for (NSRect r : covers) cover(r);
    const double radius = 7 + 7 * _look.marker + 2;  // its ring (inHandAt:radius:) and the ring's edge
    if (adif::inView(now, _inHand.place.lat, _inHand.place.lon, radius)) return;
    const adif::Viewport to = adif::broughtIn(now, _inHand.place.lat, _inHand.place.lon, radius, kMargin);
    _pr = to.pr, _cx = to.cx, _cy = to.cy;
    [self viewChanged];
}

#pragma mark - The legend and the hit test

// While New QSO is open, not while it has a call, so that the section doesn't come and go with the call.
- (void)inHandLegend:(std::vector<ADIFLegendRow> &)rows {
    if (!_newQsoOpen || !_look[kLayerInHand].show) return;
    rows.push_back({LegendMark::Heading, nil, tr("New QSO")});
    rows.push_back({LegendMark::InHand, nil, tr("the contact you are logging")});
    rows.push_back({LegendMark::InHandRough, nil, tr("about: only its country is known")});
}

- (BOOL)hitInHand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    NSPoint at;
    double r = 0;
    if (![self inHandAt:&at radius:&r]) return NO;
    const double from = std::hypot(p.x - at.x, p.y - at.y);
    if (std::fabs(from - r) > 4 && !NSPointInRect(p, [self inHandCardAt:at radius:r])) return NO;
    h.kind = ADIFMapHit::InHand, h.index = 0;
    return YES;
}

- (BOOL)hitInsideInHand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    NSPoint at;
    double r = 0;
    if (![self inHandAt:&at radius:&r] || std::hypot(p.x - at.x, p.y - at.y) > r) return NO;
    h.kind = ADIFMapHit::InHand, h.index = 0;
    return YES;
}

@end

#pragma mark - What the Map follows

namespace map {

namespace {

// New QSO's call, as it will be logged: upper case, no spaces round it.
std::string callInHand() {
    for (const auto &[name, value] : currentqso::fields())
        if (name == "CALL")
            return ADIFStd([ADIFString(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].uppercaseString);
    return "";
}

// The place the map was last moved for, or left as it was for: each once, until the contact is logged or cleared.
ADIFMapInHand movedFor;

}  // namespace

// With the Map closed nothing is worked out; opening it shows the contact there is.
void showInHand() {
    ADIF_ASSERT_MAIN("the contact in hand shown on the Map");
    if (!mapShown()) return;
    const bool open = panels::shown(adif::layout::kNewQso);
    mw.view.newQsoOpen = open;
    ADIFMapInHand contact;
    if (open && !currentqso::logged() && mw.view.look[kLayerInHand].show) contact.call = callInHand();
    if (!contact.call.empty()) contact.place = currentqso::place();
    [mw.view setInHand:contact];
}

void bringInHandIn() {
    ADIF_ASSERT_MAIN("the Map moved to the contact in hand");
    if (!mapShown() || !currentqso::settled()) return;
    const ADIFMapInHand &c = mw.view.inHand;
    if (!c || (c.call == movedFor.call && c.place.lat == movedFor.place.lat && c.place.lon == movedFor.place.lon)) return;
    if (currentqso::answerDue() && c.place.from > adif::PlaceFrom::Lookup) return;  // its callbook may place it better in a moment
    movedFor = c;
    std::vector<NSRect> covers;
    if (mw.nav && !mw.nav.hidden) covers.push_back([mw.view convertRect:mw.nav.bounds fromView:mw.nav]);
    [mw.view bringInHandInClearOf:covers];
}

void observeInHand() {
    ui::observe(ADIFCurrentQsoChangedNotification, nil, nil, ^(NSNotification *note) {
        const currentqso::Part part = currentqso::partOf(note);
        if (part == currentqso::Part::Settled) return bringInHandIn();
        if (part == currentqso::Part::Fields && callInHand().empty()) movedFor = ADIFMapInHand();  // the next contact is another
        if (part != currentqso::Part::Details) showInHand();
    });
    // Logged: the log marks it now; New QSO opened or closed; the spots, one of which may place it; a window put in the Dock or brought
    // back (the Map's, New QSO's).
    for (NSNotificationName name in @[ ADIFQsoLoggedNotification, ADIFPanelShownNotification, ADIFOpportunitiesChangedNotification,
                                       NSWindowDidMiniaturizeNotification, NSWindowDidDeminiaturizeNotification ])
        ui::observe(name, nil, nil, ^(NSNotification *) { showInHand(); });
    ui::observe(ADIFQsoLoggedNotification, nil, nil, ^(NSNotification *) { movedFor = ADIFMapInHand(); });
}

}  // namespace map
