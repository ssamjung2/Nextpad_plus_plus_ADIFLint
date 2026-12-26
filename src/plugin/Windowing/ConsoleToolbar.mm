// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window's toolbars: see ConsoleToolbar.h. Its parts: the layout menu, the toolbars, the panel buttons, the activator's
// controls, the running contest's menu, and the delegate that makes them (AppKit's facts as read in Apple's documentation and the
// macOS 27.2 SDK's headers, 2026-12-01).
#import "Windowing/ConsoleToolbar.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Services/CurrentQso.h"
#import "Services/Hunt.h"
#import "Services/RunningContest.h"
#import "UI/Controls.h"
#import "UI/Night.h"
#import "Windowing/Console.h"
#import "Windowing/ConsoleFrame.h"
#import "Windowing/Panels.h"
#import "Windowing/ViewSwitcher.h"
#include "adif_enrich.h"
#include "adif_hunt.h"
#include "adif_layout.h"

#include <algorithm>
#include <cmath>
#include <cstring>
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
NSToolbarItemIdentifier const kContest = @"console.toolbar.contest";  // the Operating and Activation views', while a contest runs
NSToolbarItemIdentifier const kOperatingMode = @"console.toolbar.mode";          // the Operating view's mode toggle
NSToolbarItemIdentifier const kOperatingSwitches = @"console.toolbar.switches";  // and its Offline and Night

// The mode toggle's four: three in adif::modeGroup's order (0 CW, 1 phone, 2 data), then All (the hunt's every mode); each its name,
// its item's id after its toolbar's prefix (activation.toolbar.mode., console.toolbar.mode.), and its tooltip.
struct ModeSegment {
    NSString *name, *ident, *tip;
};
const ModeSegment kModes[] = {
    {N(@"CW"), @"cw", N(@"CW: New QSO's mode")},
    {N(@"Phone"), @"phone", N(@"Phone: New QSO's mode SSB, or the phone mode of the last phone QSO in the log")},
    {N(@"Data"), @"data", N(@"Data: New QSO's mode FT8, or the data mode of the last data QSO in the log")},
    {N(@"All"), @"all", N(@"All: the Spots panel lists every mode; New QSO's mode stays as it is")},
};
constexpr NSInteger kModeAll = 3;  // the segment after the three groups

