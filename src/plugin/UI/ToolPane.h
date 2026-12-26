// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The tool pane (ADIFToolPane): a "Log:" line, rows of options, an optional headline, a status line, a records table, a read-only
// text report or a view of the caller's own, and a row of buttons, as the view of a task window (Tools/TaskWindow.h) or of an
// operating panel's window (the Log Table, the Spots panel, Sync Activity). A task window's option rows are an aligned form
// (ADIFFormView). A panel's pane also has a summary for the one window's status bar, an ⓘ for its help, a Filters button that hides
// its filter rows, and buttons that can be hidden. AppKit only: the task windows and panels build on it and do the ADIF work.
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
/// host (Windowing/PanelHost.h): in a frame of the one window, its frame closes.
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
/// The status line's text (translated) and its colour by severity (Theme.h's severity; below 0, faint): a result or a problem, in
/// place of the summary until the next; empty, the summary again (or no status line, which then leaves no gap).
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

/// A column at the right of the table, from its top to its bottom (the Logbook's panels); nil, none. Its leading edge is dragged to
/// widen it (onSideWidth keeps the width). Hidden, the table takes the room again.
@property(nonatomic, strong) NSView *sideView;
/// Its width (200 at least; the table keeps 320); set, the column takes it. While it shows, the pane is at least the table's least
/// and the column wide (as a window with an inspector).
@property(nonatomic) CGFloat sideWidth;
/// The column's edge dragged to a new width: to keep it.
@property(nonatomic, copy) void (^onSideWidth)(CGFloat width);

#pragma mark - A panel's summary, help, filters and buttons

/// Its summary, as given (translated by its owner): `brief` for a section of the one window's status bar ("Spots: 536 of 1,165 ·
/// 02:13 UTC"), `full` for that section's tooltip and popover and, while the summary isn't shown elsewhere, the status line (where a
/// result takes its place until the next, setStatus:). Told to onSummaryChanged when it changes.
- (void)setSummary:(NSString *)brief full:(NSString *)full severity:(int)severity;
@property(nonatomic, readonly) NSString *summaryBrief, *summaryFull;
@property(nonatomic, readonly) int summarySeverity;
/// Told when the summary changes: its owner passes it to the status bar (Windowing/Console.h, console::setSection).
@property(nonatomic, copy) void (^onSummaryChanged)(void);
/// The summary is shown elsewhere (its panel is in a frame of the one window, whose status bar has it): not in the status line.
@property(nonatomic) BOOL summaryElsewhere;

/// The ⓘ, for the search's row (UI/Pills.h's info button): the help as its details, on pointing and in a popover on a click;
/// hidden while there is none.
@property(nonatomic, readonly) NSButton *helpButton;
/// The help the ⓘ holds (translated); empty hides it.
- (void)setHelp:(NSString *)help;

/// The Filters button, for the search's row: hides or shows `filterRows` (option rows, as addOptionRow: returned them); while they
/// are hidden it says how many are still on ("Filters (2)"). Its owner keeps the choice (onFiltersShown).
@property(nonatomic, readonly) NSButton *filtersButton;
/// The rows the Filters button hides or shows; nil, none (the button hidden).
@property(nonatomic, copy) NSArray<NSView *> *filterRows;
/// Whether the filter rows show (YES at first). Set, nothing is told.
@property(nonatomic) BOOL filtersShown;
/// How many filters are on, which the Filters button says while they are hidden.
@property(nonatomic) NSInteger filtersOn;
/// The filters shown or hidden by you (the button, or the menus' item): to keep the choice.
@property(nonatomic, copy) void (^onFiltersShown)(BOOL shown);

/// Whether the bottom row of buttons shows (YES at first); hidden, Esc still closes. Set, nothing is told.
@property(nonatomic) BOOL buttonsShown;
/// The buttons shown or hidden by you (the menus' item): to keep the choice.
@property(nonatomic, copy) void (^onButtonsShown)(BOOL shown);
/// Show Buttons or Hide Buttons, as they are now, for a menu (the frame's ⋯, the table's right-click), which toggles them.
- (NSMenuItem *)buttonsMenuItem;
/// Show Filters or Hide Filters, as they are now, for a menu, which toggles them; nil for a pane without filter rows.
- (NSMenuItem *)filtersMenuItem;

@end

namespace ui {

/// VoiceOver told `text` at once, at high priority: a result or a refusal that comes where VoiceOver isn't looking (an
/// announcement, posted for the application).
void announce(NSString *text);

}  // namespace ui
