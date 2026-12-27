// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window: see Console.h. Its parts: the panels by their ids, the window, its settings, its views, opening and closing,
// the panels' hosts adopted into frames and the frames' actions, the Operating view's layouts and Layout Options, the
// frames' tree (split views, their sizes, VoiceOver told of a change), and the calls Console.h declares.
#import "Windowing/Console.h"

#import "Foundation/L10n.h"
#import "UI/Night.h"
#import "Windowing/ConsoleFrame.h"
#import "Windowing/ConsoleToolbar.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowFrames.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Theme.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Observe.h"
#import "Foundation/Timers.h"
#import "UI/Presenting.h"
#include "adif_layout.h"
#include "adif_needs.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <functional>
#include <map>
#include <set>
#include <vector>

namespace {

const CGFloat kStatusHeight = 22;
std::string gStatus;
// Each panel's section of the status bar (console::setSection), by its id: shown while the panel is in front in a frame.
struct StatusSection {
    std::string brief, full;
    int severity = -1;
};
std::map<std::string, StatusSection> gSections;

namespace layout = adif::layout;

#pragma mark - The panels

// By the ids the console's layouts use (adif_layout.h), from the panel table (Panels.h).

// The order the console arranges and gives back its panels in: the layouts' (adif::layout::knownPanels()). It opens them in it too,
// but New QSO first (openPreset:).
const std::vector<std::string> &inOrder() { return layout::knownPanels(); }

// Each stack of a tree, in order (left to right, top to bottom).
void stacksOf(const layout::Node &n, std::vector<const layout::Node *> &out) {
    if (n.kind == layout::Node::Kind::Stack) {
        if (!n.panels.empty()) out.push_back(&n);
        return;
    }
    for (const layout::Node &c : n.children) stacksOf(c, out);
}

// A tree's shape: its splits and stacks, without shares or which tab is in front (rebuilt only when it changes).
std::string shapeOf(const layout::Node &n) {
    if (n.kind == layout::Node::Kind::Stack) {
        std::string out = "[";
        for (const std::string &p : n.panels) out += p + ",";
        return out + "]";
    }
    std::string out = n.kind == layout::Node::Kind::Row ? "R(" : "C(";
    for (const layout::Node &c : n.children) out += shapeOf(c);
    return out + ")";
}

// The node at a path of child indexes ("0.2.1"), or nullptr.
layout::Node *nodeAt(layout::Node &root, NSString *path) {
    layout::Node *n = &root;
    for (NSString *part in [path componentsSeparatedByString:@"."]) {
        if (!part.length) continue;
        NSInteger i = part.integerValue;
        if (n->kind == layout::Node::Kind::Stack || i < 0 || (size_t)i >= n->children.size()) return nullptr;
        n = &n->children[(size_t)i];
    }
    return n;
}

// Keeps `text`, what this build writes, under a layout's key, unless the key keeps a layout of another version, a newer build's:
// that stays as it is (adif_layout.h, keep), so it survives a run of this build.
void keepLayoutText(const settings::Text &key, const std::string &text) { key.set(layout::keep(key.get(), text)); }

// Shown, as the Panels menu shows it: opened (into its frame when the console holds its place), or brought forward.
void openPanel(NSString *panel) {
    if (panel) panels::setShown(panel.UTF8String, true);
}

// What each of Layout Options' Resets puts back, said as its item's tooltip.
NSString *layoutResetTip() {
    return T(@"The layout chosen as it comes: your changes to it (its panels, tabs, splits, frame sizes and its panels' own windows) forgotten");
}
NSString *toolsResetTip() {
    return T(@"Every tool window and Settings centred at its first size: where you left them forgotten. They belong to no layout.");
}

// The panels' calls (setApplyPanesHandler, setListSuppressedHandler, setActivationCalls): the shell's, which may name the panels.
void (^gApplyPanes)(void);
void (^gSetListSuppressed)(bool on);
console::ActivationCalls gActivationCalls;

}  // namespace

NSString *const ADIFViewChangedNotification = @"ADIFViewChangedNotification";

#pragma mark - The class of the window

@interface ADIFConsoleWindow : NSWindow
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@property(nonatomic, weak) id<ADIFPanelButtons> panelButtons;  // the toolbar's panel buttons: their right-click and their drag
@end

@implementation ADIFConsoleWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.keyEquivalent && self.keyEquivalent(event)) return YES;
    return [super performKeyEquivalent:event];
}
// A press on a panel button of the toolbar: let go on the button, however the pointer moved within it, its click, done here (press:)
// and not given back to AppKit to track after the fact; carried off the button, the panel's drag (ConsoleToolbar.mm's dragPanel:, dropped on a frame). Its
// own tracking until then, as AppKit's controls track a press: the events taken from the queue while the button is held.
- (void)track:(NSString *)panel from:(NSView *)control after:(NSEvent *)down {
    const NSPoint start = down.locationInWindow;
    while (NSEvent *next = [self nextEventMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp
                                             untilDate:NSDate.distantFuture
                                                inMode:NSEventTrackingRunLoopMode
                                               dequeue:YES]) {
        if (next.type == NSEventTypeLeftMouseUp) {
            const bool near = std::hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y) < 4;
            if (near || [[self.panelButtons panelAt:next control:nil] isEqual:panel]) [self.panelButtons press:panel];
            return;
        }
        if (std::hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y) >= 4 &&
            ![[self.panelButtons panelAt:next control:nil] isEqual:panel]) {
            return [self.panelButtons dragPanel:panel from:control event:next];
        }
    }
}

// A right-click or Control-click anywhere on a frame's header shows the header's menu (its menuForEvent:), over its controls too:
// left to them, a pop-up opens its own menu on a Control-click and a label or the tabs keep a right-click from the header. On a panel
// button of the toolbar, that button's menu (Show or Hide, Place ▸); a press there is its click or its drag (track:from:after:).
- (void)sendEvent:(NSEvent *)event {
    BOOL menuClick = event.type == NSEventTypeRightMouseDown ||
                     (event.type == NSEventTypeLeftMouseDown && (event.modifierFlags & NSEventModifierFlagControl));
    if (self.panelButtons && (menuClick || event.type == NSEventTypeLeftMouseDown)) {
        NSView *control = nil;
        if (NSString *panel = [self.panelButtons panelAt:event control:&control]) {
            if (menuClick) return (void)[NSMenu popUpContextMenu:[self.panelButtons menuForPanel:panel] withEvent:event forView:control];
            const NSEventModifierFlags held = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption |
                                                                     NSEventModifierFlagShift);
            if (!held) return [self track:panel from:control after:event];
        }
    }
    NSView *content = self.contentView;
    if (menuClick && content.superview) {
        NSView *header = [content hitTest:[content.superview convertPoint:event.locationInWindow fromView:nil]];
        while (header && ![header isKindOfClass:ADIFConsoleHeader.class]) header = header.superview;
        if (NSMenu *menu = [header menuForEvent:event]) {
            [NSMenu popUpContextMenu:menu withEvent:event forView:header];
            return;
        }
    }
    [super sendEvent:event];
}
@end

@interface ADIFConsole : NSObject <NSWindowDelegate, NSSplitViewDelegate, NSMenuDelegate, NSMenuItemValidation>
@property(nonatomic, readonly) BOOL active;
@property(nonatomic, readonly) NSWindow *host;
+ (instancetype)shared;
- (void)showView:(layout::View)view;
- (NSMenuItem *)optionsMenuItem;
- (void)retitleMenu;
- (void)closeLayout;
- (void)presetChosen:(NSMenuItem *)sender;
- (BOOL)shows:(NSString *)panel;
- (void)setStatus:(NSString *)text;
- (void)showSections;
- (BOOL)apart:(NSString *)panel;
- (void)fillPlace:(NSMenu *)menu panel:(NSString *)panel target:(id)target action:(SEL)action;
- (BOOL)place:(NSString *)panel beside:(NSString *)front side:(int)side;
- (BOOL)add:(NSString *)panel;
@end

// The window in one of its views. The Operating view's arrangement (adif::layout; saved as `consoleLayout`, and the preset it came from as
// `consoleLayoutPreset`; a saved layout of another version, a newer build's, is read as nothing and kept as it is) is chosen and changed;
// the other views each have their own (layout::fixedIn): the World Map's and the Logbook's frames can only be sized, Activation's are
// changed as the Operating view's are and kept as you left them (`consoleLayoutsAdjusted`, by its view's id). What the window shows is a
// tree of split views whose leaves are frames, one per stack of panels. Each panel's content is a view controller in its panel host
// (PanelHost.h): adopted, it is a child of the window's and its view sits in its frame (the front one of a stack shows; the others wait
// behind their tabs), and the panel shows, hides and is asked through its host. Only what has been adopted is shown; a panel in the
// arrangement that hasn't opened yet (New QSO before an activation's log exists) takes its place when it opens. A panel not in the
// arrangement is given a frame by its toolbar button (add:); opened by anything else it is a window of its own, unless it was
// closed from the Operating view: then it goes back to its place there (kept in the arrangement). Each layout keeps your changes to it (Restore Default Layout forgets them), and the frames are kept at least as big as
// their panels need.
@implementation ADIFConsole {
    ADIFConsoleWindow *_host;
    NSView *_treeHolder, *_status;
    NSLayoutConstraint *_treeOverStatus, *_treeToFoot;  // one at a time: the status bar shown, or not (enter:)
    NSTextField *_statusText, *_statusClock;
    NSStackView *_sections;  // the status bar's sections, one for each panel in front that has one (showSections)
    id<ADIFTicking> _clock;  // the status bar's clock on the clocks' shared tick (ui::onTheSecond) while the console is open
    layout::View _view;           // the view the window is in, or was last in
    layout::Arrangement _layout;  // the Operating view's, whichever view shows; its panes and its panels' own windows are every view's
    layout::Arrangement _fixed;   // the arrangement of the view the window is in, when that is not the Operating view (its own)
    // Each layout as you changed it, by its id, and Activation's by its view's (`consoleLayoutsAdjusted`).
    std::map<std::string, layout::Arrangement> _adjusted;
    std::string _presetId;  // the layout it started from, built in or yours ("mine:" and its name); Layout Options ticks it
    std::vector<layout::Named> _mine;  // your own layouts (Save Layout As...), kept as `consoleLayouts`
    BOOL _rebuilding;
    BOOL _loaded;
    BOOL _active, _batching, _closing, _sizing, _saveQueued;
    BOOL _front;  // the window has the keyboard (key)
    std::string _builtShape;  // the tree the frames were built for
    NSView *_root;            // the frames' tree
    NSMutableArray<ADIFConsoleFrame *> *_frames;               // one per stack shown, in order
    NSMutableDictionary<NSString *, NSView *> *_content;   // the adopted panels' views, by id, while in the console
    NSMapTable<NSString *, ADIFPanelHost *> *_hosts;       // the adopted panels' hosts, by id, while in the console (PanelHost.h)
    NSMutableSet<NSString *> *_apart;  // the panels opened in windows of their own from the console (openInWindow:), until those close
    NSMapTable<NSView *, NSNumber *> *_shares;             // each frame's or split's share of its split
    NSMenu *_optionsMenu;
    NSMenuItem *_optionsMenuItem;
    ADIFConsoleToolbar *_toolbar;  // its window's (ConsoleToolbar.h)
    NSArray<NSMenuItem *> *_viewItems;    // the plugin's menu's commands for the views (setViewItems:)
    NSMutableSet<NSMenuItem *> *_keyed;  // those with a view's key now
    NSMapTable<ADIFConsoleFrame *, NSString *> *_told;  // what VoiceOver was last told each frame holds, and where (tellLayoutChanged)
    NSInteger _rebuilds, _layoutPosts;                   // for the tests: rebuilds run, and layout changes told
    NSArray<ADIFConsoleFrame *> *_layoutElements;        // the frames the last layout change named
}

+ (instancetype)shared {
    static ADIFConsole *ws;
    if (!ws) ws = [[ADIFConsole alloc] init];
    return ws;
}

- (BOOL)active { return _active; }
- (layout::View)view { return _view; }
- (BOOL)keeps:(NSString *)panel { return [self keepsPanels] && layout::inConsole(_fixed, panel.UTF8String); }
- (NSWindow *)host { return _host; }

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _content = [NSMutableDictionary dictionary];
    _hosts = [NSMapTable strongToWeakObjectsMapTable];
    _shares = [NSMapTable weakToStrongObjectsMapTable];
    _told = [NSMapTable weakToStrongObjectsMapTable];
    _frames = [NSMutableArray array];
    _apart = [NSMutableSet set];
    _view = layout::View::Operating;
    __weak ADIFConsole *me = self;
    ui::observe(ADIFPanelClosedNotification, nil, self, ^(NSNotification *note) { [me closedApart:note.object]; });
    return self;
}

