// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's panes: the sidebar, the map over the list, and the selected panel, each an item of an NSSplitViewController
// (AppKit's, macOS 10.10), the body's (sidebar | middle | selected) and the middle's (the map over the list); Focus Map; the cards
// and columns of the sidebar and the selected panel. Its parts: ADIFMapSplitView, ADIFMapPanes and ADIFMapPaneHolder (this file's
// own), focusMap, showPane, restorePane, revealSection, makePanes, the cards (interface in MapInternal.h).
//
// Hosting:      the Map's root view (MapWindow.mm); the body's controller a child of the Map's content view controller (mw.host.content).
// Settings:     mapSidebarWidth, mapSelectedWidth, mapListHeight (each pane's size); mapSectionsClosed, mapSectionsOpen,
//               mapLayerGroupsClosed (the cards open or closed). Stored keys: never renamed.
// Identifiers:  map.body.split, map.middle.split (the controllers' split views).
// See:          docs/design/WINDOWING_ARCHITECTURE.md 10.2 (a pane); HIG Split views and Sidebars.

#import "Panels/Map/MapInternal.h"
#import "UI/Cards.h"
#import "Foundation/PluginHost.h"
#import "Windowing/Panels.h"
#import "Foundation/Strings.h"
#import "Windowing/Console.h"
#include "adif_layout.h"

#include <algorithm>
#include <set>

using namespace adifhost;

#pragma mark - Sizes of the panes

namespace map {
namespace {

// The panes' least and most, their items' least and most thickness (NSSplitViewItem, macOS 10.11): the sidebar as wide as its
// layers' grid and menus need (at least 280) and at most 380 (wider when its least is); the map 420 by 240 at least; the list 110
// high and the selected panel 240 wide at least.
constexpr CGFloat kSidebarLeast = 280, kSidebarMost = 380, kMapLeastWidth = 420, kMapLeastHeight = 240, kListLeast = 110,
                  kSelectedLeast = 240;
// How firmly each pane holds its size (its item's holding priority): the map the least, so a window's change is the map's; the list
// next; the sidebar and the selected panel the most.
const NSLayoutPriority kHoldMap = NSLayoutPriorityDefaultLow - 10, kHoldList = NSLayoutPriorityDefaultLow + 10,
                       kHoldSides = NSLayoutPriorityDefaultLow + 20;

NSSplitViewController *bodyPanes = nil, *middlePanes = nil;
NSSplitViewItem *sidebarItem = nil, *middleItem = nil, *selectedItem = nil, *mapItem = nil, *listItem = nil;
CGFloat leastSidebar = kSidebarLeast;
int sliding = 0;             // slides under way: no size is kept meanwhile
int tracking = 0;            // a divider's drag under way: the panes are where the person puts them
bool restoreQueued[2];       // a squeezed pane's restoring asked for, after the layout under way: the body's, the middle's

NSSplitViewItem *paneItem(int pane) { return pane == 0 ? sidebarItem : pane == 1 ? listItem : selectedItem; }
NSView *viewOf(int pane) { return pane == 0 ? mw.sidebar : pane == 1 ? mw.listPanel : mw.selectedPanel; }
// A pane's size as its split view has it: its item's view's (the pane follows when that view is next laid out).
CGFloat sizeOf(int pane) {
    NSSize s = paneItem(pane).viewController.view.frame.size;
    return pane == 1 ? s.height : s.width;
}

// The sizes each pane is kept at: the stored ones, or the first ones (the sidebar at its least when stored narrower).
CGFloat keptSidebar() {
    CGFloat side = settings::mapSidebarWidth.get();
    return side >= leastSidebar ? side : std::max(leastSidebar, (CGFloat)284);
}
CGFloat keptSelected() {
    CGFloat chosen = settings::mapSelectedWidth.get();
    return chosen >= kSelectedLeast ? chosen : 300;
}
CGFloat keptList() {
    CGFloat h = settings::mapListHeight.get();
    return h >= kListLeast ? h : 230;
}

// A divider the person moved (dragged, or set by VoiceOver: AppKit sets its place), once the panes are restored and while no pane
// slides: each shown pane of that split view keeps its size.
void moved(NSSplitView *sv) {
    if (!mw.splitsRestored || sliding) return;
    [sv layoutSubtreeIfNeeded];
    if (sv == mw.bodySplit && !sidebarItem.collapsed) settings::mapSidebarWidth.setRounded(sizeOf(0));
    if (sv == mw.bodySplit && !selectedItem.collapsed) settings::mapSelectedWidth.setRounded(sizeOf(2));
    if (sv == mw.middleSplit && !listItem.collapsed) settings::mapListHeight.setRounded(sizeOf(1));
    if (sv == mw.bodySplit) fitFrameLeast();  // in a frame, the root as wide as the panes now are
}

// A resize told by a split view, other than the person's drag: the window's or the frame's size (a smaller one squeezes the panes
// toward their least), a pane shown or hidden, AppKit's own layout. A pane below its kept size goes back to it after this layout,
// as room allows (restorePane sets the dividers, which the items' least sizes hold): nothing is kept.
void resized(NSSplitView *sv) {
    int which = sv == mw.bodySplit ? 0 : 1;
    if (!mw.splitsRestored || sliding || tracking || restoreQueued[which]) return;
    bool squeezed = sv == mw.bodySplit ? (!sidebarItem.collapsed && sizeOf(0) < keptSidebar() - 0.5) ||
                                           (!selectedItem.collapsed && sizeOf(2) < keptSelected() - 0.5)
                                     : !listItem.collapsed && sizeOf(1) < keptList() - 0.5;
    if (!squeezed) return;
    restoreQueued[which] = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        restoreQueued[which] = false;
        if (mw.splitsRestored && !sliding && !tracking) restorePane(which);
    });
}

