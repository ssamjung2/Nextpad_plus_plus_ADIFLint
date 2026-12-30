// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panels: each operating panel once, by the stable id the layouts use (adif_layout.h), with how to open it, close it and ask
// whether it shows, as a window of its own or a frame of the one window. Every control that shows or hides a panel goes
// through here, so none keeps a state of its own: the console's toolbar buttons and frames, the Map's More ▸ Panels, the Panels menu.
// Its table is the one list of panels: the least sizes (a frame's and its own window's), Layout Options' Visible Panels and
// Settings' section panels come from it.
//
// Identifiers:   the Panels menu org.nextpad.adiflint.menu.panels, its items org.nextpad.adiflint.panels.<panel id> (none stored).
// Notifications: ADIFPanelShownNotification.
// Threading:     the main thread (its windows and views), asserted in a build without NDEBUG.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 10.6 "Adding a surface".
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

/// A panel shown or hidden, in its own window or in the console: posted by ADIFPanelShownChanged, so the console's toolbar buttons
/// and whatever else shows the panels' state follow. No object, no user info.
extern NSString *const ADIFPanelShownNotification;
/// Posts ADIFPanelShownNotification on the main queue once for a run of changes, after the window's own change has taken. Main
/// thread only.
void ADIFPanelShownChanged(void);

namespace panels {

/// A panel's entry in the panel table.
struct Spec {
    const char *id;        ///< its id, adif::layout's (stored in the layouts: never renamed)
    NSString *title;       ///< English, for T()
    NSString *symbol;      ///< its SF Symbol, in the menus and the console's toolbar
    NSString *tip;         ///< English, for T(): its toolbar button's tooltip; nil for a panel with no button
    /// Its group in Layout Options' Visible Panels: the groups in order, a separator between, each group's panels in the
    /// table's order.
    int group;
    /// A button in the console's toolbar (ConsoleToolbar.mm), and its Show and Hide item under More ▸ Panels in the Map's own window
    /// (Panels/Map/MapToolbar.mm); false for the Map itself, Sync Activity and Settings' section panels.
    bool toolbar;
    NSSize least;          ///< the least size of its frame's content in the console; longer content scrolls inside
    NSSize leastWithList;  ///< the Map's, while its own list shows under it in the console; zero for the others
    /// The least size of its own window's content, set as windowing::makeHost makes it; zero: its module sets it (the Map's follows
    /// its panes).
    NSSize windowLeast;
    bool (*shown)();       ///< its module's call: whether it shows (its window, or its frame in the console)
    void (*open)();        ///< its module's call: open it, or bring it forward when it shows
    void (*close)();       ///< its module's call: close it
    NSString *section;     ///< the Settings section it is (Settings/SectionPanels.mm), for the two that are; nil for the others
    const char *settings;  ///< where Settings shows its settings (a page's key, for settingswindow::showSetting); nullptr for none
    /// Its module titles its window (the Map's names its log after its name); else its panel host titles it with `title`, in the
    /// language now chosen, and again when the language changes (Windowing/PanelHost.h).
    bool ownTitle;
    /// Its own commands added to `menu`, each with its own target and validation: the plugin's menu's (`inFrame` false) or its
    /// frame's ⋯ menu's (true, Console.mm). nullptr for none.
    void (*commands)(NSMenu *menu, bool inFrame) = nullptr;
};
/// The panel table, in the Panels menu's order; the shell defines it (PanelTable.mm), naming each panel's module.
const std::vector<Spec> &all();
/// A panel's entry by its id; nullptr for an id the table lacks.
const Spec *find(const std::string &id);
/// Settings opened at a panel's settings (its entry's `settings`), as its frame's "{panel} Settings…" item does; false for a panel
/// with none. The shell defines it (PanelTable.mm), as Settings is above this layer.
bool showSettings(const Spec &spec);

/// Whether a panel shows (its window, or its frame in the console); false for an id the table lacks.
bool shown(const std::string &id);
/// Shows a panel (opened, or brought forward when it shows) or closes it; then ADIFPanelShownChanged.
void setShown(const std::string &id, bool on);
/// Closes a panel that shows, else shows it: the Panels menu's command and the panel buttons'.
void toggle(const std::string &id);
/// The same from the Operating or Activation view's toolbar: one the view has no place for gets a frame there (console::add), not a
/// window of its own.
void toggleInView(const std::string &id);

/// The Panels menu, for the plugin's menu: Show <Panel> or Hide <Panel> for each panel of the table, as each is when the menu opens.
/// Made once.
NSMenuItem *menuItem();
/// A menu of those panels' Show <Panel> and Hide <Panel> items, as the Panels menu has them (titled as each is when the menu opens,
/// a choice the Panels menu's command, toggle()), each item identified by `prefix` and its panel's id.
NSMenu *menu(const std::vector<const Spec *> &which, NSString *prefix);

}  // namespace panels
