// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The records table (ADIFRecordsTable): a table of rows of text (sortable, filterable, with optional tick boxes and a
// spreadsheet mode) in a scroll view to place. Each tool pane (UI/ToolPane.h) makes one, for the task window or panel it is the view of.
//
// Rows are given and reported by their index in the vector passed to setRows (the "model row"), whatever the sort and filter
// shown. Rows given while a cell is edited wait for the edit to end; meanwhile the rows shown are reported among them, followed
// there by their keys (adif::rowFollowed), and a row that can't be followed is left out (or reported as -1).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

/// A column of a records table.
struct ADIFRecordsColumn {
    std::string ident, title;  ///< its identifier (kept across setColumns, and its heading's tooltip), and its heading (translated)
    CGFloat width = 80;        ///< its width in points, unless the user has given it another
};

/// The records table: see the top of this file.
@interface ADIFRecordsTable : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate>

/// The table in its scroll view, to place in a layout.
@property(nonatomic, readonly) NSScrollView *view;
/// A row double-clicked outside an editable column (its model row).
@property(nonatomic, copy) void (^onActivateRow)(NSInteger row);
/// The selection changed, by the user or by selectRow: (never for a selection restored as rows or columns are given).
@property(nonatomic, copy) void (^onSelectionChanged)(void);
/// The user ticked or unticked a row, or setAllTicked: ticked them all.
@property(nonatomic, copy) void (^onTicksChanged)(void);
/// A cell of an editable column was edited (model row, column index, new text): row -1 when its row went while it was
/// edited or can't be told from another, and when the columns change under the edit (reported just after). Returns the
/// row's place among the rows given last once it returns (its owner may give new ones), for Return and Tab to go on from,
/// or -1 when the edit was written nowhere.
@property(nonatomic, copy) NSInteger (^onEditCell)(NSInteger row, size_t column, NSString *text);
/// The user sorted by a column (-1: unsorted).
@property(nonatomic, copy) void (^onSortChanged)(NSInteger column, BOOL ascending);
/// How to order two cells of a column when sorting (-1, 0, 1); empty cells then go last either way. Unset: ADIFNaturalCompare
/// (Foundation/Strings.h): numbers as numbers ("7.074" before "14.074"), else digit runs by value and letters without case.
@property(nonatomic, copy) int (^compareCells)(size_t column, const std::string &a, const std::string &b);

/// New columns, with a tick box column first or not, sortable by their headings or not. They keep, by ident, the widths given
/// and the active column, and the order the headings were dragged to; the next setRows with keys keeps the rows chosen and the
/// scroll. An edit under way ends, written nowhere (reported to onEditCell with row -1 if its text had changed). The rows are
/// cleared.
- (void)setColumns:(const std::vector<ADIFRecordsColumn> &)columns checkboxes:(BOOL)checkboxes sortable:(BOOL)sortable;
/// Replaces the rows; tick boxes start ticked and the selection is cleared. `severities` (optional) colours each row's text
/// (Theme.h's severity).
- (void)setRows:(const std::vector<std::vector<std::string>> &)rows severities:(const std::vector<int> &)severities;
/// The same with `keys` (one per row) naming what each row shows, so the selection stays on the same thing when rows come and
/// go. `ticks` (optional) gives new rows' tick boxes; with keepTicks a row whose key was shown before keeps the tick the user
/// gave it.
- (void)setRows:(const std::vector<std::vector<std::string>> &)rows
     severities:(const std::vector<int> &)severities
           keys:(const std::vector<std::string> &)keys
          ticks:(const std::vector<bool> &)ticks
      keepTicks:(BOOL)keepTicks;
