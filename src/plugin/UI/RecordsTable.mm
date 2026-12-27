// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The records table: see RecordsTable.h. Its parts: the grid table (an NSTableView that hands its keys, the Edit menu and its rows'
// menu to its owner), the table (columns, rows, the filter and sort, editing a cell and rows that wait for the edit to end), and
// spreadsheet mode (the active cell, its keys, and VoiceOver told the cell it moves to).
#import "Foundation/Clipboard.h"
#import "Foundation/Strings.h"
#import "UI/RecordsTable.h"
#import "UI/Theme.h"
#import "UI/ToolPane.h"

#import "Foundation/L10n.h"

#include "adif_tools.h"

#include <algorithm>
#include <cstdlib>
#include <map>
#include <set>
#include <unordered_map>
#include <unordered_set>

// What the grid table asks of its owner, the records table: its keys and Edit menu in spreadsheet mode, and its rows' menu.
@interface ADIFRecordsTable (Grid)
- (BOOL)gridKeyDown:(NSEvent *)event;
- (BOOL)gridKeyEquivalent:(NSEvent *)event;
- (BOOL)gridActive;
- (void)rowMenuWillOpen:(NSEvent *)event;
- (void)rowMenuDidClose;
- (BOOL)letsGoOf:(NSEvent *)event;
- (void)letGoOf:(NSEvent *)event;
@end

#pragma mark - The grid table

// The table: in spreadsheet mode, keys and the Edit menu's Copy, Paste and Delete go to its owner; otherwise it is a plain
// NSTableView, but its rows' menu tells its owner as it opens and closes.
@interface ADIFGridTable : NSTableView
@property(nonatomic, weak) ADIFRecordsTable *owner;
@end

@implementation ADIFGridTable
- (void)keyDown:(NSEvent *)event {
    if (![self.owner gridKeyDown:event]) [super keyDown:event];
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.window.firstResponder == self && [self.owner gridKeyEquivalent:event]) return YES;
    return [super performKeyEquivalent:event];
}
- (void)copy:(id)sender {
    if (self.owner.gridActive && self.owner.onCopy) self.owner.onCopy();
}
- (void)paste:(id)sender {
    NSString *text = [clipboard::pasteboard() stringForType:NSPasteboardTypeString];
    if (self.owner.gridActive && self.owner.onPaste && text) self.owner.onPaste(text);
}
- (void)delete:(id)sender {
    if (self.owner.gridActive && self.owner.onClearCells) self.owner.onClearCells();
}
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
    SEL a = item.action;
    if (a == @selector(copy:) || a == @selector(paste:) || a == @selector(delete:)) return self.owner.gridActive;
    if ([NSTableView instancesRespondToSelector:@selector(validateUserInterfaceItem:)]) return [super validateUserInterfaceItem:item];
    return [self respondsToSelector:a];
}
// A plain click on the one row chosen lets it go (letsGoOf:); super tracks the press, a drag or the release, before it returns.
- (void)mouseDown:(NSEvent *)event {
    const BOOL letsGo = [self.owner letsGoOf:event];
    [super mouseDown:event];
    if (letsGo) [self.owner letGoOf:event];
}
// So a single click comes here, not to the cell's text, which would take it to edit: a double-click, Return or typing edits a cell.
- (BOOL)validateProposedFirstResponder:(NSResponder *)responder forEvent:(NSEvent *)event {
    if (self.owner.clickLetsGo && event.type == NSEventTypeLeftMouseDown && event.clickCount == 1 &&
        [responder isKindOfClass:NSTextField.class])
        return NO;
    return [super validateProposedFirstResponder:responder forEvent:event];
}
// The rows' menu opens over a click: what it acts on is what was clicked (AppKit, willOpenMenu:withEvent:, "update any visual state
// in response — such as making a selection").
- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)event {
    [super willOpenMenu:menu withEvent:event];
    if (menu == self.menu) [self.owner rowMenuWillOpen:event];
}
- (void)didCloseMenu:(NSMenu *)menu withEvent:(NSEvent *)event {
    [super didCloseMenu:menu withEvent:event];
    if (menu == self.menu) [self.owner rowMenuDidClose];
}
@end

#pragma mark - The table

// Whether `hay` holds `upperNeedle` (in upper case already), letters compared without case: the filter's match.
static bool containsNoCase(const std::string &hay, const std::string &upperNeedle) {
    if (upperNeedle.empty()) return true;
    if (hay.size() < upperNeedle.size()) return false;
    for (size_t i = 0; i + upperNeedle.size() <= hay.size(); ++i) {
        size_t k = 0;
        while (k < upperNeedle.size() && std::toupper((unsigned char)hay[i + k]) == (unsigned char)upperNeedle[k]) ++k;
        if (k == upperNeedle.size()) return true;
    }
    return false;
}

