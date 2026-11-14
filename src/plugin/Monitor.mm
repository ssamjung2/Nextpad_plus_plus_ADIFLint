#import "Monitor.h"
#import "Applications.h"
#import "L10n.h"

#import "PluginHost.h"
#import "Radio.h"
#import "Spots.h"
#import "Sync.h"
#import "ToolWindow.h"
#import "Workspace.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "adif_capture.h"
#include "adif_tools.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <cstring>
#include <ctime>
#include <deque>
#include <map>
#include <memory>

using namespace adifhost;

namespace monitor {
namespace {

constexpr size_t kMaxMessage = 64 * 1024;  // a datagram, or what one TCP connection may send
constexpr size_t kMaxTcpClients = 4;
constexpr double kTcpIdleSeconds = 30;
constexpr int kMaxPerSecond = 20;          // messages per source; more are dropped
constexpr double kWsjtxPairSeconds = 1.5;  // QSO Logged waits this long for its Logged ADIF
constexpr size_t kMaxRows = 500;
constexpr double kPollSeconds = 2;
constexpr off_t kMaxFileRead = 8 << 20;

using adif::apps::Protocol;

bool remoteAllowed() { return setting("monitorRemote") == "1"; }
std::string target() { return setting("monitorTarget"); }
std::string baseName(const std::string &p) {
    size_t slash = p.find_last_of('/');
    return slash == std::string::npos ? p : p.substr(slash + 1);
}
std::vector<std::string> split(const std::string &s, char sep) {
    std::vector<std::string> out;
    size_t b = 0;
    while (b <= s.size()) {
        size_t e = s.find(sep, b);
        if (e == std::string::npos) e = s.size();
        if (e > b) out.push_back(s.substr(b, e - b));
        b = e + 1;
    }
    return out;
}
std::string join(const std::vector<std::string> &v, const char *sep) {
    std::string out;
    for (const std::string &s : v) out += (out.empty() ? "" : sep) + s;
    return out;
}
// The files the applications watch (switched on, with a file), and which application watches each.
std::vector<std::pair<std::string, std::string>> watchedFileApps() {
    std::vector<std::pair<std::string, std::string>> out;
    for (const adif::apps::Instance &i : applications::instances()) {
        const adif::apps::App *a = adif::apps::find(i.app);
        if (i.on && a && a->protocol == Protocol::FileWatch && !i.path.empty()) out.emplace_back(i.path, i.id);
    }
    return out;
}
std::vector<std::string> watchedFiles() {
    std::vector<std::string> out;
    for (const auto &f : watchedFileApps()) out.push_back(f.first);
    return out;
}

// ── State ──

struct Listener {
    adif::apps::Listener spec;  // its protocol, port and multicast group, and the applications it serves
    std::string name;           // what the headline calls it: its programs ("WSJT-X, JTDX")
    int fd = -1;
    dispatch_source_t source = nil;
    std::string status;
    int severity = -1;
    size_t messages = 0;
    double windowStart = 0;
    int windowCount = 0;
};
struct TcpClient {
    int fd = -1;
    dispatch_source_t read = nil, idle = nil;
    std::string buffer;
    double last = 0;
    std::weak_ptr<Listener> listener;
};
using ListenerRef = std::shared_ptr<Listener>;
struct Watch {
    std::string path;
    std::string app;  // the application watching it
    dispatch_source_t vnode = nil;
    ino_t inode = 0;
    off_t offset = 0;
    bool seen = false;  // the file existed when last looked at
    std::string status;
};
struct Row {
    std::string when, source, call, date, time, band, mode, result;
    int severity = -1;
    adif::CapturedQso qso;
    bool queued = false;
    std::string log;  // where it went
    int record = 0;
    std::string app;  // the application it came from (Settings → Applications)
};
struct Pending {
    uint64_t id = 0;
    adif::CapturedQso qso;
};

struct State {
    bool running = false;
    std::vector<ListenerRef> listeners;
    std::vector<std::shared_ptr<TcpClient>> clients;
    std::vector<std::shared_ptr<Watch>> watches;
    dispatch_source_t poll = nil;
    std::vector<in_addr_t> local;  // this Mac's addresses
    std::deque<Row> rows;          // newest first
    std::vector<Pending> pending;  // WSJT-X QSO Logged, waiting for its Logged ADIF
    uint64_t nextId = 1;
    std::deque<std::pair<std::string, double>> logged12;  // client|CALL of Logged ADIF messages, with when
    std::vector<adif::CapturedQso> memoryQueue;            // when the host has no config folder
    std::string note;  // the last thing that happened, for the status line
    int noteSeverity = -1;
    int closing = 0;  // listening sockets still closing: a restart waits for their ports
    bool startWhenClosed = false;

