// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The theme: one look for every panel. The spacing, type and colour tokens panels draw with, and the appearance (the system's
// light or dark, Night Mode's red, UI/Night.h) applied by whatever hosts a panel. A panel's window (a window host,
// Windowing/WindowHost.h) is hosted when it shows, with no call of its own; a panel in the one window takes the console's
// look, so its content is themed once, by the console.
//
// See: docs/design/WINDOWING_ARCHITECTURE.md, section 6 "Theming".
#pragma once

#import <Cocoa/Cocoa.h>

namespace theme {

/// A window's edge to its content, and the space between groups, in points.
inline constexpr CGFloat kMargin = 14;
/// The space between the controls of a row, in points.
inline constexpr CGFloat kSpacing = 8;
/// A page heading's tile, in points: its symbol in white on the accent colour (Settings' pages).
inline constexpr CGFloat kHeadingTile = 36;

// Type: HIG's text styles (Typography, macOS's built-in styles), the system font at the size the system gives each
// (preferredFontForTextStyle:, macOS 11; macOS has no Dynamic Type, so the sizes are fixed). Each is in its style's own weight
// unless one is asked; a place that stands out asks for the style's emphasized weight, which HIG gives for each (named below).
// Only the size is taken from the style, so a line is as tall as the system font's at that size.
/// Large Title, 26 points (emphasized: bold): a figure standing alone.
NSFont *largeTitle(NSFontWeight weight = NSFontWeightRegular);
/// Title 1, 22 points (emphasized: bold): a page's heading.
NSFont *title1(NSFontWeight weight = NSFontWeightRegular);
/// Title 2, 17 points (emphasized: bold): a sheet's title, a task window's headline.
NSFont *title2(NSFontWeight weight = NSFontWeightRegular);
/// Title 3, 15 points (emphasized: semibold): a group's heading, a chart's.
NSFont *title3(NSFontWeight weight = NSFontWeightRegular);
/// Headline, 13 points, bold (emphasized: heavy).
NSFont *headline(NSFontWeight weight = NSFontWeightBold);
/// Body, 13 points (emphasized: semibold): the default.
NSFont *body(NSFontWeight weight = NSFontWeightRegular);
/// Callout, 12 points (emphasized: semibold): a note under a row.
NSFont *callout(NSFontWeight weight = NSFontWeightRegular);
/// Subheadline, 11 points (emphasized: semibold): secondary text, frame headers, status bars.
NSFont *small(NSFontWeight weight = NSFontWeightRegular);
/// Footnote, 10 points (emphasized: semibold): the smallest text HIG allows on macOS.
NSFont *footnote(NSFontWeight weight = NSFontWeightRegular);
/// Caption 2, 10 points, medium (emphasized: semibold): a chart's values.
NSFont *caption2(NSFontWeight weight = NSFontWeightMedium);
/// A text style's font in the monospaced system font, at its size and weight: call signs, keys, ADIF as written.
NSFont *monospaced(NSFont *style);
/// The system font with monospaced digits, `size` points: clocks, frequencies, counts.
NSFont *digits(CGFloat size, NSFontWeight weight = NSFontWeightRegular);

// Semantic colours: the system's, so they follow light, dark and Increase Contrast.
/// The accent colour chosen in System Settings, as controls and sidebars show it.
NSColor *accent();
/// An activity's own colour, by adif::aids::Activity's order: Everyday purple, Hunting orange, Activating green, Satellite teal.
NSColor *activityAccent(int activity);
/// Done: worked, confirmed, saved (green).
NSColor *fine();
/// A warning (orange).
NSColor *warning();
/// An error (red).
NSColor *error();
/// Secondary text: hints, notes and status lines.
NSColor *faint();
/// What is off or unavailable.
NSColor *fainter();
/// A line between parts of content: a hairline, a card's edge, a chart's grid (separatorColor, macOS 10.14).
NSColor *separator();
// A part set into a card (a card in a card, an inset box): a shade darker than the card it is in, its edge darker still, and the
// band of its heading lighter. Each follows the appearance it is drawn in: light, dark, and either with Increase Contrast, where
// the edge is stronger (the fill and the band stay as they are).
/// An inset part's fill: a shade darker than the card it is in.
NSColor *insetFill();
/// An inset part's edge: darker than its fill; with Increase Contrast about 3:1 against what is round it.
NSColor *insetEdge();
/// The band of an inset part's heading: lighter than its fill.
NSColor *insetBand();
/// The shadow under a card lifted off its list while it is dragged, the same in every appearance.
NSColor *liftShadow();
/// A small map's land (the Static Map).
NSColor *mapLand();
/// A small map's mark for your station, and the way from it (the Static Map).
NSColor *mapYourStation();
/// A small map's mark for the contact (the Static Map).
NSColor *mapContact();
/// A status by its severity, as the task windows and New QSO show it: 0 a note (blue), 1 a warning, 2 an error, 3 fine; anything
/// else the label's colour.
NSColor *severity(int s);
/// The SF Symbol that marks why a contact is worth having (adif::InterestKind, by number); "circle" for a kind it doesn't know.
NSString *interestSymbol(int kind);
/// A reason's colour by its mark (interestSymbol's), the same in the Map's selected panel, QSO Details and Hunting's
/// opportunities: on the watch list yellow, a new entity pink, a new band or mode teal, a park, confirmed or new for an
/// activation green, a duplicate red, the rest faint.
NSColor *markColour(NSString *symbol);

/// A status display's colours, as an operating position's (the Clocks; Operating Aids' Status Display): a dark block lit in a
/// colour. Fixed, light or dark: a status display looks the same either way (Night Mode tints it red, as it does every window).
struct StatusDisplayColours {
    const char *key;     ///< the palette's key, kept by the Clocks' looks and Operating Aids' colour; nullptr: lit in another colour
    int lit, dim, back;  ///< the lit text, the dim border and name, the dark block: each 0xRRGGBB in sRGB
};
/// The palette, each colour by its key: the one place a status display's colours are set.
inline constexpr StatusDisplayColours kStatusDisplayColours[] = {
    {"green", 0x4BE07A, 0x2E7D46, 0x0C1D12}, {"amber", 0xFFB938, 0x8A6418, 0x221807},  {"blue", 0x5CC8F5, 0x2B6A85, 0x061820},
    {"red", 0xFF6159, 0x8C332E, 0x230B0A},   {"violet", 0xB894FF, 0x5E4B8C, 0x130D22}, {"white", 0xE4EBF0, 0x737B82, 0x121517},
};
/// The number of colours in the palette.
inline constexpr int kStatusDisplayColourCount = sizeof kStatusDisplayColours / sizeof *kStatusDisplayColours;
/// The palette's colours by their key; nullptr when it has none (or `key` is nullptr).
const StatusDisplayColours *statusDisplayColours(const char *key);
/// A status display lit in any colour (an activity's, the accent), as it is in Dark Mode: its dim and its block darkened
/// from it as the palette's are (about half for the dim, an eighth for the block). Its key is nullptr.
StatusDisplayColours statusDisplayLitIn(NSColor *colour);
/// A colour from its 0xRRGGBB value in sRGB: the one way a colour is made from its hex value.
NSColor *srgb(int hex, CGFloat alpha = 1);

/// Hosts a window the plugin shows: themed now and whenever Night Mode changes (held weakly). Hosting it again does nothing more.
void host(NSWindow *window);
/// Hosts a popover the plugin shows, as host does a window; hosting it again tints it again, as its view may be new.
void hostPopover(NSPopover *popover);
/// A panel's window given its content back from the console: its own look again.
void retint(NSWindow *window);

}  // namespace theme
