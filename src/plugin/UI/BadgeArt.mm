// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Award badges, drawn: see BadgeArt.h. Its parts: the colours (a muted tone for a badge not yet earned, the bezels' metals), the
// shapes, the emblems, the text, and the badge put together.
#import "UI/BadgeArt.h"
#import "UI/Theme.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>

using adif::services::BadgeEmblem;
using adif::services::BadgeLook;
using adif::services::BadgeMetal;
using adif::services::BadgeShape;

namespace {

#pragma mark - The colours

// Every colour goes through here: a badge not yet earned is drawn muted (most of its colour taken out, a little lighter).
struct Tone {
    bool earned = true;
    NSColor *operator()(NSColor *c) const {
        if (earned) return c;
        NSColor *s = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        if (!s) return c;
        CGFloat l = 0.299 * s.redComponent + 0.587 * s.greenComponent + 0.114 * s.blueComponent;
        l = 0.25 + l * 0.6;  // flatter, as a faded print
        auto mix = [&](CGFloat v) { return v * 0.18 + l * 0.82; };
        return [NSColor colorWithSRGBRed:mix(s.redComponent) green:mix(s.greenComponent) blue:mix(s.blueComponent) alpha:s.alphaComponent];
    }
    NSColor *operator()(unsigned v, CGFloat alpha = 1) const { return (*this)(theme::srgb((int)v, alpha)); }
};

struct Metal {
    unsigned light, mid, dark, ink;
};
Metal metalOf(BadgeMetal m) {
    switch (m) {
        case BadgeMetal::Bronze: return {0xF3B57A, 0xC97A35, 0x7A4317, 0x3A1E08};
        case BadgeMetal::Silver: return {0xF6F8FA, 0xBFC5CC, 0x6F7782, 0x2A2F36};
        case BadgeMetal::Platinum: return {0xF4F6FC, 0xCBD3E4, 0x7B88A1, 0x262D3B};
        case BadgeMetal::Diamond: return {0xEDFCFF, 0x9FDCEB, 0x3F8AA0, 0x0F3340};
        case BadgeMetal::Sapphire: return {0xA9C2FF, 0x2F5BD8, 0x122A7C, 0xFFFFFF};
        case BadgeMetal::Gold:
        default: return {0xFFE89A, 0xE6B32E, 0x8E600C, 0x3B2600};
    }
}

#pragma mark - The shapes

NSPoint P(CGFloat x, CGFloat y) { return NSMakePoint(x, y); }

// A quadratic curve as NSBezierPath's cubic one (it has no quadratic before macOS 14).
void quadTo(NSBezierPath *p, NSPoint to, NSPoint c) {
    NSPoint from = p.currentPoint;
    [p curveToPoint:to
      controlPoint1:P(from.x + 2.0 / 3 * (c.x - from.x), from.y + 2.0 / 3 * (c.y - from.y))
      controlPoint2:P(to.x + 2.0 / 3 * (c.x - to.x), to.y + 2.0 / 3 * (c.y - to.y))];
}

// The badge's outline in `r` (y down).
NSBezierPath *badgeOutline(BadgeShape shape, NSRect r) {
    CGFloat x0 = NSMinX(r), x1 = NSMaxX(r), y0 = NSMinY(r), y1 = NSMaxY(r), w = NSWidth(r), h = NSHeight(r), cx = NSMidX(r);
    NSBezierPath *p = [NSBezierPath bezierPath];
    switch (shape) {
        case BadgeShape::Medal: return [NSBezierPath bezierPathWithOvalInRect:r];
        case BadgeShape::Arch: {
            CGFloat top = y0 + 0.5 * w;
            [p moveToPoint:P(x0, top)];
            [p curveToPoint:P(cx, y0) controlPoint1:P(x0, y0 + 0.22 * w) controlPoint2:P(cx - 0.28 * w, y0)];
            [p curveToPoint:P(x1, top) controlPoint1:P(cx + 0.28 * w, y0) controlPoint2:P(x1, y0 + 0.22 * w)];
            [p lineToPoint:P(x1, y1 - 0.13 * h)];
            [p curveToPoint:P(cx, y1) controlPoint1:P(x1, y1 - 0.04 * h) controlPoint2:P(cx + 0.22 * w, y1)];
            [p curveToPoint:P(x0, y1 - 0.13 * h) controlPoint1:P(cx - 0.22 * w, y1) controlPoint2:P(x0, y1 - 0.04 * h)];
            [p closePath];
            return p;
        }
        case BadgeShape::Shield:
        default: {
            CGFloat top = y0 + 0.035 * h, rad = 0.1 * w;
            [p moveToPoint:P(x0, top + rad)];
            quadTo(p, P(x0 + rad, top), P(x0, top));
            [p lineToPoint:P(cx - 0.24 * w, top)];
            quadTo(p, P(cx, y0), P(cx - 0.1 * w, top));
            quadTo(p, P(cx + 0.24 * w, top), P(cx + 0.1 * w, top));
            [p lineToPoint:P(x1 - rad, top)];
            quadTo(p, P(x1, top + rad), P(x1, top));
            [p lineToPoint:P(x1, y0 + 0.56 * h)];
            [p curveToPoint:P(cx, y1) controlPoint1:P(x1, y0 + 0.80 * h) controlPoint2:P(cx + 0.26 * w, y0 + 0.92 * h)];
            [p curveToPoint:P(x0, y0 + 0.56 * h) controlPoint1:P(cx - 0.26 * w, y0 + 0.92 * h) controlPoint2:P(x0, y0 + 0.80 * h)];
            [p closePath];
            return p;
        }
    }
}

void fillLinear(NSBezierPath *path, NSArray<NSColor *> *colours, CGFloat angle) {
    [[[NSGradient alloc] initWithColors:colours] drawInBezierPath:path angle:angle];
}

void fillRadial(NSBezierPath *path, NSColor *inner, NSColor *outer, NSPoint centre, CGFloat radius) {
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:inner endingColor:outer];
    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    [g drawFromCenter:centre radius:0 toCenter:centre radius:radius options:NSGradientDrawsAfterEndingLocation];
    [NSGraphicsContext restoreGraphicsState];
}

