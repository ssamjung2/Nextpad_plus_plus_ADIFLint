// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The tool pane (ADIFToolPane): a "Log:" line, rows of options, an optional headline, a status line, a records table, a read-only
// text report or a view of the caller's own, and a row of buttons, as the view of a task window (Tools/TaskWindow.h) or of an
// operating panel's window (the Log Table, Activations & Spots, Sync Activity). A task window's option rows are an aligned form
// (ADIFFormView). AppKit only: the task windows and panels build on it and do the ADIF work.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/RecordsTable.h"

/// An aligned form of option rows (HIG Layout: "Align elements to make them easier to scan"): an NSGridView of two columns, each row's
/// label trailing-aligned in the first, level with its first control, and its controls from the leading edge of the second. A task
/// window's tool pane makes one (alignsOptions); a task window that lays out its own view (Enrich Log) puts its labelled rows in one.
@interface ADIFFormView : NSGridView
/// An empty form, its label column hidden until a row has a label.
+ (instancetype)form;
/// A row of options. A row whose first view is a label, or a checkbox whose title ends in a colon, followed by controls puts that view
/// in the label column; a label wider than the column's most goes on with its controls across both, as a sentence; a row of controls
/// alone (checkboxes, a note) starts at the controls' edge. Hide the returned row to remove it (and its label) from the layout.
- (NSView *)addOptionRow:(NSArray<NSView *> *)views;
@end

/// The tool pane: see the top of this file.
@interface ADIFToolPane : NSViewController

/// Its records table, shown until setText: or setDocumentView: puts something else in its place.
@property(nonatomic, readonly) ADIFRecordsTable *table;
/// What Close (and Esc) does. Unset, it closes the window the pane is in, or ends it as a sheet. A panel sets it to hide through its
/// host (Windowing/PanelHost.h): in the Operating Console the pane is in the console's window, and its frame closes.
@property(nonatomic, copy) void (^onClosePressed)(void);

/// The bottom row's Close button.
@property(nonatomic, readonly) NSButton *closeButton;

/// A pane whose view is `size`, as the content of a window of that size; with `headline`, a line of large text above the status.
- (instancetype)initWithSize:(NSSize)size headline:(BOOL)headline;

/// The option rows as an aligned form (ADIFFormView). Set before the first option row (task windows set it). Off, each row is a
/// wrapping row of its own, as an operating panel's are.
@property(nonatomic) BOOL alignsOptions;

/// The faint line at the top naming what the pane works on, as given (e.g. "Log: US-7929.adi"); empty or nil hides it.
- (void)setTarget:(NSString *)text;
/// A row of options: in an aligned form, as ADIFFormView's addOptionRow: places it. Hide the returned row to remove it (and its label)
/// from the layout.
- (NSView *)addOptionRow:(NSArray<NSView *> *)views;
/// A button in the bottom row, its title translated, that runs `action`: from the leading edge, or trailing (after Close, so the
/// last added is rightmost).
- (NSButton *)addButton:(NSString *)title trailing:(BOOL)trailing action:(void (^)(void))action;
/// Makes `button` the default button: Return presses it, and no other button of the row.
- (void)setDefaultButton:(NSButton *)button;

/// The headline's text (translated) and its colour by severity (Theme.h's severity); a pane made without a headline has none.
- (void)setHeadline:(NSString *)text severity:(int)severity;
/// The status line's text (translated) and its colour by severity (Theme.h's severity; below 0, faint).
- (void)setStatus:(NSString *)text severity:(int)severity;
/// A write refused or left undone ("Not written: …"): the status line, as an error, and VoiceOver told it at once.
- (void)setNotWritten:(NSString *)text;
/// VoiceOver told `text` at once (ui::announce): what the status line says that mustn't be missed.
- (void)announce:(NSString *)text;

/// Shows a monospaced, read-only report in place of the table.
- (void)setText:(NSString *)text;
/// Shows a view of the caller's own in place of the table (flipped; as wide as the pane's scroll view, its own height): charts.
- (void)setDocumentView:(NSView *)view;
/// The report's text, or "" when none was set.
- (NSString *)text;

@end

namespace ui {

/// VoiceOver told `text` at once, at high priority: a result or a refusal that comes where VoiceOver isn't looking (an
/// announcement, posted for the application).
void announce(NSString *text);

}  // namespace ui