// Whether a pane the person hides or shows slides: not while Reduce Motion is on (NSWorkspace, macOS 10.12, asked each time, so
// a change to it is followed at once), nor while the Map isn't on screen or its panes are first set.
bool slides() {
    return mw.splitsRestored && mw.host.contentWindow.visible && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

}  // namespace
}  // namespace map

#pragma mark - The split views and the pane holder

/// The Map's panes' split view: a divider the person moves keeps its panes' sizes (map::moved).
@interface ADIFMapSplitView : NSSplitView
@end

@implementation ADIFMapSplitView
// The panes' frames, as laid out now: a divider moved changes them.
- (NSArray<NSValue *> *)places {
    NSMutableArray<NSValue *> *at = [NSMutableArray array];
    for (NSView *v in self.arrangedSubviews) [at addObject:[NSValue valueWithRect:v.frame]];
    return at;
}
- (void)mouseDown:(NSEvent *)event {
    NSArray<NSValue *> *was = self.places;
    ++map::tracking;
    [super mouseDown:event];  // a divider's drag is tracked within it
    --map::tracking;
    [self layoutSubtreeIfNeeded];
    if (![self.places isEqualToArray:was]) map::moved(self);
}
- (void)setPosition:(CGFloat)position ofDividerAtIndex:(NSInteger)dividerIndex {
    NSArray<NSValue *> *was = map::tracking ? nil : self.places;
    [super setPosition:position ofDividerAtIndex:dividerIndex];
    if (was && ![self.places isEqualToArray:was]) map::moved(self);  // VoiceOver's (the panes' own restoring isn't kept: restorePane)
}
@end

/// The Map's panes' split view controller: a pane squeezed by a resize goes back to its kept size when there is room (map::resized).
@interface ADIFMapPanes : NSSplitViewController
@end

@implementation ADIFMapPanes
- (void)splitViewDidResizeSubviews:(NSNotification *)n {
    [super splitViewDidResizeSubviews:n];
    map::resized(self.splitView);
}
@end

/// An item's view holding one pane by its frame, so that what the pane holds can't hold the item's size (the item's least and most
/// do) or a divider. While the item is thinner than the pane's least (as it collapses), the pane keeps its least at the edge beside
/// the map, going with the divider; the rest is clipped.
@interface ADIFMapPaneHolder : NSView
/// The edge the pane keeps to: the one beside the map (the sidebar's trailing, the selected panel's leading, the list's top).
@property NSRectEdge edge;
/// The pane's least thickness across that edge.
@property CGFloat least;
/// Called once the pane is laid out at the holder's size.
@property (copy) void (^laidOut)(void);
@end

