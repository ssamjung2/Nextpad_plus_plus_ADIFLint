// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The theme: see Theme.h. Its parts: the text styles' fonts, the colours (some by the appearance they are drawn in), the status
// display's palette, and hosting (handed to Night Mode, UI/Night.h).
#import "UI/Theme.h"

#import "UI/Night.h"
#include "adif_needs.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace theme {

// A text style's size as the system gives it. Each token asks once (the sizes are fixed) and gives the system font at that size:
// the style's own font has its own leading, so a label in it would be taller than one in the system font.
static CGFloat sizeOf(NSFontTextStyle style) { return [NSFont preferredFontForTextStyle:style options:@{}].pointSize; }

NSFont *largeTitle(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleLargeTitle);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *title1(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleTitle1);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *title2(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleTitle2);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *title3(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleTitle3);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *headline(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleHeadline);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *body(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleBody);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *callout(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleCallout);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *small(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleSubheadline);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *footnote(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleFootnote);
    return [NSFont systemFontOfSize:size weight:weight];
}
NSFont *caption2(NSFontWeight weight) {
    static const CGFloat size = sizeOf(NSFontTextStyleCaption2);
    return [NSFont systemFontOfSize:size weight:weight];
}

NSFont *monospaced(NSFont *style) {
    NSNumber *weight = [style.fontDescriptor objectForKey:NSFontTraitsAttribute][NSFontWeightTrait];
    return [NSFont monospacedSystemFontOfSize:style.pointSize weight:weight ? weight.doubleValue : NSFontWeightRegular];
}

NSFont *digits(CGFloat size, NSFontWeight weight) { return [NSFont monospacedDigitSystemFontOfSize:size weight:weight]; }

NSColor *accent() { return NSColor.controlAccentColor; }

NSColor *activityAccent(int activity) {
    switch (activity) {
        case 0: return NSColor.systemPurpleColor;
        case 1: return NSColor.systemOrangeColor;
        case 3: return NSColor.systemTealColor;
        default: return NSColor.systemGreenColor;
    }
}

NSColor *fine() { return NSColor.systemGreenColor; }
NSColor *warning() { return NSColor.systemOrangeColor; }
NSColor *error() { return NSColor.systemRedColor; }
NSColor *faint() { return NSColor.secondaryLabelColor; }
NSColor *fainter() { return NSColor.tertiaryLabelColor; }
NSColor *separator() { return NSColor.separatorColor; }

// A colour by the appearance it is drawn in. With Increase Contrast on, AppKit gives a view an accessibility appearance, whose name
// is one to match against, never to set (NSAppearance.h): a colour that follows it asks for the best match among the four.
static NSColor *byLook(NSColor *light, NSColor *dark, NSColor *lightContrast, NSColor *darkContrast) {
    return [NSColor colorWithName:nil
                  dynamicProvider:^NSColor *(NSAppearance *appearance) {
                      NSAppearanceName look = [appearance bestMatchFromAppearancesWithNames:@[
                          NSAppearanceNameAqua, NSAppearanceNameDarkAqua, NSAppearanceNameAccessibilityHighContrastAqua,
                          NSAppearanceNameAccessibilityHighContrastDarkAqua
                      ]];
                      if ([look isEqualToString:NSAppearanceNameAccessibilityHighContrastDarkAqua]) return darkContrast;
                      if ([look isEqualToString:NSAppearanceNameAccessibilityHighContrastAqua]) return lightContrast;
                      return [look isEqualToString:NSAppearanceNameDarkAqua] ? dark : light;
                  }];
}

NSColor *insetFill() {
    NSColor *light = [NSColor.blackColor colorWithAlphaComponent:0.025], *dark = [NSColor.blackColor colorWithAlphaComponent:0.16];
    return byLook(light, dark, light, dark);
}
// With Increase Contrast, an edge about 3:1 against what is round it (WCAG's for a part of the interface): black on light, white on dark.
NSColor *insetEdge() {
    return byLook([NSColor.blackColor colorWithAlphaComponent:0.14], [NSColor.blackColor colorWithAlphaComponent:0.42],
                  [NSColor.blackColor colorWithAlphaComponent:0.45], [NSColor.whiteColor colorWithAlphaComponent:0.45]);
}
NSColor *insetBand() {
    NSColor *light = [NSColor.whiteColor colorWithAlphaComponent:0.55], *dark = [NSColor.whiteColor colorWithAlphaComponent:0.035];
    return byLook(light, dark, light, dark);
}
NSColor *liftShadow() { return [NSColor colorWithWhite:0 alpha:0.35]; }

NSColor *mapLand() { return NSColor.systemGreenColor; }
NSColor *mapYourStation() { return NSColor.systemOrangeColor; }
NSColor *mapContact() { return NSColor.systemBlueColor; }

NSColor *severity(int s) {
    switch (s) {
        case 3: return fine();
        case 2: return error();
        case 1: return warning();
        case 0: return NSColor.systemBlueColor;
        default: return NSColor.labelColor;
    }
}

NSString *interestSymbol(int kind) {
    using K = adif::InterestKind;
    switch ((K)kind) {
        case K::Watched: return @"star.fill";
        case K::Duplicate: return @"exclamationmark.triangle.fill";
        case K::NewForActivation: return @"checkmark.circle.fill";
        case K::NewDxcc: return @"star.circle.fill";
        case K::NewBand: return @"plus.circle.fill";
        case K::NewMode: return @"plus.circle";
        case K::Worked: return @"checkmark.circle";
        case K::Confirmed: return @"checkmark.circle.fill";
        case K::ParkToPark: return @"leaf.fill";
        case K::NewPark: return @"leaf";
        case K::Before: return @"person.crop.circle";
        case K::FirstQso: return @"person.crop.circle.badge.plus";
    }
    return @"circle";
}

NSColor *markColour(NSString *symbol) {
    if ([symbol isEqualToString:@"star.fill"]) return NSColor.systemYellowColor;
    if ([symbol hasPrefix:@"star"]) return NSColor.systemPinkColor;
    if ([symbol hasPrefix:@"plus"]) return NSColor.systemTealColor;
    if ([symbol hasPrefix:@"leaf"] || [symbol isEqualToString:@"checkmark.circle.fill"]) return fine();  // new for an activation, confirmed
    if ([symbol hasPrefix:@"exclamationmark"]) return error();
    return faint();
}

const StatusDisplayColours *statusDisplayColours(const char *key) {
    for (const StatusDisplayColours &c : kStatusDisplayColours)
        if (key && std::strcmp(c.key, key) == 0) return &c;
    return nullptr;
}

StatusDisplayColours statusDisplayLitIn(NSColor *colour) {
    __block NSColor *dark = nil;
    [[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] performAsCurrentDrawingAppearance:^{
        dark = [colour colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    }];
    NSColor *lit = dark;
    auto scaled = [&](CGFloat by) {
        auto part = [&](CGFloat c) { return (int)std::lround(std::clamp<CGFloat>(c, 0, 1) * by * 255); };
        return lit ? part(lit.redComponent) << 16 | part(lit.greenComponent) << 8 | part(lit.blueComponent) : 0;
    };
    return {nullptr, scaled(1), scaled(0.53), scaled(0.12)};
}

NSColor *srgb(int hex, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:((hex >> 16) & 255) / 255.0 green:((hex >> 8) & 255) / 255.0 blue:(hex & 255) / 255.0 alpha:alpha];
}

void host(NSWindow *window) { ADIFNightTrack(window); }

void hostPopover(NSPopover *popover) { ADIFNightTrackPopover(popover); }

void retint(NSWindow *window) { ADIFNightRetint(window); }

}  // namespace theme
