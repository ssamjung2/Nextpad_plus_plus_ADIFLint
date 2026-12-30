// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's toolbar: one table of its items in one order, the person's, shown where the Map is: its own window's NSToolbar, the World
// Map view's after the view switcher, or a row at the top of a console frame; the controls the header's (MapHeader.mm), moved as the
// Map moves. Parts: the item table, likenesses, ADIFMapToolbar, the root view, the frame's row, placing, Find (MapInternal.h).
//
// Hosting:      the Map's root view (MapWindow.mm), which says when it moves (ADIFMapRootView); placeNow says where it then is.
// Identifiers:  map.window.toolbar, map.view.toolbar; the items their controls' (map.sidebar.toggle, map.workflow, map.solar, ...;
//               the display items map.display.*, and map.filterbar, whose control is map.frame.filters) and map.more, its items
//               map.toolbar.*, map.display.open, map.more.panels(.<panel id>), map.help; map.frame.bar.
// Stored:       the arrangement, by AppKit, in the host's defaults ("NSToolbar Configuration map.window.toolbar"), not ADIFLint.ini.
// See:          HIG Toolbars; AppKit's NSToolbar headers (macOS 27.2 SDK, read 2026-12-08); docs/design/WINDOWING_ARCHITECTURE.md 10.1, 10.2.

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Night.h"
#import "UI/Theme.h"
#import "Windowing/Console.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/ViewSwitcher.h"
#include "adif_layout.h"

#include <algorithm>
#include <optional>
#include <vector>

using namespace adifhost;