@implementation ADIFRecordsTable {
    NSScrollView *_scroll;
    NSTableView *_table;
    std::vector<ADIFRecordsColumn> _columns;
    bool _checkboxes;
    std::vector<std::vector<std::string>> _rows;
    std::vector<int> _severity;
    std::vector<bool> _ticked;
    std::vector<bool> _untickable;   // per model row: no tick box (nothing to tick); empty: all have one
    std::vector<std::string> _keys;  // per model row, or empty
    std::vector<size_t> _editable;   // editable column indexes
    bool _quiet;                     // a selection change made here, not by the user
    // Rows that arrived while a cell was being edited: shown when the edit ends.
    bool _pending;
    std::vector<std::vector<std::string>> _pendingRows;
    std::vector<int> _pendingSeverities;
    std::vector<std::string> _pendingKeys;
    std::vector<bool> _pendingTicks;
    BOOL _pendingKeep;
    std::vector<NSInteger> _shown;  // display order -> model row
    std::string _filter;            // upper case
    std::vector<bool> _allowed;     // by model row: the owner's own filter; empty, every row
    // What the rows showed as new columns came (setColumns), for the next setRows with keys: the rows chosen, the scroll.
    bool _carrying;
    std::set<std::string> _carriedKeys;
    NSPoint _carriedOrigin;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    ADIFGridTable *grid = [[ADIFGridTable alloc] initWithFrame:NSZeroRect];
    grid.owner = self;
    _table = grid;
    _activeColumn = -1;
    _table.action = @selector(cellClicked:);
    _table.dataSource = self;
    _table.delegate = self;
    _table.usesAlternatingRowBackgroundColors = YES;
    _table.allowsMultipleSelection = YES;
    _table.rowHeight = 20;
    _table.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
    _table.target = self;
    _table.doubleAction = @selector(doubleClicked:);
    if (@available(macOS 11.0, *)) _table.style = NSTableViewStyleFullWidth;
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.documentView = _table;
    _scroll.hasVerticalScroller = YES;
    _scroll.hasHorizontalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.borderType = NSBezelBorder;
    return self;
}

- (NSScrollView *)view {
    return _scroll;
}

- (void)setColumns:(const std::vector<ADIFRecordsColumn> &)columns checkboxes:(BOOL)checkboxes sortable:(BOOL)sortable {
    [self abandonEdit];  // before its column goes, which would end it as though it were done
    // What the user made of the columns, by ident: the widths, the active one, and the order when a heading was dragged.
    std::map<std::string, CGFloat> widths;
    std::vector<std::string> dragged;
    bool moved = false;
    std::vector<size_t> order = [self columnOrder];
    for (size_t i = 0; i < order.size(); ++i) {
        if (order[i] >= _columns.size()) continue;
        moved = moved || order[i] != i;
        dragged.push_back(_columns[order[i]].ident);
    }
    if (!moved) dragged.clear();
    // The last column takes up the table's spare width (last column only). Alone, or while the columns just fill the view, its
    // width is that spare, not one given, and isn't kept: else the Log Table's #, alone on an empty log, would keep the whole
    // width of the frame it was in when the log's fields come back.
    NSTableColumn *spare = nil;
    if (NSInteger n = _table.numberOfColumns;
        n > 0 && (n == (_checkboxes ? 2 : 1) || fabs(NSMaxX([_table rectOfColumn:n - 1]) - NSWidth(_scroll.contentView.bounds)) < 1))
        spare = _table.tableColumns.lastObject;
    for (NSTableColumn *c in _table.tableColumns)
        if (c != spare && ![c.identifier isEqualToString:@"__use"] && (size_t)c.identifier.integerValue < _columns.size())
            widths[_columns[(size_t)c.identifier.integerValue].ident] = c.width;
    const std::string active = _activeColumn >= 0 && (size_t)_activeColumn < _columns.size() ? _columns[(size_t)_activeColumn].ident : "";
    _carrying = !_rows.empty() && _keys.size() == _rows.size();
    _carriedKeys.clear();
    if (_carrying) {
        for (NSInteger r : [self selectedShownRows]) _carriedKeys.insert(_keys[(size_t)r]);
        _carriedOrigin = _scroll.contentView.bounds.origin;
    }
    // Quiet: new columns are not the user choosing "no sort" (the Log Table remembers its sort).
    _quiet = true;
    _scroll.documentView = _table;
    while (_table.tableColumns.count) [_table removeTableColumn:_table.tableColumns.lastObject];
    _columns = columns;
    _checkboxes = checkboxes;
    if (checkboxes) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"__use"];
        col.title = @"";
        col.width = 24;
        col.minWidth = 24;
        [_table addTableColumn:col];
    }
    for (size_t i = 0; i < columns.size(); ++i) {
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:[NSString stringWithFormat:@"%zu", i]];
        col.title = T(ADIFString(columns[i].title));
        auto given = widths.find(columns[i].ident);
        col.width = given != widths.end() ? given->second : columns[i].width;
        col.minWidth = 30;
        col.headerToolTip = ADIFString(columns[i].ident);
        if (sortable) col.sortDescriptorPrototype = [NSSortDescriptor sortDescriptorWithKey:col.identifier ascending:YES];
        [_table addTableColumn:col];
    }
    // The columns that were there before, in the order they were dragged to; new ones where they are given.
    std::vector<size_t> kept;
    for (const std::string &ident : dragged)
        for (size_t i = 0; i < columns.size(); ++i)
            if (columns[i].ident == ident) kept.push_back(i);
    std::vector<size_t> places;  // where the kept ones are given
    for (size_t i = 0; i < columns.size(); ++i)
        if (std::find(kept.begin(), kept.end(), i) != kept.end()) places.push_back(i);
    const NSInteger first = checkboxes ? 1 : 0;
    for (size_t k = 0; k < kept.size() && k < places.size(); ++k) {
        NSInteger from = [_table columnWithIdentifier:[NSString stringWithFormat:@"%zu", kept[k]]], to = first + (NSInteger)places[k];
        if (from >= 0 && from != to) [_table moveColumn:from toColumn:to];
    }
    _activeColumn = -1;
    for (size_t i = 0; i < columns.size() && !active.empty(); ++i)
        if (columns[i].ident == active) _activeColumn = (NSInteger)i;
    _table.sortDescriptors = @[];
    _quiet = false;
    _rows.clear();
    _keys.clear();
    [self rebuild];
}

