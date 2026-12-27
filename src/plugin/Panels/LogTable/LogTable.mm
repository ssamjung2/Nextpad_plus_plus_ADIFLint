// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table panel: see LogTable.h. Its parts: the table filled from the active log (its columns, the headings' menu, its
// summary and status line), Organize Log opened from it, and the calls LogTable.h declares, open() making the panel. Its editing is
// in LogTableEditing.mm; what the two share, in LogTableInternal.h.
#import "Panels/LogTable/LogTable.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Services/ChosenQso.h"
#import "Services/LotwUsers.h"
#import "Panels/LogTable/LogTableInternal.h"
#import "UI/Pills.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "UI/ToolPane.h"
#import "UI/Controls.h"
#import "Windowing/Panels.h"
#import "UI/RecordsTable.h"
#import "Windowing/Console.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#include "adif_layout.h"
#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>
#include <set>

using namespace adifhost;
using namespace logtable::internal;

#pragma mark - The table, filled from the log

namespace logtable::internal {

Table table;

// The LoTW column: asked for in the headings' menu, and only while LoTW users is installed (Settings → Reference Data).
static bool tableLotwWanted() { return ADIFLotwUsersOn() && settings::tableLotw.get(); }

std::set<std::string> tableHidden() {
    std::set<std::string> out;
    std::string list = settings::tableHidden.get(), item;
    for (size_t i = 0; i <= list.size(); ++i) {
        if (i == list.size() || list[i] == ',') {
            if (!item.empty()) out.insert(item);
            item.clear();
        } else {
            item.push_back(list[i]);
        }
    }
    return out;
}

static bool isDateField(const std::string &f) {
    const adif::FieldDef *d = adif::findField(f);
    return d && d->type == adif::DataType::Date;
}

static bool isTimeField(const std::string &f) {
    const adif::FieldDef *d = adif::findField(f);
    return d && d->type == adif::DataType::Time;
}

bool tableVisible() { return table.host.shown; }

// Its summary: how many records, or how many of them the search shows; in the one window's status bar ("Log: 257 QSOs"), else
// its status line. In the Logbook (and the table's own window), the log's numbers too: "257 QSOs · 2 shown · 1 chosen · 98
// entities · … · 2019–2026 · 64 KB" (the status bar's text before it names the log).
void tableUpdateCount() {
    if (!table.w) return;
    const size_t shown = [table.w.table shownRows].size(), all = table.recs.size();
    const std::string numbers = logNumbers();
    if (!numbers.empty()) {
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:TP(@"{n} QSO", @"{n} QSOs", (long long)all)];
        if (shown != all) [parts addObject:TP(@"{n} shown", @"{n} shown", (long long)shown)];
        if (const size_t chosen = [table.w.table selectedRows].size())
            [parts addObject:TP(@"{n} chosen", @"{n} chosen", (long long)chosen)];
        [parts addObject:ADIFString(numbers)];
        NSString *line = [parts componentsJoinedByString:@" · "];
        [table.w setSummary:line full:line severity:-1];
        return;
    }
    NSString *full = shown == all ? ADIFString(plural(all, "record"))
                                  : [NSString stringWithFormat:T(@"%zu of %@"), shown, ADIFString(plural(all, "record"))];
    NSString *brief = shown == all ? TP(@"Log: {n} QSO", @"Log: {n} QSOs", (long long)all)
                                   : TF(@"Log: {shown} of {all} shown", @{@"shown" : @(shown), @"all" : @(all)});
    [table.w setSummary:brief full:full severity:-1];
}