/// Shows only the rows with a cell containing `text` (letters compared without case); empty shows them all.
- (void)setFilter:(NSString *)text;
/// Shows only the rows `allowed` lets through (by model row), with the text filter too; empty lets every row through.
- (void)setAllowedRows:(const std::vector<bool> &)allowed;
/// The same for the rows about to be given (setRows: shows them, once): what is shown now is left as it is.
- (void)setAllowedRowsForNextRows:(const std::vector<bool> &)allowed;
/// The model rows shown, in display order.
- (std::vector<NSInteger>)shownRows;
/// The model rows selected.
- (std::vector<NSInteger>)selectedRows;
/// Whether each row is ticked, by model row.
- (std::vector<bool>)ticked;
/// Every row ticked or unticked (but those with no tick box, which stay unticked); onTicksChanged follows.
- (void)setAllTicked:(BOOL)ticked;
/// Per model row: false hides that row's tick box (nothing to tick) and unticks it. Call after setRows.
- (void)setTickable:(const std::vector<bool> &)tickable;
/// One cell's text, by model row; the ticks and the sort as they are (the row isn't sorted again).
- (void)setCell:(const std::string &)text row:(NSInteger)row column:(size_t)column;
/// One row's severity (its text's colour, Theme.h's severity), by model row.
- (void)setRowSeverity:(int)severity row:(NSInteger)row;
/// Selects a row by its model row, if it is shown, and scrolls to it.
- (void)selectRow:(NSInteger)row;
/// Columns whose cells can be edited (double-click one); double-click elsewhere activates the row.
- (void)setEditableColumns:(const std::vector<size_t> &)columns;
/// Sorts by a column (-1: unsorted), as the user would, without onSortChanged.
- (void)setSortColumn:(NSInteger)column ascending:(BOOL)ascending;
/// The column headings' right-click menu; onHeaderMenuOpen says over which column it opens.
- (void)setHeaderMenu:(NSMenu *)menu;
/// The columns as shown, left to right (headings can be dragged), by their index in setColumns.
- (std::vector<size_t>)columnOrder;
/// A heading dragged to another place (never for the columns setColumns places): to keep the order (columnOrder).
@property(nonatomic, copy) void (^onColumnsMoved)(void);

#pragma mark - Spreadsheet mode (the Log Table)

/// Spreadsheet mode: an active cell in the selected rows (click a cell, or Left and Right arrows); Return or typing edits it, Tab
/// and Shift-Tab move along the row while editing, Return moves down, Esc cancels; Copy, Paste, Delete (clear), Command-Delete
/// (delete rows) and Command-D (fill down) go to the blocks below.
@property(nonatomic) BOOL spreadsheet;
/// A plain click on the only row chosen lets it go (none chosen); NO as made.
@property(nonatomic) BOOL clickLetsGo;
/// Copy (Command-C, or the Edit menu's) in spreadsheet mode.
@property(nonatomic, copy) void (^onCopy)(void);
/// Paste in spreadsheet mode, with the clipboard's text.
@property(nonatomic, copy) void (^onPaste)(NSString *text);
/// Delete, Forward Delete or the Edit menu's Delete in spreadsheet mode (clear).
@property(nonatomic, copy) void (^onClearCells)(void);
/// Command-Delete in spreadsheet mode (delete rows).
@property(nonatomic, copy) void (^onDeleteRows)(void);
/// Command-D in spreadsheet mode (fill down).
@property(nonatomic, copy) void (^onFillDown)(void);
/// The heading menu is about to open over this column (-1: none).
@property(nonatomic, copy) void (^onHeaderMenuOpen)(NSInteger column);
/// The active column, by its index in setColumns; -1 for none.
@property(nonatomic) NSInteger activeColumn;
/// Starts editing a cell, by model row and editable column; nothing if the column isn't editable or the row isn't shown.
- (void)beginEditingRow:(NSInteger)row column:(size_t)column;
/// The rows' right-click menu.
- (void)setRowMenu:(NSMenu *)menu;
/// The rows' menu opens over this column (-1: none, or opened without a pointer). A row clicked outside the selection has been chosen
/// and an editable column clicked made the active one, so the selection and the active column are what was clicked.
@property(nonatomic, copy) void (^onRowMenuOpen)(NSInteger column);
/// The rows' menu closed. AppKit may tell it before it sends the chosen item's action.
@property(nonatomic, copy) void (^onRowMenuClose)(void);

@end

namespace ui {

/// No severities, for setRows: of a table that colours no row.
extern const std::vector<int> kNoSev;
/// No ticks, for setRows: of a table that has no tick boxes.
extern const std::vector<bool> kNoTicks;

}  // namespace ui