namespace map {
namespace {

#pragma mark - The item table

enum class Group { leading, trailing };

// An item of the Map's toolbar: its identifier (its control's, which the harness and VoiceOver know; Filter Bar's control is the frame
// row's Filters, map.frame.filters), its name (English, translated where it shows: the overflow menu, More, VoiceOver), its group,
// how long it stays as the window narrows (AppKit: the lowest goes into the overflow menu first; above High and below User, "always
// remain visible" where it can), and whether it is only offered (Customize Toolbar's, not in the default set: the display items).
struct Item {
    NSString *ident;
    NSString *label;
    Group group;
    NSToolbarItemVisibilityPriority priority;
    bool offered = false;
};

NSString *const kSidebar = @"map.sidebar.toggle", *const kWorkflow = @"map.workflow", *const kSolar = @"map.solar",
                *const kBell = @"map.bell", *const kFind = @"map.find", *const kList = @"map.list.toggle",
                *const kSelected = @"map.selected.toggle", *const kMore = @"map.more", *const kFilterBar = @"map.filterbar",
                *const kMode = @"map.mode", *const kOffline = @"map.offline", *const kNight = @"map.night";

// In the order they show. Narrowed, the selected panel's and the list's buttons go first, then Night and Offline, Find, Mode and
// the workflows; space weather and the bell last (they need to stay in sight), in the window's toolbar and the frame's row alike;
// the sidebar's button and More stay. Mode, Offline and Night (bv-20) are the World Map view's and its own window's: a frame's row
// leaves them to its view's toolbar, which has them.
const Item kItems[] = {
    {kSidebar, N(@"Sidebar"), Group::leading, NSToolbarItemVisibilityPriorityUser},
    {kWorkflow, N(@"Workflow"), Group::leading, NSToolbarItemVisibilityPriorityHigh + 40},
    {kMode, N(@"Mode"), Group::leading, NSToolbarItemVisibilityPriorityHigh + 35},
    {kSolar, N(@"Space weather"), Group::trailing, NSToolbarItemVisibilityPriorityHigh + 50},
    {kBell, N(@"Watch list alerts"), Group::trailing, NSToolbarItemVisibilityPriorityHigh + 60},
    {kFind, N(@"Search"), Group::trailing, NSToolbarItemVisibilityPriorityHigh + 30},
    {kOffline, N(@"Offline"), Group::trailing, NSToolbarItemVisibilityPriorityStandard + 25},
    {kNight, N(@"Night"), Group::trailing, NSToolbarItemVisibilityPriorityStandard + 20},
    {kList, N(@"List"), Group::trailing, NSToolbarItemVisibilityPriorityStandard + 10},
    {kSelected, N(@"Selected"), Group::trailing, NSToolbarItemVisibilityPriorityStandard},
    {kMore, N(@"More"), Group::trailing, NSToolbarItemVisibilityPriorityUser},
    // The display items (bv-18), off at first (HIG Toolbars: about three groups; people add what they use); the first let go.
    {@"map.display.projection", N(@"Projection"), Group::trailing, NSToolbarItemVisibilityPriorityLow + 40, true},
    {@"map.display.labels", N(@"Labels"), Group::trailing, NSToolbarItemVisibilityPriorityLow + 30, true},
    {@"map.display.layers", N(@"Layers"), Group::trailing, NSToolbarItemVisibilityPriorityLow + 50, true},
    {@"map.display.legend", N(@"Legend"), Group::trailing, NSToolbarItemVisibilityPriorityLow + 20, true},
    {kFilterBar, N(@"Filter Bar"), Group::trailing, NSToolbarItemVisibilityPriorityLow + 60, true},
    {@"map.display.region", N(@"Region"), Group::trailing, NSToolbarItemVisibilityPriorityLow + 10, true},
    {@"map.display.heatmap", N(@"Heat Map"), Group::trailing, NSToolbarItemVisibilityPriorityLow, true},
};

const Item *tableEntry(NSString *ident) {
    for (const Item &i : kItems)
        if ([i.ident isEqualToString:ident]) return &i;
    return nullptr;
}

NSButton *filtersButton = nil;  // the frame row's Filters (n), map.frame.filters: shows or hides the filter bar; Filter Bar's control

// The control an item shows (the header's, made before the toolbar; a display item's, made as asked for).
NSView *controlOf(NSString *ident) {
    if ([ident isEqualToString:kSidebar]) return mw.paneToggle[0];
    if ([ident isEqualToString:kList]) return mw.paneToggle[1];
    if ([ident isEqualToString:kSelected]) return mw.paneToggle[2];
    if ([ident isEqualToString:kWorkflow]) return mw.workflow;
    if ([ident isEqualToString:kSolar]) return mw.solarTile;
    if ([ident isEqualToString:kBell]) return mw.bell;
    if ([ident isEqualToString:kFind]) return mw.findField;
    if ([ident isEqualToString:kFilterBar]) return filtersButton;
    if ([ident isEqualToString:kMode]) return mw.modeToggle;
    if ([ident isEqualToString:kOffline]) return mw.offlineButton;
    if ([ident isEqualToString:kNight]) return mw.nightButton;
    return displayControl(ident);
}

// Items that joined the default set after an arrangement could be kept (bv-20's Mode, Offline and Night): put once into one AppKit
// kept from before, after the item they follow in the default set where the arrangement has it, and named in mapToolbarAdded so that
// one taken out later stays out.
NSString *const kAddedLater[] = {kMode, kOffline, kNight};
void addLaterItems(NSToolbar *t) {
    std::vector<std::string> added = settings::mapToolbarAdded.items();
    const size_t was = added.size();
    for (NSString *ident : kAddedLater) {
        if (std::find(added.begin(), added.end(), ADIFStd(ident)) != added.end()) continue;
        added.push_back(ADIFStd(ident));
        NSArray<NSString *> *ids = [t.items valueForKey:@"itemIdentifier"];
        if ([ids containsObject:ident]) continue;  // the default set, as it first loaded
        NSInteger at = -1;  // after the last item before it in the table that the arrangement has
        for (const Item &i : kItems) {
            if ([i.ident isEqualToString:ident]) break;
            if (NSUInteger k = [ids indexOfObject:i.ident]; k != NSNotFound) at = (NSInteger)k;
        }
        [t insertItemWithItemIdentifier:ident atIndex:at + 1];
    }
    if (added.size() != was) settings::mapToolbarAdded.setItems(added);
}

#pragma mark - Likenesses

// A control's likeness: how it looks, doing nothing, with no identifier (the harness and VoiceOver find the control alone). The
// Customize palette shows these, and a toolbar holds them while the controls are elsewhere (a view has one superview).
NSView *likeness(NSView *v) {
    if ([v isKindOfClass:NSStackView.class]) {
        NSMutableArray<NSView *> *parts = [NSMutableArray array];
        for (NSView *k in ((NSStackView *)v).arrangedSubviews) [parts addObject:likeness(k)];
        NSStackView *copy = [NSStackView stackViewWithViews:parts];
        copy.spacing = ((NSStackView *)v).spacing;
        return copy;
    }
    // A segmented control's with no segment chosen: the palette shows the item, not its state (a chosen segment there loses its
    // label, macOS 27.2).
    if ([v isKindOfClass:NSSegmentedControl.class]) {
        NSSegmentedControl *was = (NSSegmentedControl *)v, *copy = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
        copy.segmentCount = was.segmentCount;
        copy.trackingMode = was.trackingMode;
        copy.controlSize = was.controlSize;
        for (NSInteger s = 0; s < was.segmentCount; ++s) {
            [copy setLabel:[was labelForSegment:s] forSegment:s];
            [copy setImage:[was imageForSegment:s] forSegment:s];
        }
        return copy;
    }
    if ([v isKindOfClass:NSPopUpButton.class]) {
        NSPopUpButton *was = (NSPopUpButton *)v, *copy = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:was.pullsDown];
        copy.bordered = was.bordered;
        NSMenuItem *first = was.itemArray.firstObject;
        [copy addItemWithTitle:first.title ?: @""];
        copy.itemArray.firstObject.image = first.image;
        return copy;
    }
    if ([v isKindOfClass:NSButton.class]) {
        NSButton *was = (NSButton *)v, *copy = [NSButton buttonWithTitle:was.title target:nil action:nil];
        copy.bordered = was.bordered;
        if (was.bordered) copy.bezelStyle = was.bezelStyle;
        copy.controlSize = was.controlSize;
        copy.font = was.font;
        copy.image = was.image;
        copy.imagePosition = was.imagePosition;
        return copy;
    }
    return [[NSView alloc] initWithFrame:NSMakeRect(0, 0, v.fittingSize.width, v.fittingSize.height)];
}

int paneOf(NSString *ident) {
    return [ident isEqualToString:kSidebar] ? 0 : [ident isEqualToString:kList] ? 1 : [ident isEqualToString:kSelected] ? 2 : -1;
}

// A menu popped up where the pointer is: the bell's menu, from an item in the overflow menu or More, whose control
// isn't in a window then.
void popUpHere(NSMenu *menu) { [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil]; }

NSView *anchorView = nil;  // where a popover shows when its control is out of sight (anchorFor)
NSView *rowMore = nil;     // the frame row's More (anchorFor)

bool inSight(NSView *v) { return v.window && !v.hiddenOrHasHiddenAncestor && !NSIsEmptyRect(v.visibleRect); }

}  // namespace

NSView *anchorFor(NSView *control) {
    if (inSight(control)) return control;
    if (inSight(rowMore)) return rowMore;
    return anchorView ?: mw.view;
}

}  // namespace map

using namespace map;

#pragma mark - The delegate

/// The Map's toolbars' and their menus' delegate and target, made once with the window. Main thread only.
@interface ADIFMapToolbar : NSObject <NSToolbarDelegate, NSMenuDelegate, NSMenuItemValidation>
@property(nonatomic, readonly) NSSearchToolbarItem *searchItem;  // Find in the toolbar with the controls, while it has one
@property(nonatomic, strong) NSStackView *bar;                     // the frame's row
@property(nonatomic, strong) NSLayoutConstraint *barClosed;        // its height nothing, in the window
@property(nonatomic, strong) NSLayoutConstraint *barCap;           // its width what the frame shows of the Map (capRow)
@property(nonatomic, strong) NSLayoutConstraint *rootLeast;        // the Map's root as wide as its panes are kept, in a frame
@property(nonatomic, strong) NSPopUpButton *barMore;               // the row's More
@property(nonatomic, readonly) NSToolbar *own;   // its own window's, whose arrangement AppKit keeps
@property(nonatomic, readonly) NSToolbar *view;  // the one window's in the World Map view: the view switcher, then its own's items
@property(nonatomic, readonly) NSToolbar *live;  // the one whose items show the controls, the other's their likenesses; nil in a frame
@property(nonatomic, copy) void (^changed)(void);  // the arrangement changed, both toolbars in it (the row follows, in a frame)
- (void)giveControlsTo:(NSToolbar *)live;
- (NSMenu *)moreMenu:(BOOL)inFrame;
@end