void tableRefresh() {
    if (!table.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        [table.w setTarget:@""];
        console::setStatus(ADIFStd(logLine()));
        std::vector<adif::Record> recs = adif::records(text, r.model);
        tableRowMenuFollows(recs, table.buffer == buffer());
        table.buffer = buffer();
        table.recs = std::move(recs);
        table.all = adif::tableColumns(table.recs);
        for (const std::string &f : table.extra)  // added columns, still empty
            if (std::find(table.all.begin(), table.all.end(), f) == table.all.end()) table.all.push_back(f);
        std::set<std::string> hidden = tableHidden();
        std::vector<std::string> cols;
        for (const std::string &c : table.all)
            if (!hidden.count(c)) cols.push_back(c);
        bool lotw = tableLotwWanted();
        if (cols != table.columns || lotw != table.lotwShown || !tableVisible()) {  // not shown (opening): afresh; its host asked
            table.columns = cols;
            table.lotwShown = lotw;
            std::vector<ADIFRecordsColumn> tc{{"#", "#", 44}};
            for (const std::string &c : cols) {
                CGFloat w = c == "QSO_DATE" ? 76 : c == "TIME_ON" || c == "TIME_OFF" ? 58 : c == "CALL" ? 84 : c == "BAND" ? 48
                          : c == "MODE" || c == "SUBMODE" ? 56 : c == "FREQ" ? 68 : c.rfind("RST_", 0) == 0 ? 52 : 96;
                tc.push_back({c, c, w});
            }
            if (lotw) tc.push_back({"lotw", "LoTW", 84});  // not a field: read only, left out of copy, export and Organize
            [table.w.table setColumns:tc checkboxes:NO sortable:YES];
            std::vector<size_t> editable;
            for (size_t i = 1; i <= cols.size(); ++i) editable.push_back(i);
            [table.w.table setEditableColumns:editable];
            // The remembered sort: "FIELD:a" or "FIELD:d".
            std::string sort = settings::tableSort.get();
            size_t colon = sort.find(':');
            if (colon != std::string::npos) {
                std::string field = sort.substr(0, colon);
                auto it = std::find(cols.begin(), cols.end(), field);
                NSInteger col = field == "#" ? 0 : it == cols.end() ? -1 : (NSInteger)(it - cols.begin()) + 1;
                if (col >= 0) [table.w.table setSortColumn:col ascending:sort.substr(colon + 1) != "d"];
            }
        }
        // The headings' menu lists every field; ticked ones are shown.
        [table.menu removeAllItems];
        for (const std::string &c : table.all) {
            NSMenuItem *item = [table.menu addItemWithTitle:ADIFString(c) action:nil keyEquivalent:@""];
            item.state = hidden.count(c) ? NSControlStateValueOff : NSControlStateValueOn;
            ADIFBlockMenuItem(item, ^{
                std::set<std::string> hid = tableHidden();
                if (hid.count(c)) hid.erase(c);
                else if (hid.size() + 1 < table.all.size()) hid.insert(c);  // keep at least one column
                std::string list;
                for (const std::string &x : hid) list += (list.empty() ? "" : ",") + x;
                settings::tableHidden.set(list);
                tableRefresh();
            });
        }
        if (ADIFLotwUsersOn()) {
            NSMenuItem *item = [table.menu addItemWithTitle:T(@"LoTW (last upload)") action:nil keyEquivalent:@""];
            item.state = table.lotwShown ? NSControlStateValueOn : NSControlStateValueOff;
            ADIFBlockMenuItem(item, ^{
                settings::tableLotw.set(!tableLotwWanted());
                tableRefresh();
            });
        }
        [table.menu addItem:NSMenuItem.separatorItem];
        ADIFBlockMenuItem([table.menu addItemWithTitle:T(@"Add Field…") action:nil keyEquivalent:@""], ^{ tableShowAddField(); });
        table.removeItem = [table.menu addItemWithTitle:tableRemoveTitle("") action:nil keyEquivalent:@""];
        ADIFBlockMenuItem(table.removeItem, ^{ tableRemoveField(table.menuField); });
        std::vector<std::vector<std::string>> rows;
        table.starts.clear();
        rows.reserve(table.recs.size());
        for (const adif::Record &rec : table.recs) {
            std::vector<std::string> row{std::to_string(rec.number)};
            for (const std::string &c : table.columns) {
                const std::string &v = rec.get(c);
                row.push_back(isDateField(c) ? adif::displayDate(v) : isTimeField(c) ? adif::displayTime(v) : v);
            }
            if (table.lotwShown) row.push_back(ADIFLotwLastUpload(rec.get("CALL")));
            rows.push_back(std::move(row));
            table.starts.push_back(adif::groupStart(r.model, r.model.groups[(size_t)rec.group]));
        }
        table.cells = rows;
        // Keys keep the selection on the same record when others are added, removed or reordered.
        [table.w.table setAllowedRowsForNextRows:filterRowsFor(text, r)];  // the filter bar's, applied with the rows
        [table.w.table setRows:rows severities:ui::kNoSev keys:adif::recordKeys(table.recs) ticks:ui::kNoTicks keepTicks:NO];
        table.w.filtersOn = table.filter.count();
        if (!hasRecords(r))
            [table.w setStatus:@"No records. Open an ADIF log (.adi), or add one with New QSO." severity:-1];
        else if (r.structuralErrors)
            [table.w setStatus:@"The log has structural errors, so some records may be shown wrongly. Fix Field Lengths may help."
                      severity:1];
        else
            [table.w setStatus:@"" severity:-1];  // the summary; the help is in the ⓘ
        tableUpdateCount();
        table.shown = adifhost::version(h);
        followLog();
        panelsFollow(true);
    } catch (...) {
    }
}

