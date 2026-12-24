// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's commands: one table of what the Map does from the menu bar and its frame's ⋯ menu, each with its title, where it is
// offered and whether it can run now, and the Map's keys. Its parts: the table, the keys, ADIFMapCommands (their target and
// validation), the submenus, the menus: commandItem, refreshCommandItems, fillWorkflows, fillStyles, mapShortcut (interface in
// MapInternal.h) and addCommands (Map.h).
//
// Hosting:      the plugin's menu (ADIFLint.mm) and the Map's frame's ⋯ menu (Console.mm), through the panel table's `commands`.
// Identifiers:  map.command.<name>, the same in both menus: find, nextopportunity, previousopportunity, nextrow, previousrow, center,
//               watch, newqso, workflow, operatingstyle, spaceweather, alerts, newwindow, toolbar, customizetoolbar, focus, sidebar,
//               list, selected, saveview, copy, export, display; submenus' items map.command.workflow.<n>, map.command.operatingstyle.<n>.
// See:          HIG Menus, Toolbars, Keyboards (developer.apple.com, read 2026-12-11).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Windowing/Console.h"
#include "adif_layout.h"

#include <optional>

namespace map {
namespace {

#pragma mark - The table

// What is offered where (HIG Toolbars: "Make every toolbar item available as a command in the menu bar"; HIG Menus: an item that
// can't run now is dimmed, not hidden). The menu bar's are a submenu of the plugin's Map & Spots section: what the Map's keys do, its
// toolbar's items and More's actions, each enabled only while the Map shows and acting on it wherever it is, its own window or a
// console frame; and, as a View menu has them, its own window's Show Toolbar and Customize Toolbar… (the host's View menu has
// neither). A frame's ⋯ menu has More's actions while the Map is its front panel (its Settings item is Map Display, and the
// console's toolbar has the panels). Built once with the plugin's menu, each item titled as the language is when it opens.
enum Where : unsigned { kMenuBar = 1, kFrame = 2 };

// A command: its identifier; its title (English, for T()), and while `on` says so its other title, else a tick; where it is offered;
// whether it can run now, the Map shown (nullptr: whenever it shows); what it does, or the submenu it fills as that opens; and whether
// it runs while the Map doesn't show (the operating styles, which set up the Operating view's Map and Elmer). An entry with no
// identifier is a separator.
struct Command {
    NSString *ident = nil;
    NSString *title = nil;
    NSString *other = nil;
    unsigned where = 0;
    bool (*can)() = nullptr;
    bool (*on)() = nullptr;
    void (*run)() = nullptr;
    void (*fill)(NSMenu *menu) = nullptr;
    bool anywhere = false;
};

// The Map brought forward, in its window or its frame, for a command that shows something on it.
void forward() { [mw.host show]; }

bool paneOn(int pane) { return mw.paneToggle[pane].state == NSControlStateValueOn; }
bool alone() { return !paneOn(0) && !paneOn(1) && !paneOn(2); }
bool listShows() { return mw.listTable.numberOfRows > 0 && !mw.listPanel.hidden; }
bool chosen() { return mw.view.selectedHit.kind != ADIFMapHit::None; }
// Its own window's toolbar, while the Map is there: shown or hidden. The one window's stays, with the view switcher in it.
NSToolbar *ownToolbar() { return mw.host.place == ADIFPanelPlaceWindow ? mw.host.window.toolbar : nil; }

const Command kCommands[] = {
    {@"map.command.find", N(@"Find on Map"), nil, kMenuBar | kFrame, nullptr, nullptr, [] { forward(); beginFind(); }},
    {},
    {@"map.command.nextopportunity", N(@"Next Opportunity"), nil, kMenuBar, nullptr, nullptr, [] { stepOpportunity(1); }},
    {@"map.command.previousopportunity", N(@"Previous Opportunity"), nil, kMenuBar, nullptr, nullptr, [] { stepOpportunity(-1); }},
    {@"map.command.nextrow", N(@"Next in List"), nil, kMenuBar, listShows, nullptr, [] { stepList(1); }},
    {@"map.command.previousrow", N(@"Previous in List"), nil, kMenuBar, listShows, nullptr, [] { stepList(-1); }},
    {@"map.command.center", N(@"Center on Selection"), nil, kMenuBar, chosen, nullptr, centerChosen},
    {@"map.command.watch", N(@"Add to Watch List"), N(@"Remove from Watch List"), kMenuBar,
     [] { return !watchTokenFor(mw.view.selectedHit).empty(); }, [] { return onWatchList(watchTokenFor(mw.view.selectedHit)); },
     [] { toggleWatch(watchTokenFor(mw.view.selectedHit)); }},
    {@"map.command.newqso", N(@"New QSO from Spot"), nil, kMenuBar, [] { return mw.view.selectedHit.kind == ADIFMapHit::Spot; }, nullptr,
     useSelectedSpot},
    {},
    {@"map.command.workflow", N(@"Workflow"), nil, kMenuBar, nullptr, nullptr, nullptr, fillWorkflows},
    {@"map.command.operatingstyle", N(@"Operating Style"), nil, kMenuBar, nullptr, nullptr, nullptr, fillStyles, true},
    {@"map.command.spaceweather", N(@"Space Weather…"), nil, kMenuBar, nullptr, nullptr, [] { forward(); showSolarPopover(); }},
    {@"map.command.alerts", N(@"Watch List Alerts"), nil, kMenuBar, nullptr, nullptr, nullptr, fillBellMenu},
    {},
    {@"map.command.newwindow", N(@"Open in New Window"), nil, kMenuBar, [] { return mw.host.place == ADIFPanelPlaceConsole; }, nullptr,
     [] { console::openInWindow(adif::layout::kMap); }},
    {@"map.command.toolbar", N(@"Show Toolbar"), N(@"Hide Toolbar"), kMenuBar, []() -> bool { return ownToolbar() != nil; },
     []() -> bool { return ownToolbar().visible; }, [] { [mw.host.window toggleToolbarShown:nil]; }},
    {@"map.command.customizetoolbar", N(@"Customize Toolbar…"), nil, kMenuBar,
     []() -> bool { return toolbarNow().allowsUserCustomization; }, nullptr,
     [] {
         forward();
         [mw.host.contentWindow runToolbarCustomizationPalette:nil];
     }},
    {},
    {@"map.command.focus", N(@"Focus Map"), nil, kMenuBar | kFrame, nullptr, alone, focusMap},
    {@"map.command.sidebar", N(@"Show Sidebar"), N(@"Hide Sidebar"), kMenuBar, nullptr, [] { return paneOn(0); }, [] { showPane(0, !paneOn(0)); }},
    {@"map.command.list", N(@"Show List"), N(@"Hide List"), kMenuBar, nullptr, [] { return paneOn(1); }, [] { showPane(1, !paneOn(1)); }},
    {@"map.command.selected", N(@"Show Selected Panel"), N(@"Hide Selected Panel"), kMenuBar, nullptr, [] { return paneOn(2); },
     [] { showPane(2, !paneOn(2)); }},
    {},
    {@"map.command.saveview", N(@"Save View…"), nil, kMenuBar | kFrame, nullptr, nullptr, [] { forward(); showSaveView(anchorFor(nil)); }},
    {@"map.command.copy", N(@"Copy Map"), nil, kMenuBar | kFrame, nullptr, nullptr, copyMap},
    {@"map.command.export", N(@"Export PNG…"), nil, kMenuBar | kFrame, nullptr, nullptr, [] { forward(); exportPng(); }},
    {},
    {@"map.command.display", N(@"Map Display…"), nil, kMenuBar, nullptr, nullptr, [] { adifhost::openSettings(-7); }},
};

const Command *commandOf(NSString *ident) {
    for (const Command &c : kCommands)
        if (c.ident && [c.ident isEqualToString:ident]) return &c;
    return nullptr;
}

// An item's command: its own identifier's, or, where another menu gives it its own identifier (More's), the one it carries.
const Command *commandOf(NSMenuItem *item) {
    return commandOf([item.representedObject isKindOfClass:NSString.class] ? (NSString *)item.representedObject : item.identifier);
}

// Whether a command can run now: the Map shown (unless it runs anywhere), and what the command needs of it.
bool runnable(const Command &c) { return (c.anywhere || mapShown()) && (!c.can || c.can()); }

#pragma mark - The keys

// The keys are shown in the menu bar's items, not the ⋯ menu's, which is the frame's context menu too (HIG Context menus): ⌥⌘F
// Find on Map (HIG Keyboards: "Jump to the search field control"); ⌥⌘G and ⌥⇧⌘G the opportunities; ⌥⌘] and ⌥⌘[ the list's rows
// (the focused map's plain ] and [ too, MapView.mm); ⌘L, ⌘D, ⌘↩; ⌥⌘T the toolbar (HIG Keyboards: "Show or hide a toolbar"); ⌥⌘K
// Focus Map. While the Map has the keyboard (its own window key, or the console's routing while the keyboard is in it) it takes them
// before the menu bar does, and ⌘F as Find on Map, so that Nextpad++'s own of the same key (Duplicate Line's ⌘D, Go to…'s ⌥⌘G,
// Find…'s ⌘F) isn't sent to the document behind it; one that can't run now beeps. Elsewhere a key is the menu bar's, where
// Nextpad++'s menus come first.
constexpr NSEventModifierFlags kCmd = NSEventModifierFlagCommand, kOpt = NSEventModifierFlagOption, kShift = NSEventModifierFlagShift;

// A command's key: the character (unshifted) and the modifiers, as the menu bar's item shows them.
struct Key {
    NSString *ident;
    NSString *key;
    NSEventModifierFlags mods;
};

const Key kKeys[] = {
    {@"map.command.find", @"f", kOpt | kCmd},
    {@"map.command.nextopportunity", @"g", kOpt | kCmd},
    {@"map.command.previousopportunity", @"g", kOpt | kShift | kCmd},
    {@"map.command.nextrow", @"]", kOpt | kCmd},
    {@"map.command.previousrow", @"[", kOpt | kCmd},
    {@"map.command.center", @"l", kCmd},
    {@"map.command.watch", @"d", kCmd},
    {@"map.command.newqso", @"\r", kCmd},
    {@"map.command.toolbar", @"t", kOpt | kCmd},
    {@"map.command.focus", @"k", kOpt | kCmd},
};

const Key *keyOf(NSString *ident) {
    for (const Key &k : kKeys)
        if ([k.ident isEqualToString:ident]) return &k;
    return nullptr;
}

}  // namespace
}  // namespace map