// The panels with a button in a toolbar (the panel table's toolbar flag), in the table's order, the Panels menu's: the Operating
// view's without the Static Map (its place is the Activation view, the Panels menu and the layouts).
std::vector<const panels::Spec *> buttoned(NSToolbarIdentifier toolbar) {
    std::vector<const panels::Spec *> out;
    const bool operating = [toolbar isEqualToString:kToolbar];
    for (const panels::Spec &s : panels::all())
        if (s.toolbar && !(operating && !std::strcmp(s.id, adif::layout::kStaticMap))) out.push_back(&s);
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

@interface ADIFConsoleToolbar () <NSToolbarDelegate, NSToolbarItemValidation, NSDraggingSource>
@end

@implementation ADIFConsoleToolbar {
    NSMutableDictionary<NSToolbarIdentifier, NSToolbar *> *_toolbars;
    NSMenu *_layouts;
    ADIFConsoleLayoutItem *_layoutItem;
    // The panel buttons of each toolbar that has them, by its identifier: an item is in one toolbar only.
    NSMutableDictionary<NSToolbarIdentifier, NSToolbarItemGroup *> *_panelButtons;
    NSMutableDictionary<NSToolbarIdentifier, NSMenuToolbarItem *> *_contests;  // each toolbar's Contest menu, as the panel buttons
    // The mode toggle and Offline and Night of each toolbar that has them (the Activation and Operating views'), by its identifier.
    NSMutableDictionary<NSToolbarIdentifier, NSToolbarItemGroup *> *_modes, *_switches;
    NSToolbarItemGroup *_parkToPark;  // the Activation view's Park-to-Park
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
    _contests = [NSMutableDictionary dictionary];
    _modes = [NSMutableDictionary dictionary];
    _switches = [NSMutableDictionary dictionary];
    __weak ADIFConsoleToolbar *me = self;
    // After the change that posted it has taken (a window closes after its notification).
    ui::observe(ADIFPanelShownNotification, nil, self, ^(NSNotification *) {
        dispatch_async(dispatch_get_main_queue(), ^{ [me followPanels]; });
    });
    ui::observe(ADIFCurrentQsoChangedNotification, nil, self, ^(NSNotification *) { [me followMode]; });
    settings::observe({&settings::offline.spec, &settings::nightMode.spec}, self, ^(NSNotification *) { [me followSwitches]; });
    ui::observe(ADIFHuntChangedNotification, nil, self, ^(NSNotification *) {
        [me followParkToPark];
        [me followMode];  // the hunt's every mode lights All
    });
    settings::observe({&settings::contestActive.spec, &settings::contestPreset.spec, &settings::contestSent.spec,
                       &settings::contestDef.spec, &settings::contestId.spec, &settings::contestParty.spec},
                      self, ^(NSNotification *) { [me followContest]; });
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
    for (NSToolbarIdentifier toolbar in _panelButtons) {
        NSToolbarItemGroup *group = _panelButtons[toolbar];
        std::vector<const panels::Spec *> list = buttoned(toolbar);
        for (NSInteger i = 0; i < (NSInteger)list.size() && i < (NSInteger)group.subitems.count; ++i) {
            bool on = panels::shown(list[(size_t)i]->id);
            if ([group isSelectedAtIndex:i] != on) [group setSelected:on atIndex:i];
        }
    }
}

// The group an item is, or is a button of; nil for any other.
- (NSToolbarItemGroup *)groupOf:(NSToolbarItem *)item {
    NSMutableArray *groups = [_panelButtons.allValues mutableCopy];
    [groups addObjectsFromArray:_modes.allValues];
    [groups addObjectsFromArray:_switches.allValues];
    if (_parkToPark) [groups addObject:_parkToPark];
    for (NSToolbarItemGroup *g in groups)
        if ([g isKindOfClass:NSToolbarItemGroup.class] && (item == g || [g.subitems containsObject:item])) return g;
    return nil;
}

// As the toolbar validates its items (at a window update): a button validates by the group's action, its target this (AppKit's
// NSToolbarItemGroup.h: "Subitems will inherit the group's action ... and will validate based on that action"); a class of the
// group's own would be no use, as its constructor makes a plain NSToolbarItemGroup (macOS 27.2). Every button from what it shows
// again; each enabled, but Spot Myself when it can't spot and Park-to-Park outside an activation.
- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
    NSToolbarItemGroup *group = [self groupOf:item];
    const console::ActivationCalls &calls = console::activationCalls();
    if ([_modes.allValues containsObject:group]) return [self followMode], YES;  // it sets the hunt's mode even with no QSO in hand
    if ([_switches.allValues containsObject:group]) return [self followSwitches], YES;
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
    // A running contest's menu goes before the space in both (followContest adds and takes it as one starts and ends).
    NSArray<NSToolbarItemIdentifier> *contest = runningcontest::setup().preset != adif::ContestPreset::None ? @[ kContest ] : @[];
    if ([toolbar.identifier isEqualToString:kActivationToolbar])
        return [[@[ ADIFViewSwitcherItem, kMode, kSpotMyself, kParkToPark ] arrayByAddingObjectsFromArray:contest]
            arrayByAddingObjectsFromArray:@[ NSToolbarFlexibleSpaceItemIdentifier, kSwitches, kPanels ]];
    if (![toolbar.identifier isEqualToString:kToolbar]) return @[ ADIFViewSwitcherItem ];
    // The Operating view's: the switcher, the layout menu and the mode leading; Offline and Night, then the panel buttons, at the
    // trailing edge.
    return [[@[ ADIFViewSwitcherItem, kLayout, kOperatingMode ] arrayByAddingObjectsFromArray:contest]
        arrayByAddingObjectsFromArray:@[ NSToolbarFlexibleSpaceItemIdentifier, kOperatingSwitches, kPanels ]];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    NSArray<NSToolbarItemIdentifier> *items = [self toolbarDefaultItemIdentifiers:toolbar];
    const bool views = [toolbar.identifier isEqualToString:kActivationToolbar] || [toolbar.identifier isEqualToString:kToolbar];
    return views && ![items containsObject:kContest] ? [items arrayByAddingObject:kContest] : items;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)flag {
    ADIF_ASSERT_MAIN("the console's toolbar made an item");
    if ([identifier isEqualToString:ADIFViewSwitcherItem]) return [ADIFViewSwitcher newItem];
    if ([identifier isEqualToString:kLayout]) return [self layoutItem];
    if ([identifier isEqualToString:kPanels]) return [self panelButtonsFor:toolbar.identifier];
    if ([identifier isEqualToString:kMode] || [identifier isEqualToString:kOperatingMode]) return [self modeItemFor:toolbar.identifier];
    if ([identifier isEqualToString:kSpotMyself]) return [self spotMyselfItem];
    if ([identifier isEqualToString:kSwitches] || [identifier isEqualToString:kOperatingSwitches])
        return [self switchesItemFor:toolbar.identifier];
    if ([identifier isEqualToString:kParkToPark]) return [self parkToParkItem];
    if ([identifier isEqualToString:kContest]) return [self contestItemFor:toolbar.identifier];
    return nil;
}