- (void)setRows:(const std::vector<std::vector<std::string>> &)rows severities:(const std::vector<int> &)severities {
    static const std::vector<std::string> noKeys;
    static const std::vector<bool> noTicks;
    [self setRows:rows severities:severities keys:noKeys ticks:noTicks keepTicks:NO];
}

- (void)setRows:(const std::vector<std::vector<std::string>> &)rows
     severities:(const std::vector<int> &)severities
           keys:(const std::vector<std::string> &)keys
          ticks:(const std::vector<bool> &)ticks
      keepTicks:(BOOL)keepTicks {
    if ([self editedCell]) {  // don't end the user's edit: show these when it ends
        _pending = true;
        _pendingRows = rows;
        _pendingSeverities = severities;
        _pendingKeys = keys;
        _pendingTicks = ticks;
        _pendingKeep = keepTicks;
        return;
    }
    _pending = false;
    // What was selected and ticked, by key.
    std::unordered_set<std::string> selectedKeys;
    std::unordered_map<std::string, bool> oldTicks;
    if (_keys.size() == _rows.size()) {
        for (NSInteger r : [self selectedShownRows]) selectedKeys.insert(_keys[(size_t)r]);
        if (keepTicks)
            for (size_t i = 0; i < _keys.size() && i < _ticked.size(); ++i) oldTicks[_keys[i]] = _ticked[i];
    }
    bool keyed = keys.size() == rows.size();
    _rows = rows;
    _severity = severities;
    _keys = keyed ? keys : std::vector<std::string>();
    _untickable.clear();
    _ticked.assign(rows.size(), true);
    for (size_t i = 0; i < rows.size(); ++i) {
        if (i < ticks.size()) _ticked[i] = ticks[i];
        if (keyed && keepTicks) {
            auto it = oldTicks.find(keys[i]);
            if (it != oldTicks.end()) _ticked[i] = it->second;
        }
    }
    const bool carried = _carrying && keyed;
    if (carried) selectedKeys.insert(_carriedKeys.begin(), _carriedKeys.end());
    _carrying = false;
    _carriedKeys.clear();
    std::vector<NSInteger> select;
    if (keyed)
        for (size_t i = 0; i < rows.size(); ++i)
            if (selectedKeys.count(keys[i])) select.push_back((NSInteger)i);
    [self rebuildSelecting:select];
    if (carried) {  // where it was before the columns came
        [_table tile];
        [_scroll.contentView
            scrollToPoint:[_scroll.contentView constrainBoundsRect:(NSRect){_carriedOrigin, _scroll.contentView.bounds.size}].origin];
        [_scroll reflectScrolledClipView:_scroll.contentView];
    }
}

- (void)setFilter:(NSString *)text {
    std::string f = ADIFStd(text);
    for (char &ch : f) ch = (char)std::toupper((unsigned char)ch);
    if (f == _filter) return;
    _filter = f;
    [self rebuild];
}

- (void)setAllowedRows:(const std::vector<bool> &)allowed {
    if (allowed == _allowed) return;
    _allowed = allowed;
    [self rebuild];
}

- (void)setAllowedRowsForNextRows:(const std::vector<bool> &)allowed {
    _allowed = allowed;
}

// Recompute the shown rows (filter, then sort), keeping the selection.
- (void)rebuild {
    [self rebuildSelecting:[self selectedShownRows]];
}