    ADIFToolWindow *w = nil;
    NSTextField *targetLabel = nil, *appsLabel = nil;
    NSStackView *sources = nil;      // All, then each application: the list's filter
    std::string sourcesKey;          // the applications the strip was built for
    std::string filter;              // the application whose rows show ("" all)
    std::vector<size_t> shown;       // the rows shown, as indexes into rows
    NSButton *autoStart = nil, *startStop = nil, *flush = nil;
    NSTextField *syncLine = nil;  // what Sync's online logbooks are doing
    NSButton *syncSend = nil;
} m;

double now() { return CFAbsoluteTimeGetCurrent(); }

std::string localTime() {
    time_t t = time(nullptr);
    struct tm tm{};
    localtime_r(&t, &tm);
    char buf[16];
    strftime(buf, sizeof buf, "%H:%M:%S", &tm);
    return buf;
}

std::string field(const adif::CapturedQso &q, const char *name) {
    for (const auto &f : q.fields)
        if (f.first == name) return f.second;
    return {};
}

std::vector<in_addr_t> localAddresses() {
    std::vector<in_addr_t> out;
    struct ifaddrs *list = nullptr;
    if (getifaddrs(&list) != 0) return out;
    for (struct ifaddrs *i = list; i; i = i->ifa_next)
        if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET) out.push_back(((sockaddr_in *)i->ifa_addr)->sin_addr.s_addr);
    freeifaddrs(list);
    return out;
}

bool isLocal(const sockaddr_in &a) {
    if ((ntohl(a.sin_addr.s_addr) >> 24) == 127) return true;
    return std::find(m.local.begin(), m.local.end(), a.sin_addr.s_addr) != m.local.end();
}

void refresh();
void route(std::vector<adif::CapturedQso> qsos, bool quietDuplicates);
void startAll();

// A listening socket's source was cancelled and its socket closed.
void listenerClosed() {
    if (--m.closing == 0 && m.startWhenClosed) {
        m.startWhenClosed = false;
        startAll();
    }
}

// ── The queue: QSOs waiting for their log, kept in a file so nothing is lost ──

std::string queuePath() {
    std::string dir = configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint-queue.adi";
}

std::vector<adif::CapturedQso> loadQueue() {
    std::string p = queuePath();
    if (p.empty()) return m.memoryQueue;
    NSData *d = [NSData dataWithContentsOfFile:ADIFString(p)];
    if (!d.length) return {};
    return adif::parseQueue(std::string((const char *)d.bytes, d.length));
}

void saveQueue(const std::vector<adif::CapturedQso> &q) {
    std::string p = queuePath();
    if (p.empty()) {
        m.memoryQueue = q;
        return;
    }
    if (q.empty()) {
        [[NSFileManager defaultManager] removeItemAtPath:ADIFString(p) error:nil];
        return;
    }
    std::string text = adif::queueText(q, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
    [[NSData dataWithBytes:text.data() length:text.size()] writeToFile:ADIFString(p) options:NSDataWritingAtomic error:nil];
}

size_t queuedCount() {
    std::string p = queuePath();
    if (p.empty()) return m.memoryQueue.size();
    if (![[NSFileManager defaultManager] fileExistsAtPath:ADIFString(p)]) return 0;
    return loadQueue().size();
}

// ── Writing to the logs: Sync Activity's own, or the one a QSO's Sync pipeline chose ──

std::string logOf(const adif::CapturedQso &q) { return q.log.empty() ? target() : q.log; }

enum class Where { Active, Disk, Queue };

Where whereTo(const std::string &t, std::string *why) {
    if (t.empty()) {
        *why = tr("no log chosen");
        return Where::Queue;
    }
    if (path() == t) return Where::Active;
    bool known = false;
    std::vector<std::string> open = openFiles(&known);
    if (!known) {
        *why = trf("{file} may be open in Nextpad++; switch to it", {{"file", baseName(t)}});
        return Where::Queue;
    }
    if (std::find(open.begin(), open.end(), t) != open.end()) {
        *why = trf("{file} is open in another tab; switch to it", {{"file", baseName(t)}});
        return Where::Queue;
    }
    return Where::Disk;
}

adif::CaptureFormat format(const std::string &eol, bool utf8) {
    adif::CaptureFormat f;
    f.eol = eol;
    f.unit = lengthUnit();
    f.utf8 = utf8;
    f.programVersion = ADIFLINT_VERSION;
    f.timestamp = utcNow("%Y%m%d %H%M%S");
    return f;
}

bool writeActive(const std::vector<adif::CapturedQso> &qsos, std::vector<adif::CaptureOutcome> *outs, std::string *why) {
    NppHandle h = scintilla();
    if (readOnly(h)) {
        *why = tr("the log is read-only");
        return false;
    }
    std::string before(text(h)), after = before;
    if (!adif::applyCaptured(after, qsos, format(eol(h), utf8(h)), outs, why)) return false;
    if (after != before) apply(h, {adif::minimalEdit(before, after)});
    return true;
}

bool writeDisk(const std::string &log, const std::vector<adif::CapturedQso> &qsos, std::vector<adif::CaptureOutcome> *outs, std::string *why) {
    NSString *file = ADIFString(log);
    std::string before;
    if ([[NSFileManager defaultManager] fileExistsAtPath:file]) {
        NSData *d = [NSData dataWithContentsOfFile:file];
        if (!d) {
            *why = trf("can't read {file}", {{"file", baseName(log)}});
            return false;
        }
        before.assign((const char *)d.bytes, d.length);
    }
    std::string after = before;
    if (!adif::applyCaptured(after, qsos, format(before.find("\r\n") != std::string::npos ? "\r\n" : "\n", true), outs, why))
        return false;
    if (after == before) return true;
    NSError *error = nil;
    if (![[NSData dataWithBytes:after.data() length:after.size()] writeToFile:file options:NSDataWritingAtomic error:&error]) {
        *why = trf("can't write {file}: {why}", {{"file", baseName(log)}, {"why", ADIFStd(error.localizedDescription ?: @"?")}});
        return false;
    }
    return true;
}

void addRow(const adif::CapturedQso &q, const std::string &result, int severity, bool queued = false, int record = 0) {
    Row r;
    r.when = localTime();
    r.source = q.source;
    r.app = q.app;
    r.call = field(q, "CALL");
    r.date = field(q, "QSO_DATE");
    r.time = field(q, "TIME_ON").substr(0, 4);
    r.band = field(q, "BAND");
    std::string sub = field(q, "SUBMODE");
    r.mode = sub.empty() ? field(q, "MODE") : sub;
    r.result = result;
    r.severity = severity;
    r.qso = q;
    r.queued = queued;
    r.log = logOf(q);
    r.record = record;
    m.rows.push_front(std::move(r));
    while (m.rows.size() > kMaxRows) m.rows.pop_back();
}

std::string outcomeText(const adif::CaptureOutcome &o, bool disk, int *severity) {
    std::string where = disk ? " " + tr("(in the file)") : "";
    *severity = 3;
    switch (o.result) {
        case adif::CaptureResult::Added: return trf("Added as record {n}", {{"n", std::to_string(o.record)}}) + where;
        case adif::CaptureResult::Replaced: return trf("Replaced record {n}", {{"n", std::to_string(o.record)}}) + where;
        case adif::CaptureResult::Deleted: return trf("Deleted record {n}", {{"n", std::to_string(o.record)}}) + where;
        case adif::CaptureResult::Duplicate: *severity = 0; return trf("Already in the log (record {n})", {{"n", std::to_string(o.record)}});
        case adif::CaptureResult::NotFound: *severity = 1; return tr("Not in the log, nothing to change");
    }
    return "";
}

// A row's result names the log when it isn't Sync Activity's own (a Sync pipeline's).
std::string inLog(const std::string &text, const std::string &log) {
    return log == target() ? text : text + " " + trf("in {file}", {{"file", baseName(log)}});
}

// Queued rows for `log` got written: say where.
void markQueuedRows(const std::vector<adif::CaptureOutcome> &outs, size_t count, bool disk, const std::string &log) {
    // The queue is in arrival order; rows are newest first.
    std::vector<Row *> queued;
    for (auto it = m.rows.rbegin(); it != m.rows.rend(); ++it)
        if (it->queued && it->log == log) queued.push_back(&*it);
    for (size_t i = 0; i < queued.size(); ++i) {
        queued[i]->queued = false;
        size_t k = i + (count > queued.size() ? count - queued.size() : 0);
        if (k < outs.size() && k < count) {
            queued[i]->result = inLog(outcomeText(outs[k], disk, &queued[i]->severity), log) + ", " + tr("from the queue");
            queued[i]->record = outs[k].record;
        } else {
            queued[i]->result = tr("Added from the queue");
            queued[i]->severity = 3;
        }
    }
}

// Add to the queue for `log`: not the same QSO as one already waiting for it, nor one the log's file has.
void enqueue(std::vector<adif::CapturedQso> &queue, const std::string &log, const std::vector<adif::CapturedQso> &qsos, const std::string &why,
             int severity, bool quietDuplicates) {
    std::vector<adif::Record> known;
    for (const adif::CapturedQso &q : queue) {
        if (logOf(q) != log) continue;
        adif::Record r;
        r.fields = q.fields;
        known.push_back(r);
    }
    if (!log.empty())
        if (NSData *d = [NSData dataWithContentsOfFile:ADIFString(log)]) {
            std::string t((const char *)d.bytes, d.length);
            adif::LintOptions opt;
            opt.buildModel = true;
            opt.maxDiagnostics = 0;
            adif::LintResult r = adif::lint(t, opt);
            for (adif::Record &rec : adif::records(t, r.model)) known.push_back(std::move(rec));
        }
    adif::DupeOptions dupe;
    for (const adif::CapturedQso &q : qsos) {
        adif::Record cand;
        cand.fields = q.fields;
        bool dup = false;
        if (q.kind == adif::CapturedQso::Kind::Add)
            for (const adif::Record &k : known) dup = dup || adif::sameQso(k, cand, dupe);
        if (dup) {
            if (!quietDuplicates) addRow(q, tr("Already waiting or in the log"), 0);
            continue;
        }
        queue.push_back(q);
        known.push_back(cand);
        addRow(q, trf("Queued: {why}", {{"why", why}}), severity, true);
    }
}

// Write the queue and these QSOs to their logs (each to its own: Sync Activity's, or a pipeline's), or queue them with
// the reason. QSOs a pipeline took that were added go on to Sync (its logbooks and accounts).
void deliver(const std::vector<adif::CapturedQso> &qsos, bool quietDuplicates) {
    std::vector<adif::CapturedQso> queue = loadQueue();
    if (qsos.empty() && queue.empty()) return;
    std::vector<std::string> logs;  // in the order first met: the queue's, then the new ones'
    for (const std::vector<adif::CapturedQso> *list : {(const std::vector<adif::CapturedQso> *)&queue, &qsos})
        for (const adif::CapturedQso &q : *list)
            if (std::find(logs.begin(), logs.end(), logOf(q)) == logs.end()) logs.push_back(logOf(q));
    std::vector<adif::CapturedQso> stay;  // still queued after this
    size_t added = 0, waiting = 0;
    std::string lastLog, waitWhy, failWhy;
    for (const std::string &log : logs) {
        std::vector<adif::CapturedQso> fromQueue, fresh;
        for (const adif::CapturedQso &q : queue)
            if (logOf(q) == log) fromQueue.push_back(q);
        for (const adif::CapturedQso &q : qsos)
            if (logOf(q) == log) fresh.push_back(q);
        std::string why;
        Where where = whereTo(log, &why);
        if (where == Where::Queue) {
            stay.insert(stay.end(), fromQueue.begin(), fromQueue.end());
            if (!fresh.empty()) enqueue(stay, log, fresh, why, 1, quietDuplicates);
            waiting += fromQueue.size() + fresh.size();
            waitWhy = why;
            continue;
        }
        std::vector<adif::CapturedQso> all = fromQueue;
        all.insert(all.end(), fresh.begin(), fresh.end());
        std::vector<adif::CaptureOutcome> outs;
        bool ok = where == Where::Active ? writeActive(all, &outs, &why) : writeDisk(log, all, &outs, &why);
        if (!ok) {
            stay.insert(stay.end(), fromQueue.begin(), fromQueue.end());
            if (!fresh.empty()) enqueue(stay, log, fresh, why, 2, quietDuplicates);
            failWhy = trf("Can't add to {file}: {why}", {{"file", baseName(log)}, {"why", why}});
            continue;
        }
        bool disk = where == Where::Disk;
        if (!fromQueue.empty()) markQueuedRows(outs, fromQueue.size(), disk, log);
        for (size_t i = 0; i < fresh.size() && fromQueue.size() + i < outs.size(); ++i) {
            const adif::CaptureOutcome &o = outs[fromQueue.size() + i];
            if (o.result == adif::CaptureResult::Duplicate && quietDuplicates) continue;
            int severity = -1;
            std::string text = inLog(outcomeText(o, disk, &severity), log);
            addRow(fresh[i], text, severity, false, o.record);
        }
        // A pipeline's QSOs that went in: on to its logbooks and accounts.
        std::map<std::string, std::vector<adif::FieldList>> byPipeline;
        for (size_t i = 0; i < all.size() && i < outs.size(); ++i) {
            if (outs[i].result == adif::CaptureResult::Added) ++added, lastLog = log;
            if (!all[i].pipeline.empty() && outs[i].result == adif::CaptureResult::Added) byPipeline[all[i].pipeline].push_back(all[i].fields);
        }
        for (const auto &[pipeline, fields] : byPipeline) syncengine::written(pipeline, log, fields);
    }
    saveQueue(stay);
    if (!failWhy.empty()) {
        m.note = failWhy;
        m.noteSeverity = 2;
    } else if (waiting) {
        m.note = plural(waiting, "QSO") + " waiting: " + waitWhy + ".";
        m.noteSeverity = 1;
    } else if (added) {
        m.note = trf(logs.size() > 1 ? "Added {qsos}." : "Added {qsos} to {file}.", {{"qsos", plural(added, "QSO")}, {"file", baseName(lastLog)}});
        m.noteSeverity = 3;
    }
}

void route(std::vector<adif::CapturedQso> qsos, bool quietDuplicates) {
    std::vector<adif::CapturedQso> good;
    for (adif::CapturedQso &q : qsos) {
        if (q.kind != adif::CapturedQso::Kind::Delete && !q.problem.empty()) {
            addRow(q, trf("Not logged: {why}", {{"why", q.problem}}), 2);
            continue;
        }
        // The same QSO from two sources at once (WSJT-X's UDP message and its log file).
        bool twice = false;
        if (q.kind == adif::CapturedQso::Kind::Add) {
            adif::Record cand;
            cand.fields = q.fields;
            adif::DupeOptions dupe;
            size_t looked = 0;
            for (const Row &r : m.rows) {
                if (++looked > 200) break;
                if (r.severity == 2 || r.qso.kind != adif::CapturedQso::Kind::Add) continue;
                adif::Record seen;
                seen.fields = r.qso.fields;
                if (adif::sameQso(seen, cand, dupe) && r.source != q.source) {
                    twice = true;
                    break;
                }
            }
        }
        if (twice) {
            if (!quietDuplicates) addRow(q, tr("Same QSO as from another source just now"), 0);
            continue;
        }
        // Sync's pipelines: a copy for each that takes this application's QSOs, into its log; else Sync Activity's log.
        for (adif::CapturedQso &each : syncengine::assign(q)) good.push_back(std::move(each));
    }
    if (!good.empty()) deliver(good, quietDuplicates);
    refresh();
}

// ── WSJT-X: QSO Logged (5) and Logged ADIF (12) come together; the ADIF one is kept ──

void receivedWsjtx(std::vector<adif::CapturedQso> qsos) {
    double t = now();
    while (!m.logged12.empty() && t - m.logged12.front().second > 10) m.logged12.pop_front();
    for (adif::CapturedQso &q : qsos) {
        std::string key = q.client + "|" + field(q, "CALL");
        if (q.wsjtxType == 12) {
            m.pending.erase(std::remove_if(m.pending.begin(), m.pending.end(),
                                           [&](const Pending &p) { return p.qso.client + "|" + field(p.qso, "CALL") == key; }),
                            m.pending.end());
            m.logged12.emplace_back(key, t);
            route({q}, false);
            continue;
        }
        bool logged = std::any_of(m.logged12.begin(), m.logged12.end(), [&](const auto &k) { return k.first == key; });
        if (logged) continue;
        uint64_t id = m.nextId++;
        m.pending.push_back({id, q});
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kWsjtxPairSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            auto it = std::find_if(m.pending.begin(), m.pending.end(), [&](const Pending &p) { return p.id == id; });
            if (it == m.pending.end()) return;
            adif::CapturedQso held = it->qso;
            m.pending.erase(it);
            route({held}, false);
        });
    }
}

