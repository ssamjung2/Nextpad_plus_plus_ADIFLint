// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Keyboard shortcuts for ADIF Lint's commands (Settings → General → Keyboard Shortcuts). A shortcut is its menu item's key
// equivalent: whatever is in force is read from the menu item, so one set in Nextpad++'s Shortcut Mapper shows too. One set
// here is kept, and put on its menu item again when the plugin starts and when Nextpad++'s language changes, unless another
// menu item has that shortcut by then. A shortcut another menu item already uses is refused, naming that item. AppKit only.
//
// Settings:      shortcut.<command> (the command's English name): the modifier flags and the key, "1310720:n"; "-" removed.
// Notifications: ADIFShortcutsRestoredNotification.
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

/// Posted when the kept shortcuts were put on the menus again (restore(): at start, and when Nextpad++'s language changes). A
/// shortcut assigned or removed is a setting's change instead: ADIFSettingChangedNotification (shortcut.<command>), once its
/// menu item has it.
extern NSString *const ADIFShortcutsRestoredNotification;

namespace shortcuts {

/// One of ADIF Lint's commands, as its menu has it.
struct Command {
    std::string id;     ///< the command's English name, kept in the settings ("New QSO...")
    NSMenuItem *item;   ///< its menu item (titled in the user's language)
};
/// Sets ADIF Lint's commands once its menu is built, in menu order, then calls restore().
void setCommands(std::vector<Command> commands);
/// Puts each command's kept shortcut (shortcut.<command>) on its menu item: when the plugin starts, and when Nextpad++'s
/// language changes (its menus may be rebuilt). One kept replaces the command's own; "-" leaves it none; one that another menu
/// item has meanwhile is left off. Posts ADIFShortcutsRestoredNotification.
void restore();
/// The commands, in menu order, as setCommands gave them.
const std::vector<Command> &commands();
/// The command with that id (its English name); nullptr when there is none.
const Command *find(const std::string &id);

/// "⌃⌥N" for a key and its modifiers (the arrows, Return, Tab, Space, Delete and the function keys by symbol or name); "" for
/// no key.
std::string describe(NSString *key, NSEventModifierFlags modifiers);
/// The command's shortcut as its menu item has it now, described; "" when it has none.
std::string shortcutOf(const Command &c);

/// The key and modifiers of a key-down event, as a menu item takes them: false for a key alone (a shortcut needs Command,
/// Control or Option, except the function keys), for Escape, or for one macOS keeps (Command-Q, -W, -H and -M).
bool fromEvent(NSEvent *event, NSString **key, NSEventModifierFlags *modifiers);
/// Sets the shortcut on the command's menu item and keeps it (a setting's change). False, with *conflict naming the menu item
/// that has it already ("File > Save"), or for a command not known or no key.
bool assign(const std::string &id, NSString *key, NSEventModifierFlags modifiers, std::string *conflict);
/// Takes the command's shortcut off its menu item and keeps "-", so the command's own isn't put back (a setting's change).
void remove(const std::string &id);

}  // namespace shortcuts