- (void)rebuildSelecting:(std::vector<NSInteger>)selected {
    _shown.clear();
    for (size_t r = 0; r < _rows.size(); ++r) {
        if (!_allowed.empty() && (r >= _allowed.size() || !_allowed[r])) continue;
        bool keep = _filter.empty();
        for (size_t c = 0; !keep && c < _rows[r].size(); ++c) keep = containsNoCase(_rows[r][c], _filter);
        if (keep) _shown.push_back((NSInteger)r);
    }
    NSSortDescriptor *sd = _table.sortDescriptors.firstObject;
    if (sd) {
        size_t col = (size_t)sd.key.integerValue;
        bool asc = sd.ascending;
        std::stable_sort(_shown.begin(), _shown.end(), [&](NSInteger x, NSInteger y) {
            const std::string &a = col < _rows[(size_t)x].size() ? _rows[(size_t)x][col] : std::string();
            const std::string &b = col < _rows[(size_t)y].size() ? _rows[(size_t)y][col] : std::string();
            if (self.compareCells) {  // the caller's order, with empty cells last either way
                if (a.empty() != b.empty()) return b.empty();
                int c = self.compareCells(col, a, b);
                return asc ? c < 0 : c > 0;
            }
            int c = ADIFNaturalCompare(a, b);
            return asc ? c < 0 : c > 0;
        });
    }
    std::vector<char> chosen(_rows.size(), 0);  // by model row: one pass, not a search for each row shown
    for (NSInteger r : selected)
        if (r >= 0 && (size_t)r < chosen.size()) chosen[(size_t)r] = 1;
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (size_t i = 0; i < _shown.size(); ++i)
        if (chosen[(size_t)_shown[i]]) [set addIndex:i];
    bool wasQuiet = _quiet;  // a caller may be quiet already (setColumns)
    _quiet = true;           // restoring the selection is not the user choosing a row
    [_table reloadData];
    [_table selectRowIndexes:set byExtendingSelection:NO];
    _quiet = wasQuiet;
}

- (std::vector<NSInteger>)shownRows {
    return [self rowsGiven:_shown];
}

- (std::vector<NSInteger>)selectedRows {
    return [self rowsGiven:[self selectedShownRows]];
}

// The selected rows, as model rows of those shown (not the rows given last while rows wait for an edit).
- (std::vector<NSInteger>)selectedShownRows {
    std::vector<NSInteger> out;
    NSIndexSet *set = _table.selectedRowIndexes;
    for (NSUInteger i = set.firstIndex; i != NSNotFound; i = [set indexGreaterThanIndex:i])
        if (i < _shown.size()) out.push_back(_shown[i]);
    return out;
}

// Model rows of those shown, among the rows given last (as rowGiven:, all at once), leaving out any that can't be followed there.
- (std::vector<NSInteger>)rowsGiven:(const std::vector<NSInteger> &)rows {
    if (!_pending) return rows;
    std::vector<NSInteger> out;
    if (_keys.size() != _rows.size() || _pendingKeys.size() != _pendingRows.size()) return out;  // no keys to follow them by
    for (NSInteger given : adif::rowsFollowed(_keys, rows, _pendingKeys))
        if (given >= 0) out.push_back(given);
    return out;
}

- (std::vector<bool>)ticked {
    return _ticked;
}

- (void)setAllTicked:(BOOL)ticked {
    _ticked.assign(_rows.size(), ticked);
    for (size_t i = 0; i < _untickable.size() && i < _ticked.size(); ++i)
        if (_untickable[i]) _ticked[i] = false;
    [_table reloadData];
    if (self.onTicksChanged) self.onTicksChanged();
}

- (void)setTickable:(const std::vector<bool> &)tickable {
    _untickable.assign(_rows.size(), false);
    for (size_t i = 0; i < _rows.size() && i < tickable.size(); ++i) {
        _untickable[i] = !tickable[i];
        if (_untickable[i] && i < _ticked.size()) _ticked[i] = false;
    }
    [_table reloadData];
}

- (void)setCell:(const std::string &)text row:(NSInteger)row column:(size_t)column {
    if (row < 0 || (size_t)row >= _rows.size()) return;
    if (_rows[(size_t)row].size() <= column) _rows[(size_t)row].resize(column + 1);
    _rows[(size_t)row][column] = text;
    for (size_t i = 0; i < _shown.size(); ++i)
        if (_shown[i] == row)
            [_table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:i]
                              columnIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, _table.numberOfColumns)]];
}

- (void)setRowSeverity:(int)severity row:(NSInteger)row {
    if (row < 0 || (size_t)row >= _rows.size()) return;
    if (_severity.size() < _rows.size()) _severity.resize(_rows.size(), -1);
    _severity[(size_t)row] = severity;
    [self setCell:_rows[(size_t)row].empty() ? std::string() : _rows[(size_t)row][0] row:row column:0];
}

// Whether `event`, a press, is a plain single click on the only row chosen, no cell being edited: its release lets the row go.
- (BOOL)letsGoOf:(NSEvent *)event {
    const NSEventModifierFlags held = NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption;
    if (!_clickLetsGo || event.clickCount != 1 || (event.modifierFlags & held) || [self editedCell]) return NO;
    const NSInteger row = [_table rowAtPoint:[_table convertPoint:event.locationInWindow fromView:nil]];
    return row >= 0 && _table.numberOfSelectedRows == 1 && [_table isRowSelected:row];
}

