// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Where the plugin's windows were left: see WindowFrames.h. Its parts: the keeper (putting back, keeping, full screen), and the calls.
//
// A keeper goes with each window (an associated object) and tells a move of the user's from the plugin's own: `_given` is the frame the
// keeper last gave the window, or last kept of it, so a frame that is any other was made since. The window's notifications say when
// (NSWindow.h): a resize by the mouse, or a zoom, has an end of its own there; a move has none, so it has ended once nothing moved for
// kSettle.
#import "Windowing/WindowFrames.h"

#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Windowing/Console.h"
#include "adif_layout.h"

#import <objc/runtime.h>

#include <vector>

namespace {

namespace layout = adif::layout;

const NSTimeInterval kSettle = 0.5;         // as a console divider's (Console.mm, queueSave)
const NSTimeInterval kEntering = 3.0;       // longer than AppKit's animation into full screen: an entry not done by then has failed
const NSTimeInterval kScreensSettle = 2.0;  // how long after the displays changed a window's move is taken for AppKit's
NSTimeInterval gScreensChanged = -kScreensSettle;  // when they last did (systemUptime)

NSRect rectOf(const layout::Frame &f) { return NSMakeRect(f.x, f.y, f.w, f.h); }
layout::Frame frameOf(NSRect r) { return {NSMinX(r), NSMinY(r), NSWidth(r), NSHeight(r)}; }

bool onAScreen(NSRect r) {
    for (NSScreen *s in NSScreen.screens)
        if (NSIntersectsRect(s.frame, r)) return true;
    return false;
}

}  // namespace

@interface ADIFFrameKeeper : NSObject
- (instancetype)initWithWindow:(NSWindow *)window panel:(NSString *)panel;
@property(nonatomic, readonly) NSString *panel;  // its panel's id; nil: a task window's, or Settings'
@property(nonatomic, readonly) BOOL astray;      // left somewhere, but nowhere kept now
- (void)place;                      // where it was left, the first time; fitted to the screens, every time
- (void)placeInLayout;              // the layout in force is another
- (void)takePlaceOf:(NSRect)other;  // its top left corner at that frame's, unless it was left somewhere
- (void)reset;                      // as if never left anywhere: centred at its first size
- (void)taken;         // the frame it has now is the one it was given (AppKit may have moved it as it showed), not a move of the user's
- (void)settleMove;    // a move still settling, kept now
- (void)leave;         // it closes
- (void)leaveIfShown;  // the plugin quits
@end

@implementation ADIFFrameKeeper {
    __weak NSWindow *_window;
    NSString *_identifier;
    NSRect _given;     // the frame the keeper last gave it, or last kept
    NSRect _before;    // its frame before full screen
    NSSize _first;     // its size as it first opened, before it was put back
    BOOL _placed;      // restored or centred once
    BOOL _left;        // left somewhere by the user, in this run or an earlier one: not simply centred
    BOOL _moving;      // a move is settling
    BOOL _unkept;      // left somewhere, but the layout in force has it nowhere yet
    BOOL _fullScreen;  // from before it enters until it is out again, or its entry failed
    BOOL _entered;     // in full screen: the entry done (did-enter), not only begun
    BOOL _placeAfter;  // a layout chosen while in full screen: placed once it is out
}

- (instancetype)initWithWindow:(NSWindow *)window panel:(NSString *)panel {
    if (!(self = [super init])) return nil;
    _window = window;
    _panel = [panel copy];
    _identifier = [window.identifier copy];
    [self on:NSWindowDidMoveNotification run:^(ADIFFrameKeeper *k) { [k moved]; }];
    [self on:NSWindowDidResizeNotification run:^(ADIFFrameKeeper *k) { [k moved]; }];
    [self on:NSWindowDidEndLiveResizeNotification run:^(ADIFFrameKeeper *k) { [k resized]; }];
    [self on:NSWindowWillCloseNotification run:^(ADIFFrameKeeper *k) { [k leave]; }];
    [self on:NSWindowWillEnterFullScreenNotification run:^(ADIFFrameKeeper *k) { [k willEnterFullScreen]; }];
    [self on:NSWindowDidEnterFullScreenNotification run:^(ADIFFrameKeeper *k) { [k didEnterFullScreen]; }];
    [self on:NSWindowDidExitFullScreenNotification run:^(ADIFFrameKeeper *k) { [k didExitFullScreen]; }];
    return self;
}

- (void)on:(NSNotificationName)name run:(void (^)(ADIFFrameKeeper *keeper))block {
    __weak ADIFFrameKeeper *me = self;
    ui::observe(name, _window, self, ^(NSNotification *) {
        if (ADIFFrameKeeper *keeper = me) block(keeper);
    });
}

