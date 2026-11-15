#import "ToolWindow.h"
#import "Theme.h"
#import "Night.h"
#import "Workspace.h"
#import "UI/WrapRow.h"

#import "L10n.h"

#include "adif_tools.h"

#include <algorithm>
#include <cstdlib>
#include <map>
#include <set>

NSColor *ADIFSeverityColor(int severity) { return theme::severity(severity); }

NSString *const ADIFPanelShownNotification = @"ADIFPanelShownNotification";

void ADIFPanelShownChanged(void) {
    static bool queued = false;
    if (queued) return;
    queued = true;
    dispatch_async(dispatch_get_main_queue(), ^{  // after the window's own change has taken
        queued = false;
        [[NSNotificationCenter defaultCenter] postNotificationName:ADIFPanelShownNotification object:nil];
    });
}

// What the table asks of its window in spreadsheet mode.
@interface ADIFToolWindow (Grid)
- (BOOL)gridKeyDown:(NSEvent *)event;
- (BOOL)gridKeyEquivalent:(NSEvent *)event;
- (BOOL)gridActive;
@end

// The table: in spreadsheet mode, keys and the Edit menu's Copy, Paste and
// Delete go to the window; otherwise it is a plain NSTableView.
@interface ADIFGridTable : NSTableView
@property(nonatomic, weak) ADIFToolWindow *owner;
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
    NSString *text = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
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
@end

// Numbers compare as numbers ("7.074" < "14.074"); otherwise digit runs compare
// by value and letters case-insensitively ("K1ABC" < "K10ABC").
int ADIFNaturalCompare(const std::string &a, const std::string &b) { return adif::naturalCompare(a, b); }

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

const CGFloat kADIFMargin = theme::kMargin;  // Theme.h's tokens, by their older names
const CGFloat kADIFSpacing = theme::kSpacing;

@implementation ADIFToolWindow {
    NSWindow *_window;
    NSTextField *_target, *_headline, *_status;
    NSLayoutConstraint *_targetTop, *_targetGap, *_targetHeight;
    NSStackView *_options;
    ADIFWrapRow *_bottom;
    NSScrollView *_scroll;
    NSTableView *_table;
    NSTextView *_textView;
    std::vector<ADIFToolColumn> _columns;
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
    NSMutableArray *_actions;       // button blocks, by tag
}

- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline {
    return [self initWithTitle:title size:size headline:headline normal:NO];
}

- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline normal:(BOOL)normal {
    if (!(self = [super init])) return nil;
    _actions = [NSMutableArray array];
    NSRect rect = NSMakeRect(0, 0, size.width, size.height);
    if (normal) {
        _window = [[ADIFDockWindow alloc] initWithContentRect:rect
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                              NSWindowStyleMaskMiniaturizable
                                                      backing:NSBackingStoreBuffered
                                                        defer:YES];
        _window.tabbingMode = NSWindowTabbingModeDisallowed;
    } else {
        NSPanel *panel = [[ADIFDockPanel alloc] initWithContentRect:rect
                                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                            backing:NSBackingStoreBuffered
                                                              defer:YES];
        panel.floatingPanel = YES;
        panel.hidesOnDeactivate = YES;
        _window = panel;
    }
    _window.title = T(title);
    _window.releasedWhenClosed = NO;
    _window.delegate = self;
    _window.contentMinSize = NSMakeSize(MIN(size.width, 520), MIN(size.height, 320));
    [_window center];
    NSView *root = _window.contentView;

    _target = [NSTextField labelWithString:@""];
    _target.textColor = theme::faint();
    _target.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_target setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];

    _options = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _options.orientation = NSUserInterfaceLayoutOrientationVertical;
    _options.alignment = NSLayoutAttributeLeading;
    _options.spacing = 8;

    if (headline) {
        _headline = [NSTextField wrappingLabelWithString:@""];
        _headline.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 4 weight:NSFontWeightSemibold];
        _headline.maximumNumberOfLines = 2;
        [_headline setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                            forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    _status = [NSTextField wrappingLabelWithString:@""];
    _status.maximumNumberOfLines = 4;
    [_status setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];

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

    _bottom = [ADIFWrapRow buttonRow];
    NSButton *close = [NSButton buttonWithTitle:T(@"Close") target:self action:@selector(closePressed:)];
    close.keyEquivalent = @"\033";
    [_bottom addTrailing:close];

    NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObjects:_target, _options, nil];
    if (_headline) [views addObject:_headline];
    [views addObjectsFromArray:@[ _status, _scroll, _bottom ]];
    for (NSView *v in views) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    const CGFloat m = kADIFMargin;
    NSMutableArray *c = [NSMutableArray array];
    NSView *above = nil;
    for (NSView *v in views) {
        [c addObject:[v.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m]];
        [c addObject:[v.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m]];
        if (v == _target) {
            _targetTop = [v.topAnchor constraintEqualToAnchor:root.topAnchor constant:m];
            [c addObject:_targetTop];
        } else if (above == _target) {
            _targetGap = [v.topAnchor constraintEqualToAnchor:above.bottomAnchor constant:10];
            [c addObject:_targetGap];
        } else {
            [c addObject:above ? [v.topAnchor constraintEqualToAnchor:above.bottomAnchor constant:v == _scroll ? 6 : 10]
                              : [v.topAnchor constraintEqualToAnchor:root.topAnchor constant:m]];
        }
        above = v;
    }
    _targetHeight = [_target.heightAnchor constraintEqualToConstant:0];
    [c addObject:_targetHeight];
    [c addObject:[_bottom.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-m]];
    [c addObject:[_scroll.heightAnchor constraintGreaterThanOrEqualToConstant:120]];
    [NSLayoutConstraint activateConstraints:c];
    return self;
}

- (NSWindow *)window {
    return _window;
}

- (void)setTarget:(NSString *)text {
    _target.stringValue = text ?: @"";
    BOOL empty = _target.stringValue.length == 0;
    _target.hidden = empty;
    _targetTop.constant = empty ? 0 : kADIFMargin;
    _targetGap.constant = empty ? 0 : 10;
    _targetHeight.active = empty;
}

- (NSView *)addOptionRow:(NSArray<NSView *> *)views {
    ADIFWrapRow *row = [ADIFWrapRow buttonRow];
    row.spacing = 6;
    for (NSView *v in views) [row addLeading:v];
    [_options addArrangedSubview:row];
    [row.widthAnchor constraintEqualToAnchor:_options.widthAnchor].active = YES;
    return row;
}

- (NSButton *)addButton:(NSString *)title trailing:(BOOL)trailing action:(void (^)(void))action {
    NSButton *b = [NSButton buttonWithTitle:T(title) target:self action:@selector(buttonPressed:)];
    b.tag = (NSInteger)_actions.count;
    [_actions addObject:action ? [action copy] : [NSNull null]];
    if (trailing) [_bottom addTrailing:b];  // after Close: rightmost
    else [_bottom addLeading:b];
    return b;
}

- (void)setDefaultButton:(NSButton *)button {
    for (NSView *v in _bottom.items)
        if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).keyEquivalent isEqualToString:@"\r"])
            ((NSButton *)v).keyEquivalent = @"";
    button.keyEquivalent = @"\r";
}

- (void)buttonPressed:(NSButton *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)_actions.count) return;
    id block = _actions[(NSUInteger)sender.tag];
    if (block != [NSNull null]) ((void (^)(void))block)();
}

- (void)setHeadline:(NSString *)text severity:(int)severity {
    _headline.stringValue = T(text);
    _headline.textColor = ADIFSeverityColor(severity);
}

- (void)setStatus:(NSString *)text severity:(int)severity {
    _status.stringValue = T(text);
    _status.textColor = severity < 0 ? theme::faint() : ADIFSeverityColor(severity);
}

// ── Table ───────────────────────────────────────────────────────────────────