// After the press: unless a drag from it chose other rows.
- (void)letGoOf:(NSEvent *)event {
    const NSInteger row = [_table rowAtPoint:[_table convertPoint:event.locationInWindow fromView:nil]];
    if (row >= 0 && _table.numberOfSelectedRows == 1 && [_table isRowSelected:row]) [_table deselectAll:nil];
}

- (void)selectRow:(NSInteger)row {
    for (size_t i = 0; i < _shown.size(); ++i) {
        if (_shown[i] != row) continue;
        [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
        [_table scrollRowToVisible:(NSInteger)i];
        return;
    }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return (NSInteger)_shown.size();
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    if (row < 0 || (size_t)row >= _shown.size()) return nil;
    size_t model = (size_t)_shown[(size_t)row];
    if ([column.identifier isEqualToString:@"__use"]) {
        NSButton *b = [tableView makeViewWithIdentifier:@"use.cell" owner:self];
        if (!b) {
            b = [NSButton checkboxWithTitle:@"" target:self action:@selector(toggleRow:)];
            b.identifier = @"use.cell";
        }
        b.state = _ticked[model] ? NSControlStateValueOn : NSControlStateValueOff;
        b.hidden = model < _untickable.size() && _untickable[model];
        return b;
    }
    NSTextField *f = [tableView makeViewWithIdentifier:@"text.cell" owner:self];
    if (!f) {
        f = [NSTextField labelWithString:@""];
        f.identifier = @"text.cell";
        f.lineBreakMode = NSLineBreakByTruncatingTail;
        f.font = [NSFont monospacedSystemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightRegular];
    }
    size_t col = (size_t)column.identifier.integerValue;
    const std::vector<std::string> &cells = _rows[model];
    bool editable = std::find(_editable.begin(), _editable.end(), col) != _editable.end();
    f.editable = editable;
    f.selectable = editable;
    f.target = editable ? self : nil;
    f.action = editable ? @selector(cellEdited:) : nil;
    // Spreadsheet mode: Tab, Return and Esc while editing come here, a click elsewhere saves the edit, and the active cell of the
    // selected rows is highlighted.
    f.delegate = editable && _spreadsheet ? self : nil;
    ((NSTextFieldCell *)f.cell).sendsActionOnEndEditing = editable && _spreadsheet;
    bool active = _spreadsheet && (NSInteger)col == _activeColumn && [_table isRowSelected:row];
    f.drawsBackground = active;
    f.backgroundColor = active ? [theme::accent() colorWithAlphaComponent:0.3] : NSColor.clearColor;
    f.stringValue = col < cells.size() ? ADIFString(cells[col]) : @"";
    f.toolTip = f.stringValue.length > 24 ? f.stringValue : nil;
    f.textColor = theme::severity(model < _severity.size() ? _severity[model] : -1);
    return f;
}

// A heading dragged: told, but not while setColumns puts the columns in their order (quiet).
- (void)tableViewColumnDidMove:(NSNotification *)notification {
    if (!_quiet && self.onColumnsMoved) self.onColumnsMoved();
}

- (void)tableView:(NSTableView *)tableView sortDescriptorsDidChange:(NSArray<NSSortDescriptor *> *)oldDescriptors {
    [self rebuild];
    if (_quiet) return;
    NSSortDescriptor *sd = _table.sortDescriptors.firstObject;
    if (self.onSortChanged) self.onSortChanged(sd ? sd.key.integerValue : -1, sd ? sd.ascending : YES);
}

- (void)setSortColumn:(NSInteger)column ascending:(BOOL)ascending {
    _quiet = true;
    _table.sortDescriptors = column < 0 ? @[] : @[ [NSSortDescriptor sortDescriptorWithKey:[NSString stringWithFormat:@"%ld", (long)column]
                                                                               ascending:ascending] ];
    _quiet = false;
    [self rebuild];
}

- (std::vector<size_t>)columnOrder {
    std::vector<size_t> out;
    for (NSTableColumn *c in _table.tableColumns)
        if (![c.identifier isEqualToString:@"__use"]) out.push_back((size_t)c.identifier.integerValue);
    return out;
}

- (void)setHeaderMenu:(NSMenu *)menu {
    _table.headerView.menu = menu;
    menu.delegate = self;  // menuNeedsUpdate: reports the column under the pointer
}

- (void)setEditableColumns:(const std::vector<size_t> &)columns {
    _editable = columns;
    [_table reloadData];
}

- (void)cellEdited:(NSTextField *)sender {
    NSInteger row = [_table rowForView:sender], column = [_table columnForView:sender];
    if (row < 0 || (size_t)row >= _shown.size() || column < 0) return;
    size_t col = (size_t)_table.tableColumns[(NSUInteger)column].identifier.integerValue;
    NSInteger model = _shown[(size_t)row];
    const std::vector<std::string> &cells = _rows[(size_t)model];
    std::string now = col < cells.size() ? cells[col] : std::string();
    if (ADIFStd(sender.stringValue) == now) {  // unchanged
        [self showPendingRows];
        return;
    }
    if (self.onEditCell) self.onEditCell([self rowGiven:model], col, sender.stringValue);
    [self showPendingRows];
}

// The row an edit ends in (a model row of those shown), among the rows given last: rows given while it was edited wait for it,
// so it is followed to them by its key.
- (NSInteger)rowGiven:(NSInteger)model {
    if (!_pending) return model;
    if (_keys.size() != _rows.size() || _pendingKeys.size() != _pendingRows.size()) return -1;  // no keys to follow it by
    return adif::rowFollowed(_keys, model, _pendingKeys);
}

// The columns change while a cell is edited: its edit ends, written nowhere (it can't outlast its column, and the rows' owner
// has changed what they are), and is reported with row -1 once the owner has finished the change it is making.
- (void)abandonEdit {
    NSTextField *edited = [self editedCell];
    if (!edited) return;
    NSInteger shown = [_table rowForView:edited], column = [_table columnForView:edited];
    NSString *text = [((NSTextView *)_table.window.firstResponder).string copy];
    [edited abortEditing];
    [_table.window makeFirstResponder:_table];
    if (shown < 0 || (size_t)shown >= _shown.size() || column < 0) return;
    size_t col = (size_t)_table.tableColumns[(NSUInteger)column].identifier.integerValue;
    const std::vector<std::string> &cells = _rows[(size_t)_shown[(size_t)shown]];
    if (ADIFStd(text) == (col < cells.size() ? cells[col] : std::string())) return;  // unchanged: nothing lost
    __weak ADIFRecordsTable *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (weakSelf.onEditCell) weakSelf.onEditCell(-1, col, text);
    });
}

