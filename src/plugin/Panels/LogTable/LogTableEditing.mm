// The Log Table's editing, as in a spreadsheet: cells, copy and paste, fill down, rows and fields.
#import "Foundation/L10n.h"
#import "Panels/LogTable/LogTable.h"
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/PluginHost.h"
#import "UI/Presenting.h"
#import "Foundation/Strings.h"
#include "adif_formats.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <set>

using namespace adifhost;
using namespace logtable::internal;

namespace logtable::internal {

// The log the table shows, ready for an edit; otherwise a message in the table and false.
static bool tableEditable(NppHandle h, const adif::LintResult &r) {
    if (table.buffer != buffer() || readOnly(h)) {
        [table.w setStatus:@"Switch back to the log the table shows (and make sure it isn't read-only)." severity:2];
        return false;
    }
    if (r.structuralErrors) {
        [table.w setStatus:@"The log has structural problems (run Fix Lengths, then fix the errors marked in red); nothing "
                           @"was changed."
                  severity:2];
        return false;
    }
    return true;
}

// The selected rows (model rows) in the order shown.
static std::vector<NSInteger> tableSelection() {
    std::vector<NSInteger> sel = [table.w.table selectedRows], out;
    for (NSInteger row : [table.w.table shownRows])
        if (std::find(sel.begin(), sel.end(), row) != sel.end()) out.push_back(row);
    return out;
}

// A field name as typed or pasted: trimmed, upper case.
static std::string upperName(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    std::string out(b == std::string_view::npos ? std::string_view() : s.substr(b, e - b + 1));
    for (char &c : out) c = (char)std::toupper((unsigned char)c);
    return out;
}

// The field of a table column (0 is "#"), or "".
std::string tableField(NSInteger column) {
    return column >= 1 && (size_t)column <= table.columns.size() ? table.columns[(size_t)column - 1] : std::string();
}

// Apply cell changes, record removals and new records as one undo step. An
// uploaded QSO whose data changes becomes M. Then the table is redrawn at once.
static bool tableChange(const std::vector<adif::CellChange> &changes, const std::vector<int> &removeGroups,
                        const std::vector<std::vector<std::pair<std::string, std::string>>> &newRecords) {
    NppHandle h = scintilla();
    adif::LintResult r = lint(h);  // a copy: the edit changes the document
    if (!tableEditable(h, r)) return false;
    std::string text(adifhost::text(h));
    std::vector<adif::TextEdit> edits = adif::cellEdits(text, r.model, changes, lengthUnit(), utf8(h));
    std::vector<int> changedData;
    for (const adif::CellChange &c : changes)
        if (!adif::isTrackingField(c.field)) changedData.push_back(c.group);
    edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, lengthUnit(), utf8(h)));
    for (const adif::TextEdit &e : adif::removeRecordsEdits(text, r.model, removeGroups)) edits.push_back(e);
    std::sort(edits.begin(), edits.end(), [](const adif::TextEdit &x, const adif::TextEdit &y) { return x.start < y.start; });
    std::string eolText = eol(h);
    if (!newRecords.empty()) {
        bool blank = text.find_first_not_of(" \t\r\n") == std::string::npos;
        adif::Layout layout = blank ? adif::Layout::RecordPerLine : adif::recordLayout(text, r.model);
        std::string records;
        for (const auto &fields : newRecords) {
            if (fields.empty()) continue;
            if (!records.empty() && layout == adif::Layout::FieldPerLine) records += eolText;
            records += adif::buildRecord(fields, layout, eolText, lengthUnit(), utf8(h)).text;
        }
        if (blank) {
            edits.assign(1, adif::TextEdit{0, text.size(),
                                           adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), eolText) + records});
        } else if (!records.empty()) {
            size_t start = 0;
            edits.push_back(adif::appendRecord(text, r.model, records, eolText, &start));
        }
    }
    if (edits.empty()) return false;
    adifhost::apply(h, edits);
    tableRefresh();
    return true;
}

