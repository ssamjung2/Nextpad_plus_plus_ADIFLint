// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window's toolbars: see ConsoleToolbar.h. Its parts: the layout menu, the toolbars, the panel buttons, the activator's
// controls, and the delegate that makes them (AppKit's facts as read in Apple's documentation and the macOS 27.2 SDK's headers,
// 2026-12-01).
#import "Windowing/ConsoleToolbar.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Services/CurrentQso.h"
#import "Services/Hunt.h"
#import "UI/Night.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"
#import "Windowing/ViewSwitcher.h"
#include "adif_enrich.h"
#include "adif_hunt.h"
#include "adif_layout.h"

#include <algorithm>
#include <string>
#include <vector>

namespace {

NSToolbarIdentifier const kToolbar = @"console.toolbar";
NSToolbarItemIdentifier const kLayout = @"console.toolbar.layout";
NSToolbarItemIdentifier const kPanels = @"console.toolbar.panels";
NSToolbarIdentifier const kActivationToolbar = @"views.toolbar.activation";
NSToolbarItemIdentifier const kMode = @"activation.toolbar.mode";
NSToolbarItemIdentifier const kSpotMyself = @"activation.toolbar.spotmyself";
NSToolbarItemIdentifier const kParkToPark = @"activation.toolbar.p2p";
NSToolbarItemIdentifier const kSwitches = @"activation.toolbar.switches";

// The mode toggle's three, in adif::modeGroup's order (0 CW, 1 phone, 2 data): each its name, its item's id and its tooltip.
struct ModeSegment {
    NSString *name, *ident, *tip;
};
const ModeSegment kModes[] = {
    {N(@"CW"), @"activation.toolbar.mode.cw", N(@"CW: New QSO's mode")},
    {N(@"Phone"), @"activation.toolbar.mode.phone", N(@"Phone: New QSO's mode SSB, or the phone mode of the last phone QSO in the log")},
    {N(@"Data"), @"activation.toolbar.mode.data", N(@"Data: New QSO's mode FT8, or the data mode of the last data QSO in the log")},
};

// The panels with a button (the panel table's toolbar flag), in the table's order, the Panels menu's.
std::vector<const panels::Spec *> buttoned() {
    std::vector<const panels::Spec *> out;
    for (const panels::Spec &s : panels::all())
        if (s.toolbar) out.push_back(&s);
    return out;
}

NSImage *symbolOf(const panels::Spec *s) { return [NSImage imageWithSystemSymbolName:s->symbol accessibilityDescription:T(s->title)]; }

}  // namespace

#pragma mark - The layout menu

// The layout menu: Layout Options' own menu. AppKit's menu form of an NSMenuToolbarItem (what its overflow menu shows) makes
// the item's menu its submenu every time it is asked for, and a menu that is already a submenu (the plugin's menu holds this one)
// can't be another's: AppKit raises "Menu to be set as submenu is already a submenu of some menu" (macOS 27.2). So its form is its
// own: an item that shows the same menu where the pointer is.
@interface ADIFConsoleLayoutItem : NSMenuToolbarItem
@end