// The table cell being edited, or nil. (A view-based table doesn't set editedRow: the field editor's delegate is the cell's text
// field.)
- (NSTextField *)editedCell {
    id responder = _table.window.firstResponder;
    if (![responder isKindOfClass:NSTextView.class]) return nil;
    id field = ((NSTextView *)responder).delegate;
    if ([field isKindOfClass:NSTextField.class] && [(NSView *)field isDescendantOf:_table]) return field;
    return nil;
}

- (void)showPendingRows {
    if (!_pending || [self editedCell]) return;
    _pending = false;
    std::vector<std::vector<std::string>> rows = std::move(_pendingRows);
    std::vector<int> severities = std::move(_pendingSeverities);
    std::vector<std::string> keys = std::move(_pendingKeys);
    std::vector<bool> ticks = std::move(_pendingTicks);
    [self setRows:rows severities:severities keys:keys ticks:ticks keepTicks:_pendingKeep];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    if (_spreadsheet) [self refreshVisibleRows];  // the active cell follows the selection
    if (_quiet) return;
    if (self.onSelectionChanged) self.onSelectionChanged();
}

#pragma mark - Spreadsheet mode

- (BOOL)gridActive {
    return _spreadsheet && _table.window.isVisible;
}

- (void)refreshVisibleRows {
    NSRange visible = [_table rowsInRect:_table.visibleRect];
    if (!visible.length) return;
    [_table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndexesInRange:visible]
                      columnIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, (NSUInteger)_table.numberOfColumns)]];
}

- (bool)isEditableColumn:(NSInteger)column {
    return column >= 0 && std::find(_editable.begin(), _editable.end(), (size_t)column) != _editable.end();
}

- (void)setActiveColumn:(NSInteger)column {
    _activeColumn = column;
    [self refreshVisibleRows];
}

// The editable columns as shown, left to right.
- (std::vector<NSInteger>)editableColumnsShown {
    std::vector<NSInteger> out;
    for (size_t c : [self columnOrder])
        if ([self isEditableColumn:(NSInteger)c]) out.push_back((NSInteger)c);
    return out;
}

// The editable column `step` places from the active one, as shown; at either end, the active one (no wrapping); the first when
// the active one isn't editable.
- (NSInteger)columnBeside:(int)step {
    std::vector<NSInteger> cols = [self editableColumnsShown];
    if (cols.empty()) return -1;
    auto it = std::find(cols.begin(), cols.end(), _activeColumn);
    if (it == cols.end()) return cols.front();
    long i = (long)(it - cols.begin()) + step;
    return i < 0 || i >= (long)cols.size() ? _activeColumn : cols[(size_t)i];
}

- (void)cellClicked:(id)sender {
    if (!_spreadsheet) return;
    NSInteger column = _table.clickedColumn;
    if (column < 0) return;
    NSTableColumn *c = _table.tableColumns[(NSUInteger)column];
    if ([c.identifier isEqualToString:@"__use"]) return;
    NSInteger model = c.identifier.integerValue;
    if ([self isEditableColumn:model]) self.activeColumn = model;
}

- (void)beginEditingRow:(NSInteger)row column:(size_t)column {
    [self beginEditingRow:row column:column text:nil];
}