@implementation ADIFMapPaneHolder
- (void)layout {
    [super layout];
    NSRect r = self.bounds;
    if (_edge == NSRectEdgeMinX || _edge == NSRectEdgeMaxX) {
        r.size.width = std::max(NSWidth(self.bounds), _least);
        if (_edge == NSRectEdgeMaxX) r.origin.x = NSWidth(self.bounds) - NSWidth(r);
    } else {
        r.size.height = std::max(NSHeight(self.bounds), _least);
        if (_edge == NSRectEdgeMaxY) r.origin.y = NSHeight(self.bounds) - NSHeight(r);
    }
    for (NSView *v in self.subviews) v.frame = r;
    if (_laidOut) _laidOut();
}
@end

// A view whose content starts at its top: the Map's sidebars scroll down from there.
@interface ADIFMapColumnView : NSView
@end

@implementation ADIFMapColumnView
- (BOOL)isFlipped {
    return YES;
}
@end

#pragma mark - Showing and hiding a pane

namespace map {

namespace {

// A pane shown or hidden: its item collapsed or not (the map then reaching the window's edges), sliding (the controller's
// animator: AppKit's own way for a sidebar, HIG Sidebars) when `slide`; its view hidden as the pane is, once a slide that hides it
// has ended (so the slide shows it going). A pane shown again is at its kept size once the panes are restored. Its button and its
// place in the console's arrangement follow at once.
void setShown(int pane, bool on, bool slide) {
    console::setPane(adif::layout::kMap, kPaneNames[pane], on);
    mw.paneToggle[pane].state = on ? NSControlStateValueOn : NSControlStateValueOff;
    if (pane == 2) mw.view.infoHidden = on;  // the selected panel has what the map's information box would
    NSSplitViewItem *item = paneItem(pane);
    NSView *v = viewOf(pane);
    if (on) v.hidden = NO;
    if (pane == 1 && on) queueViewList();
    if (item.collapsed == !on) {  // as asked already, or sliding there
        if (!on && !sliding) v.hidden = YES;
        return;
    }
    // Once the pane is where it goes: hidden, unless shown again meanwhile; once no pane slides, the others at their kept sizes
    // (one squeezed while this pane took room has room again).
    void (^ended)(void) = ^{
        if (item.collapsed) v.hidden = YES;
        if (!sliding && mw.splitsRestored) {
            restorePane(0);
            restorePane(1);
        }
    };
    if (!slide) {
        bool restored = mw.splitsRestored;
        mw.splitsRestored = false;  // the dividers moving now aren't the person's: the sizes stay as they were left
        item.collapsed = !on;
        [mw.bodySplit layoutSubtreeIfNeeded];
        mw.splitsRestored = restored;
        return ended();
    }
    ++sliding;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *) { item.animator.collapsed = !on; }
                        completionHandler:^{
                            --sliding;
                            ended();
                        }];
}

}  // namespace

// The panes it hides are kept in mw.focusRestore; pressed again, those come back (all three when it hid none).
void focusMap() {
    bool any = false;
    for (int i = 0; i < 3; ++i) any = any || mw.paneToggle[i].state == NSControlStateValueOn;
    if (any) {
        for (int i = 0; i < 3; ++i) {
            mw.focusRestore[i] = mw.paneToggle[i].state == NSControlStateValueOn;
            if (mw.focusRestore[i]) showPane(i, false);
        }
    } else {
        bool some = mw.focusRestore[0] || mw.focusRestore[1] || mw.focusRestore[2];
        for (int i = 0; i < 3; ++i)
            if (mw.focusRestore[i] || !some) showPane(i, true);
    }
}

#pragma mark - The panes: the sidebar, the list under the map, the selected panel

const char *const kPaneNames[3] = {"sidebar", "list", "selected"};
bool paneWanted(int pane) { return console::paneShown(adif::layout::kMap, kPaneNames[pane]); }
// Its item's state, which changes as a slide starts; its view is hidden only once a slide shut has ended.
bool paneShowing(int pane) { return !paneItem(pane).collapsed; }
bool gListSuppressed = false;