@implementation ADIFConsoleLayoutItem {
    NSMenuItem *_form;
}
- (NSMenuItem *)menuFormRepresentation {
    return _form;
}
- (void)setMenuFormRepresentation:(NSMenuItem *)form {
    _form = form;
}
- (void)showLayouts:(id)sender {
    [self.menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
}
@end

#pragma mark - The toolbar

@interface ADIFConsoleToolbar () <NSToolbarDelegate, NSToolbarItemValidation>
@end

@implementation ADIFConsoleToolbar {
    NSMutableDictionary<NSToolbarIdentifier, NSToolbar *> *_toolbars;
    NSMenu *_layouts;
    ADIFConsoleLayoutItem *_layoutItem;
    // The panel buttons of each toolbar that has them, by its identifier: an item is in one toolbar only.
    NSMutableDictionary<NSToolbarIdentifier, NSToolbarItemGroup *> *_panelButtons;
    NSToolbarItemGroup *_mode, *_switches, *_parkToPark;  // the Activation view's mode toggle, Offline and Night, Park-to-Park
    NSToolbarItem *_spotMyself;
    NSString *_layoutName, *_layoutTip;
}

- (instancetype)initWithLayouts:(NSMenu *)layouts {
    if (!(self = [super init])) return nil;
    _layouts = layouts;
    _layoutName = T(@"Layout Options");
    _layoutTip = _layoutName;
    _toolbars = [NSMutableDictionary dictionary];
    _panelButtons = [NSMutableDictionary dictionary];
    __weak ADIFConsoleToolbar *me = self;
    // After the change that posted it has taken (a window closes after its notification).
    ui::observe(ADIFPanelShownNotification, nil, self, ^(NSNotification *) {
        dispatch_async(dispatch_get_main_queue(), ^{ [me followPanels]; });
    });
    ui::observe(ADIFCurrentQsoChangedNotification, nil, self, ^(NSNotification *) { [me followMode]; });
    settings::observe({&settings::offline.spec, &settings::nightMode.spec}, self, ^(NSNotification *) { [me followSwitches]; });
    ui::observe(ADIFHuntChangedNotification, nil, self, ^(NSNotification *) { [me followParkToPark]; });
    return self;
}

- (NSToolbar *)toolbarFor:(adif::layout::View)view {
    const bool console = view == adif::layout::View::Operating;
    NSToolbarIdentifier identifier = console ? kToolbar : [NSString stringWithFormat:@"views.toolbar.%s", adif::layout::idOf(view)];
    if (NSToolbar *made = _toolbars[identifier]) return made;
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:identifier];
    toolbar.delegate = self;
    // Not customisable, and nothing kept: no configuration autosaved (NSToolbar's default, said here), the display mode fixed.
    toolbar.allowsUserCustomization = NO;
    toolbar.autosavesConfiguration = NO;
    if (@available(macOS 15.0, *)) toolbar.allowsDisplayModeCustomization = NO;
    toolbar.displayMode = NSToolbarDisplayModeIconOnly;  // HIG Toolbars: symbols rather than text; the names are the buttons' labels
    return _toolbars[identifier] = toolbar;
}

#pragma mark - The panel buttons

// The panel buttons: a segment each (selectAny: any number lit), each lit while its panel shows: lit from panels::shown, read again when a
// panel shows or hides (ADIFPanelShownNotification) and whenever the toolbar validates its items, never from a state of their own; a
// click is the Panels menu's command, panels::toggle.
- (void)followPanels {
    ADIF_ASSERT_MAIN("the console's panel buttons followed the panels");
    std::vector<const panels::Spec *> list = buttoned();
    for (NSToolbarItemGroup *group in _panelButtons.objectEnumerator)
        for (NSInteger i = 0; i < (NSInteger)list.size() && i < (NSInteger)group.subitems.count; ++i) {
            bool on = panels::shown(list[(size_t)i]->id);
            if ([group isSelectedAtIndex:i] != on) [group setSelected:on atIndex:i];
        }
}

// The group an item is, or is a button of; nil for any other.
- (NSToolbarItemGroup *)groupOf:(NSToolbarItem *)item {
    NSMutableArray *groups = [_panelButtons.allValues mutableCopy];
    for (NSToolbarItemGroup *g : {_mode, _switches, _parkToPark})
        if (g) [groups addObject:g];
    for (NSToolbarItemGroup *g in groups)
        if ([g isKindOfClass:NSToolbarItemGroup.class] && (item == g || [g.subitems containsObject:item])) return g;
    return nil;
}

