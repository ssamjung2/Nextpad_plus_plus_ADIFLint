// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the log tools' files share: helpers, and each tool's part of logtools::documentChanged. Only the files of Tools/
// include it; the shell and the other folders use LogTools.h.
#pragma once

#import "UI/Charts.h"
#import "Foundation/Files.h"
#import "Services/LogsFolder.h"
#import "Foundation/PluginHost.h"
#import "UI/Presenting.h"
#import "UI/RecordsTable.h"
#import "Tools/TaskWindow.h"
#include "adif_compare.h"
#include "adif_spots.h"
#include "adif_tools.h"

#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

// Why this namespace: Carbon's Script.h (CarbonCore, reached through Cocoa.h) declares a global enumerator `tilde` (0xF7, a
// Mac Roman character code; macOS SDK 27.2, Script.h:691, read 2026-12-18). With `using namespace logtools::internal;` at
// global scope, an unqualified tilde() is ambiguous with it from an anonymous namespace or from namespace logtools; inside
// logtools::internal the tools' own is found first. So the tools' file-private code is in logtools::internal blocks, not
// in anonymous namespaces.
namespace logtools::internal {

#pragma mark - Helpers (LogToolsShared.mm, and those named beside them)

/// No rows: setRows: for a tool's table emptied.
extern const std::vector<std::vector<std::string>> kNoRows;
/// No severities: setRows: for a table that colours no row (UI/RecordsTable.h).
using ui::kNoSev;
/// No ticks: setRows: for a table without tick boxes (UI/RecordsTable.h).
using ui::kNoTicks;
/// Every record of the log, as its DocModel group indices; the header left out.
std::vector<int> allRecords(const adif::DocModel &m);
/// The records the editor's selection touches, as DocModel group indices; the record at the caret when nothing is selected.
std::vector<int> selectionRecords(NppHandle h, const adif::DocModel &m);
/// A path's last part (Foundation/Files.h).
using files::fileName;
/// A file name without its extension (Foundation/Files.h).
using files::stem;
/// A path with the home folder written as ~, for a window to show.
NSString *tilde(const std::string &path);
/// Writes a file whole, atomically; false with `error` said when it can't (Foundation/Files.h).
using files::writeFile;
/// Reads a file whole, refusing one larger than its limit (Foundation/Files.h).
using files::readFile;
/// A save panel as a sheet on a window, the path chosen given to a block (UI/Presenting.h).
using ui::chooseSave;
/// An open panel, for a file or a folder, as a sheet on a window (UI/Presenting.h).
using ui::chooseOpen;
/// The strings as an NSArray, in their order.
NSArray<NSString *> *nsList(const std::vector<std::string> &v);
/// Field names for a field chooser: the log's own fields, sorted, then the other names adif::fieldNameChoices offers for a
/// record (EOR left out).
std::vector<std::string> fieldChoices(std::string_view text, const adif::DocModel &m);
/// The field's whole number; 0 when it holds anything else.
long parseLong(NSTextField *f);
/// Whether the field holds a whole number, or nothing.
bool isInteger(NSTextField *f);

#pragma mark - Each tool, when the log changes

// Each tool's part of documentChanged (LogTools.mm): its window, while it shows, made again from the log as it is.

/// Log Summary (Tools/Summary.mm).
void summaryDocumentChanged();
/// Activation Tracker (Tools/ActivationTracker.mm).
void trackerDocumentChanged();
/// Bulk Edit (Tools/BulkEdit.mm): its preview kept while the log is the one previewed.
void bulkDocumentChanged();
/// Remove Duplicates (Tools/RemoveDuplicates.mm): its list kept while the log is the one checked.
void dupesDocumentChanged();
/// Compare and Merge Logs (Tools/CompareMerge.mm).
void cmpDocumentChanged();
/// Export Activation Logs (Tools/PotaExport.mm).
void potaDocumentChanged();
/// Sort and Organize (Tools/Organize.mm).
void orgDocumentChanged();
/// Export CSV (Tools/ExportCsv.mm).
void csvOutDocumentChanged();

#pragma mark - What one tool asks of another

/// The program Activation Tracker shows (Tools/ActivationTracker.mm): POTA before its window is made.
adif::Program trackerProgram();

/// The largest log read, 64 MB (Services/LogsFolder.h).
using logsfolder::kMaxLogBytes;

/// The station callsign most of the log's records use (STATION_CALLSIGN, else OPERATOR); "" when none has one
/// (Tools/PotaExport.mm).
std::string usualStation(std::string_view text, const adif::DocModel &m);
/// Opens Export Activation Logs on program `p` (Tools/PotaExport.mm).
void openPotaExport(adif::Program p);

}  // namespace logtools::internal