- (void)setColumns:(const std::vector<ADIFToolColumn> &)columns checkboxes:(BOOL)checkboxes sortable:(BOOL)sortable {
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
        col.width = columns[i].width;
        col.minWidth = 30;
        col.headerToolTip = ADIFString(columns[i].ident);
        if (sortable) col.sortDescriptorPrototype = [NSSortDescriptor sortDescriptorWithKey:col.identifier ascending:YES];
        [_table addTableColumn:col];
    }
    _table.sortDescriptors = @[];
    _quiet = false;
    _rows.clear();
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
    std::set<std::string> selectedKeys;
    std::map<std::string, bool> oldTicks;
    if (_keys.size() == _rows.size()) {
        for (NSInteger r : [self selectedRows]) selectedKeys.insert(_keys[(size_t)r]);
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
    std::vector<NSInteger> select;
    if (keyed)
        for (size_t i = 0; i < rows.size(); ++i)
            if (selectedKeys.count(keys[i])) select.push_back((NSInteger)i);
    [self rebuildSelecting:select];
}

- (void)setFilter:(NSString *)text {
    std::string f = ADIFStd(text);
    for (char &ch : f) ch = (char)std::toupper((unsigned char)ch);
    if (f == _filter) return;
    _filter = f;
    [self rebuild];
}

// Recompute the shown rows (filter, then sort), keeping the selection.
- (void)rebuild {
    [self rebuildSelecting:[self selectedRows]];
}

