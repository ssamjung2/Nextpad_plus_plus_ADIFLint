// Export CSV: the log's records as a CSV file, a column per field (logtools::cmdExportCsv).
#import "Tools/LogTools.h"
#import "Tools/Families.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#include "adif_tools.h"

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

void exportCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, ADIFToolPane *w) {
    try {
        NppHandle h = scintilla();
        std::string name = documentName();
        std::string dest = chooseSave(ADIFString(stem(path().empty() ? std::string("log") : name) + ".csv"), @[ @"csv" ]);
        if (dest.empty()) return;
        std::string error;
        if (!writeFile(dest, adif::toCsv(recs, columns), &error)) {
            if (w) [w setStatus:ADIFString(trf("Could not save: {why}", {{"why", error}})) severity:2];
            else showTip(h, trf("ADIF Lint: could not save the CSV file: {why}", {{"why", error}}));
            return;
        }
        std::string done = trf("Saved {records} to {file}.", {{"records", plural(recs.size(), "record")}, {"file", fileName(dest)}});
        if (w) [w setStatus:ADIFString(done) severity:-1];
        else showTip(h, "ADIF Lint: " + done);
    } catch (...) {
    }
}

CsvOut csvOut;

// The log's records as the CSV will have them: a column per field, the first 200 rows shown.
void csvOutPlan() {
    if (!csvOut.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        [csvOut.w.pane setTarget:TF(@"Log: {name}", @{@"name" : ADIFString(documentName())})];
        csvOut.recs = adif::records(adifhost::text(h), r.model);
        csvOut.columns = adif::tableColumns(csvOut.recs);
        std::vector<ADIFToolColumn> cols;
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
                                     : ADIFString(trf(csvOut.recs.size() > 200 ? "{records}, {columns} (the first 200 shown): a column per field, for "
                                                                                 "Numbers or Excel. The Log Table's Export CSV saves its own rows and columns."
                                                                               : "{records}, {columns}: a column per field, for Numbers or Excel. The Log "
                                                                                 "Table's Export CSV saves its own rows and columns.",
                                                      {{"records", plural(csvOut.recs.size(), "record")}, {"columns", plural(csvOut.columns.size(), "column")}}))
                      severity:-1];
    } catch (...) {
    }
}

}  // namespace logtools::internal

namespace logtools {

void cmdExportCsv() {
    if (!csvOut.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Export CSV" size:NSMakeSize(860, 480) headline:NO];
        csvOut.w = w;
        [w.pane addOptionRow:@[ ADIFLabel(@"Export:"), families::popup(families::kExport, families::kExportCsv) ]];
        csvOut.save = [w.pane addButton:@"Save CSV..." trailing:YES action:^{ exportCsv(csvOut.recs, csvOut.columns, csvOut.w.pane); }];
        [w.pane setDefaultButton:csvOut.save];
    }
    csvOutPlan();
    [csvOut.w show];
}

}  // namespace logtools