// The table's record `row` in the log as it is now (the table follows the log a moment after it changes): its place among
// `now`, the log's records, found by its key once the log has changed (adif::rowFollowed); -1 when it went or can't be told.
static NSInteger recordNow(NSInteger row, const std::vector<adif::Record> &now) {
    if (row < 0 || (size_t)row >= table.recs.size()) return -1;
    bool same = std::equal(now.begin(), now.end(), table.recs.begin(), table.recs.end(),
                           [](const adif::Record &a, const adif::Record &b) { return a.fields == b.fields; });
    return same ? row : adif::rowFollowed(adif::recordKeys(table.recs), row, adif::recordKeys(now));
}

// An edit written nowhere: the status line says so, and VoiceOver, with the value typed, to type again.
static void tableNotWritten(NSString *text) {
    NSString *said = ADIFString(trf("Not written: the table changed while you typed “{value}”. Find its record and type it again.",
                                    {{"value", ADIFStd(text)}}));
    [table.w setStatus:said severity:2];
    if (NSWindow *window = table.w.table.view.window)
        NSAccessibilityPostNotificationWithUserInfo(window, NSAccessibilityAnnouncementRequestedNotification,
                                                    @{NSAccessibilityAnnouncementKey : said, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

// A value edited in the Log Table: written with its length (an empty value removes the field), as
// one undo step; an uploaded QSO becomes M (modified since upload). Only into the record edited: when it
// went while the value was typed, or can't be told from another, nothing is written, and the status line
// says so. Returns the record's row once written (the table then shows the log as it is), or -1.
NSInteger tableEdit(NSInteger row, size_t column, NSString *text) {
    try {
        if (row < 0) {
            tableNotWritten(text);
            return -1;
        }
        std::string field = tableField((NSInteger)column);
        if (field.empty()) return row;
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        if (!tableEditable(h, r)) return row;
        std::vector<adif::Record> now = adif::records(adifhost::text(h), r.model);
        NSInteger at = recordNow(row, now);
        if (at < 0) {
            tableNotWritten(text);
            return -1;
        }
        std::string value = adif::cellValue(field, ADIFStd(text));  // shown as 2026-10-06 and 22:30
        int number = now[(size_t)at].number;
        if (!tableChange({{now[(size_t)at].group, field, value}}, {}, {})) return row;
        [table.w setStatus:ADIFString(value.empty() ? trf("Record {n}: {field} removed (one undo step).", {{"n", std::to_string(number)}, {"field", field}})
                                                    : trf("Record {n}: {field} set to {value} (one undo step).",
                                                          {{"n", std::to_string(number)}, {"field", field}, {"value", value}}))
                  severity:-1];
        return at;
    } catch (...) {
        return -1;
    }
}

void tableCopy() {
    std::vector<NSInteger> rows = tableSelection();
    if (rows.empty()) {
        [table.w setStatus:@"Select the rows to copy." severity:1];
        return;
    }
    std::vector<size_t> cols;
    for (size_t c : [table.w.table columnOrder])
        if (c >= 1 && c <= table.columns.size()) cols.push_back(c);
    std::vector<std::vector<std::string>> out(1);
    for (size_t c : cols) out[0].push_back(table.columns[c - 1]);
    for (NSInteger row : rows) {
        std::vector<std::string> line;
        for (size_t c : cols) line.push_back((size_t)row < table.cells.size() && c < table.cells[(size_t)row].size() ? table.cells[(size_t)row][c] : "");
        out.push_back(line);
    }
    NSString *tsv = ADIFString(adif::toTsv(out));
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:tsv forType:NSPasteboardTypeString];
    [NSPasteboard.generalPasteboard setString:tsv forType:@"public.utf8-tab-separated-values-text"];
    [table.w setStatus:ADIFString(trf("Copied {rows} of {columns}, with a heading row of field names: paste into Numbers or Excel, or back "
                                      "into this table.",
                                      {{"rows", plural(rows.size(), "row")}, {"columns", plural(cols.size(), "column")}}))
              severity:-1];
}

// Rows of cells from pasted text: tab-separated (quotes as a spreadsheet writes them), or one cell per line.
static std::vector<std::vector<std::string>> pastedCells(const std::string &text) {
    std::vector<std::vector<std::string>> rows;
    if (text.find('\t') != std::string::npos) {
        rows = adif::parseCsv(text);
    } else {
        std::string line;
        for (size_t i = 0; i <= text.size(); ++i) {
            if (i == text.size() || text[i] == '\n') {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                rows.push_back({line});
                line.clear();
            } else {
                line.push_back(text[i]);
            }
        }
    }
    while (!rows.empty()) {  // no trailing empty rows
        bool empty = true;
        for (const std::string &c : rows.back()) empty &= c.find_first_not_of(" \t") == std::string::npos;
        if (!empty) break;
        rows.pop_back();
    }
    return rows;
}

void tablePaste(NSString *pasted) {
    try {
        std::vector<std::vector<std::string>> rows = pastedCells(ADIFStd(pasted));
        if (rows.empty()) {
            [table.w setStatus:@"Nothing to paste." severity:1];
            return;
        }
        // A heading row of field names (as Copy writes it) places each column by name.
        bool header = rows.size() > 1;
        size_t named = 0;
        for (const std::string &c : rows[0]) {
            std::string f = upperName(c);
            if (f.empty()) continue;
            bool known = adif::findField(f) || std::find(table.all.begin(), table.all.end(), f) != table.all.end() ||
                         f.rfind("APP_", 0) == 0;
            header &= known;
            named += known;
        }
        header &= named > 0;
        std::vector<std::string> fields;
        if (header) {
            for (const std::string &c : rows[0]) fields.push_back(upperName(c));
            rows.erase(rows.begin());
        } else {  // else column by column from the active cell, as shown
            std::vector<size_t> order = [table.w.table columnOrder];
            auto it = std::find(order.begin(), order.end(), (size_t)std::max<NSInteger>(table.w.table.activeColumn, 1));
            for (; it != order.end(); ++it)
                if (*it >= 1 && *it <= table.columns.size()) fields.push_back(table.columns[*it - 1]);
        }
        if (fields.empty()) {
            [table.w setStatus:@"Click the cell to paste into first." severity:1];
            return;
        }
        // From the first selected row down; rows past the end of the log become new QSOs.
        std::vector<NSInteger> shown = [table.w.table shownRows], sel = tableSelection();
        size_t anchor = shown.size();
        if (!sel.empty()) anchor = (size_t)(std::find(shown.begin(), shown.end(), sel.front()) - shown.begin());
        std::vector<adif::CellChange> changes;
        std::vector<std::vector<std::pair<std::string, std::string>>> added;
        size_t updated = 0, ignored = 0;
        for (size_t i = 0; i < rows.size(); ++i) {
            const std::vector<std::string> &cells = rows[i];
            if (cells.size() > fields.size()) ignored = std::max(ignored, cells.size() - fields.size());
            size_t at = anchor + i;
            if (at < shown.size()) {
                int group = table.recs[(size_t)shown[at]].group;
                for (size_t j = 0; j < cells.size() && j < fields.size(); ++j)
                    if (!fields[j].empty()) changes.push_back({group, fields[j], adif::cellValue(fields[j], cells[j])});
                ++updated;
            } else {
                std::vector<std::pair<std::string, std::string>> rec;
                for (size_t j = 0; j < cells.size() && j < fields.size(); ++j) {
                    std::string v = fields[j].empty() ? "" : adif::cellValue(fields[j], cells[j]);
                    if (!v.empty()) rec.emplace_back(fields[j], v);
                }
                if (!rec.empty()) added.push_back(rec);
            }
        }
        if (!tableChange(changes, {}, added) && changes.empty() && added.empty()) return;
        std::string st = added.empty() ? trf("Pasted {rows}: {records} changed (one undo step).",
                                             {{"rows", plural(rows.size(), "row")}, {"records", plural(updated, "record")}})
                                       : trf("Pasted {rows}: {records} changed, {added} (one undo step).",
                                             {{"rows", plural(rows.size(), "row")}, {"records", plural(updated, "record")},
                                              {"added", plural(added.size(), "new record")}});
        if (ignored) st += " " + trf("{columns} past the last one left out.", {{"columns", plural(ignored, "column")}});
        [table.w setStatus:ADIFString(st) severity:ignored ? 1 : -1];
    } catch (...) {
        [table.w setStatus:@"Something went wrong pasting." severity:2];
    }
}

void tableFillDown() {
    std::vector<NSInteger> rows = tableSelection();
    std::string field = tableField(table.w.table.activeColumn);
    if (rows.size() < 2 || field.empty()) {
        [table.w setStatus:@"Select two or more rows and click the column: the first row's value is copied down to the others."
                  severity:1];
        return;
    }
    const std::vector<std::string> &first = table.cells[(size_t)rows[0]];
    std::string value = adif::cellValue(field, (size_t)table.w.table.activeColumn < first.size() ? first[(size_t)table.w.table.activeColumn] : "");
    std::vector<adif::CellChange> changes;
    for (size_t i = 1; i < rows.size(); ++i) changes.push_back({table.recs[(size_t)rows[i]].group, field, value});
    if (tableChange(changes, {}, {}))
        [table.w setStatus:ADIFString(value.empty() ? trf("Filled {field} (empty) down {records} (one undo step).",
                                                          {{"field", field}, {"records", plural(rows.size() - 1, "record")}})
                                                    : trf("Filled {field} = {value} down {records} (one undo step).",
                                                          {{"field", field}, {"value", value}, {"records", plural(rows.size() - 1, "record")}}))
                  severity:-1];
}

void tableClearCells() {
    std::vector<NSInteger> rows = tableSelection();
    std::string field = tableField(table.w.table.activeColumn);
    if (rows.empty() || field.empty()) {
        [table.w setStatus:@"Click a cell to clear (or select rows and click a column)." severity:1];
        return;
    }
    std::vector<adif::CellChange> changes;
    for (NSInteger row : rows) changes.push_back({table.recs[(size_t)row].group, field, ""});
    if (tableChange(changes, {}, {}))
        [table.w setStatus:ADIFString(trf("Removed {field} from {records} (one undo step).", {{"field", field}, {"records", plural(rows.size(), "record")}}))
                  severity:-1];
}

void tableDeleteRows() {
    std::vector<NSInteger> rows = tableSelection();
    if (rows.empty()) {
        [table.w setStatus:@"Select the rows to delete." severity:1];
        return;
    }
    std::vector<int> groups;
    for (NSInteger row : rows) groups.push_back(table.recs[(size_t)row].group);
    if (tableChange({}, groups, {}))
        [table.w setStatus:ADIFString(trf("Deleted {records} (one undo step: Command-Z brings them back).", {{"records", plural(rows.size(), "record")}}))
                  severity:-1];
}

// New File...: a new log (its header only), saved where you choose and opened in Nextpad++; the
// table then shows it, as it shows whichever log is active. Open File...: a log already made.
void tableNewFile() {
    std::string path = ui::chooseSave(ADIFString("log-" + utcNow("%Y-%m-%d") + ".adi"), @[ @"adi" ]);
    if (path.empty()) return;
    std::string header = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), "\n");
    NSError *error = nil;
    if (![[NSData dataWithBytes:header.data() length:header.size()] writeToFile:ADIFString(path) options:NSDataWritingAtomic error:&error]) {
        [table.w setStatus:TF(@"Could not create the log: {why}", @{@"why" : error.localizedDescription ?: @"?"}) severity:2];
        return;
    }
    if (!openFile(path, false)) [table.w setStatus:T(@"Nextpad++ did not open the new log. Open it from the folder.") severity:2];
}