#pragma mark - Put back

// Where it was left: in the layout in force, or the task windows' own store (windowFrames); all 0, nowhere.
- (NSRect)kept {
    if (_panel) return console::panelFrame(_panel.UTF8String);
    if (!_identifier.length) return NSZeroRect;
    std::map<std::string, layout::Frame> all = layout::readFrames(settings::windowFrames.get());
    auto it = all.find(_identifier.UTF8String);
    return it == all.end() ? NSZeroRect : rectOf(it->second);
}

// On a screen there is now, at least its least size, clear of the menu bar and the Dock (visibleFrame).
- (NSRect)fitted:(NSRect)frame {
    NSWindow *w = _window;
    NSSize least = [w frameRectForContentRect:NSMakeRect(0, 0, w.contentMinSize.width, w.contentMinSize.height)].size;
    std::vector<layout::Frame> screens;
    for (NSScreen *s in NSScreen.screens) screens.push_back(frameOf(s.visibleFrame));  // the first has the menu bar (NSScreen.h)
    return rectOf(layout::fitted(frameOf(frame), least.width, least.height, screens));
}

- (void)give:(NSRect)frame {
    NSWindow *w = _window;
    if (!NSEqualRects(w.frame, frame)) [w setFrame:frame display:w.visible];
    [self taken];
}

- (void)place {
    NSWindow *w = _window;
    if (!w || _fullScreen) return;
    if (_placed) return [self give:[self fitted:w.frame]];
    _placed = YES;
    if (NSEqualSizes(_first, NSZeroSize)) _first = w.frame.size;
    NSRect kept = [self kept];
    _left = !NSIsEmptyRect(kept);
    if (_left) return [self give:[self fitted:kept]];
    [w center];
    [self taken];
}

- (void)takePlaceOf:(NSRect)other {
    if (_left) return;
    NSRect r = _window.frame;
    [self give:NSMakeRect(NSMinX(other), NSMaxY(other) - NSHeight(r), NSWidth(r), NSHeight(r))];
}

- (void)taken {
    if (_fullScreen) return;
    [self stopSettling];
    _given = _window.frame;
}

// The layout in force is another: where that has the panel's window, or as it is when it has it nowhere.
- (void)placeInLayout {
    if (!_placed) return;  // never shown yet: placed as it is
    NSRect kept = [self kept];
    BOOL has = !NSIsEmptyRect(kept);
    _unkept = !has && _left;  // where it stays is where it is left in this layout, once it closes
    if (!has) return;
    _left = YES;
    if (_fullScreen) {
        _before = [self fitted:kept];
        _placeAfter = YES;
        return;
    }
    [self give:[self fitted:kept]];
}

- (BOOL)astray { return _left && NSIsEmptyRect([self kept]); }

- (void)reset {
    NSWindow *w = _window;
    if (!w || !_placed) return;
    [self stopSettling];
    _left = _unkept = _placeAfter = _placed = NO;  // placed again as the first time: now, out of full screen, or as it next opens
    if (_fullScreen) return;
    [w setFrame:NSMakeRect(NSMinX(w.frame), NSMaxY(w.frame) - _first.height, _first.width, _first.height) display:NO];
    if (w.visible || w.miniaturized) [self place];
}

#pragma mark - Kept

- (void)moved {
    NSWindow *w = _window;
    if (!_placed || _fullScreen || !w.visible || w.inLiveResize) return;
    _moving = YES;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(settleMove) object:nil];
    [self performSelector:@selector(settleMove) withObject:nil afterDelay:kSettle inModes:@[ NSRunLoopCommonModes ]];
}

- (void)stopSettling {
    _moving = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(settleMove) object:nil];
}

- (void)settleMove {
    if (!_moving) return;
    [self stopSettling];
    NSWindow *w = _window;
    if (!w || _fullScreen) return;
    NSRect now = w.frame, was = _given;
    // Not the user's: a window never left anywhere fitted to its content, its top left corner where it was; or one AppKit moved as a
    // display was unplugged, plugged in or set otherwise. The place it was left in stays kept, for when its screen is back.
    BOOL grew = !_left && NSMinX(now) == NSMinX(was) && NSMaxY(now) == NSMaxY(was);
    BOOL rescued = !onAScreen(was) || NSProcessInfo.processInfo.systemUptime - gScreensChanged < kScreensSettle + kSettle;
    if (grew || rescued) {
        _given = now;
        return;
    }
    [self keep:now];
}

- (void)resized {
    if (!_placed || _fullScreen || !_window) return;
    [self stopSettling];
    [self keep:_window.frame];
}

- (void)leaveIfShown {
    if (_window.visible || _window.miniaturized) [self leave];
}