// A five-pointed star centred at c.
NSBezierPath *star(NSPoint c, CGFloat r) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    for (int i = 0; i < 10; ++i) {
        CGFloat a = -M_PI / 2 + i * M_PI / 5, rr = i % 2 ? r * 0.45 : r;
        NSPoint q = P(c.x + rr * std::cos(a), c.y + rr * std::sin(a));
        if (i == 0) [p moveToPoint:q];
        else [p lineToPoint:q];
    }
    [p closePath];
    return p;
}

// An SF Symbol, the first of `names` this macOS has, tinted, in `r` (flipped).
bool symbol(std::initializer_list<NSString *> names, NSRect r, NSColor *tint) {
    for (NSString *n : names) {
        NSImage *img = [NSImage imageWithSystemSymbolName:n accessibilityDescription:nil];
        if (!img) continue;
        img = [img imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:NSHeight(r) weight:NSFontWeightBold]];
        NSSize sz = img.size;
        CGFloat k = std::min(NSWidth(r) / sz.width, NSHeight(r) / sz.height);
        NSRect fit = NSMakeRect(NSMidX(r) - sz.width * k / 2, NSMidY(r) - sz.height * k / 2, sz.width * k, sz.height * k);
        NSImage *tinted = [NSImage imageWithSize:sz flipped:NO drawingHandler:^BOOL(NSRect b) {
            [img drawInRect:b];
            [tint set];
            NSRectFillUsingOperation(b, NSCompositingOperationSourceAtop);
            return YES;
        }];
        [tinted drawInRect:fit fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        return true;
    }
    return false;
}

#pragma mark - The emblems

// Each emblem is drawn in a square `e`.

void globe(NSRect e, const Tone &tone, bool land = true) {
    CGFloat r = NSWidth(e) / 2, cx = NSMidX(e), cy = NSMidY(e);
    NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect:e];
    fillRadial(disc, tone(0x5FB4F0), tone(0x123E8A), P(cx - 0.3 * r, cy - 0.3 * r), 1.4 * r);
    [NSGraphicsContext saveGraphicsState];
    [disc addClip];
    if (land) {  // two land masses, as a globe on a badge shows them, never a real map
        NSBezierPath *a = [NSBezierPath bezierPath];
        [a moveToPoint:P(cx - 0.62 * r, cy - 0.55 * r)];
        [a curveToPoint:P(cx - 0.05 * r, cy - 0.62 * r) controlPoint1:P(cx - 0.45 * r, cy - 0.85 * r) controlPoint2:P(cx - 0.15 * r, cy - 0.80 * r)];
        [a curveToPoint:P(cx - 0.25 * r, cy - 0.05 * r) controlPoint1:P(cx + 0.05 * r, cy - 0.40 * r) controlPoint2:P(cx - 0.05 * r, cy - 0.15 * r)];
        [a curveToPoint:P(cx - 0.62 * r, cy - 0.55 * r) controlPoint1:P(cx - 0.55 * r, cy + 0.02 * r) controlPoint2:P(cx - 0.80 * r, cy - 0.30 * r)];
        NSBezierPath *b = [NSBezierPath bezierPath];
        [b moveToPoint:P(cx - 0.12 * r, cy + 0.08 * r)];
        [b curveToPoint:P(cx + 0.10 * r, cy + 0.20 * r) controlPoint1:P(cx - 0.02 * r, cy + 0.02 * r) controlPoint2:P(cx + 0.12 * r, cy + 0.05 * r)];
        [b curveToPoint:P(cx - 0.08 * r, cy + 0.85 * r) controlPoint1:P(cx + 0.10 * r, cy + 0.45 * r) controlPoint2:P(cx + 0.02 * r, cy + 0.70 * r)];
        [b curveToPoint:P(cx - 0.12 * r, cy + 0.08 * r) controlPoint1:P(cx - 0.25 * r, cy + 0.55 * r) controlPoint2:P(cx - 0.30 * r, cy + 0.20 * r)];
        NSBezierPath *c = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx + 0.25 * r, cy - 0.55 * r, 0.6 * r, 0.42 * r)];
        for (NSBezierPath *m : {a, b, c}) {
            fillLinear(m, @[ tone(0x8BD86A), tone(0x3E9A3C) ], 90);
        }
    }
    [tone(0xFFFFFF, 0.28) setStroke];
    for (CGFloat k : {0.35, 0.72}) {  // meridians
        NSBezierPath *m = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - k * r, cy - r, 2 * k * r, 2 * r)];
        m.lineWidth = std::max<CGFloat>(0.6, r * 0.03);
        [m stroke];
    }
    for (CGFloat k : {-0.5, 0.0, 0.5}) {  // parallels
        NSBezierPath *l = [NSBezierPath bezierPath];
        CGFloat half = r * std::sqrt(1 - k * k);
        [l moveToPoint:P(cx - half, cy + k * r)];
        [l lineToPoint:P(cx + half, cy + k * r)];
        l.lineWidth = std::max<CGFloat>(0.6, r * 0.03);
        [l stroke];
    }
    fillRadial(disc, tone(0xFFFFFF, 0.38), tone(0xFFFFFF, 0), P(cx - 0.4 * r, cy - 0.45 * r), 0.8 * r);  // its shine
    [NSGraphicsContext restoreGraphicsState];
    [tone(0x0B2A5E, 0.9) setStroke];
    disc.lineWidth = std::max<CGFloat>(0.8, r * 0.04);
    [disc stroke];
}