bool allow(Listener &l) {
    double t = now();
    if (t - l.windowStart >= 1) l.windowStart = t, l.windowCount = 0;
    return ++l.windowCount <= kMaxPerSecond;
}

// A message arrived. Most carry no QSO (WSJT-X sends a datagram per decode, JS8Call its
// activity): those are dropped quietly; only messages with QSOs count toward the limit.
void received(const ListenerRef &lp, const std::string &bytes) {
    Listener &l = *lp;
    Protocol p = l.spec.protocol;
    // Whose message it is: a WSJT-X message by its sender's Id, JS8Call's JSON JS8Call's; an application switched off in
    // Settings has its messages dropped.
    std::string client;
    if (p == Protocol::WsjtxUdp) client = !bytes.empty() && bytes[0] == '{' ? std::string("JS8Call") : adif::apps::wsjtxClientId(bytes);
    const adif::apps::Instance *who = adif::apps::owner(applications::instances(), l.spec, client, applications::testBase());
    if (!who || !who->on) return;
    const adif::apps::App *app = adif::apps::find(who->app);
    applications::heard(who->id);
    const char *hint = p == Protocol::LoggerTcp     ? "Logger over TCP"
                       : p == Protocol::N1mmUdp      ? "N1MM Logger+"
                       : p == Protocol::WsjtxUdp     ? "WSJT-X"
                       : p == Protocol::MacLoggerUdp ? "MacLoggerDX"
                                                     : "ADIF over UDP";
    // The decodes go to the Map's Spots layer, if it shows.
    if (p == Protocol::WsjtxUdp && app && (app->gives & adif::apps::kDecodes)) spotfeeds::wsjtxDatagram(bytes);
    // The radio, for New QSO to follow when it is the chosen source (Radio.h).
    adif::RadioState radioState;
    adif::MacLoggerReport report;
    if (p == Protocol::MacLoggerUdp && adif::parseMacLoggerReport(bytes, &report) && adif::macLoggerRadio(report, &radioState))
        radio::reported(radio::kMacLogger, radioState);
    if (p == Protocol::N1mmUdp && adif::parseN1mmRadioInfo(bytes, &radioState)) radio::reported(radio::kN1mm, radioState);
    std::vector<adif::CapturedQso> qsos = adif::parseCapture(bytes, hint);
    if (qsos.empty()) return;
    for (adif::CapturedQso &q : qsos) q.app = who->id;
    if (!allow(l)) {
        m.note = trf("{source}: more than {n} QSOs a second; the rest dropped.", {{"source", l.name}, {"n", std::to_string(kMaxPerSecond)}});
        m.noteSeverity = 1;
        refresh();
        return;
    }
    ++l.messages;
    bool wsjtx = std::any_of(qsos.begin(), qsos.end(), [](const adif::CapturedQso &q) { return q.wsjtxType != 0; });
    if (wsjtx) receivedWsjtx(std::move(qsos));
    else route(std::move(qsos), false);
}