// The window is open in a view that keeps its panels: the World Map or the Logbook.
- (BOOL)keepsPanels {
    return _active && layout::keepsPanels(_view);
}

// The window is open in Activation, whose own arrangement is changed as the Operating view's is.
- (BOOL)inActivation {
    return _active && _view == layout::View::Activation;
}

// The arrangement the window shows, and the one a frame's change changes: its view's own, else the Operating view's (a closed
// window's, whichever view it was in).
- (layout::Arrangement *)arranged {
    return _active && _view != layout::View::Operating ? &_fixed : &_layout;
}

// In the arrangement, and adopted: showing (in front, or behind a tab).
- (BOOL)shows:(NSString *)panel {
    return panel && _content[panel] && layout::inConsole(*[self arranged], panel.UTF8String);
}

// The panels showing.
- (std::set<std::string>)panelsShown {
    std::set<std::string> out;
    for (const std::string &id : inOrder())
        if ([self shows:ADIFString(id)]) out.insert(id);
    return out;
}

// What has been adopted, of what the arrangement holds: the tree shown.
- (layout::Arrangement)shownLayout {
    std::vector<std::string> adopted;
    for (NSString *panel in _content) adopted.push_back(panel.UTF8String);
    return layout::tidy(*[self arranged], adopted);
}

// The built-in layout of a Layout Options item, by its tag.
- (const layout::Preset *)presetOf:(NSInteger)index {
    return index >= 0 && (size_t)index < layout::offered().size() ? layout::offered()[(size_t)index] : nullptr;
}

#pragma mark - Settings

// Once: the saved arrangement, else one built from the settings an earlier version kept before arrangements (layoutPreset,
// layoutItemsV3: layout::migrate).
- (void)loadSettings {
    if (_loaded) return;
    _loaded = YES;
    std::string saved = settings::consoleLayout.get();
    std::optional<layout::Arrangement> a = saved.empty() ? std::nullopt : layout::read(saved);
    _layout = a ? *a : layout::migrate(settings::readerOf({&settings::layoutPreset.spec, &settings::layoutItemsV3.spec, &settings::mapSidebar.spec,
                                                           &settings::mapList.spec, &settings::mapSelected.spec}));
    _mine = layout::readNamed(settings::consoleLayouts.get());
    _adjusted = layout::readAdjusted(settings::consoleLayoutsAdjusted.get());
    _presetId = settings::consoleLayoutPreset.get();
    bool moved = [self takeStyleLayouts];
    if (!saved.empty() && ![self arrangementFor:_presetId]) _presetId.clear();  // yours, since deleted: none ticked
    if (saved.empty() && !layout::preset(_presetId) && settings::layoutPreset.text().empty() && settings::layoutItemsV3.text().empty()) {
        _presetId = layout::offered()[0]->id;  // nothing kept by any version: the first offered
        _layout = *[self adjustedFor:_presetId];
    } else if (saved.empty() && !layout::preset(_presetId)) {
        _presetId = layout::standardPreset(settings::layoutPreset.get()).id;  // migrate's
    }
    if ([self takeOffered] && !saved.empty()) moved = true;  // with nothing saved it is found again each time, until there is
    // The Map's panes as an earlier version kept them, settings of their own (mapSidebar, mapList, mapSelected): moved into the
    // arrangement, once.
    static const std::pair<const settings::Flag *, const char *> kOldPanes[] = {
        {&settings::mapSidebar, "sidebar"}, {&settings::mapList, "list"}, {&settings::mapSelected, "selected"}};
    for (const auto &[kept, pane] : kOldPanes) {
        std::string v = kept->text();
        if (v != "0" && v != "1") continue;
        _layout = layout::setPane(_layout, layout::kMap, pane, v == "1");
        kept->clear();
        moved = true;
    }
    if (moved) [self saveSettings];
}

// Once: each operating style's own layout, as an earlier version's Save kept it (consoleStyleLayout<Style>), a layout of yours named
// for its style ("Social (yours)"), with what was changed in it since; the one in force stays in force. The entries stay in the file,
// for that version. One that can't be read, a newer build's, is left; so are they all while your layouts are a newer build's.
- (BOOL)takeStyleLayouts {
    if (settings::consoleStyleLayoutsMoved.get()) return NO;
    if (layout::savedAs(settings::consoleLayouts.get()) == layout::Saved::anotherVersion) return NO;
    // The styles an earlier version had: each one's id, and its name.
    static const std::pair<const char *, NSString *> kStyles[] = {
        {"social", N(@"Social")}, {"chasing", N(@"Chasing")}, {"contest", N(@"Contest")}, {"portable", N(@"Portable")}};
    BOOL any = NO;
    for (const auto &[styleId, title] : kStyles) {
        std::string id(styleId), key = id;
        key[0] = (char)std::toupper((unsigned char)key[0]);
        std::optional<layout::Arrangement> own = layout::read(settings::consoleStyleLayout.text(key));
        if (!own) continue;
        const std::string plain = TF(@"{style} (yours)", @{@"style" : T(title)}).UTF8String;
        std::string name = plain;
        for (int n = 2; layout::findNamed(_mine, name); ++n) name = plain + " " + std::to_string(n);  // never in place of one of yours
        _mine = layout::saveNamed(_mine, name, *own);
        const std::string was = "style:" + id, now = "mine:" + name;
        if (auto it = _adjusted.find(was); it != _adjusted.end()) {
            _adjusted[now] = it->second;
            _adjusted.erase(was);
        }
        if (_presetId == was) _presetId = now;
        any = YES;
    }
    if (!any) return NO;
    keepLayoutText(settings::consoleLayouts, layout::writeNamed(_mine));
    keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
    settings::consoleStyleLayoutsMoved.set(true);
    return YES;
}

// A console left in a built-in layout no longer offered (layout::successor): the one offered for its task in its place, the Map's
// panes and the panels' own windows as they were. What was changed in the layouts no longer offered goes with them, but the Activation
// view's arrangement as you left it, kept by its id.
- (BOOL)takeOffered {
    const std::string activation = layout::idOf(layout::View::Activation);
    for (auto it = _adjusted.begin(); it != _adjusted.end();) {
        if (it->first == activation) {
            ++it;
            continue;
        }
        const std::string now = layout::successor(it->first);
        it = now.empty() || now == it->first ? std::next(it) : _adjusted.erase(it);
    }
    const std::string now = layout::successor(_presetId);
    if (now.empty() || now == _presetId) return NO;
    const layout::Arrangement was = _layout;
    _layout = *[self adjustedFor:now];
    _layout.panes = was.panes;
    _layout.frames.insert(was.frames.begin(), was.frames.end());
    _presetId = now;
    return YES;
}

// A layout by its id: built in, or yours ("mine:" and its name).
- (const layout::Arrangement *)arrangementFor:(const std::string &)id {
    if (const layout::Preset *p = layout::preset(id)) return &p->arrangement;
    if (id.rfind("mine:", 0) != 0) return nullptr;
    const layout::Named *n = layout::findNamed(_mine, id.substr(5));
    return n ? &n->arrangement : nullptr;
}

- (void)saveSettings {
    // An arrangement saved by a newer build (another version) stays as it is, and the layout it came from with it.
    if (layout::savedAs(settings::consoleLayout.get()) != layout::Saved::anotherVersion) {
        settings::consoleLayout.set(layout::write(_layout));
        settings::consoleLayoutPreset.set(_presetId);
    }
    [self noteAdjusted];
    if ([self inActivation]) {  // its own arrangement, as you left it
        [self keepFixed];
        keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
    }
    [self showLayoutInForce];  // every change of the layout in force is saved here
}

// The toolbar's layout menu names the layout in force: a built-in one by its name, yours by your name for it, none (yours deleted
// while in force) as Layout Options; its tooltip says what it is for.
- (void)showLayoutInForce {
    if (!_toolbar) return;
    NSString *name = T(@"Layout Options"), *tip = name;
    if (const layout::Preset *p = layout::preset(_presetId)) {
        name = T(@(p->name));
        tip = T(@(p->description));
    } else if (_presetId.rfind("mine:", 0) == 0) {
        name = ADIFString(_presetId.substr(5));
    }
    [_toolbar showLayout:name tip:tip];
}

// A layout as you changed it, else as it comes (built in, or yours as saved).
- (const layout::Arrangement *)adjustedFor:(const std::string &)id {
    auto it = _adjusted.find(id);
    return it != _adjusted.end() ? &it->second : [self arrangementFor:id];
}

// The console as the layout it came from has it now: kept for that layout, or forgotten when it
// is as the layout comes (a built-in layout's panes aside: they stay as they are). An empty
// console (its last frame closed) changes nothing but where the panels' own windows were left.
- (void)noteAdjusted {
    if (_presetId.empty() || !_loaded) return;
    const layout::Arrangement *base = [self arrangementFor:_presetId];
    if (!base) return;
    layout::Arrangement now = _layout, plain = *base;
    if (layout::shown(_layout).empty()) {
        now = *[self adjustedFor:_presetId];
        now.frames = _layout.frames;
    }
    if (layout::preset(_presetId)) plain.panes = now.panes;
    auto it = _adjusted.find(_presetId);
    bool changed = now == plain ? it != _adjusted.end() : it == _adjusted.end() || it->second != now;
    if (!changed) return;
    if (now == plain) _adjusted.erase(it);
    else _adjusted[_presetId] = now;
    keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
}

// Restore Default Layout: the chosen layout's original or saved arrangement, with changes forgotten, its panels' own windows' places
// among them. Task windows belong to no layout: Reset Tool Windows is theirs.
- (void)resetLayout:(id)sender {
    [self loadSettings];
    windowing::settleFrames();  // a window just moved is in what is forgotten
    if ([self inActivation]) return [self restoreActivation];
    if (!_adjusted.erase(_presetId)) return;
    keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
    if (_active) {
        [self applyPreset:_presetId];
    } else {
        [self takePreset:_presetId];
        [self saveSettings];
        windowing::placePanelWindows();
    }
    windowing::resetPanelWindows();
}

// Restore Default Layout in Activation: its five panels in their places at their first sizes, what you changed forgotten; a panel of
// theirs in a window of its own comes back, the others it held put away.
- (void)restoreActivation {
    const std::set<std::string> was = [self panelsShown];
    [self forgetAdjusted:layout::idOf(layout::View::Activation)];
    _fixed = *layout::fixedIn(layout::View::Activation);
    [_apart removeAllObjects];
    _builtShape.clear();
    [self arrangeFrom:was];
}

// Reset Tool Windows: each task window and Settings centred at its first size, whatever the layout.
- (void)resetToolWindows:(id)sender {
    windowing::resetToolWindows();
}

- (void)forgetAdjusted:(const std::string &)id {
    if (_adjusted.erase(id)) keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
}

// While a divider is dragged: saved once it rests.
- (void)queueSave {
    if (_saveQueued) return;
    _saveQueued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_saveQueued = NO;
        [self saveSettings];
        keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(self->_adjusted));  // Activation's too (keepFixed)
    });
}

// The arrangement of the view the window is in, not the Operating view (the World Map's and the Logbook's sizes, Activation's as you
// changed it): kept by its id with the layouts you changed, or forgotten when it is as it comes.
- (void)keepFixed {
    const std::string id = layout::idOf(_view);
    if (_fixed == *layout::fixedIn(_view)) _adjusted.erase(id);
    else _adjusted[id] = _fixed;
}

#pragma mark - The window and its status bar