// A lattice mast with its radio waves, from `top` down to `base` (the middle of its feet), `w` wide at the feet.
void mast(NSPoint top, CGFloat base, CGFloat w, int waves, NSColor *colour) {
    CGFloat h = base - top.y, lw = std::max<CGFloat>(0.8, w * 0.07);
    NSBezierPath *p = [NSBezierPath bezierPath];
    NSPoint l = P(top.x - w / 2, base), r = P(top.x + w / 2, base);
    [p moveToPoint:l];
    [p lineToPoint:top];
    [p lineToPoint:r];
    const int levels = 5;
    for (int i = 0; i < levels; ++i) {  // its braces, crossing between the legs
        CGFloat t0 = (CGFloat)i / levels, t1 = (CGFloat)(i + 1) / levels;
        NSPoint a = P(top.x - w / 2 * t0, top.y + h * t0), b = P(top.x + w / 2 * t1, top.y + h * t1);
        NSPoint c = P(top.x + w / 2 * t0, top.y + h * t0), d = P(top.x - w / 2 * t1, top.y + h * t1);
        [p moveToPoint:a];
        [p lineToPoint:b];
        [p moveToPoint:c];
        [p lineToPoint:d];
    }
    p.lineWidth = lw;
    p.lineJoinStyle = NSLineJoinStyleRound;
    [colour setStroke];
    [p stroke];
    [colour setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(top.x - lw * 1.3, top.y - lw * 1.3, lw * 2.6, lw * 2.6)] fill];
    for (int i = 1; i <= waves; ++i) {  // waves either side of its top
        CGFloat rr = h * 0.12 * i + w * 0.2;
        for (int side : {1, -1}) {
            NSBezierPath *a = [NSBezierPath bezierPath];
            // In a flipped context, angles still run from +x towards +y (down): 0 right, 180 left.
            CGFloat from = side > 0 ? -38 : 142, to = side > 0 ? 38 : 218;
            [a appendBezierPathWithArcWithCenter:top radius:rr startAngle:from endAngle:to];
            a.lineWidth = lw;
            a.lineCapStyle = NSLineCapStyleRound;
            [a stroke];
        }
    }
}

void tree(NSPoint foot, CGFloat h, const Tone &tone) {  // a conifer, its foot at `foot`
    CGFloat w = h * 0.62;
    [tone(0x6B4423) setFill];
    NSRectFill(NSMakeRect(foot.x - w * 0.07, foot.y - h * 0.16, w * 0.14, h * 0.16));
    for (int i = 0; i < 3; ++i) {
        CGFloat bottom = foot.y - h * (0.12 + 0.24 * i), tierH = h * 0.42, tierW = w * (1.0 - 0.22 * i);
        NSBezierPath *t = [NSBezierPath bezierPath];
        [t moveToPoint:P(foot.x - tierW / 2, bottom)];
        [t lineToPoint:P(foot.x, bottom - tierH)];
        [t lineToPoint:P(foot.x + tierW / 2, bottom)];
        [t closePath];
        fillLinear(t, @[ tone(0x2E8B47), tone(0x15552B) ], 0);
    }
}

void trees(NSRect e, const Tone &tone, bool withMast) {
    CGFloat ground = NSMaxY(e) - NSHeight(e) * 0.06, h = NSHeight(e);
    if (withMast) mast(P(NSMidX(e), NSMinY(e) + h * 0.06), ground, h * 0.32, 2, tone(0xE9B533));
    const CGFloat xs[] = {0.08, 0.27, 0.73, 0.92}, hs[] = {0.52, 0.68, 0.70, 0.54};
    for (int i = 0; i < 4; ++i) tree(P(NSMinX(e) + NSWidth(e) * xs[i], ground), h * hs[i], tone);
}

