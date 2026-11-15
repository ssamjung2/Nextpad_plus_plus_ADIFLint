// The wrapping row (ADIFWrapRow): a row of views that goes on to another line when it is too narrow for them all.
#pragma once

#import <Cocoa/Cocoa.h>

// A row of views that wraps rather than clips: laid out left to right at their own sizes, a new line when the next doesn't fit,
// each line's views centred on its height. A hidden view takes no room. Its height follows its width.
//
// It is made one of three ways, and each places its views as the row it replaced did, to the point:
// - rowWithViews: (Settings: a push button in a row of its own size, a card's pills): the views given, 8 apart, none wider than the
//   row. Its height is its intrinsic height.
// - buttonRow (a window's buttons, a tool window's option rows): views added with addLeading: and addTrailing:. Auto Layout places
//   them at whole points, none wider than the row, and the row keeps its height in a constraint of its own, so a window laid out by
//   constraints can't squeeze it; hiding or showing one lays the row out again. Windows put their buttons here so that none is
//   lost when a window, or a frame of the Operating Console, is narrow.
// - initWithFrame: (the Map's toolbar and its selected panel's actions): views added as subviews, at their own widths even when
//   wider than the row. Its height is its intrinsic height.
@interface ADIFWrapRow : NSView
+ (instancetype)rowWithViews:(NSArray<NSView *> *)views;
+ (instancetype)buttonRow;
// From the left.
- (void)addLeading:(NSView *)view;
// To the right, after the trailing ones before it; on lines of their own when the row is too narrow for them all.
- (void)addTrailing:(NSView *)view;
@property(nonatomic, readonly) NSArray<NSView *> *items;  // those added with addLeading: and addTrailing:
@property(nonatomic) CGFloat spacing;          // between neighbours on a line: 8 at first (buttonRow: Theme.h's kSpacing)
@property(nonatomic) CGFloat lineSpacing;      // between lines: 6 at first
@property(nonatomic) BOOL rules;               // a thin line between neighbours, down the middle of the space between them
@property(nonatomic, weak) NSView *pinnedRight;  // at the right end of the line it falls on; the next starts a line of its own
@end
