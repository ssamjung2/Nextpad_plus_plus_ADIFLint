// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panels: see Panels.h. Its parts: the Panels menu's target, the shown notification's post, and the table's calls.
#import "Windowing/Panels.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Windowing/Console.h"

// The Panels menu's target: its titles set as it opens (Show or Hide), its items enabled by validation (AppKit asks the target of each,
// as the menu opens and before a key equivalent runs one), a choice toggling that panel.
@interface ADIFPanelsMenu : NSObject <NSMenuDelegate, NSMenuItemValidation>
@end

@implementation ADIFPanelsMenu
- (void)menuNeedsUpdate:(NSMenu *)menu {
    for (NSMenuItem *item in menu.itemArray) {
        if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.place"]) {  // Place ▸ and its panels, in the language now
            item.title = T(@"Place");
            for (NSMenuItem *one in item.submenu.itemArray)
                if (const panels::Spec *s = one.representedObject ? panels::find([one.representedObject UTF8String]) : nullptr)
                    one.title = T(s->title);
            continue;
        }
        const panels::Spec *spec = item.representedObject ? panels::find([item.representedObject UTF8String]) : nullptr;
        if (!spec) continue;
        // HIG: the title says what it will do.
        item.title = TF(panels::shown(spec->id) ? @"Hide {panel}" : @"Show {panel}", @{@"panel" : T(spec->title)});
    }
}
// Every panel of the table can be shown or hidden at any time, but one the one window's view keeps can't be hidden (the Map in the
// World Map view); an item for none is unavailable.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action != @selector(panelChosen:)) return YES;
    const panels::Spec *spec = item.representedObject ? panels::find([item.representedObject UTF8String]) : nullptr;
    return spec && !console::keeps(spec->id);
}
- (void)panelChosen:(NSMenuItem *)item {
    if (!item.representedObject) return;
    const std::string id = [item.representedObject UTF8String];
    if ([item.identifier hasPrefix:@"console.toolbar."]) panels::toggleInView(id);  // the panel buttons' form in the overflow menu
    else panels::toggle(id);
}
@end

NSString *const ADIFPanelShownNotification = @"ADIFPanelShownNotification";

void ADIFPanelShownChanged(void) {
    ADIF_ASSERT_MAIN("ADIFPanelShownChanged");  // its flag is unlocked
    static bool queued = false;
    if (queued) return;
    queued = true;
    dispatch_async(dispatch_get_main_queue(), ^{  // after the window's own change has taken
        queued = false;
        [[NSNotificationCenter defaultCenter] postNotificationName:ADIFPanelShownNotification object:nil];
    });
}

namespace panels {

const Spec *find(const std::string &id) {
    for (const Spec &s : all())
        if (id == s.id) return &s;
    return nullptr;
}

bool shown(const std::string &id) {
    ADIF_ASSERT_MAIN("the panel table asked whether a panel shows (panels::shown)");
    const Spec *s = find(id);
    return s && s->shown();
}

void setShown(const std::string &id, bool on) {
    ADIF_ASSERT_MAIN("a panel shown or hidden (panels::setShown)");
    const Spec *s = find(id);
    if (!s) return;
    if (on) s->open();  // opened, or brought forward
    else if (s->shown()) s->close();
    ADIFPanelShownChanged();
}

void toggle(const std::string &id) { setShown(id, !shown(id)); }

void toggleInView(const std::string &id) {
    if (!shown(id) && console::add(id.c_str())) return;
    toggle(id);
}

NSMenu *menu(const std::vector<const Spec *> &which, NSString *prefix) {
    static ADIFPanelsMenu *target = [[ADIFPanelsMenu alloc] init];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:T(@"Panels")];
    menu.delegate = target;
    for (const Spec *s : which) {
        NSMenuItem *mi = [menu addItemWithTitle:TF(@"Show {panel}", @{@"panel" : T(s->title)}) action:@selector(panelChosen:) keyEquivalent:@""];
        mi.target = target;
        mi.representedObject = @(s->id);
        mi.image = [NSImage imageWithSystemSymbolName:s->symbol accessibilityDescription:nil];
        mi.identifier = [prefix stringByAppendingString:@(s->id)];
    }
    return menu;
}

NSMenuItem *menuItem() {
    static NSMenuItem *item;
    if (item) return item;
    std::vector<const Spec *> every;
    for (const Spec &s : all()) every.push_back(&s);
    // Each item is identified by its panel's id (org.nextpad.adiflint.panels.<id>). org.nextpad.adiflint.panels.mapstyle is reserved,
    // never to be used again: an earlier version's Map Appearance panel had it (its settings are Settings' Map Display page).
    NSMenu *menu = panels::menu(every, @"org.nextpad.adiflint.panels.");
    // Place ▸: each panel beside or in a tab with a frame of the view shown (console::placeMenu), for the keyboard and VoiceOver as a
    // toolbar button's drag does it. Ids of its own: org.nextpad.adiflint.panels.<id> is a panel's Show or Hide.
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *place = [menu addItemWithTitle:T(@"Place") action:nil keyEquivalent:@""];
    place.identifier = @"org.nextpad.adiflint.menu.place";
    place.submenu = [[NSMenu alloc] initWithTitle:T(@"Place")];
    for (const Spec *s : every) {
        NSMenuItem *one = [place.submenu addItemWithTitle:T(s->title) action:nil keyEquivalent:@""];
        one.identifier = [@"org.nextpad.adiflint.place." stringByAppendingString:@(s->id)];
        one.representedObject = @(s->id);
        one.image = [NSImage imageWithSystemSymbolName:s->symbol accessibilityDescription:nil];
        one.submenu = console::placeMenu(s->id);
    }
    item = [[NSMenuItem alloc] initWithTitle:T(@"Panels") action:nil keyEquivalent:@""];
    item.identifier = @"org.nextpad.adiflint.menu.panels";
    item.submenu = menu;
    return item;
}

}  // namespace panels
