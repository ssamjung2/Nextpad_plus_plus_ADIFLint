// One look for every panel (docs/WINDOWING_ARCHITECTURE.md, "Theming"): the spacing, type and
// colour tokens panels draw with, and the appearance (the system's light or dark, Night Mode's
// red) applied by whatever hosts a panel. A panel's window (a window host, WindowHost.h) is hosted
// when it shows, with no call of its own; a panel in the Operating Console takes the console's
// look, so its content is themed once, by the console.
#pragma once

#import <Cocoa/Cocoa.h>

namespace theme {

// Spacing.
inline constexpr CGFloat kMargin = 14;  // a window's edge to its content; between groups
inline constexpr CGFloat kSpacing = 8;  // between the controls of a row
// Sizes.
inline constexpr CGFloat kHeadingTile = 36;  // a page heading's tile: its symbol in white on the accent colour (Settings' pages)

// Type: HIG's text styles (Typography, macOS's built-in styles), the system font at the size the system gives each
// (preferredFontForTextStyle:, macOS 11; macOS has no Dynamic Type, so the sizes are fixed). Each is in its style's own weight
// unless one is asked; a place that stands out asks for the style's emphasized weight, which HIG gives for each (in brackets).
// Only the size is taken from the style, so a line is as tall as the system font's at that size.
NSFont *largeTitle(NSFontWeight weight = NSFontWeightRegular);  // Large Title, 26 (bold): a figure standing alone
NSFont *title1(NSFontWeight weight = NSFontWeightRegular);      // Title 1, 22 (bold): a page's heading
NSFont *title2(NSFontWeight weight = NSFontWeightRegular);      // Title 2, 17 (bold): a sheet's title, a task window's headline
NSFont *title3(NSFontWeight weight = NSFontWeightRegular);      // Title 3, 15 (semibold): a group's heading, a chart's
NSFont *headline(NSFontWeight weight = NSFontWeightBold);       // Headline, 13 bold (heavy)
NSFont *body(NSFontWeight weight = NSFontWeightRegular);        // Body, 13 (semibold): the default
NSFont *callout(NSFontWeight weight = NSFontWeightRegular);     // Callout, 12 (semibold): a note under a row
NSFont *small(NSFontWeight weight = NSFontWeightRegular);       // Subheadline, 11 (semibold): secondary text, frame headers, status bars
NSFont *footnote(NSFontWeight weight = NSFontWeightRegular);    // Footnote, 10 (semibold): the smallest text HIG allows on macOS
NSFont *caption2(NSFontWeight weight = NSFontWeightMedium);     // Caption 2, 10 medium (semibold): a chart's values
// A text style's font in the monospaced system font, at its size and weight: call signs, keys, ADIF as written.
NSFont *monospaced(NSFont *style);
NSFont *digits(CGFloat size, NSFontWeight weight = NSFontWeightRegular);  // monospaced digits: clocks, frequencies, counts

// Semantic colours (the system's, so they follow light, dark and Increase Contrast).
NSColor *accent();  // the accent colour chosen in System Settings, as controls and sidebars show it
NSColor *styleAccent(int style);  // an operating style's own, by adif::styles order: Social purple, Chasing orange, Contest red, Portable green
NSColor *fine();                  // done: worked, confirmed, saved
NSColor *warning();
NSColor *error();
NSColor *faint();    // secondary text: hints, notes and status lines
NSColor *fainter();  // what is off or unavailable
NSColor *separator();  // a line between parts of content: a hairline, a card's edge, a chart's grid (separatorColor, macOS 10.14)
// A part set into a card (a card in a card, an inset box): a shade darker than the card it is in, its edge darker still, and the
// band of its heading lighter. Each follows the appearance it is drawn in: light, dark, and either with Increase Contrast, where
// the edge is stronger (the fill and the band stay as they are).
NSColor *insetFill();
NSColor *insetEdge();
NSColor *insetBand();
NSColor *liftShadow();  // under a card lifted off its list while it is dragged, the same in every appearance
// A small map's places (the Static Map): land, your station and the way from it, and the contact.
NSColor *mapLand();
NSColor *mapYourStation();
NSColor *mapContact();
// A status by its severity, as the tool windows and New QSO show it: 0 a note (blue), 1 a warning,
// 2 an error, 3 fine; anything else the label's colour.
NSColor *severity(int s);
// Why a contact is worth having (adif::InterestKind, by number): its mark, and every reason's
// colour by its mark, the same in the Map's selected panel, QSO Details and Chasing's
// opportunities: on the watch list yellow, a new entity pink, a new band or mode teal, a park,
// confirmed or new for an activation green, a duplicate red, the rest faint.
NSString *interestSymbol(int kind);
NSColor *markColour(NSString *symbol);

// A status display, as an operating position's (the Clocks; Operating Aids' Status Display): a dark block lit in a colour. Its
// colours: the lit text, the dim border and name, the dark block, each 0xRRGGBB in sRGB. Fixed, light or dark: a status display
// looks the same either way (Night Mode tints it red, as it does every window). The palette, each colour kept by its key (the
// Clocks' looks, Operating Aids' colour), is the one place they are set.
struct StatusDisplayColours {
    const char *key;  // nullptr: lit in another colour (statusDisplayLitIn)
    int lit, dim, back;
};
inline constexpr StatusDisplayColours kStatusDisplayColours[] = {
    {"green", 0x4BE07A, 0x2E7D46, 0x0C1D12}, {"amber", 0xFFB938, 0x8A6418, 0x221807},  {"blue", 0x5CC8F5, 0x2B6A85, 0x061820},
    {"red", 0xFF6159, 0x8C332E, 0x230B0A},   {"violet", 0xB894FF, 0x5E4B8C, 0x130D22}, {"white", 0xE4EBF0, 0x737B82, 0x121517},
};
inline constexpr int kStatusDisplayColourCount = sizeof kStatusDisplayColours / sizeof *kStatusDisplayColours;
const StatusDisplayColours *statusDisplayColours(const char *key);  // the palette's, by its key; nullptr when it has none
// A status display lit in any colour (an operating style's, the accent), as it is in Dark Mode: its dim and its block darkened
// from it as the palette's are (about half for the dim, an eighth for the block).
StatusDisplayColours statusDisplayLitIn(NSColor *colour);
NSColor *srgb(int hex, CGFloat alpha = 1);  // 0xRRGGBB, the one way a colour is made from its hex value

// Hosting: each window and popover the plugin shows, themed now and whenever Night Mode changes
// (held weakly). Hosting again does nothing more.
void host(NSWindow *window);
void hostPopover(NSPopover *popover);
// A panel's window given its content back from the console: its own look again.
void retint(NSWindow *window);

}  // namespace theme

// The margin and spacing above by their older names, so buttons and controls line up from window to window.
extern const CGFloat kADIFMargin;
extern const CGFloat kADIFSpacing;

// Severity colours: -1 plain, 0 blue (note), 1 orange (warning), 2 red (error), 3 green (done).
NSColor *ADIFSeverityColor(int severity);
