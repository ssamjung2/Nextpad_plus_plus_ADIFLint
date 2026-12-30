// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A frame of the one window: its header (the panel it shows, or its tabs; its title and close button; a handle to drag it by) over its
// panel's content, and its actions (the ⋯ menu, the header's context menu). It tells the console what was asked of it through its
// blocks, and the console arranges the frames (Console.mm). In a view that keeps its panels it has none of these (fixWithHeader:).
// Hosting:       the console's window (Console.mm), a frame for each stack of its arrangement; a panel's content is its panel host's
//                (PanelHost.h), adopted by the console.
// Identifiers:   frame.name, frame.tabs, frame.actions and its items (frame.actions.addtab and the rest); none stored.
// Drag and drop: a frame's header dragged within the console (org.nextpad.adiflint.frame, its index), onto another frame; a panel
//                button dragged from the toolbar (org.nextpad.adiflint.panel, the panel's id), onto a frame (ConsoleToolbar.mm).
// Threading:     the main thread.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 3 "Arrangement"; HIG, Pull-down buttons, Menus.
#pragma once

#import <Cocoa/Cocoa.h>

/// What a panel button dragged from the window's toolbar carries: the panel's id.
extern NSPasteboardType const ADIFPanelPasteboardType;

/// A frame's header: its menu (or its tabs), title and close button, and a handle to drag the frame by. The console's window brings a
/// right-click or Control-click anywhere on it to its menuForEvent: (its frame's actions), over its controls too.
@interface ADIFConsoleHeader : NSView
@end

/// A frame of the console, one per stack of panels in its arrangement.
@interface ADIFConsoleFrame : NSView <NSMenuDelegate, NSMenuItemValidation>
/// The Map in the console shows its own list under it (no table of the same records beside it): its frame's least size is then its
/// entry's `leastWithList`. The console's, set as it builds.
@property(class, nonatomic) BOOL mapListShows;
/// Its stack's place among the console's (left to right, top to bottom).
@property(nonatomic) int index;
/// The panel in front, by its id (nil: none).
@property(nonatomic, readonly) NSString *front;
/// Its panels' ids, as tabs.
@property(nonatomic, readonly) NSArray<NSString *> *panels;
/// The header's menu: what it shows (nil: Empty).
@property(nonatomic, copy) void (^onChoose)(int index, NSString *panel);
/// A frame dropped on this one's body: the two swap.
@property(nonatomic, copy) void (^onSwap)(int from, int to);
/// A frame dropped on this one's header: a tab here.
@property(nonatomic, copy) void (^onStack)(int from, int to);
/// A tab chosen.
@property(nonatomic, copy) void (^onTab)(int index, NSString *panel);
/// Its actions menu: a panel as a tab here.
@property(nonatomic, copy) void (^onAddTab)(int index, NSString *panel);
/// Its actions menu: the tab in front to a frame of its own.
@property(nonatomic, copy) void (^onSplit)(int index);
/// Split Right or Split Down: a panel beside it, the region in two.
@property(nonatomic, copy) void (^onSplitBeside)(int index, NSString *panel, int side);
/// Side by Side (1) or One Above the Other (2).
@property(nonatomic, copy) void (^onAlign)(int index, int kind);
/// Move Frame: to an edge of the console.
@property(nonatomic, copy) void (^onMoveFrame)(int index, int side);
/// A frame dropped near this one's edge: beside it there.
@property(nonatomic, copy) void (^onMoveBeside)(int from, int to, int side);
/// The split it is in: 0 none (the whole console), 1 side by side, 2 one above the other.
@property(nonatomic) int split;
/// Its actions menu: its front panel in a window of its own (Open in New Window).
@property(nonatomic, copy) void (^onOpenWindow)(int index);
/// Its front panel closed.
@property(nonatomic, copy) void (^onClose)(int index);
/// Fixed, for a view that keeps its panels (the World Map, the Logbook): no menu of panels, tabs, close button or actions, neither
/// dragged nor dropped on. Its header is its panel's name, or it has none (`header` NO, a view of one panel). Once, before it shows
/// anything.
- (void)fixWithHeader:(BOOL)header;
/// Shows `panels` (its menu for one, a tab each for more), `front` in front, beside it what its window's `title` adds to its name, and
/// `content` (the front panel's view, nil for none) in its body at its least size.
- (void)showPanels:(NSArray<NSString *> *)panels front:(NSString *)front title:(NSString *)title content:(NSView *)content;
/// Its panels' largest least size, with its header.
- (NSSize)leastSize;
/// Its header's context menu: the frame's actions, made now by the ⋯ menu's own builder.
- (NSMenu *)actionsMenu;
/// Its header's texts in the language now chosen (its tooltips, VoiceOver's names, its menu's panels).
- (void)retitle;
@end
