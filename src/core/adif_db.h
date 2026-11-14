// The local database (Settings → Database): ADIF Lint's own SQLite file, holding local logbooks and the spots it
// recorded, with backup and restore. One file (ADIFLint.sqlite in the plugin's config folder unless chosen otherwise),
// opened by one connection used from one queue at a time.
//
// SQLite's C interface, as sqlite.org documents it (read 2026-11-08): sqlite3_open_v2 with READWRITE | CREATE
// (c3ref/open.html); PRAGMA journal_mode=WAL (wal.html) and foreign_keys; PRAGMA user_version for the schema's version
// (pragma.html); prepared statements bound with SQLITE_TRANSIENT (capi3ref.html), inside BEGIN IMMEDIATE transactions
// (lang_transaction.html); the online backup API, sqlite3_backup_init/step/finish, for backup and for restore
// (backup.html, c3ref/backup_finish.html). Nothing newer than SQLite 3.32 (macOS 11's) is used: no RETURNING, no STRICT.
#pragma once

#include "adif_profiles.h"
#include "adif_spots.h"

#include <functional>
#include <string>
#include <utility>
#include <vector>

struct sqlite3;

namespace adif::db {

constexpr int kSchemaVersion = 3;  // 2 added Sync's outbox; 3 the QSOs each local log source has shown

struct Logbook {
    long long id = 0;
    std::string name, callsign, created, notes;
    long long qsos = 0;
    std::string lastQso;  // its newest QSO's date, YYYYMMDD; "" none
};

struct AddResult {
    size_t added = 0, duplicates = 0;  // a QSO the logbook has already (same identity) is a duplicate, left as it was
};

// What a backup file holds, read without changing it.
struct BackupInfo {
    int version = 0;
    long long logbooks = 0, qsos = 0, spots = 0;
    std::string created;  // when it was made (its meta table's "backedUp"), "" not said
};

// A QSO's identity in a logbook: CALL, QSO_DATE, TIME_ON to the minute, BAND and MODE, upper case ("K1AB|20261108|
// 1402|20M|FT8"); "" when it has no CALL or QSO_DATE.
std::string qsoKey(const FieldList &fields);

// ── Sync's outbox (docs/SYNC_PLAN.md, sections 5 and 6) ──
// The QSOs a Logs pipeline wrote into its log, each kept once per pipeline (by its identity), and what became of it at
// each of the pipeline's destinations ("account:qrz-logbook"): waiting, sent, or dropped (the service refused it, or the
// log says not to send it). Sync sends only what it took in itself, never a log's older QSOs. A sent QSO is marked in
// its log (the service's upload status Y) as soon as the log can be changed; `marked` says it has been.
enum class Delivery { Waiting = 0, Sent = 1, Dropped = 2 };
struct OutboxQso {
    long long id = 0;
    std::string pipeline, log, qkey, destination;
    FieldList fields;       // as the pipeline wrote it into the log
    long long arrived = 0;  // Unix seconds
    Delivery state = Delivery::Waiting;
    int tries = 0;
    long long retryAt = 0;  // a retry not before this; 0 none
    std::string note;       // the service's last word: why it was dropped, or the error before a retry
    bool marked = false;
};
struct OutboxCounts {
    long long waiting = 0, sent = 0, dropped = 0;
    long long oldestWaiting = 0, newestWaiting = 0;  // when they arrived; 0 none
    long long lastSent = 0;                          // 0 never
    long long retryAt = 0;                           // the soonest a waiting one may be retried; 0 none held back
};

class Database {
public:
    Database() = default;
    ~Database();
    Database(const Database &) = delete;
    Database &operator=(const Database &) = delete;

    // Opens the file, creating it and its tables when new, bringing an older schema up to date; false with *error (a
    // newer schema than this version knows is refused rather than changed).
    bool open(const std::string &path, std::string *error);
    void close();
    bool isOpen() const { return db_ != nullptr; }
    const std::string &path() const { return path_; }
    int schemaVersion();
    long long fileBytes() const;  // the file and its WAL