// ── UDP ──

void setNonBlocking(int fd) {
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    fcntl(fd, F_SETFD, FD_CLOEXEC);
}

int openUdp(const Listener &l, std::string *problem) {
    Protocol proto = l.spec.protocol;
    int p = l.spec.port;
    std::string group = proto == Protocol::WsjtxUdp ? l.spec.multicast : std::string();
    in_addr groupAddr{};
    bool multicast = !group.empty();
    if (multicast && (inet_pton(AF_INET, group.c_str(), &groupAddr) != 1 || !IN_MULTICAST(ntohl(groupAddr.s_addr)))) {
        *problem = trf("{group} is not a multicast group (224.0.0.0 to 239.255.255.255)", {{"group", group}});
        return -1;
    }
    int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (fd < 0) {
        *problem = std::strerror(errno);
        return -1;
    }
    int on = 1;
    // MacLoggerDX broadcasts its reports to the network (or to the address its broadcast_ip_address names): a socket
    // on every address hears them, and sharing the port lets fldigi or another listener hear them too.
    bool broadcast = proto == Protocol::MacLoggerUdp;
    // Sharing the port is right for a multicast group or a broadcast (every listener gets each datagram);
    // for one address it would take datagrams away from the program already listening.
    if (multicast || broadcast) {
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &on, sizeof on);
    }
    setNonBlocking(fd);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)p);
    a.sin_addr.s_addr = htonl(multicast || broadcast || remoteAllowed() ? INADDR_ANY : INADDR_LOOPBACK);
    if (bind(fd, (sockaddr *)&a, sizeof a) != 0) {
        int e = errno;
        close(fd);
        if (e == EADDRINUSE)
            *problem = trf(proto == Protocol::WsjtxUdp && !multicast ? "port {port} is in use by another program (GridTracker or JTAlert?); use a multicast group in WSJT-X and here"
                                                     : "port {port} is in use by another program",
                           {{"port", std::to_string(p)}});
        else
            *problem = trf("can't listen on port {port}: {why}", {{"port", std::to_string(p)}, {"why", std::strerror(e)}});
        return -1;
    }
    if (multicast) {
        bool joined = false;
        for (in_addr_t iface : {htonl(INADDR_LOOPBACK), htonl(INADDR_ANY)}) {
            ip_mreq mr{};
            mr.imr_multiaddr = groupAddr;
            mr.imr_interface.s_addr = iface;
            joined |= setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &mr, sizeof mr) == 0;
        }
        if (!joined) {
            *problem = trf("can't join {group}: {why}", {{"group", group}, {"why", std::strerror(errno)}});
            close(fd);
            return -1;
        }
    }
    return fd;
}

void readUdp(const ListenerRef &lp) {
    Listener &l = *lp;
    static std::vector<char> buf(kMaxMessage + 1);
    for (int i = 0; i < 64 && l.fd >= 0; ++i) {
        sockaddr_in from{};
        socklen_t len = sizeof from;
        ssize_t n = recvfrom(l.fd, buf.data(), buf.size(), 0, (sockaddr *)&from, &len);
        if (n < 0) break;
        if ((size_t)n > kMaxMessage) continue;  // more than a QSO
        if (!remoteAllowed() && !isLocal(from)) continue;
        received(lp, std::string(buf.data(), (size_t)n));
    }
}

std::string listenText(const Listener &l) {
    std::string group = l.spec.protocol == Protocol::WsjtxUdp ? l.spec.multicast : std::string();
    return l.name + " " + (group.empty() ? "" : group + ":") + std::to_string(l.spec.port);
}

void startUdp(const ListenerRef &lp) {
    Listener &l = *lp;
    std::string problem;
    int fd = openUdp(l, &problem);
    if (fd < 0) {
        l.status = l.name + ": " + problem;
        l.severity = 2;
        return;
    }
    l.fd = fd;
    l.messages = 0;
    l.status = listenText(l);
    l.severity = -1;
    std::weak_ptr<Listener> weak = lp;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(src, ^{
        if (auto me = weak.lock()) readUdp(me);
    });
    dispatch_source_set_cancel_handler(src, ^{
        close(fd);
        listenerClosed();
    });
    dispatch_resume(src);
    l.source = src;
}

// ── TCP: a command to a logger, or ADIF, per connection ──

// Where the complete messages in a TCP buffer end: after the last <EOR>, or the "}" of HRD's "db add {...}".
size_t completeEnd(const std::string &buf) {
    std::string lower(buf);
    for (char &c : lower) c = (char)std::tolower((unsigned char)c);
    size_t end = 0, eor = lower.rfind("<eor>"), add = lower.rfind("db add");
    if (eor != std::string::npos) end = eor + 5;
    if (add != std::string::npos) {
        size_t close = lower.find('}', add);
        if (close != std::string::npos) end = std::max(end, close + 1);
    }
    return end;
}

void closeClient(const std::shared_ptr<TcpClient> &c, bool parseRest) {
    std::string rest;
    if (parseRest && c->buffer.find_first_not_of(" \t\r\n") != std::string::npos) rest.swap(c->buffer);
    c->buffer.clear();
    if (c->read) dispatch_source_cancel(c->read), c->read = nil;
    if (c->idle) dispatch_source_cancel(c->idle), c->idle = nil;
    m.clients.erase(std::remove(m.clients.begin(), m.clients.end(), c), m.clients.end());
    if (!rest.empty())
        if (auto l = c->listener.lock()) received(l, rest);
}