void mountain(NSRect e, const Tone &tone) {
    CGFloat x0 = NSMinX(e), y1 = NSMaxY(e), w = NSWidth(e), h = NSHeight(e);
    NSBezierPath *back = [NSBezierPath bezierPath];
    [back moveToPoint:P(x0 + 0.45 * w, y1)];
    [back lineToPoint:P(x0 + 0.76 * w, NSMinY(e) + 0.35 * h)];
    [back lineToPoint:P(x0 + 1.0 * w, y1)];
    [back closePath];
    fillLinear(back, @[ tone(0x8A9AB8), tone(0x4E5D7A) ], 90);
    NSBezierPath *front = [NSBezierPath bezierPath];
    [front moveToPoint:P(x0, y1)];
    [front lineToPoint:P(x0 + 0.42 * w, NSMinY(e) + 0.12 * h)];
    [front lineToPoint:P(x0 + 0.86 * w, y1)];
    [front closePath];
    fillLinear(front, @[ tone(0x6E7F9E), tone(0x3A4763) ], 90);
    NSBezierPath *snow = [NSBezierPath bezierPath];  // its snow cap
    [snow moveToPoint:P(x0 + 0.42 * w, NSMinY(e) + 0.12 * h)];
    [snow lineToPoint:P(x0 + 0.53 * w, NSMinY(e) + 0.32 * h)];
    [snow lineToPoint:P(x0 + 0.46 * w, NSMinY(e) + 0.28 * h)];
    [snow lineToPoint:P(x0 + 0.40 * w, NSMinY(e) + 0.34 * h)];
    [snow lineToPoint:P(x0 + 0.33 * w, NSMinY(e) + 0.29 * h)];
    [snow closePath];
    [tone(0xFFFFFF) setFill];
    [snow fill];
    mast(P(x0 + 0.42 * w, NSMinY(e) - 0.02 * h), NSMinY(e) + 0.16 * h, 0.08 * w, 1, tone(0xE9B533));
}

void island(NSRect e, const Tone &tone) {
    CGFloat x0 = NSMinX(e), y0 = NSMinY(e), w = NSWidth(e), h = NSHeight(e);
    [tone(0xFFD45C) setFill];  // the sun
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x0 + 0.68 * w, y0 + 0.06 * h, 0.2 * w, 0.2 * w)] fill];
    NSBezierPath *sea = [NSBezierPath bezierPathWithRect:NSMakeRect(x0, y0 + 0.72 * h, w, 0.28 * h)];
    fillLinear(sea, @[ tone(0x3FA9E0), tone(0x1C5FA8) ], -90);
    NSBezierPath *sand = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x0 + 0.12 * w, y0 + 0.64 * h, 0.7 * w, 0.2 * h)];
    fillLinear(sand, @[ tone(0xF5DE9A), tone(0xD8B562) ], -90);
    NSBezierPath *trunk = [NSBezierPath bezierPath];  // a palm
    NSPoint foot = P(x0 + 0.45 * w, y0 + 0.70 * h), crown = P(x0 + 0.36 * w, y0 + 0.22 * h);
    [trunk moveToPoint:foot];
    quadTo(trunk, crown, P(x0 + 0.52 * w, y0 + 0.40 * h));
    trunk.lineWidth = std::max<CGFloat>(1.2, w * 0.06);
    trunk.lineCapStyle = NSLineCapStyleRound;
    [tone(0x8B5A2B) setStroke];
    [trunk stroke];
    const CGFloat ends[][2] = {{-0.30, 0.10}, {-0.22, -0.08}, {0.0, -0.14}, {0.24, -0.06}, {0.30, 0.12}};
    for (const auto &d : ends) {
        NSPoint tip = P(crown.x + d[0] * w, crown.y + d[1] * h + 0.06 * h);
        NSBezierPath *leaf = [NSBezierPath bezierPath];
        [leaf moveToPoint:crown];
        quadTo(leaf, tip, P((crown.x + tip.x) / 2, std::min(crown.y, tip.y) - 0.10 * h));
        quadTo(leaf, crown, P((crown.x + tip.x) / 2, std::min(crown.y, tip.y) + 0.02 * h));
        fillLinear(leaf, @[ tone(0x58C255), tone(0x237A33) ], 90);
    }
}

void grid(NSRect e, const Tone &tone) {
    NSRect sq = NSInsetRect(e, NSWidth(e) * 0.06, NSHeight(e) * 0.06);
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:sq xRadius:NSWidth(sq) * 0.06 yRadius:NSWidth(sq) * 0.06];
    fillLinear(box, @[ tone(0x3C86D4), tone(0x174C93) ], -90);
    [NSGraphicsContext saveGraphicsState];
    [box addClip];
    NSBezierPath *land = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(sq) - NSWidth(sq) * 0.1, NSMinY(sq) + NSHeight(sq) * 0.1,
                                                                           NSWidth(sq) * 0.65, NSHeight(sq) * 0.55)];
    fillLinear(land, @[ tone(0x8BD86A), tone(0x3E9A3C) ], 90);
    [tone(0xFFFFFF, 0.55) setStroke];
    for (int i = 1; i < 4; ++i) {
        NSBezierPath *l = [NSBezierPath bezierPath];
        CGFloat x = NSMinX(sq) + NSWidth(sq) * i / 4, y = NSMinY(sq) + NSHeight(sq) * i / 4;
        [l moveToPoint:P(x, NSMinY(sq))];
        [l lineToPoint:P(x, NSMaxY(sq))];
        [l moveToPoint:P(NSMinX(sq), y)];
        [l lineToPoint:P(NSMaxX(sq), y)];
        l.lineWidth = std::max<CGFloat>(0.6, NSWidth(sq) * 0.02);
        [l stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
    NSRect cell = NSMakeRect(NSMinX(sq) + NSWidth(sq) / 2, NSMinY(sq) + NSHeight(sq) / 4, NSWidth(sq) / 4, NSHeight(sq) / 4);
    [tone(0xFFD34D) setFill];  // one square, worked
    [[NSBezierPath bezierPathWithRect:cell] fill];
    [tone(0xFFFFFF, 0.9) setStroke];
    box.lineWidth = std::max<CGFloat>(0.8, NSWidth(sq) * 0.03);
    [box stroke];
}

void flag(NSRect e, const Tone &tone) {  // stripes and a field of stars
    CGFloat w = NSWidth(e), h = w * 0.62;
    NSRect f = NSMakeRect(NSMinX(e), NSMidY(e) - h / 2, w, h);
    NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:f xRadius:w * 0.03 yRadius:w * 0.03];
    [NSGraphicsContext saveGraphicsState];
    [clip addClip];
    for (int i = 0; i < 7; ++i) {
        [(i % 2 ? tone(0xFFFFFF) : tone(0xD22F3C)) setFill];
        NSRectFill(NSMakeRect(NSMinX(f), NSMinY(f) + h * i / 7, w, h / 7 + 0.5));
    }
    NSRect canton = NSMakeRect(NSMinX(f), NSMinY(f), w * 0.42, h * 4 / 7);
    [tone(0x1D3A8A) setFill];
    NSRectFill(canton);
    [tone(0xFFFFFF) setFill];
    for (int row = 0; row < 3; ++row)
        for (int col = 0; col < 4; ++col) {
            NSPoint c = P(NSMinX(canton) + NSWidth(canton) * (col + 0.5 + (row % 2) * 0.25) / 4.4,
                          NSMinY(canton) + NSHeight(canton) * (row + 0.5) / 3);
            [star(c, NSHeight(canton) * 0.11) fill];
        }
    [NSGraphicsContext restoreGraphicsState];
    [tone(0x000000, 0.25) setStroke];
    clip.lineWidth = 0.8;
    [clip stroke];
}

