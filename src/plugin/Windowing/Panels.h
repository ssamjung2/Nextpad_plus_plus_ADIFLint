// The panels (docs/WINDOWING_ARCHITECTURE.md): each operating panel once, by the stable id the
// layouts use (adif_layout.h), with how to open it, close it and ask whether it shows, as a
// window of its own or a frame of the Operating Console. Every control that shows or hides a
// panel goes through here, so none keeps a state of its own: the console's toolbar buttons and the
// Map's, the Panels menu (Show and Hide), and next the console's frames and layouts. Its table is the one
// list of panels: the least sizes (a frame's and its own window's), Console Layout Options' Visible Panels and Settings' section
// panels come from it.
//
// Threading: the main thread (its windows and views), asserted in a build without NDEBUG.
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

// A window that can be a frame of the Operating Console opened or closed (New QSO, the Log Table,
// Activations & Spots, the Static Map, QSO Details): ADIFPanelShownChanged posts
// ADIFPanelShownNotification, once for a run of changes, so the toolbars' panel buttons follow.
extern NSString *const ADIFPanelShownNotification;
void ADIFPanelShownChanged(void);

namespace panels {

struct Spec {
    const char *id;        // adif::layout's
    NSString *title;       // English, for T()
    NSString *symbol;      // its SF Symbol, in the menu and the toolbars
    NSString *tip;         // English, for T(): its toolbar buttons' tooltip
    int group;             // its group in Console Layout Options' Visible Panels: the groups in order, a separator between, each
                           // group's panels in the table's order
    bool toolbar;          // a button in the console's toolbar, and in the Map's (none for the Map itself)
    NSSize least;          // the least size of its frame's content in the console; longer content scrolls inside
    NSSize leastWithList;  // the Map's, while its own list shows under it in the console; zero for the others
    NSSize windowLeast;    // the least size of its own window's content, set as windowing::makeHost makes it; zero: its module sets it
                           // (the Map's follows its panes)
    bool (*shown)();       // its module's calls: whether it shows (its window, or its frame in the console),
    void (*open)();        // open it (or bring it forward when it shows)
    void (*close)();       // and close it
    NSString *section;     // the Settings section it is (Settings/SectionPanels.mm), for the two that are; nil for the others
    const char *settings;  // where Settings shows its settings (a page's key, for settingswindow::showSetting); nullptr for none
    bool ownTitle;         // its module titles its window (the Map's names its log after its name); else its panel host titles it with
                           // `title`, in the language now chosen, and again when the language changes (Windowing/PanelHost.h)
    /// Its own commands added to `menu`, each with its own target and validation: the plugin's menu's (`inFrame` false) or its
    /// frame's ⋯ menu's (true, Console.mm). nullptr for none.
    void (*commands)(NSMenu *menu, bool inFrame) = nullptr;
};
const std::vector<Spec> &all();  // in the Panels menu's order; the shell defines it (PanelTable.mm), naming each panel's module
const Spec *find(const std::string &id);
/// Settings opened at a panel's settings (its entry's `settings`), as its frame's "{Panel} Settings..." item does; false for a panel
/// with none. The shell defines it (PanelTable.mm), as Settings is above this layer.
bool showSettings(const Spec &spec);

bool shown(const std::string &id);
// Show it (opened, or brought forward when it shows) or close it.
void setShown(const std::string &id, bool on);
void toggle(const std::string &id);

// The Panels menu, for the plugin's menu: Show <Panel> or Hide <Panel>, as each is now.
NSMenuItem *menuItem();
/// A menu of those panels' Show <Panel> and Hide <Panel> items, as the Panels menu has them (titled as each is when the menu opens,
/// a choice the Panels menu's command, toggle()), each item identified by `prefix` and its panel's id.
NSMenu *menu(const std::vector<const Spec *> &which, NSString *prefix);

}  // namespace panels