void readTcp(const std::shared_ptr<TcpClient> &c) {
    char buf[16384];
    for (;;) {
        ssize_t n = recv(c->fd, buf, sizeof buf, 0);
        if (n > 0) {
            c->buffer.append(buf, (size_t)n);
            c->last = now();
            if (c->buffer.size() > kMaxMessage) {
                m.note = tr("TCP: a connection sent more than 64 KB; closed.");
                m.noteSeverity = 1;
                closeClient(c, false);
                refresh();
                return;
            }
            continue;
        }
        if (n == 0 || (errno != EAGAIN && errno != EWOULDBLOCK)) {
            closeClient(c, true);  // the sender finished
            return;
        }
        break;
    }
    size_t end = completeEnd(c->buffer);
    if (end) {
        std::string msg = c->buffer.substr(0, end);
        c->buffer.erase(0, end);
        if (auto l = c->listener.lock()) received(l, msg);
    }
}

void acceptTcp(const ListenerRef &lp) {
    Listener &l = *lp;
    for (;;) {
        sockaddr_in from{};
        socklen_t len = sizeof from;
        int fd = accept(l.fd, (sockaddr *)&from, &len);
        if (fd < 0) break;
        if ((!remoteAllowed() && !isLocal(from)) || m.clients.size() >= kMaxTcpClients) {
            close(fd);
            continue;
        }
        setNonBlocking(fd);
        auto c = std::make_shared<TcpClient>();
        c->fd = fd;
        c->last = now();
        c->listener = lp;
        std::weak_ptr<TcpClient> weak = c;
        c->read = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(c->read, ^{
            if (auto me = weak.lock()) readTcp(me);
        });
        dispatch_source_set_cancel_handler(c->read, ^{ close(fd); });
        c->idle = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(c->idle, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), 5 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(c->idle, ^{
            auto me = weak.lock();
            if (me && now() - me->last > kTcpIdleSeconds) closeClient(me, true);
        });
        m.clients.push_back(c);
        dispatch_resume(c->read);
        dispatch_resume(c->idle);
    }
}

void startTcp(const ListenerRef &lp) {
    Listener &l = *lp;
    int p = l.spec.port;
    int fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);  // listen again at once after a restart
    setNonBlocking(fd);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)p);
    a.sin_addr.s_addr = htonl(remoteAllowed() ? INADDR_ANY : INADDR_LOOPBACK);
    if (fd < 0 || bind(fd, (sockaddr *)&a, sizeof a) != 0 || listen(fd, (int)kMaxTcpClients) != 0) {
        int e = errno;
        if (fd >= 0) close(fd);
        l.status = l.name + ": " + (e == EADDRINUSE ? trf("port {port} is in use by another program", {{"port", std::to_string(p)}})
                                              : trf("can't listen on port {port}: {why}", {{"port", std::to_string(p)}, {"why", std::strerror(e)}}));
        l.severity = 2;
        return;
    }
    l.fd = fd;
    l.messages = 0;
    l.status = listenText(l);
    l.severity = -1;
    std::weak_ptr<Listener> weak = lp;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(src, ^{
        if (auto me = weak.lock()) acceptTcp(me);
    });
    dispatch_source_set_cancel_handler(src, ^{
        close(fd);
        listenerClosed();
    });
    dispatch_resume(src);
    l.source = src;
}

// ── Files another program appends to ──

void saveOffsets() {
    std::vector<std::string> parts;
    for (const auto &w : m.watches) parts.push_back(std::to_string((unsigned long long)w->inode) + ":" + std::to_string((long long)w->offset));
    setSetting("monitorFileOffsets", join(parts, "|"));
}

void readWatch(const std::shared_ptr<Watch> &w);

void openVnode(const std::shared_ptr<Watch> &w) {
    int fd = open(w->path.c_str(), O_EVTONLY);
    if (fd < 0) return;
    std::weak_ptr<Watch> weak = w;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
                                                   DISPATCH_VNODE_WRITE | DISPATCH_VNODE_EXTEND | DISPATCH_VNODE_DELETE |
                                                       DISPATCH_VNODE_RENAME | DISPATCH_VNODE_REVOKE,
                                                   dispatch_get_main_queue());
    dispatch_source_set_event_handler(src, ^{
        auto me = weak.lock();
        if (!me) return;
        unsigned long flags = dispatch_source_get_data(src);
        if (flags & (DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_REVOKE)) {
            dispatch_source_cancel(src);
            if (me->vnode == src) me->vnode = nil;
        }
        readWatch(me);
    });
    dispatch_source_set_cancel_handler(src, ^{ close(fd); });
    dispatch_resume(src);
    w->vnode = src;
}

void readWatch(const std::shared_ptr<Watch> &w) {
    struct stat st{};
    if (stat(w->path.c_str(), &st) != 0) {
        w->status = trf("{file}: waiting for the file", {{"file", baseName(w->path)}});
        w->seen = false;
        return;
    }
    bool quiet = false;
    if (st.st_ino != w->inode || st.st_size < w->offset) {
        // A new file, or one cut short: read it from the start. A file rewritten in place
        // (by a program that saves the whole log) repeats QSOs the log has: not listed.
        quiet = w->seen && w->inode != 0;
        w->inode = st.st_ino;
        w->offset = 0;
        if (w->vnode) dispatch_source_cancel(w->vnode), w->vnode = nil;
    }
    w->seen = true;
    if (!w->vnode) openVnode(w);
    w->status = baseName(w->path);
    if (st.st_size == w->offset) return;
    off_t want = std::min<off_t>(st.st_size - w->offset, kMaxFileRead);
    int fd = open(w->path.c_str(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return;
    std::string chunk((size_t)want, '\0');
    ssize_t n = pread(fd, chunk.data(), (size_t)want, w->offset);
    close(fd);
    if (n <= 0) return;
    chunk.resize((size_t)n);
    std::string lower(chunk);
    for (char &c : lower) c = (char)std::tolower((unsigned char)c);
    size_t eor = lower.rfind("<eor>");
    if (eor == std::string::npos) {
        if (chunk.size() > (1u << 20)) {  // a megabyte without a record: not an ADIF log
            w->offset = st.st_size;
            w->status = trf("{file}: no ADIF records", {{"file", baseName(w->path)}});
            saveOffsets();
        }
        return;
    }
    size_t end = eor + 5;
    w->offset += (off_t)end;
    saveOffsets();
    std::vector<adif::CapturedQso> qsos = adif::parseAdifPayload(chunk.substr(0, end), baseName(w->path));
    for (adif::CapturedQso &q : qsos) q.app = w->app;
    if (!qsos.empty()) {
        applications::heard(w->app);
        route(std::move(qsos), quiet);
    }
    if (w->offset < st.st_size && (off_t)n == want && want == kMaxFileRead) readWatch(w);  // more than one read's worth
}

void startWatches() {
    std::vector<std::pair<std::string, std::string>> files = watchedFileApps();
    std::vector<std::string> saved = split(setting("monitorFileOffsets"), '|');
    for (size_t i = 0; i < files.size(); ++i) {
        auto w = std::make_shared<Watch>();
        w->path = files[i].first;
        w->app = files[i].second;
        struct stat st{};
        if (stat(w->path.c_str(), &st) == 0) {
            w->seen = true;
            w->inode = st.st_ino;
            w->offset = st.st_size;  // from now on
            // Where the last run stopped, when it's the same file: QSOs logged while Nextpad++ was closed.
            if (i < saved.size()) {
                unsigned long long ino = 0;
                long long off = -1;
                if (std::sscanf(saved[i].c_str(), "%llu:%lld", &ino, &off) == 2 && ino == (unsigned long long)st.st_ino && off >= 0 &&
                    off <= st.st_size)
                    w->offset = (off_t)off;
            }
        }
        m.watches.push_back(w);
        openVnode(w);
        readWatch(w);
    }
    saveOffsets();
}

// ── Start and stop ──

void stopAll(bool queuePending) {
    for (const ListenerRef &l : m.listeners) {
        if (l->source) ++m.closing, dispatch_source_cancel(l->source);
        l->source = nil;
        l->fd = -1;
        l->status.clear();
    }
    m.listeners.clear();
    for (auto c : std::vector<std::shared_ptr<TcpClient>>(m.clients)) closeClient(c, false);
    for (auto &w : m.watches)
        if (w->vnode) dispatch_source_cancel(w->vnode), w->vnode = nil;
    m.watches.clear();
    if (m.poll) dispatch_source_cancel(m.poll), m.poll = nil;
    std::vector<adif::CapturedQso> held;
    for (Pending &p : m.pending) held.push_back(p.qso);
    m.pending.clear();
    if (!held.empty()) {
        if (queuePending) {
            std::vector<adif::CapturedQso> q = loadQueue();
            q.insert(q.end(), held.begin(), held.end());
            saveQueue(q);
        } else {
            route(held, false);
        }
    }
    m.running = false;
}

void startAll() {
    stopAll(false);
    if (m.closing > 0) {  // the old sockets close on the next turn of the run loop; then their ports are free
        m.startWhenClosed = true;
        return;
    }
    m.local = localAddresses();
    applications::clearStatus();
    // A listener for each protocol and port the applications switched on need (Settings, Applications).
    for (const adif::apps::Listener &spec : adif::apps::listeners(applications::instances(), applications::testBase())) {
        auto l = std::make_shared<Listener>();
        l->spec = spec;
        std::vector<std::string> names;
        for (const std::string &id : spec.instances)
            if (const adif::apps::Instance *i = applications::instance(id))
                if (const adif::apps::App *a = adif::apps::find(i->app))
                    if (std::find(names.begin(), names.end(), a->name) == names.end()) names.push_back(a->name);
        l->name = join(names, ", ");
        m.listeners.push_back(l);
        if (spec.protocol == Protocol::LoggerTcp) startTcp(l);
        else startUdp(l);
    }
    startWatches();
    m.poll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(m.poll, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPollSeconds * NSEC_PER_SEC)),
                              (uint64_t)(kPollSeconds * NSEC_PER_SEC), NSEC_PER_SEC / 2);
    dispatch_source_set_event_handler(m.poll, ^{
        for (auto w : std::vector<std::shared_ptr<Watch>>(m.watches)) readWatch(w);
    });
    dispatch_resume(m.poll);
    m.running = true;
    m.note.clear();
    m.noteSeverity = -1;
    deliver({}, false);  // anything waiting from before
    refresh();
}

