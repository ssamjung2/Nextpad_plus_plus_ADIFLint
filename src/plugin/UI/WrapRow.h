// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The wrapping row (ADIFWrapRow): a row of views that goes on to another line when it is too narrow for them all; the one way a row
// of controls wraps.
//
// See: docs/WINDOWING_ARCHITECTURE.md, 10.5 "Wrap a row of controls".
#pragma once

#import <Cocoa/Cocoa.h>

/// A row of views that wraps rather than clips: laid out left to right at their own sizes, a new line when the next doesn't fit,
/// each line's views centred on its height. A hidden view takes no room. Its height follows its width.
///
/// It is made one of three ways, each placing its views by its own arithmetic:
/// - rowWithViews: (Settings: a push button in a row of its own size, a card's pills): the views given, 8 apart, none wider than
///   the row. Its height is its intrinsic height.
/// - buttonRow (a window's buttons, a task window's option rows, Settings' button rows): views added with addLeading: and
///   addTrailing:. Auto Layout places them at whole points, none wider than the row, and the row keeps its height in a constraint
///   of its own, so a window laid out by constraints can't squeeze it; hiding or showing one lays the row out again. Windows put
///   their buttons here so that none is lost when a window, or a frame of the Operating Console, is narrow.
/// - initWithFrame: (the Map's filter bar and its selected panel's actions): views added as subviews, at their own widths even
///   when wider than the row. Its height is its intrinsic height.
@interface ADIFWrapRow : NSView
/// A row of `views`, made its subviews, 8 points apart, none wider than the row.
+ (instancetype)rowWithViews:(NSArray<NSView *> *)views;
/// An empty row laid out by constraints, its height a constraint of its own: add its views with addLeading: and addTrailing:.
+ (instancetype)buttonRow;
/// Adds a view from the left (a buttonRow's).
- (void)addLeading:(NSView *)view;
/// Adds a view to the right, after the trailing ones before it; on lines of their own when the row is too narrow for them all
/// (a buttonRow's).
- (void)addTrailing:(NSView *)view;
/// The views added with addLeading: and addTrailing:, in the order they were added.
@property(nonatomic, readonly) NSArray<NSView *> *items;
/// The space between neighbours on a line, in points: 8 at first (buttonRow: Theme.h's kSpacing).
@property(nonatomic) CGFloat spacing;
/// The space between lines, in points: 6 at first.
@property(nonatomic) CGFloat lineSpacing;
/// A thin line between neighbours, down the middle of the space between them.
@property(nonatomic) BOOL rules;
/// A view at the right end of the line it falls on; the next starts a line of its own (not a buttonRow's).
@property(nonatomic, weak) NSView *pinnedRight;
@end