using namespace map;

#pragma mark - The target

/// The Map's commands' target, their validation, and the menu bar's submenu's delegate. Main thread only.
@interface ADIFMapCommands : NSObject <NSMenuDelegate, NSMenuItemValidation>
@end

@implementation ADIFMapCommands

- (void)commandChosen:(NSMenuItem *)item {
    ADIF_ASSERT_MAIN("a Map command chosen");
    const Command *c = commandOf(item);
    if (c && c->run && runnable(*c)) c->run();
}

// A submenu's own item: validated as the other commands are (AppKit's submenuAction: asks no target); choosing it opens its submenu.
- (void)submenuShown:(id)sender {
}

- (void)workflowChosen:(NSMenuItem *)item {
    if (item.tag != workflow()) switchWorkflow((int)item.tag);
}

- (void)styleChosen:(NSMenuItem *)item {
    chooseOperatingStyle(item.tag < 0 ? std::nullopt : std::optional<adif::styles::OperatingStyle>((adif::styles::OperatingStyle)item.tag));
    fillOperatingStyleBar();
}

// Each item as the Map is now (HIG Menus: dimmed while it can't run): its title in the language chosen, and the other one or its tick
// while its state is on; the workflow and the style in force ticked.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(workflowChosen:)) {
        item.state = item.tag == workflow() ? NSControlStateValueOn : NSControlStateValueOff;
        return mapShown();
    }
    if (item.action == @selector(styleChosen:)) {
        std::optional<adif::styles::OperatingStyle> now = operatingStyle();
        item.state = (item.tag < 0 ? !now : now == (adif::styles::OperatingStyle)item.tag) ? NSControlStateValueOn : NSControlStateValueOff;
        return true;  // the Operating view's Map and Elmer, whether or not the Map shows
    }
    const Command *c = commandOf(item);
    if (!c) return NO;
    bool on = mapShown() && c->on && c->on();
    item.title = T(on && c->other ? c->other : c->title);
    if (!c->other) item.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    return runnable(*c);
}