- (void)makeHost {
    if (_host) return;
    _host = [[ADIFConsoleWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1280, 800)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    _host.identifier = @"console.window";
    _host.titleVisibility = NSWindowTitleHidden;  // the view switcher says the view; the title is the Window menu's and VoiceOver's
    // Its toolbar, before its frame is set: a window takes a toolbar by growing round its content, and the frame kept is the whole
    // window's. Unified with the title bar (11.0).
    [self optionsMenuItem];
    _toolbar = [[ADIFConsoleToolbar alloc] initWithLayouts:_optionsMenu];
    _host.toolbarStyle = NSWindowToolbarStyleUnified;
    _host.toolbar = [_toolbar toolbarFor:_view];
    [self showLayoutInForce];
    _host.releasedWhenClosed = NO;
    _host.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    _host.autorecalculatesKeyViewLoop = YES;
    _host.delegate = self;
    theme::host(_host);  // the console themes its frames, once
    __weak ADIFConsole *me = self;
    _host.keyEquivalent = ^BOOL(NSEvent *e) { return [me keyEquivalent:e]; };
    ((ADIFConsoleWindow *)_host).panelButtons = _toolbar;
    [_host setFrameUsingName:@"ADIFLoggingLayout"];  // on the screen it was last on, which it fills as it opens (fillScreen)
    [_host setFrameAutosaveName:@"ADIFLoggingLayout"];

    NSView *root = _host.contentView;
    _treeHolder = [[NSView alloc] initWithFrame:NSZeroRect];
    _treeHolder.translatesAutoresizingMaskIntoConstraints = NO;
    // The status bar: the log and what was last done on the left, then the sections of the panels shown (showSections), the UTC
    // time on the right.
    NSView *status = _status = [[NSView alloc] initWithFrame:NSZeroRect];
    status.translatesAutoresizingMaskIntoConstraints = NO;
    NSBox *statusRule = [[NSBox alloc] initWithFrame:NSZeroRect];
    statusRule.boxType = NSBoxSeparator;
    statusRule.translatesAutoresizingMaskIntoConstraints = NO;
    _statusText = [NSTextField labelWithString:gStatus.empty() ? @"" : ADIFString(gStatus)];
    _statusText.font = theme::small();
    _statusText.textColor = theme::faint();
    _statusText.lineBreakMode = NSLineBreakByTruncatingTail;
    _statusText.identifier = @"console.status";
    _statusText.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusText setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_statusText setContentHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationHorizontal];
    _sections = [NSStackView stackViewWithViews:@[]];
    _sections.spacing = 16;
    _sections.identifier = @"console.sections";
    _sections.translatesAutoresizingMaskIntoConstraints = NO;
    [_sections setContentHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationHorizontal];
    _statusClock = [NSTextField labelWithString:@""];
    _statusClock.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
    _statusClock.textColor = theme::faint();
    _statusClock.identifier = @"console.clock";
    _statusClock.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusClock setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_statusClock setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    for (NSView *v in @[ statusRule, _statusText, _sections, _statusClock ]) [status addSubview:v];
    [root addSubview:_treeHolder];
    [root addSubview:status];
    _treeOverStatus = [_treeHolder.bottomAnchor constraintEqualToAnchor:status.topAnchor constant:-theme::kMargin];
    _treeToFoot = [_treeHolder.bottomAnchor constraintEqualToAnchor:root.bottomAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [_treeHolder.topAnchor constraintEqualToAnchor:root.topAnchor],
        [_treeHolder.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_treeHolder.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        _treeOverStatus,
        [status.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [status.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [status.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [status.heightAnchor constraintEqualToConstant:kStatusHeight],
        [statusRule.topAnchor constraintEqualToAnchor:status.topAnchor],
        [statusRule.leadingAnchor constraintEqualToAnchor:status.leadingAnchor],
        [statusRule.trailingAnchor constraintEqualToAnchor:status.trailingAnchor],
        [_statusText.leadingAnchor constraintEqualToAnchor:status.leadingAnchor constant:theme::kMargin],
        [_statusText.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
        [_sections.leadingAnchor constraintEqualToAnchor:_statusText.trailingAnchor constant:16],
        [_sections.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
        [_statusClock.leadingAnchor constraintGreaterThanOrEqualToAnchor:_sections.trailingAnchor constant:theme::kSpacing],
        [_statusClock.trailingAnchor constraintEqualToAnchor:status.trailingAnchor constant:-theme::kMargin],
        [_statusClock.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
    ]];
}

// As it opens, the window fills the screen it was last on (its visible part, beside the menu bar and the Dock), whatever size it was
// left at; a size set while it is open stays until it closes, and full screen stays as it is.
- (void)fillScreen {
    if (_host.styleMask & NSWindowStyleMaskFullScreen) return;
    if (NSScreen *screen = _host.screen ?: NSScreen.mainScreen) [_host setFrame:screen.visibleFrame display:NO];
}

// The room under the frames: the status bar's and its margin, or none in the view without it.
- (CGFloat)footHeight {
    return _status.hidden ? 0 : kStatusHeight + theme::kMargin;
}

// Command-1 to Command-4, the views' in the switcher's order while this window is in front. By the digit the key gives, so the
// keypad's too, and with Shift where the digits need it (a French keyboard's).
- (BOOL)viewKey:(NSEvent *)event {
    const NSEventModifierFlags held = NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl;
    NSString *key = event.charactersIgnoringModifiers;
    if ((event.modifierFlags & held) != NSEventModifierFlagCommand || key.length != 1) return NO;
    const int at = [key characterAtIndex:0] - '1';
    if (at < 0 || at >= (int)layout::kViews.size()) return NO;
    [self showView:layout::kViews[(size_t)at]];
    return YES;
}

- (BOOL)keyEquivalent:(NSEvent *)event {
    if ([self viewKey:event]) return YES;
    NSView *responder = [_host.firstResponder isKindOfClass:NSView.class] ? (NSView *)_host.firstResponder : nil;
    for (NSString *key in _content) {
        if (!responder || ![responder isDescendantOf:_content[key]]) continue;
        if ([[_hosts objectForKey:key] keyEquivalent:event]) return YES;  // its panel's (the Map's shortcuts), through its host
        if ([_content[key] performKeyEquivalent:event]) return YES;
        // Return and Escape belong to the frame with the focus, not to another frame's buttons.
        NSString *k = event.charactersIgnoringModifiers;
        return k.length == 1 && ([k characterAtIndex:0] == '\r' || [k characterAtIndex:0] == 27);
    }
    // In a view of one panel its shortcuts work wherever the keyboard is in the window (the Map's Find, in the toolbar), as in the
    // panel's own window.
    return [self keepsPanels] && _hosts.count == 1 && [_hosts.objectEnumerator.nextObject keyEquivalent:event];
}

#pragma mark - The views

// The window in `view`: the arrangement it shows, its toolbar, its status bar and its title. Its frames are the caller's to put right
// (arrangeFrom:, or openView: as the window opens): they are made anew, as a view that keeps its panels has frames of another kind.
// Activation's own arrangement comes back as you left it; the others' frames at the sizes you left them.
- (void)enter:(layout::View)view {
    _view = view;
    if (const layout::Arrangement *own = layout::fixedIn(view)) {
        auto it = _adjusted.find(layout::idOf(view));
        const layout::Arrangement *kept = it == _adjusted.end() ? nullptr : &it->second;
        _fixed = layout::keepsPanels(view) ? layout::asLeft(*own, kept) : layout::asChanged(*own, kept);
    }
    _builtShape.clear();
    [self placeToolbar];
    const BOOL bar = view != layout::View::WorldMap;  // the Map has a footer of its own
    _status.hidden = !bar;
    (bar ? _treeToFoot : _treeOverStatus).active = NO;  // before the other, never both
    (bar ? _treeOverStatus : _treeToFoot).active = YES;
    [self titleWindow];
    [self followViewItems];
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFViewChangedNotification object:nil];
}

// The plugin's menu's commands for the views: the one the open window is in ticked, and each its view's key while the window is in
// front (its keyEquivalent: takes the key; elsewhere the digits are Nextpad++'s, its tabs'), but one with a shortcut of its own.
- (void)setViewItems:(NSArray<NSMenuItem *> *)items {
    _viewItems = items;
    _keyed = [NSMutableSet set];
    [self followViewItems];
}

- (void)followViewItems {
    const BOOL front = _active && _front;
    [_viewItems enumerateObjectsUsingBlock:^(NSMenuItem *mi, NSUInteger i, BOOL *) {
        mi.state = _active && i == (NSUInteger)_view ? NSControlStateValueOn : NSControlStateValueOff;
        NSString *key = [NSString stringWithFormat:@"%lu", (unsigned long)i + 1];
        if (front && !mi.keyEquivalent.length) {
            mi.keyEquivalent = key;
            mi.keyEquivalentModifierMask = NSEventModifierFlagCommand;
            [_keyed addObject:mi];
        } else if (!front && [_keyed containsObject:mi]) {
            if ([mi.keyEquivalent isEqualToString:key] && mi.keyEquivalentModifierMask == NSEventModifierFlagCommand) mi.keyEquivalent = @"";
            [_keyed removeObject:mi];
        }
    }];
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    _front = YES;
    [self followViewItems];
}

- (void)windowDidResignKey:(NSNotification *)notification {
    _front = NO;
    [self followViewItems];
}

// The window resized, by a drag or by code: no frame left below its least size (fitFrames). The split views share a resize out in
// proportion, which at the window's least size would leave a narrow frame (New QSO's third) short of its least, its content scrolled.
- (void)windowDidResize:(NSNotification *)notification {
    if (notification.object != _host || !_active || !_root || _batching || _closing || _rebuilding || _sizing) return;
    [_host.contentView layoutSubtreeIfNeeded];
    [self fitFrames:_root];
}

// The window's toolbar: the one its view's panel gives it (the Map's controls, the view switcher first), once the panel is in the
// window; else the view's own.
- (void)placeToolbar {
    ADIFPanelHost *panel = [self keepsPanels] ? [_hosts objectForKey:@(layout::mainPanel(_view))] : nil;
    NSToolbar *toolbar = (panel.viewToolbar ? panel.viewToolbar() : nil) ?: [_toolbar toolbarFor:_view];
    if (_host.toolbar == toolbar) return;
    const NSRect was = _host.frame;
    _host.toolbar = toolbar;
    if (!NSEqualRects(_host.frame, was)) [_host setFrame:was display:NO];  // a toolbar may move a window's edge
}

// The window's title: its view and the log ("World Map — field.adi"), in the language now chosen.
- (void)titleWindow {
    if (!_host) return;
    NSString *title = TF(@"{view} — {log}", @{@"view" : T(@(layout::nameOf(_view))), @"log" : ADIFString(adifhost::documentName())});
    if (![_host.title isEqualToString:title]) _host.title = title;
}

// What the window showed (`was`) and its arrangement no longer holds put away, what it now holds opened into its place, and the frames
// built.
- (void)arrangeFrom:(const std::set<std::string> &)was {
    _batching = YES;
    for (const std::string &id : inOrder()) {
        NSString *panel = ADIFString(id);
        bool in = layout::inConsole(*[self arranged], id);
        if (was.count(id) && !in) {
            [[_hosts objectForKey:panel] putAwayInConsole];
            [self disown:panel];
        } else if (!was.count(id) && in && ![_apart containsObject:panel]) {
            openPanel(panel);
        }
    }
    _batching = NO;
    windowing::placePanelWindows();  // the panels in windows of their own, where the layout in force has them; task windows stay
    [self rebuild];
    ADIFPanelShownChanged();
}

// A view chosen: the window opened in it, or put in it and brought forward. A panel of the view's in a window of its own comes back
// into it. New QSO may refuse a document that isn't a log (it says why): its place then waits for it.
- (void)showView:(layout::View)view {
    if (!_active) return (void)[self openView:view layout:"" allowEmptyQso:YES];
    const std::set<std::string> was = [self panelsShown];
    const bool another = view != _view;
    windowing::settleFrames();  // a panel's window just moved was left there, before it is taken in
    for (ADIFPanelHost *h in _hosts.objectEnumerator) [h keepResponder];  // where the keyboard is, for the view it comes back to
    [_apart removeAllObjects];
    if (another) [self enter:view];
    [self arrangeFrom:was];
    if (another || _host.firstResponder == _host) [self giveKeyboard];  // a frame built anew loses it to the window
    [_host makeKeyAndOrderFront:nil];
}

// The keyboard to the panel the view is for, where it last was in it.
- (void)giveKeyboard {
    NSString *panel = @(layout::mainPanel(_view));
    if ([self shows:panel]) [[_hosts objectForKey:panel] askAgain];
}

#pragma mark - Opening and closing

// Start Logging, Start Contest and Spots & Hunting: the Operating view in its layout, and its own set-up (the shell and
// Tools/Contest.mm do the set-up). The window opened in it, or put in it when it is open.
- (BOOL)openProfile:(const std::string &)layoutId allowEmptyQso:(BOOL)allowEmptyQso {
    if (!_active) return [self openView:layout::View::Operating layout:layoutId allowEmptyQso:allowEmptyQso];
    [self applyPreset:layoutId];
    // New QSO has the keyboard, as when the layout opens the console with it first: one already in the console isn't opened again,
    // and its frame's rebuild took the keyboard from it, so it is asked again for the field it last asked for (its call field as it
    // opens), after the panels opened beside it (the Map asks as it opens). No other rebuild asks again: a request isn't given back later.
    [self giveKeyboard];
    return YES;
}

// A layout's arrangement: a built-in one keeps the panes as they are; yours brings its own.
- (void)takePreset:(const std::string &)id {
    windowing::settleFrames();  // a panel's window just moved was left there in the layout before
    const layout::Arrangement *a = [self adjustedFor:id];
    if (!a) return;
    bool mine = !layout::preset(id);
    auto panes = _layout.panes;
    _layout = *a;
    if (!mine) _layout.panes = panes;
    _presetId = id;
    if (mine && gApplyPanes) gApplyPanes();
}

// The window opened in `view`, the Operating view in the layout `presetId` ("": as it was left).
- (BOOL)openView:(layout::View)view layout:(const std::string &)presetId allowEmptyQso:(BOOL)allowEmptyQso {
    _closing = NO;
    [self loadSettings];
    [_apart removeAllObjects];
    const layout::Arrangement was = _layout;  // put back if New QSO won't open
    const std::string wasId = _presetId;
    const layout::View wasView = _view;
    if (!presetId.empty()) [self takePreset:presetId];
    if (view == layout::View::Operating && layout::shown(_layout).empty())  // nothing left: its layout again
        [self takePreset:[self arrangementFor:_presetId] ? _presetId : layout::offered()[0]->id];
    [self makeHost];
    _active = YES;
    _batching = YES;
    [self enter:view];
    // New QSO first, before the console shows: it must open, unless an activation's log is still to be made (it takes its place when
    // it opens). When it won't (a document that isn't a log; it says why), nothing has been taken in, moved, shown or saved.
    NSString *qso = ADIFString(layout::kNewQso);
    if (layout::inConsole(*[self arranged], layout::kNewQso)) {
        openPanel(qso);
        if (![_hosts objectForKey:qso] && !allowEmptyQso) {
            _batching = NO;
            _active = NO;
            bool panes = _layout.panes != was.panes;
            _layout = was;
            _presetId = wasId;
            _view = wasView;
            if (panes && gApplyPanes) gApplyPanes();  // a layout of yours brings its panes: the Map's as they were
            [self showLayoutInForce];
            return NO;
        }
    }
    [self saveSettings];
    [self startClock];
    [self fillScreen];
    [_host makeKeyAndOrderFront:nil];
    for (const std::string &id : inOrder())
        if (id != layout::kNewQso && layout::inConsole(*[self arranged], id)) openPanel(ADIFString(id));
    _batching = NO;
    windowing::placePanelWindows();  // once what the console holds has left its own window: the rest, where the layout has them
    [self rebuild];
    [self giveKeyboard];
    return YES;
}

- (void)tickClock {
    static NSDateFormatter *f;
    if (!f) {
        f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"yyyy-MM-dd HH:mm:ss 'UTC'";
        f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    }
    _statusClock.stringValue = [f stringFromDate:NSDate.date];
}

- (void)startClock {
    [self tickClock];
    if (_clock) return;
    __weak ADIFConsole *me = self;
    _clock = ui::onTheSecond(self, ^{ [me tickClock]; });  // on the second with the Clocks panel's, in every run loop mode
}

- (void)stopClock {
    [_clock invalidate];
    _clock = nil;
}

- (void)setStatus:(NSString *)text {
    _statusText.stringValue = text ?: @"";
}

// The sections of the panels in front in the frames, in the frames' order: status only, never a command (HIG, Windows: no critical
// actions in a bottom bar). Each says its panel's summary; pointing at it shows the whole, and a click shows it in a popover.
- (void)showSections {
    if (!_sections) return;
    for (NSView *v in _sections.arrangedSubviews) [v removeFromSuperview];
    for (ADIFConsoleFrame *f in _frames) {
        NSString *front = f.front;
        if (!front || !_content[front]) continue;  // not yet opened, or none in front
        auto it = gSections.find(ADIFStd(front));
        if (it == gSections.end() || it->second.brief.empty()) continue;
        NSButton *b = [NSButton buttonWithTitle:@"" target:self action:@selector(sectionClicked:)];
        b.bordered = NO;
        NSColor *colour = it->second.severity < 0 ? theme::faint() : theme::severity(it->second.severity);
        NSDictionary *look = @{NSFontAttributeName : theme::small(), NSForegroundColorAttributeName : colour};
        b.attributedTitle = [[NSAttributedString alloc] initWithString:ADIFString(it->second.brief) attributes:look];
        b.toolTip = ADIFString(it->second.full.empty() ? it->second.brief : it->second.full);
        b.identifier = [@"console.status." stringByAppendingString:front];
        ((NSButtonCell *)b.cell).lineBreakMode = NSLineBreakByTruncatingTail;
        [b setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow - 10 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [_sections addArrangedSubview:b];
    }
}

// A section's whole text in a popover above it (closed by a click elsewhere).
- (void)sectionClicked:(NSButton *)sender {
    NSTextField *text = [NSTextField wrappingLabelWithString:sender.toolTip ?: @""];
    text.font = theme::small();
    text.selectable = YES;
    text.translatesAutoresizingMaskIntoConstraints = NO;
    [text.widthAnchor constraintLessThanOrEqualToConstant:360].active = YES;
    NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
    [view addSubview:text];
    [NSLayoutConstraint activateConstraints:@[
        [text.topAnchor constraintEqualToAnchor:view.topAnchor constant:12],
        [text.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-12],
        [text.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:14],
        [text.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-14],
    ]];
    [view setFrameSize:view.fittingSize];
    [ui::popover(NSPopoverBehaviorTransient, view) showRelativeToRect:sender.bounds ofView:sender preferredEdge:NSRectEdgeMaxY];
}

- (void)closeLayout {
    if (!_active) return;
    [self disownAll];
    [self stopClock];
    _active = NO;
    [_host orderOut:nil];
    [self followViewItems];
}

// Each panel's content back in its own window, not shown; those that were showing are told they closed.
- (void)disownAll {
    _closing = YES;
    for (const std::string &id : inOrder()) {
        NSString *panel = ADIFString(id);
        ADIFPanelHost *h = [_hosts objectForKey:panel];
        if (!h) continue;
        BOOL shown = [self shows:panel];
        [self disown:panel];
        if (shown) [self closedHost:h];
    }
    for (ADIFConsoleFrame *f in _frames) [f showPanels:@[] front:nil title:@"" content:nil];
    [_frames removeAllObjects];
    [_root removeFromSuperview];
    _root = nil;
    _builtShape.clear();
    if (gSetListSuppressed) gSetListSuppressed(false);
    _closing = NO;
}

- (void)windowWillClose:(NSNotification *)notification {
    if (notification.object == _host && _active && !_closing) [self closeLayout];
}

#pragma mark - The hosts of the panels

// A panel's view controller a child of the console's, its view in its frame (PanelHost.h).

// A panel out of the console: told it closed, its content back in its window. Where it was is
// kept (in the Operating view's arrangement, or Activation's), for opening it there again. Not from a view that keeps its panels.
- (void)closePanel:(NSString *)panel {
    layout::Arrangement &a = *[self arranged];
    if (!panel || [self keepsPanels] || !layout::inConsole(a, panel.UTF8String)) return;
    a = layout::closePanel(a, panel.UTF8String);
    [self saveSettings];
    [self closedHost:[_hosts objectForKey:panel]];
    [self disown:panel];
    ADIFPanelShownChanged();
    if (layout::shown([self shownLayout]).empty()) {
        [self closeLayout];
        return;
    }
    [self rebuild];
}

// The console window's view controller, the parent of the contained panels': given one over the content view it has, which stays.
- (NSViewController *)controller {
    if (!_host.contentViewController) {
        NSViewController *root = [[NSViewController alloc] initWithNibName:nil bundle:nil];
        NSRect was = _host.frame;
        root.view = _host.contentView;
        _host.contentViewController = root;
        [_host setFrame:was display:NO];
    }
    return _host.contentViewController;
}

// Its place in the arrangement, or the one it was closed from in the Operating view or Activation (back there); with neither it stays
// in its own window, rather than put out what is in a frame (New QSO, in the middle of an activation).
- (BOOL)adopt:(ADIFPanelHost *)h {
    NSString *panel = h.panelId;
    if (!_active || _closing || !panel || [_apart containsObject:panel]) return NO;
    layout::Arrangement &a = *[self arranged];
    if (!layout::inConsole(a, panel.UTF8String)) {
        if ([self keepsPanels] || !a.closed.count(panel.UTF8String)) return NO;
        a = layout::reopenPanel(a, panel.UTF8String);
        [self saveSettings];
    }
    if (!_content[panel]) {
        [h movedToConsole];
        [[self controller] addChildViewController:h.content];
        _content[panel] = h.content.view;
        [_hosts setObject:h forKey:panel];
    }
    if (!_batching && ![self keepsPanels]) {  // shown: its tab to the front
        a = layout::bringToFront(a, panel.UTF8String);
        [self saveSettings];
    }
    [self rebuild];
    if (!_batching) [_host makeKeyAndOrderFront:nil];
    ADIFPanelShownChanged();
    return YES;
}

// Out of its frame and no longer the console's child: its own window's content again, not shown.
- (void)disown:(NSString *)panel {
    if (!panel) return;
    ADIFPanelHost *h = [_hosts objectForKey:panel];
    if (!h) return (void)[_content removeObjectForKey:panel];  // none adopted
    [_content[panel] removeFromSuperview];
    [h.content removeFromParentViewController];
    [h movedToWindow];
    [_content removeObjectForKey:panel];
    [_hosts removeObjectForKey:panel];
    ADIFPanelShownChanged();  // the console's toolbar buttons, and what else shows the panels' state, follow
}

// A panel the console closes is told so by its host (ADIFPanelClosedNotification, PanelHost.h): its frame closed (closePanel:), the
// console closed while it showed (disownAll), and out of its frame's menu (assign:to:); out of a view or a layout it is put away
// (arrangeFrom:).
- (void)closedHost:(ADIFPanelHost *)h {
    [h closedInConsole];
}

// Its frame closed, its place kept; in a view that keeps its panels it stays.
- (BOOL)hideHost:(ADIFPanelHost *)h {
    if ([_hosts objectForKey:h.panelId] != h || _closing) return [_hosts objectForKey:h.panelId] == h;
    [self closePanel:h.panelId];
    return YES;
}

// Open in New Window: out of its frame into its own window, the layout as it was (shownLayout leaves out what isn't adopted). The last
// one the console showed leaves it closed. From a view that keeps its panels (the World Map's), the window goes to the Operating view.
- (void)openInWindow:(NSString *)panel {
    if (!_active || ![self shows:panel]) return;
    std::set<std::string> was = [self panelsShown];
    was.erase(panel.UTF8String);
    [self closedHost:[_hosts objectForKey:panel]];
    [self disown:panel];
    [_apart addObject:panel];  // after its closing is told, which ends this (closedApart:)
    if ([self keepsPanels]) {
        [self enter:layout::View::Operating];
        [self arrangeFrom:was];
    }
    if (layout::shown([self shownLayout]).empty()) [self closeLayout];
    else [self rebuild];
    openPanel(panel);
}

- (BOOL)apart:(NSString *)panel {
    return [_apart containsObject:panel];
}

// Its own window closed: opened again, it goes to its place.
- (void)closedApart:(ADIFPanelHost *)h {
    if (h.panelId) [_apart removeObject:h.panelId];
}

- (BOOL)hostShows:(ADIFPanelHost *)h {
    return _active && _host.isVisible && [_hosts objectForKey:h.panelId] == h && [self shows:h.panelId];
}

// Its frame's title, as its host's.
- (void)retitleHost:(ADIFPanelHost *)h {
    for (ADIFConsoleFrame *f in _frames)
        if ([f.front isEqual:h.panelId] && [_hosts objectForKey:h.panelId] == h)
            [f showPanels:f.panels front:f.front title:h.title content:_content[h.panelId]];
}

// A frame's title: its panel's host's.
- (NSString *)titleOf:(NSString *)panel {
    ADIFPanelHost *h = [_hosts objectForKey:panel];
    return h ? h.title : @"";
}

- (NSString *)frontOf:(int)index {
    return index >= 0 && (NSUInteger)index < _frames.count ? _frames[(NSUInteger)index].front : nil;
}

#pragma mark - The actions of the frames

// Each changes the arrangement shown: the Operating view's, or Activation's (arranged).

// A frame dragged onto another's body: the two swap what they show.
- (void)swap:(int)from with:(int)to {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    layout::Arrangement &now = *[self arranged];
    now = layout::swap(now, a.UTF8String, b.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame dragged onto another's header: its front panel a tab there.
- (void)stack:(int)from onto:(int)to {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    layout::Arrangement &now = *[self arranged];
    now = layout::moveToTab(now, a.UTF8String, b.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame's Split Right or Split Down: `panel` in a frame of its own beside it, the region in two
// (from another frame or tab, or opened into it).
- (void)split:(int)index with:(NSString *)panel side:(int)side {
    NSString *here = [self frontOf:index];
    if (!panel || !here || [panel isEqual:here]) return;
    layout::Arrangement &now = *[self arranged];
    BOOL inConsole = layout::inConsole(now, panel.UTF8String);
    now = layout::splitBeside(now, panel.UTF8String, here.UTF8String, (layout::Side)side);
    [self saveSettings];
    if (!inConsole) openPanel(panel);  // into its place in the console
    [self rebuild];
    ADIFPanelShownChanged();
}

// A frame's Side by Side or One Above the Other: the frames of its split so.
- (void)align:(int)index kind:(int)kind {
    NSString *here = [self frontOf:index];
    if (!here) return;
    layout::Arrangement &now = *[self arranged];
    now = layout::alignSplit(now, here.UTF8String, kind == 2 ? layout::Node::Kind::Column : layout::Node::Kind::Row);
    [self saveSettings];
    [self rebuild];
}

// A frame's Move Frame: to an edge of the console, the whole height or width, as wide (or tall) as
// it needs, between a fifth and a half of the console.
- (void)moveFrame:(int)index toEdge:(int)side {
    NSString *here = [self frontOf:index];
    if (!here) return;
    bool across = side == 0 || side == 1;
    NSSize least = _frames[(NSUInteger)index].leastSize, room = _treeHolder.bounds.size;
    double part = std::clamp(across ? least.width / std::max<CGFloat>(room.width, 1) : least.height / std::max<CGFloat>(room.height, 1), 0.2, 0.5);
    layout::Arrangement &now = *[self arranged];
    now = layout::moveFrame(now, here.UTF8String, "", (layout::Side)side, part);
    [self saveSettings];
    [self rebuild];
}

// A frame dropped near another's edge: beside it there, that region in two.
- (void)moveFrame:(int)from beside:(int)to side:(int)side {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    layout::Arrangement &now = *[self arranged];
    now = layout::moveFrame(now, a.UTF8String, b.UTF8String, (layout::Side)side);
    [self saveSettings];
    [self rebuild];
}

// A frame's Add Tab: the panel a tab there, from another frame, or opened into it.
- (void)addTab:(NSString *)panel to:(int)index {
    NSString *here = [self frontOf:index];
    if (!panel || !here || [panel isEqual:here]) return;
    layout::Arrangement &now = *[self arranged];
    BOOL inConsole = layout::inConsole(now, panel.UTF8String);
    now = inConsole ? layout::moveToTab(now, panel.UTF8String, here.UTF8String)
                    : layout::showInConsole(now, panel.UTF8String, here.UTF8String);
    [self saveSettings];
    if (!inConsole) openPanel(panel);  // into its place in the console
    [self rebuild];
    ADIFPanelShownChanged();
}

// A frame's Move to Its Own Frame: its tab in front at the end of the console's top row.
- (void)splitOut:(int)index {
    NSString *panel = [self frontOf:index];
    if (!panel || _frames[(NSUInteger)index].panels.count < 2) return;
    layout::Arrangement &now = *[self arranged];
    now = layout::showInConsole(layout::hide(now, panel.UTF8String), panel.UTF8String);
    [self saveSettings];
    [self rebuild];
}

- (void)tab:(int)index panel:(NSString *)panel {
    if (!panel) return;
    layout::Arrangement &now = *[self arranged];
    now = layout::bringToFront(now, panel.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame's menu: that panel here (nil: Empty). One already in the console swaps places with this frame's.
- (void)assign:(NSString *)panel to:(int)index {
    NSString *old = [self frontOf:index];
    if ([panel isEqual:old] || !old) return;
    if (!panel) return [self closePanel:old];
    layout::Arrangement &now = *[self arranged];
    if (layout::inConsole(now, panel.UTF8String)) {
        now = layout::swap(now, old.UTF8String, panel.UTF8String);
        [self saveSettings];
        [self rebuild];
        return;
    }
    now = layout::hide(layout::showInConsole(now, panel.UTF8String, old.UTF8String), old.UTF8String);  // in its place
    [self saveSettings];
    [self closedHost:[_hosts objectForKey:old]];
    [self disown:old];
    openPanel(panel);
    [self rebuild];
    ADIFPanelShownChanged();
}

#pragma mark - Layouts and Layout Options

// A built-in layout: the panels it doesn't hold closed, those it does opened into their places.
- (void)applyPreset:(const std::string &)id {
    [self loadSettings];
    windowing::settleFrames();  // before the layout is read: it may be the one in force, chosen again
    const layout::Arrangement *a = [self adjustedFor:id];
    if (!a) return;
    layout::Arrangement next = *a;
    if (layout::preset(id)) next.panes = _layout.panes;  // a built-in layout keeps the panes as they are; yours brings its own
    [self applyArrangement:next id:id];
}

// An arrangement, as the Operating view's now, and the window in that view when it is open: what it no longer holds put away, what it
// holds opened into its place.
- (void)applyArrangement:(const layout::Arrangement &)next id:(const std::string &)id {
    [self loadSettings];
    windowing::settleFrames();  // a panel's window just moved was left there in the layout before
    [_apart removeAllObjects];  // each back in its place, where the layout has one
    const std::set<std::string> was = [self panelsShown];
    bool panes = next.panes != _layout.panes;
    _layout = next;
    _presetId = id;
    if (_active) [self enter:layout::View::Operating];
    [self saveSettings];
    if (panes && gApplyPanes) gApplyPanes();
    if (!_active) return windowing::placePanelWindows();
    [self arrangeFrom:was];
}

// A layout chosen, the one ticked too: its panels back where it puts them (after tabs, swaps or closes).
- (void)presetChosen:(NSMenuItem *)sender {
    if (const layout::Preset *p = [self presetOf:sender.tag]) [self applyPreset:p->id];
}

// Layout Options' frames: in the console (at the end of its top row), or out of it; in the Operating view's arrangement, or
// Activation's while it shows. One the arrangement holds that isn't showing there (in a window of its own, or New QSO not yet open)
// goes to its place.
- (void)frameToggled:(NSMenuItem *)sender {
    NSString *panel = sender.representedObject;
    if (!panel) return;
    [self loadSettings];
    layout::Arrangement &now = *[self arranged];
    if (layout::inConsole(now, panel.UTF8String)) {
        if (_active && ![self shows:panel]) {
            windowing::settleFrames();  // its window just moved was left there, before it is taken in
            [_apart removeObject:panel];
            return openPanel(panel);
        }
        if (_active) return [self closePanel:panel];
        now = layout::closePanel(now, panel.UTF8String);
        [self saveSettings];
        return;
    }
    now = layout::reopenPanel(now, panel.UTF8String);
    [self saveSettings];
    if (!_active) return;
    if (_content[panel]) {  // already adopted (behind nothing: it was out of the arrangement)
        [self rebuild];
        return;
    }
    openPanel(panel);
}

// The frames back to their first sizes: the built-in layout's shares when the console is still its
// shape (a view that keeps its panels always is), else by what each needs.
- (void)resetSizes:(id)sender {
    [self loadSettings];
    if ([self inActivation] && !layout::sameShape(_fixed.console, layout::fixedIn(_view)->console)) {
        std::function<void(layout::Node &)> clear = [&](layout::Node &n) {
            n.share = 0;
            for (layout::Node &c : n.children) clear(c);
        };
        clear(_fixed.console);
        [self saveSettings];
        _builtShape.clear();
        return [self rebuild];
    }
    if (_active && _view != layout::View::Operating) {
        _fixed.console = layout::fixedIn(_view)->console;  // Activation's closed panels kept: it is in its first shape
        [self keepFixed];
        keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
        _builtShape.clear();
        return [self rebuild];
    }
    const layout::Arrangement *p = [self arrangementFor:_presetId];
    if (p && layout::sameShape(p->console, _layout.console)) {
        auto panes = _layout.panes;
        auto fronts = _layout;
        _layout = *p;
        _layout.panes = panes;
        _layout.frames = fronts.frames;  // sizes of the console's frames: the panels' own windows stay where they are
        for (const std::string &id : layout::shown(fronts))  // which tab is in front, as it was
            if (layout::inConsole(fronts, id)) {
                std::vector<const layout::Node *> stacks;
                stacksOf(fronts.console, stacks);
                for (const layout::Node *st : stacks)
                    if (st->front < st->panels.size() && st->panels[st->front] == id) _layout = layout::bringToFront(_layout, id);
            }
    } else {
        std::function<void(layout::Node &)> clear = [&](layout::Node &n) {
            n.share = 0;
            for (layout::Node &c : n.children) clear(c);
        };
        clear(_layout.console);
    }
    [self saveSettings];
    _builtShape.clear();
    [self rebuild];
}

// Layout Options as it opens: your layouts listed, the layout in force and the panels in the console ticked; then validated
// (validateMenuItem:), so its items say at once what they will when it shows.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    [self loadSettings];
    if (menu == _optionsMenu) [self fillMine];
    for (NSMenuItem *mi in menu.itemArray) {
        if (mi.action == @selector(presetChosen:)) {
            const layout::Preset *p = [self presetOf:mi.tag];
            mi.state = p && p->id == _presetId ? NSControlStateValueOn : NSControlStateValueOff;
        } else if (mi.action == @selector(frameToggled:)) {
            NSString *panel = mi.representedObject;
            const BOOL there = _active ? [self shows:panel] : panel && layout::inConsole(_layout, panel.UTF8String);  // closed: as it will open
            mi.state = there ? NSControlStateValueOn : NSControlStateValueOff;
        } else if (mi.action == @selector(mineChosen:)) {
            mi.state = _presetId == "mine:" + std::string([mi.representedObject UTF8String]) ? NSControlStateValueOn : NSControlStateValueOff;
        }
    }
    [menu update];
}

// Layout Options' items enabled as the console is now (HIG, Menus: "Show people when a menu item is unavailable"), by AppKit's
// validation of each item's target, as the menu shows and before a key equivalent (one set in App Shortcuts) runs an item: Save Layout
// As... while the Operating view shows, Delete Saved Layout... while a layout of yours is in force, Restore Default Layout once the layout
// in force was changed, Reset Tool Windows once one was left somewhere. In a view that keeps its panels, not what changes the Operating
// view's: its panels, Save Layout As... and Restore Default Layout; a layout chosen shows the Operating view in it. In Activation, its
// panels and Restore Default Layout are its own (once you changed it); Save Layout As... saves the Operating view's layouts.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    [self loadSettings];
    SEL action = item.action;
    if ([self keepsPanels]) {
        if (action == @selector(frameToggled:) || action == @selector(saveLayoutAs:) || action == @selector(resetLayout:)) return NO;
        if (action == @selector(resetSizes:)) return _fixed.console.kind != layout::Node::Kind::Stack;  // one frame has no size of its own
    }
    if ([self inActivation]) {
        if (action == @selector(saveLayoutAs:)) return NO;
        if (action == @selector(resetLayout:)) return _adjusted.count(layout::idOf(_view)) > 0;
    }
    if (action == @selector(saveLayoutAs:)) return _active;  // the console as it is
    if (action == @selector(deleteLayoutShown:)) return _presetId.rfind("mine:", 0) == 0 && layout::findNamed(_mine, _presetId.substr(5));
    if (action == @selector(resetLayout:)) return _adjusted.count(_presetId) > 0;  // the layout chosen, changed since
    if (action == @selector(resetToolWindows:)) return windowing::toolWindowsKept();  // one was left somewhere
    return YES;
}

// Delete Saved Layout...'s own action, so validation decides whether it is available (an item holding a submenu has AppKit's
// submenuAction:, which asks no target): choosing it opens its submenu of your layouts, and sends nothing.
- (void)deleteLayoutShown:(id)sender {
}

// Your layouts in the menu: after the save/delete commands.
- (void)fillMine {
    for (NSMenuItem *mi in [_optionsMenu.itemArray copy])
        if ([mi.identifier hasPrefix:@"org.nextpad.adiflint.layouts.mine"]) [_optionsMenu removeItem:mi];
    NSInteger at = 0;
    for (NSUInteger i = 0; i < _optionsMenu.itemArray.count; ++i)
        if ([_optionsMenu.itemArray[i].identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"]) {
            at = (NSInteger)i + 1;
            break;
        }
    if (!_mine.empty()) {
        NSMenuItem *rule = NSMenuItem.separatorItem;
        rule.identifier = @"org.nextpad.adiflint.layouts.mine.rule";
        [_optionsMenu insertItem:rule atIndex:at++];
    }
    NSMenu *remove = [[NSMenu alloc] initWithTitle:T(@"Delete Saved Layout…")];
    for (const layout::Named &n : _mine) {
        NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:ADIFString(n.name) action:@selector(mineChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.representedObject = ADIFString(n.name);
        mi.identifier = [@"org.nextpad.adiflint.layouts.mine." stringByAppendingString:ADIFString(n.name)];
        [_optionsMenu insertItem:mi atIndex:at++];
        NSMenuItem *gone = [remove addItemWithTitle:ADIFString(n.name) action:@selector(deleteChosen:) keyEquivalent:@""];
        gone.target = self;
        gone.representedObject = ADIFString(n.name);
    }
    for (NSMenuItem *mi in _optionsMenu.itemArray)
        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"]) mi.submenu = remove;
}

- (void)mineChosen:(NSMenuItem *)sender {
    if (sender.representedObject) [self applyPreset:"mine:" + std::string([sender.representedObject UTF8String])];
}

- (void)deleteChosen:(NSMenuItem *)sender {
    std::string name = [sender.representedObject UTF8String] ?: "";
    if (const layout::Named *n = layout::findNamed(_mine, name)) [self forgetAdjusted:"mine:" + n->name];
    _mine = layout::removeNamed(_mine, name);
    keepLayoutText(settings::consoleLayouts, layout::writeNamed(_mine));
    if (layout::sameName(_presetId, "mine:" + name)) _presetId.clear();  // none ticked: the console stays as it is
    [self saveSettings];
}

// The frames' sizes now, as shares of their splits (saved with a layout; a divider dragged records its own).
- (void)recordShares:(NSView *)v {
    if (![v isKindOfClass:NSSplitView.class]) return;
    NSSplitView *s = (NSSplitView *)v;
    layout::Node *n = nodeAt(_layout.console, s.identifier ?: @"");
    double total = 0;
    for (NSView *k in s.subviews) total += s.isVertical ? NSWidth(k.frame) : NSHeight(k.frame);
    if (n && n->children.size() == s.subviews.count && total > 0)
        for (NSUInteger i = 0; i < s.subviews.count; ++i)
            n->children[i].share = (s.isVertical ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame)) / total;
    for (NSView *k in s.subviews) [self recordShares:k];
}

// Save Layout As...: a name for the console as it is, on a sheet; a name you have used replaces that layout.
- (void)saveLayoutAs:(id)sender {
    if (!_active || _host.attachedSheet) return;
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 420, 160) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
    NSTextField *title = [NSTextField labelWithString:T(@"Save Layout As")];
    title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    NSTextField *help = [NSTextField wrappingLabelWithString:T(@"A layout of your own: the panels, tabs and frame sizes as they are now, "
                                                               @"and the Map's panes. Layout Options lists it with the others.")];
    help.font = theme::small();
    help.textColor = theme::faint();
    NSTextField *name = ADIFTextField(@"Name, e.g. Evening on 40m", 300);
    name.identifier = @"layouts.name";
    if (_presetId.rfind("mine:", 0) == 0) name.stringValue = ADIFString(_presetId.substr(5));  // yours, to save again
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:nil action:nil];
    cancel.keyEquivalent = @"\033";
    cancel.identifier = @"layouts.cancel";
    NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:nil action:nil];
    save.keyEquivalent = @"\r";
    save.identifier = @"layouts.save";
    __weak ADIFConsole *me = self;
    __weak NSWindow *weakSheet = sheet;
    auto retitle = [=] {  // Replace when the name is one of yours
        ADIFConsole *ws = me;
        save.title = ws && layout::findNamed(ws->_mine, layout::cleanName(name.stringValue.UTF8String ?: "")) ? T(@"Replace") : T(@"Save");
    };
    retitle();
    id observer = ui::observe(NSControlTextDidChangeNotification, name, nil, ^(NSNotification *) { retitle(); });
    ADIFOnAction(cancel, ^{ [weakSheet.sheetParent endSheet:weakSheet returnCode:NSModalResponseCancel]; });
    ADIFOnAction(save, ^{
        ADIFConsole *ws = me;
        std::string clean = layout::cleanName(name.stringValue.UTF8String ?: "");
        if (!ws || clean.empty()) return NSBeep();
        [ws keepLayoutAs:clean];
        [weakSheet.sheetParent endSheet:weakSheet returnCode:NSModalResponseOK];
    });
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ cancel, save ]];
    buttons.spacing = theme::kSpacing;
    NSStackView *stack = [NSStackView stackViewWithViews:@[ title, help, name, buttons ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(16, 18, 16, 18);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:sheet.contentView.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:sheet.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:sheet.contentView.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:sheet.contentView.bottomAnchor],
        [help.widthAnchor constraintEqualToConstant:384], [name.widthAnchor constraintEqualToAnchor:help.widthAnchor],
    ]];
    [stack setCustomSpacing:14 afterView:name];
    [buttons.trailingAnchor constraintEqualToAnchor:help.trailingAnchor].active = YES;
    sheet.initialFirstResponder = name;
    ui::sheet(sheet, _host, ^(NSModalResponse) { [NSNotificationCenter.defaultCenter removeObserver:observer]; });
}

// The console as it is, sizes included, kept as your layout of that name (and ticked).
- (void)keepLayoutAs:(const std::string &)name {
    windowing::settleFrames();
    if (_root && layout::shown([self shownLayout]) == layout::shown(_layout)) [self recordShares:_root];
    _mine = layout::saveNamed(_mine, name, _layout);
    keepLayoutText(settings::consoleLayouts, layout::writeNamed(_mine));
    _presetId = "mine:" + layout::findNamed(_mine, name)->name;
    [self saveSettings];
}

#pragma mark - Panels in their own windows, and panes

// Where a panel's own window was left while the layout in force was: kept with it, as its panes are.
- (NSRect)frameOfPanel:(const char *)panel {
    [self loadSettings];
    std::optional<layout::Frame> f = layout::frameOf(_layout, panel);
    return f ? NSMakeRect(f->x, f->y, f->w, f->h) : NSZeroRect;
}

- (void)keepFrame:(NSRect)frame ofPanel:(const char *)panel {
    [self loadSettings];
    _layout = layout::keepFrame(_layout, panel, {NSMinX(frame), NSMinY(frame), NSWidth(frame), NSHeight(frame)});
    [self saveSettings];
}

// The panes of a panel (the Map's sidebar, list and selected panel), as the arrangement has them.
- (BOOL)paneShown:(const char *)panel pane:(const char *)pane {
    [self loadSettings];
    return layout::paneShown(_layout, panel, pane);
}

- (void)setPane:(const char *)panel pane:(const char *)pane shown:(BOOL)on {
    [self loadSettings];
    if (layout::paneShown(_layout, panel, pane) == (bool)on && _layout.panes.count(panel) && _layout.panes[panel].count(pane)) return;
    _layout = layout::setPane(_layout, panel, pane, on);
    [self saveSettings];
    if (!strcmp(panel, layout::kMap) && !strcmp(pane, "list")) [self rebuild];  // the Map's least size follows its list
}

#pragma mark - Making Layout Options

- (NSMenuItem *)optionsMenuItem {
    if (_optionsMenuItem) return _optionsMenuItem;
    [self loadSettings];
    _optionsMenu = [[NSMenu alloc] initWithTitle:T(@"Layout Options")];
    _optionsMenu.delegate = self;
    // Its groups' headings (ui::menuHeading: section headers, in title case), each by its identifier.
    auto heading = [&](NSString *title, NSString *identifier) {
        NSMenuItem *item = ui::menuHeading(T(title));
        item.identifier = identifier;
        [_optionsMenu addItem:item];
    };
    heading(N(@"Standard Layouts"), @"org.nextpad.adiflint.layouts.standard");
    for (size_t i = 0; i < layout::offered().size(); ++i) {
        const layout::Preset &p = *layout::offered()[i];
        NSMenuItem *mi = [_optionsMenu addItemWithTitle:T(@(p.name)) action:@selector(presetChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = (NSInteger)i;
        mi.identifier = [@"org.nextpad.adiflint.layouts.preset." stringByAppendingString:ADIFString(p.id)];
        mi.toolTip = T(@(p.description));
    }
    [_optionsMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *saveAs = [_optionsMenu addItemWithTitle:T(@"Save Layout As…") action:@selector(saveLayoutAs:) keyEquivalent:@""];
    saveAs.target = self;
    saveAs.identifier = @"org.nextpad.adiflint.layouts.save";
    NSMenuItem *remove = [_optionsMenu addItemWithTitle:T(@"Delete Saved Layout…") action:nil keyEquivalent:@""];
    remove.identifier = @"org.nextpad.adiflint.layouts.delete";
    remove.submenu = [[NSMenu alloc] initWithTitle:T(@"Delete Saved Layout…")];
    remove.target = self;
    remove.action = @selector(deleteLayoutShown:);  // after its submenu, which sets AppKit's own
    [_optionsMenu addItem:NSMenuItem.separatorItem];
    heading(N(@"Visible Panels"), @"org.nextpad.adiflint.layouts.visible");
    // Each panel by its id, in the panel table's groups (not the Panels menu's order), a separator between them.
    int groups = 0;
    for (const panels::Spec &s : panels::all()) groups = std::max(groups, s.group + 1);
    for (int group = 0; group < groups; ++group) {
        if (group) [_optionsMenu addItem:NSMenuItem.separatorItem];
        for (const panels::Spec &s : panels::all()) {
            if (s.group != group) continue;
            NSMenuItem *mi = [_optionsMenu addItemWithTitle:T(s.title) action:@selector(frameToggled:) keyEquivalent:@""];
            mi.target = self;
            mi.representedObject = @(s.id);
        }
    }
    [_optionsMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *resetLayout = [_optionsMenu addItemWithTitle:T(@"Restore Default Layout") action:@selector(resetLayout:) keyEquivalent:@""];
    resetLayout.target = self;
    resetLayout.identifier = @"org.nextpad.adiflint.layouts.reset";
    resetLayout.toolTip = layoutResetTip();
    NSMenuItem *reset = [_optionsMenu addItemWithTitle:T(@"Reset Panel Sizes") action:@selector(resetSizes:) keyEquivalent:@""];
    reset.target = self;
    NSMenuItem *resetTools = [_optionsMenu addItemWithTitle:T(@"Reset Tool Windows") action:@selector(resetToolWindows:) keyEquivalent:@""];
    resetTools.target = self;
    resetTools.identifier = @"org.nextpad.adiflint.layouts.resettools";
    resetTools.toolTip = toolsResetTip();
    _optionsMenuItem = [[NSMenuItem alloc] initWithTitle:T(@"Layout Options") action:nil keyEquivalent:@""];
    _optionsMenuItem.submenu = _optionsMenu;
    return _optionsMenuItem;
}

- (void)retitleMenu {
    [self titleWindow];
    [_toolbar retitle];
    [self showLayoutInForce];
    // Each frame's header in the language now chosen; its ⋯ and context menus are made in the language as they open.
    for (ADIFConsoleFrame *f in _frames) [f retitle];
    if (!_optionsMenuItem) return;
    _optionsMenuItem.title = T(@"Layout Options");
    _optionsMenu.title = _optionsMenuItem.title;
    for (NSMenuItem *mi in _optionsMenu.itemArray) {
        if (mi.action == @selector(presetChosen:) && [self presetOf:mi.tag]) {
            mi.title = T(@([self presetOf:mi.tag]->name));
            mi.toolTip = T(@([self presetOf:mi.tag]->description));
        } else if (mi.action == @selector(frameToggled:)) {
            if (const panels::Spec *s = panels::find([mi.representedObject UTF8String])) mi.title = T(s->title);
        }
        else if (mi.action == @selector(resetSizes:))
            mi.title = T(@"Reset Panel Sizes");
        else if (mi.action == @selector(resetLayout:))
            mi.title = T(@"Restore Default Layout"), mi.toolTip = layoutResetTip();
        else if (mi.action == @selector(resetToolWindows:))
            mi.title = T(@"Reset Tool Windows"), mi.toolTip = toolsResetTip();
        else if (mi.action == @selector(saveLayoutAs:))
            mi.title = T(@"Save Layout As…");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"])
            mi.title = T(@"Delete Saved Layout…");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.standard"])
            mi.title = T(@"Standard Layouts");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.visible"])
            mi.title = T(@"Visible Panels");
    }
    for (NSMenuItem *mi in _optionsMenu.itemArray)
        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"] && mi.submenu)
            mi.submenu.title = T(@"Delete Saved Layout…");
}

#pragma mark - The tree of frames

static NSSize minimumOf(NSView *v) {
    if ([v isKindOfClass:ADIFConsoleFrame.class]) return [(ADIFConsoleFrame *)v leastSize];
    if (![v isKindOfClass:NSSplitView.class]) return NSZeroSize;
    NSSplitView *s = (NSSplitView *)v;
    NSSize m = NSZeroSize;
    for (NSView *k in s.subviews) {
        NSSize c = minimumOf(k);
        if (s.isVertical) m.width += c.width + s.dividerThickness, m.height = std::max(m.height, c.height);
        else m.height += c.height + s.dividerThickness, m.width = std::max(m.width, c.width);
    }
    if (s.isVertical) m.width -= s.dividerThickness;
    else m.height -= s.dividerThickness;
    return m;
}

// What a frame or split needs, as its share of the room: at the window's least size each gets its least.
static double weightOf(NSView *v, bool width) {
    NSSize m = minimumOf(v);
    return std::max<CGFloat>(width ? m.width : m.height, 1);
}

- (ADIFConsoleFrame *)newFrame:(int)index {
    __weak ADIFConsole *me = self;
    ADIFConsoleFrame *f = [[ADIFConsoleFrame alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)];
    f.index = index;
    if ([self keepsPanels]) {  // it stays as it is: no header for a view of one panel
        [f fixWithHeader:_fixed.console.kind != layout::Node::Kind::Stack];
        return f;
    }
    f.onChoose = ^(int at, NSString *panel) { [me assign:panel to:at]; };
    f.onClose = ^(int at) {
        ADIFConsole *ws = me;
        [ws closePanel:[ws frontOf:at]];
    };
    f.onOpenWindow = ^(int at) {
        ADIFConsole *ws = me;
        [ws openInWindow:[ws frontOf:at]];
    };
    f.onSwap = ^(int from, int to) { [me swap:from with:to]; };
    f.onStack = ^(int from, int to) { [me stack:from onto:to]; };
    f.onTab = ^(int at, NSString *panel) { [me tab:at panel:panel]; };
    f.onAddTab = ^(int at, NSString *panel) { [me addTab:panel to:at]; };
    f.onSplit = ^(int at) { [me splitOut:at]; };
    f.onSplitBeside = ^(int at, NSString *panel, int side) { [me split:at with:panel side:side]; };
    f.onAlign = ^(int at, int kind) { [me align:at kind:kind]; };
    f.onMoveFrame = ^(int at, int side) { [me moveFrame:at toEdge:side]; };
    f.onMoveBeside = ^(int from, int to, int side) { [me moveFrame:from beside:to side:side]; };
    return f;
}

// A node as views: a stack its frame; a row or column a split view (named by its path, for its shares).
- (NSView *)buildNode:(const layout::Node &)n path:(NSString *)path {
    if (n.kind == layout::Node::Kind::Stack) {
        ADIFConsoleFrame *f = [self newFrame:(int)_frames.count];
        [_frames addObject:f];
        if (n.share > 0) [_shares setObject:@(n.share) forKey:f];
        return f;
    }
    NSSplitView *s = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)];
    s.vertical = n.kind == layout::Node::Kind::Row;
    s.dividerStyle = NSSplitViewDividerStyleThin;
    s.delegate = self;
    s.arrangesAllSubviews = YES;
    s.identifier = path;
    for (size_t i = 0; i < n.children.size(); ++i)
        [s addSubview:[self buildNode:n.children[i] path:[NSString stringWithFormat:@"%@%@%zu", path, path.length ? @"." : @"", i]]];
    if (n.share > 0) [_shares setObject:@(n.share) forKey:s];
    return s;
}

// Each split's first sizes: its children's shares when each has one, else what each needs.
- (void)defaultSizes:(NSView *)v {
    if (![v isKindOfClass:NSSplitView.class]) return;
    NSSplitView *s = (NSSplitView *)v;
    bool width = s.isVertical;
    bool shared = true;
    for (NSView *k in s.subviews) shared &= [_shares objectForKey:k] != nil;
    auto weight = [&](NSView *k) { return shared ? [_shares objectForKey:k].doubleValue : weightOf(k, width); };
    double total = 0;
    for (NSView *k in s.subviews) total += weight(k);
    CGFloat room = (width ? NSWidth(s.bounds) : NSHeight(s.bounds)) - s.dividerThickness * (s.subviews.count - 1);
    double sofar = 0;
    for (NSUInteger i = 0; i + 1 < s.subviews.count && total > 0; ++i) {
        sofar += weight(s.subviews[i]);
        [s setPosition:std::round(room * sofar / total) + s.dividerThickness * i ofDividerAtIndex:(NSInteger)i];
    }
    [s layoutSubtreeIfNeeded];
    for (NSView *k in s.subviews) [self defaultSizes:k];
}

// Each split's frames at least their least sizes: those short of it grown, the room taken from the
// others in proportion to what they have above theirs. Not saved as shares: the layout keeps its own.
- (void)fitFrames:(NSView *)v {
    if (![v isKindOfClass:NSSplitView.class]) return;
    NSSplitView *s = (NSSplitView *)v;
    bool width = s.isVertical;
    NSUInteger n = s.subviews.count;
    std::vector<CGFloat> size(n), least(n);
    CGFloat lacking = 0, spare = 0;
    for (NSUInteger i = 0; i < n; ++i) {
        NSSize m = minimumOf(s.subviews[i]);
        size[i] = width ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame);
        least[i] = width ? m.width : m.height;
        if (size[i] < least[i]) lacking += least[i] - size[i];
        else spare += size[i] - least[i];
    }
    if (lacking > 0.5 && spare > 0) {
        CGFloat take = std::min(lacking, spare), at = 0;
        for (NSUInteger i = 0; i < n; ++i) size[i] = size[i] < least[i] ? least[i] : size[i] - (size[i] - least[i]) / spare * take;
        BOOL was = _sizing;
        _sizing = YES;
        for (NSUInteger i = 0; i + 1 < n; ++i) {
            at += size[i];
            [s setPosition:std::round(at) ofDividerAtIndex:(NSInteger)i];
            at += s.dividerThickness;
        }
        [s layoutSubtreeIfNeeded];
        _sizing = was;
    }
    for (NSView *k in s.subviews) [self fitFrames:k];
}

- (void)rebuild {
    if (!_active || _batching || _closing || _rebuilding) return;
    _rebuilding = YES;
    ++_rebuilds;
    layout::Arrangement shown = [self shownLayout];
    // The Map's own list hidden while a table of the same records (the Log Table, or the spots) is beside it.
    bool listBeside = layout::inConsole(shown, layout::kMap) &&
                      (layout::inConsole(shown, layout::kLogTable) || layout::inConsole(shown, layout::kSpots));
    const bool listShows = layout::inConsole(shown, layout::kMap) && !listBeside && layout::paneShown(_layout, layout::kMap, "list");
    ADIFConsoleFrame.mapListShows = listShows;  // the Map's least size: its frame kept, grown to it below (fitFrames)
    std::vector<const layout::Node *> stacks;
    stacksOf(shown.console, stacks);
    std::string shape = shapeOf(shown.console);
    if (shape != _builtShape) {
        _builtShape = shape;
        for (ADIFConsoleFrame *f in _frames) [f showPanels:@[] front:nil title:@"" content:nil];
        [_frames removeAllObjects];
        [_root removeFromSuperview];
        _root = nil;
        if (!stacks.empty()) {
            _sizing = YES;
            _root = [self buildNode:shown.console path:@""];
            _root.translatesAutoresizingMaskIntoConstraints = NO;
            [_treeHolder addSubview:_root];
            [NSLayoutConstraint activateConstraints:@[
                [_root.topAnchor constraintEqualToAnchor:_treeHolder.topAnchor],
                [_root.leadingAnchor constraintEqualToAnchor:_treeHolder.leadingAnchor],
                [_root.trailingAnchor constraintEqualToAnchor:_treeHolder.trailingAnchor],
                [_root.bottomAnchor constraintEqualToAnchor:_treeHolder.bottomAnchor],
            ]];
            // The window at least as big as the new tree needs before its frames are sized, so none starts below its least.
            NSSize least = minimumOf(_root);
            _host.contentMinSize = NSMakeSize(std::max<CGFloat>(least.width, 480), least.height + [self footHeight]);
            NSSize now = _host.contentView.frame.size;
            if (now.width < _host.contentMinSize.width || now.height < _host.contentMinSize.height)
                [_host setContentSize:NSMakeSize(std::max(now.width, _host.contentMinSize.width), std::max(now.height, _host.contentMinSize.height))];
            [_host.contentView layoutSubtreeIfNeeded];
            [self defaultSizes:_root];
            _sizing = NO;
        }
    }
    // Each stack's panels in its frame, the front one's content showing.
    for (size_t i = 0; i < stacks.size() && i < _frames.count; ++i) {
        NSMutableArray<NSString *> *ids = [NSMutableArray array];
        for (const std::string &id : stacks[i]->panels) [ids addObject:ADIFString(id)];
        NSString *front = ADIFString(stacks[i]->panels[std::min(stacks[i]->front, stacks[i]->panels.size() - 1)]);
        [_frames[i] showPanels:ids front:front title:[self titleOf:front] content:_content[front]];
        layout::Node::Kind in = layout::splitOf(shown, stacks[i]->panels.front());
        _frames[i].split = in == layout::Node::Kind::Row ? 1 : in == layout::Node::Kind::Column ? 2 : 0;
    }
    NSSize m = _root ? minimumOf(_root) : NSZeroSize;
    _host.contentMinSize = NSMakeSize(std::max<CGFloat>(m.width, 480), m.height + [self footHeight]);
    // A panel in a frame smaller than it needs (chosen there, swapped or split in): the window at
    // least the frames' least size, then each frame at least its own, the room taken from the others.
    if (_root) {
        NSSize now = _host.contentView.frame.size;
        if (now.width < _host.contentMinSize.width || now.height < _host.contentMinSize.height)
            [_host setContentSize:NSMakeSize(std::max(now.width, _host.contentMinSize.width), std::max(now.height, _host.contentMinSize.height))];
        [_host.contentView layoutSubtreeIfNeeded];
        [self fitFrames:_root];
        [_host.contentView layoutSubtreeIfNeeded];  // the panels in the frames moved, laid out too
    }
    // The Map's own list hidden while a table of the same records is beside it, else as its pane says (the Static Map has no list).
    if (gSetListSuppressed) gSetListSuppressed(listBeside);
    for (ADIFPanelHost *h in _hosts.objectEnumerator) h.closable = ![self keepsPanels];
    [self placeToolbar];  // its panel taken in since the view was entered
    [self showSections];
    [self tellLayoutChanged];
    _rebuilding = NO;
    [ADIFPanelHost contentsPlaced:_hosts.objectEnumerator.allObjects];  // the keyboard one asked for while it had no window
}

// VoiceOver told when the rebuild changed what the console shows (HIG, VoiceOver: "Inform VoiceOver when visible content or layout
// changes occur"): once for the rebuild, not for each frame, on the console's window, naming the frames added or changed (a frame made
// anew, or holding other panels, another in front, or moved or resized), as NSAccessibilityLayoutChangedNotification's user info
// asks (NSAccessibilityUIElementsKey). Nothing changed, nothing told. No words of its own: VoiceOver reads the frames it is given.
- (void)tellLayoutChanged {
    NSMutableArray<ADIFConsoleFrame *> *changed = [NSMutableArray array];
    for (ADIFConsoleFrame *f in _frames) {
        NSString *now = [NSString stringWithFormat:@"%@ %@ %@", [f.panels componentsJoinedByString:@","], f.front ?: @"", NSStringFromRect(f.frame)];
        if (![[_told objectForKey:f] isEqualToString:now]) [changed addObject:f];
        [_told setObject:now forKey:f];
    }
    if (!changed.count) return;
    ++_layoutPosts;
    _layoutElements = [changed copy];
    NSAccessibilityPostNotificationWithUserInfo(_host, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey : changed});
}

#pragma mark - The delegate of the split views

// No frame below its least size; a divider dragged keeps its shares.

- (CGFloat)splitView:(NSSplitView *)s constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i {
    NSView *v = s.subviews[(NSUInteger)i];
    NSSize m = minimumOf(v);
    return (s.isVertical ? NSMinX(v.frame) + m.width : NSMinY(v.frame) + m.height);
}

- (CGFloat)splitView:(NSSplitView *)s constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i {
    NSView *next = s.subviews[(NSUInteger)i + 1];
    NSSize m = minimumOf(next);
    return (s.isVertical ? NSMaxX(next.frame) - m.width : NSMaxY(next.frame) - m.height) - s.dividerThickness;
}

- (void)splitViewDidResizeSubviews:(NSNotification *)notification {
    NSSplitView *s = notification.object;
    // Only a divider dragged (not the window resized, nor the frames' first sizes).
    if (_sizing || _batching || !_active || _host.inLiveResize || NSApp.currentEvent.type != NSEventTypeLeftMouseDragged) return;
    [self keepShares:s];
}

// A split's sizes kept as its children's shares, as a divider dragged keeps them: only while the tree shown is the whole
// arrangement (its paths then name the same nodes).
- (void)keepShares:(NSSplitView *)s {
    layout::Arrangement *now = [self arranged];
    if (layout::shown([self shownLayout]) != layout::shown(*now)) return;
    layout::Node *n = nodeAt(now->console, s.identifier ?: @"");
    if (!n || n->children.size() != s.subviews.count) return;
    double total = 0;
    for (NSView *k in s.subviews) total += s.isVertical ? NSWidth(k.frame) : NSHeight(k.frame);
    if (total <= 0) return;
    for (NSUInteger i = 0; i < s.subviews.count; ++i)
        n->children[i].share = (s.isVertical ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame)) / total;
    if (_view != layout::View::Operating) [self keepFixed];
    [self queueSave];
}

// A panel's frame made taller by `by` points (shorter when negative) in the nearest stack of frames above it: growing, it takes the room
// from the frames under it, then those above, nearest first, each kept at least its least size; shrinking, it gives it to the one
// under it (above, for the last). Kept as a dragged divider is.
- (BOOL)growFrameOf:(NSString *)panel by:(CGFloat)by {
    if (!_active || _batching || std::abs(by) < 0.5) return NO;
    ADIFConsoleFrame *frame = nil;
    for (ADIFConsoleFrame *f in _frames)
        if ([f.panels containsObject:panel]) frame = f;
    NSView *child = frame;
    for (NSView *up = child.superview; up && child; child = up, up = up.superview) {
        if (![up isKindOfClass:NSSplitView.class]) continue;
        NSSplitView *s = (NSSplitView *)up;
        if (s.isVertical || s.subviews.count < 2) continue;  // side by side: the stack is further up
        const NSUInteger n = s.subviews.count, i = [s.subviews indexOfObject:child];
        std::vector<CGFloat> size(n), least(n);
        for (NSUInteger k = 0; k < n; ++k) size[k] = NSHeight(s.subviews[k].frame), least[k] = minimumOf(s.subviews[k]).height;
        if (by > 0) {
            CGFloat need = by;
            std::vector<NSUInteger> givers;
            for (NSUInteger k = i + 1; k < n; ++k) givers.push_back(k);
            for (NSUInteger k = i; k-- > 0;) givers.push_back(k);
            for (NSUInteger k : givers) {
                const CGFloat take = std::min(need, std::max<CGFloat>(0, size[k] - least[k]));
                size[k] -= take, need -= take;
            }
            size[i] += by - need;
        } else {
            const CGFloat give = std::min(-by, std::max<CGFloat>(0, size[i] - least[i]));
            size[i] -= give, size[i + 1 < n ? i + 1 : i - 1] += give;
        }
        BOOL was = _sizing;
        _sizing = YES;
        CGFloat at = 0;
        for (NSUInteger k = 0; k + 1 < n; ++k) {  // a split is flipped: its first child at the top
            at += size[k];
            [s setPosition:std::round(at) ofDividerAtIndex:(NSInteger)k];
            at += s.dividerThickness;
        }
        [s layoutSubtreeIfNeeded];
        _sizing = was;
        [self keepShares:s];
        return YES;
    }
    return NO;
}

#pragma mark - Placing a panel

// The frame whose front panel is `front`; -1 none.
- (int)frameFronting:(NSString *)front {
    for (NSUInteger i = 0; i < _frames.count; ++i)
        if ([[self frontOf:(int)i] isEqual:front]) return (int)i;
    return -1;
}

// Whether panels can be placed: the window open in a view whose frames are arranged (the Operating and Activation views).
- (BOOL)places {
    return _active && ![self keepsPanels] && _frames.count > 0;
}

// `panel` beside the frame `front` fronts (layout::Side's 0 left, 1 right, 2 top, 3 bottom) or, at 4, a tab in it: from another
// frame or tab, or opened there (split:with:side:, addTab:to:, as a frame's actions menu and a dropped button do).
- (BOOL)place:(NSString *)panel beside:(NSString *)front side:(int)side {
    const int at = [self places] && ![panel isEqual:front] ? [self frameFronting:front] : -1;
    if (at < 0) return NO;
    if (side == 4) [self addTab:panel to:at];
    else [self split:at with:panel side:side];
    return YES;
}

// `panel`, which the view's arrangement neither holds nor kept a place for, given a frame of its own and opened there: the log and the
// spots, wide tables, under the largest frame; the rest in a column at the right, under the last of the small ones there while each
// half is tall enough. False when panels can't be placed, or it has a place (it opens there), or a window of its own by choice.
- (BOOL)add:(NSString *)panel {
    if (![self places] || !_host.isVisible || [_apart containsObject:panel]) return NO;
    layout::Arrangement &now = *[self arranged];
    if (layout::inConsole(now, panel.UTF8String) || now.closed.count(panel.UTF8String)) return NO;
    NSSet<NSString *> *wide = [NSSet setWithArray:@[ @(layout::kLogTable), @(layout::kSpots) ]];
    NSSet<NSString *> *small = [NSSet setWithArray:@[ @(layout::kQsoDetails), @(layout::kAids), @(layout::kClocks) ]];
    int under = -1;
    CGFloat most = 0;
    for (NSUInteger i = 0; i < _frames.count; ++i) {
        const NSSize size = _frames[i].frame.size;
        if ([wide containsObject:panel] && size.width * size.height > most) under = (int)i, most = size.width * size.height;
        if ([small containsObject:panel] && [small containsObject:[self frontOf:(int)i] ?: @""] && size.height >= 400) under = (int)i;
    }
    if (under >= 0) return [self split:under with:panel side:(int)layout::Side::Bottom], YES;
    now = layout::showInConsole(now, panel.UTF8String);
    [self saveSettings];
    openPanel(panel);  // into its place in the console
    [self rebuild];
    ADIFPanelShownChanged();
    return YES;
}

// Place ▸ for `panel`: Left of, Right of, Above, Below and In a Tab with each frame (by its front panel), a group a way; one
// dimmed line where panels can't be placed. Each item's target `target`, its represented object [panel, front, side].
- (void)fillPlace:(NSMenu *)menu panel:(NSString *)panel target:(id)target action:(SEL)action {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    if (![self places]) {
        [menu addItemWithTitle:T(@"Placing a panel needs the Operating or Activation view") action:nil keyEquivalent:@""].enabled = NO;
        return;
    }
    static const struct {
        NSString *title, *key;
    } kWays[] = {{N(@"Left of {frame}"), @"left"}, {N(@"Right of {frame}"), @"right"}, {N(@"Above {frame}"), @"above"},
                 {N(@"Below {frame}"), @"below"}, {N(@"In a Tab with {frame}"), @"tab"}};
    for (int side = 0; side < 5; ++side) {
        if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
        for (NSUInteger i = 0; i < _frames.count; ++i) {
            NSString *front = [self frontOf:(int)i];
            const panels::Spec *spec = front ? panels::find(front.UTF8String) : nullptr;
            if (!spec || [front isEqual:panel]) continue;
            NSMenuItem *mi = [menu addItemWithTitle:TF(kWays[side].title, @{@"frame" : T(spec->title)}) action:action keyEquivalent:@""];
            mi.target = target;
            mi.identifier = [NSString stringWithFormat:@"console.place.%@.%@", kWays[side].key, front];
            mi.representedObject = @[ panel, front, @(side) ];
        }
    }
}

#pragma mark - The interface for the tests

// The harness reaches this through the runtime; no header names it. How many rebuilds have run, how many told VoiceOver of a layout
// change (tellLayoutChanged), the frames the last one named and the window it was told on.
+ (NSDictionary *)layoutChangesForTests {
    ADIFConsole *c = self.shared;
    return @{@"rebuilds" : @(c->_rebuilds), @"posts" : @(c->_layoutPosts), @"elements" : c->_layoutElements ?: @[],
             @"window" : c->_host ?: NSNull.null};
}

@end

#pragma mark - Place ▸

/// Place ▸'s menus (console::placeMenu): filled as each opens from the frames then, a choice placing the panel.
@interface ADIFPlaceMenu : NSObject <NSMenuDelegate>
@end

@implementation ADIFPlaceMenu
- (void)menuNeedsUpdate:(NSMenu *)menu {
    NSString *panel = [menu.identifier substringFromIndex:@"console.place.".length];
    [ADIFConsole.shared fillPlace:menu panel:panel target:self action:@selector(placeChosen:)];
}
- (void)placeChosen:(NSMenuItem *)item {
    NSArray *what = item.representedObject;
    [ADIFConsole.shared place:what[0] beside:what[1] side:[what[2] intValue]];
}
@end

#pragma mark - What the hosts of the panels and the menu call

namespace console {

bool active() { return ADIFConsole.shared.active; }

layout::View view() { return [ADIFConsole.shared view]; }

void showView(layout::View view) { [ADIFConsole.shared showView:view]; }

bool keeps(const char *panel) { return [ADIFConsole.shared keeps:@(panel)]; }

void documentChanged() { [ADIFConsole.shared titleWindow]; }

void setViewItems(NSArray<NSMenuItem *> *items) { [ADIFConsole.shared setViewItems:items]; }

bool openLogging() { return [ADIFConsole.shared openProfile:"map-focus" allowEmptyQso:NO]; }

bool openContest() { return [ADIFConsole.shared openProfile:"log-focus" allowEmptyQso:NO]; }

void openSpots() { [ADIFConsole.shared openProfile:"spots-focus" allowEmptyQso:YES]; }

NSMenuItem *optionsMenuItem() { return [ADIFConsole.shared optionsMenuItem]; }

void retitleMenu() { [ADIFConsole.shared retitleMenu]; }

void setStatus(const std::string &text) {
    gStatus = text;
    [ADIFConsole.shared setStatus:ADIFString(text)];
}

void setSection(const std::string &panel, const std::string &brief, const std::string &full, int severity) {
    StatusSection &s = gSections[panel];
    if (s.brief == brief && s.full == full && s.severity == severity) return;
    s = {brief, full, severity};
    [ADIFConsole.shared showSections];
}

void setApplyPanesHandler(void (^handler)(void)) { gApplyPanes = handler; }

void setListSuppressedHandler(void (^handler)(bool on)) { gSetListSuppressed = handler; }

void setActivationCalls(const ActivationCalls &calls) { gActivationCalls = calls; }

const ActivationCalls &activationCalls() { return gActivationCalls; }

bool apart(const char *panel) { return [ADIFConsole.shared apart:@(panel)]; }

NSMenu *placeMenu(const char *panel) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:T(@"Place")];
    menu.identifier = [@"console.place." stringByAppendingString:@(panel)];
    static ADIFPlaceMenu *filler = [[ADIFPlaceMenu alloc] init];
    menu.delegate = filler;  // filled as it opens, from the frames then
    return menu;
}

bool place(const char *panel, const char *beside, int side) { return [ADIFConsole.shared place:@(panel) beside:@(beside) side:side]; }

bool add(const char *panel) { return [ADIFConsole.shared add:@(panel)]; }

bool paneShown(const char *panel, const char *pane) { return [ADIFConsole.shared paneShown:panel pane:pane]; }

NSRect panelFrame(const char *panel) { return [ADIFConsole.shared frameOfPanel:panel]; }

bool growFrame(const char *panel, CGFloat by) { return [ADIFConsole.shared growFrameOf:@(panel) by:by]; }

void keepPanelFrame(const char *panel, NSRect frame) { [ADIFConsole.shared keepFrame:frame ofPanel:panel]; }

void setPane(const char *panel, const char *pane, bool shown) { [ADIFConsole.shared setPane:panel pane:pane shown:shown]; }

bool adopt(ADIFPanelHost *host) { return [ADIFConsole.shared adopt:host]; }

bool hide(ADIFPanelHost *host) { return [ADIFConsole.shared hideHost:host]; }

bool visible(ADIFPanelHost *host) { return [ADIFConsole.shared hostShows:host]; }

void openInWindow(const char *panel) { [ADIFConsole.shared openInWindow:@(panel)]; }

void retitle(ADIFPanelHost *host) { [ADIFConsole.shared retitleHost:host]; }

}  // namespace console