- (void)rebuildSelecting:(std::vector<NSInteger>)selected {
    _shown.clear();
    for (size_t r = 0; r < _rows.size(); ++r) {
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
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (size_t i = 0; i < _shown.size(); ++i)
        if (std::find(selected.begin(), selected.end(), _shown[i]) != selected.end()) [set addIndex:i];
    bool wasQuiet = _quiet;  // a caller may be quiet already (setColumns)
    _quiet = true;           // restoring the selection is not the user choosing a row
    [_table reloadData];
    [_table selectRowIndexes:set byExtendingSelection:NO];
    _quiet = wasQuiet;
}

- (std::vector<NSInteger>)shownRows {
    return _shown;
}

- (std::vector<NSInteger>)selectedRows {
    std::vector<NSInteger> out;
    NSIndexSet *set = _table.selectedRowIndexes;
    for (NSUInteger i = set.firstIndex; i != NSNotFound; i = [set indexGreaterThanIndex:i])
        if (i < _shown.size()) out.push_back(_shown[i]);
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

- (void)setTicked:(const std::vector<bool> &)ticked {
    for (size_t i = 0; i < _ticked.size() && i < ticked.size(); ++i) _ticked[i] = ticked[i];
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
    // Spreadsheet mode: Tab, Return and Esc while editing come here, a click elsewhere
    // saves the edit, and the active cell of the selected rows is highlighted.
    f.delegate = editable && _spreadsheet ? self : nil;
    ((NSTextFieldCell *)f.cell).sendsActionOnEndEditing = editable && _spreadsheet;
    bool active = _spreadsheet && (NSInteger)col == _activeColumn && [_table isRowSelected:row];
    f.drawsBackground = active;
    f.backgroundColor = active ? [NSColor.controlAccentColor colorWithAlphaComponent:0.3] : NSColor.clearColor;
    f.stringValue = col < cells.size() ? ADIFString(cells[col]) : @"";
    f.toolTip = f.stringValue.length > 24 ? f.stringValue : nil;
    f.textColor = ADIFSeverityColor(model < _severity.size() ? _severity[model] : -1);
    return f;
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
    if (self.onEditCell) self.onEditCell(model, col, sender.stringValue);
    [self showPendingRows];
}

// The table cell being edited, or nil. (A view-based table doesn't set editedRow:
// the field editor's delegate is the cell's text field.)
- (NSTextField *)editedCell {
    id responder = _window.firstResponder;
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

// ── Spreadsheet mode ────────────────────────────────────────────────────────

- (BOOL)gridActive {
    return _spreadsheet && _window.isVisible;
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

// The editable column `step` places from the active one (wrapping at the ends: false).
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
        [(NSTextView *)_window.firstResponder insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
}

- (void)selectRows:(const std::vector<NSInteger> &)rows {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (size_t i = 0; i < _shown.size(); ++i)
        if (std::find(rows.begin(), rows.end(), _shown[i]) != rows.end()) [set addIndex:i];
    [_table selectRowIndexes:set byExtendingSelection:NO];
    if (set.count) [_table scrollRowToVisible:(NSInteger)set.firstIndex];
}

- (void)setRowMenu:(NSMenu *)menu {
    _table.menu = menu;
}

// The model row of the lead selected row, or -1.
- (NSInteger)leadRow {
    NSInteger r = _table.selectedRow;
    return r >= 0 && (size_t)r < _shown.size() ? _shown[(size_t)r] : -1;
}

- (BOOL)gridKeyDown:(NSEvent *)event {
    if (!_spreadsheet) return NO;
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
    if (_activeColumn < 0 || ![self isEditableColumn:_activeColumn]) _activeColumn = [self columnBeside:0];
    NSInteger lead = [self leadRow];
    switch (event.keyCode) {
        case 36:   // Return
        case 76:   // Enter
            if (lead >= 0 && _activeColumn >= 0) [self beginEditingRow:lead column:(size_t)_activeColumn];
            return YES;
        case 48:   // Tab
            self.activeColumn = [self columnBeside:(event.modifierFlags & NSEventModifierFlagShift) ? -1 : 1];
            return YES;
        case 123:  // Left
            self.activeColumn = [self columnBeside:-1];
            return YES;
        case 124:  // Right
            self.activeColumn = [self columnBeside:1];
            return YES;
        case 51:   // Delete
        case 117:  // Forward delete
            if (mods & NSEventModifierFlagCommand) {
                if (self.onDeleteRows) self.onDeleteRows();
            } else if (self.onClearCells) {
                self.onClearCells();
            }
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
        NSString *text = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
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

// While a cell is edited: Tab and Shift-Tab save it and edit the next cell in the
// row, Return saves it and moves down, Esc puts the value back.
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
    [_window makeFirstResponder:_table];
    if (cancel) {
        [self showPendingRows];
        [self refreshVisibleRows];
        return YES;
    }
    const std::vector<std::string> &cells = _rows[(size_t)model];
    std::string now = col < cells.size() ? cells[col] : std::string();
    // A field edit keeps the records in their order, so the model row stays the same.
    if (ADIFStd(text) != now && self.onEditCell) self.onEditCell(model, col, text);
    [self showPendingRows];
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
    NSPoint p = [_table.headerView convertPoint:[_window mouseLocationOutsideOfEventStream] fromView:nil];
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

// ── Text report ─────────────────────────────────────────────────────────────

- (void)setText:(NSString *)text {
    if (!_textView) {
        _textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
        _textView.editable = NO;
        _textView.selectable = YES;
        _textView.richText = NO;
        _textView.font = [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize - 1 weight:NSFontWeightRegular];
        _textView.textContainerInset = NSMakeSize(6, 6);
        _textView.verticallyResizable = YES;
        _textView.horizontallyResizable = NO;
        _textView.autoresizingMask = NSViewWidthSizable;
        _textView.textContainer.widthTracksTextView = YES;
    }
    _scroll.documentView = _textView;
    _textView.string = text ?: @"";
    _textView.textColor = NSColor.textColor;
}

- (NSString *)text {
    return _textView.string ?: @"";
}

- (void)setDocumentView:(NSView *)view {
    view.frame = NSMakeRect(0, 0, NSWidth(_scroll.contentView.bounds), NSHeight(view.frame));
    view.autoresizingMask = NSViewWidthSizable;
    _scroll.documentView = view;
}

- (void)show {
    [_window makeKeyAndOrderFront:nil];
}

- (void)closePressed:(id)sender {
    if (NSWindow *parent = _window.sheetParent) [parent endSheet:_window];  // shown on a sheet (TQSL Certificate)
    else [_window performClose:nil];
}

- (void)windowWillClose:(NSNotification *)notification {
    if (self.onClose) self.onClose();
}

@end