void emblem(const BadgeLook &look, NSRect e, const Tone &tone) {
    switch (look.emblem) {
        case BadgeEmblem::Globe: globe(e, tone); break;
        case BadgeEmblem::Prefixes: {
            globe(e, tone);
            NSRect tag = NSMakeRect(NSMinX(e) + NSWidth(e) * 0.42, NSMinY(e) + NSHeight(e) * 0.62, NSWidth(e) * 0.62, NSHeight(e) * 0.32);
            NSBezierPath *t = [NSBezierPath bezierPathWithRoundedRect:tag xRadius:NSHeight(tag) * 0.2 yRadius:NSHeight(tag) * 0.2];
            [tone(0x111A2E) setFill];
            [t fill];
            NSDictionary *a = @{
                NSFontAttributeName : [NSFont monospacedSystemFontOfSize:NSHeight(tag) * 0.62 weight:NSFontWeightBold],
                NSForegroundColorAttributeName : tone(0xFFD34D)
            };
            NSSize s = [@"W1" sizeWithAttributes:a];
            [@"W1" drawAtPoint:P(NSMidX(tag) - s.width / 2, NSMidY(tag) - s.height / 2) withAttributes:a];
            break;
        }
        case BadgeEmblem::Continents: {
            globe(e, tone, false);
            CGFloat r = NSWidth(e) / 2, cx = NSMidX(e), cy = NSMidY(e);
            const struct {
                CGFloat x, y, w, hgt;
                unsigned c;
            } lands[] = {{-0.62, -0.50, 0.42, 0.40, 0x4CC764}, {-0.38, 0.05, 0.28, 0.55, 0xF39C34}, {-0.05, -0.62, 0.30, 0.26, 0x3FB6E8},
                         {0.0, -0.20, 0.32, 0.62, 0xF5D33F}, {0.30, -0.50, 0.45, 0.42, 0xE2504B}, {0.38, 0.28, 0.30, 0.24, 0xA368D8}};
            [NSGraphicsContext saveGraphicsState];
            [[NSBezierPath bezierPathWithOvalInRect:e] addClip];
            for (const auto &l : lands) {
                [tone(l.c) setFill];
                [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx + l.x * r, cy + l.y * r, l.w * r, l.hgt * r)] fill];
            }
            [NSGraphicsContext restoreGraphicsState];
            break;
        }
        case BadgeEmblem::Zones: {
            globe(e, tone);
            CGFloat r = NSWidth(e) / 2;
            [NSGraphicsContext saveGraphicsState];
            [[NSBezierPath bezierPathWithOvalInRect:e] addClip];
            for (int i = 0; i < 6; i += 2) {  // alternate zones shaded
                [tone(0x000000, 0.16) setFill];
                NSRectFillUsingOperation(NSMakeRect(NSMinX(e) + i * r / 3, NSMinY(e), r / 3, NSHeight(e)), NSCompositingOperationSourceOver);
            }
            [NSGraphicsContext restoreGraphicsState];
            break;
        }
        case BadgeEmblem::States: flag(NSInsetRect(e, -NSWidth(e) * 0.08, 0), tone); break;
        case BadgeEmblem::Grid: grid(e, tone); break;
        case BadgeEmblem::Bands:
            mast(P(NSMidX(e), NSMinY(e) + NSHeight(e) * 0.12), NSMaxY(e), NSWidth(e) * 0.36, 3, tone(0xFFD34D));
            break;
        case BadgeEmblem::Satellite: {
            NSRect g = NSInsetRect(e, NSWidth(e) * 0.16, NSHeight(e) * 0.16);
            globe(g, tone);
            NSBezierPath *orbit =
                [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMinX(e), NSMidY(e) - NSHeight(e) * 0.18, NSWidth(e), NSHeight(e) * 0.36)];
            NSAffineTransform *t = [NSAffineTransform transform];
            [t translateXBy:NSMidX(e) yBy:NSMidY(e)];
            [t rotateByDegrees:-20];
            [t translateXBy:-NSMidX(e) yBy:-NSMidY(e)];
            [orbit transformUsingAffineTransform:t];
            orbit.lineWidth = std::max<CGFloat>(1, NSWidth(e) * 0.03);
            [tone(0xFFD34D) setStroke];
            [orbit stroke];
            NSPoint s = P(NSMaxX(e) - NSWidth(e) * 0.10, NSMinY(e) + NSHeight(e) * 0.28);
            CGFloat u = NSWidth(e) * 0.07;
            [tone(0xE8ECF2) setFill];
            NSRectFill(NSMakeRect(s.x - u * 0.6, s.y - u * 0.6, u * 1.2, u * 1.2));
            [tone(0x2F5BD8) setFill];
            NSRectFill(NSMakeRect(s.x - u * 2.4, s.y - u * 0.35, u * 1.6, u * 0.7));
            NSRectFill(NSMakeRect(s.x + u * 0.8, s.y - u * 0.35, u * 1.6, u * 0.7));
            break;
        }
        case BadgeEmblem::Parks: trees(e, tone, true); break;
        case BadgeEmblem::Hunter: {
            trees(e, tone, false);
            NSRect b = NSMakeRect(NSMinX(e) + NSWidth(e) * 0.2, NSMinY(e) + NSHeight(e) * 0.36, NSWidth(e) * 0.6, NSHeight(e) * 0.44);
            if (!symbol({@"binoculars.fill"}, b, tone(0x1A1F2B))) {
                CGFloat d = NSWidth(b) * 0.42;  // two lenses and their bridge
                [tone(0x1A1F2B) setFill];
                NSRectFill(NSMakeRect(NSMidX(b) - d * 0.3, NSMinY(b) + d * 0.2, d * 0.6, d * 0.4));
                for (CGFloat x : {NSMinX(b), NSMaxX(b) - d}) {
                    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, NSMaxY(b) - d, d, d)] fill];
                    fillRadial([NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + d * 0.2, NSMaxY(b) - d * 0.8, d * 0.6, d * 0.6)], tone(0x8FD3FF),
                               tone(0x1F5FA8), P(x + d * 0.4, NSMaxY(b) - d * 0.6), d * 0.4);
                }
            }
            break;
        }
        case BadgeEmblem::Activator: {
            trees(e, tone, false);
            CGFloat w = NSWidth(e), h = NSHeight(e), ground = NSMaxY(e) - h * 0.06;
            mast(P(NSMinX(e) + w * 0.70, NSMinY(e) + h * 0.10), ground, w * 0.18, 2, tone(0x5A6475));
            NSBezierPath *tent = [NSBezierPath bezierPath];
            [tent moveToPoint:P(NSMinX(e) + w * 0.16, ground)];
            [tent lineToPoint:P(NSMinX(e) + w * 0.40, NSMinY(e) + h * 0.42)];
            [tent lineToPoint:P(NSMinX(e) + w * 0.64, ground)];
            [tent closePath];
            fillLinear(tent, @[ tone(0xFFD24F), tone(0xD99A1E) ], 0);
            NSBezierPath *door = [NSBezierPath bezierPath];
            [door moveToPoint:P(NSMinX(e) + w * 0.34, ground)];
            [door lineToPoint:P(NSMinX(e) + w * 0.40, NSMinY(e) + h * 0.62)];
            [door lineToPoint:P(NSMinX(e) + w * 0.46, ground)];
            [door closePath];
            [tone(0x8A5A10) setFill];
            [door fill];
            break;
        }
        case BadgeEmblem::Rover: {
            trees(e, tone, false);
            NSRect f = NSMakeRect(NSMinX(e) + NSWidth(e) * 0.28, NSMinY(e) + NSHeight(e) * 0.18, NSWidth(e) * 0.44, NSHeight(e) * 0.74);
            symbol({@"figure.hiking", @"figure.walk"}, f, tone(0x1A1F2B));
            break;
        }
        case BadgeEmblem::Summit: mountain(e, tone); break;
        case BadgeEmblem::Island: island(e, tone); break;
        case BadgeEmblem::Club: {
            trees(e, tone, false);
            NSRect f = NSMakeRect(NSMinX(e) + NSWidth(e) * 0.1, NSMinY(e) + NSHeight(e) * 0.30, NSWidth(e) * 0.8, NSHeight(e) * 0.5);
            symbol({@"person.3.fill"}, f, tone(0x1A1F2B));
            break;
        }
        case BadgeEmblem::Radio:
        default: mast(P(NSMidX(e), NSMinY(e) + NSHeight(e) * 0.12), NSMaxY(e), NSWidth(e) * 0.34, 2, tone(0xFFD34D)); break;
    }
}