#pragma mark - Placing a panel by its button

// The panel buttons' group of the window's toolbar and the segment under a press in it: AppKit draws a group as a segmented control
// (in the toolbar's own views), the subitems its segments in order, of equal width. Found by its toolbar (the window's, one of those
// with panel buttons) and its segments (as many as the group's subitems, more than the mode's or the switches').
- (NSString *)panelAt:(NSEvent *)event control:(NSView *__autoreleasing *)control {
    NSWindow *w = event.window;
    NSToolbarItemGroup *group = w.toolbar ? _panelButtons[w.toolbar.identifier] : nil;
    NSView *root = w.contentView.superview;
    if (!group || group.subitems.count <= std::size(kModes) || !root || w.toolbar.customizationPaletteIsRunning) return nil;
    NSView *hit = [root hitTest:[root.superview ?: root convertPoint:event.locationInWindow fromView:nil]];
    while (hit && ![hit isKindOfClass:NSSegmentedControl.class]) hit = hit.superview;
    NSSegmentedControl *seg = (NSSegmentedControl *)hit;
    if (!seg || seg.segmentCount != (NSInteger)group.subitems.count || [seg isDescendantOf:w.contentView]) return nil;
    const CGFloat x = [seg convertPoint:event.locationInWindow fromView:nil].x;
    const NSInteger at = (NSInteger)std::floor(x / std::max<CGFloat>(NSWidth(seg.bounds), 1) * (CGFloat)seg.segmentCount);
    std::vector<const panels::Spec *> list = buttoned(w.toolbar.identifier);
    if (at < 0 || at >= (NSInteger)list.size()) return nil;
    if (control) *control = seg;
    return @(list[(size_t)at]->id);
}

- (NSMenu *)menuForPanel:(NSString *)panel {
    const panels::Spec *spec = panels::find(panel.UTF8String);
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    if (!spec) return menu;
    NSString *name = T(spec->title);
    NSMenuItem *show = [menu addItemWithTitle:TF(panels::shown(spec->id) ? @"Hide {panel}" : @"Show {panel}", @{@"panel" : name})
                                       action:nil
                                keyEquivalent:@""];
    show.identifier = [@"console.toolbar.menu.show." stringByAppendingString:panel];
    ADIFBlockMenuItem(show, ^{ panels::toggle(panel.UTF8String); });
    show.enabled = !console::keeps(spec->id);
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *place = [menu addItemWithTitle:T(@"Place") action:nil keyEquivalent:@""];
    place.identifier = [@"console.toolbar.menu.place." stringByAppendingString:panel];
    place.submenu = console::placeMenu(spec->id);
    return menu;
}

