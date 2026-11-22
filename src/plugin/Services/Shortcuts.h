// Keyboard shortcuts for ADIF Lint's commands (Settings → Preferences → Keyboard Shortcuts). A shortcut is its menu
// item's key equivalent: whatever is in force is read from the menu item, so one set in Nextpad++'s Shortcut Mapper shows
// too. One set here is kept in ADIFLint.ini ("shortcut.<command>": the modifier flags and the key; "-" removed) and put
// on its menu item again when Nextpad++ starts, unless the item has one of its own by then. A shortcut another menu item
// already uses is refused, naming that item. AppKit only.
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

// The kept shortcuts were put on the menus again (restore: at start, and when Nextpad++'s language remade the menus). A shortcut
// assigned or removed is a setting's change: ADIFSettingChangedNotification (shortcut.<command>), once its menu item has it.
extern NSString *const ADIFShortcutsRestoredNotification;

namespace shortcuts {

struct Command {
    std::string id;     // the command's English name, kept in the settings ("New QSO...")
    NSMenuItem *item;   // its menu item (titled in the user's language)
};
// ADIF Lint's menu, once built: its commands in menu order; the shortcuts kept here go on those without one.
void setCommands(std::vector<Command> commands);  // then restore()
// Each command's shortcut as kept in ADIFLint.ini (shortcut.<command>): when the plugin starts, and when Nextpad++'s
// language changes (its menus may be rebuilt). One kept replaces the command's own; "-" leaves it none.
void restore();
const std::vector<Command> &commands();
const Command *find(const std::string &id);

// "⌃⌥N" for a key and its modifiers; "" none.
std::string describe(NSString *key, NSEventModifierFlags modifiers);
std::string shortcutOf(const Command &c);  // its menu item's, described

// The key and modifiers of a key-down event, as a menu item takes them: false for a key alone (a shortcut needs Command,
// Control or Option, except the function keys), or one macOS keeps (Command-Q, Command-W...).
bool fromEvent(NSEvent *event, NSString **key, NSEventModifierFlags *modifiers);
// Set on the command: false, with *conflict naming the menu item that has it already ("File > Save").
bool assign(const std::string &id, NSString *key, NSEventModifierFlags modifiers, std::string *conflict);
void remove(const std::string &id);

}  // namespace shortcuts