    // Logbooks.
    std::vector<Logbook> logbooks();
    long long createLogbook(const std::string &name, const std::string &callsign, const std::string &now, std::string *error);  // -1: refused
    bool renameLogbook(long long id, const std::string &name, std::string *error);
    bool deleteLogbook(long long id, std::string *error);  // with its QSOs

    // QSOs: each added once, by its identity; the whole record kept as ADIF.
    AddResult addQsos(long long logbook, const std::vector<FieldList> &records, const std::string &source, const std::string &now,
                      std::string *error);
    long long qsoCount(long long logbook);
    std::vector<FieldList> qsos(long long logbook);  // oldest first
    // The logbook as an ADIF file: a header naming it and ADIF Lint, then its records, oldest first.
    std::string exportAdif(long long logbook, const std::string &programVersion, const std::string &now);

    // Spots: each kept once (its source, key and time); the older ones removed.
    size_t addSpots(const std::vector<Spot> &spots, long long receivedAt, std::string *error);
    size_t pruneSpots(long long olderThan);  // Unix seconds; how many went
    long long spotCount();
    long long oldestSpot();  // Unix seconds; 0 none
    size_t clearSpots();

    // Sync's outbox. outboxAdd: QSOs `pipeline` wrote into `log`, waiting for each destination; one the pipeline has
    // already (its identity) is left as it was. Returns how many were new.
    size_t outboxAdd(const std::string &pipeline, const std::string &log, const std::vector<FieldList> &qsos,
                     const std::vector<std::string> &destinations, long long now, std::string *error);
    // Those waiting for a destination, oldest first, at most `limit`; with retryAt in the future too (the caller's planner
    // decides when).
    std::vector<OutboxQso> outboxWaiting(const std::string &pipeline, const std::string &destination, size_t limit);
    OutboxCounts outboxCounts(const std::string &pipeline, const std::string &destination);
    // What became of them: Sent or Dropped at `now` (note: the service's word), or Waiting again, a try counted, not
    // before retryAt.
    bool outboxSet(const std::vector<long long> &ids, const std::string &destination, Delivery state, const std::string &note,
                   long long now, long long retryAt, std::string *error);
    std::vector<OutboxQso> outboxUnmarked(const std::string &log);  // sent, not yet marked in `log`
    bool outboxMarked(const std::vector<std::pair<long long, std::string>> &idAndDestination, std::string *error);
    std::vector<std::string> outboxLogs();  // the logs with sent QSOs not yet marked
    // QSOs nothing waits for any more, arrived before `olderThan`; and everything of a pipeline that was removed.
    size_t outboxPrune(long long olderThan);
    size_t outboxForget(const std::string &pipeline);  // its seen QSOs too

    // A local log file a pipeline takes QSOs from: the QSOs it has shown (their identity), so that only the ones added
    // later are taken. seenNew: those of `keys` not seen yet, now marked seen. seenCount 0: the file's first look.
    long long seenCount(const std::string &pipeline, const std::string &source);
    std::vector<std::string> seenNew(const std::string &pipeline, const std::string &source, const std::vector<std::string> &keys,
                                     std::string *error);

    // Upkeep.
    bool integrityOk(std::string *problem);
    bool compact(std::string *error);  // VACUUM

    // Backup and restore, through SQLite's online backup API: a backup is a database file of its own.
    bool backupTo(const std::string &file, const std::string &now, const std::function<void(int remaining, int total)> &progress,
                  std::string *error);
    static bool readBackup(const std::string &file, BackupInfo *info, std::string *error);  // read-only; false: not ADIF Lint's
    // Replaces everything with the backup's contents (checked first: an ADIF Lint database this version can read).
    bool restoreFrom(const std::string &file, std::string *error);

private:
    bool exec(const char *sql, std::string *error);
    bool migrate(std::string *error);
    sqlite3 *db_ = nullptr;
    std::string path_;
};

}  // namespace adif::db