void restartIfRunning() {
    if (m.running) startAll();
    else refresh();
}

// ── The window ──

std::string chooseFile(const char *testVariable, NSString *message) {
    if (const char *test = getenv(testVariable)) return test;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.message = T(message);
    p.canChooseFiles = YES;
    p.canChooseDirectories = NO;
    p.allowsMultipleSelection = NO;
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in @[ @"adi", @"adif" ])
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    p.allowedContentTypes = types;
    if ([p runModal] != NSModalResponseOK || !p.URL) return "";
    return ADIFStd(p.URL.path);
}

void setTarget(const std::string &p) {
    if (p.empty()) return;
    std::vector<std::string> files = watchedFiles();
    if (std::find(files.begin(), files.end(), p) != files.end()) {
        m.note = trf("{file} is a watched file: QSOs added to it would come straight back. Choose another log.", {{"file", baseName(p)}});
        m.noteSeverity = 2;
        refresh();
        return;
    }
    setSetting("monitorTarget", p);
    m.note = trf("Captured QSOs go into {file}.", {{"file", baseName(p)}});
    m.noteSeverity = -1;
    deliver({}, false);
    refresh();
}

void copyRows() {
    std::string out;
    for (NSInteger r : [m.w selectedRows])
        if (r >= 0 && (size_t)r < m.shown.size() && m.rows[m.shown[(size_t)r]].qso.kind == adif::CapturedQso::Kind::Add)
            out += adif::buildRecord(m.rows[m.shown[(size_t)r]].qso.fields, adif::Layout::RecordPerLine, "\n", lengthUnit(), true).text;
    if (out.empty()) {
        m.note = tr("Select the QSOs to copy.");
        m.noteSeverity = 1;
    } else {
        [[NSPasteboard generalPasteboard] clearContents];
        [[NSPasteboard generalPasteboard] setString:ADIFString(out) forType:NSPasteboardTypeString];
        m.note = tr("Copied as ADIF records.");
        m.noteSeverity = -1;
    }
    refresh();
}

void goToRow(NSInteger row) {
    if (row < 0 || (size_t)row >= m.shown.size()) return;
    const Row &r = m.rows[m.shown[(size_t)row]];
    if (!r.record || r.log.empty()) return;
    if (path() != r.log) {
        m.note = trf("Open {file} to see record {n}.", {{"file", baseName(r.log)}, {"n", std::to_string(r.record)}});
        m.noteSeverity = -1;
        refresh();
        return;
    }
    NppHandle h = scintilla();
    const adif::LintResult &lr = lint(h);
    int n = 0;
    for (const adif::ModelGroup &g : lr.model.groups) {
        if (g.header) continue;
        if (++n == r.record) {
            goTo(h, adif::groupStart(lr.model, g), true);
            return;
        }
    }
}

// What each application is doing, for its card in Settings: listening, its listener's problem, its file, or stopped.
void publishStatus() {
    for (const adif::apps::Instance &i : applications::instances()) {
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!a || a->protocol == Protocol::Rigctld) continue;  // asked by Radio.mm, which says itself
        if (!i.on) {
            applications::setStatus(i.id, applications::kOff, tr("Switched off."));
            continue;
        }
        std::string problem = adif::apps::problem(i);
        if (!problem.empty()) {
            applications::setStatus(i.id, applications::kProblem, problem);
            continue;
        }
        if (!m.running) {
            applications::setStatus(i.id, applications::kStopped, tr("Not listening: press Start in Sync Activity."));
            continue;
        }
        if (a->protocol == Protocol::FileWatch) {
            auto w = std::find_if(m.watches.begin(), m.watches.end(), [&](const std::shared_ptr<Watch> &x) { return x->app == i.id; });
            bool waiting = w == m.watches.end() || !(*w)->seen;
            applications::setStatus(i.id, waiting ? applications::kProblem : applications::kListening,
                                    waiting ? trf("Waiting for {file}.", {{"file", baseName(i.path)}}) : trf("Watching {file}.", {{"file", baseName(i.path)}}));
            continue;
        }
        auto l = std::find_if(m.listeners.begin(), m.listeners.end(), [&](const ListenerRef &x) {
            return std::find(x->spec.instances.begin(), x->spec.instances.end(), i.id) != x->spec.instances.end();
        });
        if (l == m.listeners.end()) continue;
        if ((*l)->fd < 0) applications::setStatus(i.id, applications::kProblem, (*l)->status);
        else {
            std::string where = (remoteAllowed() || !(*l)->spec.multicast.empty() || a->protocol == Protocol::MacLoggerUdp ? std::string("")
                                                                                                                          : std::string("127.0.0.1:")) +
                                ((*l)->spec.multicast.empty() ? std::string() : (*l)->spec.multicast + ":") + std::to_string((*l)->spec.port);
            applications::setStatus(i.id, applications::kListening,
                                    trf("Listening on {where} ({protocol}).", {{"where", where}, {"protocol", adif::apps::protocolName(a->protocol)}}));
        }
    }
}

// A dot of a state's colour, for a source's button.
NSImage *dot(NSColor *c) {
    return [NSImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [c setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 0.5, 0.5)] fill];
        return YES;
    }];
}