// As the toolbar validates its items (at a window update): a button validates by the group's action, its target this (AppKit's
// NSToolbarItemGroup.h: "Subitems will inherit the group's action ... and will validate based on that action"); a class of the
// group's own would be no use, as its constructor makes a plain NSToolbarItemGroup (macOS 27.2). Every button from what it shows
// again; each enabled, but the mode toggle without a QSO in hand, Spot Myself when it can't spot and Park-to-Park outside an
// activation.
- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
    NSToolbarItemGroup *group = [self groupOf:item];
    const console::ActivationCalls &calls = console::activationCalls();
    if (group == _mode) return [self followMode], calls.canSetMode && calls.canSetMode();
    if (group == _switches) return [self followSwitches], YES;
    if (group == _parkToPark) return [self followParkToPark], settings::activationActive.get();
    if (group) return [self followPanels], YES;
    if (item == _spotMyself) {
        NSString *blocked = calls.spotMyselfBlocked ? calls.spotMyselfBlocked() : T(@"Spot Myself");
        item.toolTip = blocked ?: [self spotMyselfTip];
        return !blocked;
    }
    return YES;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    // The Activation view's: what the activator does (the mode, Spot Myself, Park-to-Park), then where they are (Offline, Night),
    // then the panel buttons at the trailing edge. The other views' (the Logbook's): the switcher alone.
    if ([toolbar.identifier isEqualToString:kActivationToolbar])
        return @[ ADIFViewSwitcherItem, kMode, kSpotMyself, kParkToPark, NSToolbarFlexibleSpaceItemIdentifier, kSwitches, kPanels ];
    if (![toolbar.identifier isEqualToString:kToolbar]) return @[ ADIFViewSwitcherItem ];
    // The Operating view's: the switcher and the layout menu leading, the panel buttons at the trailing edge.
    return @[ ADIFViewSwitcherItem, kLayout, NSToolbarFlexibleSpaceItemIdentifier, kPanels ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)flag {
    ADIF_ASSERT_MAIN("the console's toolbar made an item");
    if ([identifier isEqualToString:ADIFViewSwitcherItem]) return [ADIFViewSwitcher newItem];
    if ([identifier isEqualToString:kLayout]) return [self layoutItem];
    if ([identifier isEqualToString:kPanels]) return [self panelButtonsFor:toolbar.identifier];
    if ([identifier isEqualToString:kMode]) return [self modeItem];
    if ([identifier isEqualToString:kSpotMyself]) return [self spotMyselfItem];
    if ([identifier isEqualToString:kSwitches]) return [self switchesItem];
    if ([identifier isEqualToString:kParkToPark]) return [self parkToParkItem];
    return nil;
}

// The layout menu: the layout in force as its title, a pull-down of Layout Options. It goes into the overflow menu after the
// panel buttons and before the switcher (HIG Toolbars: define which items move there first): its form shows the same menu.
- (NSToolbarItem *)layoutItem {
    if (_layoutItem) return _layoutItem;
    _layoutItem = [[ADIFConsoleLayoutItem alloc] initWithItemIdentifier:kLayout];
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:_layoutName action:@selector(showLayouts:) keyEquivalent:@""];
    form.target = _layoutItem;
    form.identifier = kLayout;
    _layoutItem.menuFormRepresentation = form;  // before the menu, which AppKit's own form would take as its submenu
    _layoutItem.menu = _layouts;
    _layoutItem.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
    [self showLayout:_layoutName tip:_layoutTip];
    return _layoutItem;
}

- (void)showLayout:(NSString *)name tip:(NSString *)tip {
    _layoutName = name, _layoutTip = tip;
    if (!_layoutItem) return;
    if (![_layoutItem.title isEqualToString:name]) _layoutItem.title = name;
    _layoutItem.label = T(@"Layout Options");
    _layoutItem.paletteLabel = _layoutItem.label;
    _layoutItem.toolTip = tip;
    _layoutItem.menuFormRepresentation.title = name;
}