// A command's submenu as it opens: filled as the Map is now (none while it isn't shown).
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (const Command *c = menu.identifier ? commandOf(menu.identifier) : nullptr; c && c->fill) {
        if (mapShown() || c->anywhere) c->fill(menu);
        else [menu removeAllItems];
    }
}

@end

namespace map {
namespace {

ADIFMapCommands *target() {
    static ADIFMapCommands *one = [[ADIFMapCommands alloc] init];
    return one;
}

}  // namespace

#pragma mark - The submenus

void fillWorkflows(NSMenu *menu) {
    [menu removeAllItems];
    for (NSInteger s = 0; s < mw.workflow.segmentCount; ++s) {
        NSMenuItem *w = [menu addItemWithTitle:[mw.workflow labelForSegment:s] action:@selector(workflowChosen:) keyEquivalent:@""];
        w.target = target();
        w.tag = s;
        w.identifier = [NSString stringWithFormat:@"map.command.workflow.%ld", (long)s];
    }
}

void fillStyles(NSMenu *menu) {
    [menu removeAllItems];
    auto add = [&](NSString *title, NSInteger tag) {
        NSMenuItem *s = [menu addItemWithTitle:title action:@selector(styleChosen:) keyEquivalent:@""];
        s.target = target();
        s.tag = tag;
        s.identifier = [NSString stringWithFormat:@"map.command.operatingstyle.%ld", (long)tag];
    };
    for (int s = 0; s < adif::styles::kStyleCount; ++s) add(T(ADIFString(adif::styles::title((adif::styles::OperatingStyle)s))), s);
    add(T(@"No Style"), -1);
    addStyleActions(menu);  // Reset, Save and Info…, as the styles' ⋯ menu has them
}

#pragma mark - The menus

NSMenuItem *commandItem(NSString *command, NSString *ident) {
    const Command *c = commandOf(command);
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:c ? T(c->title) : @"" action:@selector(commandChosen:) keyEquivalent:@""];
    item.identifier = ident;
    item.representedObject = command;
    item.target = target();
    return item;
}

