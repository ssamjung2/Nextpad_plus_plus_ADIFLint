// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Where the plugin's windows were left: each one's place and size kept, and put back as it next opens, fitted to the screens there
// are then. One way for all of them, so no maker centres a window of its own.
//
// Kept in:   a panel's own window in the layout in force (adif_layout.h, Arrangement::frames; the console keeps it), so choosing a
//            layout moves it; a task window's and Settings' once for every layout (the windowFrames setting), by its identifier, so a
//            layout leaves them where they are. Sheets and the console's own window (its autosave name) aren't kept here.
// When:      a move or a resize ends, the window closes, or Nextpad++ quits. In full screen it is the frame from before it.
// First:     a window never left anywhere opens centred, at the size its maker gave it.
// Threading: the main thread, as every window.
#pragma once

#import <Cocoa/Cocoa.h>

namespace windowing {

/// Keeps `window`'s frame from now on: a panel's by its panel's id, another's by its identifier (one it keeps, never a translated
/// title). makeHost calls it for each window it makes; Settings' window, which is no host, its maker does. With neither, it only opens
/// centred.
void keepFrame(NSWindow *window, const char *panelId);
/// The window where it was left, or centred: done as a window host first shows, so only a maker that needs the frame sooner calls it
/// (New QSO, whose rows then fit its height; Settings, which is no host). Again, or as it shows again, only fitted to the screens.
void restoreFrame(NSWindow *window);
/// A task window opened from another of its family, which it takes the place of: its top left corner at that one's, unless it was
/// left somewhere itself. No move of the user's, so not kept.
void takePlace(NSWindow *window, NSWindow *other);

/// A window host's own (WindowHost.mm), before its orderWindow:relativeTo: shows it: true when it opens now (it was neither on screen
/// nor in the Dock), put where it was left; then frameDidShow after.
bool frameWillShow(NSWindow *window);
/// A window host's own, after it opened: the frame AppKit gave it as it showed is taken as the keeper's, not as a move of the user's.
void frameDidShow(NSWindow *window);
/// A window host's own, before it is ordered out: a move still settling is kept now (it may be going into the console).
void frameWillHide(NSWindow *window);

/// The console's (Console.mm), before another layout comes into force: the moves still settling, kept now in the layout they were
/// made in.
void settleFrames();
/// The console's: the panels' own windows where the layout in force has them, shown or not; one it has nowhere stays as it is.
void placePanelWindows();
/// The console's Restore Default Layout, once the layout in force is as it comes: a panel's window it has nowhere is as if never left
/// anywhere, centred at its first size (now, or as it next opens).
void resetPanelWindows();
/// The console's Reset Tool Windows: every task window and Settings centred at its first size, and their frames forgotten, whatever
/// the layout.
void resetToolWindows();
/// Whether a task window's or Settings' frame is kept, for Reset Tool Windows to forget.
bool toolWindowsKept();

/// The frames of the windows on screen, as Nextpad++ quits (the shell's, at NPPN_SHUTDOWN): it closes no window first.
void keepShownFrames();

}  // namespace windowing
