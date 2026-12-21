// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Console: see Console.h. Its parts: the panels by their ids, the console's window, its settings, opening and closing,
// the panels' hosts adopted into frames and the frames' actions, the layouts and Console Layout Options, operating styles, the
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

// Where a style's own layout is kept (its Save): consoleStyleLayout and the style's id capitalised ("consoleStyleLayoutSocial").
std::string styleLayoutOf(const std::string &style) {
    std::string id = style;
    if (!id.empty()) id[0] = (char)std::toupper((unsigned char)id[0]);
    return id;
}

// Keeps `text`, what this build writes, under a layout's key (or a style's own layout's entry), unless the key keeps a layout of
// another version, a newer build's: that stays as it is (adif_layout.h, keep), so it survives a run of this build.
void keepLayoutText(const settings::Text &key, const std::string &text) { key.set(layout::keep(key.get(), text)); }
void keepStyleLayoutText(const std::string &style, const std::string &text) {
    std::string id = styleLayoutOf(style);
    settings::consoleStyleLayout.setText(id, layout::keep(settings::consoleStyleLayout.text(id), text));
}

// Shown, as the Panels menu shows it: opened (into its frame when the console holds its place), or brought forward.
void openPanel(NSString *panel) {
    if (panel) panels::setShown(panel.UTF8String, true);
}

// What each of Console Layout Options' Resets puts back, said as its item's tooltip.
NSString *layoutResetTip() {
    return T(@"The layout chosen as it comes: your changes to it (its panels, tabs, splits, frame sizes and its panels' own windows) forgotten");
}
NSString *toolsResetTip() {
    return T(@"Every tool window and Settings centred at its first size: where you left them forgotten. They belong to no layout.");
}

// The Map's calls (setApplyPanesHandler, setListSuppressedHandler): the shell's, which may name the Map.
void (^gApplyPanes)(void);
void (^gSetListSuppressed)(bool on);

}  // namespace

#pragma mark - The class of the window

@interface ADIFConsoleWindow : NSWindow
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

