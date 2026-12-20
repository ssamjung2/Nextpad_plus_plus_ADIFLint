// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Export CSV: the log's records as a CSV file, a column per field, previewed in its task window (logtools::cmdExportCsv),
// and the save it shares with the Log Table's Export CSV... (logtools::saveCsv): see LogTools.h.
//
// Identifiers: export.csv.window (its frame is kept under it).
#import "Tools/LogTools.h"
#import "Tools/Families.h"
#import "Foundation/Files.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "UI/ToolPane.h"
#import "Tools/LogToolsInternal.h"
#include "adif_tools.h"

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSButton *save = nil;
    std::vector<adif::Record> recs;
    std::vector<std::string> columns;
} csvOut;

// The log's records as the CSV will have them: a column per field, the first 200 rows shown.
static void csvOutPlan() {
    if (!csvOut.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        [csvOut.w.pane setTarget:TF(@"Log: {name}", @{@"name" : ADIFString(documentName())})];
        csvOut.recs = adif::records(adifhost::text(h), r.model);
        csvOut.columns = adif::tableColumns(csvOut.recs);
        std::vector<ADIFRecordsColumn> cols;
        for (size_t i = 0; i < csvOut.columns.size(); ++i) cols.push_back({std::to_string(i), csvOut.columns[i], 90});
        [csvOut.w.pane.table setColumns:cols checkboxes:NO sortable:NO];
        std::vector<std::vector<std::string>> rows;
        for (size_t i = 0; i < csvOut.recs.size() && i < 200; ++i) {
            std::vector<std::string> row;
            for (const std::string &c : csvOut.columns) row.push_back(csvOut.recs[i].get(c));
            rows.push_back(std::move(row));
        }
        [csvOut.w.pane.table setRows:rows severities:std::vector<int>()];
        csvOut.save.enabled = !csvOut.recs.empty();
        [csvOut.w.pane setStatus:csvOut.recs.empty()
                                     ? N(@"This document has no ADIF records to export.")
                                     : ADIFString(trf(csvOut.recs.size() > 200
                                                          ? "{records}, {columns} (the first 200 shown): a column per field, for "
                                                            "Numbers or Excel. The Log Table's Export CSV saves its own rows and columns."
                                                          : "{records}, {columns}: a column per field, for Numbers or Excel. The Log "
                                                            "Table's Export CSV saves its own rows and columns.",
                                                      {{"records", plural(csvOut.recs.size(), "record")},
                                                       {"columns", plural(csvOut.columns.size(), "column")}}))
                      severity:-1];
    } catch (...) {
    }
}

void csvOutDocumentChanged() {
    if (csvOut.w && csvOut.w.window.visible) csvOutPlan();
}

}  // namespace logtools::internal

namespace logtools {

void saveCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, NSWindow *window,
             void (^said)(NSString *text, int severity)) {
    try {
        std::string text = adif::toCsv(recs, columns);  // made at the call: the records may change while the save panel is up
        const size_t count = recs.size();
        ui::chooseSave(window, ADIFString(files::stem(path().empty() ? std::string("log") : documentName()) + ".csv"), @[ @"csv" ],
                       ^(const std::string &dest) {
                           if (dest.empty()) return;
                           std::string error;
                           if (!files::writeFile(dest, text, &error)) return said(ADIFString(trf("Could not save: {why}", {{"why", error}})), 2);
                           said(ADIFString(trf("Saved {records} to {file}.", {{"records", plural(count, "record")},
                                                                              {"file", files::fileName(dest)}})), -1);
                       });
    } catch (const std::exception &e) {  // the CSV not made (toCsv): said, as a failed save is
        said(ADIFString(trf("Could not save: {why}", {{"why", e.what()}})), 2);
    }
}

void cmdExportCsv() {
    if (!csvOut.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Export CSV" identifier:@"export.csv.window"
                                                             size:NSMakeSize(860, 480) headline:NO];
        csvOut.w = w;
        [w.pane addOptionRow:@[ ADIFLabel(@"Export:"), families::popup(families::kExport, families::kExportCsv) ]];
        csvOut.save = [w.pane addButton:@"Save CSV…" trailing:YES action:^{
            ADIFToolPane *pane = csvOut.w.pane;
            saveCsv(csvOut.recs, csvOut.columns, csvOut.w.window, ^(NSString *text, int severity) { [pane setStatus:text severity:severity]; });
        }];
        [w.pane setDefaultButton:csvOut.save];
    }
    csvOutPlan();
    [csvOut.w show];
}

}  // namespace logtools