// The sources above the list: All, then each application that sends QSOs, with its state's dot (green hearing, blue
// listening, orange needing attention, grey stopped or off) and how many of the rows are its; one chosen shows only its.
void fillSources() {
    if (!m.sources) return;
    std::vector<const adif::apps::Instance *> apps;
    std::string key;
    for (const adif::apps::Instance &i : applications::instances())
        if (const adif::apps::App *a = adif::apps::find(i.app))
            if (a->gives & adif::apps::kQsos) apps.push_back(&i), key += i.id + "|" + i.app + ",";
    if (std::none_of(apps.begin(), apps.end(), [](const adif::apps::Instance *i) { return i->id == m.filter; })) m.filter.clear();
    auto button = ^NSButton *(NSString *ident, std::string filter) {
        NSButton *b = [NSButton buttonWithTitle:@"" target:nil action:nil];
        [b setButtonType:NSButtonTypePushOnPushOff];
        b.bezelStyle = NSBezelStyleRecessed;
        b.controlSize = NSControlSizeSmall;
        b.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        b.imagePosition = NSImageLeading;
        b.identifier = ident;
        ADIFOnAction(b, ^{
            m.filter = m.filter == filter ? std::string() : filter;
            refresh();
        });
        return b;
    };
    if (key != m.sourcesKey) {  // the applications changed: the buttons afresh
        m.sourcesKey = key;
        for (NSView *v in [m.sources.arrangedSubviews copy]) {
            [m.sources removeArrangedSubview:v];
            [v removeFromSuperview];
        }
        [m.sources addArrangedSubview:button(@"activity.source.all", "")];
        for (const adif::apps::Instance *i : apps) [m.sources addArrangedSubview:button([@"activity.source." stringByAppendingString:ADIFString(i->id)], i->id)];
    }
    NSArray<NSView *> *buttons = m.sources.arrangedSubviews;
    auto rowsOf = [](const std::string &id) {
        return (size_t)std::count_if(m.rows.begin(), m.rows.end(), [&](const Row &r) { return id.empty() || r.app == id; });
    };
    NSButton *all = buttons.count ? (NSButton *)buttons[0] : nil;
    all.title = TF(@"All {n}", @{@"n" : @(rowsOf(""))});
    all.state = m.filter.empty() ? NSControlStateValueOn : NSControlStateValueOff;
    all.toolTip = T(@"Every QSO that arrived");
    for (size_t k = 0; k < apps.size() && k + 1 < buttons.count; ++k) {
        const adif::apps::Instance &i = *apps[k];
        const adif::apps::App *a = adif::apps::find(i.app);
        NSButton *b = (NSButton *)buttons[k + 1];
        std::string name = a->protocol == Protocol::FileWatch && !i.path.empty() ? baseName(i.path) : a->name;
        b.title = [NSString stringWithFormat:@"%s %zu", name.c_str(), rowsOf(i.id)];
        applications::Status st = applications::status(i.id);
        NSColor *c = !i.on ? NSColor.tertiaryLabelColor
                     : st.state == applications::kHearing   ? NSColor.systemGreenColor
                     : st.state == applications::kListening ? NSColor.controlAccentColor
                     : st.state == applications::kProblem   ? NSColor.systemOrangeColor
                                                            : NSColor.tertiaryLabelColor;
        b.image = dot(c);
        b.state = m.filter == i.id ? NSControlStateValueOn : NSControlStateValueOff;
        b.toolTip = ADIFString(!i.on ? tr("Switched off in Settings, Applications.") : st.line.empty() ? std::string(a->summary) : st.line);
    }
}

void refresh() {
    publishStatus();
    if (!m.w) return;
    fillSources();
    std::vector<std::string> names;
    size_t off = 0;
    for (const adif::apps::Instance &i : applications::instances())
        if (const adif::apps::App *a = adif::apps::find(i.app)) {
            if (a->protocol == Protocol::Rigctld) continue;
            if (!i.on) ++off;
            else names.push_back(a->protocol == Protocol::FileWatch && !i.path.empty() ? baseName(i.path) : a->name);
        }
    std::string apps = names.empty() ? tr("nothing yet: add the programs in Settings, Applications") : join(names, ", ");
    if (off) apps += " · " + trf("{n} switched off", {{"n", std::to_string(off)}});
    m.appsLabel.stringValue = ADIFString(apps);
    std::string t = target();
    m.targetLabel.stringValue = t.empty() ? T(@"(none chosen)") : ADIFString(t).stringByAbbreviatingWithTildeInPath;
    [m.w setTarget:t.empty() ? T(@"Log: none chosen")
                             : TF(path() == t ? @"Log: {name} (open)" : @"Log: {name}", @{@"name" : ADIFString(baseName(t))})];
    m.startStop.title = m.running ? T(@"Stop") : T(@"Start");
    {  // Sync: each online logbook's state, in a line; Send Now when one has QSOs waiting.
        std::vector<std::string> parts;
        long long waiting = 0;
        bool stopped = false;
        std::vector<adif::sync::Pipeline> pipes = syncengine::pipelines();
        for (const syncengine::Status &st : syncengine::status()) {
            if (st.state == syncengine::State::Off) continue;
            waiting += st.waiting;
            stopped |= st.state == syncengine::State::Stopped;
            std::string pipeName;
            for (const adif::sync::Pipeline &p : pipes)
                if (p.id == st.pipeline && pipes.size() > 1) pipeName = syncengine::pipelineName(p) + ": ";
            parts.push_back(pipeName + st.name + " " + (st.state == syncengine::State::Stopped ? tr("stopped")
                                                        : st.waiting                           ? trf("{n} waiting", {{"n", std::to_string(st.waiting)}})
                                                                                               : trf("{n} sent", {{"n", std::to_string(st.sent)}})));
        }
        m.syncLine.stringValue = parts.empty() ? (pipes.empty() ? T(@"no pipelines: QSOs go into the log above") : T(@"no online logbook chosen"))
                                               : ADIFString(join(parts, " · "));
        m.syncLine.textColor = stopped ? NSColor.systemOrangeColor : NSColor.labelColor;
        m.syncSend.enabled = waiting > 0 || stopped;
    }
    size_t queued = queuedCount();
    m.flush.enabled = queued > 0;
    m.flush.title = queued ? ADIFString("Add " + plural(queued, "Queued QSO")) : T(@"Add Queued QSOs");

    std::vector<std::string> on, problems;
    for (const ListenerRef &l : m.listeners)
        if (!l->status.empty()) (l->severity == 2 ? problems : on).push_back(l->status);
    for (const auto &w : m.watches) on.push_back(trf("file {status}", {{"status", w->status}}));
    if (m.running && on.empty() && problems.empty()) problems.push_back(tr("nothing to listen to: add the programs in Settings, Applications"));
    if (m.running) [m.w setHeadline:ADIFString(on.empty() ? tr("Not listening") : trf("Listening: {list}", {{"list", join(on, " · ")}})) severity:on.empty() ? 2 : 3];
    else [m.w setHeadline:@"Stopped" severity:-1];
    std::string status = join(problems, "; ");
    int severity = problems.empty() ? m.noteSeverity : 2;
    if (!m.note.empty()) status += (status.empty() ? "" : ". ") + m.note;
    else if (problems.empty()) severity = -1;
    if (status.empty())
        status = m.running ? tr("Waiting for QSOs. Log one in WSJT-X (or the program you set up) and it appears here.")
                           : tr("Choose the log captured QSOs go into, add the programs in Settings, Applications, then Start. It only listens on "
                                "this Mac unless you allow other computers there; it never sends anything.");
    [m.w setStatus:ADIFString(status) severity:severity];

    std::vector<std::vector<std::string>> rows;
    std::vector<int> severities;
    std::vector<std::string> keys;
    m.shown.clear();
    for (size_t i = 0; i < m.rows.size(); ++i) {
        const Row &r = m.rows[i];
        if (!m.filter.empty() && r.app != m.filter) continue;
        m.shown.push_back(i);
        rows.push_back({r.when, r.source, r.call, r.date, r.time, r.band, r.mode, r.result});
        severities.push_back(r.severity);
        keys.push_back(std::to_string(m.rows.size() - i) + r.when);
    }
    [m.w setRows:rows severities:severities keys:keys ticks:std::vector<bool>() keepTicks:NO];
}

}  // namespace

