// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Import CSV: QSOs from a spreadsheet's CSV file, previewed in its task window, then added to the log in one undo step
// (logtools::cmdImportCsv: see LogTools.h). The file is read by adif::importCsv (src/core/adif_formats.h).
//
// Identifiers: import.csv.window (its frame is kept under it).
#import "Tools/LogTools.h"
#import "Tools/Families.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#include "adif_formats.h"
#include "adif_tools.h"

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSTextField *from = nil;
    NSButton *sort = nil, *add = nil;
    std::string path;
    adif::CsvImport data;
    intptr_t buffer = 0;
} csvIn;

// The file chosen, read again: its rows in the table (orange where the validator will mark them) and the columns used.
static void csvPlan() {
    if (!csvIn.w) return;
    csvIn.add.enabled = NO;
    csvIn.add.title = T(@"Add QSOs");
    [csvIn.w.pane setTarget:logLine()];
    csvIn.from.stringValue = csvIn.path.empty() ? T(@"(choose a CSV file)") : tilde(csvIn.path);
    [csvIn.w.pane.table setRows:kNoRows severities:kNoSev];
    if (csvIn.path.empty()) {
        [csvIn.w.pane setStatus:@"Choose a CSV file whose first row names the columns: ADIF field names, or names such as "
                                @"Callsign, Date, UTC, Frequency, Mode, RST Sent, RST Rcvd, Grid, Park, Notes."
                       severity:-1];
        return;
    }
    std::string text, error;
    if (!readFile(csvIn.path, kMaxLogBytes, &text, &error)) {
        [csvIn.w.pane setStatus:ADIFString(trf("Could not read it: {why}.", {{"why", error}})) severity:2];
        return;
    }
    csvIn.data = adif::importCsv(text);
    csvIn.buffer = buffer();
    std::vector<std::vector<std::string>> rows;
    std::vector<int> sev;
    for (const auto &rec : csvIn.data.records) {
        adif::Record r;
        r.fields = rec;
        bool ok = !r.get("CALL").empty() && adif::parseAdifDate(r.get("QSO_DATE"), nullptr) &&
                  adif::parseAdifTime(r.get("TIME_ON"), nullptr) && !adif::effectiveBand(r).empty() && !adif::effectiveMode(r).empty();
        rows.push_back({r.get("CALL"), adif::displayDate(r.get("QSO_DATE")), adif::displayTime(r.get("TIME_ON")),
                        adif::effectiveBand(r), adif::effectiveMode(r), std::to_string(r.fields.size())});
        sev.push_back(ok ? -1 : 1);
    }
    [csvIn.w.pane.table setRows:rows severities:sev];
    std::string used, left;
    for (const auto &c : csvIn.data.columns)
        if (c.second.empty()) left += (left.empty() ? "" : ", ") + c.first;
        else used += (used.empty() ? "" : ", ") + c.first + " \u2192 " + c.second;
    std::string st = trf("{rows}. Columns: {columns}.", {{"rows", plural(csvIn.data.records.size(), "row")},
                                                         {"columns", used.empty() ? tr("none recognised") : used}});
    if (!left.empty()) st += " " + trf("Left out: {columns}.", {{"columns", left}});
    for (size_t i = 0; i < csvIn.data.notes.size() && i < 3; ++i) st += " " + csvIn.data.notes[i] + ".";
    if (csvIn.data.notes.size() > 3) st += " " + trf("And {n} more.", {{"n", std::to_string(csvIn.data.notes.size() - 3)}});
    st += " " + tr("Orange rows lack CALL, a valid date and time, BAND or FREQ, or MODE: the validator will mark them.");
    [csvIn.w.pane setStatus:ADIFString(st) severity:csvIn.data.notes.empty() ? -1 : 1];
    if (!csvIn.data.records.empty()) {
        csvIn.add.enabled = YES;
        csvIn.add.title = TP(T(@"Add {n} QSO"), T(@"Add {n} QSOs"), (long long)csvIn.data.records.size());
        [csvIn.w.pane setDefaultButton:csvIn.add];
    }
}

