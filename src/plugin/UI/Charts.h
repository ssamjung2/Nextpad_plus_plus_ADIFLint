// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Log Summary's charts (ADIFChartsView): QSOs by band, by mode and by continent (bars), over time (a line), by UTC hour and weekday
// (a heat grid), and the DXCC entities, US states and grid squares reached (three small lines, each on its own scale).
//
// After the data-visualization guidance this project follows: every chart is one series, so one hue (blue, its light and dark steps
// checked against this window's own background in each mode) and no legend, its title saying what it shows; bars at most 24 points
// thick with 4-point rounded ends, square at the baseline; 2-point lines; hairline grid lines in the separator colour; values in the
// text colours, never the series colour; each mark's value in its tooltip; the Text view is the table behind them. AppKit only.
//
// Hosting: Log Summary's task window, its Charts view (Tools/Summary.mm). The Logbook's Summary shares its colours (charts::).
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_stats.h"

namespace charts {

/// Whether a view is drawn dark.
bool isDark(NSView *view);
/// The one series' blue: its light step on a light background, its dark step on a dark one.
NSColor *series(bool dark);
/// The blue ramp for a heat grid, `t` in (0, 1]: more is darker on light, lighter on dark.
NSColor *ramp(double t, bool dark);

}  // namespace charts

/// The charts of a log's summary, one under another, as tall as they need at the view's width (it sets its own height).
@interface ADIFChartsView : NSView <NSViewToolTipOwner>
/// Charts `stats`, laid out again at once for the view's width, with their tooltips and what VoiceOver says.
- (void)setStats:(const adif::SummaryStats &)stats;
/// The charts as they are drawn, as PNG data, for Copy and Export PNG.
- (NSData *)pngData;
@end