// The pane after a divider (the list, the selected panel) held at `size` while its divider is set, then at its least again. AppKit's
// setPosition takes that pane at the size it has: one squeezed (a frame laid out small for a moment) would stay so, the room going
// to the map, which holds its size least. `size` as room allows: the other panes at their least.
static void holdWhileSet(NSSplitViewItem *item, CGFloat size, CGFloat least, CGFloat room, void (^set)(void)) {
    NSSplitView *sv = item == listItem ? mw.middleSplit : mw.bodySplit;
    item.minimumThickness = std::max(least, std::min(size, room));
    [sv layoutSubtreeIfNeeded];
    set();
    [sv layoutSubtreeIfNeeded];
    item.minimumThickness = least;
}

// The sidebar's and the selected panel's dividers are set together, so that neither squeezes the other; a hidden pane stays as it
// is. The moves aren't kept as the person's: mw.splitsRestored is false while they are laid out.
void restorePane(int pane) {
    bool restored = mw.splitsRestored;
    mw.splitsRestored = false;
    if (pane == 1) {
        const CGFloat whole = mw.middleSplit.bounds.size.height, divider = mw.middleSplit.dividerThickness;
        if (!listItem.collapsed)
            holdWhileSet(listItem, keptList(), kListLeast, whole - kMapLeastHeight - divider, ^{
                [mw.middleSplit setPosition:whole - keptList() - divider ofDividerAtIndex:0];
            });
        [mw.middleSplit layoutSubtreeIfNeeded];
    } else {
        const CGFloat whole = mw.bodySplit.bounds.size.width, divider = mw.bodySplit.dividerThickness;
        void (^set)(void) = ^{
            for (int pass = 0; pass < 2; ++pass) {  // each divider set, then the right one again once the left one moved
                if (!selectedItem.collapsed) [mw.bodySplit setPosition:whole - keptSelected() - divider ofDividerAtIndex:1];
                if (!sidebarItem.collapsed && pass == 0) [mw.bodySplit setPosition:keptSidebar() ofDividerAtIndex:0];
            }
        };
        const CGFloat beside = sidebarItem.collapsed ? 0 : keptSidebar() + divider;
        if (selectedItem.collapsed) set();
        else holdWhileSet(selectedItem, keptSelected(), kSelectedLeast, whole - beside - kMapLeastWidth - divider, set);
        [mw.bodySplit layoutSubtreeIfNeeded];
    }
    mw.splitsRestored = restored;
}

// It slides only as slides() allows: the Map on screen, Reduce Motion off.
void showPane(int pane, bool on) { setShown(pane, on, slides()); }

// The cards closed until opened, by name: "style" and "settings". No part makes a card of either name, so every card the Map
// makes is open at first, and mapSectionsOpen is never written.
static bool closedAtFirst(NSString *name) { return [name isEqualToString:@"style"] || [name isEqualToString:@"settings"]; }

// A card in the sidebar or the selected panel open or closed (its header's chevron); remembered:
// the cards closed (the others open at first), or opened (those closed at first).
static void setSectionOpen(NSString *name, bool open) {
    ADIFCard *card = mw.sectionCards[name];
    if (!card) return;
    card.open = open;
    bool listOpen = closedAtFirst(name);
    const settings::Text &kept = listOpen ? settings::mapSectionsOpen : settings::mapSectionsClosed;
    std::set<std::string> listed;
    for (const std::string &n : kept.items()) listed.insert(n);
    if (open == listOpen) listed.insert(ADIFStd(name));
    else listed.erase(ADIFStd(name));
    std::string v;
    for (const std::string &n : listed) v += (v.empty() ? "" : ",") + n;
    kept.set(v);
}

// Kept in mapLayerGroupsClosed: the sub-cards closed, by name.
void setLayerGroupOpen(NSString *name, bool open) {
    mw.layerGroupCards[name].open = open;
    std::set<std::string> closed;
    for (const std::string &n : settings::mapLayerGroupsClosed.items()) closed.insert(n);
    if (open) closed.erase(ADIFStd(name));
    else closed.insert(ADIFStd(name));
    std::string v;
    for (const std::string &n : closed) v += (v.empty() ? "" : ",") + n;
    settings::mapLayerGroupsClosed.set(v);
}

void switchWorkflow(int to);