// The panel carried, its button's symbol under the pointer; Escape cancels (AppKit's), a drop on a frame places it there.
- (void)dragPanel:(NSString *)panel from:(NSView *)control event:(NSEvent *)event {
    const panels::Spec *spec = panels::find(panel.UTF8String);
    if (!spec) return;
    NSPasteboardItem *carried = [[NSPasteboardItem alloc] init];
    [carried setString:panel forType:ADIFPanelPasteboardType];
    NSDraggingItem *drag = [[NSDraggingItem alloc] initWithPasteboardWriter:carried];
    NSImage *image = [NSImage imageWithSystemSymbolName:spec->symbol accessibilityDescription:T(spec->title)];
    const NSPoint at = [control convertPoint:event.locationInWindow fromView:nil];
    const NSSize size = image ? NSMakeSize(std::max<CGFloat>(image.size.width, 16) * 1.5, std::max<CGFloat>(image.size.height, 16) * 1.5)
                              : NSMakeSize(24, 24);
    [drag setDraggingFrame:NSMakeRect(at.x - size.width / 2, at.y - size.height / 2, size.width, size.height) contents:image];
    [control beginDraggingSessionWithItems:@[ drag ] event:event source:self];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationMove : NSDragOperationNone;
}

#pragma mark - The running contest

// A running contest (Services/RunningContest), shown in the Operating and Activation toolbars while one runs, where its effects are
// (New QSO's contest rows, Spot Myself asking first): a menu naming it, with End Contest and Contest… (its setup).
- (NSMenuToolbarItem *)contestItemFor:(NSToolbarIdentifier)toolbar {
    if (NSMenuToolbarItem *made = _contests[toolbar]) return made;
    NSMenuToolbarItem *item = [[NSMenuToolbarItem alloc] initWithItemIdentifier:kContest];
    item.image = [NSImage imageWithSystemSymbolName:@"flag.checkered" accessibilityDescription:nil];
    item.menu = [[NSMenu alloc] init];
    item.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
    _contests[toolbar] = item;
    [self retitleContest:item];
    return item;
}