void tableOpenFile() {
    std::string path = ui::chooseOpen(@"Choose a log to open.", false);
    if (!path.empty() && !openFile(path, false)) [table.w setStatus:T(@"Nextpad++ did not open the log.") severity:2];
}

// A new QSO at the end: today's UTC date and time and the station's fields from
// the last record (as New QSO carries them over); then its CALL cell is edited.
void tableAddRow() {
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::vector<std::pair<std::string, std::string>> fields;
        for (const adif::QsoField &q : adif::newQsoTemplate(adifhost::text(h), r.model, utcNow("%Y%m%d"), utcNow("%H%M%S")))
            if (!q.value.empty()) fields.emplace_back(q.name, q.value);
        if (fields.empty()) return;
        if (!tableChange({}, {}, {fields})) return;
        NSInteger last = (NSInteger)table.recs.size() - 1;
        auto call = std::find(table.columns.begin(), table.columns.end(), "CALL");
        [table.w setStatus:@"Added a QSO at the end with today's UTC date and time and your station's fields: type its CALL."
                  severity:-1];
        if (last >= 0 && call != table.columns.end())
            [table.w.table beginEditingRow:last column:(size_t)(call - table.columns.begin()) + 1];
    } catch (...) {
    }
}

void tableShowAddField() {
    if (!table.addRow) return;
    NSMutableArray *names = [NSMutableArray array];
    try {
        NppHandle h = scintilla();
        for (const std::string &f : adif::fieldNameChoices(lint(h).model, false))
            if (std::find(table.columns.begin(), table.columns.end(), f) == table.columns.end()) [names addObject:ADIFString(f)];
    } catch (...) {
    }
    [table.addName removeAllItems];
    [table.addName addItemsWithObjectValues:names];
    table.addName.stringValue = @"";
    table.addRow.hidden = NO;
    if (table.host) [table.host makeFirstResponder:table.addName];  // in the window its content is in now: docked, the console's
    else [table.window makeFirstResponder:table.addName];
}

