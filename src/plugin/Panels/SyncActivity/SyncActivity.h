// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Sync Activity panel: the QSOs Capture hears from the programs on this Mac (Services/Capture.h), the log they go into and
// where each went, and what Sync's online logbooks are doing (Services/Sync.h), with Send Now. Its window made when it first opens.
//
// Hosting:   a panel of the console (Windowing/Panels.h); its own window a normal window (HostKind::Window).
// Settings:  monitorTarget, monitorAutoStart (stored keys: never renamed), Settings → Sync's switch too; activityButtonsHidden.
// Tests:     ADIFLINT_TEST_TARGET names the log Choose… picks, in place of the open panel.
// See:       docs/USER_GUIDE.md, "Sync Activity: QSOs from WSJT-X and other programs".
#pragma once

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif

namespace syncactivity {

/// Shows the panel, made the first time, filled from what Capture and Sync hold: the Sync Activity command, and the panel table's
/// open.
void cmdSyncActivity();
/// Whether the panel shows, in its own window or in a console frame; false until it is first opened.
bool shown();
/// Closes the panel where it shows: its own window, or its console frame.
void closePanel();
#ifdef __OBJC__
/// Its own commands for its frame's ⋯ menu (`inFrame`; the panel table's, Windowing/Panels.h): Show or Hide Buttons.
void addCommands(NSMenu *menu, bool inFrame);
#endif

}  // namespace syncactivity
