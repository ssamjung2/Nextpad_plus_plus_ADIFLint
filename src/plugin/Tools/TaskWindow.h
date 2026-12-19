// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A task window: a tool pane (UI/ToolPane.h) in a window of its own, which is never in the console. Each tool in Tools/ (the log
// tools, Check Log, the uploads and imports, Awards, Scripts and the others) makes its window from one.
//
// Hosting: a window host (Windowing/WindowHost.h, HostKind::Window); its frame kept under its identifier (Windowing/WindowFrames.h).
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/ToolPane.h"

/// A task window: its window, the tool pane that fills it, and what to do when it closes.
@interface ADIFTaskWindow : NSObject <NSWindowDelegate>

/// A normal window (HIG Windows: an auxiliary window "presents a specific task"), never a panel: you type in task windows, and HIG
/// Panels asks panels to avoid "controls that require typing text". It stays on screen while another app is in front, goes behind
/// Nextpad++'s window when that is clicked, minimises to the Dock, shows in Mission Control, the Window menu and the window cycle
/// (⌘`), never as a tab, and can be shown beside a full-screen Nextpad++ window.
@property(nonatomic, readonly) NSWindow *window;
/// The window's content: the tool's rows of options, its table and its status line.
@property(nonatomic, readonly) ADIFToolPane *pane;
/// Called as the window closes (windowWillClose:).
@property(nonatomic, copy) void (^onClose)(void);

/// Makes the window, not yet shown. `identifier`: the window's own ("checklog.window"), which its frame is kept under, so never
/// changed once released; one for each window, a family's members (the uploads, the imports) too. `headline`: reserve a line of large
/// text above the status. The window is made at `size`, its least size the smaller of `size` and 520 × 320 in each dimension; it opens
/// centred the first time, after that where it was left (Windowing/WindowFrames.h), whatever the console's layout. Its tool keeps it
/// while Nextpad++ runs.
- (instancetype)initWithTitle:(NSString *)title identifier:(NSString *)identifier size:(NSSize)size headline:(BOOL)headline;

/// Shows the window in front and makes it key.
- (void)show;

@end