@implementation ADIFMapToolbar {
    NSToolbar *_arranged;  // the one whose items changed last, while alikeSoon is queued
    BOOL _matching;        // match:to: at work: its changes are not the person's
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    // One arrangement, the person's (HIG Toolbars: "consider letting people customize the toolbar"), with Customize Toolbar... in
    // either toolbar's own menu; kept by AppKit in the host's defaults, not ADIFLint.ini; set before its own window has it, which then
    // loads what was kept. Map Display's Reset to Defaults (MapDisplayPage.mm) puts the items back, and AppKit drops them from its
    // defaults. The World Map view's keeps nothing: it is made in that arrangement, and each follows the other's changes (alikeSoon).
    _own = [self toolbarNamed:@"map.window.toolbar" kept:YES];
    _view = [self toolbarNamed:@"map.view.toolbar" kept:NO];
    return self;
}

- (NSToolbar *)toolbarNamed:(NSToolbarIdentifier)identifier kept:(BOOL)kept {
    NSToolbar *t = [[NSToolbar alloc] initWithIdentifier:identifier];
    t.delegate = self;
    t.allowsUserCustomization = YES;
    t.autosavesConfiguration = kept;
    if (@available(macOS 15.0, *)) t.allowsDisplayModeCustomization = NO;
    t.displayMode = NSToolbarDisplayModeIconAndLabel;  // named, as in every view (the owner's choice, 2026-12-27)
    return t;
}

// Two groups, a flexible space between: leading, the sidebar and the workflows; trailing, space weather and the watch list's bell,
// Find, the list and the selected panel, then More. Nothing in it is about operating: the styles are the Operating view's.
// The World Map view's have the view switcher before them; as it first loads, before it has any item, they are its own window's now.
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    NSMutableArray *ids = [NSMutableArray array];
    if (toolbar == _view) {
        [ids addObject:ADIFViewSwitcherItem];
        if (!toolbar.items.count) return [ids arrayByAddingObjectsFromArray:[self arrangementOf:_own]];
    }
    for (Group g : {Group::leading, Group::trailing}) {
        if (g != Group::leading) [ids addObject:NSToolbarFlexibleSpaceItemIdentifier];
        for (const Item &i : kItems)
            if (i.group == g && !i.offered) [ids addObject:i.ident];
    }
    return ids;
}

// Every item of the table (the display items too), and AppKit's space and flexible space; not its separator, deprecated and doing
// nothing since 10.7, nor a tracking separator (NSTrackingSeparatorToolbarItem, macOS 11.0), made to line up with a split view's
// divider, which these items do not follow.
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    NSMutableArray *ids = [NSMutableArray array];
    if (toolbar == _view) [ids addObject:ADIFViewSwitcherItem];
    for (const Item &i : kItems) [ids addObject:i.ident];
    [ids addObjectsFromArray:@[ NSToolbarSpaceItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier ]];
    return ids;
}

// The view switcher stays first, where every view has it: not dragged or taken out, and nothing put before it (13.0; before it, put
// back once the palette's drag is done: match:to:).
- (NSSet<NSToolbarItemIdentifier> *)toolbarImmovableItemIdentifiers:(NSToolbar *)toolbar {
    return toolbar == _view ? [NSSet setWithObject:ADIFViewSwitcherItem] : [NSSet set];
}

- (BOOL)toolbar:(NSToolbar *)toolbar itemIdentifier:(NSToolbarItemIdentifier)ident canBeInsertedAtIndex:(NSInteger)index {
    return toolbar != _view || index != 0;
}

#pragma mark - One arrangement

// A toolbar's items in its order, the view switcher left out: the arrangement.
- (NSArray<NSToolbarItemIdentifier> *)arrangementOf:(NSToolbar *)t {
    NSMutableArray *ids = [[t.items valueForKey:@"itemIdentifier"] mutableCopy];
    [ids removeObject:ADIFViewSwitcherItem];
    return ids;
}

// `to` in the arrangement of `from`, the view switcher first in the World Map view's. Removed and inserted one by one, as every macOS this
// runs on has (NSToolbar's itemIdentifiers setter is 15.0's).
- (void)match:(NSToolbar *)from to:(NSToolbar *)to {
    NSMutableArray *want = [[self arrangementOf:from] mutableCopy];
    if (to == _view) [want insertObject:ADIFViewSwitcherItem atIndex:0];
    if ([[to.items valueForKey:@"itemIdentifier"] isEqualToArray:want]) return;
    _matching = YES;
    while (to.items.count) [to removeItemAtIndex:(NSInteger)to.items.count - 1];
    for (NSToolbarItemIdentifier ident in want) [to insertItemWithItemIdentifier:ident atIndex:(NSInteger)to.items.count];
    _matching = NO;
}

// An item added or removed, by the palette, a drag or Reset to Defaults: the other toolbar in the same arrangement and `changed`,
// once on the next turn of the run loop, after AppKit has the items (a Reset's dozen at once).
- (void)toolbarWillAddItem:(NSNotification *)note {
    [self alikeSoon:note.object];
}

- (void)toolbarDidRemoveItem:(NSNotification *)note {
    [self alikeSoon:note.object];
}

- (void)alikeSoon:(NSToolbar *)arranged {
    if (_matching) return;
    const bool queued = _arranged != nil;
    _arranged = arranged;
    if (queued) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSToolbar *from = self->_arranged;
        self->_arranged = nil;
        if (self->_view.items.count) {  // else not yet shown: it loads in its own window's arrangement
            if (from == self->_view) [self match:from to:self->_own];
            [self match:self->_own to:self->_view];
        }
        if (self.changed) self.changed();
    });
}

#pragma mark - The items

// The controls to one toolbar's items, or to neither (the frame's row has them), after the other's have their likenesses.
- (void)giveControlsTo:(NSToolbar *)live {
    _live = live;
    for (NSToolbar *t in @[ _own, _view ])
        if (t != live) [self liven:NO toolbar:t];
    if (live) [self liven:YES toolbar:live];
}

