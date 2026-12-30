// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The window host: the window of its own that an operating panel or a task window shows in, and the one way to make it
// (windowing::makeHost). It is themed as it shows and opens where it was left (WindowFrames.h); a panel's content shows in it through
// its panel host (PanelHost.h), which takes the content into a console frame and gives it back.
//
// See: docs/design/WINDOWING_ARCHITECTURE.md, 10.2 "One type for each kind of surface".
#pragma once

#import <Cocoa/Cocoa.h>

/// What every window host is: its panel's id, and its panel's shortcuts. The window never answers for a console frame.
@protocol ADIFWindowHost <NSObject>
/// Its panel's id (adif_layout.h); nil for a window that is no panel's (a task window, the Record Panel's own window).
@property(nonatomic, copy) NSString *panelId;
/// Its panel's shortcuts, asked before the app's menus see a key equivalent: YES when one was used (the Map's).
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

namespace windowing {

/// What a window host is: a normal window (anything typed into: HIG, no typing in floating panels), or a panel (an NSPanel, which
/// hides while the app is inactive unless its maker says otherwise), floating above the app's other windows or not. An operating
/// panel's panel takes no typing, so makeHost makes it the key window only when needed: when a control in it needs the keyboard or
/// its title bar is clicked (HIG Windows); a panel that is no operating panel's (the Record Panel's own window) is left as it is.
/// The classes that make each are the window host's own.
enum class HostKind { Window, Panel, FloatingPanel };

/// Makes a panel's window, or a task window's (no panel id: it is no panel's): the window of its kind, its panel's id, its title
/// and identifier when given, not released when closed, floating when its kind says so, and shown beside a full-screen window
/// (FullScreenAuxiliary), in that order. A title is a task window's or the Map's: every other panel's window is titled by its panel
/// host, from its entry (PanelHost.h); a panel's window is given its least content size by its entry (Panels.h's windowLeast), where
/// it has one. What only some hosts are (hidden with the app or not, of a least size of their own, a window that goes full screen
/// itself: FullScreenPrimary, which takes the auxiliary behaviour's place) their makers set after, through the window it returns.
/// It opens where it was left, or centred the first time (WindowFrames.h): its maker places it nowhere. A task window is kept by its
/// identifier, so each has its own; one with none opens centred each time Nextpad++ runs.
__kindof NSWindow<ADIFWindowHost> *makeHost(const char *panelId, HostKind kind, NSRect contentRect, NSWindowStyleMask styleMask, NSString *title,
                                            NSString *identifier, BOOL defer = YES);

}  // namespace windowing
