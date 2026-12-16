// The records table: a table (sortable, filterable, with optional tick boxes and a spreadsheet mode) in a scroll view to place.
//
// Rows are given and reported by their index in the vector passed to
// setRows (the "model row"), whatever the current sort and filter. Rows given
// while a cell is edited wait for the edit to end; meanwhile the rows shown are
// reported among them, followed there by their keys (adif::rowFollowed), and a
// row that can't be followed is left out (or reported as -1).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

struct ADIFToolColumn {
    std::string ident, title;
    CGFloat width = 80;
};

@interface ADIFRecordsTable : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate>

@property(nonatomic, readonly) NSScrollView *view;  // the table in its scroll view, to place in a layout
@property(nonatomic, copy) void (^onActivateRow)(NSInteger row);  // double-click
@property(nonatomic, copy) void (^onSelectionChanged)(void);  // the user changed the selection (never for restores)
@property(nonatomic, copy) void (^onTicksChanged)(void);
// A cell of an editable column was edited (model row, column index, new text): row -1 when its row went while it was
// edited or can't be told from another, and when the columns change under the edit (reported just after). Returns the
// row's place among the rows given last once it returns (its owner may give new ones), for Return and Tab to go on from,
// or -1 when the edit was written nowhere.
@property(nonatomic, copy) NSInteger (^onEditCell)(NSInteger row, size_t column, NSString *text);
// The user sorted by a column (-1: unsorted).
@property(nonatomic, copy) void (^onSortChanged)(NSInteger column, BOOL ascending);
// How to order two cells of a column when sorting (-1, 0, 1); empty cells then go
// last either way. Unset: ADIFNaturalCompare.
@property(nonatomic, copy) int (^compareCells)(size_t column, const std::string &a, const std::string &b);

// New columns keep, by ident, the widths given and the active column, and the order the headings were dragged to; the next
// setRows with keys keeps the rows chosen and the scroll.
- (void)setColumns:(const std::vector<ADIFToolColumn> &)columns checkboxes:(BOOL)checkboxes sortable:(BOOL)sortable;
// Replaces the rows; tick boxes start ticked and the selection is cleared.
// `severities` (optional) colours each row's text.
- (void)setRows:(const std::vector<std::vector<std::string>> &)rows severities:(const std::vector<int> &)severities;
// The same with `keys` (one per row) naming what each row shows, so the
// selection stays on the same thing when rows come and go. `ticks` (optional)
// gives new rows' tick boxes; with keepTicks a row whose key was shown before
// keeps the tick the user gave it.
- (void)setRows:(const std::vector<std::vector<std::string>> &)rows
     severities:(const std::vector<int> &)severities
           keys:(const std::vector<std::string> &)keys
          ticks:(const std::vector<bool> &)ticks
      keepTicks:(BOOL)keepTicks;
- (void)setFilter:(NSString *)text;  // show rows with a cell containing the text (case-insensitive)
- (std::vector<NSInteger>)shownRows;     // model rows in display order
- (std::vector<NSInteger>)selectedRows;  // model rows
- (std::vector<bool>)ticked;             // per model row
- (void)setAllTicked:(BOOL)ticked;
- (void)setTicked:(const std::vector<bool> &)ticked;  // per model row
// Per model row: false hides that row's tick box (nothing to tick) and unticks it. Call after setRows.
- (void)setTickable:(const std::vector<bool> &)tickable;
- (void)setCell:(const std::string &)text row:(NSInteger)row column:(size_t)column;  // model row; keeps ticks and sort
- (void)setRowSeverity:(int)severity row:(NSInteger)row;
- (void)selectRow:(NSInteger)row;        // model row; scrolls to it
// Columns whose cells can be edited (double-click one); double-click elsewhere activates the row.
- (void)setEditableColumns:(const std::vector<size_t> &)columns;
- (void)setSortColumn:(NSInteger)column ascending:(BOOL)ascending;  // -1: unsorted
- (void)setHeaderMenu:(NSMenu *)menu;  // the column headings' right-click menu
- (std::vector<size_t>)columnOrder;     // the columns as shown, left to right (headings can be dragged)

// ── Spreadsheet mode (the Log Table) ──
// An active cell in the selected rows (click a cell, or Left and Right arrows);
// Return or typing edits it, Tab and Shift-Tab move along the row while editing,
// Return moves down, Esc cancels; Copy, Paste, Delete (clear), Command-Delete
// (delete rows) and Command-D (fill down) go to the blocks below.
@property(nonatomic) BOOL spreadsheet;
@property(nonatomic, copy) void (^onCopy)(void);
@property(nonatomic, copy) void (^onPaste)(NSString *text);
@property(nonatomic, copy) void (^onClearCells)(void);
@property(nonatomic, copy) void (^onDeleteRows)(void);
@property(nonatomic, copy) void (^onFillDown)(void);
// The heading menu is about to open over this column (-1: none).
@property(nonatomic, copy) void (^onHeaderMenuOpen)(NSInteger column);
@property(nonatomic) NSInteger activeColumn;            // a column index, -1 for none
- (void)beginEditingRow:(NSInteger)row column:(size_t)column;  // model row, editable column
- (void)selectRows:(const std::vector<NSInteger> &)rows;       // model rows
- (void)setRowMenu:(NSMenu *)menu;                             // the rows' right-click menu
/// The rows' menu opens over this column (-1: none, or opened without a pointer). A row clicked outside the selection has been chosen
/// and an editable column clicked made the active one, so the selection and the active column are what was clicked.
@property(nonatomic, copy) void (^onRowMenuOpen)(NSInteger column);
/// The rows' menu closed. AppKit may tell it before it sends the chosen item's action.
@property(nonatomic, copy) void (^onRowMenuClose)(void);

@end

namespace ui {

// No severities and no ticks: setRows: for a table that colours no row and has no tick boxes.
extern const std::vector<int> kNoSev;
extern const std::vector<bool> kNoTicks;

}  // namespace ui