// The items' views: the controls, or their likenesses; Find's field likewise.
- (void)liven:(BOOL)live toolbar:(NSToolbar *)t {
    for (NSToolbarItem *item in t.items) {
        NSString *ident = item.itemIdentifier;
        if ([ident isEqualToString:kFind] && [item isKindOfClass:NSSearchToolbarItem.class]) {
            NSSearchToolbarItem *search = (NSSearchToolbarItem *)item;
            if (live ? search.searchField != mw.findField : search.searchField == mw.findField)
                search.searchField = live ? mw.findField : [[NSSearchField alloc] initWithFrame:NSZeroRect];
        } else if (NSView *control = tableEntry(ident) ? controlOf(ident) : nil) {
            if (live ? item.view != control : item.view == control) item.view = live ? control : likeness(control);
        }
    }
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)ident willBeInsertedIntoToolbar:(BOOL)flag {
    ADIF_ASSERT_MAIN("the Map's toolbar made an item");
    if ([ident isEqualToString:ADIFViewSwitcherItem]) {
        NSToolbarItem *switcher = [ADIFViewSwitcher newItem];
        if (!flag) switcher.view = likeness(switcher.view);
        return switcher;
    }
    const Item *spec = tableEntry(ident);
    if (!spec) return nil;
    // The control itself only for the toolbar that has the controls; the palette's copies (flag NO) and a toolbar out of sight, a
    // likeness.
    bool live = flag && toolbar == _live;
    NSToolbarItem *item = nil;
    if ([ident isEqualToString:kFind]) {  // AppKit's search item, with the Map's own field (11.0); it shrinks to a button when short
        NSSearchToolbarItem *search = [[NSSearchToolbarItem alloc] initWithItemIdentifier:ident];
        if (live) search.searchField = mw.findField;
        search.preferredWidthForSearchField = 230;
        item = search;
    } else if ([ident isEqualToString:kMore]) {  // More (HIG Toolbars: the rest, in a menu): a pull-down of its own (10.15)
        NSMenuToolbarItem *more = [[NSMenuToolbarItem alloc] initWithItemIdentifier:ident];
        more.image = [NSImage imageWithSystemSymbolName:@"ellipsis.circle" accessibilityDescription:T(spec->label)];
        more.menu = [self moreMenu:NO];
        more.showsIndicator = NO;
        item = more;
    } else {
        item = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
        item.view = live ? controlOf(ident) : likeness(controlOf(ident));
        item.menuFormRepresentation = [self formOf:ident];
    }
    item.label = T(spec->label);
    item.paletteLabel = item.label;
    NSView *control = controlOf(ident);
    if (control.toolTip && ![ident isEqualToString:kFind]) item.toolTip = control.toolTip;
    if ([ident isEqualToString:kMore]) item.toolTip = T(@"More: Save View, Copy Map, Export PNG, Focus Map, Map Display, the panels, Help");
    item.visibilityPriority = spec->priority;
    return item;
}

- (NSSearchToolbarItem *)searchItem {
    for (NSToolbarItem *item in _live.items)
        if ([item isKindOfClass:NSSearchToolbarItem.class]) return (NSSearchToolbarItem *)item;
    return nil;
}

#pragma mark - The menu forms

// An item's form, in the overflow menu and in the row's More: a pane's button its Show or Hide; the workflows a submenu, the Map's
// commands' (MapCommands.mm), the one in force ticked; space weather and the bell, what a click on them shows.
- (NSMenuItem *)formOf:(NSString *)ident {
    if (NSMenuItem *display = displayForm(ident)) return display;
    const Item *spec = tableEntry(ident);
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:T(spec->label) action:@selector(formChosen:) keyEquivalent:@""];
    form.target = self;
    form.identifier = [ident stringByAppendingString:@".form"];
    form.representedObject = ident;
    if ([ident isEqualToString:kWorkflow]) {
        form.action = nil;
        form.submenu = [[NSMenu alloc] initWithTitle:form.title];
        fillWorkflows(form.submenu);
    }
    if ([ident isEqualToString:kMode]) {  // its four, the one in force ticked
        form.action = nil;
        form.submenu = [[NSMenu alloc] initWithTitle:form.title];
        for (NSInteger i = 0; i < mw.modeToggle.segmentCount; ++i) {
            NSMenuItem *m = [form.submenu addItemWithTitle:[mw.modeToggle labelForSegment:i] action:@selector(modeFormChosen:)
                                             keyEquivalent:@""];
            m.target = self;
            m.tag = i;
            m.identifier = [NSString stringWithFormat:@"map.mode.form.%ld", (long)i];
        }
    }
    return form;
}

- (void)modeFormChosen:(NSMenuItem *)item {
    mw.modeToggle.selectedSegment = item.tag;
    [mw.modeToggle sendAction:mw.modeToggle.action to:mw.modeToggle.target];
}

- (void)formChosen:(NSMenuItem *)item {
    NSString *ident = item.representedObject;
    int pane = paneOf(ident);
    if (pane >= 0) return showPane(pane, mw.paneToggle[pane].state != NSControlStateValueOn);
    if ([ident isEqualToString:kSolar]) return showSolarPopover();
    if ([ident isEqualToString:kBell]) return popUpHere(mw.bellMenu);
    if ([ident isEqualToString:kFind]) return beginFind();
    if ([ident isEqualToString:kFilterBar]) return showFilterBar(!filterBarShown());
    if ([ident isEqualToString:kOffline]) return ADIFSetOffline(!ADIFOffline());
    if ([ident isEqualToString:kNight]) return ADIFSetNightMode(!ADIFNightMode());
}

// Each form as the Map is now: a pane's Show or Hide ticked while it shows.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    NSString *ident = item.representedObject;
    int pane = [ident isKindOfClass:NSString.class] ? paneOf(ident) : -1;
    if (pane >= 0) item.state = mw.paneToggle[pane].state;
    if ([ident isEqual:kOffline] || [ident isEqual:kNight]) item.state = ((NSButton *)controlOf(ident)).state;
    if (item.action == @selector(modeFormChosen:)) item.state = mw.modeToggle.selectedSegment == item.tag;
    return YES;
}