- (void)retitleContest:(NSMenuToolbarItem *)item {
    NSString *name = ADIFString(runningcontest::label());
    item.label = T(@"Contest");
    item.paletteLabel = item.label;
    item.toolTip = TF(@"Contest running: {name}. End it here, or set it up in Contest…", @{@"name" : name});
    [item.menu removeAllItems];
    [item.menu addItemWithTitle:name action:nil keyEquivalent:@""];  // no action: shown, not chosen
    [item.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *end = [item.menu addItemWithTitle:T(@"End Contest") action:@selector(endContest:) keyEquivalent:@""];
    end.target = self;
    end.identifier = @"console.toolbar.contest.end";
    NSMenuItem *open = [item.menu addItemWithTitle:T(@"Contest…") action:@selector(openContest:) keyEquivalent:@""];
    open.target = self;
    open.identifier = @"console.toolbar.contest.open";
}

// As a contest starts, changes or ends: each view's toolbar gains, renames or loses its Contest menu, before the space.
- (void)followContest {
    ADIF_ASSERT_MAIN("the console's toolbars followed the running contest");
    const bool running = runningcontest::setup().preset != adif::ContestPreset::None;
    for (NSToolbar *toolbar in _toolbars.objectEnumerator) {
        if (![toolbar.identifier isEqualToString:kActivationToolbar] && ![toolbar.identifier isEqualToString:kToolbar]) continue;
        NSInteger at = NSNotFound, space = (NSInteger)toolbar.items.count;
        for (NSInteger i = 0; i < (NSInteger)toolbar.items.count; ++i) {
            NSToolbarItemIdentifier ident = toolbar.items[(NSUInteger)i].itemIdentifier;
            if ([ident isEqualToString:kContest]) at = i;
            if ([ident isEqualToString:NSToolbarFlexibleSpaceItemIdentifier] && space == (NSInteger)toolbar.items.count) space = i;
        }
        if (running && at == NSNotFound) [toolbar insertItemWithItemIdentifier:kContest atIndex:space];
        else if (!running && at != NSNotFound) [toolbar removeItemAtIndex:at];
    }
    for (NSMenuToolbarItem *item in _contests.objectEnumerator) [self retitleContest:item];
}

- (void)endContest:(id)sender {
    runningcontest::end();
}

- (void)openContest:(id)sender {
    adifhost::openContest();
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
    std::vector<const panels::Spec *> list = buttoned(toolbar);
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

// The mode toggle: All lit while the hunt keeps every mode, else the group New QSO's MODE is in (the hunt's group while New QSO has
// no mode). A group's click sets New QSO's mode and the hunt's (console::activationCalls); All sets only the hunt's. The Activation
// view's and the Operating view's are each their own (an item is in one toolbar only), the same in all else.
- (NSToolbarItem *)modeItemFor:(NSToolbarIdentifier)toolbar {
    if (NSToolbarItemGroup *made = _modes[toolbar]) return made;
    const bool operating = [toolbar isEqualToString:kToolbar];
    NSString *prefix = operating ? @"console.toolbar.mode." : @"activation.toolbar.mode.";
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (const ModeSegment &m : kModes) [names addObject:T(m.name)];
    NSToolbarItemGroup *mode = [NSToolbarItemGroup groupWithItemIdentifier:operating ? kOperatingMode : kMode titles:names
                                                             selectionMode:NSToolbarItemGroupSelectionModeSelectOne labels:names
                                                                    target:self action:@selector(modeClicked:)];
    NSMutableArray<NSToolbarItem *> *items = [NSMutableArray array];
    for (const ModeSegment &m : kModes) {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:[prefix stringByAppendingString:m.ident]];
        item.title = T(m.name);
        item.label = item.title;
        [items addObject:item];
    }
    mode.subitems = items;
    mode.selectionMode = NSToolbarItemGroupSelectionModeSelectOne;
    mode.visibilityPriority = operating ? NSToolbarItemVisibilityPriorityStandard : NSToolbarItemVisibilityPriorityHigh;
    _modes[toolbar] = mode;
    [self retitle];
    [self followMode];
    return mode;
}

- (void)followMode {
    std::string mode;
    for (const auto &f : currentqso::fields())
        if (f.first == "MODE") mode = f.second;
    const int hunted = hunt::modeGroup();
    const NSInteger group = hunted < 0 ? kModeAll : mode.empty() ? hunted : adif::modeGroup(mode);
    for (NSToolbarItemGroup *toggle in _modes.objectEnumerator)
        if (toggle.selectedIndex != group) toggle.selectedIndex = group;
}

- (void)modeClicked:(id)sender {
    ADIF_ASSERT_MAIN("a view's mode toggle clicked");
    NSToolbarItemGroup *toggle = [self groupOf:sender];
    const NSInteger chosen = toggle.selectedIndex;
    if (toggle && console::activationCalls().setModeGroup && chosen >= 0 && chosen < (NSInteger)std::size(kModes))
        console::activationCalls().setModeGroup(chosen == kModeAll ? -1 : (int)chosen);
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
    NSWindow *clicked = nil;  // the window whose toolbar it is: a question goes on it
    for (NSWindow *w in NSApp.windows)
        if (w.toolbar && w.toolbar == _spotMyself.toolbar) clicked = w;
    if (console::activationCalls().spotMyself) console::activationCalls().spotMyself(clicked);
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
// command does. The Activation view's and the Operating view's are each their own.
- (NSToolbarItem *)switchesItemFor:(NSToolbarIdentifier)toolbar {
    if (NSToolbarItemGroup *made = _switches[toolbar]) return made;
    const bool operating = [toolbar isEqualToString:kToolbar];
    NSArray<NSImage *> *images = @[
        [NSImage imageWithSystemSymbolName:@"wifi.slash" accessibilityDescription:nil],
        [NSImage imageWithSystemSymbolName:@"moon.stars" accessibilityDescription:nil]
    ];
    NSArray<NSString *> *labels = @[ T(@"Offline"), T(@"Night") ];
    NSToolbarItemGroup *switches = [NSToolbarItemGroup groupWithItemIdentifier:operating ? kOperatingSwitches : kSwitches images:images
                                                                 selectionMode:NSToolbarItemGroupSelectionModeSelectAny labels:labels
                                                                        target:self action:@selector(switchClicked:)];
    NSMutableArray<NSToolbarItem *> *items = [NSMutableArray array];
    NSString *prefix = operating ? @"console.toolbar." : @"activation.toolbar.";
    for (NSString *name in @[ @"offline", @"night" ]) {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:[prefix stringByAppendingString:name]];
        item.image = images[items.count];
        item.label = labels[items.count];
        [items addObject:item];
    }
    switches.subitems = items;
    switches.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    switches.controlRepresentation = NSToolbarItemGroupControlRepresentationExpanded;  // as the panel buttons: never a blank capsule
    _switches[toolbar] = switches;
    [self retitle];
    [self followSwitches];
    return switches;
}

- (void)followSwitches {
    const BOOL on[] = {ADIFOffline(), ADIFNightMode()};
    for (NSToolbarItemGroup *switches in _switches.objectEnumerator)
        for (NSInteger i = 0; i < 2 && i < (NSInteger)switches.subitems.count; ++i)
            if ([switches isSelectedAtIndex:i] != on[i]) [switches setSelected:on[i] atIndex:i];
}

// The one clicked is the one that no longer says what its switch is.
- (void)switchClicked:(id)sender {
    ADIF_ASSERT_MAIN("a view's Offline or Night clicked");
    NSToolbarItemGroup *switches = [self groupOf:sender];
    if (!switches) return;
    if ([switches isSelectedAtIndex:0] != ADIFOffline()) ADIFSetOffline(!ADIFOffline());
    else if ([switches isSelectedAtIndex:1] != ADIFNightMode()) ADIFSetNightMode(!ADIFNightMode());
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
    std::vector<const panels::Spec *> list = buttoned([_panelButtons allKeysForObject:group].firstObject);
    const NSInteger count = std::min((NSInteger)list.size(), (NSInteger)group.subitems.count);
    auto turned = [&](NSInteger i) { return i >= 0 && i < count && [group isSelectedAtIndex:i] != panels::shown(list[(size_t)i]->id); };
    NSInteger clicked = sender == group ? group.selectedIndex : -1;
    for (NSInteger i = 0; !turned(clicked) && i < count; ++i)
        if (turned(i)) clicked = i;
    if (turned(clicked)) panels::toggle(list[(size_t)clicked]->id);
    [self followPanels];
}

- (void)retitle {
    for (NSToolbarIdentifier toolbar in _panelButtons) {
        NSToolbarItemGroup *group = _panelButtons[toolbar];
        std::vector<const panels::Spec *> list = buttoned(toolbar);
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
    for (NSToolbarItemGroup *mode in _modes.objectEnumerator) {
        mode.label = T(@"Mode");
        mode.paletteLabel = mode.label;
        for (NSUInteger i = 0; i < std::size(kModes) && i < mode.subitems.count; ++i) {
            NSToolbarItem *item = mode.subitems[i];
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
    for (NSToolbarItemGroup *switches in _switches.objectEnumerator) {
        switches.label = T(@"Offline and Night");
        switches.paletteLabel = switches.label;
        NSString *const names[] = {T(@"Offline"), T(@"Night")};
        NSString *const tips[] = {T(@"Offline Mode: nothing fetched or sent, for when there is no signal (on while lit)"),
                                  T(@"Night Mode: red, for your night vision (on while lit)")};
        for (NSUInteger i = 0; i < 2 && i < switches.subitems.count; ++i) {
            switches.subitems[i].label = names[i];
            switches.subitems[i].toolTip = tips[i];
            switches.subitems[i].image.accessibilityDescription = names[i];
        }
    }
}

@end
