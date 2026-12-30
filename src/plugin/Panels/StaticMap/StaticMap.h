// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map panel: the contact in New QSO and your station on a small map (StaticMapView.h). Its window is made when it
// first opens.
//
// Hosting:   a panel of the console (Windowing/Panels.h): its own window (HostKind::Panel) or a console frame, through its host.
// See:       docs/reference/panels.md, "The Static Map".
#pragma once

#import <Cocoa/Cocoa.h>

namespace staticmap {

/// Opens the panel, making its window the first time: in its own window or its console frame, wherever its host has it.
void open();
/// Whether the Static Map shows, in its own window or a console frame (false until it is first made).
bool shown();
/// Opens the panel, or closes it when it shows. Its one caller is the panel table's close (PanelTable.mm), only while it shows.
void toggle();
/// Its content made `by` points taller (shorter when negative): its frame's divider, or its own window's height (Size).
void growContent(CGFloat by);
/// Its menu's items, in its frame's ⋯ menu (`inFrame`): the panel table's commands (Windowing/Panels.h).
void addCommands(NSMenu *menu, bool inFrame);

}  // namespace staticmap
