// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Night Mode: the Map in its Night (red) palette and every window of the application red on black, to keep night vision: ADIF
// Lint's windows and popovers, and Nextpad++'s own editor windows and panels (a plugin runs in Nextpad++'s process), each one
// opened while it is on too. Each window's content, and its title bar and toolbar (AppKit's views beside the content in the
// window's frame view), is drawn dark and through a red colour matrix (NSView's contentFilters, Core Image's CIColorMatrix); its
// own appearance is put back when Night Mode goes off. The menu bar is drawn by macOS, outside any app's windows: macOS's Color
// Filters (Color Tint, red) cover the whole screen.
//
// Hosting:  reached through Theme.h's host, hostPopover and retint, which the window hosts, popovers and sheets call.
// Settings: nightMode (stored key: never renamed), on Settings' General page.
#pragma once

#import <Cocoa/Cocoa.h>

/// Whether Night Mode is on.
BOOL ADIFNightMode(void);
/// Turns Night Mode on or off: saved, every tracked window and popover tinted or not, and the sweep for the application's other
/// windows started or stopped; then the change posts ADIFSettingChangedNotification (nightMode), once every window is tinted.
void ADIFSetNightMode(BOOL on);

/// Tracks an ADIF Lint window: red now if Night Mode is on, and whenever it changes. Held weakly; a window that goes away is
/// forgotten. Called through theme::host; a panel in the Operating Console takes the console's tint (one filter for all its
/// frames), not one of its own: its window then has no content.
void ADIFNightTrack(NSWindow *window);
/// Tracks an ADIF Lint popover as ADIFNightTrack tracks a window (through theme::hostPopover); one tracked already is tinted
/// again, as its view may be new.
void ADIFNightTrackPopover(NSPopover *popover);
/// A tracked window tinted again as Night Mode is: its content just given back from the console (theme::retint).
void ADIFNightRetint(NSWindow *window);
/// At NPPN_READY: when Night Mode was left on, every window red from the start.
void ADIFNightStart(void);