#pragma mark - More

// More's menu: the map kept, copied, saved, alone and in a window of its own; Map Display and the panels (in its own window: in a
// frame, the frame's menu has Interactive Map Settings and the console's toolbar the panels); Help. One builder for the window's
// and the row's; its actions the Map's commands (MapCommands.mm), as the menu bar and the frame's menu have them, each with its own
// identifier here.
- (NSMenu *)moreMenu:(BOOL)inFrame {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:T(@"More")];
    menu.delegate = self;
    menu.autoenablesItems = YES;
    if (inFrame) [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];  // a pull-down's first item is its button
    auto add = [&](NSString *ident, NSString *title, void (^run)(void)) {
        NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:T(title) action:nil keyEquivalent:@""];
        i.identifier = ident;
        ADIFBlockMenuItem(i, run);
        [menu addItem:i];
        return i;
    };
    auto command = [&](NSString *command, NSString *ident) { [menu addItem:commandItem(command, ident)]; };
    command(@"map.command.saveview", @"map.toolbar.saveview");
    command(@"map.command.copy", @"map.toolbar.copy");
    command(@"map.command.export", @"map.toolbar.export");
    [menu addItem:NSMenuItem.separatorItem];
    command(@"map.command.focus", @"map.toolbar.focus");
    command(@"map.command.newwindow", @"map.toolbar.newwindow");  // out of the console; dimmed in the Map's own window
    [menu addItem:NSMenuItem.separatorItem];
    if (!inFrame) {
        command(@"map.command.display", @"map.display.open");  // Settings at its Map Display page
        std::vector<const panels::Spec *> buttoned;
        for (const panels::Spec &p : panels::all())
            if (p.toolbar) buttoned.push_back(&p);
        NSMenuItem *panelsItem = [[NSMenuItem alloc] initWithTitle:T(@"Panels") action:nil keyEquivalent:@""];
        panelsItem.identifier = @"map.more.panels";
        panelsItem.submenu = panels::menu(buttoned, @"map.more.panels.");
        [menu addItem:panelsItem];
        [menu addItem:NSMenuItem.separatorItem];
    }
    add(@"map.help", N(@"Interactive Map Help"), ^{  // Offline Mode: why not, in the Map's status line (no alert)
        ADIFOpenURL(ADIFProjectPage(@"docs/USER_GUIDE.md#interactive-map"),
                    ^(NSString *why) { setStatus(ADIFStd(why)); });
    });
    return menu;
}

// More opening: its commands titled and ticked as the Map is now (Focus Map while the map is alone); in the frame's row, what the row
// has no room for, after the rest.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    refreshCommandItems(menu);
    if (menu != self.barMore.menu) return;
    while (menu.itemArray.lastObject.tag == 7) [menu removeItem:menu.itemArray.lastObject];  // the last opening's
    NSArray<NSView *> *out = self.bar.detachedViews;
    if (!out.count) return;
    NSMenuItem *gap = NSMenuItem.separatorItem;
    gap.tag = 7;
    [menu addItem:gap];
    for (const Item &i : kItems) {
        if (![i.ident isEqualToString:kFilterBar] && [out containsObject:controlOf(i.ident)]) {  // Filters: its own form, below
            NSMenuItem *form = [self formOf:i.ident];
            form.tag = 7;
            [menu addItem:form];
        }
        if ([i.ident isEqualToString:kWorkflow] && [out containsObject:filtersButton]) {  // Filters (n), after the workflows as in the row
            NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:filtersButton.title action:nil keyEquivalent:@""];
            form.identifier = @"map.frame.filters.form";
            ADIFBlockMenuItem(form, ^{ showFilterBar(!filterBarShown()); });
            form.tag = 7;
            [menu addItem:form];
        }
    }
}

@end

#pragma mark - The root view

/// The Map's root view: tells the toolbar and the set-up when it has moved, into its own window or a frame of the one window.
@interface ADIFMapRootView : NSView
@end

@implementation ADIFMapRootView
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (!self.window) return;
    map::placeToolbar();
    map::followView();  // the World Map view's set-up, or the Operating view's (Setups.mm)
}
@end

namespace map {
namespace {

ADIFMapToolbar *toolbar = nil;

// Where the Map's controls belong: its own window's toolbar, the one window's in the World Map view, or the row of its frame in the
// Operating view.
enum class Place { window, view, frame };
std::optional<Place> placedAt;  // none until first placed

Place placeNow() {
    if (mw.host.place != ADIFPanelPlaceConsole) return Place::window;
    return console::view() == adif::layout::View::WorldMap ? Place::view : Place::frame;
}

#pragma mark - The filter bar and the frame row

// The filter bar: its home is a slot under the toolbar (in a frame, under the row), shown while mapFilterBar is on; Show Filter Bar
// and the row's Filters button turn it on and off. It stays in the Map's view tree wherever the Map is, so its controls are found by
// their map.filter.* identifiers in a frame too.
NSView *filterBar = nil, *slot = nil;
NSLayoutConstraint *slotClosed = nil;  // the slot no height while the bar is hidden
NSPopover *findPopover = nil;          // the find field, while it has no place in sight (beginFind)
bool findAway = false;                 // the find field in that popover, until it has closed
size_t filtersOn = 0;                  // how many filters are on, and which (showFilterCount): the Filters button's count while hidden
NSString *filtersWhich = nil;

// `v` in `into`, `across` points in from its sides and `down` from its top and bottom; the bottom gives way (below required) when
// `into` is held shorter, as the closed slot is.
void pinInside(NSView *v, NSView *into, CGFloat across, CGFloat down) {
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [into addSubview:v];
    NSLayoutConstraint *bottom = [v.bottomAnchor constraintEqualToAnchor:into.bottomAnchor constant:-down];
    bottom.priority = NSLayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:into.topAnchor constant:down], bottom,
        [v.leadingAnchor constraintEqualToAnchor:into.leadingAnchor constant:across],
        [v.trailingAnchor constraintEqualToAnchor:into.trailingAnchor constant:-across]
    ]];
}

