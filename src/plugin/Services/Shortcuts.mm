// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Keyboard shortcuts for ADIF Lint's commands: see Shortcuts.h. Its parts: the kept value read and written, finding the menu
// item that has a shortcut, and the functions Shortcuts.h declares.
#import "Services/Shortcuts.h"

#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"

#include <cstdlib>

NSString *const ADIFShortcutsRestoredNotification = @"ADIFShortcutsRestored";

namespace shortcuts {
namespace {

std::vector<Command> gCommands;
const NSEventModifierFlags kMask = NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift;

std::string saved(const std::string &id) { return settings::shortcut.text(id); }
void keep(const std::string &id, const std::string &value) { settings::shortcut.setText(id, value); }

// "1310720:n": the modifier flags, then the key.
bool parse(const std::string &v, NSString **key, NSEventModifierFlags *modifiers) {
    size_t colon = v.find(':');
    if (colon == std::string::npos || colon + 1 >= v.size()) return false;
    *modifiers = (NSEventModifierFlags)std::strtoull(v.substr(0, colon).c_str(), nullptr, 10) & kMask;
    *key = ADIFString(v.substr(colon + 1));
    return (*key).length > 0;
}

// A menu item's key and modifiers as one compares them: an upper-case letter is the letter with Shift.
void normalize(NSMenuItem *item, NSString **key, NSEventModifierFlags *modifiers) {
    NSString *k = item.keyEquivalent ?: @"";
    NSEventModifierFlags m = item.keyEquivalentModifierMask & kMask;
    if (k.length == 1 && ![k isEqualToString:k.lowercaseString]) m |= NSEventModifierFlagShift;
    *key = k.lowercaseString;
    *modifiers = m;
}

// The menu item that has this shortcut already, other than `except`.
NSMenuItem *holder(NSMenu *menu, NSString *key, NSEventModifierFlags modifiers, NSMenuItem *except) {
    for (NSMenuItem *mi in menu.itemArray) {
        if (mi != except && mi.keyEquivalent.length) {
            NSString *k = nil;
            NSEventModifierFlags m = 0;
            normalize(mi, &k, &m);
            if ([k isEqualToString:key.lowercaseString] && m == (modifiers & kMask)) return mi;
        }
        if (mi.submenu)
            if (NSMenuItem *h = holder(mi.submenu, key, modifiers, except)) return h;
    }
    return nil;
}

// "File > Save": where a menu item is.
std::string pathOf(NSMenuItem *item) {
    std::string p = ADIFStd(item.title);
    for (NSMenu *m = item.menu; m.supermenu; m = m.supermenu) {
        NSInteger at = [m.supermenu indexOfItemWithSubmenu:m];
        if (at < 0) break;
        p = ADIFStd([m.supermenu itemAtIndex:at].title) + " > " + p;
    }
    return p;
}

void restored() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFShortcutsRestoredNotification object:nil]; }

}  // namespace

void setCommands(std::vector<Command> commands) {
    gCommands = std::move(commands);
    restore();
}

void restore() {
    // Nothing kept leaves the command's own shortcut as it is.
    for (const Command &c : gCommands) {
        std::string kept = saved(c.id);
        if (kept.empty()) continue;
        if (kept == "-") {
            c.item.keyEquivalent = @"";
            c.item.keyEquivalentModifierMask = 0;
            continue;
        }
        NSString *key = nil;
        NSEventModifierFlags modifiers = 0;
        if (!parse(kept, &key, &modifiers)) continue;
        if (holder(NSApp.mainMenu, key, modifiers, c.item)) continue;  // another menu item has it meanwhile: left as it was
        c.item.keyEquivalent = key;
        c.item.keyEquivalentModifierMask = modifiers;
    }
    restored();
}

const std::vector<Command> &commands() { return gCommands; }

const Command *find(const std::string &id) {
    for (const Command &c : gCommands)
        if (c.id == id) return &c;
    return nullptr;
}

std::string describe(NSString *key, NSEventModifierFlags modifiers) {
    if (!key.length) return {};
    std::string out;
    if (modifiers & NSEventModifierFlagControl) out += "⌃";
    if (modifiers & NSEventModifierFlagOption) out += "⌥";
    if (modifiers & NSEventModifierFlagShift) out += "⇧";
    if (modifiers & NSEventModifierFlagCommand) out += "⌘";
    unichar ch = [key characterAtIndex:0];
    switch (ch) {
        case NSUpArrowFunctionKey: return out + "↑";
        case NSDownArrowFunctionKey: return out + "↓";
        case NSLeftArrowFunctionKey: return out + "←";
        case NSRightArrowFunctionKey: return out + "→";
        case '\r': return out + "↩";
        case '\t': return out + "⇥";
        case ' ': return out + "Space";
        case 0x7f: case 0x08: return out + "⌫";
        default: break;
    }
    if (ch >= NSF1FunctionKey && ch <= NSF35FunctionKey) return out + "F" + std::to_string(ch - NSF1FunctionKey + 1);
    return out + ADIFStd(key.uppercaseString);
}

std::string shortcutOf(const Command &c) {
    NSString *key = nil;
    NSEventModifierFlags modifiers = 0;
    normalize(c.item, &key, &modifiers);
    return describe(key, modifiers);
}

bool fromEvent(NSEvent *event, NSString **key, NSEventModifierFlags *modifiers) {
    if (event.type != NSEventTypeKeyDown) return false;
    NSString *k = event.charactersIgnoringModifiers.lowercaseString;
    if (!k.length || [k isEqualToString:@"\x1b"]) return false;  // Escape cancels
    NSEventModifierFlags m = event.modifierFlags & kMask;
    unichar ch = [k characterAtIndex:0];
    bool function = ch >= NSF1FunctionKey && ch <= NSF35FunctionKey;
    if (!function && !(m & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption))) return false;
    // macOS's own: Quit, Close, Hide, Minimize.
    if (m == NSEventModifierFlagCommand &&
        ([k isEqualToString:@"q"] || [k isEqualToString:@"w"] || [k isEqualToString:@"h"] || [k isEqualToString:@"m"]))
        return false;
    *key = k;
    *modifiers = m;
    return true;
}

bool assign(const std::string &id, NSString *key, NSEventModifierFlags modifiers, std::string *conflict) {
    const Command *c = find(id);
    if (!c || !key.length) return false;
    if (NSMenuItem *h = holder(NSApp.mainMenu, key, modifiers, c->item)) {
        if (conflict) *conflict = pathOf(h);
        return false;
    }
    c->item.keyEquivalent = key.lowercaseString;
    c->item.keyEquivalentModifierMask = modifiers & kMask;
    keep(id, std::to_string((unsigned long long)(modifiers & kMask)) + ":" + ADIFStd(key.lowercaseString));  // told: the setting changed
    return true;
}

void remove(const std::string &id) {
    const Command *c = find(id);
    if (!c) return;
    c->item.keyEquivalent = @"";
    c->item.keyEquivalentModifierMask = 0;
    keep(id, "-");  // told: the setting changed
}

}  // namespace shortcuts