// The rows added at the log's end, in its layout (a new log's header first when it is blank), sorted when asked.
static void csvAdd() {
    try {
        NppHandle h = scintilla();
        if (csvIn.buffer != buffer() || readOnly(h)) {
            [csvIn.w.pane setStatus:@"Switch back to the log you were adding to (and make sure it isn't read-only)." severity:2];
            return;
        }
        adif::LintResult r = lint(h);
        Version v = version(h);
        std::string_view text = adifhost::text(h);
        bool blank = text.find_first_not_of(" \t\r\n") == std::string_view::npos;
        std::string problem = structureProblem(r);
        if (!blank && !problem.empty()) {
            [csvIn.w.pane setStatus:ADIFString(trf("This log: {problem}", {{"problem", problem}})) severity:2];
            return;
        }
        std::string eolText = eol(h);
        adif::Layout layout = blank ? adif::Layout::RecordPerLine : adif::recordLayout(text, r.model);
        std::string records;
        for (const auto &rec : csvIn.data.records) {
            if (!records.empty() && layout == adif::Layout::FieldPerLine) records += eolText;
            records += adif::buildRecord(rec, layout, eolText, lengthUnit(), utf8(h)).text;
        }
        std::string merged;
        size_t start = 0;
        if (blank) merged = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), eolText) + records;
        else merged = adif::applyTextEdits(text, {adif::appendRecord(text, r.model, records, eolText, &start)});
        std::string note;
        if (csvIn.sort.state == NSControlStateValueOn) {
            adif::LintResult rm = lintText(merged);
            if (structureProblem(rm).empty()) {
                bool changed = false;
                merged = adif::sortedByTime(merged, rm.model, eolText, &changed);
                if (changed) note = "sorted";
            }
        }
        size_t n = csvIn.data.records.size();
        // The list is the CSV's rows, appended to the log as it is, in this turn: never stale.
        if (!adifhost::apply(h, v, {adif::TextEdit{0, text.size(), merged}})) return;
        csvIn.add.enabled = NO;
        [csvIn.w.pane.table setRows:kNoRows severities:kNoSev];
        [csvIn.w.pane setStatus:ADIFString(trf(note.empty() ? "Added {qsos} from {file} (one undo step)."
                                                            : "Added {qsos} from {file} and sorted by date and time (one undo step).",
                                               {{"qsos", plural(n, "QSO")}, {"file", fileName(csvIn.path)}}))
                       severity:-1];
    } catch (...) {
        [csvIn.w.pane setStatus:@"Something went wrong adding the QSOs." severity:2];
    }
}

}  // namespace logtools::internal

namespace logtools {

void cmdImportCsv() {
    if (!csvIn.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Import CSV" identifier:@"import.csv.window"
                                                             size:NSMakeSize(860, 520) headline:NO];
        csvIn.w = w;
        [w.pane addOptionRow:@[ ADIFLabel(@"Import from:"), families::popup(families::kImport, families::kImportCsv) ]];
        csvIn.from = ADIFLabel(@"");
        csvIn.from.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [csvIn.from.widthAnchor constraintLessThanOrEqualToConstant:480].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
        ADIFOnAction(choose, ^{
            chooseOpen(csvIn.w.window, @"Choose the CSV file to add from", false, @[ @"csv", @"txt", @"tsv" ], ^(const std::string &p) {
                if (p.empty()) return;
                csvIn.path = p;
                csvPlan();
            });
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"From:"), csvIn.from, choose ]];
        csvIn.sort = ADIFCheckbox(@"Sort by date and time afterwards", YES);
        [w.pane addOptionRow:@[ csvIn.sort ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"call", "Call", 90}, {"date", "Date", 84}, {"time", "Time", 64},
                                                                {"band", "Band", 50}, {"mode", "Mode", 60}, {"fields", "Fields", 50}}
            checkboxes:NO
              sortable:NO];
        csvIn.add = [w.pane addButton:@"Add QSOs" trailing:YES action:^{ csvAdd(); }];
    }
    csvPlan();
    [csvIn.w show];
}

}  // namespace logtools