// A toolbar's panel buttons: the first to go into the overflow menu, where their form lists them as the Panels menu does (Show or Hide
// each).
- (NSToolbarItem *)panelButtonsFor:(NSToolbarIdentifier)toolbar {
    if (NSToolbarItemGroup *made = _panelButtons[toolbar]) return made;
    std::vector<const panels::Spec *> list = buttoned();
    NSMutableArray<NSImage *> *images = [NSMutableArray array];
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    for (const panels::Spec *s : list) {
        [images addObject:symbolOf(s)];
        [labels addObject:T(s->title)];
    }
    NSToolbarItemGroup *group = [NSToolbarItemGroup groupWithItemIdentifier:kPanels images:images
                                                              selectionMode:NSToolbarItemGroupSelectionModeSelectAny labels:labels
                                                                     target:self action:@selector(panelClicked:)];
    // Its buttons named by their panels (console.toolbar.<id>): the constructor's own are named by UUIDs. Buttons of its own, given
    // before the group goes into the toolbar (as NSToolbarItemGroup.h asks), keep the constructor's control, selection and action
    // (the same picture, byte for byte, on macOS 27.2).
    NSMutableArray<NSToolbarItem *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < list.size(); ++i) {
        NSToolbarItem *button = [[NSToolbarItem alloc] initWithItemIdentifier:[@"console.toolbar." stringByAppendingString:@(list[i]->id)]];
        button.image = images[i];
        button.label = labels[i];
        [buttons addObject:button];
    }
    group.subitems = buttons;
    group.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    // Buttons or nothing: short of room the group goes into the » menu whole, never AppKit's collapsed pop-up, which for buttons
    // that can each be on shows a blank capsule.
    group.controlRepresentation = NSToolbarItemGroupControlRepresentationExpanded;
    group.visibilityPriority = NSToolbarItemVisibilityPriorityLow;
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:T(@"Panels") action:nil keyEquivalent:@""];
    form.identifier = kPanels;
    form.submenu = panels::menu(list, @"console.toolbar.panels.");
    group.menuFormRepresentation = form;
    _panelButtons[toolbar] = group;
    [self retitle];
    [self followPanels];
    return group;
}

#pragma mark - The activator's controls

// The mode toggle: one of CW, Phone and Data lit, the group New QSO's MODE is in (none while New QSO has no QSO in hand or no mode);
// a click sets New QSO's mode (console::activationCalls), the toggle then following New QSO.
- (NSToolbarItem *)modeItem {
    if (_mode) return _mode;
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (const ModeSegment &m : kModes) [names addObject:T(m.name)];
    _mode = [NSToolbarItemGroup groupWithItemIdentifier:kMode titles:names selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                                                 labels:names target:self action:@selector(modeClicked:)];
    NSMutableArray<NSToolbarItem *> *items = [NSMutableArray array];
    for (const ModeSegment &m : kModes) {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:m.ident];
        item.title = T(m.name);
        item.label = item.title;
        [items addObject:item];
    }
    _mode.subitems = items;
    _mode.selectionMode = NSToolbarItemGroupSelectionModeSelectOne;
    _mode.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
    [self retitle];
    [self followMode];
    return _mode;
}

- (void)followMode {
    if (!_mode) return;
    std::string mode;
    for (const auto &f : currentqso::fields())
        if (f.first == "MODE") mode = f.second;
    const NSInteger group = mode.empty() ? -1 : adif::modeGroup(mode);
    if (_mode.selectedIndex != group) _mode.selectedIndex = group;
}

- (void)modeClicked:(id)sender {
    ADIF_ASSERT_MAIN("the Activation view's mode toggle clicked");
    const NSInteger chosen = _mode.selectedIndex;
    if (console::activationCalls().setModeGroup && chosen >= 0 && chosen < (NSInteger)std::size(kModes))
        console::activationCalls().setModeGroup((int)chosen);
    [self followMode];
}

// Spot Myself: you at your park on your frequency and mode (pota.app opened, ClubsOTA posted), through New QSO; available while it can.
- (NSToolbarItem *)spotMyselfItem {
    if (_spotMyself) return _spotMyself;
    _spotMyself = [[NSToolbarItem alloc] initWithItemIdentifier:kSpotMyself];
    _spotMyself.image = [NSImage imageWithSystemSymbolName:@"megaphone" accessibilityDescription:nil];
    _spotMyself.target = self;
    _spotMyself.action = @selector(spotMyself:);
    _spotMyself.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
    [self retitle];
    return _spotMyself;
}

