// SPDX-License-Identifier: GPL-3.0-or-later

// The contact in hand on the Map: the one New QSO holds, not logged yet, marked where its details put it (currentqso::place(), the
// same answer the Static Map shows), as the New QSO layer. A ring about the place with the call on a card beside it, in the map's
// ink edged with its paper, so that it reads on every palette and by Night; a place known only by its country is told by its shape
// (the ring dashed and empty, the card hollow) and by "about" before the call, not by a colour.
//
// Drawing:  a picture layer of its own (MapLayerTable.h's InHand), over the other marks: a key typed in New QSO draws it again, and
//           nothing else. The legend's section shows while New QSO is open, so that it doesn't come and go with the call.
// Threading: the main thread.
// Life:     shown while the Map, New QSO and the layer are; from a call typed until it is logged, cleared or New QSO is closed. With
//           the Map closed nothing is worked out; opening it shows the contact there is.
// See:      Services/CurrentQso.h; src/core/adif_place.h for the order the details count in.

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

#include <algorithm>
#include <cmath>
#include <string>

using namespace mapview;

namespace {

constexpr CGFloat kCardGap = 5, kCardPad = 6, kEdge = 6;  // between the ring and its card; inside the card; the card and the view's edge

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

#pragma mark - The legend and the hit test

- (void)inHandLegend:(std::vector<ADIFLegendRow> &)rows {
    if (!_newQsoOpen || !_look[kLayerInHand].show) return;
    rows.push_back({7, nil, tr("New QSO")});
    rows.push_back({17, nil, tr("the contact you are logging")});
    rows.push_back({18, nil, tr("about: only its country is known")});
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

}  // namespace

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

void observeInHand() {
    ui::observe(ADIFCurrentQsoChangedNotification, nil, nil, ^(NSNotification *note) {
        if (currentqso::partOf(note) != currentqso::Part::Details) showInHand();
    });
    // Logged: the log marks it now; New QSO opened or closed; the spots, one of which may place it; a window put in the Dock or brought
    // back (the Map's, New QSO's).
    for (NSNotificationName name in @[ ADIFQsoLoggedNotification, ADIFPanelShownNotification, ADIFOpportunitiesChangedNotification,
                                       NSWindowDidMiniaturizeNotification, NSWindowDidDeminiaturizeNotification ])
        ui::observe(name, nil, nil, ^(NSNotification *) { showInHand(); });
}

}  // namespace map