- (void)leave {
    if (!_placed || !_window) return;
    [self settleMove];
    if (_fullScreen) [self keep:_before];
    else if (_unkept) [self keep:_window.frame];
}

- (void)keep:(NSRect)frame {
    if (NSIsEmptyRect(frame) || (NSEqualRects(frame, _given) && !_unkept)) return;
    _given = frame;
    _left = YES;
    _unkept = NO;
    if (_panel) return console::keepPanelFrame(_panel.UTF8String, frame);
    if (!_identifier.length) return;
    std::string was = settings::windowFrames.get();
    std::map<std::string, layout::Frame> all = layout::readFrames(was);
    all[_identifier.UTF8String] = frameOf(frame);
    settings::windowFrames.set(layout::keep(was, layout::writeFrames(all), layout::framesVersions()));
}

#pragma mark - Full screen

- (void)willEnterFullScreen {
    [self settleMove];
    _before = _window.frame;
    _fullScreen = YES;
    _entered = NO;
    [self checkEntrySoon];
}

- (void)didEnterFullScreen {
    _fullScreen = _entered = YES;  // in, even after an entry slow enough to be taken for a failed one
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(checkEntry) object:nil];
}

- (void)checkEntrySoon {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(checkEntry) object:nil];
    [self performSelector:@selector(checkEntry) withObject:nil afterDelay:kEntering inModes:@[ NSRunLoopCommonModes ]];
}

// An entry that fails is told only to the window's delegate (NSWindowDelegate's windowDidFailToEnterFullScreen:), which is the window's
// module, never the keeper: no did-enter by now, and the window without the full-screen style, it isn't going in, and is as it was.
- (void)checkEntry {
    if (!_fullScreen || _entered) return;
    if (_window.styleMask & NSWindowStyleMaskFullScreen) return [self checkEntrySoon];  // still going in
    [self didExitFullScreen];
}

- (void)didExitFullScreen {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(checkEntry) object:nil];
    _fullScreen = _entered = NO;
    if (!_placed) [self place];
    else if (_placeAfter) [self give:_before];
    _placeAfter = NO;
}

@end

#pragma mark - The calls

namespace {

const void *const kKeeper = &kKeeper;

ADIFFrameKeeper *keeperOf(NSWindow *window) { return window ? objc_getAssociatedObject(window, kKeeper) : nil; }

NSHashTable<ADIFFrameKeeper *> *keepers() {
    static NSHashTable<ADIFFrameKeeper *> *all;
    if (!all) {
        all = [NSHashTable weakObjectsHashTable];
        ui::observe(NSApplicationDidChangeScreenParametersNotification, nil, nil,
                    ^(NSNotification *) { gScreensChanged = NSProcessInfo.processInfo.systemUptime; });
    }
    return all;
}

}  // namespace

namespace windowing {

void keepFrame(NSWindow *window, const char *panelId) {
    ADIFFrameKeeper *keeper = [[ADIFFrameKeeper alloc] initWithWindow:window panel:panelId ? @(panelId) : nil];
    objc_setAssociatedObject(window, kKeeper, keeper, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [keepers() addObject:keeper];
}

void restoreFrame(NSWindow *window) { [keeperOf(window) place]; }

void takePlace(NSWindow *window, NSWindow *other) { [keeperOf(window) takePlaceOf:other.frame]; }

bool frameWillShow(NSWindow *window) {
    if (window.visible || window.miniaturized) return false;
    [keeperOf(window) place];
    return true;
}

void frameDidShow(NSWindow *window) { [keeperOf(window) taken]; }

// Only a move still settling: ordered out, a panel's window may be going into the console, which leaves it nowhere in this layout. Closed,
// its NSWindowWillCloseNotification says so.
void frameWillHide(NSWindow *window) { [keeperOf(window) settleMove]; }

void settleFrames() {
    for (ADIFFrameKeeper *k in keepers().allObjects) [k settleMove];
}

void placePanelWindows() {
    for (ADIFFrameKeeper *k in keepers().allObjects)
        if (k.panel) [k placeInLayout];
}

void resetPanelWindows() {
    for (ADIFFrameKeeper *k in keepers().allObjects)
        if (k.panel && k.astray) [k reset];
}

void resetToolWindows() {
    settings::reset(settings::kResetByToolWindows);
    for (ADIFFrameKeeper *k in keepers().allObjects)
        if (!k.panel) [k reset];
}

bool toolWindowsKept() { return !layout::readFrames(settings::windowFrames.get()).empty(); }

void keepShownFrames() {
    for (ADIFFrameKeeper *k in keepers().allObjects) [k leaveIfShown];
}

}  // namespace windowing