- (NSString *)spotMyselfTip {
    return T(@"Spot yourself at your park on New QSO's frequency and mode, during a POTA activation: pota.app opens in your browser "
             @"to spot you there (POTA lets no program post spots), and ClubsOTA gets your spot when you use it (not again for the same "
             @"park, band and mode within 10 minutes). Nothing in Offline Mode.");
}

- (void)spotMyself:(id)sender {
    if (console::activationCalls().spotMyself) console::activationCalls().spotMyself();
}

// Park-to-Park: the hunt's tick (the Spots panel's and the Map's, Services/Hunt.h), lit while it is ticked; a click ticks it or
// unticks it. Available while your activation runs (validateToolbarItem:).
- (NSToolbarItem *)parkToParkItem {
    if (_parkToPark) return _parkToPark;
    NSImage *image = [NSImage imageWithSystemSymbolName:@"arrow.left.arrow.right" accessibilityDescription:nil];
    _parkToPark = [NSToolbarItemGroup groupWithItemIdentifier:kParkToPark images:@[ image ]
                                                selectionMode:NSToolbarItemGroupSelectionModeSelectAny labels:@[ T(@"Park-to-Park") ]
                                                       target:self action:@selector(parkToParkClicked:)];
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:@"activation.toolbar.p2p.button"];
    item.image = image;
    item.label = T(@"Park-to-Park");
    _parkToPark.subitems = @[ item ];
    _parkToPark.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    _parkToPark.controlRepresentation = NSToolbarItemGroupControlRepresentationExpanded;  // as the switches: never a blank capsule
    [self retitle];
    [self followParkToPark];
    return _parkToPark;
}

- (void)followParkToPark {
    if (!_parkToPark || _parkToPark.subitems.count == 0) return;
    const BOOL on = (hunt::current().ticks & adif::hunt::kParkToPark) != 0;
    if ([_parkToPark isSelectedAtIndex:0] != on) [_parkToPark setSelected:on atIndex:0];
}

- (void)parkToParkClicked:(id)sender {
    ADIF_ASSERT_MAIN("the Activation view's Park-to-Park clicked");
    const unsigned ticks = hunt::current().ticks;
    if ([_parkToPark isSelectedAtIndex:0] != ((ticks & adif::hunt::kParkToPark) != 0)) hunt::setTicks(ticks ^ adif::hunt::kParkToPark);
    [self followParkToPark];
}

// Offline and Night: each lit while it is on (the settings', whoever changed them); a click turns it the other way, as the menu's
// command does.
- (NSToolbarItem *)switchesItem {
    if (_switches) return _switches;
    NSArray<NSImage *> *images = @[
        [NSImage imageWithSystemSymbolName:@"wifi.slash" accessibilityDescription:nil],
        [NSImage imageWithSystemSymbolName:@"moon.stars" accessibilityDescription:nil]
    ];
    NSArray<NSString *> *labels = @[ T(@"Offline"), T(@"Night") ];
    _switches = [NSToolbarItemGroup groupWithItemIdentifier:kSwitches images:images selectionMode:NSToolbarItemGroupSelectionModeSelectAny
                                                     labels:labels target:self action:@selector(switchClicked:)];
    NSMutableArray<NSToolbarItem *> *items = [NSMutableArray array];
    for (NSString *ident in @[ @"activation.toolbar.offline", @"activation.toolbar.night" ]) {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
        item.image = images[items.count];
        item.label = labels[items.count];
        [items addObject:item];
    }
    _switches.subitems = items;
    _switches.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    _switches.controlRepresentation = NSToolbarItemGroupControlRepresentationExpanded;  // as the panel buttons: never a blank capsule
    [self retitle];
    [self followSwitches];
    return _switches;
}

- (void)followSwitches {
    if (!_switches) return;
    const BOOL on[] = {ADIFOffline(), ADIFNightMode()};
    for (NSInteger i = 0; i < 2 && i < (NSInteger)_switches.subitems.count; ++i)
        if ([_switches isSelectedAtIndex:i] != on[i]) [_switches setSelected:on[i] atIndex:i];
}