// A menu's last item Show Buttons or Hide Buttons, as the buttons are as it opens (after a separator).
static void showButtonsItem(NSMenu *menu) {
    if (!menu) return;
    NSInteger at = -1;
    for (NSInteger i = 0; i < menu.numberOfItems; ++i)
        if ([[menu itemAtIndex:i].identifier isEqualToString:@"pane.buttons"]) at = i;
    if (at >= 0) [menu removeItemAtIndex:at];
    else [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[table.w buttonsMenuItem]];
}

void tableOrganize() {
    std::vector<adif::SortKey> keys;
    std::string sort = settings::tableSort.get();
    size_t colon = sort.find(':');
    if (colon != std::string::npos && sort.substr(0, colon) != "#")
        keys.push_back({sort.substr(0, colon), sort.substr(colon + 1) == "d"});
    std::vector<std::string> fields;
    for (size_t c : [table.w.table columnOrder])
        if (c > 0 && c <= table.columns.size()) fields.push_back(table.columns[c - 1]);
    for (const std::string &f : table.all)
        if (std::find(fields.begin(), fields.end(), f) == fields.end()) fields.push_back(f);
    adifhost::openOrganize(true, keys, fields);
}

void tableExportCsv() {
    std::vector<adif::Record> shown;
    for (NSInteger row : [table.w.table shownRows])
        if ((size_t)row < table.recs.size()) shown.push_back(table.recs[(size_t)row]);
    ADIFToolPane *pane = table.w;
    saveCsv(shown, table.columns, pane.view.window, ^(NSString *text, int severity) { [pane setStatus:text severity:severity]; });
}

}  // namespace logtable::internal

#pragma mark - The calls LogTable.h declares