// Start editing a cell; with `text`, it replaces what is there (typing into a cell).
- (void)beginEditingRow:(NSInteger)row column:(size_t)column text:(NSString *)text {
    if (![self isEditableColumn:(NSInteger)column]) return;
    NSInteger shown = -1;
    for (size_t i = 0; i < _shown.size(); ++i)
        if (_shown[i] == row) shown = (NSInteger)i;
    NSInteger col = [_table columnWithIdentifier:[NSString stringWithFormat:@"%zu", column]];
    if (shown < 0 || col < 0) return;
    _activeColumn = (NSInteger)column;
    if (!([_table isRowSelected:shown] && _table.numberOfSelectedRows == 1))
        [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)shown] byExtendingSelection:NO];
    [_table scrollRowToVisible:shown];
    [_table scrollColumnToVisible:col];
    [_table editColumn:col row:shown withEvent:nil select:YES];
    if (text.length && [self editedCell])
        [(NSTextView *)_table.window.firstResponder insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
}

- (void)setRowMenu:(NSMenu *)menu {
    _table.menu = menu;
}

// A click outside the selection chooses its row, and an editable column clicked becomes the active one, as a left click makes it;
// then the owner is told over which column. Opened without a pointer (VoiceOver's Show Menu), it acts on the selection as it is.
- (void)rowMenuWillOpen:(NSEvent *)event {
    NSInteger shown = -1, column = -1;
    NSEventType type = event ? event.type : NSEventTypeKeyDown;
    if (type == NSEventTypeRightMouseDown || type == NSEventTypeLeftMouseDown || type == NSEventTypeOtherMouseDown) {
        NSPoint p = [_table convertPoint:event.locationInWindow fromView:nil];
        shown = [_table rowAtPoint:p];
        NSInteger c = [_table columnAtPoint:p];
        if (c >= 0 && ![_table.tableColumns[(NSUInteger)c].identifier isEqualToString:@"__use"])
            column = _table.tableColumns[(NSUInteger)c].identifier.integerValue;
    }
    if (shown >= 0 && (size_t)shown < _shown.size() && ![_table isRowSelected:shown])
        [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)shown] byExtendingSelection:NO];
    if (_spreadsheet && [self isEditableColumn:column]) self.activeColumn = column;
    if (self.onRowMenuOpen) self.onRowMenuOpen(column);
}

- (void)rowMenuDidClose {
    if (self.onRowMenuClose) self.onRowMenuClose();
}

// The active cell said to VoiceOver, as only its colour shows it: its column's title and the lead row's value ("CALL, K1ABC").
- (void)sayActiveCell:(NSInteger)lead {
    if (_activeColumn < 0 || (size_t)_activeColumn >= _columns.size()) return;
    const size_t col = (size_t)_activeColumn;
    const std::string value = lead >= 0 && (size_t)lead < _rows.size() && col < _rows[(size_t)lead].size() ? _rows[(size_t)lead][col] : "";
    ui::announce([NSString stringWithFormat:@"%@, %@", T(ADIFString(_columns[col].title)), ADIFString(value)]);
}

// The model row of the lead selected row, or -1.
- (NSInteger)leadRow {
    NSInteger r = _table.selectedRow;
    return r >= 0 && (size_t)r < _shown.size() ? _shown[(size_t)r] : -1;
}

- (BOOL)gridKeyDown:(NSEvent *)event {
    if (!_spreadsheet) return NO;
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
    // Delete clears the active cell only once one is chosen: with none its owner refuses, as the Edit menu's Delete does.
    if (event.keyCode == 51 || event.keyCode == 117) {  // Delete, Forward delete
        if (mods & NSEventModifierFlagCommand) {
            if (self.onDeleteRows) self.onDeleteRows();
        } else if (self.onClearCells) {
            self.onClearCells();
        }
        return YES;
    }
    // Return, Tab, the arrows and typing start from the first editable column when none is chosen.
    if (_activeColumn < 0 || ![self isEditableColumn:_activeColumn]) _activeColumn = [self columnBeside:0];
    NSInteger lead = [self leadRow];
    switch (event.keyCode) {
        case 36:   // Return
        case 76:   // Enter
            if (lead >= 0 && _activeColumn >= 0) [self beginEditingRow:lead column:(size_t)_activeColumn];
            return YES;
        case 48:   // Tab
            self.activeColumn = [self columnBeside:(event.modifierFlags & NSEventModifierFlagShift) ? -1 : 1];
            [self sayActiveCell:lead];
            return YES;
        case 123:  // Left
            self.activeColumn = [self columnBeside:-1];
            [self sayActiveCell:lead];
            return YES;
        case 124:  // Right
            self.activeColumn = [self columnBeside:1];
            [self sayActiveCell:lead];
            return YES;
        default: break;
    }
    // Typing a character starts editing the active cell with it.
    NSString *chars = event.characters;
    if (!mods && chars.length && lead >= 0 && _activeColumn >= 0) {
        unichar c = [chars characterAtIndex:0];
        if (c >= 0x20 && c != 0x7f && !(c >= 0xF700 && c <= 0xF8FF)) {
            [self beginEditingRow:lead column:(size_t)_activeColumn text:chars];
            return YES;
        }
    }
    return NO;
}