// The Filters button as the bar is: lit while it shows; hidden with filters on, it says how many (HIG: a hidden filter is never a
// surprise), and its tooltip which.
void showFiltersButton() {
    if (!filtersButton) return;
    const bool shown = filterBarShown();
    filtersButton.state = shown ? NSControlStateValueOn : NSControlStateValueOff;
    filtersButton.title = !shown && filtersOn ? TF(@"Filters ({n})", @{@"n" : @(filtersOn)}) : T(@"Filters");
    filtersButton.toolTip = shown       ? T(@"Hide the filter bar (its filters stay as they are)")
                            : filtersOn ? TF(@"Show the filter bar. Filters on: {which}", @{@"which" : filtersWhich ?: @""})
                                        : T(@"Show the filter bar: band, mode, dates, confirmation and places, and On the Air the spots'");
}

// The slot shown or closed as mapFilterBar says, wherever the Map is.
void applyFilterBar() {
    if (!slot) return;
    const bool shown = filterBarShown();
    slot.hidden = !shown;
    slotClosed.active = !shown;
    showFiltersButton();
}

// NSStackView's priorities for the row, in the table's order: those that stay held, the rest as AppKit's toolbar ranks them.
NSStackViewVisibilityPriority rowPriority(NSToolbarItemVisibilityPriority p) {
    if (p >= NSToolbarItemVisibilityPriorityUser) return NSStackViewVisibilityPriorityMustHold;
    return (NSStackViewVisibilityPriority)std::clamp(500.0f + (float)p / 4.0f, 1.0f, 899.0f);
}

// Each of the row's views' own priority (fillRow's), which fitRow lowers to NotVisible for those the row has no room for.
NSMapTable<NSView *, NSNumber *> *rowOwn = nil;
id clipWatch = nil;        // the frame's clip or the Map's root resized, or scrolled: the row capped again (capRow)
bool capPending = false;   // capRow queued once for the next turn of the run loop

// The row's width: what the frame shows of the Map, held there while the Map is in a frame. A frame narrower than the Map's least
// shows its leading part and scrolls (Console.mm), so the row ends at the frame's edge and fitRow lets go what doesn't fit there;
// and, held, the row never widens the Map (its centred group would, at a priority above the frame's own wish to fit). Run after
// layout (queued), never in it; the frame's size doesn't depend on it, so the two don't chase each other.
void capRow() {
    capPending = false;
    NSStackView *bar = toolbar.bar;
    if (!bar || bar.hidden || !bar.superview) return (void)(toolbar.barCap.active = NO);
    CGFloat seen = std::floor(NSWidth(bar.superview.visibleRect));
    if (seen <= 0) return;  // not laid out yet: the next layout queues it again
    if (std::fabs(toolbar.barCap.constant - seen) >= 1) toolbar.barCap.constant = seen;
    if (!toolbar.barCap.active) toolbar.barCap.active = YES;
}
void capRowSoon() {
    if (capPending) return;
    capPending = true;
    dispatch_async(dispatch_get_main_queue(), ^{ capRow(); });
}

// The row's views taken out, each shown: NSStackView hides a view the row let go of (fitRow), or that it detached itself for want of
// room, and out of the row it would stay hidden, a blank item in the window's toolbar. No control of the row is hidden otherwise.
void takeOutViews(NSStackView *bar) {
    NSArray<NSView *> *detached = bar.detachedViews;
    for (NSView *v in bar.views.copy) {
        bool letGo = [bar visibilityPriorityForView:v] == NSStackViewVisibilityPriorityNotVisible || [detached containsObject:v];
        [bar removeView:v];
        if (letGo) v.hidden = NO;
    }
}

// The frame's row: the toolbar's items in the toolbar's order (the person's arrangement, or the default). Up to the first flexible
// space at the leading edge, after it the trailing edge; Filters (n) in the middle; a space a wider gap. The row's More where the
// toolbar has More, else last (it holds what the row has no room for, so it is always there).
void fillRow() {
    NSStackView *bar = toolbar.bar;
    if (!rowOwn) rowOwn = [NSMapTable weakToStrongObjectsMapTable];
    takeOutViews(bar);
    [rowOwn removeAllObjects];
    NSView *last = nil;
    auto add = [&](NSView *v, NSStackViewGravity g, NSStackViewVisibilityPriority own) {
        [bar addView:v inGravity:g];
        [bar setCustomSpacing:NSStackViewSpacingUseDefault afterView:v];
        [bar setVisibilityPriority:own forView:v];
        [rowOwn setObject:@(own) forKey:v];
        last = v;
    };
    NSArray<NSString *> *ids = [toolbar.own.items valueForKey:@"itemIdentifier"];
    NSStackViewGravity g = NSStackViewGravityLeading;
    for (NSString *ident in ids) {
        if ([ident isEqualToString:NSToolbarFlexibleSpaceItemIdentifier]) {
            g = NSStackViewGravityTrailing;
            continue;
        }
        if ([ident isEqualToString:NSToolbarSpaceItemIdentifier]) {
            if (last) [bar setCustomSpacing:bar.spacing * 3 afterView:last];
            continue;
        }
        const Item *spec = tableEntry(ident);
        if (!spec) continue;
        if ([ident isEqualToString:kFind] && findAway) continue;  // in Find's popover: back when it closes
        if ([ident isEqualToString:kFilterBar]) continue;        // the row's own Filters, in its middle
        if ([ident isEqualToString:kMode] || [ident isEqualToString:kOffline] || [ident isEqualToString:kNight])
            continue;  // the view's toolbar has its own (Operating's, Activation's)
        add([ident isEqualToString:kMore] ? toolbar.barMore : controlOf(ident), g, rowPriority(spec->priority));
    }
    add(filtersButton, NSStackViewGravityCenter, rowPriority(NSToolbarItemVisibilityPriorityHigh + 35));  // shows or hides the filter bar
    if (![ids containsObject:kMore]) add(toolbar.barMore, NSStackViewGravityTrailing, rowPriority(NSToolbarItemVisibilityPriorityUser));
}