void refreshCommandItems(NSMenu *menu) {
    for (NSMenuItem *item in menu.itemArray)
        if (item.target == target() && item.action == @selector(commandChosen:)) [target() validateMenuItem:item];
}

void addCommands(NSMenu *menu, bool inFrame) {
    ADIF_ASSERT_MAIN("the Map's commands added to a menu");
    if (!inFrame) menu.delegate = target();
    bool gap = false;  // a separator owed before the next item
    for (const Command &c : kCommands) {
        if (!c.ident) {
            gap = menu.numberOfItems > 0 && !menu.itemArray.lastObject.separatorItem;
            continue;
        }
        if (!(c.where & (inFrame ? kFrame : kMenuBar))) continue;
        if (gap) [menu addItem:NSMenuItem.separatorItem];
        gap = false;
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:T(c.title) action:@selector(commandChosen:) keyEquivalent:@""];
        item.identifier = c.ident;
        if (const Key *k = inFrame ? nullptr : keyOf(c.ident)) item.keyEquivalent = k->key, item.keyEquivalentModifierMask = k->mods;
        if (c.fill) {
            item.submenu = [[NSMenu alloc] initWithTitle:item.title];
            item.submenu.identifier = c.ident;
            item.submenu.delegate = target();
            item.action = @selector(submenuShown:);  // after its submenu, which sets AppKit's own
        }
        item.target = target();
        [menu addItem:item];
    }
}

// Taken even where the command can't run now, so that Nextpad++'s command of the same key isn't sent to the document behind the Map.
bool mapShortcut(NSEvent *e) {
    ADIF_ASSERT_MAIN("a key in the Map");
    const NSEventModifierFlags mods = e.modifierFlags & (kCmd | kOpt | kShift | NSEventModifierFlagControl);
    NSString *k = e.charactersIgnoringModifiers.lowercaseString;
    NSString *ident = mods == kCmd && [k isEqualToString:@"f"] ? @"map.command.find" : nil;
    for (const Key &key : kKeys)
        if (!ident && key.mods == mods && [key.key isEqualToString:k]) ident = key.ident;
    const Command *c = ident ? commandOf(ident) : nullptr;
    if (!c) return false;
    if (runnable(*c)) c->run();
    else NSBeep();
    return true;
}

}  // namespace map
