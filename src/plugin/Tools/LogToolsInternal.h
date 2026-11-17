// What the log tools' files share (from LogTools.mm): helpers, and the state of a tool another file reads.
#pragma once

#import "UI/Charts.h"
#import "Foundation/PluginHost.h"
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

// Tools/LogToolsShared.mm
extern const std::vector<std::vector<std::string>> kNoRows;
extern const std::vector<int> kNoSev;
extern const std::vector<bool> kNoTicks;
NSString *logLine();
bool hasRecords(const adif::LintResult &r);
std::vector<int> allRecords(const adif::DocModel &m);
std::vector<int> selectionRecords(NppHandle h, const adif::DocModel &m);
std::string fileName(const std::string &path);
std::string stem(const std::string &name);
NSString *tilde(const std::string &path);
bool writeFile(const std::string &path, const std::string &data, std::string *error);
bool readFile(const std::string &path, size_t limit, std::string *out, std::string *error);
std::string chooseSave(NSString *suggested, NSArray<NSString *> *extensions);
std::string chooseOpen(NSString *message, bool folder, NSArray<NSString *> *extensions = nil);
NSArray<NSString *> *nsList(const std::vector<std::string> &v);
std::vector<std::string> fieldChoices(std::string_view text, const adif::DocModel &m);
long parseLong(NSTextField *f);
bool isInteger(NSTextField *f);

// Panels/LogTable/LogTable.mm
bool tableVisible();
void tableRefresh();

// Panels/LogTable/LogTableEditing.mm: the records selected in the Log Table, for Bulk Edit
bool tableSelection(std::vector<int> *groups);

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

// Tools/WorkedBefore.mm
struct IndexedLog {
    std::string path, name;
    long long mtime = 0, size = 0;
    std::vector<adif::Contact> contacts;
};

struct Idx {
    std::string folder;  // indexed folder
    std::string buildingFolder;
    std::vector<std::shared_ptr<const IndexedLog>> logs;
    std::unordered_map<std::string, std::vector<std::pair<size_t, size_t>>> byBase;  // base call -> (log, contact)
    size_t qsos = 0, skipped = 0;
    bool building = false, again = false;
    double builtAt = 0;
    std::string error;
    void (^listener)(void) = nil;
};
extern Idx idx;
extern const size_t kMaxLogBytes;

// Tools/BulkEdit.mm
void bulkClear(NSString *why);
void openBulkEdit(bool shift, bool fromTable);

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
    std::vector<adif::CompareRow> rows;  // every QSO of both logs
    std::vector<size_t> shown;           // the table's rows: indexes into rows
    std::string counts;                  // "15 only in that log, ..."
    intptr_t buffer = 0;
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

// Panels/Spots/ActivationsSpots.mm
struct Spots {
    NSWindow *window = nil;  // its panel's window
    ADIFToolPane *w = nil;   // the window's content
    NSSearchField *search = nil;
    NSPopUpButton *band = nil, *mode = nil, *program = nil, *activity = nil;
    NSButton *use = nil;
    adif::Program shown = adif::Program::POTA;  // the program of `all`
    bool spothole = false;                      // `all` came from Spothole
    bool clubsota = false;                      // `all` came from ClubsOTA's board
    std::vector<std::string> programs;          // Spothole's programs ADIF Lint asks for
    double lastSpothole = 0;                    // when Spothole was last asked
    std::vector<adif::Spot> all;
    std::vector<size_t> rowSpot;  // model row -> index into all
    NSTimer *timer = nil;
    bool loading = false;
    std::string fetched;  // UTC time of the last good fetch
    void (^handler)(const std::vector<std::pair<std::string, std::string>> &) = nil;
};
extern Spots spots;
void spotsShow();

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
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields);

// Tools/ExportCsv.mm
void exportCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, ADIFToolPane *w);
struct CsvOut {
    ADIFTaskWindow *w = nil;
    NSButton *save = nil;
    std::vector<adif::Record> recs;
    std::vector<std::string> columns;
};
extern CsvOut csvOut;
void csvOutPlan();

}  // namespace logtools::internal
