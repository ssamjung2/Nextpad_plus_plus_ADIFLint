// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The local database (Settings → Database): ADIF Lint's own SQLite file, holding local logbooks, the spots it recorded and
// Sync's outbox, with backup and restore. One file (ADIFLint.sqlite in the plugin's config folder unless chosen otherwise).
// SQLite's C interface, as sqlite.org documents it (read 2026-11-08): sqlite3_open_v2 with READWRITE | CREATE
// (c3ref/open.html); PRAGMA journal_mode=WAL (wal.html) and foreign_keys; PRAGMA user_version for the schema's version
// (pragma.html); prepared statements bound with SQLITE_TRANSIENT (capi3ref.html), inside BEGIN IMMEDIATE transactions
// (lang_transaction.html); the online backup API, sqlite3_backup_init/step/finish, for backup and for restore
// (backup.html, c3ref/backup_finish.html). Nothing newer than SQLite 3.32 (macOS 11's) is used: no RETURNING, no STRICT.
//
// Threading: a Database is one connection, used from one queue at a time (Services/LocalDB.mm keeps it on its own).
#pragma once

#include "adif_profiles.h"
#include "adif_spots.h"

#include <functional>
#include <string>
#include <utility>
#include <vector>

struct sqlite3;

namespace adif::db {

/// The schema's version, kept in PRAGMA user_version: 1 logbooks and spots; 2 added Sync's outbox; 3 the QSOs each local log
/// source has shown.
constexpr int kSchemaVersion = 3;

/// A local logbook, with its QSOs counted.
struct Logbook {
    long long id = 0;                            ///< its row id
    std::string name, callsign, created, notes;  ///< its name (unique, any case), station callsign, creation time and notes
    long long qsos = 0;                          ///< how many QSOs it holds
    std::string lastQso;  ///< its newest QSO's date, YYYYMMDD; "" none
};

/// What adding QSOs to a logbook did.
struct AddResult {
    size_t added = 0, duplicates = 0;  ///< a QSO the logbook has already (same identity) is a duplicate, left as it was
};

/// What a backup file holds, read without changing it.
struct BackupInfo {
    int version = 0;                              ///< its schema's version
    long long logbooks = 0, qsos = 0, spots = 0;  ///< how many of each it holds
    std::string created;  ///< when it was made (its meta table's "backedUp"), "" not said
};

/// A QSO's identity in a logbook: CALL, QSO_DATE, TIME_ON to the minute, BAND and MODE, the call, band and mode upper case
/// ("K1AB|20261108|1402|20M|FT8"); "" when it has no CALL or QSO_DATE.
std::string qsoKey(const FieldList &fields);

// MARK: - Sync's outbox

// The QSOs a Logs pipeline wrote into its log, each kept once per pipeline (by its identity), and what became of it at each of
// the pipeline's destinations ("account:qrz-logbook"): waiting, sent, or dropped (the service refused it, or the log says not
// to send it). Sync sends only what it took in itself, never a log's older QSOs. A sent QSO is marked in its log (the
// service's upload status Y) as soon as the log can be changed; `marked` says it has been. See docs/design/SYNC_PLAN.md, sections 5
// and 6.

/// What became of an outbox QSO at one destination (stored as its number: never renumbered).
enum class Delivery { Waiting = 0, Sent = 1, Dropped = 2 };
/// An outbox QSO at one destination.
struct OutboxQso {
    long long id = 0;                              ///< its outbox row
    std::string pipeline, log, qkey, destination;  ///< the pipeline, the log it was written into, its identity, the destination
    FieldList fields;       ///< as the pipeline wrote it into the log
    long long arrived = 0;  ///< Unix seconds
    Delivery state = Delivery::Waiting;  ///< what became of it there
    int tries = 0;                       ///< the tries that failed and are to be retried
    long long retryAt = 0;  ///< a retry not before this; 0 none
    std::string note;       ///< the service's last word: why it was dropped, or the error before a retry
    bool marked = false;    ///< sent, and marked as uploaded in its log
};
/// An outbox's QSOs at one destination, counted.
struct OutboxCounts {
    long long waiting = 0, sent = 0, dropped = 0;    ///< how many in each state
    long long oldestWaiting = 0, newestWaiting = 0;  ///< when they arrived; 0 none
    long long lastSent = 0;                          ///< 0 never
    long long retryAt = 0;                           ///< the soonest a waiting one may be retried; 0 none held back
};

// MARK: - The database

/// The local database: one connection to its file. A method called while it isn't open does nothing (and returns nothing).
class Database {
public:
    Database() = default;
    ~Database();
    Database(const Database &) = delete;
    Database &operator=(const Database &) = delete;

    /// Opens the file, creating it and its tables when new, bringing an older schema up to date; false with `*error` (a newer
    /// schema than this version knows is refused rather than changed).
    bool open(const std::string &path, std::string *error);
    /// Closes the file, if open.
    void close();
    /// Whether the file is open.
    bool isOpen() const { return db_ != nullptr; }
    /// The open file's path; "" when closed.
    const std::string &path() const { return path_; }
    /// The open file's schema version (PRAGMA user_version); 0 when closed.
    int schemaVersion();
    /// The file's size in bytes, with its WAL.
    long long fileBytes() const;