namespace logtable {

NSWindow *window() { return table.host.window; }

void showRecord(size_t start) {
    if (!tableVisible()) return;
    if (!adifhost::current(scintilla(), table.shown)) tableRefresh();
    for (size_t row = 0; row < table.starts.size(); ++row)
        if (table.starts[row] == start) return [table.w.table selectRow:(NSInteger)row];
}

void open() {
    if (!table.w) {
        // A normal window, not a floating panel: its cells are edited (HIG: no typing in floating panels).
        NSWindow<ADIFWindowHost> *window = windowing::makeHost(adif::layout::kLogTable, windowing::HostKind::Window, NSMakeRect(0, 0, 980, 560),
                                                               NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                                   NSWindowStyleMaskMiniaturizable,
                                                               nil, nil);
        window.tabbingMode = NSWindowTabbingModeDisallowed;
        ADIFToolPane *w = [[ADIFToolPane alloc] initWithSize:NSMakeSize(980, 560) headline:NO];
        table.host = windowing::hostContent(window, w);  // titled by its entry
        w.onClosePressed = ^{ [table.host hide]; };  // in the console, its frame closes
        table.host.closeButton = w.closeButton;
        table.host.initialResponder = w.table.view.documentView;  // the rows, as the Logbook view is chosen
        table.w = w;
        table.search = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        table.search.placeholderString = T(@"Filter: call, park, mode…");
        table.search.sendsSearchStringImmediately = YES;
        [table.search.widthAnchor constraintEqualToConstant:260].active = YES;
        w.helpButton.identifier = @"table.help";
        ((ADIFInfoButton *)w.helpButton).about = T(@"the Log Table");
        [w setHelp:T(@"Click a cell and type, or press Return, to edit it; Tab and Return move on. Command-C and "
                     @"Command-V copy and paste cells (to and from Numbers or Excel), Command-D fills down, Delete "
                     @"clears, Command-Delete deletes rows; right-click for more. Choosing a row shows its QSO in QSO "
                     @"Details and the Static Map; double-click # to edit it in the QSO panel. Click a heading to sort; "
                     @"right-click the headings to choose, add or remove columns.")];
        // The search, then the filter bar (LogFilterBar.mm), the Filters button that hides it (kept), and the ⓘ.
        NSMutableArray<NSView *> *searchRow = [NSMutableArray arrayWithObject:table.search];
        [searchRow addObjectsFromArray:makeFilterBar()];
        [searchRow addObjectsFromArray:@[ w.filtersButton, w.helpButton ]];
        w.filtersButton.controlSize = NSControlSizeSmall;
        w.filtersButton.font = theme::small();
        [w addOptionRow:searchRow];
        w.filterRows = filterBarRows();
        w.filtersShown = !settings::tableFiltersHidden.get();
        w.onFiltersShown = ^(BOOL on) {
            settings::tableFiltersHidden.set(!on);
            filtersShownChanged();
        };
        filterBarPlaced(table.search.superview);
        makePanels();  // the Logbook's Details, Map, Summary and Awards, at the table's right
        ADIFOnAction(table.search, ^{
            [table.w.table setFilter:table.search.stringValue];
            tableUpdateCount();
            panelsFollow();
        });
        w.table.onSelectionChanged = ^{
            // The QSOs chosen, shown in QSO Details and the Static Map (Services/ChosenQso.h); one: the editor's caret on its record.
            std::vector<NSInteger> sel = [table.w.table selectedRows];
            std::vector<adif::Record> chosen;
            for (NSInteger row : sel)
                if (row >= 0 && (size_t)row < table.recs.size()) chosen.push_back(table.recs[(size_t)row]);
            chosenqso::choose(chosen);
            panelsFollow();  // the Map, All Fields
            if (sel.size() != 1 || table.buffer != buffer() || (size_t)sel[0] >= table.starts.size()) return;
            goTo(scintilla(), table.starts[(size_t)sel[0]], false);
        };
        w.table.onActivateRow = ^(NSInteger row) { tableEditInQsoPanel(row); };  // a double-click on #
        w.table.onEditCell = ^NSInteger(NSInteger row, size_t column, NSString *text) { return tableEdit(row, column, text); };
        // A spreadsheet: keyboard editing, copy and paste, fill down, rows and columns.
        w.table.spreadsheet = YES;
        w.table.clickLetsGo = YES;  // a second click on the chosen QSO: none chosen
        w.table.onCopy = ^{ tableCopy(); };
        w.table.onPaste = ^(NSString *text) { tablePaste(text); };
        w.table.onFillDown = ^{ tableFillDown(tableChosen()); };
        w.table.onClearCells = ^{ tableClearCells(tableChosen()); };
        w.table.onDeleteRows = ^{ tableDeleteRows(tableChosen()); };
        w.table.onHeaderMenuOpen = ^(NSInteger column) {
            table.menuField = tableField(column);
            table.removeItem.title = tableRemoveTitle(table.menuField);
            table.removeItem.enabled = !table.menuField.empty();
            showButtonsItem(table.menu);
        };
        w.table.onRowMenuOpen = ^(NSInteger column) {
            tableRowMenuOpens(column);
            showButtonsItem(table.w.table.view.documentView.menu);
        };
        w.table.onRowMenuClose = ^{ table.rowMenu.closed = true; };
        table.addName = ADIFComboBox(@[], 200);
        table.addName.placeholderString = T(@"e.g. RST_SENT");
        NSButton *addOk = [NSButton buttonWithTitle:T(@"Add Column") target:nil action:nil];
        NSButton *addCancel = [NSButton buttonWithTitle:T(@"Cancel") target:nil action:nil];
        ADIFOnAction(addOk, ^{ tableAddField(); });
        ADIFOnAction(addCancel, ^{ table.addRow.hidden = YES; });
        table.addRow = [w addOptionRow:@[ ADIFLabel(@"Add field:"), table.addName, addOk, addCancel ]];
        table.addRow.hidden = YES;
        NSMenu *rowMenu = [[NSMenu alloc] initWithTitle:@"Log Table"];
        rowMenu.autoenablesItems = NO;  // each item follows the rows it opens over (rowItemsFollow); Remove, a field's column
        // Managing QSOs (LogbookRows.mm), then the spreadsheet's cells, then rows and fields added and removed. Command-Delete
        // deletes the rows chosen at once, as in a spreadsheet; the menu's Delete N QSOs… asks first.
        addRowItems(rowMenu);
        [rowMenu addItem:NSMenuItem.separatorItem];
        NSString *back = [NSString stringWithFormat:@"%C", (unichar)NSBackspaceCharacter];
        auto rowItem = [&](NSString *title, NSString *key, NSEventModifierFlags mods, void (^block)(void)) {
            NSMenuItem *item = [rowMenu addItemWithTitle:T(title) action:nil keyEquivalent:key];
            item.keyEquivalentModifierMask = mods;
            ADIFBlockMenuItem(item, block);
            return item;
        };
        rowItem(@"Copy", @"c", NSEventModifierFlagCommand, ^{ tableCopy(); });
        rowItem(@"Paste", @"v", NSEventModifierFlagCommand, ^{
            NSString *text = [clipboard::pasteboard() stringForType:NSPasteboardTypeString];
            if (text) tablePaste(text);
        });
        // What was right-clicked, taken as the menu opened.
        rowItem(@"Fill Down", @"d", NSEventModifierFlagCommand, ^{ tableFillDown(tableMenuChosen()); });
        rowItem(@"Clear Cells", back, 0, ^{ tableClearCells(tableMenuChosen()); });
        [rowMenu addItem:NSMenuItem.separatorItem];
        rowItem(@"Add Row", @"", 0, ^{ tableAddRow(); });
        rowItem(@"Add Field…", @"", 0, ^{ tableShowAddField(); });
        table.rowRemoveItem = rowItem(@"Remove Field from Every Record", @"", 0, ^{
            std::string field = table.rowMenu.open ? table.rowMenu.clicked : std::string();
            table.rowMenu = RowMenu();
            tableRemoveField(field);
        });
        table.rowRemoveItem.enabled = NO;  // until the menu opens over a field's column
        [w.table setRowMenu:rowMenu];
        w.table.onSortChanged = ^(NSInteger column, BOOL ascending) {
            std::string field = column == 0 ? "#" : column > 0 && (size_t)column <= table.columns.size() ? table.columns[(size_t)column - 1] : "";
            settings::tableSort.set(field.empty() ? "" : field + (ascending ? ":a" : ":d"));
        };
        // Bands by frequency, dates and times in time order, numbers by value: the order Sort and Organize writes.
        w.table.compareCells = ^int(size_t column, const std::string &a, const std::string &b) {
            if (column == 0 || column > table.columns.size()) return adif::naturalCompare(a, b);
            return adif::compareFieldValues(table.columns[column - 1], a, b);
        };
        table.menu = [[NSMenu alloc] initWithTitle:@"Columns"];
        table.menu.autoenablesItems = NO;  // the Remove item is enabled for a column's heading only
        [w.table setHeaderMenu:table.menu];
        // Add Row under the table; the other commands in the toolbar's menus (the Logbook view's and its own window's) and, in a
        // console frame, in its ⋯ menu.
        [w addButton:@"Add Row" trailing:NO action:^{ tableAddRow(); }].identifier = @"table.addrow";
        table.host.viewToolbar = ^NSToolbar * { return logbookToolbar(false); };
        const NSRect was = window.frame;
        window.toolbarStyle = NSWindowToolbarStyleUnified;
        window.toolbar = logbookToolbar(true);
        [window setFrame:was display:NO];  // a toolbar may move a window's edge
        // Its button hidden or shown as you left it: Add Row stays in the rows' menu.
        w.buttonsShown = !settings::tableButtonsHidden.get();
        w.onButtonsShown = ^(BOOL on) { settings::tableButtonsHidden.set(!on); };
    }
    table.columns.clear();
    tableRefresh();
    [table.host show];
    ADIFPanelShownChanged();
}

bool shown() { return tableVisible(); }

void toggle() {
    if (!tableVisible()) return open();
    [table.host hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

void documentChanged() {
    if (tableVisible() && !adifhost::current(scintilla(), table.shown)) tableRefresh();
}

void addCommands(NSMenu *menu, bool inFrame) {
    if (!table.w || !inFrame) return;
    addLogbookMenus(menu);
    [menu addItem:[table.w buttonsMenuItem]];
}

}  // namespace logtable