@implementation ADIFConsoleWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.keyEquivalent && self.keyEquivalent(event)) return YES;
    return [super performKeyEquivalent:event];
}
// A right-click or Control-click anywhere on a frame's header shows the header's menu (its menuForEvent:), over its controls too:
// left to them, a pop-up opens its own menu on a Control-click and a label or the tabs keep a right-click from the header.
- (void)sendEvent:(NSEvent *)event {
    BOOL menuClick = event.type == NSEventTypeRightMouseDown ||
                     (event.type == NSEventTypeLeftMouseDown && (event.modifierFlags & NSEventModifierFlagControl));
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
- (BOOL)openActivation;
- (BOOL)openLogging;
- (NSMenuItem *)optionsMenuItem;
- (void)retitleMenu;
- (void)closeLayout;
- (void)presetChosen:(NSMenuItem *)sender;
- (BOOL)shows:(NSString *)panel;
- (void)setStatus:(NSString *)text;
@end

// The console: its arrangement (adif::layout; saved as `consoleLayout`, and the preset it came from
// as `consoleLayoutPreset`; a saved layout of another version, a newer build's, is read as nothing
// and kept as it is), shown as a tree of split views whose leaves are frames, one per stack
// of panels. Each panel's content is a view controller in its panel host (PanelHost.h): adopted, it is
// a child of the console window's and its view sits in its frame (the front one of a stack shows; the
// others wait behind their tabs), and the panel shows, hides and is asked through its host. Only what
// has been adopted is shown; a panel in the arrangement that hasn't opened yet (New QSO before an
// activation's log exists) takes its place when it opens. A panel not in the arrangement opens as a
// window of its own, unless it was closed from the console: then it goes back to its place there
// (kept in the arrangement). Each layout keeps your changes to it (Restore Default Layout forgets
// them), and the frames are kept at least as big as their panels need.
@implementation ADIFConsole {
    ADIFConsoleWindow *_host;
    NSView *_treeHolder;
    NSTextField *_statusText, *_statusClock;
    id<ADIFTicking> _clock;  // the status bar's clock on the clocks' shared tick (ui::onTheSecond) while the console is open
    layout::Arrangement _layout;
    std::map<std::string, layout::Arrangement> _adjusted;  // each layout as you changed it, by its id (`consoleLayoutsAdjusted`)
    std::string _presetId;  // the layout it started from, built in or yours ("mine:" and its name); Console Layout Options ticks it
    std::vector<layout::Named> _mine;  // your own layouts (Save Layout As...), kept as `consoleLayouts`
    std::map<std::string, layout::Arrangement> _styleLayouts;  // a style's own (its Save), by the style's id
    layout::Arrangement _beforeStyle;  // the console before a style last arranged it (Restore Previous Layout)
    std::string _beforeStyleId;
    BOOL _beforeStyleActive, _hasBeforeStyle;
    BOOL _builtListShows;  // the frames were sized with the Map's list showing
    BOOL _rebuilding;
    BOOL _loaded;
    BOOL _active, _batching, _closing, _sizing, _saveQueued;
    std::string _builtShape;  // the tree the frames were built for
    NSView *_root;            // the frames' tree
    NSMutableArray<ADIFConsoleFrame *> *_frames;               // one per stack shown, in order
    NSMutableDictionary<NSString *, NSView *> *_content;   // the adopted panels' views, by id, while in the console
    NSMapTable<NSString *, ADIFPanelHost *> *_hosts;       // the adopted panels' hosts, by id, while in the console (PanelHost.h)
    NSMapTable<NSView *, NSNumber *> *_shares;             // each frame's or split's share of its split
    NSMenu *_optionsMenu;
    NSMenuItem *_optionsMenuItem;
    ADIFConsoleToolbar *_toolbar;  // its window's (ConsoleToolbar.h)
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
- (NSWindow *)host { return _host; }

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _content = [NSMutableDictionary dictionary];
    _hosts = [NSMapTable strongToWeakObjectsMapTable];
    _shares = [NSMapTable weakToStrongObjectsMapTable];
    _told = [NSMapTable weakToStrongObjectsMapTable];
    _frames = [NSMutableArray array];
    return self;
}

// In the arrangement, and adopted: showing (in front, or behind a tab).
- (BOOL)shows:(NSString *)panel {
    return panel && _content[panel] && layout::inConsole(_layout, panel.UTF8String);
}

// What has been adopted, of what the arrangement holds: the tree shown.
- (layout::Arrangement)shownLayout {
    std::vector<std::string> adopted;
    for (NSString *panel in _content) adopted.push_back(panel.UTF8String);
    return layout::tidy(_layout, adopted);
}

- (const layout::Preset *)presetOf:(NSInteger)index {
    return index >= 0 && (size_t)index < layout::presets().size() ? &layout::presets()[(size_t)index] : nullptr;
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
    if (!saved.empty() && ![self arrangementFor:_presetId]) _presetId.clear();  // yours, since deleted: none ticked
    if (saved.empty() && !layout::preset(_presetId)) _presetId = layout::standardPreset(settings::layoutPreset.get()).id;  // migrate's
    // The Map's panes as an earlier version kept them, settings of their own (mapSidebar, mapList, mapSelected): moved into the
    // arrangement, once.
    static const std::pair<const settings::Flag *, const char *> kOldPanes[] = {
        {&settings::mapSidebar, "sidebar"}, {&settings::mapList, "list"}, {&settings::mapSelected, "selected"}};
    bool moved = false;
    for (const auto &[kept, pane] : kOldPanes) {
        std::string v = kept->text();
        if (v != "0" && v != "1") continue;
        _layout = layout::setPane(_layout, layout::kMap, pane, v == "1");
        kept->clear();
        moved = true;
    }
    if (moved) [self saveSettings];
}

// A layout by its id: built in, yours ("mine:" and its name), or a style's own ("style:" and its id).
- (const layout::Arrangement *)arrangementFor:(const std::string &)id {
    if (const layout::Preset *p = layout::preset(id)) return &p->arrangement;
    if (id.rfind("style:", 0) == 0) {
        std::string style = id.substr(6);
        if (!_styleLayouts.count(style))
            if (std::optional<layout::Arrangement> a = layout::read(settings::consoleStyleLayout.text(styleLayoutOf(style))))
                _styleLayouts[style] = *a;
        auto it = _styleLayouts.find(style);
        return it == _styleLayouts.end() ? nullptr : &it->second;
    }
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
    [self showLayoutInForce];  // every change of the layout in force is saved here
}

// The toolbar's layout menu names the layout in force: a built-in one by its name (a style's own, kept by its Save, by its style's
// layout's), yours by your name for it, none (yours deleted while in force) as Console Layout Options; its tooltip says what it is for.
- (void)showLayoutInForce {
    if (!_toolbar) return;
    NSString *name = T(@"Console Layout Options"), *tip = name;
    bool own = _presetId.rfind("style:", 0) == 0;
    if (const layout::Preset *p = layout::preset(own ? _presetId.substr(6) : _presetId)) {
        name = T(@(p->name));
        tip = own ? T(@"Yours, kept with Save") : T(@(p->description));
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
    });
}

