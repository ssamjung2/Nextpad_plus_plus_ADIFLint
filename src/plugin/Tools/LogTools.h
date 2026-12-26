// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The log tools: Log Summary, Activation Tracker, Worked Before, Bulk Edit and Time Shift, Sort and Organize, Remove
// Duplicates, Compare and Merge Logs, Import CSV, and Export CSV, Cabrillo and Activation Logs. Each is a task window
// (Tools/TaskWindow.h) in a file of its own in this folder, over the ADIF work in src/core (adif_tools.h and others), and
// writes to the log through Foundation/PluginHost.h.
//
// Hosting: the shell's menu commands (ADIFLint.mm), the Import... and Export... families (Tools/Families.h), and the Log
//          Table through adifhost (openBulkEdit, openOrganize, saveCsv).
// See:     Tools/LogToolsInternal.h for what the tools' files share.
#pragma once

#include "adif_tools.h"

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif

#include <string>
#include <utility>
#include <vector>

namespace logtools {

/// Log Summary...: the active log's numbers, as text or as charts.
void cmdSummary();
/// Activation Tracker...: each POTA, WWFF or SOTA activation in the active log, and what it still needs.
void cmdActivationTracker();
/// Worked Before...: a call's QSOs in the other logs of the logs folder.
void cmdWorkedBefore();
/// Bulk Edit...: one change to many records of the active log, previewed before it is applied.
void cmdBulkEdit();
/// Shift QSO Times...: Bulk Edit with its "Shift date and time" action chosen.
void cmdTimeShift();
/// Opens Bulk Edit, with "Shift date and time" chosen when `shift`; `fromTable`: on the records selected in the Log Table
/// (its Bulk Edit Selected..., through adifhost::openBulkEdit).
void openBulkEdit(bool shift, bool fromTable);
/// Sort & Organize...: the records sorted by any fields, and each record's fields in any order, with the choices kept when
/// Apply was last pressed.
void cmdOrganize();
/// Opens Sort and Organize; `seeded`: with the sort keys and field order given (the Log Table's Organize Log..., through
/// adifhost::openOrganize), else with the choices kept when Apply was last pressed.
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields);
/// Remove Duplicates...: the QSOs logged more than once in the active log, found at once, and the record each keeps.
void cmdRemoveDuplicates();
/// Compare and Merge Logs...: the active log against another, and what to copy across.
void cmdCompareLogs();
/// Compare and Merge Logs with the log at `path`, an ADIF, ADX or Cabrillo file: the Logbook's Import.
void cmdCompareWith(const std::string &path);
/// Compare and Merge Logs with WSJT-X's own log (wsjtx_log.adi), the Import family's "WSJT-X log file".
void cmdImportWsjtxLog();
/// Export CSV: the active log's records as a CSV file (the Export family's "CSV").
void cmdExportCsv();
/// Export Activation Logs, on the program Activation Tracker shows (POTA before its window is made).
void cmdExportPota();
/// Import CSV: QSOs from a CSV file added to the active log (the Import family's "CSV file").
void cmdImportCsv();
/// Export Cabrillo: the active log as a contest's Cabrillo file (the Export family's "Cabrillo").
void cmdExportCabrillo();
/// Export Activation Logs on program `p` (Start Activation's Finish).
void openActivationExport(adif::Program p);

/// Bulk Edit's "Records selected in the Log Table": their groups (DocModel indices), false when the table doesn't show the
/// active log or nothing is selected. The shell sets it.
void setTableSelectionHandler(bool (^handler)(std::vector<int> *groups));

/// The active document was checked again (after an edit), or another one became active: the tools' windows follow. The
/// shell calls it a quarter of a second after the last change, in one pass with the panels that follow the document.
void documentChanged();

#ifdef __OBJC__
/// Records saved as a CSV file, a column for each of `columns`, where the user chooses (a save panel, a sheet on `window`), named
/// after the active document; what came of it, or why it failed, given to `said` with its severity (-1 saved, 2 not), for the
/// caller's status line. Export CSV's Save CSV… and the Log Table's Export CSV… (adifhost::saveCsv).
void saveCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, NSWindow *window,
             void (^said)(NSString *text, int severity));
#endif

}  // namespace logtools