    // Logbooks.

    /// The logbooks, by name.
    std::vector<Logbook> logbooks();
    /// Creates a logbook; its id, or -1 when refused (no name, or one by that name already) with `*error`.
    long long createLogbook(const std::string &name, const std::string &callsign, const std::string &now, std::string *error);
    /// Renames a logbook; false with `*error` when the name is empty or taken.
    bool renameLogbook(long long id, const std::string &name, std::string *error);
    /// Deletes a logbook with its QSOs.
    bool deleteLogbook(long long id, std::string *error);

    // QSOs: each added once, by its identity; the whole record kept as ADIF.

    /// Adds records to a logbook in one transaction: a record without CALL or QSO_DATE is skipped, one already there is a
    /// duplicate. Nothing is added when any fails (`*error`).
    AddResult addQsos(long long logbook, const std::vector<FieldList> &records, const std::string &source, const std::string &now,
                      std::string *error);
    /// How many QSOs a logbook holds.
    long long qsoCount(long long logbook);
    /// A logbook's QSOs, oldest first.
    std::vector<FieldList> qsos(long long logbook);
    /// The logbook as an ADIF file: a header naming it and ADIF Lint, then its records, oldest first.
    std::string exportAdif(long long logbook, const std::string &programVersion, const std::string &now);

    // Spots: each kept once (its source, key and time).

    /// Records spots received at `receivedAt` (Unix seconds); how many were new.
    size_t addSpots(const std::vector<Spot> &spots, long long receivedAt, std::string *error);
    /// Removes the spots received before `olderThan` (Unix seconds); how many went.
    size_t pruneSpots(long long olderThan);
    /// How many spots are kept.
    long long spotCount();
    /// When the oldest kept spot was received, Unix seconds; 0 none.
    long long oldestSpot();
    /// Removes every spot; how many went.
    size_t clearSpots();

    // Sync's outbox.

    /// Adds QSOs `pipeline` wrote into `log`, waiting for each destination; one the pipeline has already (its identity) is left as
    /// it was. Returns how many were new.
    size_t outboxAdd(const std::string &pipeline, const std::string &log, const std::vector<FieldList> &qsos,
                     const std::vector<std::string> &destinations, long long now, std::string *error);
    /// Those waiting for a destination, oldest first, at most `limit`; with retryAt in the future too (the caller's planner
    /// decides when).
    std::vector<OutboxQso> outboxWaiting(const std::string &pipeline, const std::string &destination, size_t limit);
    /// A pipeline's QSOs at a destination, counted.
    OutboxCounts outboxCounts(const std::string &pipeline, const std::string &destination);
    /// What became of them: Sent or Dropped at `now` (note: the service's word), or Waiting again, a try counted, not before
    /// retryAt.
    bool outboxSet(const std::vector<long long> &ids, const std::string &destination, Delivery state, const std::string &note,
                   long long now, long long retryAt, std::string *error);
    /// The QSOs written into `log` that were sent and are not yet marked in it, oldest first.
    std::vector<OutboxQso> outboxUnmarked(const std::string &log);
    /// Records that these QSOs (each at its destination) are marked in their log.
    bool outboxMarked(const std::vector<std::pair<long long, std::string>> &idAndDestination, std::string *error);
    /// The logs with sent QSOs not yet marked.
    std::vector<std::string> outboxLogs();
    /// Removes the QSOs nothing waits for any more (none waiting, none sent and not yet marked), arrived before `olderThan`;
    /// how many went.
    size_t outboxPrune(long long olderThan);
    /// Removes everything of a pipeline that was removed, its seen QSOs too; how many outbox QSOs went.
    size_t outboxForget(const std::string &pipeline);

    // A local log file a pipeline takes QSOs from: the QSOs it has shown (their identity), so that only the ones added later
    // are taken.

    /// How many QSOs the source has shown the pipeline; 0: the file's first look.
    long long seenCount(const std::string &pipeline, const std::string &source);
    /// Those of `keys` not seen yet, now marked seen.
    std::vector<std::string> seenNew(const std::string &pipeline, const std::string &source, const std::vector<std::string> &keys,
                                     std::string *error);

    // Upkeep.

    /// Whether SQLite's integrity check passes; else its first complaint in `*problem`.
    bool integrityOk(std::string *problem);
    /// Compacts the file (VACUUM).
    bool compact(std::string *error);

    // Backup and restore, through SQLite's online backup API: a backup is a database file of its own.

    /// Copies the database to `file`, a few pages at a time (`progress` told each step), and notes `now` in the copy.
    bool backupTo(const std::string &file, const std::string &now, const std::function<void(int remaining, int total)> &progress,
                  std::string *error);
    /// Reads what a backup holds, without changing it; false (with `*error`) when it isn't ADIF Lint's or is newer than this
    /// version reads.
    static bool readBackup(const std::string &file, BackupInfo *info, std::string *error);
    /// Replaces everything with the backup's contents (checked first: an ADIF Lint database this version can read), an older
    /// backup brought up to date.
    bool restoreFrom(const std::string &file, std::string *error);

private:
    bool exec(const char *sql, std::string *error);
    bool migrate(std::string *error);
    sqlite3 *db_ = nullptr;
    std::string path_;
};

}  // namespace adif::db