#pragma mark - The window and its status bar

- (void)makeHost {
    if (_host) return;
    _host = [[ADIFConsoleWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1280, 800)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    _host.title = T(@"Operating Console");
    _host.identifier = @"console.window";
    // Its toolbar, before its frame is set: a window takes a toolbar by growing round its content, and the frame kept is the whole
    // window's. Unified with the title bar (11.0).
    [self optionsMenuItem];
    _toolbar = [[ADIFConsoleToolbar alloc] initWithLayouts:_optionsMenu];
    _host.toolbarStyle = NSWindowToolbarStyleUnified;
    _host.toolbar = _toolbar.toolbar;
    [self showLayoutInForce];
    _host.releasedWhenClosed = NO;
    _host.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    _host.autorecalculatesKeyViewLoop = YES;
    _host.delegate = self;
    theme::host(_host);  // the console themes its frames, once
    __weak ADIFConsole *me = self;
    _host.keyEquivalent = ^BOOL(NSEvent *e) { return [me keyEquivalent:e]; };
    [_host setFrameUsingName:@"ADIFLoggingLayout"];  // on the screen it was last on, which it fills as it opens (fillScreen)
    [_host setFrameAutosaveName:@"ADIFLoggingLayout"];

    NSView *root = _host.contentView;
    _treeHolder = [[NSView alloc] initWithFrame:NSZeroRect];
    _treeHolder.translatesAutoresizingMaskIntoConstraints = NO;
    // The status bar: the log and what was last done on the left, the UTC time on the right.
    NSView *status = [[NSView alloc] initWithFrame:NSZeroRect];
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
    _statusClock = [NSTextField labelWithString:@""];
    _statusClock.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
    _statusClock.textColor = theme::faint();
    _statusClock.identifier = @"console.clock";
    _statusClock.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusClock setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_statusClock setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    for (NSView *v in @[ statusRule, _statusText, _statusClock ]) [status addSubview:v];
    [root addSubview:_treeHolder];
    [root addSubview:status];
    [NSLayoutConstraint activateConstraints:@[
        [_treeHolder.topAnchor constraintEqualToAnchor:root.topAnchor],
        [_treeHolder.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_treeHolder.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_treeHolder.bottomAnchor constraintEqualToAnchor:status.topAnchor constant:-theme::kMargin],
        [status.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [status.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [status.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [status.heightAnchor constraintEqualToConstant:kStatusHeight],
        [statusRule.topAnchor constraintEqualToAnchor:status.topAnchor],
        [statusRule.leadingAnchor constraintEqualToAnchor:status.leadingAnchor],
        [statusRule.trailingAnchor constraintEqualToAnchor:status.trailingAnchor],
        [_statusText.leadingAnchor constraintEqualToAnchor:status.leadingAnchor constant:theme::kMargin],
        [_statusText.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
        [_statusClock.leadingAnchor constraintEqualToAnchor:_statusText.trailingAnchor constant:theme::kSpacing],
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

- (BOOL)keyEquivalent:(NSEvent *)event {
    NSView *responder = [_host.firstResponder isKindOfClass:NSView.class] ? (NSView *)_host.firstResponder : nil;
    for (NSString *key in _content) {
        if (!responder || ![responder isDescendantOf:_content[key]]) continue;
        if ([[_hosts objectForKey:key] keyEquivalent:event]) return YES;  // its panel's (the Map's shortcuts), through its host
        if ([_content[key] performKeyEquivalent:event]) return YES;
        // Return and Escape belong to the frame with the focus, not to another frame's buttons.
        NSString *k = event.charactersIgnoringModifiers;
        return k.length == 1 && ([k characterAtIndex:0] == '\r' || [k characterAtIndex:0] == 27);
    }
    return NO;
}

#pragma mark - Opening and closing

// Start Logging, Start Activation and Start Contest: each its layout and its own set-up (the shell, Tools/StartActivation.mm and
// Tools/Contest.mm do the set-up). The console opened in the layout, or put in it when it is open. An activation's log may be made
// after it opens.
- (BOOL)openProfile:(const std::string &)layoutId allowEmptyQso:(BOOL)allowEmptyQso {
    if (!_active) return [self openPreset:layoutId allowEmptyQso:allowEmptyQso];
    [self applyPreset:layoutId];
    // New QSO has the keyboard, as when the layout opens the console with it first: one already in the console isn't opened again,
    // and its frame's rebuild took the keyboard from it, so it is asked again for the field it last asked for (its call field as it
    // opens), after the panels opened beside it (the Map asks as it opens). No other rebuild asks again: a request isn't given back later.
    NSString *qso = ADIFString(layout::kNewQso);
    if ([self shows:qso]) [[_hosts objectForKey:qso] askAgain];
    return YES;
}

- (BOOL)openActivation {
    return [self openProfile:"activation" allowEmptyQso:YES];
}

- (BOOL)openLogging {
    return [self openProfile:"logging" allowEmptyQso:NO];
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

- (BOOL)openPreset:(const std::string &)presetId allowEmptyQso:(BOOL)allowEmptyQso {
    _closing = NO;
    [self loadSettings];
    const layout::Arrangement was = _layout;  // put back if New QSO won't open
    const std::string wasId = _presetId;
    if (!presetId.empty()) [self takePreset:presetId];
    if (!layout::inConsole(_layout, layout::kNewQso) && layout::shown(_layout).empty())  // nothing left: its layout again
        [self takePreset:[self arrangementFor:_presetId] ? _presetId : layout::presets()[0].id];
    [self makeHost];
    _active = YES;
    _batching = YES;
    _builtShape.clear();
    // New QSO first, before the console shows: it must open, unless an activation's log is still to be made (it takes its place when
    // it opens). When it won't (a document that isn't a log; it says why), nothing has been taken in, moved, shown or saved.
    NSString *qso = ADIFString(layout::kNewQso);
    if (layout::inConsole(_layout, layout::kNewQso)) {
        openPanel(qso);
        if (![_hosts objectForKey:qso] && !allowEmptyQso) {
            _batching = NO;
            _active = NO;
            bool panes = _layout.panes != was.panes;
            _layout = was;
            _presetId = wasId;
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
        if (id != layout::kNewQso && layout::inConsole(_layout, id)) openPanel(ADIFString(id));
    _batching = NO;
    windowing::placePanelWindows();  // once what the console holds has left its own window: the rest, where the layout has them
    [self rebuild];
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

- (void)closeLayout {
    if (!_active) return;
    [self disownAll];
    [self stopClock];
    _active = NO;
    [_host orderOut:nil];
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
// kept, for opening it there again.
- (void)closePanel:(NSString *)panel {
    if (!panel || !layout::inConsole(_layout, panel.UTF8String)) return;
    _layout = layout::closePanel(_layout, panel.UTF8String);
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

// Its place in the arrangement, or the one it was closed from (back there); with neither it stays in its own window, rather than
// put out what is in a frame (New QSO, in the middle of an activation).
- (BOOL)adopt:(ADIFPanelHost *)h {
    NSString *panel = h.panelId;
    if (!_active || _closing || !panel) return NO;
    if (!layout::inConsole(_layout, panel.UTF8String)) {
        if (!_layout.closed.count(panel.UTF8String)) return NO;
        _layout = layout::reopenPanel(_layout, panel.UTF8String);
        [self saveSettings];
    }
    if (!_content[panel]) {
        [h movedToConsole];
        [[self controller] addChildViewController:h.content];
        _content[panel] = h.content.view;
        [_hosts setObject:h forKey:panel];
    }
    if (!_batching) {  // shown: its tab to the front
        _layout = layout::bringToFront(_layout, panel.UTF8String);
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
// console closed while it showed (disownAll), and out of a layout (applyArrangement:) or of its frame's menu (assign:to:).
- (void)closedHost:(ADIFPanelHost *)h {
    [h closedInConsole];
}

// Its frame closed, its place kept.
- (BOOL)hideHost:(ADIFPanelHost *)h {
    if ([_hosts objectForKey:h.panelId] != h || _closing) return [_hosts objectForKey:h.panelId] == h;
    [self closePanel:h.panelId];
    return YES;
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

// A frame dragged onto another's body: the two swap what they show.
- (void)swap:(int)from with:(int)to {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    _layout = layout::swap(_layout, a.UTF8String, b.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame dragged onto another's header: its front panel a tab there.
- (void)stack:(int)from onto:(int)to {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    _layout = layout::moveToTab(_layout, a.UTF8String, b.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame's Split Right or Split Down: `panel` in a frame of its own beside it, the region in two
// (from another frame or tab, or opened into it).
- (void)split:(int)index with:(NSString *)panel side:(int)side {
    NSString *here = [self frontOf:index];
    if (!panel || !here || [panel isEqual:here]) return;
    BOOL inConsole = layout::inConsole(_layout, panel.UTF8String);
    _layout = layout::splitBeside(_layout, panel.UTF8String, here.UTF8String, (layout::Side)side);
    [self saveSettings];
    if (!inConsole) openPanel(panel);  // into its place in the console
    [self rebuild];
    ADIFPanelShownChanged();
}

// A frame's Side by Side or One Above the Other: the frames of its split so.
- (void)align:(int)index kind:(int)kind {
    NSString *here = [self frontOf:index];
    if (!here) return;
    _layout = layout::alignSplit(_layout, here.UTF8String, kind == 2 ? layout::Node::Kind::Column : layout::Node::Kind::Row);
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
    _layout = layout::moveFrame(_layout, here.UTF8String, "", (layout::Side)side, part);
    [self saveSettings];
    [self rebuild];
}

// A frame dropped near another's edge: beside it there, that region in two.
- (void)moveFrame:(int)from beside:(int)to side:(int)side {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    _layout = layout::moveFrame(_layout, a.UTF8String, b.UTF8String, (layout::Side)side);
    [self saveSettings];
    [self rebuild];
}

// A frame's Add Tab: the panel a tab there, from another frame, or opened into it.
- (void)addTab:(NSString *)panel to:(int)index {
    NSString *here = [self frontOf:index];
    if (!panel || !here || [panel isEqual:here]) return;
    BOOL inConsole = layout::inConsole(_layout, panel.UTF8String);
    _layout = inConsole ? layout::moveToTab(_layout, panel.UTF8String, here.UTF8String)
                        : layout::showInConsole(_layout, panel.UTF8String, here.UTF8String);
    [self saveSettings];
    if (!inConsole) openPanel(panel);  // into its place in the console
    [self rebuild];
    ADIFPanelShownChanged();
}

// A frame's Move to Its Own Frame: its tab in front at the end of the console's top row.
- (void)splitOut:(int)index {
    NSString *panel = [self frontOf:index];
    if (!panel || _frames[(NSUInteger)index].panels.count < 2) return;
    _layout = layout::showInConsole(layout::hide(_layout, panel.UTF8String), panel.UTF8String);
    [self saveSettings];
    [self rebuild];
}

- (void)tab:(int)index panel:(NSString *)panel {
    if (!panel) return;
    _layout = layout::bringToFront(_layout, panel.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame's menu: that panel here (nil: Empty). One already in the console swaps places with this frame's.
- (void)assign:(NSString *)panel to:(int)index {
    NSString *old = [self frontOf:index];
    if ([panel isEqual:old] || !old) return;
    if (!panel) return [self closePanel:old];
    if (layout::inConsole(_layout, panel.UTF8String)) {
        _layout = layout::swap(_layout, old.UTF8String, panel.UTF8String);
        [self saveSettings];
        [self rebuild];
        return;
    }
    _layout = layout::hide(layout::showInConsole(_layout, panel.UTF8String, old.UTF8String), old.UTF8String);  // in its place
    [self saveSettings];
    [self closedHost:[_hosts objectForKey:old]];
    [self disown:old];
    openPanel(panel);
    [self rebuild];
    ADIFPanelShownChanged();
}

#pragma mark - Layouts and Console Layout Options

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

// An arrangement, as the console's now: what it no longer holds closed, what it holds opened into its place.
- (void)applyArrangement:(const layout::Arrangement &)next id:(const std::string &)id {
    [self loadSettings];
    windowing::settleFrames();  // a panel's window just moved was left there in the layout before
    std::set<std::string> was;  // the panels the console showed
    for (const std::string &id : inOrder())
        if ([self shows:ADIFString(id)]) was.insert(id);
    bool panes = next.panes != _layout.panes;
    _layout = next;
    _presetId = id;
    [self saveSettings];
    if (panes && gApplyPanes) gApplyPanes();
    if (!_active) return windowing::placePanelWindows();
    _batching = YES;
    for (const std::string &id : inOrder()) {
        NSString *panel = ADIFString(id);
        bool in = layout::inConsole(_layout, id);
        if (was.count(id) && !in) {
            [self closedHost:[_hosts objectForKey:panel]];
            [self disown:panel];
        } else if (!was.count(id) && in) {
            openPanel(panel);
        }
    }
    _batching = NO;
    windowing::placePanelWindows();  // the panels in windows of their own, where this layout has them; task windows stay
    _builtShape.clear();
    [self rebuild];
    ADIFPanelShownChanged();
}

// A layout chosen, the one ticked too: its panels back where it puts them (after tabs, swaps or closes).
- (void)presetChosen:(NSMenuItem *)sender {
    if (const layout::Preset *p = [self presetOf:sender.tag]) [self applyPreset:p->id];
}

// Console Layout Options' frames: in the console (at the end of its top row), or out of it.
- (void)frameToggled:(NSMenuItem *)sender {
    NSString *panel = sender.representedObject;
    if (!panel) return;
    [self loadSettings];
    if (layout::inConsole(_layout, panel.UTF8String)) {
        if (_active) return [self closePanel:panel];
        _layout = layout::closePanel(_layout, panel.UTF8String);
        [self saveSettings];
        return;
    }
    _layout = layout::reopenPanel(_layout, panel.UTF8String);
    [self saveSettings];
    if (!_active) return;
    if (_content[panel]) {  // already adopted (behind nothing: it was out of the arrangement)
        [self rebuild];
        return;
    }
    openPanel(panel);
}

// The frames back to their first sizes: the built-in layout's shares when the console is still its
// shape, else by what each needs.
- (void)resetSizes:(id)sender {
    [self loadSettings];
    const layout::Arrangement *p = [self arrangementFor:_presetId];
    if (p && shapeOf(p->console) == shapeOf(_layout.console)) {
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

// Console Layout Options as it opens: your layouts listed, the layout in force and the panels in the console ticked; then validated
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
            mi.state = panel && layout::inConsole(_layout, panel.UTF8String) ? NSControlStateValueOn : NSControlStateValueOff;
        } else if (mi.action == @selector(mineChosen:)) {
            mi.state = _presetId == "mine:" + std::string([mi.representedObject UTF8String]) ? NSControlStateValueOn : NSControlStateValueOff;
        }
    }
    [menu update];
}

// Console Layout Options' items enabled as the console is now (HIG, Menus: "Show people when a menu item is unavailable"), by AppKit's
// validation of each item's target, as the menu shows and before a key equivalent (one set in App Shortcuts) runs an item: Save Layout
// As... while the console is open, Delete Saved Layout... while a layout of yours is in force, Restore Default Layout once the layout in
// force was changed, Reset Tool Windows once one was left somewhere.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    [self loadSettings];
    SEL action = item.action;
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
    NSTextField *help = [NSTextField wrappingLabelWithString:T(@"A layout of your own: the console's panels, tabs and frame sizes as they are "
                                                               @"now, and the Map's panes. Console Layout Options lists it with the others.")];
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

#pragma mark - Operating styles arrange the panels

// A style chosen in the Map's Operating Style menu while Arrange Panels is on (Console.h, stylesArrange).

- (std::string)styleLayoutId:(const std::string &)style {
    std::string own = "style:" + style;
    return [self arrangementFor:own] ? own : style;  // its own (Save), else its built-in layout
}

// The text field being typed in, if any: it keeps the keyboard when a style moves the panels.
- (NSView *)typingField {
    NSResponder *r = NSApp.keyWindow.firstResponder;
    if (![r isKindOfClass:NSTextView.class] || !((NSTextView *)r).isFieldEditor) return nil;
    id field = ((NSTextView *)r).delegate;
    return [field isKindOfClass:NSView.class] ? field : nil;
}

// The style's layout as its Info names it (its own from Save, else its built-in one): the console as it was last changed while that
// layout was in force is forgotten, as Restore Default Layout forgets it, so a panel closed then (the Map) is back in its place.
- (void)arrangeForStyle:(const std::string &)style {
    [self loadSettings];
    std::string id = [self styleLayoutId:style];
    if (![self arrangementFor:id]) return;
    windowing::settleFrames();
    _beforeStyle = _layout, _beforeStyleId = _presetId, _beforeStyleActive = _active, _hasBeforeStyle = YES;
    [self forgetAdjusted:id];
    NSView *typing = [self typingField];
    if (_active) [self applyPreset:id];
    else [self openPreset:id allowEmptyQso:YES];  // no log yet: New QSO's place waits for one
    if (typing.window) [typing.window makeFirstResponder:typing];
}

- (void)keepStyleLayout:(const std::string &)style {
    [self loadSettings];
    if (!_active) return;
    windowing::settleFrames();
    if (_root && layout::shown([self shownLayout]) == layout::shown(_layout)) [self recordShares:_root];
    keepStyleLayoutText(style, layout::write(_layout));
    _styleLayouts[style] = _layout;
    _presetId = "style:" + style;
    [self saveSettings];
}

- (void)forgetStyleLayout:(const std::string &)style {
    windowing::settleFrames();  // before, so that nothing kept later brings it back
    keepStyleLayoutText(style, std::string());  // cleared, unless a newer build's
    _styleLayouts.erase(style);
    [self loadSettings];
    [self forgetAdjusted:style];  // its built-in layout as it comes, too
    [self forgetAdjusted:"style:" + style];
}

- (BOOL)styleLayoutDiffers:(const std::string &)style {
    [self loadSettings];
    const layout::Arrangement *a = [self arrangementFor:[self styleLayoutId:style]];
    return _active && a && shapeOf(a->console) != shapeOf(_layout.console);
}

- (BOOL)styleLayoutIsOwn:(const std::string &)style {
    [self loadSettings];
    return [self arrangementFor:"style:" + style] != nullptr;
}

// Restore Previous Layout: the console as it was before the style arranged it (when it was open;
// opened by the style, it stays open: closing it puts each panel back in its window).
- (void)restoreBeforeStyle {
    if (!_hasBeforeStyle) return;
    _hasBeforeStyle = NO;
    if (_beforeStyleActive && _active) [self applyArrangement:_beforeStyle id:_beforeStyleId];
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

#pragma mark - Making Console Layout Options

- (NSMenuItem *)optionsMenuItem {
    if (_optionsMenuItem) return _optionsMenuItem;
    [self loadSettings];
    _optionsMenu = [[NSMenu alloc] initWithTitle:T(@"Console Layout Options")];
    _optionsMenu.delegate = self;
    // Its groups' headings (ui::menuHeading: section headers, in title case), each by its identifier.
    auto heading = [&](NSString *title, NSString *identifier) {
        NSMenuItem *item = ui::menuHeading(T(title));
        item.identifier = identifier;
        [_optionsMenu addItem:item];
    };
    heading(N(@"Standard Layouts"), @"org.nextpad.adiflint.layouts.standard");
    for (size_t i = 0; i < layout::presets().size(); ++i) {
        if (i == layout::standardCount()) {
            [_optionsMenu addItem:NSMenuItem.separatorItem];
            heading(N(@"Operating Layouts"), @"org.nextpad.adiflint.layouts.operating");
        }
        NSMenuItem *mi = [_optionsMenu addItemWithTitle:T(@(layout::presets()[i].name)) action:@selector(presetChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = (NSInteger)i;
        mi.toolTip = T(@(layout::presets()[i].description));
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
    _optionsMenuItem = [[NSMenuItem alloc] initWithTitle:T(@"Console Layout Options") action:nil keyEquivalent:@""];
    _optionsMenuItem.submenu = _optionsMenu;
    return _optionsMenuItem;
}

- (void)retitleMenu {
    if (_host) _host.title = T(@"Operating Console");
    [_toolbar retitle];
    [self showLayoutInForce];
    // Each frame's header in the language now chosen; its ⋯ and context menus are made in the language as they open.
    for (ADIFConsoleFrame *f in _frames) [f retitle];
    if (!_optionsMenuItem) return;
    _optionsMenuItem.title = T(@"Console Layout Options");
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
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.operating"])
            mi.title = T(@"Operating Layouts");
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
    f.onChoose = ^(int at, NSString *panel) { [me assign:panel to:at]; };
    f.onClose = ^(int at) {
        ADIFConsole *ws = me;
        [ws closePanel:[ws frontOf:at]];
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
    ADIFConsoleFrame.mapListShows = listShows;
    if (listShows != _builtListShows) _builtShape.clear();  // the Map's least size changed: sized afresh
    _builtListShows = listShows;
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
            _host.contentMinSize = NSMakeSize(std::max<CGFloat>(least.width, 480), least.height + kStatusHeight + theme::kMargin);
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
    _host.contentMinSize = NSMakeSize(std::max<CGFloat>(m.width, 480), m.height + kStatusHeight + theme::kMargin);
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
    // Only a divider dragged (not the window resized, nor the frames' first sizes), and only while
    // the tree shown is the whole arrangement (its paths then name the same nodes).
    if (_sizing || _batching || !_active || _host.inLiveResize || NSApp.currentEvent.type != NSEventTypeLeftMouseDragged) return;
    if (layout::shown([self shownLayout]) != layout::shown(_layout)) return;
    layout::Node *n = nodeAt(_layout.console, s.identifier ?: @"");
    if (!n || n->children.size() != s.subviews.count) return;
    double total = 0;
    for (NSView *k in s.subviews) total += s.isVertical ? NSWidth(k.frame) : NSHeight(k.frame);
    if (total <= 0) return;
    for (NSUInteger i = 0; i < s.subviews.count; ++i)
        n->children[i].share = (s.isVertical ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame)) / total;
    [self queueSave];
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

#pragma mark - What the hosts of the panels and the menu call

namespace console {

bool active() { return ADIFConsole.shared.active; }

bool openActivation() { return [ADIFConsole.shared openActivation]; }

bool openContest() { return [ADIFConsole.shared openProfile:"contest" allowEmptyQso:NO]; }

bool openLogging() { return [ADIFConsole.shared openLogging]; }

NSMenuItem *optionsMenuItem() { return [ADIFConsole.shared optionsMenuItem]; }

void retitleMenu() { [ADIFConsole.shared retitleMenu]; }

void setStatus(const std::string &text) {
    gStatus = text;
    [ADIFConsole.shared setStatus:ADIFString(text)];
}

void setApplyPanesHandler(void (^handler)(void)) { gApplyPanes = handler; }

void setListSuppressedHandler(void (^handler)(bool on)) { gSetListSuppressed = handler; }

bool paneShown(const char *panel, const char *pane) { return [ADIFConsole.shared paneShown:panel pane:pane]; }

NSRect panelFrame(const char *panel) { return [ADIFConsole.shared frameOfPanel:panel]; }

void keepPanelFrame(const char *panel, NSRect frame) { [ADIFConsole.shared keepFrame:frame ofPanel:panel]; }

bool stylesArrange() { return settings::stylesArrangePanels.get(); }

void setStylesArrange(bool on) { settings::stylesArrangePanels.set(on); }

void styleChosen(const std::string &style) {
    if (!style.empty() && stylesArrange()) [ADIFConsole.shared arrangeForStyle:style];
}

void keepStyleLayout(const std::string &style) {
    if (stylesArrange()) [ADIFConsole.shared keepStyleLayout:style];
}

void forgetStyleLayout(const std::string &style) { [ADIFConsole.shared forgetStyleLayout:style]; }

bool styleLayoutDiffers(const std::string &style) { return stylesArrange() && [ADIFConsole.shared styleLayoutDiffers:style]; }

void restoreBeforeStyle() { [ADIFConsole.shared restoreBeforeStyle]; }

std::string styleLayoutName(const std::string &style) {
    if (!stylesArrange()) return tr("Not arranged: Arrange Panels is off");
    if ([ADIFConsole.shared styleLayoutIsOwn:style]) return tr("Yours, kept with Save");
    const adif::layout::Preset *p = adif::layout::preset(style);
    return p ? tr(p->description) : std::string();
}

void setPane(const char *panel, const char *pane, bool shown) { [ADIFConsole.shared setPane:panel pane:pane shown:shown]; }

bool adopt(ADIFPanelHost *host) { return [ADIFConsole.shared adopt:host]; }

bool hide(ADIFPanelHost *host) { return [ADIFConsole.shared hideHost:host]; }

bool visible(ADIFPanelHost *host) { return [ADIFConsole.shared hostShows:host]; }

void retitle(ADIFPanelHost *host) { [ADIFConsole.shared retitleHost:host]; }

}  // namespace console
