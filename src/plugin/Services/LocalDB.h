// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The local database as the plugin uses it (Settings → Database; adif_db.h): ADIFLint.sqlite in the plugin config folder, or
// the file dbPath names, opened on first use. It records the spots the Map's spot feeds bring when Record spots is on, removes
// those older than the time chosen, and backs itself up each day when asked, keeping the newest seven in the config folder's
// Backups. Foundation only; the page is Settings/Pages/DatabasePage.mm.
//
// Settings:      dbPath, dbRecordSpots, dbKeepSpotDays, dbAutoBackup, dbLastBackup, dbLastBackupEpoch.
// Identifiers:   org.nextpad.adiflint.chore.database, its hourly chore (Foundation/Chores.h).
// Notifications: ADIFDatabaseChangedNotification.
// Threading:     called on the main thread, the chore's work too; the database itself only on its serial queue
//                (org.nextpad.adiflint.database), with what it needs read on the main thread first; results on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_db.h"

#include <functional>
#include <string>
#include <vector>

/// Posted on the main queue when the logbooks, the spots or the backups changed.
extern NSString *const ADIFDatabaseChangedNotification;

namespace localdb {

/// Runs `f` on the database's own queue and waits: every use goes through it, so reads never land inside another's
/// transaction. Opened on first use; isOpen() false when it couldn't be (problem() says why). Main thread; never call from
/// within `f`.
void with(const std::function<void(adif::db::Database &)> &f);
/// Its file: dbPath, else ADIFLint.sqlite in the plugin config folder; "" when Nextpad++ gives no config folder.
std::string path();
/// Why it couldn't be opened, "" when it could (it is opened to know).
std::string problem();
/// Tells the windows: posts ADIFDatabaseChangedNotification. Main thread.
void changed();
/// How many times changed() has told them: what was read at another count may be stale.
unsigned long changes();

// Recorded spots.

/// Whether the spot feeds' spots are recorded (dbRecordSpots).
bool recordSpots();
/// Switches recording on or off (on records the spots there are now), and tells the windows.
void setRecordSpots(bool on);
/// How many days recorded spots are kept; 0 for ever.
int keepDays();
/// Sets how many days recorded spots are kept (0 at least), and removes those older at once.
void setKeepDays(int days);

// Backups.

/// The backups' folder: <config>/Backups; "" with no config folder.
std::string backupFolder();
/// Whether it backs itself up each day, keeping the newest kKeepBackups.
bool autoBackup();
/// Switches the daily backup on or off (on makes one at once when a day has passed since the last), and tells the windows.
void setAutoBackup(bool on);
/// How many daily backups are kept.
constexpr int kKeepBackups = 7;
/// When the last backup was made: "2026-11-08 14:05 UTC"; "" never.
std::string lastBackup();
/// Backs the database up to `file`, keeps the time as the last backup's, and tells the windows; false with `*error` set when it
/// couldn't.
bool backupTo(const std::string &file, std::string *error);
/// Replaces the database with a backup, the current one saved in the backups' folder first ("ADIF Lint <time> before
/// restore.sqlite"), so a restore can be undone; false with `*error` set when either fails. With no backups folder nothing is
/// replaced: false, and `*error` says why.
bool restoreFrom(const std::string &file, std::string *error);

// Local logbooks opened in Nextpad++ (the Logbook's Log pop-up): read-only copies written from the database.

/// The logbooks, by name; none, and no database made, when its file isn't there yet.
std::vector<adif::db::Logbook> logbooks();
/// The copies' folder: <config>/Local Logbooks; "" with no config folder.
std::string copiesFolder();
/// Whether `path` is a logbook's copy (in copiesFolder()): the shell keeps it read-only whenever it is the active document.
bool isCopy(const std::string &path);
/// Where a logbook's copy goes: its name's file in copiesFolder() ("Field Day 2026.adi"); "" with no config folder.
std::string copyPath(const adif::db::Logbook &logbook);
/// A logbook's copy written from the database now as ADIF (at copyPath), made read-only on disk: false with `*error` set when it
/// couldn't be written.
bool writeCopy(const adif::db::Logbook &logbook, std::string *error);

/// At NPPN_READY: records spots as set, and schedules the hourly chore (old spots removed, the daily backup), the first run a
/// minute after.
void startIfWanted();
/// At NPPN_SHUTDOWN: the chore stopped; what is queued written, then the database closed.
void shutdown();

}  // namespace localdb