// The row capped again as its frame, or what the frame shows of the Map, changes: the frame it is in now.
void watchClip() {
    NSStackView *bar = toolbar.bar;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    for (id token in (NSArray *)clipWatch) [nc removeObserver:token];
    clipWatch = nil;
    if (NSClipView *clip = bar.enclosingScrollView.contentView) {
        NSView *root = bar.superview;
        clip.postsFrameChangedNotifications = clip.postsBoundsChangedNotifications = root.postsFrameChangedNotifications = YES;
        void (^again)(NSNotification *) = ^(NSNotification *) { capRowSoon(); };
        clipWatch = @[
            [nc addObserverForName:NSViewFrameDidChangeNotification object:clip queue:nil usingBlock:again],
            [nc addObserverForName:NSViewBoundsDidChangeNotification object:clip queue:nil usingBlock:again],
            [nc addObserverForName:NSViewFrameDidChangeNotification object:root queue:nil usingBlock:again]
        ];
    }
    capRowSoon();
}

// The row shown in a frame, the filter bar under it while it is on.
void showRow() {
    NSStackView *bar = toolbar.bar;
    fillRow();
    applyFilterBar();
    toolbar.barClosed.active = NO;
    bar.hidden = NO;
    // The Map in a frame as wide as its panes at their sizes, the map at its least (panesKeptWidth; in its own window as narrow as
    // their least, the person's to choose): a narrower frame shows its leading part and scrolls (Console.mm) rather than squeeze a
    // pane the person sized; the row fits the part that shows (capRow).
    toolbar.rootLeast.active = YES;
    fitFrameLeast();
    watchClip();
}

void emptyRow() {
    takeOutViews(toolbar.bar);
    [rowOwn removeAllObjects];
    for (id token in (NSArray *)clipWatch) [NSNotificationCenter.defaultCenter removeObserver:token];
    clipWatch = nil;
    toolbar.barCap.active = NO;
    toolbar.rootLeast.active = NO;
    toolbar.bar.hidden = YES;
    toolbar.barClosed.active = YES;
    applyFilterBar();
}

// The row's items that fit its width; the rest let go, the lowest priority first and among equals the trailing first (as AppKit's
// toolbar does), detached (NotVisible) so its More lists them. NSStackView alone either widens the frame to hold them all (its
// clipping resistance required: a frame grows to what its content needs, Console.mm) or, held back, clips them; so the row decides.
void fitRow(NSStackView *bar) {
    if (bar.hidden || !rowOwn.count) return;
    capRowSoon();  // after this layout: its width still what the frame shows (a no-op when it is)
    NSArray<NSView *> *views = bar.views;
    CGFloat room = NSWidth(bar.bounds) - bar.edgeInsets.left - bar.edgeInsets.right;
    CGFloat need = bar.spacing * (CGFloat)(views.count + 1);  // between the views, and between the groups
    for (NSView *v in views) need += v.fittingSize.width;
    NSMutableArray<NSView *> *order = [NSMutableArray array];
    for (NSView *v in views.reverseObjectEnumerator)  // trailing first, then the stable sort keeps that order among equals
        if ([rowOwn objectForKey:v].floatValue < NSStackViewVisibilityPriorityMustHold) [order addObject:v];
    [order sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        return [[rowOwn objectForKey:a] compare:[rowOwn objectForKey:b]];
    }];
    NSMutableSet<NSView *> *out = [NSMutableSet set];
    for (NSView *v in order) {
        if (need <= room) break;
        [out addObject:v];
        need -= v.fittingSize.width + bar.spacing;
    }
    for (NSView *v in views) {
        NSStackViewVisibilityPriority want = [out containsObject:v] ? NSStackViewVisibilityPriorityNotVisible : [rowOwn objectForKey:v].floatValue;
        if ([bar visibilityPriorityForView:v] != want) [bar setVisibilityPriority:want forView:v];
    }
}

}  // namespace

void fitFrameLeast() {
    if (toolbar.rootLeast.active) toolbar.rootLeast.constant = ceil(panesKeptWidth());
}

}  // namespace map

/// The frame's row: an NSStackView that fits its items to its width at each layout (fitRow).
@interface ADIFMapRow : NSStackView
@end

@implementation ADIFMapRow
- (void)layout {
    [super layout];
    fitRow(self);
}
@end

#pragma mark - Placing the toolbar

namespace map {

NSView *makeFrameBar(NSView *root) {
    toolbar = [[ADIFMapToolbar alloc] init];
    NSStackView *bar = [[ADIFMapRow alloc] initWithFrame:NSZeroRect];
    bar.identifier = @"map.frame.bar";
    bar.spacing = 8;
    bar.edgeInsets = NSEdgeInsetsMake(6, 12, 6, 12);
    bar.detachesHiddenViews = YES;
    // Never wider than the frame gives it: its clipping resistance below the frame's wish to be as wide as it shows (Console.mm's
    // body, DefaultLow), so the row never widens the Map in a frame; fitRow lets go what doesn't fit.
    [bar setClippingResistancePriority:NSLayoutPriorityDefaultLow - 10 forOrientation:NSLayoutConstraintOrientationHorizontal];
    // As high as its items, as the footer is (placeParts): at a stack view's own hugging (DefaultLow) it would grow in place of the
    // list, whose pane holds its size more firmly, whenever the list's divider is set.
    [bar setHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationVertical];
    toolbar.bar = bar;
    toolbar.barClosed = [bar.heightAnchor constraintEqualToConstant:0];
    toolbar.barCap = [bar.widthAnchor constraintLessThanOrEqualToConstant:10000];
    toolbar.rootLeast = [root.widthAnchor constraintGreaterThanOrEqualToConstant:0];  // its width as the row shows (showRow)
    NSPopUpButton *more = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    more.menu = [toolbar moreMenu:YES];
    more.bordered = NO;
    more.identifier = kMore;
    more.toolTip = T(@"More: Save View, Copy Map, Export PNG, Focus Map, Help, and what the row has no room for");
    more.accessibilityLabel = T(@"More");
    // Its symbol a chevron in a circle (macOS 10.15's), not the frame's ⋯ (ellipsis.circle) beside it, nor AppKit's » for a
    // toolbar's overflow: a menu opens here, whether or not the row has let any item go.
    NSMenuItem *button = more.menu.itemArray.firstObject;
    button.image = [NSImage imageWithSystemSymbolName:@"chevron.down.circle" accessibilityDescription:T(@"More")];
    ((NSPopUpButtonCell *)more.cell).arrowPosition = NSPopUpNoArrow;
    rowMore = toolbar.barMore = more;
    filtersButton = [NSButton buttonWithTitle:T(@"Filters") target:nil action:nil];
    filtersButton.image = [NSImage imageWithSystemSymbolName:@"line.3.horizontal.decrease.circle" accessibilityDescription:nil];
    filtersButton.imagePosition = NSImageLeading;
    filtersButton.bezelStyle = NSBezelStyleToolbar;
    [filtersButton setButtonType:NSButtonTypePushOnPushOff];  // lit while the bar shows
    filtersButton.identifier = @"map.frame.filters";
    // Its click has already turned its state over: the bar follows it.
    ADIFOnAction(filtersButton, ^{ showFilterBar(filtersButton.state == NSControlStateValueOn); });
    showFiltersButton();
    // Where a popover shows when its control is in the overflow menu or More: the top trailing corner of the Map's content.
    anchorView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
    anchorView.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:anchorView];
    [NSLayoutConstraint activateConstraints:@[
        [anchorView.topAnchor constraintEqualToAnchor:root.topAnchor],
        [anchorView.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-24],
        [anchorView.widthAnchor constraintEqualToConstant:1], [anchorView.heightAnchor constraintEqualToConstant:1]
    ]];
    emptyRow();
    return bar;
}