void tableAddField() {
    std::string f = upperName(ADIFStd(table.addName.stringValue));
    while (!f.empty() && f.back() == ' ') f.pop_back();
    const adif::FieldDef *d = adif::findField(f);
    if (f.empty() || (!(d && !d->header) && f.rfind("APP_", 0) != 0 &&
                      std::find(table.all.begin(), table.all.end(), f) == table.all.end())) {
        [table.w setStatus:ADIFString(f.empty() ? tr("Type an ADIF field to add.")
                                                : trf("{field} is not a QSO field: choose an ADIF field to add.", {{"field", f}}))
                  severity:2];
        return;
    }
    if (std::find(table.extra.begin(), table.extra.end(), f) == table.extra.end()) table.extra.push_back(f);
    std::set<std::string> hid = tableHidden();
    if (hid.erase(f)) {
        std::string list;
        for (const std::string &x : hid) list += (list.empty() ? "" : ",") + x;
        setSetting("tableHidden", list);
    }
    table.addRow.hidden = YES;
    tableRefresh();
    auto it = std::find(table.columns.begin(), table.columns.end(), f);
    if (it != table.columns.end()) table.w.table.activeColumn = (NSInteger)(it - table.columns.begin()) + 1;
    if (table.host) [table.host makeFirstResponder:nil];
    else [table.window makeFirstResponder:nil];
    [table.w setStatus:ADIFString(trf("Added the column {field}: select a row and type its value (or paste a column of values).", {{"field", f}}))
              severity:-1];
}

