// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The local database: see adif_db.h. Its parts: prepared statements and the schema of each version, opening (and bringing the
// schema up to date), the logbooks and their QSOs, Sync's outbox and the QSOs each source has shown, QSOs read and exported,
// the spots, upkeep, and backup and restore.
#include "adif_db.h"

#include "adif_capture.h"
#include "adif_edit.h"

#include <sqlite3.h>
#include <sys/stat.h>

#include <algorithm>
#include <cctype>
#include <climits>

namespace adif::db {
namespace {

std::string upper(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

std::string field(const FieldList &f, const char *name) {
    for (const auto &p : f)
        if (p.first == name) return p.second;
    return {};
}

std::string trim(const std::string &s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string::npos ? std::string() : s.substr(b, e - b + 1);
}

// MARK: - Statements and the schema

// A prepared statement, finalized when it goes out of scope.
class Stmt {
public:
    Stmt(sqlite3 *db, const char *sql) { ok_ = sqlite3_prepare_v2(db, sql, -1, &s_, nullptr) == SQLITE_OK; }
    ~Stmt() { sqlite3_finalize(s_); }
    Stmt(const Stmt &) = delete;
    Stmt &operator=(const Stmt &) = delete;
    bool ok() const { return ok_; }
    Stmt &text(int i, const std::string &v) {
        sqlite3_bind_text(s_, i, v.c_str(), (int)v.size(), SQLITE_TRANSIENT);
        return *this;
    }
    Stmt &integer(int i, long long v) {
        sqlite3_bind_int64(s_, i, v);
        return *this;
    }
    Stmt &real(int i, double v) {
        sqlite3_bind_double(s_, i, v);
        return *this;
    }
    Stmt &null(int i) {
        sqlite3_bind_null(s_, i);
        return *this;
    }
    int step() { return sqlite3_step(s_); }
    void reset() {
        sqlite3_reset(s_);
        sqlite3_clear_bindings(s_);
    }
    long long col(int i) { return sqlite3_column_int64(s_, i); }
    std::string str(int i) {
        const unsigned char *t = sqlite3_column_text(s_, i);
        return t ? std::string((const char *)t, (size_t)sqlite3_column_bytes(s_, i)) : std::string();
    }

private:
    sqlite3_stmt *s_ = nullptr;
    bool ok_ = false;
};

// The schema, version 1.
const char *const kSchema1 =
    "CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);"
    "CREATE TABLE IF NOT EXISTS logbooks("
    " id INTEGER PRIMARY KEY,"
    " name TEXT NOT NULL UNIQUE COLLATE NOCASE,"
    " callsign TEXT NOT NULL DEFAULT '',"
    " created TEXT NOT NULL,"
    " notes TEXT NOT NULL DEFAULT '');"
    "CREATE TABLE IF NOT EXISTS qsos("
    " id INTEGER PRIMARY KEY,"
    " logbook INTEGER NOT NULL REFERENCES logbooks(id) ON DELETE CASCADE,"
    " qkey TEXT NOT NULL,"
    " call TEXT NOT NULL, qso_date TEXT NOT NULL, time_on TEXT NOT NULL,"
    " band TEXT NOT NULL DEFAULT '', mode TEXT NOT NULL DEFAULT '', freq TEXT NOT NULL DEFAULT '',"
    " station_callsign TEXT NOT NULL DEFAULT '', gridsquare TEXT NOT NULL DEFAULT '',"
    " adif TEXT NOT NULL,"
    " source TEXT NOT NULL DEFAULT '',"
    " added TEXT NOT NULL,"
    " UNIQUE(logbook, qkey));"
    "CREATE INDEX IF NOT EXISTS qsos_call ON qsos(logbook, call);"
    "CREATE INDEX IF NOT EXISTS qsos_date ON qsos(logbook, qso_date);"
    "CREATE TABLE IF NOT EXISTS spots("
    " id INTEGER PRIMARY KEY,"
    " received INTEGER NOT NULL,"
    " spotted INTEGER NOT NULL,"
    " source TEXT NOT NULL, skey TEXT NOT NULL,"
    " call TEXT NOT NULL, khz TEXT NOT NULL DEFAULT '', band TEXT NOT NULL DEFAULT '', mode TEXT NOT NULL DEFAULT '',"
    " program TEXT NOT NULL DEFAULT '', refs TEXT NOT NULL DEFAULT '', spotter TEXT NOT NULL DEFAULT '',"
    " grid TEXT NOT NULL DEFAULT '', spotter_grid TEXT NOT NULL DEFAULT '', comment TEXT NOT NULL DEFAULT '',"
    " snr INTEGER,"
    " UNIQUE(source, skey, spotted));"
    "CREATE INDEX IF NOT EXISTS spots_received ON spots(received);"
    "CREATE INDEX IF NOT EXISTS spots_call ON spots(call);";

// Version 2: Sync's outbox (adif_db.h). A delivery's state is Delivery's number.
const char *const kSchema2 =
    "CREATE TABLE IF NOT EXISTS outbox("
    " id INTEGER PRIMARY KEY,"
    " pipeline TEXT NOT NULL, log TEXT NOT NULL, qkey TEXT NOT NULL,"
    " adif TEXT NOT NULL,"
    " arrived INTEGER NOT NULL,"
    " UNIQUE(pipeline, qkey));"
    "CREATE TABLE IF NOT EXISTS deliveries("
    " outbox INTEGER NOT NULL REFERENCES outbox(id) ON DELETE CASCADE,"
    " destination TEXT NOT NULL,"
    " state INTEGER NOT NULL DEFAULT 0,"
    " tries INTEGER NOT NULL DEFAULT 0,"
    " retry_at INTEGER NOT NULL DEFAULT 0,"
    " note TEXT NOT NULL DEFAULT '',"
    " done_at INTEGER NOT NULL DEFAULT 0,"
    " marked INTEGER NOT NULL DEFAULT 0,"
    " PRIMARY KEY(outbox, destination));"
    "CREATE INDEX IF NOT EXISTS deliveries_state ON deliveries(destination, state);";

// Version 3: the QSOs each local log source of a pipeline has shown.
const char *const kSchema3 =
    "CREATE TABLE IF NOT EXISTS seen("
    " pipeline TEXT NOT NULL, source TEXT NOT NULL, qkey TEXT NOT NULL,"
    " PRIMARY KEY(pipeline, source, qkey));";

}  // namespace

std::string qsoKey(const FieldList &fields) {
    std::string call = upper(trim(field(fields, "CALL"))), date = trim(field(fields, "QSO_DATE"));
    if (call.empty() || date.empty()) return {};
    std::string time = trim(field(fields, "TIME_ON")).substr(0, 4);
    return call + "|" + date + "|" + time + "|" + upper(trim(field(fields, "BAND"))) + "|" + upper(trim(field(fields, "MODE")));
}

// MARK: - Opening

Database::~Database() { close(); }

bool Database::exec(const char *sql, std::string *error) {
    char *msg = nullptr;
    if (sqlite3_exec(db_, sql, nullptr, nullptr, &msg) == SQLITE_OK) return true;
    if (error) *error = msg ? msg : sqlite3_errmsg(db_);
    sqlite3_free(msg);
    return false;
}

bool Database::open(const std::string &path, std::string *error) {
    close();
    if (sqlite3_open_v2(path.c_str(), &db_, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nullptr) != SQLITE_OK) {
        if (error) *error = db_ ? sqlite3_errmsg(db_) : "can't open the database";
        close();
        return false;
    }
    path_ = path;
    sqlite3_busy_timeout(db_, 5000);
    // Write-ahead logging (readers don't block the writer), and logbooks' QSOs removed with them.
    if (!exec("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;", error) || !migrate(error)) {
        close();
        return false;
    }
    return true;
}

void Database::close() {
    if (db_) sqlite3_close(db_);
    db_ = nullptr;
    path_.clear();
}

int Database::schemaVersion() {
    if (!db_) return 0;
    Stmt s(db_, "PRAGMA user_version;");
    return s.ok() && s.step() == SQLITE_ROW ? (int)s.col(0) : 0;
}

bool Database::migrate(std::string *error) {
    int v = schemaVersion();
    if (v > kSchemaVersion) {
        if (error)
            *error = "it was made by a newer ADIF Lint (schema " + std::to_string(v) + "); this version reads up to " +
                     std::to_string(kSchemaVersion);
        return false;
    }
    if (v == kSchemaVersion) return true;
    // Each version's step from the one before, each in its own transaction.
    const char *const steps[] = {kSchema1, kSchema2, kSchema3};
    for (int to = v + 1; to <= kSchemaVersion; ++to) {
        std::string bump = "PRAGMA user_version = " + std::to_string(to) + ";";
        if (!exec("BEGIN IMMEDIATE;", error)) return false;
        if (!exec(steps[to - 1], error) || !exec(bump.c_str(), error)) {
            exec("ROLLBACK;", nullptr);
            return false;
        }
        if (!exec("COMMIT;", error)) return false;
    }
    return true;
}

long long Database::fileBytes() const {
    long long total = 0;
    for (const std::string &p : {path_, path_ + "-wal"}) {
        struct stat st{};
        if (!p.empty() && stat(p.c_str(), &st) == 0) total += (long long)st.st_size;
    }
    return total;
}

// MARK: - Logbooks and QSOs

std::vector<Logbook> Database::logbooks() {
    std::vector<Logbook> out;
    if (!db_) return out;
    Stmt s(db_,
           "SELECT l.id, l.name, l.callsign, l.created, l.notes, COUNT(q.id), COALESCE(MAX(q.qso_date), '') "
           "FROM logbooks l LEFT JOIN qsos q ON q.logbook = l.id GROUP BY l.id ORDER BY l.name COLLATE NOCASE;");
    while (s.ok() && s.step() == SQLITE_ROW) {
        Logbook l;
        l.id = s.col(0), l.name = s.str(1), l.callsign = s.str(2), l.created = s.str(3), l.notes = s.str(4), l.qsos = s.col(5),
        l.lastQso = s.str(6);
        out.push_back(std::move(l));
    }
    return out;
}

long long Database::createLogbook(const std::string &name, const std::string &callsign, const std::string &now, std::string *error) {
    std::string n = trim(name);
    if (!db_ || n.empty()) {
        if (error) *error = "a logbook needs a name";
        return -1;
    }
    Stmt s(db_, "INSERT INTO logbooks(name, callsign, created) VALUES(?1, ?2, ?3) ON CONFLICT(name) DO NOTHING;");
    s.text(1, n).text(2, upper(trim(callsign))).text(3, now);
    if (!s.ok() || s.step() != SQLITE_DONE) {
        if (error) *error = sqlite3_errmsg(db_);
        return -1;
    }
    if (sqlite3_changes(db_) == 0) {
        if (error) *error = "there is a logbook named " + n + " already";
        return -1;
    }
    return sqlite3_last_insert_rowid(db_);
}

bool Database::renameLogbook(long long id, const std::string &name, std::string *error) {
    std::string n = trim(name);
    if (!db_ || n.empty()) {
        if (error) *error = "a logbook needs a name";
        return false;
    }
    Stmt s(db_, "UPDATE logbooks SET name = ?1 WHERE id = ?2;");
    s.text(1, n).integer(2, id);
    if (!s.ok() || s.step() != SQLITE_DONE) {
        if (error)
            *error = sqlite3_extended_errcode(db_) == SQLITE_CONSTRAINT_UNIQUE ? "there is a logbook named " + n + " already" : sqlite3_errmsg(db_);
        return false;
    }
    return true;
}

bool Database::deleteLogbook(long long id, std::string *error) {
    if (!db_) return false;
    Stmt s(db_, "DELETE FROM logbooks WHERE id = ?1;");
    s.integer(1, id);
    if (!s.ok() || s.step() != SQLITE_DONE) {
        if (error) *error = sqlite3_errmsg(db_);
        return false;
    }
    return true;
}

AddResult Database::addQsos(long long logbook, const std::vector<FieldList> &records, const std::string &source, const std::string &now,
                            std::string *error) {
    AddResult r;
    if (!db_ || !exec("BEGIN IMMEDIATE;", error)) return r;
    Stmt s(db_,
           "INSERT INTO qsos(logbook, qkey, call, qso_date, time_on, band, mode, freq, station_callsign, gridsquare, adif, source, added) "
           "VALUES(?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13) ON CONFLICT(logbook, qkey) DO NOTHING;");
    for (const FieldList &f : records) {
        std::string key = qsoKey(f);
        if (key.empty()) continue;  // no call or date: not a QSO to keep
        std::string adifText = buildRecord(f, Layout::RecordPerLine, "\n", LengthUnit::Bytes, true).text;
        s.integer(1, logbook)
            .text(2, key)
            .text(3, upper(trim(field(f, "CALL"))))
            .text(4, trim(field(f, "QSO_DATE")))
            .text(5, trim(field(f, "TIME_ON")))
            .text(6, trim(field(f, "BAND")))
            .text(7, upper(trim(field(f, "MODE"))))
            .text(8, trim(field(f, "FREQ")))
            .text(9, upper(trim(field(f, "STATION_CALLSIGN"))))
            .text(10, trim(field(f, "GRIDSQUARE")))
            .text(11, adifText)
            .text(12, source)
            .text(13, now);
        if (s.step() != SQLITE_DONE) {
            if (error) *error = sqlite3_errmsg(db_);
            exec("ROLLBACK;", nullptr);
            return AddResult();
        }
        (sqlite3_changes(db_) ? r.added : r.duplicates)++;
        s.reset();
    }
    if (!exec("COMMIT;", error)) return AddResult();
    return r;
}

long long Database::qsoCount(long long logbook) {
    if (!db_) return 0;
    Stmt s(db_, "SELECT COUNT(*) FROM qsos WHERE logbook = ?1;");
    s.integer(1, logbook);
    return s.ok() && s.step() == SQLITE_ROW ? s.col(0) : 0;
}

// MARK: - Sync's outbox

size_t Database::outboxAdd(const std::string &pipeline, const std::string &log, const std::vector<FieldList> &qsos,
                           const std::vector<std::string> &destinations, long long now, std::string *error) {
    size_t added = 0;
    if (!db_ || !exec("BEGIN IMMEDIATE;", error)) return 0;
    Stmt ins(db_, "INSERT INTO outbox(pipeline, log, qkey, adif, arrived) VALUES(?1, ?2, ?3, ?4, ?5) ON CONFLICT(pipeline, qkey) DO NOTHING;");
    Stmt dest(db_, "INSERT INTO deliveries(outbox, destination) VALUES(?1, ?2) ON CONFLICT(outbox, destination) DO NOTHING;");
    for (const FieldList &f : qsos) {
        std::string key = qsoKey(f);
        if (key.empty()) continue;
        ins.text(1, pipeline).text(2, log).text(3, key).text(4, buildRecord(f, Layout::RecordPerLine, "\n", LengthUnit::Bytes, true).text)
            .integer(5, now);
        if (ins.step() != SQLITE_DONE) {
            if (error) *error = sqlite3_errmsg(db_);
            exec("ROLLBACK;", nullptr);
            return 0;
        }
        bool fresh = sqlite3_changes(db_) > 0;
        long long id = sqlite3_last_insert_rowid(db_);
        ins.reset();
        if (!fresh) continue;
        ++added;
        for (const std::string &d : destinations) {
            dest.integer(1, id).text(2, d);
            if (dest.step() != SQLITE_DONE) {
                if (error) *error = sqlite3_errmsg(db_);
                exec("ROLLBACK;", nullptr);
                return 0;
            }
            dest.reset();
        }
    }
    if (!exec("COMMIT;", error)) return 0;
    return added;
}

namespace {
// The columns outboxWaiting and outboxUnmarked read, in this order.
const char *const kOutboxColumns =
    "SELECT o.id, o.pipeline, o.log, o.qkey, o.adif, o.arrived, d.destination, d.state, d.tries, d.retry_at, d.note, d.marked "
    "FROM deliveries d JOIN outbox o ON o.id = d.outbox ";
}  // namespace

static OutboxQso outboxRow(Stmt &s) {
    OutboxQso q;
    q.id = s.col(0), q.pipeline = s.str(1), q.log = s.str(2), q.qkey = s.str(3);
    std::vector<CapturedQso> parsed = parseAdifPayload(s.str(4), "outbox");
    if (!parsed.empty()) q.fields = std::move(parsed[0].fields);
    q.arrived = s.col(5), q.destination = s.str(6), q.state = (Delivery)s.col(7), q.tries = (int)s.col(8), q.retryAt = s.col(9);
    q.note = s.str(10), q.marked = s.col(11) != 0;
    return q;
}

std::vector<OutboxQso> Database::outboxWaiting(const std::string &pipeline, const std::string &destination, size_t limit) {
    std::vector<OutboxQso> out;
    if (!db_) return out;
    std::string sql = std::string(kOutboxColumns) + "WHERE o.pipeline = ?1 AND d.destination = ?2 AND d.state = 0 ORDER BY o.arrived, o.id LIMIT ?3;";
    Stmt s(db_, sql.c_str());
    s.text(1, pipeline).text(2, destination).integer(3, (long long)std::min<size_t>(limit, (size_t)LLONG_MAX));
    while (s.ok() && s.step() == SQLITE_ROW) out.push_back(outboxRow(s));
    return out;
}

OutboxCounts Database::outboxCounts(const std::string &pipeline, const std::string &destination) {
    OutboxCounts c;
    if (!db_) return c;
    Stmt s(db_,
           "SELECT SUM(d.state = 0), SUM(d.state = 1), SUM(d.state = 2), "
           " MIN(CASE WHEN d.state = 0 THEN o.arrived END), MAX(CASE WHEN d.state = 0 THEN o.arrived END), "
           " MAX(CASE WHEN d.state = 1 THEN d.done_at END), MIN(CASE WHEN d.state = 0 AND d.retry_at > 0 THEN d.retry_at END) "
           "FROM deliveries d JOIN outbox o ON o.id = d.outbox WHERE o.pipeline = ?1 AND d.destination = ?2;");
    s.text(1, pipeline).text(2, destination);
    if (s.ok() && s.step() == SQLITE_ROW)
        c.waiting = s.col(0), c.sent = s.col(1), c.dropped = s.col(2), c.oldestWaiting = s.col(3), c.newestWaiting = s.col(4),
        c.lastSent = s.col(5), c.retryAt = s.col(6);
    return c;
}

bool Database::outboxSet(const std::vector<long long> &ids, const std::string &destination, Delivery state, const std::string &note,
                         long long now, long long retryAt, std::string *error) {
    if (!db_ || !exec("BEGIN IMMEDIATE;", error)) return false;
    Stmt s(db_, state == Delivery::Waiting
                    ? "UPDATE deliveries SET tries = tries + 1, retry_at = ?3, note = ?4 WHERE outbox = ?1 AND destination = ?2;"
                    : "UPDATE deliveries SET state = ?5, note = ?4, done_at = ?6, retry_at = 0 WHERE outbox = ?1 AND destination = ?2;");
    for (long long id : ids) {
        s.integer(1, id).text(2, destination).integer(3, retryAt).text(4, note);
        if (state != Delivery::Waiting) s.integer(5, (long long)state).integer(6, now);
        if (s.step() != SQLITE_DONE) {
            if (error) *error = sqlite3_errmsg(db_);
            exec("ROLLBACK;", nullptr);
            return false;
        }
        s.reset();
    }
    return exec("COMMIT;", error);
}

std::vector<OutboxQso> Database::outboxUnmarked(const std::string &log) {
    std::vector<OutboxQso> out;
    if (!db_) return out;
    std::string sql = std::string(kOutboxColumns) + "WHERE o.log = ?1 AND d.state = 1 AND d.marked = 0 ORDER BY o.arrived, o.id;";
    Stmt s(db_, sql.c_str());
    s.text(1, log);
    while (s.ok() && s.step() == SQLITE_ROW) out.push_back(outboxRow(s));
    return out;
}

bool Database::outboxMarked(const std::vector<std::pair<long long, std::string>> &idAndDestination, std::string *error) {
    if (!db_ || !exec("BEGIN IMMEDIATE;", error)) return false;
    Stmt s(db_, "UPDATE deliveries SET marked = 1 WHERE outbox = ?1 AND destination = ?2;");
    for (const auto &[id, destination] : idAndDestination) {
        s.integer(1, id).text(2, destination);
        if (s.step() != SQLITE_DONE) {
            if (error) *error = sqlite3_errmsg(db_);
            exec("ROLLBACK;", nullptr);
            return false;
        }
        s.reset();
    }
    return exec("COMMIT;", error);
}

std::vector<std::string> Database::outboxLogs() {
    std::vector<std::string> out;
    if (!db_) return out;
    Stmt s(db_, "SELECT DISTINCT o.log FROM deliveries d JOIN outbox o ON o.id = d.outbox WHERE d.state = 1 AND d.marked = 0 ORDER BY o.log;");
    while (s.ok() && s.step() == SQLITE_ROW) out.push_back(s.str(0));
    return out;
}

size_t Database::outboxPrune(long long olderThan) {
    if (!db_) return 0;
    Stmt s(db_,
           "DELETE FROM outbox WHERE arrived < ?1 AND NOT EXISTS("
           " SELECT 1 FROM deliveries d WHERE d.outbox = outbox.id AND (d.state = 0 OR (d.state = 1 AND d.marked = 0)));");
    s.integer(1, olderThan);
    return s.ok() && s.step() == SQLITE_DONE ? (size_t)sqlite3_changes(db_) : 0;
}

size_t Database::outboxForget(const std::string &pipeline) {
    if (!db_) return 0;
    {
        Stmt seen(db_, "DELETE FROM seen WHERE pipeline = ?1;");
        seen.text(1, pipeline);
        if (seen.ok()) seen.step();
    }
    Stmt s(db_, "DELETE FROM outbox WHERE pipeline = ?1;");
    s.text(1, pipeline);
    return s.ok() && s.step() == SQLITE_DONE ? (size_t)sqlite3_changes(db_) : 0;
}

long long Database::seenCount(const std::string &pipeline, const std::string &source) {
    if (!db_) return 0;
    Stmt s(db_, "SELECT COUNT(*) FROM seen WHERE pipeline = ?1 AND source = ?2;");
    s.text(1, pipeline).text(2, source);
    return s.ok() && s.step() == SQLITE_ROW ? s.col(0) : 0;
}

std::vector<std::string> Database::seenNew(const std::string &pipeline, const std::string &source, const std::vector<std::string> &keys,
                                           std::string *error) {
    std::vector<std::string> fresh;
    if (!db_ || !exec("BEGIN IMMEDIATE;", error)) return fresh;
    Stmt s(db_, "INSERT INTO seen(pipeline, source, qkey) VALUES(?1, ?2, ?3) ON CONFLICT DO NOTHING;");
    for (const std::string &k : keys) {
        if (k.empty()) continue;
        s.text(1, pipeline).text(2, source).text(3, k);
        if (s.step() != SQLITE_DONE) {
            if (error) *error = sqlite3_errmsg(db_);
            exec("ROLLBACK;", nullptr);
            return {};
        }
        if (sqlite3_changes(db_) > 0) fresh.push_back(k);
        s.reset();
    }
    if (!exec("COMMIT;", error)) return {};
    return fresh;
}

// MARK: - QSOs read and exported

std::vector<FieldList> Database::qsos(long long logbook) {
    std::vector<FieldList> out;
    if (!db_) return out;
    Stmt s(db_, "SELECT adif FROM qsos WHERE logbook = ?1 ORDER BY qso_date, time_on, id;");
    s.integer(1, logbook);
    while (s.ok() && s.step() == SQLITE_ROW)
        for (CapturedQso &q : parseAdifPayload(s.str(0), "database")) out.push_back(std::move(q.fields));
    return out;
}

std::string Database::exportAdif(long long logbook, const std::string &programVersion, const std::string &now) {
    std::string name;
    for (const Logbook &l : logbooks())
        if (l.id == logbook) name = l.name;
    auto spec = [](const char *n, const std::string &v) { return "<" + std::string(n) + ":" + std::to_string(v.size()) + ">" + v + "\n"; };
    std::string out = "ADIF Lint local logbook: " + name + "\n" + spec("ADIF_VER", "3.1.7") + spec("PROGRAMID", "ADIF Lint") +
                      spec("PROGRAMVERSION", programVersion) + spec("CREATED_TIMESTAMP", now) + "<EOH>\n";
    if (!db_) return out;
    Stmt s(db_, "SELECT adif FROM qsos WHERE logbook = ?1 ORDER BY qso_date, time_on, id;");
    s.integer(1, logbook);
    while (s.ok() && s.step() == SQLITE_ROW) {
        std::string record = s.str(0);  // kept with its own line break (addQsos): one is written, not two
        while (!record.empty() && (record.back() == '\n' || record.back() == '\r')) record.pop_back();
        out += record + "\n";
    }
    return out;
}

// MARK: - Spots

size_t Database::addSpots(const std::vector<Spot> &spots, long long receivedAt, std::string *error) {
    size_t added = 0;
    if (!db_ || spots.empty() || !exec("BEGIN IMMEDIATE;", error)) return 0;
    Stmt s(db_,
           "INSERT INTO spots(received, spotted, source, skey, call, khz, band, mode, program, refs, spotter, grid, spotter_grid, comment, snr) "
           "VALUES(?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15) ON CONFLICT(source, skey, spotted) DO NOTHING;");
    for (const Spot &sp : spots) {
        if (sp.activator.empty()) continue;
        std::string refs;
        for (const std::string &r : sp.refs) refs += (refs.empty() ? "" : ",") + r;
        long long spotted = sp.epoch > 0 ? sp.epoch : receivedAt;
        s.integer(1, receivedAt)
            .integer(2, spotted)
            .text(3, spotSourceName(sp.source))
            .text(4, sp.key.empty() ? sp.activator + "|" + sp.khz + "|" + sp.mode : sp.key)
            .text(5, sp.activator)
            .text(6, sp.khz)
            .text(7, sp.band)
            .text(8, sp.mode)
            .text(9, sp.program)
            .text(10, refs)
            .text(11, sp.spotter)
            .text(12, sp.grid)
            .text(13, sp.spotterGrid)
            .text(14, sp.comments);
        if (sp.hasSnr) s.integer(15, sp.snr);
        else s.null(15);
        if (s.step() != SQLITE_DONE) {
            if (error) *error = sqlite3_errmsg(db_);
            exec("ROLLBACK;", nullptr);
            return 0;
        }
        added += (size_t)sqlite3_changes(db_);
        s.reset();
    }
    if (!exec("COMMIT;", error)) return 0;
    return added;
}

size_t Database::pruneSpots(long long olderThan) {
    if (!db_) return 0;
    Stmt s(db_, "DELETE FROM spots WHERE received < ?1;");
    s.integer(1, olderThan);
    return s.ok() && s.step() == SQLITE_DONE ? (size_t)sqlite3_changes(db_) : 0;
}

long long Database::spotCount() {
    if (!db_) return 0;
    Stmt s(db_, "SELECT COUNT(*) FROM spots;");
    return s.ok() && s.step() == SQLITE_ROW ? s.col(0) : 0;
}

long long Database::oldestSpot() {
    if (!db_) return 0;
    Stmt s(db_, "SELECT COALESCE(MIN(received), 0) FROM spots;");
    return s.ok() && s.step() == SQLITE_ROW ? s.col(0) : 0;
}

size_t Database::clearSpots() { return pruneSpots(LLONG_MAX); }

// MARK: - Upkeep

bool Database::integrityOk(std::string *problem) {
    if (!db_) return false;
    Stmt s(db_, "PRAGMA integrity_check;");
    std::string first = s.ok() && s.step() == SQLITE_ROW ? s.str(0) : "can't check";
    if (first == "ok") return true;
    if (problem) *problem = first;
    return false;
}

bool Database::compact(std::string *error) { return db_ && exec("VACUUM;", error); }

// MARK: - Backup and restore

bool Database::backupTo(const std::string &file, const std::string &now, const std::function<void(int, int)> &progress, std::string *error) {
    if (!db_) return false;
    sqlite3 *dest = nullptr;
    if (sqlite3_open_v2(file.c_str(), &dest, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nullptr) != SQLITE_OK) {
        if (error) *error = dest ? sqlite3_errmsg(dest) : "can't create the backup";
        sqlite3_close(dest);
        return false;
    }
    int rc = SQLITE_ERROR;
    if (sqlite3_backup *b = sqlite3_backup_init(dest, "main", db_, "main")) {
        // A few pages at a time, so writers aren't held up for long (backup.html, its second example).
        do {
            rc = sqlite3_backup_step(b, 64);
            if (progress) progress(sqlite3_backup_remaining(b), sqlite3_backup_pagecount(b));
            if (rc == SQLITE_BUSY || rc == SQLITE_LOCKED) sqlite3_sleep(50);
        } while (rc == SQLITE_OK || rc == SQLITE_BUSY || rc == SQLITE_LOCKED);
        sqlite3_backup_finish(b);
    }
    bool ok = rc == SQLITE_DONE;
    if (ok) {  // when it was made, in the copy itself
        sqlite3_stmt *s = nullptr;
        if (sqlite3_prepare_v2(dest, "INSERT INTO meta(key, value) VALUES('backedUp', ?1) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
                               -1, &s, nullptr) == SQLITE_OK) {
            sqlite3_bind_text(s, 1, now.c_str(), (int)now.size(), SQLITE_TRANSIENT);
            sqlite3_step(s);
        }
        sqlite3_finalize(s);
    } else if (error) {
        *error = sqlite3_errmsg(dest);
    }
    sqlite3_close(dest);
    return ok;
}

bool Database::readBackup(const std::string &file, BackupInfo *info, std::string *error) {
    sqlite3 *b = nullptr;
    if (sqlite3_open_v2(file.c_str(), &b, SQLITE_OPEN_READONLY, nullptr) != SQLITE_OK) {
        if (error) *error = b ? sqlite3_errmsg(b) : "can't open it";
        sqlite3_close(b);
        return false;
    }
    auto one = [&](const char *sql, std::string *text) -> long long {
        sqlite3_stmt *s = nullptr;
        long long v = -1;
        if (sqlite3_prepare_v2(b, sql, -1, &s, nullptr) == SQLITE_OK && sqlite3_step(s) == SQLITE_ROW) {
            v = sqlite3_column_int64(s, 0);
            if (text && sqlite3_column_text(s, 0)) *text = (const char *)sqlite3_column_text(s, 0);
        }
        sqlite3_finalize(s);
        return v;
    };
    BackupInfo i;
    i.version = (int)one("PRAGMA user_version;", nullptr);
    i.logbooks = one("SELECT COUNT(*) FROM logbooks;", nullptr);
    i.qsos = one("SELECT COUNT(*) FROM qsos;", nullptr);
    i.spots = one("SELECT COUNT(*) FROM spots;", nullptr);
    one("SELECT value FROM meta WHERE key = 'backedUp';", &i.created);
    sqlite3_close(b);
    if (i.version <= 0 || i.logbooks < 0 || i.qsos < 0 || i.spots < 0) {
        if (error) *error = "it isn't an ADIF Lint database";
        return false;
    }
    if (i.version > kSchemaVersion) {
        if (error) *error = "it was made by a newer ADIF Lint (schema " + std::to_string(i.version) + ")";
        return false;
    }
    if (info) *info = i;
    return true;
}

bool Database::restoreFrom(const std::string &file, std::string *error) {
    if (!db_) return false;
    BackupInfo info;
    if (!readBackup(file, &info, error)) return false;
    sqlite3 *src = nullptr;
    if (sqlite3_open_v2(file.c_str(), &src, SQLITE_OPEN_READONLY, nullptr) != SQLITE_OK) {
        if (error) *error = src ? sqlite3_errmsg(src) : "can't open it";
        sqlite3_close(src);
        return false;
    }
    int rc = SQLITE_ERROR;
    if (sqlite3_backup *b = sqlite3_backup_init(db_, "main", src, "main")) {
        rc = sqlite3_backup_step(b, -1);  // all at once: the destination is ours
        sqlite3_backup_finish(b);
    }
    bool ok = rc == SQLITE_DONE;
    if (!ok && error) *error = sqlite3_errmsg(db_);
    sqlite3_close(src);
    if (ok) ok = migrate(error);  // an older backup brought up to date
    return ok;
}

}  // namespace adif::db
