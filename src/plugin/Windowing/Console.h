// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// ADIF Lint's one window and its views (adif_layout.h): the World Map and the Logbook, which keep their panels; Operating, whose layout you
// choose and change; and Activation, whose own panels you change. A panel's content is a view controller in its panel host (PanelHost.h):
// the window adopts each panel its view holds, shows it in a frame, and gives it back to the panel's own window as it leaves.
// Hosting:       console.window, filling its screen as it opens; its frame kept under ADIFLoggingLayout (never renamed).
// Settings:      consoleLayout, consoleLayoutPreset, consoleLayouts, consoleLayoutsAdjusted; and an earlier version's, read once
//                (Console.mm, loadSettings and takeStyleLayouts) (never renamed).
// Identifiers:   console.window, console.status, console.clock; layouts.name, layouts.save, layouts.cancel (Save Layout As's sheet);
//                org.nextpad.adiflint.layouts.* (none stored).
// Notifications: ADIFViewChangedNotification. See: docs/WINDOWING_ARCHITECTURE.md, 3 "Arrangement".
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Theme.h"

#include <string>
#include <utility>
#include <vector>

@class ADIFPanelHost;
namespace adif::layout {
enum class View;
}

/// The one window went to a view, or opened in one (console::view()): its view switchers follow. No object, no user info.
extern NSString *const ADIFViewChangedNotification;

namespace console {

/// Whether the one window is open.
bool active();
/// The view it is in, or was last in while it is closed.
adif::layout::View view();
/// The window in `view` and in front, opened when it is closed: each panel of the view shown through Panels.h as the Panels menu
/// would, so each goes into its frame, from a window of its own too; the panels the view doesn't hold are put away, with what is typed
/// in them (New QSO). New QSO's place waits when the document isn't a log (it says why), as an activation's may not be made yet.
void showView(adif::layout::View view);
/// Whether the open window is in a view that keeps `panel` (the World Map, the Logbook): it can't be hidden there.
bool keeps(const char *panel);
/// The plugin's menu's commands for the views, in their order: the console ticks the one its open window is in, and gives each its key
/// (Command-1 to Command-4) while its window is in front, where the key works, unless it has a shortcut of its own. Kept.
void setViewItems(NSArray<NSMenuItem *> *items);
/// The active document is another, or has another name: the window's title names it.
void documentChanged();
/// Start Logging: the Operating view in the Map Focus layout (the Map, New QSO beside it), as showView does; false when
/// the window was closed and New QSO would not open (it says why): then neither the window nor its layout changes.
bool openLogging();
/// Start Contest: the Operating view in the Log Focus layout (the log over QSO Details, New QSO beside them), as openLogging does.
bool openContest();
/// Spots & Hunting: the Operating view in the Spots Focus layout (the Map over the spots and Operating Aids, New QSO beside them), as
/// showView does: New QSO's place waits when the document isn't a log.
void openSpots();
/// Layout Options, for the plugin's menu (the console's toolbar shows the same menu): the layouts, Save Layout As…, Delete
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
/// A panel's frame made `by` points taller (shorter when negative) in the stack of frames it is in: the others give the room (those
/// under it first) or take it, each at least its least size; kept as a dragged divider is. False when no stack holds it.
bool growFrame(const char *panel, CGFloat by);
/// Keeps where a panel's own window was left, in the layout in force: the window's keeper tells (WindowFrames.h).
void keepPanelFrame(const char *panel, NSRect frame);
/// The window's title, toolbars and frames, and Layout Options, in the language now chosen.
void retitleMenu();
/// The status bar's text (the log, what was last done); the UTC time sits beside it (not in the World Map view, whose footer the Map has).
/// Kept for a window not yet made.
void setStatus(const std::string &text);
/// A panel's section of the status bar, after its text: `brief` ("Spots: 536 of 1,165 · 02:13 UTC"), coloured by severity (Theme.h's;
/// below 0, faint), shown while the panel is in front in a frame; `full`, its tooltip and the popover a click opens. Empty `brief`:
/// none. The panel host passes its tool pane's summary here (UI/ToolPane.h).
void setSection(const std::string &panel, const std::string &brief, const std::string &full, int severity);
/// The Map's calls (the console names no panel), set by the shell (ADIFLint.mm) before the console arranges anything: its panes as
/// the arrangement has them (map::applyPanes). Called where the console needs it, and not while unset.
void setApplyPanesHandler(void (^handler)(void));
/// The Map's own list hidden while the Log Table or the spots show the same records beside it (map::setListSuppressed), set by the
/// shell as setApplyPanesHandler is.
void setListSuppressedHandler(void (^handler)(bool on));
/// What the Activation view's toolbar asks of New QSO (a panel the console doesn't name), set by the shell as setApplyPanesHandler is.
/// Each may be nil while unset; the toolbar's controls are then off.
struct ActivationCalls {
    void (^setModeGroup)(int group);       ///< New QSO's mode in this group: 0 CW, 1 phone, 2 data (adif::modeGroup's)
    bool (^canSetMode)(void);              ///< whether setModeGroup can now
    void (^spotMyself)(NSWindow *window);  ///< you, spotted at your park on New QSO's frequency and mode (a question on `window`)
    NSString *(^spotMyselfBlocked)(void);  ///< nil when spotMyself can spot now, else why not
};
void setActivationCalls(const ActivationCalls &calls);
/// Those calls, as last set.
const ActivationCalls &activationCalls();

/// A panel's host shown (PanelHost.h): the window adopts its view controller into its frame, its tab in front. True when its view
/// holds the panel's place, or the Operating view the one it was closed from; false when it isn't open, has no place for it, or the
/// panel was opened in a window of its own (openInWindow).
bool adopt(ADIFPanelHost *host);
/// A panel's host hidden: its frame closed, its place kept; a view that keeps it leaves it. True when the window holds it.
bool hide(ADIFPanelHost *host);
/// Whether the panel's frame shows in the open console (in front, or behind a tab).
bool visible(ADIFPanelHost *host);
/// Open in New Window: a panel showing in the console, in a window of its own instead. Its place in the layout stays its own: it goes
/// back there once that window has closed and it is opened again, or as a view or a layout that holds it is chosen. From the World Map view
/// the one window goes to the Operating view.
void openInWindow(const char *panel);
/// The frame showing the panel's host takes the host's title again.
void retitle(ADIFPanelHost *host);
/// Whether a panel was opened in a window of its own from the one window (Open in New Window), until that window closes or a view
/// that holds it brings it back.
bool apart(const char *panel);
/// Place ▸ for a panel (its toolbar button's menu, the Panels menu's Place): Left of, Right of, Above, Below and In a Tab with each
/// frame of the view shown, filled as it opens; a dimmed line outside the Operating and Activation views.
NSMenu *placeMenu(const char *panel);
/// `panel` beside the frame whose front panel is `beside` (layout::Side's 0 to 3) or a tab in it (4), as Place ▸ does; false when
/// panels can't be placed there.
bool place(const char *panel, const char *beside, int side);
/// A panel the Operating or Activation view shown has no place for, given a frame in it and opened there (its toolbar button, the
/// Panels menu); false when that view isn't shown, or the panel has a place there or a window of its own: it opens as it does.
bool add(const char *panel);

}  // namespace console
