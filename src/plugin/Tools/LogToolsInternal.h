// What the log tools' files share (from LogTools.mm): helpers, and the state of a tool another file reads.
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

// Tools/Summary.mm
struct Summary {
    ADIFTaskWindow *w = nil;
    NSSegmentedControl *view = nil;  // Text or Charts (remembered: summaryView)
    ADIFChartsView *charts = nil;
    NSButton *exportPng = nil;
};
extern Summary summary;
void summaryRefresh();

// Tools/ActivationTracker.mm
struct Tracker {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *program = nil;
    std::vector<adif::Activation> acts;
    std::vector<size_t> starts;
};
extern Tracker tracker;
void trackerRefresh();
adif::Program trackerProgram();

// Services/LogsFolder.h (the logs folder's index, from Tools/WorkedBefore.mm)
using logsfolder::kMaxLogBytes;

// Tools/BulkEdit.mm
void bulkClear(NSString *why);

// Tools/RemoveDuplicates.mm
void dupesClear(NSString *why);

// Tools/CompareMerge.mm
struct Cmp {
    ADIFTaskWindow *w = nil;
    NSTextField *from = nil;
    NSPopUpButton *show = nil;
    NSButton *replace = nil, *sort = nil, *apply = nil;
    std::string path, text;
    adif::LintResult other;
    std::string readPath;  // the file `text` was read from, and when: read again only once it changed (its size, date or file)
    long long readSize = -1, readInode = -1;
    long long readSeconds = 0, readNanoseconds = 0;
    std::vector<adif::CompareRow> rows;  // every QSO of both logs
    std::vector<size_t> shown;           // the table's rows: indexes into rows
    std::string counts;                  // "15 only in that log, ..."
    intptr_t buffer = 0;
    adifhost::Version planned;           // the log the list was made from: Apply writes nothing into any other, or into it changed
    bool ready = false;
};
extern Cmp cmp;
void cmpPlan(bool keepTicks);

// Tools/PotaExport.mm
struct Pota {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *program = nil;
    adif::Program shown = adif::Program::POTA;
    NSTextField *station = nil, *folder = nil;
    NSButton *save = nil;
    std::vector<adif::PotaFile> files;
    std::string confirmReplace;  // the file list a second Save press replaces
    intptr_t buffer = 0;
};
extern Pota pota;
void potaPlan();
std::string usualStation(std::string_view text, const adif::DocModel &m);
void openPotaExport(adif::Program p);

// Tools/Organize.mm
const size_t kSortKeys = 3;

struct Org {
    ADIFTaskWindow *w = nil;
    NSButton *doSort = nil, *doFields = nil, *apply = nil;
    NSComboBox *key[kSortKeys] = {nil, nil, nil};
    NSPopUpButton *dir[kSortKeys] = {nil, nil, nil};
    std::vector<std::string> fields;     // the field order shown
    std::map<std::string, size_t> uses;  // records using each field
};
extern Org org;
void orgRefresh();

// Tools/ExportCsv.mm
using ui::exportCsv;  // UI/Presenting.h
struct CsvOut {
    ADIFTaskWindow *w = nil;
    NSButton *save = nil;
    std::vector<adif::Record> recs;
    std::vector<std::string> columns;
};
extern CsvOut csvOut;
void csvOutPlan();

}  // namespace logtools::internal
