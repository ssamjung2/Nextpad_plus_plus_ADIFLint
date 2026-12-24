// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window's toolbars: see ConsoleToolbar.h. Its parts: the layout menu, the toolbars, the panel buttons, and the delegate that
// makes them (AppKit's facts as read in Apple's documentation and the macOS 27.2 SDK's headers, 2026-12-01).
#import "Windowing/ConsoleToolbar.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Observe.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"
#import "Windowing/ViewSwitcher.h"
#include "adif_layout.h"

#include <algorithm>
#include <string>
#include <vector>

namespace {

NSToolbarIdentifier const kToolbar = @"console.toolbar";
NSToolbarItemIdentifier const kLayout = @"console.toolbar.layout";
NSToolbarItemIdentifier const kPanels = @"console.toolbar.panels";
NSToolbarItemIdentifier const kStyles = @"console.toolbar.styles";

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
    NSToolbarItemGroup *_panelButtons;
    NSString *_layoutName, *_layoutTip;
}

- (instancetype)initWithLayouts:(NSMenu *)layouts {
    if (!(self = [super init])) return nil;
    _layouts = layouts;
    _layoutName = T(@"Layout Options");
    _layoutTip = _layoutName;
    _toolbars = [NSMutableDictionary dictionary];
    __weak ADIFConsoleToolbar *me = self;
    // After the change that posted it has taken (a window closes after its notification).
    ui::observe(ADIFPanelShownNotification, nil, self, ^(NSNotification *) {
        dispatch_async(dispatch_get_main_queue(), ^{ [me followPanels]; });
    });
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
    if (console) {  // the panel buttons at the window's middle (13.0's set; 10.14's single identifier before, deprecated since)
        if (@available(macOS 13.0, *)) toolbar.centeredItemIdentifiers = [NSSet setWithObject:kPanels];
        else toolbar.centeredItemIdentifier = kPanels;
    }
    return _toolbars[identifier] = toolbar;
}

#pragma mark - The panel buttons

// The panel buttons: a segment each (selectAny: any number lit), each lit while its panel shows: lit from panels::shown, read again when a
// panel shows or hides (ADIFPanelShownNotification) and whenever the toolbar validates its items, never from a state of their own; a
// click is the Panels menu's command, panels::toggle.
- (void)followPanels {
    ADIF_ASSERT_MAIN("the console's panel buttons followed the panels");
    std::vector<const panels::Spec *> list = buttoned();
    for (NSInteger i = 0; i < (NSInteger)list.size() && i < (NSInteger)_panelButtons.subitems.count; ++i) {
        bool on = panels::shown(list[(size_t)i]->id);
        if ([_panelButtons isSelectedAtIndex:i] != on) [_panelButtons setSelected:on atIndex:i];
    }
}

// As the toolbar validates its items (at a window update): a button validates by the group's action, its target this (AppKit's
// NSToolbarItemGroup.h: "Subitems will inherit the group's action ... and will validate based on that action"); a class of the
// group's own would be no use, as its constructor makes a plain NSToolbarItemGroup (macOS 27.2). Every button from the panels again,
// and each one enabled.
- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
    if (item == _panelButtons || [_panelButtons.subitems containsObject:item]) [self followPanels];
    return YES;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    if (![toolbar.identifier isEqualToString:kToolbar]) return @[ ADIFViewSwitcherItem ];
    // The Operating view's: the switcher, the layout menu and the operating styles leading, the panel buttons in the middle; nothing
    // trailing. Four groups, each one kind of choice.
    return @[ ADIFViewSwitcherItem, kLayout, NSToolbarFlexibleSpaceItemIdentifier, kStyles, NSToolbarFlexibleSpaceItemIdentifier, kPanels ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)flag {
    ADIF_ASSERT_MAIN("the console's toolbar made an item");
    if ([identifier isEqualToString:ADIFViewSwitcherItem]) return [ADIFViewSwitcher newItem];
    if ([identifier isEqualToString:kLayout]) return [self layoutItem];
    if ([identifier isEqualToString:kPanels]) return [self panelButtons];
    if ([identifier isEqualToString:kStyles]) return console::stylesItem(identifier);  // the Map's (the shell gives it)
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

// The panel buttons: the first to go into the overflow menu, where their form lists them as the Panels menu does (Show or Hide each).
- (NSToolbarItem *)panelButtons {
    if (_panelButtons) return _panelButtons;
    std::vector<const panels::Spec *> list = buttoned();
    NSMutableArray<NSImage *> *images = [NSMutableArray array];
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    for (const panels::Spec *s : list) {
        [images addObject:symbolOf(s)];
        [labels addObject:T(s->title)];
    }
    _panelButtons = [NSToolbarItemGroup groupWithItemIdentifier:kPanels images:images selectionMode:NSToolbarItemGroupSelectionModeSelectAny
                                                         labels:labels target:self action:@selector(panelClicked:)];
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
    _panelButtons.subitems = buttons;
    _panelButtons.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    _panelButtons.visibilityPriority = NSToolbarItemVisibilityPriorityLow;
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:T(@"Panels") action:nil keyEquivalent:@""];
    form.identifier = kPanels;
    form.submenu = panels::menu(list, @"console.toolbar.panels.");
    _panelButtons.menuFormRepresentation = form;
    [self retitle];
    [self followPanels];
    return _panelButtons;
}

// A button clicked: AppKit has turned it on or off and sends the group's action, the group its sender, its selectedIndex the button
// clicked (on or off; macOS 27.2). The Panels menu's command shows or hides that panel; then every button from the panels again (a
// panel that didn't open stays off). Were the index to name a button that still says what its panel does, the clicked one is the
// button that no longer does.
- (void)panelClicked:(id)sender {
    ADIF_ASSERT_MAIN("a console panel button clicked");
    std::vector<const panels::Spec *> list = buttoned();
    const NSInteger count = std::min((NSInteger)list.size(), (NSInteger)_panelButtons.subitems.count);
    auto turned = [&](NSInteger i) { return i >= 0 && i < count && [_panelButtons isSelectedAtIndex:i] != panels::shown(list[(size_t)i]->id); };
    NSInteger clicked = sender == _panelButtons ? _panelButtons.selectedIndex : -1;
    for (NSInteger i = 0; !turned(clicked) && i < count; ++i)
        if (turned(i)) clicked = i;
    if (turned(clicked)) panels::toggle(list[(size_t)clicked]->id);
    [self followPanels];
}

- (void)retitle {
    std::vector<const panels::Spec *> list = buttoned();
    _panelButtons.label = T(@"Panels");
    _panelButtons.paletteLabel = _panelButtons.label;
    _panelButtons.menuFormRepresentation.title = _panelButtons.label;
    _panelButtons.menuFormRepresentation.submenu.title = _panelButtons.label;
    for (NSUInteger i = 0; i < list.size() && i < _panelButtons.subitems.count; ++i) {
        NSToolbarItem *button = _panelButtons.subitems[i];
        button.label = T(list[i]->title);
        button.paletteLabel = button.label;
        button.toolTip = T(list[i]->tip);
        button.image = symbolOf(list[i]);
    }
    [self showLayout:_layoutName tip:_layoutTip];
    if (NSToolbarItem *styles = console::stylesItem(kStyles)) {
        styles.label = T(@"Operating Style");
        styles.paletteLabel = styles.label;
        styles.menuFormRepresentation.title = styles.label;
    }
}

@end
