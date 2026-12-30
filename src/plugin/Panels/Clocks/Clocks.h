// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Clocks panel: a clock for each time zone the user chooses (UTC, this Mac's, a city's), each drawn as an operating position's
// status display, in rows as the panel's width allows. The panel's menu (Control-click between the clocks) adds and removes clocks;
// a clock's own menu sets how it looks (LED or VFD digits, or one of three analog faces; colour, size, label size, 12- or 24-hour,
// seconds, date) and moves it, as a drag does, or Option-Left and Option-Right with the keyboard on it.
//
// Hosting:   a panel of the console (Windowing/Panels.h); its own window a normal window (HostKind::Window), kept in sight while
//            Nextpad++ is inactive.
// Settings:  clockZones, clockLooks (stored keys: never renamed).
// See:       docs/reference/panels.md, "Clocks".
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

namespace clocks {
/// Whether the panel shows, in its own window or in a console frame; false until it is first opened.
bool shown();
/// Shows the panel, made the first time (as its own window, as tall as its clocks need), and has the panels told it shows
/// (ADIFPanelShownChanged, Windowing/Panels.h).
void open();
/// Closes the panel where it shows: its own window, or its console frame.
void close();
/// The clocks' zones in their order: "UTC", "local" (this Mac's) or IANA names such as "America/Chicago"; a name this Mac doesn't
/// know and a repeat are left out. UTC and local time when none are chosen.
std::vector<std::string> zones();
}  // namespace clocks