#pragma mark - The text

// Text in a box, centred, its size shrunk until it fits `width` (never below `least`).
void fitted(const std::string &s, NSPoint centre, CGFloat width, CGFloat size, CGFloat least, NSColor *fill, NSColor *edge) {
    if (s.empty()) return;
    NSString *str = [NSString stringWithUTF8String:s.c_str()] ?: @"";
    NSDictionary *a = nil;
    NSSize sz = NSZeroSize;
    for (CGFloat pt = size;; pt -= 0.5) {
        NSMutableDictionary *d = [@{NSFontAttributeName : [NSFont systemFontOfSize:pt weight:NSFontWeightHeavy],
                                    NSForegroundColorAttributeName : fill} mutableCopy];
        if (edge) d[NSStrokeColorAttributeName] = edge, d[NSStrokeWidthAttributeName] = @(-2.5);
        a = d;
        sz = [str sizeWithAttributes:a];
        if (sz.width <= width || pt <= least) break;
    }
    NSRect r = NSMakeRect(centre.x - std::min(sz.width, width) / 2, centre.y - sz.height / 2, std::min(sz.width, width), sz.height);
    [str drawWithRect:r options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine attributes:a];
}

}  // namespace

#pragma mark - The badge

CGFloat ADIFBadgeWidth(const BadgeLook &look, CGFloat height) { return look.shape == BadgeShape::Medal ? height * 0.94 : height * 0.84; }

