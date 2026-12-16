// What the log tools' files share (from LogTools.mm): helpers, and each tool's part of documentChanged.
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

namespace logtools::internal {

// Tools/LogToolsShared.mm, and what moved down to be shared with the panels and the logs folder: logLine and hasRecords
// to adifhost (Foundation/PluginHost.h), and those named here.
extern const std::vector<std::vector<std::string>> kNoRows;
using ui::kNoSev;  // UI/RecordsTable.h
using ui::kNoTicks;
std::vector<int> allRecords(const adif::DocModel &m);
std::vector<int> selectionRecords(NppHandle h, const adif::DocModel &m);
using files::fileName;  // Foundation/Files.h
using files::stem;
NSString *tilde(const std::string &path);
using files::writeFile;
using files::readFile;
using ui::chooseSave;  // UI/Presenting.h
using ui::chooseOpen;
NSArray<NSString *> *nsList(const std::vector<std::string> &v);
std::vector<std::string> fieldChoices(std::string_view text, const adif::DocModel &m);
long parseLong(NSTextField *f);
bool isInteger(NSTextField *f);

// Each tool's part of documentChanged (LogTools.mm): its window, while it shows, made again from the log as it is.
void summaryDocumentChanged();  // Tools/Summary.mm
void trackerDocumentChanged();  // Tools/ActivationTracker.mm
void bulkDocumentChanged();     // Tools/BulkEdit.mm: its preview kept while the log is the one previewed
void dupesDocumentChanged();    // Tools/RemoveDuplicates.mm: its list kept while the log is the one checked
void cmpDocumentChanged();      // Tools/CompareMerge.mm
void potaDocumentChanged();     // Tools/PotaExport.mm
// documentChangedLast's, after the panels.
void orgDocumentChanged();     // Tools/Organize.mm
void csvOutDocumentChanged();  // Tools/ExportCsv.mm

// Tools/ActivationTracker.mm: the program its window shows (POTA before the window is made).
adif::Program trackerProgram();

// Services/LogsFolder.h (the logs folder's index, from Tools/WorkedBefore.mm)
using logsfolder::kMaxLogBytes;

// Tools/PotaExport.mm
std::string usualStation(std::string_view text, const adif::DocModel &m);
void openPotaExport(adif::Program p);

// Tools/ExportCsv.mm
using ui::exportCsv;  // UI/Presenting.h

}  // namespace logtools::internal
