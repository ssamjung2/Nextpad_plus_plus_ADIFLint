// The local database as the plugin uses it (Settings → Database; adif_db.h): opened on first use from the plugin config
// folder (ADIFLint.sqlite), its writes on one queue of their own. It records the spots the Map's spot feeds bring when
// Record spots is on, removes those older than the time chosen, and backs itself up each day when asked (keeping the
// newest few in the config folder's Backups). Foundation only; the page is Settings/Pages/DatabasePage.mm.
//
// Identifiers: org.nextpad.adiflint.chore.database, its hourly chore (Foundation/Chores.h).
// Threading: called on the main thread, the chore's work too; the database itself only on its serial queue (org.nextpad.adiflint.database),
//            with what it needs read on the main thread first (its file's path); results back on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_db.h"

#include <functional>
#include <string>
#include <vector>

extern NSString *const ADIFDatabaseChangedNotification;  // logbooks, spots or backups changed (main queue)

namespace localdb {

// Runs `f` on the database's own queue and waits: every use goes through it, so reads never land inside another's
// transaction. Opened on first use; isOpen() false when it couldn't be (problem() says why). Never call from within `f`.
void with(const std::function<void(adif::db::Database &)> &f);
std::string path();           // its file
std::string problem();        // why it couldn't be opened, "" none
void changed();               // tell the windows
unsigned long changes();      // how many times changed() has told them: what was read at another count may be stale

// Recorded spots.
bool recordSpots();
void setRecordSpots(bool on);
int keepDays();               // 0: for ever
void setKeepDays(int days);
void pruneNow();

// Backups.
std::string backupFolder();   // <config>/Backups
bool autoBackup();            // each day, the newest `kKeepBackups` kept
void setAutoBackup(bool on);
constexpr int kKeepBackups = 7;
std::string lastBackup();     // "2026-11-08 14:05 UTC", "" never
bool backupTo(const std::string &file, std::string *error);
bool restoreFrom(const std::string &file, std::string *error);  // the current one saved beside it first ("...before-restore.sqlite")

void startIfWanted();         // NPPN_READY: recording as set; the hourly chore (old spots removed, the daily backup), the first a minute after
void shutdown();              // NPPN_SHUTDOWN: the chore stopped; what is queued written, then closed

}  // namespace localdb