void ADIFDrawBadge(const BadgeLook &look, const std::string &colour, bool earned, NSRect rect) {
    Tone tone;
    tone.earned = earned;
    const CGFloat H = NSHeight(rect), W = ADIFBadgeWidth(look, H);
    NSRect r = NSMakeRect(NSMidX(rect) - W / 2, NSMinY(rect), W, H);
    if (look.shape == BadgeShape::Medal) r = NSMakeRect(NSMidX(rect) - W / 2, NSMinY(rect) + (H - W) * 0.15, W, W);
    Metal m = metalOf(look.metal);
    NSBezierPath *outer = badgeOutline(look.shape, r);

    [NSGraphicsContext saveGraphicsState];  // the badge's shadow, when earned
    if (earned) {
        NSShadow *sh = [[NSShadow alloc] init];
        sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.35];
        sh.shadowOffset = NSMakeSize(0, -H * 0.02);  // down, in a flipped view
        sh.shadowBlurRadius = H * 0.04;
        [sh set];
    }
    [tone(m.mid) setFill];
    [outer fill];
    [NSGraphicsContext restoreGraphicsState];
    fillLinear(outer, @[ tone(m.light), tone(m.mid), tone(m.dark) ], -70);  // the bezel

    CGFloat bezel = look.shape == BadgeShape::Medal ? W * 0.085 : W * 0.06;
    NSRect inner = NSInsetRect(r, bezel, bezel);
    NSBezierPath *field = badgeOutline(look.shape, inner);
    bool day = look.shape != BadgeShape::Shield;  // activities and medals: a daytime scene; shields: the night sky
    unsigned own = 0;
    bool hasOwn = colour.size() == 7 && colour[0] == '#';
    if (hasOwn) own = (unsigned)std::strtoul(colour.c_str() + 1, nullptr, 16);
    if (day) {
        fillLinear(field, @[ tone(0x8FD0F5), tone(0xD8F1FF), tone(0xE9F7E6) ], -90);
    } else if (hasOwn) {
        NSColor *c = theme::srgb((int)own);
        fillRadial(field, tone([c blendedColorWithFraction:0.15 ofColor:NSColor.whiteColor]),
                   tone([c blendedColorWithFraction:0.6 ofColor:NSColor.blackColor]),
                   P(NSMidX(inner), NSMinY(inner) + NSHeight(inner) * 0.4), NSHeight(inner) * 0.75);
    } else {
        fillRadial(field, tone(0x24498F), tone(0x0A1736), P(NSMidX(inner), NSMinY(inner) + NSHeight(inner) * 0.4), NSHeight(inner) * 0.75);
    }
    [NSGraphicsContext saveGraphicsState];
    [field addClip];
    if (!day) {  // a few stars, the same for the same award
        unsigned seed = 2166136261u;
        for (char ch : look.title + look.ribbon) seed = (seed ^ (unsigned char)ch) * 16777619u;
        [tone(0xFFFFFF, 0.65) setFill];
        for (int i = 0; i < 14; ++i) {
            seed = seed * 1103515245u + 12345u;
            CGFloat x = NSMinX(inner) + (seed % 1000) / 1000.0 * NSWidth(inner);
            seed = seed * 1103515245u + 12345u;
            CGFloat y = NSMinY(inner) + (seed % 1000) / 1000.0 * NSHeight(inner) * 0.7, d = H * 0.008 * (1 + i % 3);
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, y, d, d)] fill];
        }
    } else {  // the ground
        NSBezierPath *ground = [NSBezierPath bezierPathWithRect:NSMakeRect(NSMinX(inner), NSMinY(inner) + NSHeight(inner) * 0.66, NSWidth(inner),
                                                                           NSHeight(inner) * 0.34)];
        fillLinear(ground, @[ tone(0x86C96E), tone(0x3E8C45) ], -90);
    }
    // Where the title goes, and how wide it may be: on a shield across its top; on an arch or a medal lower, where the
    // round top is wide enough, and no wider than the curve there.
    const CGFloat textH = H * 0.13;
    CGFloat titleY = NSMinY(r) + bezel + H * 0.085, titleW = NSWidth(inner) * 0.8;
    if (look.shape != BadgeShape::Shield) {
        CGFloat R = NSWidth(inner) / 2, centreY = NSMinY(inner) + R;  // the round top's circle
        titleY = NSMinY(inner) + R * (look.shape == BadgeShape::Medal ? 0.42 : 0.46);
        CGFloat above = centreY - (titleY - textH * 0.5);  // the text's top edge, above the centre
        titleW = 2 * std::sqrt(std::max<CGFloat>(0, R * R - above * above)) * 0.9;
    }
    CGFloat ribbonY = look.shape == BadgeShape::Shield ? 0.74 : look.shape == BadgeShape::Arch ? 0.76 : 0.74;
    // The emblem, between the title and the ribbon.
    CGFloat eTop = look.title.empty() ? NSMinY(inner) + H * 0.06 : titleY + textH * 0.6 + H * 0.02, eBottom = NSMinY(r) + H * ribbonY - H * 0.05;
    if (look.shape == BadgeShape::Medal) eBottom = NSMinY(r) + NSHeight(r) * ribbonY - H * 0.04;
    CGFloat side = std::min(eBottom - eTop, NSWidth(inner) * 0.78);
    NSRect e = NSMakeRect(NSMidX(r) - side / 2, eBottom - side, side, side);
    emblem(look, e, tone);
    [NSGraphicsContext restoreGraphicsState];
    [tone(m.dark) setStroke];
    field.lineWidth = std::max<CGFloat>(0.8, H * 0.008);
    [field stroke];
    outer.lineWidth = std::max<CGFloat>(0.8, H * 0.01);
    [outer stroke];

    // The title, across the top.
    if (!look.title.empty()) {
        bool dark = day;  // dark letters on a daytime scene, gold ones on the night sky
        fitted(look.title, P(NSMidX(r), titleY), titleW, textH, H * 0.055, dark ? tone(0x14254A) : tone(0xFFD34D),
               dark ? tone(0xFFFFFF) : tone(0x4A3300));
    }

    // The ribbon, wider than the badge, with its folded ends behind.
    if (!look.ribbon.empty()) {
        CGFloat rh = H * 0.15, cy = (look.shape == BadgeShape::Medal ? NSMinY(r) + NSHeight(r) * ribbonY : NSMinY(r) + H * ribbonY);
        CGFloat x0 = NSMinX(r) - W * 0.07, x1 = NSMaxX(r) + W * 0.07, sag = H * 0.025;
        for (int side : {-1, 1}) {
            NSBezierPath *tail = [NSBezierPath bezierPath];
            CGFloat outerX = side < 0 ? x0 - W * 0.06 : x1 + W * 0.06, innerX = side < 0 ? x0 + W * 0.06 : x1 - W * 0.06;
            [tail moveToPoint:P(innerX, cy - rh * 0.2)];
            [tail lineToPoint:P(outerX, cy - rh * 0.2)];
            [tail lineToPoint:P(outerX + side * -W * 0.04, cy + rh * 0.35)];
            [tail lineToPoint:P(outerX, cy + rh * 0.9)];
            [tail lineToPoint:P(innerX, cy + rh * 0.9)];
            [tail closePath];
            fillLinear(tail, @[ tone(m.mid), tone(m.dark) ], -90);
            [tone(m.dark) setStroke];
            tail.lineWidth = 0.8;
            [tail stroke];
        }
        NSBezierPath *band = [NSBezierPath bezierPath];
        [band moveToPoint:P(x0, cy - rh / 2)];
        quadTo(band, P(x1, cy - rh / 2), P(NSMidX(r), cy - rh / 2 + sag * 2));
        [band lineToPoint:P(x1, cy + rh / 2)];
        quadTo(band, P(x0, cy + rh / 2), P(NSMidX(r), cy + rh / 2 + sag * 2));
        [band closePath];
        fillLinear(band, @[ tone(m.light), tone(m.mid), tone(m.dark) ], -90);
        [tone(m.dark) setStroke];
        band.lineWidth = std::max<CGFloat>(0.8, H * 0.008);
        [band stroke];
        fitted(look.ribbon, P(NSMidX(r), cy + sag), (x1 - x0) * 0.86, H * 0.085, H * 0.05, tone(m.ink), nil);
    }

    // A star under it all.
    if (look.shape != BadgeShape::Medal) {
        CGFloat sy = look.shape == BadgeShape::Shield ? NSMinY(r) + H * 0.885 : NSMinY(r) + H * 0.905;
        NSBezierPath *s = star(P(NSMidX(r), sy), H * 0.035);
        fillLinear(s, @[ tone(m.light), tone(m.mid) ], -90);
        [tone(m.dark) setStroke];
        s.lineWidth = 0.6;
        [s stroke];
    }

    // Not yet earned: a lock in a disc at its upper right.
    if (!earned) {
        CGFloat d = H * 0.2;
        NSRect lockDisc = NSMakeRect(NSMaxX(r) - d * 0.75, NSMinY(r) + H * 0.02, d, d);
        [[NSColor colorWithWhite:1 alpha:0.95] setFill];
        NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect:lockDisc];
        [disc fill];
        [[NSColor colorWithWhite:0 alpha:0.25] setStroke];
        disc.lineWidth = 0.8;
        [disc stroke];
        symbol({@"lock.fill", @"lock"}, NSInsetRect(lockDisc, d * 0.24, d * 0.22), [NSColor colorWithWhite:0.25 alpha:1]);
    }
}