- (BOOL)gridKeyEquivalent:(NSEvent *)event {
    if (!_spreadsheet) return NO;
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl |
                                                       NSEventModifierFlagOption | NSEventModifierFlagShift);
    if (mods != NSEventModifierFlagCommand) return NO;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if ([key isEqualToString:@"c"]) {
        if (self.onCopy) self.onCopy();
        return YES;
    }
    if ([key isEqualToString:@"v"]) {
        NSString *text = [clipboard::pasteboard() stringForType:NSPasteboardTypeString];
        if (self.onPaste && text) self.onPaste(text);
        return YES;
    }
    if ([key isEqualToString:@"d"]) {
        if (self.onFillDown) self.onFillDown();
        return YES;
    }
    if (event.keyCode == 51 || event.keyCode == 117) {
        if (self.onDeleteRows) self.onDeleteRows();
        return YES;
    }
    return NO;
}

// While a cell is edited: Tab and Shift-Tab save it and edit the next cell in the row, Return saves it and moves down, Esc puts
// the value back.
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (!_spreadsheet) return NO;
    bool tab = command == @selector(insertTab:), back = command == @selector(insertBacktab:);
    bool enter = command == @selector(insertNewline:) || command == @selector(insertLineBreak:);
    bool cancel = command == @selector(cancelOperation:);
    if (!tab && !back && !enter && !cancel) return NO;
    NSInteger shown = [_table rowForView:control], column = [_table columnForView:control];
    if (shown < 0 || (size_t)shown >= _shown.size() || column < 0) return NO;
    NSInteger model = _shown[(size_t)shown];
    size_t col = (size_t)_table.tableColumns[(NSUInteger)column].identifier.integerValue;
    NSString *text = [textView.string copy];
    [control abortEditing];
    [_table.window makeFirstResponder:_table];
    if (cancel) {
        [self showPendingRows];
        [self refreshVisibleRows];
        return YES;
    }
    const std::vector<std::string> &cells = _rows[(size_t)model];
    std::string now = col < cells.size() ? cells[col] : std::string();
    // Rows given while it was edited show once it ends: it is reported among them, and Return and Tab go on from its row there
    // (where its owner says it is, after writing it).
    model = [self rowGiven:model];
    if (ADIFStd(text) != now && self.onEditCell) model = self.onEditCell(model, col, text);
    [self showPendingRows];
    if (model < 0) {  // its row went, or the edit was written nowhere: nowhere to go on from
        _activeColumn = (NSInteger)col;
        [self refreshVisibleRows];
        return YES;
    }
    if (enter) {
        // Down one row, same column, not editing.
        for (size_t i = 0; i < _shown.size(); ++i)
            if (_shown[i] == model && i + 1 < _shown.size()) {
                [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:i + 1] byExtendingSelection:NO];
                [_table scrollRowToVisible:(NSInteger)i + 1];
            }
        _activeColumn = (NSInteger)col;
        [self refreshVisibleRows];
        return YES;
    }
    _activeColumn = (NSInteger)col;
    NSInteger next = [self columnBeside:tab ? 1 : -1];
    [self beginEditingRow:model column:(size_t)next];
    return YES;
}

// The heading menu opens: say over which column.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (menu != _table.headerView.menu || !self.onHeaderMenuOpen) return;
    NSPoint p = [_table.headerView convertPoint:[_table.window mouseLocationOutsideOfEventStream] fromView:nil];
    NSInteger c = [_table.headerView columnAtPoint:p];
    NSInteger model = -1;
    if (c >= 0) {
        NSTableColumn *col = _table.tableColumns[(NSUInteger)c];
        if (![col.identifier isEqualToString:@"__use"]) model = col.identifier.integerValue;
    }
    self.onHeaderMenuOpen(model);
}

- (void)toggleRow:(NSButton *)sender {
    NSInteger row = [_table rowForView:sender];
    if (row < 0 || (size_t)row >= _shown.size()) return;
    _ticked[(size_t)_shown[(size_t)row]] = sender.state == NSControlStateValueOn;
    if (self.onTicksChanged) self.onTicksChanged();
}

- (void)doubleClicked:(id)sender {
    NSInteger row = _table.clickedRow, column = _table.clickedColumn;
    if (row < 0 || (size_t)row >= _shown.size()) return;
    if (column >= 0) {
        size_t col = (size_t)_table.tableColumns[(NSUInteger)column].identifier.integerValue;
        if (std::find(_editable.begin(), _editable.end(), col) != _editable.end() &&
            ![_table.tableColumns[(NSUInteger)column].identifier isEqualToString:@"__use"]) {
            [_table editColumn:column row:row withEvent:nil select:YES];
            return;
        }
    }
    if (self.onActivateRow) self.onActivateRow(_shown[(size_t)row]);
}

@end

namespace ui {

const std::vector<int> kNoSev;
const std::vector<bool> kNoTicks;

}  // namespace ui
