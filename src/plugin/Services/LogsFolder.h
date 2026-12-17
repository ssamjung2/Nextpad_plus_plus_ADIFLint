// The logs folder chosen in Worked Before, indexed: each log's contacts, by base call, for Worked Before, New QSO, Start
// Activation and Activations & Spots.
//
// Threading: the main thread, but for the index made on a global queue (the files read and checked, from values read on the main
//            thread first), handed back on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_tools.h"

#include <cstddef>
#include <memory>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace logsfolder {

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

std::string logsFolder();  // the folder chosen (setting logsFolder); "" when none
void indexRebuild();       // read the folder again (the logs that changed), on a background queue
// The index's logs, none while it is of another folder than the one chosen (until the chosen one's is read): every reader of the
// index's QSOs reads them through this or indexLookup.
const std::vector<std::shared_ptr<const IndexedLog>> &indexedLogs();
// The index's QSOs with a call (by base call), the active file left out; none while the index is of another folder.
std::vector<adif::WorkedHit> indexLookup(const std::string &call);

// From the logs folder chosen in Worked Before (the active file left out):
// "K1ABC: 4 QSOs in 2 other logs; last ...", or "" when none or not indexed yet.
// Starts indexing the folder in the background when needed.
std::string workedBefore(const std::string &call);
// Hunting: "US-1234: a new park!" or "US-1234: worked 3 times before, last ..."
// from this log and the Worked Before folder.
std::string referenceLine(const std::string &ref);

// Called on the main thread whenever the folder index is rebuilt.
void setIndexListener(void (^listener)(void));

}  // namespace logsfolder
