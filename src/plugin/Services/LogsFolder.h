// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The logs folder chosen in Worked Before, indexed: each log's contacts, by base call, for Worked Before, New QSO, Start
// Activation and Activations & Spots.
//
// Settings:  logsFolder (read here; Worked Before and Settings → Station & Profiles choose it).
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

/// One log of the folder, as indexed.
struct IndexedLog {
    std::string path, name;               ///< its file, and the file's name
    long long mtime = 0, size = 0;        ///< the file's modification time (nanoseconds) and size: a log that changed is read again
    std::vector<adif::Contact> contacts;  ///< its contacts
};

/// The folder's index, and its build's state. The main thread's.
struct Idx {
    std::string folder;  ///< the folder indexed
    std::string buildingFolder;  ///< the folder being indexed
    std::vector<std::shared_ptr<const IndexedLog>> logs;  ///< its logs
    std::unordered_map<std::string, std::vector<std::pair<size_t, size_t>>> byBase;  ///< base call -> (log, contact)
    size_t qsos = 0, skipped = 0;  ///< the contacts indexed, and the files left out (past 5,000, too large, unreadable)
    bool building = false, again = false;  ///< a build under way, and another wanted when it ends (another folder chosen)
    double builtAt = 0;  ///< when it was last built, in seconds since 1970
    std::string error;  ///< why the folder couldn't be read; "" when it could
    void (^listener)(void) = nil;  ///< called when it is built (setIndexListener)
};
/// The index. Main thread.
extern Idx idx;
/// The largest file read, 64 MB: a larger log is left out of the index, and Compare and Merge and Import CSV refuse it.
extern const size_t kMaxLogBytes;

/// The folder chosen (the logsFolder setting); "" when none.
std::string logsFolder();
/// Reads the chosen folder again on a background queue (only the logs that changed). Called during a build, it asks for another
/// when another folder has been chosen since the build began, and does nothing otherwise.
void indexRebuild();
/// The index's logs, none while it is of another folder than the one chosen (until the chosen one's is read): every reader of
/// the index's QSOs reads them through this or indexLookup.
const std::vector<std::shared_ptr<const IndexedLog>> &indexedLogs();
/// The index's QSOs with a call (by base call), the active file left out; none while the index is of another folder.
std::vector<adif::WorkedHit> indexLookup(const std::string &call);

/// From the logs folder chosen in Worked Before (the active file left out): "K1ABC: 4 QSOs in 2 other logs; last …", or ""
/// when none or not indexed yet. Starts indexing the folder in the background when it isn't, or the index is over two minutes
/// old.
std::string workedBefore(const std::string &call);
/// Hunting: "US-1234: a new park!" or "US-1234: worked 3 times before, last …", from this log (unsaved changes included) and
/// the Worked Before folder.
std::string referenceLine(const std::string &ref);

/// Sets the block called on the main thread whenever the index is built.
void setIndexListener(void (^listener)(void));

}  // namespace logsfolder