NSView *makeRootView(NSRect frame) { return [[ADIFMapRootView alloc] initWithFrame:frame]; }

NSView *filterSlot(NSView *filters) {
    filterBar = filters;
    slot = [[NSView alloc] initWithFrame:NSZeroRect];
    slotClosed = [slot.heightAnchor constraintEqualToConstant:0];
    pinInside(filters, slot, 12, 6);
    applyFilterBar();
    return slot;
}

void showFilterCount(size_t on, NSString *which) {
    filtersOn = on;
    filtersWhich = which;
    showFiltersButton();
}

bool filterBarShown() { return settings::mapFilterBar.get(); }

void showFilterBar(bool on) {
    ADIF_ASSERT_MAIN("the Map's filter bar shown or hidden");
    if (on != filterBarShown()) settings::mapFilterBar.set(on);
    applyFilterBar();
}

void placeToolbar() {
    ADIF_ASSERT_MAIN("the Map's toolbar placed");
    if (!mw.host || !toolbar) return;  // not made yet
    const Place now = placeNow();
    if (placedAt == now) {
        if (now == Place::frame) watchClip();  // in another frame, it may be
        return;
    }
    NSWindow *own = mw.host.window;
    if (!own.toolbar) {  // once: the toolbar stays with the Map's own window, shown or not, the window its size
        NSRect was = own.frame;
        own.toolbarStyle = NSWindowToolbarStyleUnified;
        own.toolbar = toolbar.own;
        toolbar.own.displayMode = NSToolbarDisplayModeIconAndLabel;  // over an arrangement kept from when it had symbols only
        addLaterItems(toolbar.own);  // into an arrangement kept from before them, once
        [own setFrame:was display:NO];
        toolbar.changed = ^{  // arranged, or put back by Reset to Defaults, while the Map is in a frame: the row follows
            if (placedAt == Place::frame) fillRow();
        };
        mw.host.viewToolbar = ^NSToolbar * {
            placeToolbar();
            return toolbar.view;
        };
        // Still in the one window, in another view: its frame there is another, but the root's window may be the same.
        ui::observe(ADIFViewChangedNotification, nil, nil, ^(NSNotification *) { placeToolbar(); });
    }
    if (placedAt == Place::frame) emptyRow();
    placedAt = now;
    [toolbar giveControlsTo:now == Place::window ? toolbar.own : now == Place::view ? toolbar.view : nil];
    if (now == Place::frame) showRow();
    showTitle();
}

NSToolbar *toolbarNow() { return toolbar.live; }

#pragma mark - Find

namespace {

// The find field back where it lives once Find's popover has closed: the frame's row, or nowhere until Search is put back in the
// toolbar (whose new item takes it).
void homeFindField() {
    if (!findAway) return;
    findAway = false;
    if (mw.findField.superview == findPopover.contentViewController.view) [mw.findField removeFromSuperview];
    if (placedAt == Place::frame) fillRow();
}

// The find field in a popover from the row's More (or the Map's corner) with the keyboard in it, while it has no place in sight: the
// frame's row too narrow for it (Find let go to More), or Search taken out of the toolbar. HIG Keyboards: Command-F
// "jump[s] to the search field control"; a field in no window can't take the keyboard.
void showFindPopover() {
    if (!findPopover) {
        findPopover = [[NSPopover alloc] init];
        findPopover.behavior = NSPopoverBehaviorTransient;
        NSViewController *vc = [[NSViewController alloc] initWithNibName:nil bundle:nil];
        vc.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 260, 40)];
        findPopover.contentViewController = vc;
        ui::observe(NSPopoverDidCloseNotification, findPopover, nil, ^(NSNotification *) { homeFindField(); });
    }
    NSView *content = findPopover.contentViewController.view;
    if (mw.findField.superview != content) {
        if ([toolbar.bar.views containsObject:mw.findField]) [toolbar.bar removeView:mw.findField];  // let go there or not
        [mw.findField removeFromSuperview];
        // A view the row let go of is hidden, not taken out (NSStackView's detachesHiddenViews, NSStackView.h): shown in the popover.
        mw.findField.hidden = NO;
        pinInside(mw.findField, content, 10, 8);
    }
    findAway = true;
    NSView *at = anchorFor(nil);
    theme::hostPopover(findPopover);
    findPopover.contentSize = NSMakeSize(260, mw.findField.fittingSize.height + 16);
    [findPopover showRelativeToRect:at.bounds ofView:at preferredEdge:NSRectEdgeMaxY];
    [content.window makeFirstResponder:mw.findField];
}

}  // namespace

void beginFind() {
    if (NSSearchToolbarItem *search = toolbar.searchItem) return [search beginSearchInteraction];
    if (inSight(mw.findField)) return (void)makeFirstResponder(mw.findField);
    showFindPopover();
}

}  // namespace map
