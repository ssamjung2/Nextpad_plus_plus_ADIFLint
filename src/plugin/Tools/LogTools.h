// Log tools in the plugin: Summary, Activation Tracker, Worked
// Before, Bulk Edit and Time Shift, Sort, Remove Duplicates, Compare and Merge Logs,
// CSV and POTA export. The ADIF work is in src/core/adif_tools; this file
// builds the windows (TaskWindow) and edits the document through PluginHost.
#pragma once

#include "adif_tools.h"

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif

#include <string>
#include <utility>
#include <vector>

namespace logtools {

void cmdSummary();
void cmdActivationTracker();
void cmdWorkedBefore();
void cmdBulkEdit();
void cmdTimeShift();
void openBulkEdit(bool shift, bool fromTable);  // the Log Table's Bulk Edit Selected... (adifhost::openBulkEdit)
void cmdOrganize();  // Sort and Organize: records by any fields, fields in any order
// Seeded with a sort and a field order: the Log Table's Organize Log... (adifhost::openOrganize)
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields);
void cmdRemoveDuplicates();
void cmdCompareLogs();      // Compare and Merge Logs
void cmdImportWsjtxLog();  // Compare and Merge, with WSJT-X's own log
void cmdExportCsv();
void cmdExportPota();
void cmdImportCsv();
void cmdExportCabrillo();
void openActivationExport(adif::Program p);  // Export Activation Logs for a program

// Bulk Edit's "Records selected in the Log Table": their groups (DocModel indices), false when the table doesn't show the
// active log or nothing is selected. The shell sets it.
void setTableSelectionHandler(bool (^handler)(std::vector<int> *groups));

// The active document was re-checked (after an edit), or another one became active: the tools' windows follow. The shell
// calls it a quarter of a second after the last change, in one pass with the panels that follow the document.
void documentChanged();

#ifdef __OBJC__
/// Records saved as a CSV file, a column for each of `columns`, where the user chooses (a save panel, a sheet on `window`), named
/// after the active document; what came of it, or why it failed, given to `said` with its severity (-1 saved, 2 not), for the
/// caller's status line. Export CSV's Save CSV… and the Log Table's Export CSV… (adifhost::saveCsv).
void saveCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, NSWindow *window,
             void (^said)(NSString *text, int severity));
#endif

}  // namespace logtools
