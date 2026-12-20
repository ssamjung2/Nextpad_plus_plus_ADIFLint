// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's colours as sRGB values (0xRRGGBB), here rather than in the AppKit code so the tests can check them: band colours
// (PSKReporter's, or a colour-blind safe set), the five palettes, and the colour science the colour-blind check uses
// (CIEDE2000, and simulated colour-vision deficiency).
#pragma once

#include <cstddef>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace adif {

/// The colour of a band PSKReporter gives none, and of the bands the colour-blind safe set has no colour left for:
/// PSKReporter's "unknown" grey.
constexpr unsigned kUnknownBandColour = 0x808080;

/// A band's place in frequency order (ADIF's band names, 2190m first), either case; -1 when not a band.
int bandOrder(std::string_view band);
/// The colour PSKReporter's map gives a band; kUnknownBandColour when it has none.
unsigned pskReporterBandColour(std::string_view band);

/// One of the Map's palettes: the map's own colours, the QSOs', the spots' and the ramps'.
struct MapPalette {
    const char *name;                                   ///< Its English name: "Standard", "Night (red)"...
    unsigned background, ocean, land, river, border;    ///< The map.
    bool dark;  ///< Light ink (labels, grid lines) on a dark map.
    unsigned confirmed, worked, dxccConfirmed, dxccWorked, park, me;  ///< QSOs and areas by status; parks; your station.
    std::vector<unsigned> qualitative;  ///< Modes, then other programs.
    double rampFrom;                    ///< Where counts and years start along viridis.
    bool safeBands;                     ///< Bands from colourBlindBandSet() instead of PSKReporter's.
    bool night = false;  ///< Shown red on black, to keep night vision: each colour as a red of its brightness.
    unsigned needDxcc = 0xFF375F, needBand = 0x64D2FF;   ///< Spots by what they mean for the log: a new DXCC entity; a band new for it.
    unsigned potaNew = 0x7FB2FF, potaHunted = 0x34C759;  ///< A POTA activator's spot: a park you haven't hunted; one you have.
};
/// How many palettes there are.
size_t mapPaletteCount();
/// A palette by index, clamped: 0 standard, 1 colour-blind safe, 2 high contrast, 3 light, 4 night (red).
const MapPalette &mapPalette(int i);

/// Viridis (matplotlib's perceptually uniform map) at t in 0..1 (clamped), for counts and years.
unsigned viridisColour(double t);

/// The colour-blind safe palette's band colours, in the order they are given out.
const std::vector<unsigned> &colourBlindBandSet();
/// The colour-blind safe palette's modes and programs: colourBlindBandSet(), then more, all different.
const std::vector<unsigned> &colourBlindQualitative();
/// Band colours on the colour-blind safe palette: the set given to the log's most used bands (as many as it has colours), in
/// frequency order so the legend reads in order; any other band is kUnknownBandColour. Counted over the whole log, so filters
/// don't shuffle colours.
std::map<std::string, unsigned> colourBlindBandColours(const std::map<std::string, size_t> &qsosPerBand);

/// CIEDE2000 colour difference between two sRGB colours (D65, CIELAB).
double deltaE2000(unsigned a, unsigned b);
/// CIEDE2000 colour difference between two CIELAB colours, for testing against published data.
double deltaE2000Lab(double L1, double a1, double b1, double L2, double a2, double b2);
/// A colour-vision deficiency, for simulateVision.
enum class Vision { Normal, Protan, Deutan, Tritan };
/// How an sRGB colour looks with a colour-vision deficiency (full strength).
unsigned simulateVision(unsigned rgb, Vision v);

}  // namespace adif
