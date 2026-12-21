// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Console: the operating panels as frames of one window, in the layout in force (built in, or yours). Each panel's
// content is a view controller in its panel host (PanelHost.h); while the console is open it adopts the content of each panel its
// layout holds, shows its view in a frame, and gives it back to the panel's own window as it leaves.
//
// Hosting:     its own window (console.window), filling its screen as it opens; its frame kept under ADIFLoggingLayout (never renamed).
// Settings:    consoleLayout, consoleLayoutPreset, consoleLayouts, consoleLayoutsAdjusted; an earlier version's read once: layoutPreset,
//              layoutItemsV3, mapSidebar, mapList, mapSelected, consoleStyleLayout<Style> (consoleStyleLayoutsMoved) (never renamed).
// Identifiers: console.window, console.status, console.clock; Save Layout As's layouts.name, layouts.save and layouts.cancel;
//              Console Layout Options' items org.nextpad.adiflint.layouts.* (none stored).
// See:         docs/WINDOWING_ARCHITECTURE.md, 3 "Arrangement" and 5 "Operating styles as profiles".
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Theme.h"

#include <string>
#include <utility>
#include <vector>

@class ADIFPanelHost;

namespace console {

/// Whether the console's window is open.
bool active();
/// Start Activation: the console in the POTA Activation layout (New QSO, QSO Details, the Static Map, the log and the spots), each
/// panel it holds shown through Panels.h as the Panels menu would, so each goes into its frame. False when New QSO would not open
/// (it says why); then neither the console nor its layout changes. New QSO's place may wait for an activation's log.
bool openActivation();
/// Start Logging: the console in the Logging layout (the Map over the log, New QSO beside them), as openActivation does; false when
/// New QSO would not open.
bool openLogging();
/// Start Contest: the console in the Contest layout (New QSO over the log, the Map beside them), as openActivation does; false when
/// New QSO would not open.
bool openContest();
/// Console Layout Options, for the plugin's menu (the console's toolbar shows the same menu): the layouts, Save Layout As…, Delete
/// Saved Layout…, Visible Panels, and the Resets. Made once.
NSMenuItem *optionsMenuItem();
/// Whether a panel's pane (the Map's "sidebar", "list", "selected") shows, as the console's arrangement keeps it, saved with your
/// layouts: shown unless hidden.
bool paneShown(const char *panel, const char *pane);
/// A panel's pane shown or hidden in the arrangement, and saved; the console is rebuilt when the Map's list changes, its least size
/// following.
void setPane(const char *panel, const char *pane, bool shown);
/// Where a panel's own window was left, in the layout in force (adif_layout.h, frameOf; all 0: nowhere), kept with it as its panes
/// are: the window's keeper asks (WindowFrames.h).
NSRect panelFrame(const char *panel);
/// Keeps where a panel's own window was left, in the layout in force: the window's keeper tells (WindowFrames.h).
void keepPanelFrame(const char *panel, NSRect frame);
/// The console's window, toolbar, frames and Console Layout Options in the language now chosen.
void retitleMenu();
/// The status bar's text (the log, what was last done); the UTC time sits beside it. Kept for a console not yet made.
void setStatus(const std::string &text);
/// The Map's calls (the console names no panel), set by the shell (ADIFLint.mm) before the console arranges anything: its panes as
/// the arrangement has them (map::applyPanes). Called where the console needs it, and not while unset.
void setApplyPanesHandler(void (^handler)(void));
/// The Map's own list hidden while the Log Table or the spots show the same records beside it (map::setListSuppressed), set by the
/// shell as setApplyPanesHandler is.
void setListSuppressedHandler(void (^handler)(bool on));

/// A panel's host shown (PanelHost.h): the console adopts its view controller into its frame, its tab in front. True when the
/// console holds its place, or the one it was closed from; false when it isn't open, has no place for it, or the panel was opened in
/// a window of its own (openInWindow).
bool adopt(ADIFPanelHost *host);
/// A panel's host hidden: its frame closed, its place kept. True when the console holds it.
bool hide(ADIFPanelHost *host);
/// Whether the panel's frame shows in the open console (in front, or behind a tab).
bool visible(ADIFPanelHost *host);
/// Open in New Window: a panel showing in the console, in a window of its own instead. Its place in the layout stays its own: it goes
/// back there once that window has closed and it is opened again, or as a layout that holds it is chosen or the console opens.
void openInWindow(const char *panel);
/// The frame showing the panel's host takes the host's title again.
void retitle(ADIFPanelHost *host);

}  // namespace console