std::string wsjtxLogPath() {
    if (const char *test = getenv("ADIFLINT_TEST_WSJTX_LOG")) return test;
    // WSJT-X User Guide v3.2.0-rc1, p.120 (log directory on macOS) and p.45 (wsjtx_log.adi).
    return ADIFStd(NSHomeDirectory()) + "/Library/Application Support/WSJT-X/wsjtx_log.adi";
}

void cmdMonitor() {
    if (!m.w) {
        // Sync Activity: an operating panel, a window of its own or a frame of the Operating Console.
        ADIFToolWindow *w = [[ADIFToolWindow alloc] initWithTitle:@"Sync Activity" size:NSMakeSize(900, 560) headline:YES normal:YES];
        m.w = w;
        ((NSWindow<ADIFDockable> *)w.window).dockItem = kDockActivity;
        w.window.title = T(@"Sync Activity");
        [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): the Panels menu follows
                                                          object:w.window
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { ADIFPanelShownChanged(); }];
        m.targetLabel = ADIFLabel(@"");
        m.targetLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [m.targetLabel.widthAnchor constraintLessThanOrEqualToConstant:380].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:nil action:nil];
        ADIFOnAction(choose, ^{ setTarget(chooseFile("ADIFLINT_TEST_TARGET", N(@"Choose the log captured QSOs go into"))); });
        NSButton *useOpen = [NSButton buttonWithTitle:T(@"Use the Open Log") target:nil action:nil];
        ADIFOnAction(useOpen, ^{
            if (path().empty()) {
                m.note = tr("Save this document as an .adi file first.");
                m.noteSeverity = 2;
                refresh();
                return;
            }
            setTarget(path());
        });
        [w addOptionRow:@[ ADIFLabel(@"Add QSOs to:"), m.targetLabel, choose, useOpen ]];

        // What it listens to: the applications in Settings.
        m.appsLabel = ADIFLabel(@"");
        m.appsLabel.identifier = @"monitor.applications";
        m.appsLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [m.appsLabel.widthAnchor constraintLessThanOrEqualToConstant:520].active = YES;
        NSButton *apps = [NSButton buttonWithTitle:T(@"Applications...") target:nil action:nil];
        apps.identifier = @"monitor.applications.open";
        apps.toolTip = T(@"Settings, Applications: the programs Sync Activity listens to, their ports, the files it watches and the radio New QSO follows");
        ADIFOnAction(apps, ^{ openSettings(-5); });
        [w addOptionRow:@[ ADIFLabel(@"Listens to:"), m.appsLabel, apps ]];
        m.sources = [NSStackView stackViewWithViews:@[]];
        m.sources.spacing = 6;
        m.sources.identifier = @"activity.sources";
        [w addOptionRow:@[ ADIFLabel(@"Show:"), m.sources ]];
        [NSNotificationCenter.defaultCenter addObserverForName:ADIFApplicationsChangedNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *) {
                                                        if (m.w && m.w.window.visible) refresh();
                                                    }];
        m.syncLine = ADIFLabel(@"");
        m.syncLine.identifier = @"activity.sync";
        m.syncLine.lineBreakMode = NSLineBreakByTruncatingTail;
        [m.syncLine.widthAnchor constraintLessThanOrEqualToConstant:520].active = YES;
        m.syncSend = [NSButton buttonWithTitle:T(@"Send Now") target:nil action:nil];
        m.syncSend.identifier = @"activity.sync.sendnow";
        m.syncSend.toolTip = T(@"Send every online logbook its waiting QSOs now, whatever their timing, within each service's limits");
        ADIFOnAction(m.syncSend, ^{
            for (const syncengine::Status &st : syncengine::status())
                if (st.state == syncengine::State::Stopped) syncengine::retry(st.pipeline, st.account);
            syncengine::sendNow("", "");
            refresh();
        });
        NSButton *syncSettings = [NSButton buttonWithTitle:T(@"Sync Settings...") target:nil action:nil];
        syncSettings.identifier = @"activity.sync.settings";
        syncSettings.toolTip = T(@"Settings, Sync: the pipelines that take your applications' QSOs into logs, local logbooks and online logbooks");
        ADIFOnAction(syncSettings, ^{ openSettings(-6); });
        [w addOptionRow:@[ ADIFLabel(@"Sync:"), m.syncLine, m.syncSend, syncSettings ]];
        [NSNotificationCenter.defaultCenter addObserverForName:ADIFSyncChangedNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *) {
                                                        if (m.w && m.w.window.visible) refresh();
                                                    }];
        m.autoStart = ADIFCheckbox(@"Start when Nextpad++ starts", setting("monitorAutoStart") == "1");
        ADIFOnAction(m.autoStart, ^{ setSetting("monitorAutoStart", m.autoStart.state == NSControlStateValueOn ? "1" : "0"); });
        [w addOptionRow:@[ m.autoStart ]];

        [w setColumns:std::vector<ADIFToolColumn>{{"when", "Arrived", 64}, {"from", "From", 96}, {"call", "Call", 76},
                                                  {"date", "Date", 72}, {"time", "UTC", 44}, {"band", "Band", 44},
                                                  {"mode", "Mode", 52}, {"result", "Result", 380}}
            checkboxes:NO
              sortable:NO];
        w.onActivateRow = ^(NSInteger row) { goToRow(row); };
        m.flush = [w addButton:@"Add Queued QSOs" trailing:NO action:^{
            m.note.clear();
            deliver({}, false);
            refresh();
        }];
        [w addButton:@"Copy as ADIF" trailing:NO action:^{ copyRows(); }];
        [w addButton:@"Clear List" trailing:NO action:^{
            m.rows.clear();
            m.note.clear();
            refresh();
        }];
        m.startStop = [w addButton:@"Start" trailing:YES action:^{
            if (m.running) stop();
            else start();
        }];
        [w setDefaultButton:m.startStop];
    }
    refresh();
    [m.w show];
}

void startIfWanted() {
    if (setting("monitorAutoStart") == "1" && !m.running) start();
}

bool running() { return m.running; }

void take(std::vector<adif::CapturedQso> qsos) {
    if (qsos.empty()) return;
    deliver(qsos, false);
    refresh();
}

void start() {
    startAll();
    syncengine::sessionStarted();
}

void stop() {
    stopAll(false);
    m.note = "Stopped.";
    m.noteSeverity = -1;
    refresh();
    syncengine::sessionEnded();
}

void documentActivated() {
    if (m.w) refresh();
    syncengine::documentActivated();
    std::string now = path();
    if (now.empty()) return;
    std::vector<adif::CapturedQso> queue = loadQueue();
    if (std::none_of(queue.begin(), queue.end(), [&](const adif::CapturedQso &q) { return logOf(q) == now; })) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (path() == now) {
            deliver({}, false);
            refresh();
        }
    });
}

void shutdown() { stopAll(true); }

void applicationsChanged() { restartIfRunning(); }

bool shown() { return m.w && m.w.window.visible; }
void closePanel() {
    if (shown()) [m.w.window performClose:nil];  // docked: its frame closes
}

}  // namespace monitor