// The one clicked is the one that no longer says what its switch is.
- (void)switchClicked:(id)sender {
    ADIF_ASSERT_MAIN("the Activation view's Offline or Night clicked");
    if ([_switches isSelectedAtIndex:0] != ADIFOffline()) ADIFSetOffline(!ADIFOffline());
    else if ([_switches isSelectedAtIndex:1] != ADIFNightMode()) ADIFSetNightMode(!ADIFNightMode());
    [self followSwitches];
}

// A button clicked: AppKit has turned it on or off and sends the group's action, the group its sender, its selectedIndex the button
// clicked (on or off; macOS 27.2). The Panels menu's command shows or hides that panel; then every button from the panels again (a
// panel that didn't open stays off). Were the index to name a button that still says what its panel does, the clicked one is the
// button that no longer does.
- (void)panelClicked:(id)sender {
    ADIF_ASSERT_MAIN("a console panel button clicked");
    NSToolbarItemGroup *group = [self groupOf:sender];
    if (!group) return;
    std::vector<const panels::Spec *> list = buttoned();
    const NSInteger count = std::min((NSInteger)list.size(), (NSInteger)group.subitems.count);
    auto turned = [&](NSInteger i) { return i >= 0 && i < count && [group isSelectedAtIndex:i] != panels::shown(list[(size_t)i]->id); };
    NSInteger clicked = sender == group ? group.selectedIndex : -1;
    for (NSInteger i = 0; !turned(clicked) && i < count; ++i)
        if (turned(i)) clicked = i;
    if (turned(clicked)) panels::toggle(list[(size_t)clicked]->id);
    [self followPanels];
}

- (void)retitle {
    std::vector<const panels::Spec *> list = buttoned();
    for (NSToolbarItemGroup *group in _panelButtons.objectEnumerator) {
        group.label = T(@"Panels");
        group.paletteLabel = group.label;
        group.menuFormRepresentation.title = group.label;
        group.menuFormRepresentation.submenu.title = group.label;
        for (NSUInteger i = 0; i < list.size() && i < group.subitems.count; ++i) {
            NSToolbarItem *button = group.subitems[i];
            button.label = T(list[i]->title);
            button.paletteLabel = button.label;
            button.toolTip = T(list[i]->tip);
            button.image = symbolOf(list[i]);
        }
    }
    [self showLayout:_layoutName tip:_layoutTip];
    if (_mode) {
        _mode.label = T(@"Mode");
        _mode.paletteLabel = _mode.label;
        for (NSUInteger i = 0; i < std::size(kModes) && i < _mode.subitems.count; ++i) {
            NSToolbarItem *item = _mode.subitems[i];
            item.title = T(kModes[i].name);
            item.label = item.title;
            item.toolTip = T(kModes[i].tip);
        }
    }
    if (_spotMyself) {
        _spotMyself.label = T(@"Spot Myself");
        _spotMyself.paletteLabel = _spotMyself.label;
        _spotMyself.toolTip = [self spotMyselfTip];
        _spotMyself.image.accessibilityDescription = _spotMyself.label;
    }
    if (_parkToPark) {
        _parkToPark.label = T(@"Park-to-Park");
        _parkToPark.paletteLabel = _parkToPark.label;
        for (NSToolbarItem *item in _parkToPark.subitems) {
            item.label = _parkToPark.label;
            item.toolTip = T(@"Other parks' activators, the parks you haven't hunted first: while your activation runs (Start "
                             @"Activation…)");
            item.image.accessibilityDescription = item.label;
        }
    }
    if (_switches) {
        _switches.label = T(@"Offline and Night");
        _switches.paletteLabel = _switches.label;
        NSString *const names[] = {T(@"Offline"), T(@"Night")};
        NSString *const tips[] = {T(@"Offline Mode: nothing fetched or sent, for when there is no signal (on while lit)"),
                                  T(@"Night Mode: red, for your night vision (on while lit)")};
        for (NSUInteger i = 0; i < 2 && i < _switches.subitems.count; ++i) {
            _switches.subitems[i].label = names[i];
            _switches.subitems[i].toolTip = tips[i];
            _switches.subitems[i].image.accessibilityDescription = names[i];
        }
    }
}

@end