// The Spots card is On the Air's: asking for it switches to On the Air first.
void revealSection(NSString *name) {
    if ([name isEqualToString:@"spots"] && !onAir()) switchWorkflow(1);
    if (sidebarItem.collapsed) setShown(0, true, false);  // at once: its button is wanted where it ends
    ADIFCard *card = mw.sectionCards[name];
    if (!card.open) setSectionOpen(name, true);
    // Laid out where the Map is (a console frame, or its own window), so that the card is scrolled to as it is now, opened.
    [mw.host.contentWindow layoutIfNeeded];
    [card scrollRectToVisible:card.bounds];  // its button in sight, for the popover
}

#pragma mark - The panes, made with the window

NSView *makePanes(NSView *sidebar, NSView *mapArea, NSView *list, NSView *selected, CGFloat sidebarLeast) {
    leastSidebar = std::max(sidebarLeast, kSidebarLeast);
    // A pane's view controller: its view the pane's holder (ADIFMapPaneHolder), the pane in it by its frame.
    auto holder = [](NSView *v, NSRectEdge edge, CGFloat least) {
        ADIFMapPaneHolder *h = [[ADIFMapPaneHolder alloc] initWithFrame:v.frame];
        h.edge = edge;
        h.least = least;
        h.clipsToBounds = YES;  // (NSView, macOS 10.9; NO by default from macOS 14)
        v.translatesAutoresizingMaskIntoConstraints = YES;
        v.autoresizingMask = NSViewNotSizable;
        [h addSubview:v];
        NSViewController *c = [[NSViewController alloc] initWithNibName:nil bundle:nil];
        c.view = h;
        return c;
    };
    // An item: how firmly it holds its size as the window changes (the map's the lowest: it takes the change), its least; hidden
    // and shown by constraints alone, so the window keeps its size whatever a slide meets (AppKit's other collapse behaviours grow
    // the window when a slide is turned back by a change made at once).
    auto item = [](NSViewController *c, NSLayoutPriority holding, CGFloat least) {
        NSSplitViewItem *i = [NSSplitViewItem splitViewItemWithViewController:c];
        i.holdingPriority = holding;
        i.minimumThickness = least;
        i.collapseBehavior = NSSplitViewItemCollapseBehaviorUseConstraints;
        return i;
    };
    // The controllers' autosaveName stays nil: each pane's size is kept in the Map's own settings (map::moved).
    middlePanes = [[ADIFMapPanes alloc] initWithNibName:nil bundle:nil];
    middlePanes.splitView = [[ADIFMapSplitView alloc] initWithFrame:NSZeroRect];  // (before its view loads, as AppKit asks)
    mw.middleSplit = middlePanes.splitView;
    mw.middleSplit.identifier = @"map.middle.split";
    mw.middleSplit.vertical = NO;
    mw.middleSplit.dividerStyle = NSSplitViewDividerStyleThin;
    mapItem = item(holder(mapArea, NSRectEdgeMinY, 0), kHoldMap, kMapLeastHeight);  // the map takes a window's growth
    listItem = item(holder(list, NSRectEdgeMaxY, kListLeast), kHoldList, kListLeast);
    ((ADIFMapPaneHolder *)listItem.viewController.view).laidOut = ^{ fitListBars(); };  // in the room the list has now
    middlePanes.splitViewItems = @[ mapItem, listItem ];
    // The list's bars clip at their trailing end once the list is narrower than they are (a stack view resists clipping at
    // Required unless told: NSStackView's clipping resistance, 10.9), what is optional in them hidden first (fitListBars); the list
    // clips what goes past it.
    for (NSStackView *bar in @[ mw.listTop, mw.listFooter ])
        [bar setClippingResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    list.clipsToBounds = YES;
    bodyPanes = [[ADIFMapPanes alloc] initWithNibName:nil bundle:nil];
    bodyPanes.splitView = [[ADIFMapSplitView alloc] initWithFrame:NSZeroRect];
    mw.bodySplit = bodyPanes.splitView;
    mw.bodySplit.identifier = @"map.body.split";
    mw.bodySplit.vertical = YES;
    mw.bodySplit.dividerStyle = NSSplitViewDividerStyleThin;
    sidebarItem = item(holder(sidebar, NSRectEdgeMaxX, leastSidebar), kHoldSides, leastSidebar);
    sidebarItem.maximumThickness = std::max(kSidebarMost, leastSidebar);
    middleItem = item(middlePanes, kHoldMap, kMapLeastWidth);
    selectedItem = item(holder(selected, NSRectEdgeMinX, kSelectedLeast), kHoldSides, kSelectedLeast);
    bodyPanes.splitViewItems = @[ sidebarItem, middleItem, selectedItem ];
    // A child of the Map's content (the panel host's view controller), which its own window or a console frame holds: it goes with
    // the content into a console frame and back.
    [mw.host.content addChildViewController:bodyPanes];
    return bodyPanes.view;
}

NSSize panesLeastSize() {
    return NSMakeSize(leastSidebar + kMapLeastWidth + kSelectedLeast + 2 * mw.bodySplit.dividerThickness,
                      kMapLeastHeight + kListLeast + mw.middleSplit.dividerThickness);
}

CGFloat panesKeptWidth() {
    return keptSidebar() + kMapLeastWidth + keptSelected() + 2 * mw.bodySplit.dividerThickness;
}

#pragma mark - Cards and columns of the panes

ADIFCard *sectionCard(NSString *name, NSString *title, NSString *symbol, NSView *body) {
    ADIFCard *card = [[ADIFCard alloc] initWithIdentifier:[@"map.group." stringByAppendingString:name] title:title symbol:symbol body:body level:0];
    card.header.identifier = [@"map.section." stringByAppendingString:name];
    if (!mw.sectionCards) mw.sectionCards = [NSMutableDictionary dictionary];
    mw.sectionCards[name] = card;
    std::set<std::string> listed;  // closed at first: those opened; else those closed
    for (const std::string &n : (closedAtFirst(name) ? settings::mapSectionsOpen : settings::mapSectionsClosed).items()) listed.insert(n);
    card.open = closedAtFirst(name) ? listed.count(ADIFStd(name)) > 0 : !listed.count(ADIFStd(name));
    card.onToggle = ^(BOOL open) { setSectionOpen(name, open); };
    return card;
}

ADIFCardColumn *cardColumn(NSArray<NSView *> *cards, const settings::Text *kept) {
    ADIFCardColumn *column = [ADIFCardColumn columnWithCards:(NSArray<ADIFCard *> *)cards spacing:8];
    column.edgeInsets = NSEdgeInsetsMake(10, 8, 16, 8);
    for (NSView *v in cards) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor constant:-16].active = YES;
    NSString *prefix = @"map.group.";
    NSMutableArray<NSString *> *saved = [NSMutableArray array];
    for (const std::string &n : kept->items()) [saved addObject:[prefix stringByAppendingString:ADIFString(n)]];
    [column arrangeInOrder:saved];
    NSArray<NSString *> *original = column.defaultOrder;
    column.onReorder = ^(NSArray<NSString *> *order) {
        std::string names;
        if (![order isEqualToArray:original])
            for (NSString *ident in order) names += (names.empty() ? "" : ",") + ADIFStd([ident substringFromIndex:prefix.length]);
        kept->set(names);
    };
    return column;
}

NSView *scrollingPane(NSView *content, NSString *ident, BOOL sidebar) {
    ADIFMapColumnView *doc = [[ADIFMapColumnView alloc] initWithFrame:NSZeroRect];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:content];
    NSScrollView *scroll = [[ADIFCardScrollView alloc] initWithFrame:NSZeroRect];
    // A card dropped below the cards is dropped on them.
    if ([content isKindOfClass:ADIFCardColumn.class]) ((ADIFCardScrollView *)scroll).column = (ADIFCardColumn *)content;
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.documentView = doc;
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    NSVisualEffectView *pane = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, 280, 400)];
    pane.material = sidebar ? NSVisualEffectMaterialSidebar : NSVisualEffectMaterialContentBackground;
    pane.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    pane.identifier = ident;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [pane addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [content.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
        [content.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [doc.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
        [doc.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
        [scroll.topAnchor constraintEqualToAnchor:pane.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:pane.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:pane.trailingAnchor],
    ]];
    return pane;
}

}  // namespace map