// Remove a column's field from every record (one undo step).
void tableRemoveField(NSInteger column) {
    std::string field = tableField(column >= 1 ? column : table.w.table.activeColumn);
    if (field.empty()) {
        [table.w setStatus:@"Right-click the heading of the column to remove." severity:1];
        return;
    }
    std::vector<adif::CellChange> changes;
    for (const adif::Record &rec : table.recs)
        if (rec.has(field)) changes.push_back({rec.group, field, ""});
    table.extra.erase(std::remove(table.extra.begin(), table.extra.end(), field), table.extra.end());
    if (changes.empty()) {
        tableRefresh();
        [table.w setStatus:ADIFString(trf("No record has {field}.", {{"field", field}})) severity:-1];
        return;
    }
    if (tableChange(changes, {}, {}))
        [table.w setStatus:ADIFString(trf("Removed {field} from {records} (one undo step).", {{"field", field}, {"records", plural(changes.size(), "record")}}))
                  severity:-1];
}

}  // namespace logtable::internal

namespace logtable {

// Groups (DocModel indices) of the rows selected in the Log Table, when it shows the active log.
bool selection(std::vector<int> *groups) {
    if (!tableVisible() || table.buffer != buffer()) return false;
    for (NSInteger row : [table.w.table selectedRows])
        if ((size_t)row < table.recs.size()) groups->push_back(table.recs[(size_t)row].group);
    return !groups->empty();
}

}  // namespace logtable
