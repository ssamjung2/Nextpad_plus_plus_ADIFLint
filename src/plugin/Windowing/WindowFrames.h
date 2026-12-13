// SPDX-License-Identifier: GPL-3.0-or-later
// Where the plugin's windows were left: each one's place and size kept, and put back as it next opens, fitted to the screens there
// are then. One way for all of them, so no maker centres a window of its own.
//
// Kept in:   a panel's own window in the layout in force (adif_layout.h, Arrangement::frames; the console keeps it), so choosing a
//            layout moves it; a tool's window and Settings' once for every layout (the windowFrames setting), by its identifier, so a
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
/// A tool's window opened from another of its family, which it takes the place of: its top left corner at that one's, unless it was
/// left somewhere itself. No move of the user's, so not kept.
void takePlace(NSWindow *window, NSWindow *other);

// A window host's own (WindowHost.mm), round its orderWindow:relativeTo:.
bool frameWillShow(NSWindow *window);  // true when it opens now (it was neither on screen nor in the Dock): then frameDidShow after
void frameDidShow(NSWindow *window);
void frameWillHide(NSWindow *window);

// The console's (Console.mm), as another layout comes into force.
/// The moves still settling, kept now: in the layout they were made in.
void settleFrames();
/// The panels' own windows where the layout now in force has them, shown or not; one it has nowhere stays as it is.
void placePanelWindows();
/// Its Restore Default Layout, once the layout in force is as it comes: a panel's window it has nowhere is as if never left anywhere,
/// centred at its first size (now, or as it next opens).
void resetPanelWindows();
/// Its Reset Tool Windows: every tool's window and Settings' the same, and their frames forgotten, whatever the layout; and whether
/// there is one to forget.
void resetToolWindows();
bool toolWindowsKept();

/// The frames of the windows on screen, as Nextpad++ quits (the shell's): it closes no window first.
void keepShownFrames();

}  // namespace windowing
