// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table panel: the active log's records as a table, edited as a spreadsheet (cells typed, copied, pasted and filled down;
// rows added and deleted; fields added and removed), each change one undo step; its window made when it first opens.
//
// Hosting:   a panel of the console (Windowing/Panels.h); its own window a normal window (HostKind::Window): its cells are typed in.
// Settings:  tableHidden, tableLotw, tableSort, tableButtonsHidden, tableRecent (stored keys: never renamed).
// Toolbars:  the Logbook view's and its own window's (LogbookToolbar.mm): the Log pop-up, Import, Export, Log Tools.
// See:       docs/USER_GUIDE.md, "Log Table, Summary and Worked Before".
#pragma once

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif

#include <cstddef>
#include <vector>

namespace logtable {

/// Shows the panel with the active log's records, made the first time, and has the panels told it shows (ADIFPanelShownChanged).
void open();
/// Whether the panel shows, in its own window or in a console frame.
bool shown();
/// Opens the panel, or closes it when it shows. The panel table's close calls it, only when the panel shows (PanelTable.mm).
void toggle();
#ifdef __OBJC__
/// The panel's own window; nil before the panel first opens.
NSWindow *window();
#endif
/// Chooses the record starting at `start` in the table, when the table shows (the shell calls it after New QSO logs a QSO, while
/// the console is open).
void showRecord(size_t start);
/// The active document changed: the table follows while it shows (the shell calls it with the log tools, a quarter of a second
/// after the last change).
void documentChanged();
/// Adds to `groups` the groups (DocModel indices) of the rows selected in the table, for Bulk Edit's records selected in the Log
/// Table (through the shell): each found in the log as it is now (the table follows it a moment late), -1 for one that went or
/// can't be told from another. False when the table doesn't show, shows another log, or has no row selected.
bool selection(std::vector<int> *groups);
#ifdef __OBJC__
/// Its own commands for its frame's ⋯ menu (`inFrame`; the panel table's, Windowing/Panels.h): its toolbar's menus (Log, Import,
/// Export, Log Tools), then Show or Hide Buttons.
void addCommands(NSMenu *menu, bool inFrame);
/// The menu bar's Chosen QSOs submenu (ADIF Lint ▸ Chosen QSOs, org.nextpad.adiflint.menu.logbook): the rows' menu's items for
/// managing QSOs, for the rows chosen in the Log Table, each off while it doesn't fit them; made again each time it opens.
NSMenuItem *chosenQsosMenuItem();
#endif

}  // namespace logtable
