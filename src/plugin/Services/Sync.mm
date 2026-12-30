// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Sync's engine in the plugin: see Sync.h. Its parts: the accounts it sends to and its state, the steps, the log (what it says of a
// QSO, and marking what was sent), sending, the log files watched and the clock's tick, the pipelines, QSOs in, the commands and
// status, and its lifetime. The rules it follows are adif_sync.h's (timing, each service's limits, backoff, the planner); the
// outbox is the local database's (adif_db.h, LocalDB.h).
//
// Network: QRZ.com Logbook's INSERT, Club Log's /qso/batch and eQSL's ImportADIF, through Services/Lookup.h's clients.
#import "Services/Sync.h"

#import "Services/Applications.h"
#import "Services/Country.h"
#import "Services/Integrations.h"
#import "Foundation/L10n.h"
#import "Foundation/Files.h"
#import "Services/LocalDB.h"
#import "Services/Lookup.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Services/PotaParks.h"
#import "Services/Spots.h"
#import "Services/Capture.h"
#import "Services/Station.h"
#import "Foundation/Strings.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#include "adif_country.h"
#include "adif_db.h"
#include "adif_services.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <cmath>
#include <ctime>
#include <map>
#include <random>
#include <set>
#include <sys/stat.h>

NSString *const ADIFSyncChangedNotification = @"ADIFSyncChangedNotification";

using namespace adifhost;
namespace sy = adif::sync;
namespace dbn = adif::db;

namespace syncengine {
namespace {

#pragma mark - The accounts and the engine state

constexpr double kTickSeconds = 5;
constexpr long long kKeepDoneDays = 30;  // a QSO every destination is done with stays in the outbox this long

// The accounts Sync sends to in this version: each one's integration, its upload service (whose status field marks a QSO sent)
// and how many QSOs go in a request (as sendQrz, sendClubLog and sendEqsl send them).
struct AccountKind {
    const char *integration;
    adif::UploadService service;
    size_t perRequest;
};
const AccountKind kAccounts[] = {
    {"qrz-logbook", adif::UploadService::QRZ, 1},                                // INSERT "inserts one record"
    {"clublog", adif::UploadService::ClubLog, adif::services::kClubLogBatch},    // /qso/batch: 1 to 100
    {"eqsl", adif::UploadService::EQSL, 1},                                      // one each, so each has its own answer
};
const AccountKind *accountKind(const std::string &id) {
    for (const AccountKind &a : kAccounts)
        if (id == a.integration) return &a;
    return nullptr;
}
std::string destinationOf(const std::string &account) { return "account:" + account; }

// What one pipeline's account is doing, between ticks.
struct Runtime {
    bool inflight = false, now = false;  // now: Send Now was asked
    int failures = 0;                    // in a row
    double retryAt = 0;                  // not before this after a failure
    bool stopped = false;
    std::string last;                    // what happened last, in words
    double lastSent = 0;
};

struct Engine {
    std::vector<sy::Pipeline> pipelines;
    bool loaded = false;
    std::map<std::string, Runtime> runtime;           // pipeline|account
    std::map<std::string, sy::TokenBucket> buckets;   // account: one clock per service, every pipeline's
    bool sessionEnded = false;
    dispatch_source_t timer = nil;
    double lastPrune = 0;
    std::mt19937 random{std::random_device{}()};
} s;

double nowSeconds() { return (double)time(nullptr); }

int localMinutes() {
    time_t t = time(nullptr);
    struct tm tm {};
    localtime_r(&t, &tm);
    return tm.tm_hour * 60 + tm.tm_min;
}

std::string get(const adif::FieldList &f, const char *name) {
    for (const auto &p : f)
        if (p.first == name) return p.second;
    return {};
}

void changed() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFSyncChangedNotification object:nil]; }

void load() {
    if (s.loaded) return;
    s.pipelines = sy::load(settings::readerOf({&settings::syncPipelines.spec, &settings::syncPipeline.spec}));
    s.loaded = true;
}

Runtime &runtimeOf(const std::string &pipeline, const std::string &account) { return s.runtime[pipeline + "|" + account]; }

sy::TokenBucket &bucketOf(const std::string &account) {
    auto it = s.buckets.find(account);
    if (it == s.buckets.end()) it = s.buckets.emplace(account, sy::bucketFor(sy::limitsFor(account))).first;
    return it->second;
}

std::string accountName(const std::string &id) {
    const integrations::Integration *in = integrations::find(id);
    return in ? in->name : id;
}

#pragma mark - Steps run on a QSO before it is written

// Station fields, where the QSO has none: the station profile for its STATION_CALLSIGN (the active one first; none when no
// profile has that callsign), or, with no STATION_CALLSIGN, New QSO's station fields (the active profile and the activation).
void stationStep(adif::FieldList &f) {
    adif::FieldList station;
    std::string call = get(f, "STATION_CALLSIGN");
    adif::StationProfile profile;
    if (!call.empty() && station::profileForCall(call, &profile)) station = profile.fields;
    else if (call.empty()) station = station::stationFields();
    if (!station.empty()) f = adif::overlay(station, f);
}

// Country data: DXCC, COUNTRY, CQZ, ITUZ and CONT from the call's prefix, where the QSO has none.
void countryStep(adif::FieldList &f) {
    std::string call = get(f, "CALL");
    if (call.empty()) return;
    for (const auto &[name, value] : adif::countryFields(ADIFCountries(), call))
        if (get(f, name.c_str()).empty() && !value.empty()) f.emplace_back(name, value);
}

// Each of a pipeline's steps on a QSO, in order.
void runSteps(const sy::Pipeline &p, adif::FieldList &f) {
    for (const std::string &text : p.steps) {
        sy::Step step = sy::parseStep(text);
        if (step.kind == "station") stationStep(f);
        else if (step.kind == "country") countryStep(f);
        else if (step.kind == "park") {
            sy::activationFromSpots(f, spotfeeds::spots().spots(), true);
            sy::parkPlace(f, ADIFPotaParks());
        } else if (step.kind == "program") sy::activationFromSpots(f, spotfeeds::spots().spots(), false);
        else sy::applyFieldStep(step, f);
    }
}

#pragma mark - The log: what it says of a QSO, and marking what was sent

// How a log can be read and changed: Active, the editor's text (it is the active document); Disk, its file (not open in
// Nextpad++); Elsewhere, open in another tab, whose unsaved text can't be read (every log, when the open files can't be told).
// readLog reads the editor's text for Active, else the file as saved; false when it can't be read.
enum class LogAccess { Active, Disk, Elsewhere };
LogAccess accessOf(const std::string &log) {
    if (path() == log) return LogAccess::Active;
    bool known = false;
    std::vector<std::string> open = openFiles(&known);
    if (!known || std::find(open.begin(), open.end(), log) != open.end()) return LogAccess::Elsewhere;
    return LogAccess::Disk;
}

bool readLog(const std::string &log, LogAccess access, std::string *text) {
    if (access == LogAccess::Active) {
        *text = std::string(adifhost::text(scintilla()));
        return true;
    }
    NSData *d = [NSData dataWithContentsOfFile:ADIFString(log)];
    if (!d) return false;
    text->assign((const char *)d.bytes, d.length);
    return true;
}

adif::LintResult parsed(std::string_view text) {
    adif::LintOptions opt;
    opt.buildModel = true;
    opt.maxDiagnostics = 0;
    return adif::lint(text, opt);
}

// A QSO as a message names it: "K7AFS 2026-10-06 10:10".
std::string qsoName(const adif::FieldList &f) {
    auto get = [&](const char *name) {
        for (const auto &[n, value] : f)
            if (adif::equalsNoCase(n, name)) return value;
        return std::string();
    };
    return get("CALL") + " " + adif::displayDate(get("QSO_DATE")) + " " + adif::displayTime(get("TIME_ON"));
}

// Each record's group, by its identity (dbn::qsoKey); -1 when two or more share it, as which of them was sent can't be told.
std::map<std::string, int> groupsByKey(std::string_view text, const adif::DocModel &m) {
    std::map<std::string, int> out;
    for (const adif::Record &r : adif::records(text, m))
        if (auto [at, added] = out.emplace(dbn::qsoKey(r.fields), r.group); !added) at->second = -1;
    return out;
}

// Mark the QSOs sent from each log in it, where it can be changed now: the service's status Y and its date. The replies came
// later: each QSO is found by its identity in the log as it is now (a log open in another tab waits until its tab is active), and
// one no longer there, or there twice, is marked nowhere and named in its account's line.
void markLogs() {
    std::vector<std::string> logs;
    localdb::with([&](dbn::Database &d) { logs = d.outboxLogs(); });
    for (const std::string &log : logs) {
        LogAccess access = accessOf(log);
        if (access == LogAccess::Elsewhere) continue;  // when its tab is next active
        if (access == LogAccess::Active && readOnly(scintilla())) continue;
        std::vector<dbn::OutboxQso> sent;
        localdb::with([&](dbn::Database &d) { sent = d.outboxUnmarked(log); });
        Version v = version(scintilla());  // the active log as its text is read, when it is the one
        std::string text;
        if (!readLog(log, access, &text)) continue;
        adif::LintResult r = parsed(text);  // this text's own model: the editor's may not have caught up with an edit just made
        std::map<std::string, int> groups = groupsByKey(text, r.model);
        std::map<int, std::vector<int>> byService;  // the records to mark for each service
        std::vector<std::pair<long long, std::string>> done;
        std::map<std::pair<std::string, std::string>, std::vector<std::string>> missing;  // pipeline and account -> QSOs not found
        for (const dbn::OutboxQso &q : sent) {
            done.emplace_back(q.id, q.destination);  // done whether found or not: one not in the log has nothing to mark
            std::string account = q.destination.substr(q.destination.find(':') + 1);
            const AccountKind *a = accountKind(account);
            auto g = groups.find(q.qkey);
            if (a && g != groups.end() && g->second >= 0) byService[(int)a->service].push_back(g->second);
            else if (a) missing[{q.pipeline, account}].push_back(qsoName(q.fields));
        }
        std::string today = utcNow("%Y%m%d");
        bool utf = access == LogAccess::Active ? utf8(scintilla()) : true;
        std::vector<adif::TextEdit> edits;
        for (const auto &[service, list] : byService)
            edits = adif::mergeEdits(edits, adif::markUploaded(text, r.model, list, (adif::UploadService)service, today, lengthUnit(), utf));
        if (!edits.empty()) {
            if (access == LogAccess::Active) {
                if (!adifhost::apply(scintilla(), v, edits)) continue;  // read in this turn: never stale; were it refused, tried again next time
            } else {
                std::string after = adif::applyTextEdits(text, edits);
                if (![[NSData dataWithBytes:after.data() length:after.size()] writeToFile:ADIFString(log) options:NSDataWritingAtomic error:nil])
                    continue;  // tried again next time
            }
        }
        localdb::with([&](dbn::Database &d) { d.outboxMarked(done, nullptr); });
        for (const auto &[pipelineAndAccount, names] : missing)
            runtimeOf(pipelineAndAccount.first, pipelineAndAccount.second).last = notWrittenNotFound(names);
    }
}

#pragma mark - Sending

struct Result {
    long long id;
    dbn::Delivery state;  // Sent, Dropped, or Waiting (to retry)
    std::string note;
};

// What came back, recorded: each QSO's state; a failure of the whole request backs the account off, or stops it.
void finish(const std::string &pipeline, const std::string &account, const std::vector<Result> &results, sy::Outcome request,
            const std::string &why, double retryAfter) {
    Runtime &rt = runtimeOf(pipeline, account);
    rt.inflight = false;
    double now = nowSeconds();
    std::string destination = destinationOf(account);
    size_t sent = 0, dropped = 0;
    localdb::with([&](dbn::Database &d) {
        for (const Result &r : results) {
            if (r.state == dbn::Delivery::Waiting) continue;
            d.outboxSet({r.id}, destination, r.state, r.note, (long long)now, 0, nullptr);
            (r.state == dbn::Delivery::Sent ? sent : dropped)++;
        }
    });
    if (request == sy::Outcome::Retry) {
        rt.failures++;
        std::uniform_real_distribution<double> unit(0, 1);
        rt.retryAt = now + sy::backoffSeconds(rt.failures, unit(s.random), retryAfter);
        std::vector<long long> waiting;
        for (const Result &r : results)
            if (r.state == dbn::Delivery::Waiting) waiting.push_back(r.id);
        localdb::with([&](dbn::Database &d) {
            d.outboxSet(waiting, destination, dbn::Delivery::Waiting, why, (long long)now, (long long)rt.retryAt, nullptr);
        });
        rt.last = trf("Will try again in {n}: {why}", {{"n", std::to_string((long long)std::ceil(rt.retryAt - now)) + " s"}, {"why", why}});
    } else if (request == sy::Outcome::Stop) {
        rt.stopped = true;
        rt.last = why;
    } else {
        rt.failures = 0;
        rt.retryAt = 0;
        if (sent) rt.lastSent = now;
        rt.last = sent && dropped ? trf("Sent {n}; {d} refused: {why}", {{"n", std::to_string(sent)}, {"d", std::to_string(dropped)}, {"why", why}})
                  : sent          ? trf("Sent {n}.", {{"n", std::to_string(sent)}})
                  : dropped       ? trf("{d} refused: {why}", {{"d", std::to_string(dropped)}, {"why", why}})
                                  : rt.last;
    }
    markLogs();
    changed();
}

std::string adiOf(const adif::FieldList &f) { return adif::buildRecord(f, adif::Layout::RecordPerLine, "\n", adif::LengthUnit::Bytes, true).text; }

// The senders' replies come later: a block keeps a C++ reference as a reference, so each copies what its reply needs.
void sendQrz(const std::string &pipelineId, const dbn::OutboxQso &item) {
    std::string pipeline = pipelineId;
    struct { long long id; } q = {item.id};
    // A plain INSERT: Sync never adds OPTION=REPLACE (docs/design/SYNC_PLAN.md, section 5).
    ADIFQrzLogbookInsert(ADIFString(adiOf(item.fields)), NO, ^(NSString *reply, NSString *error) {
        if (error) {
            finish(pipeline, "qrz-logbook", {{q.id, dbn::Delivery::Waiting, ""}}, sy::Outcome::Retry, ADIFStd(error), 0);
            return;
        }
        adif::QrzReply r = adif::parseQrzReply(ADIFStd(reply));
        if (r.ok() || r.duplicate())
            finish(pipeline, "qrz-logbook", {{q.id, dbn::Delivery::Sent, r.duplicate() ? "duplicate" : ""}}, sy::Outcome::Sent, "", 0);
        else if (r.result == "AUTH")
            finish(pipeline, "qrz-logbook", {{q.id, dbn::Delivery::Waiting, ""}}, sy::Outcome::Stop,
                tr("QRZ.com refused the key: its API access lacks the privileges (AUTH). QRZ.com's guide says the Logbook API needs a subscription."),
                0);
        else if (r.result == "FAIL")
            finish(pipeline, "qrz-logbook", {{q.id, dbn::Delivery::Dropped, r.reason}}, sy::Outcome::Sent,
                   r.reason.empty() ? tr("no reason given") : r.reason, 0);
        else
            finish(pipeline, "qrz-logbook", {{q.id, dbn::Delivery::Waiting, ""}}, sy::Outcome::Retry, tr("QRZ.com's reply could not be read"), 0);
    });
}

void sendClubLog(const std::string &pipelineId, const std::vector<dbn::OutboxQso> &items) {
    std::string pipeline = pipelineId;
    std::vector<adif::services::ClubLogQso> qsos;
    std::vector<Result> waiting, noCall;
    std::string yours = settings::stationCall.get();
    std::vector<dbn::OutboxQso> sendable;
    for (const dbn::OutboxQso &q : items) {
        std::string call = get(q.fields, "STATION_CALLSIGN");
        if (call.empty()) call = yours;
        if (call.empty()) {
            noCall.push_back({q.id, dbn::Delivery::Dropped, tr("no STATION_CALLSIGN: Club Log needs the callsign it is logged under")});
            continue;
        }
        for (char &c : call) c = (char)std::toupper((unsigned char)c);
        qsos.push_back({call, adiOf(q.fields)});
        sendable.push_back(q);
    }
    if (qsos.empty()) {
        finish(pipeline, "clublog", noCall, sy::Outcome::Sent, tr("no STATION_CALLSIGN"), 0);
        return;
    }
    ADIFClubLogBatch(ADIFString(adif::services::clublogBatchJson(qsos)),
                     ^(NSInteger status, NSString *body, long long retryAfter, NSString *error) {
        std::vector<Result> results = noCall;
        auto all = [&](dbn::Delivery state, const std::string &note) {
            for (const dbn::OutboxQso &q : sendable) results.push_back({q.id, state, note});
        };
        if (error) {
            all(dbn::Delivery::Waiting, "");
            finish(pipeline, "clublog", results, sy::Outcome::Retry, ADIFStd(error), 0);
            return;
        }
        adif::services::ClubLogReply r = adif::services::parseClubLogReply((int)status, ADIFStd(body));
        long long wait = r.retryAfter > 0 ? r.retryAfter : retryAfter;
        if (r.http == 401 || r.http == 403 || r.http == 404) {
            all(dbn::Delivery::Waiting, "");
            finish(pipeline, "clublog", results, sy::Outcome::Stop,
                   r.http == 401 ? tr("Club Log didn't accept the token. Check it in Settings, Accounts.")
                                 : trf("Club Log refused it ({why}): the callsign must be one on the account the token belongs to.",
                                       {{"why", r.message}}),
                   0);
            return;
        }
        if (r.http == 422) {  // "fix the request; don't resend the same body"
            all(dbn::Delivery::Dropped, r.message);
            finish(pipeline, "clublog", results, sy::Outcome::Sent, r.message, 0);
            return;
        }
        if (!r.ok() || r.results.size() != sendable.size()) {  // 429, 5xx, or answers that can't be matched: later
            all(dbn::Delivery::Waiting, "");
            finish(pipeline, "clublog", results, sy::Outcome::Retry, r.ok() ? tr("Club Log's answer didn't name each QSO") : r.message, (double)wait);
            return;
        }
        std::string note;
        for (size_t k = 0; k < sendable.size(); ++k) {
            const adif::services::ClubLogResult &c = r.results[k];
            if (c.testMode)
                results.push_back({sendable[k].id, dbn::Delivery::Dropped, note = tr("a test-mode token: Club Log checked it and stored nothing")});
            else if (c.stored()) results.push_back({sendable[k].id, dbn::Delivery::Sent, c.status == "duplicate" ? "duplicate" : c.message});
            else results.push_back({sendable[k].id, dbn::Delivery::Dropped, note = c.message.empty() ? tr("rejected") : c.message});
        }
        finish(pipeline, "clublog", results, sy::Outcome::Sent, note, 0);
    });
}

void sendEqsl(const std::string &pipelineId, const dbn::OutboxQso &item) {
    std::string pipeline = pipelineId;
    struct { long long id; } q = {item.id};
    std::string file = "ADIF Lint\n<PROGRAMID:9>ADIF Lint<EOH>\n" + adiOf(item.fields);
    ADIFEqslUpload(ADIFString(file), @"adiflint.adi", ^(NSString *reply, NSString *error) {
        if (error) {
            finish(pipeline, "eqsl", {{q.id, dbn::Delivery::Waiting, ""}}, sy::Outcome::Retry, ADIFStd(error), 0);
            return;
        }
        adif::EqslReply e = adif::parseEqslReply(ADIFStd(reply));
        if (!e.errors.empty())  // its sign-in or service errors: as Uploads & Confirmations, stop
            finish(pipeline, "eqsl", {{q.id, dbn::Delivery::Waiting, ""}}, sy::Outcome::Stop, "eQSL: " + e.errors.front(), 0);
        else if (e.added == 1 || e.duplicate)
            finish(pipeline, "eqsl", {{q.id, dbn::Delivery::Sent, e.duplicate ? "duplicate" : ""}}, sy::Outcome::Sent, "", 0);
        else {
            std::string why = e.warnings.empty() ? tr("eQSL didn't add it") : e.warnings.front();
            finish(pipeline, "eqsl", {{q.id, dbn::Delivery::Dropped, why}}, sy::Outcome::Sent, why, 0);
        }
    });
}

// Before sending: what the log says of each QSO. One it marks sent (Y) is done; one marked not to send (N) is dropped.
std::vector<dbn::OutboxQso> checkLog(const std::string &pipeline, const AccountKind &a, std::vector<dbn::OutboxQso> items) {
    if (items.empty()) return items;
    const std::string &log = items.front().log;
    LogAccess access = accessOf(log);
    std::string text;
    if (!readLog(log, access == LogAccess::Elsewhere ? LogAccess::Disk : access, &text)) return items;
    adif::LintResult r = parsed(text);
    std::map<std::string, std::string> status;
    const char *field = adif::uploadFields(a.service).status;
    for (const adif::Record &rec : adif::records(text, r.model)) status.emplace(dbn::qsoKey(rec.fields), rec.get(field));
    std::vector<dbn::OutboxQso> out;
    double now = nowSeconds();
    localdb::with([&](dbn::Database &d) {
        for (dbn::OutboxQso &q : items) {
            auto it = status.find(q.qkey);
            std::string v = it == status.end() ? "" : it->second;
            if (v == "Y" || v == "y")
                d.outboxSet({q.id}, destinationOf(a.integration), dbn::Delivery::Sent, tr("already sent, the log says"), (long long)now, 0, nullptr);
            else if (v == "N" || v == "n")
                d.outboxSet({q.id}, destinationOf(a.integration), dbn::Delivery::Dropped, tr("the log says not to send it (N)"), (long long)now, 0,
                            nullptr);
            else out.push_back(std::move(q));
        }
    });
    (void)pipeline;
    return out;
}

void send(const sy::Pipeline &p, const sy::Destination &dest, size_t count) {
    const AccountKind *a = accountKind(dest.target);
    Runtime &rt = runtimeOf(p.id, dest.target);
    if (!a) return;
    if (!integrations::usableLabel(a->integration)) {
        rt.stopped = true;
        rt.last = trf("No {account} account set up: add it in Settings, Accounts.", {{"account", accountName(dest.target)}});
        changed();
        return;
    }
    std::vector<dbn::OutboxQso> items;
    localdb::with([&](dbn::Database &d) {
        items = d.outboxWaiting(p.id, destinationOf(dest.target), std::max<size_t>(1, std::min(count, a->perRequest)));
    });
    items = checkLog(p.id, *a, items);
    if (items.empty()) {
        markLogs();
        changed();
        return;
    }
    rt.inflight = true;
    rt.now = false;
    rt.last = trf("Sending {qsos}…", {{"qsos", plural(items.size(), "QSO")}});
    changed();
    if (a->service == adif::UploadService::QRZ) sendQrz(p.id, items.front());
    else if (a->service == adif::UploadService::ClubLog) sendClubLog(p.id, items);
    else sendEqsl(p.id, items.front());
}

#pragma mark - Log files watched, and the tick

// A local log file a pipeline takes QSOs from: what has been added to it since it was last looked at. The first look only
// notes the QSOs already there (they are never taken); later ones take each QSO not seen before, through the steps, into
// the pipeline: straight to its accounts and logbooks when its log is this file, else written into its log first.
std::map<std::string, std::string> gFileMarks;  // pipeline|file: what the file was when last read

std::string fileMark(const std::string &file) {
    if (path() == file) {  // the open document: its length and its last part
        std::string_view t = adifhost::text(scintilla());
        std::string_view tail = t.substr(t.size() > 2048 ? t.size() - 2048 : 0);
        return "doc:" + std::to_string(t.size()) + ":" + std::to_string(std::hash<std::string_view>()(tail));
    }
    struct stat st {};
    if (stat(file.c_str(), &st) != 0) return "";
    return "file:" + std::to_string((long long)st.st_mtimespec.tv_sec) + "." + std::to_string(st.st_mtimespec.tv_nsec) + ":" +
           std::to_string((long long)st.st_size);
}

void scanFileSources() {
    for (const sy::Pipeline &p : s.pipelines) {
        if (!p.on) continue;
        auto logDest = std::find_if(p.destinations.begin(), p.destinations.end(), [](const sy::Destination &d) { return d.kind == "log" && d.on; });
        for (const std::string &src : p.sources) {
            if (!sy::isFileSource(src)) continue;
            std::string file = sy::fileOf(src), mark = fileMark(file), key = p.id + "|" + file;
            if (mark.empty() || gFileMarks[key] == mark) continue;
            gFileMarks[key] = mark;
            std::string text;
            if (!readLog(file, path() == file ? LogAccess::Active : LogAccess::Disk, &text)) continue;
            adif::LintResult r = parsed(text);
            std::vector<adif::Record> records = adif::records(text, r.model);
            std::vector<std::string> keys;
            for (const adif::Record &rec : records) keys.push_back(dbn::qsoKey(rec.fields));
            long long seenBefore = 0;
            std::vector<std::string> fresh;
            localdb::with([&](dbn::Database &d) {
                seenBefore = d.seenCount(p.id, src);
                fresh = d.seenNew(p.id, src, keys, nullptr);
            });
            if (seenBefore == 0 || fresh.empty()) continue;  // the first look: what is there stays as it is
            std::set<std::string> wanted(fresh.begin(), fresh.end());
            std::vector<adif::FieldList> taken;
            for (const adif::Record &rec : records)
                if (wanted.count(dbn::qsoKey(rec.fields))) {
                    adif::FieldList f = rec.fields;
                    runSteps(p, f);
                    taken.push_back(std::move(f));
                }
            if (taken.empty() || logDest == p.destinations.end()) continue;
            if (logDest->target == file) {
                written(p.id, file, taken);  // in its log already
            } else {
                std::vector<adif::CapturedQso> qsos;
                for (adif::FieldList &f : taken) {
                    adif::CapturedQso q;
                    q.source = files::fileName(file);
                    q.fields = std::move(f);
                    q.pipeline = p.id;
                    q.log = logDest->target;
                    qsos.push_back(std::move(q));
                }
                capture::take(std::move(qsos));
            }
        }
    }
}

// Every few seconds: each account of each pipeline that is on, sent what its timing says is due, at its service's rate.
void tick() {
    load();
    scanFileSources();
    if (ADIFOffline()) return;
    double now = nowSeconds();
    if (now - s.lastPrune > 3600) {
        s.lastPrune = now;
        localdb::with([&](dbn::Database &d) { d.outboxPrune((long long)now - kKeepDoneDays * 86400); });
    }
    for (const sy::Pipeline &p : s.pipelines) {
        if (!p.on) continue;
        for (const sy::Destination &dest : p.destinations) {
            if (dest.kind != "account" || !dest.on || !accountKind(dest.target)) continue;
            Runtime &rt = runtimeOf(p.id, dest.target);
            if (rt.inflight || rt.stopped) continue;
            dbn::OutboxCounts c;
            localdb::with([&](dbn::Database &d) { c = d.outboxCounts(p.id, destinationOf(dest.target)); });
            if (c.waiting == 0) continue;
            sy::DestinationState st;
            st.waiting = (size_t)c.waiting;
            st.oldestWaiting = (double)c.oldestWaiting;
            st.newestWaiting = (double)c.newestWaiting;
            st.lastSent = std::max(rt.lastSent, (double)c.lastSent);
            st.retryAt = std::max(rt.retryAt, (double)c.retryAt);
            st.sessionEnded = s.sessionEnded;
            const sy::Limits &limits = sy::limitsFor(dest.target);
            sy::Plan plan = sy::plan(dest.schedule, limits, st, now, localMinutes());
            bool asked = rt.now && st.retryAt <= now;
            if (!plan.due && !asked) continue;
            if (!bucketOf(dest.target).take(now)) continue;
            send(p, dest, plan.batch || asked ? (size_t)c.waiting : 1);
        }
    }
}

}  // namespace

#pragma mark - The pipelines

std::vector<sy::Pipeline> pipelines() {
    load();
    return s.pipelines;
}

void setPipelines(const std::vector<sy::Pipeline> &list) {
    load();
    for (const sy::Pipeline &old : s.pipelines)
        if (std::none_of(list.begin(), list.end(), [&](const sy::Pipeline &p) { return p.id == old.id; })) {
            localdb::with([&](dbn::Database &d) { d.outboxForget(old.id); });
            for (auto it = s.runtime.begin(); it != s.runtime.end();)
                it = it->first.rfind(old.id + "|", 0) == 0 ? s.runtime.erase(it) : std::next(it);
        }
    s.pipelines = list;
    sy::save(list, settings::writerOf({&settings::syncPipelines.spec, &settings::syncPipeline.spec}));
    changed();
}

std::vector<std::string> accountsSupported() {
    std::vector<std::string> out;
    for (const AccountKind &a : kAccounts) out.push_back(a.integration);
    return out;
}

std::string pipelineName(const sy::Pipeline &p) { return p.name.empty() ? tr("Logs") : p.name; }

namespace {

// A pipeline's part by name, as its summary and the Logbook's question say it: a source, a step, a log, a logbook or an account.
std::string partName(const std::string &kind, const std::string &id) {
    if (kind == "source") {
        if (sy::isFileSource(id)) return files::fileName(sy::fileOf(id));
        if (const adif::apps::Instance *i = applications::instance(id))
            if (const adif::apps::App *a = adif::apps::find(i->app))
                return a->protocol == adif::apps::Protocol::FileWatch && !i->path.empty() ? files::fileName(i->path) : std::string(a->name);
        return tr("an application removed");
    }
    if (kind == "step") {
        sy::Step st = sy::parseStep(id);
        if (st.kind == "station") return tr("station fields");
        if (st.kind == "country") return tr("country data");
        if (st.kind == "park") return tr("park data");
        if (st.kind == "program") return tr("program data");
        if (st.kind == "add" && !st.field.empty())
            return trf(st.replace ? "{field} set to \"{value}\"" : "{field} \"{value}\" where it has none",
                       {{"field", st.field}, {"value", st.value}});
        if (st.kind == "remove" && !st.field.empty()) return trf("{field} removed", {{"field", st.field}});
        return tr("a step still to set up");
    }
    if (kind == "log") return files::fileName(id);
    if (kind == "logbook") {
        std::string name = tr("a local logbook");
        localdb::with([&](dbn::Database &d) {
            for (const dbn::Logbook &l : d.logbooks())
                if (std::to_string(l.id) == id) name = trf("the {name} logbook", {{"name", l.name}});
        });
        return name;
    }
    return accountName(id);
}

// A pipeline's log (switched on), its QSOs' outbox; null when it has none.
const sy::Destination *pipelineLog(const sy::Pipeline &p) {
    for (const sy::Destination &d : p.destinations)
        if (d.kind == "log" && d.on) return &d;
    return nullptr;
}

// When an account destination is sent to, in words.
std::string timingWords(const sy::Schedule &when) {
    switch (when.timing) {
        case sy::Timing::AsLogged: return tr("each as it's logged");
        case sy::Timing::EndOfSession: return tr("at the end of the session");
        case sy::Timing::EveryMinutes: return trf("every {n} minutes", {{"n", std::to_string(std::max(15, when.everyMinutes))}});
        case sy::Timing::Daily: return trf("daily at {time}", {{"time", when.dailyAt}});
        case sy::Timing::OnRequest: return tr("when you ask");
    }
    return "";
}

// Items in a line, as a list in words: "FT8.adi, the Home logbook".
std::string listOf(const std::vector<std::string> &items) {
    std::string o;
    for (const std::string &i : items) o += (o.empty() ? "" : ", ") + i;
    return o;
}

// An account destination with its timing: "Club Log (daily at 23:00)".
std::string accountWithTiming(const sy::Destination &d) {
    return trf("{account} ({when})", {{"account", accountName(d.target)}, {"when", timingWords(d.schedule)}});
}

}  // namespace

// Its sources, steps and destinations, in whole sentences to translate (the Sync page's card).
std::string summary(const sy::Pipeline &p) {
    std::vector<std::string> from, steps, places, accounts;
    for (const std::string &src : p.sources) from.push_back(partName("source", src));
    for (const std::string &st : p.steps) steps.push_back(partName("step", st));
    for (const sy::Destination &d : p.destinations) {
        if (!d.on) continue;
        if (d.kind == "account") accounts.push_back(accountWithTiming(d));
        else places.push_back(partName(d.kind, d.target));
    }
    const std::string sources = from.empty() ? tr("no application yet") : listOf(from);
    std::string out = places.empty() ? trf("QSOs from {sources} go nowhere yet: add a log.", {{"sources", sources}})
                    : steps.empty()  ? trf("QSOs from {sources} go into {places}.", {{"sources", sources}, {"places", listOf(places)}})
                                     : trf("QSOs from {sources} go into {places} with {steps}.",
                                           {{"sources", sources}, {"places", listOf(places)}, {"steps", listOf(steps)}});
    if (!accounts.empty()) out += " " + trf("Online: {accounts}.", {{"accounts", listOf(accounts)}});
    return out;
}

#pragma mark - QSOs in

std::vector<adif::CapturedQso> assign(const adif::CapturedQso &q) {
    load();
    std::vector<adif::CapturedQso> out;
    for (const sy::Pipeline &p : s.pipelines) {
        if (!p.on || q.app.empty() || std::find(p.sources.begin(), p.sources.end(), q.app) == p.sources.end()) continue;
        auto log = std::find_if(p.destinations.begin(), p.destinations.end(), [](const sy::Destination &d) { return d.kind == "log" && d.on; });
        if (log == p.destinations.end()) continue;  // no log: it can't take QSOs (the log is the outbox)
        adif::CapturedQso copy = q;
        copy.pipeline = p.id;
        copy.log = log->target;
        if (copy.kind != adif::CapturedQso::Kind::Delete)
            runSteps(p, copy.fields);
        out.push_back(std::move(copy));
    }
    if (out.empty()) out.push_back(q);
    return out;
}

void written(const std::string &pipeline, const std::string &log, const std::vector<adif::FieldList> &qsos) {
    load();
    auto p = std::find_if(s.pipelines.begin(), s.pipelines.end(), [&](const sy::Pipeline &x) { return x.id == pipeline; });
    if (p == s.pipelines.end() || qsos.empty()) return;
    std::vector<std::string> accounts;
    std::vector<long long> logbooks;
    for (const sy::Destination &d : p->destinations) {
        if (!d.on) continue;
        if (d.kind == "account" && accountKind(d.target)) accounts.push_back(destinationOf(d.target));
        else if (d.kind == "logbook") logbooks.push_back(std::atoll(d.target.c_str()));
    }
    std::string now = utcNow("%Y-%m-%dT%H:%M:%SZ");
    localdb::with([&](dbn::Database &d) {
        for (long long book : logbooks)
            if (book > 0) d.addQsos(book, qsos, pipelineName(*p), now, nullptr);
        if (!accounts.empty()) d.outboxAdd(pipeline, log, qsos, accounts, (long long)nowSeconds(), nullptr);
    });
    if (!logbooks.empty()) localdb::changed();
    changed();
    dispatch_async(dispatch_get_main_queue(), ^{ tick(); });  // as logged: now, not at the next tick
}

#pragma mark - The Logbook's QSOs, sent through a pipeline

SendPlan sendPlan(const std::string &pipeline, const std::string &log) {
    load();
    SendPlan out;
    auto p = std::find_if(s.pipelines.begin(), s.pipelines.end(), [&](const sy::Pipeline &x) { return x.id == pipeline; });
    if (p == s.pipelines.end()) {
        out.refused = tr("That pipeline is gone: Settings → Sync lists those there are.");
        return out;
    }
    out.name = pipelineName(*p);
    if (!p->on) out.refused = trf("{pipeline} is switched off in Settings → Sync.", {{"pipeline", out.name}});
    else if (!pipelineLog(*p))
        out.refused = trf("{pipeline} has no log to write into: choose one in Settings → Sync.", {{"pipeline", out.name}});
    if (!out.refused.empty()) return out;
    std::vector<std::string> steps, places;
    bool fromSpots = false;
    for (const std::string &text : p->steps) {
        steps.push_back(partName("step", text));
        std::string kind = sy::parseStep(text).kind;
        fromSpots = fromSpots || kind == "park" || kind == "program";
    }
    bool online = false;
    for (const sy::Destination &d : p->destinations) {
        if (!d.on) continue;
        if (d.kind == "log")
            places.push_back(d.target == log ? trf("{log}, which has them already", {{"log", files::fileName(log)}})
                                             : files::fileName(d.target));
        else if (d.kind == "logbook") places.push_back(partName("logbook", d.target));
        else if (accountKind(d.target)) {
            places.push_back(accountWithTiming(d));
            online = true;
        }
    }
    if (!steps.empty()) out.detail = trf("Its steps first: {steps}.", {{"steps", listOf(steps)}}) + " ";
    out.detail += trf("Then into: {places}.", {{"places", listOf(places)}});
    if (online) out.detail += " " + tr("The online logbooks get only the QSOs not yet sent to them.");
    if (fromSpots)
        out.detail += " " + tr("The park and program steps fill in from spots heard now, so an older QSO usually gets nothing from them.");
    return out;
}

bool sendLogged(const std::string &pipeline, const std::string &log, const std::vector<adif::FieldList> &qsos, std::string *why) {
    SendPlan plan = sendPlan(pipeline, log);
    if (!plan.refused.empty() || log.empty()) {
        if (why) *why = plan.refused.empty() ? tr("The log has no file yet: save it first.") : plan.refused;
        return false;
    }
    load();
    const sy::Pipeline &p = *std::find_if(s.pipelines.begin(), s.pipelines.end(), [&](const sy::Pipeline &x) { return x.id == pipeline; });
    const sy::Destination &logDest = *pipelineLog(p);  // the plan found it
    std::vector<adif::FieldList> copies = qsos;
    for (adif::FieldList &f : copies) runSteps(p, f);
    if (logDest.target == log) {
        written(p.id, log, copies);  // in its log already: its logbooks and accounts
        return true;
    }
    std::vector<adif::CapturedQso> taken;  // into its log first (one it has already is left out), then as Capture's are
    for (adif::FieldList &f : copies) {
        adif::CapturedQso q;
        q.source = files::fileName(log);
        q.fields = std::move(f);
        q.pipeline = p.id;
        q.log = logDest.target;
        taken.push_back(std::move(q));
    }
    capture::take(std::move(taken));
    return true;
}

#pragma mark - Commands and status

void sessionStarted() {
    s.sessionEnded = false;
    changed();
}

void sessionEnded() {
    s.sessionEnded = true;
    changed();
    dispatch_async(dispatch_get_main_queue(), ^{ tick(); });
}

void sendNow(const std::string &pipeline, const std::string &account) {
    load();
    for (const sy::Pipeline &p : s.pipelines)
        for (const sy::Destination &d : p.destinations)
            if (d.kind == "account" && (pipeline.empty() || p.id == pipeline) && (account.empty() || d.target == account)) {
                Runtime &rt = runtimeOf(p.id, d.target);
                rt.now = true;
                rt.retryAt = 0;
            }
    tick();
}

void retry(const std::string &pipeline, const std::string &account) {
    Runtime &rt = runtimeOf(pipeline, account);
    rt.stopped = false;
    rt.failures = 0;
    rt.retryAt = 0;
    rt.last.clear();
    changed();
    tick();
}

NSString *stateWord(const Status &st) {
    if (st.state == State::Off) return T(@"Off");
    if (st.state == State::Stopped) return T(@"Needs attention");
    if (st.state == State::Sending) return T(@"Sending");
    return st.waiting ? TP(@"{n} waiting", @"{n} waiting", st.waiting) : st.sent ? TP(@"{n} sent", @"{n} sent", st.sent) : T(@"Ready");
}

std::vector<Status> status() {
    load();
    std::vector<Status> out;
    double now = nowSeconds();
    for (const sy::Pipeline &p : s.pipelines)
        for (const sy::Destination &d : p.destinations) {
            if (d.kind != "account") continue;
            Status st;
            st.pipeline = p.id, st.account = d.target, st.name = accountName(d.target);
            Runtime &rt = runtimeOf(p.id, d.target);
            dbn::OutboxCounts c;
            localdb::with([&](dbn::Database &db) { c = db.outboxCounts(p.id, destinationOf(d.target)); });
            st.waiting = c.waiting, st.sent = c.sent, st.dropped = c.dropped;
            if (!accountKind(d.target)) {
                st.state = State::Off;
                st.line = tr("Sync doesn't send to this account yet: use Uploads & Confirmations.");
            } else if (!p.on || !d.on) {
                st.state = State::Off;
                st.line = c.waiting ? trf("Off: {n} waiting.", {{"n", std::to_string(c.waiting)}}) : tr("Off.");
            } else if (rt.stopped) {
                st.state = State::Stopped;
                st.line = trf("Stopped: {why}", {{"why", rt.last}});
            } else if (rt.inflight) {
                st.state = State::Sending;
                st.line = rt.last;
            } else if (ADIFOffline() && c.waiting) {
                st.state = State::Held;
                st.line = trf("{n} waiting: Offline Mode is on.", {{"n", std::to_string(c.waiting)}});
            } else if (c.waiting) {
                sy::DestinationState ds;
                ds.waiting = (size_t)c.waiting, ds.oldestWaiting = (double)c.oldestWaiting, ds.newestWaiting = (double)c.newestWaiting;
                ds.lastSent = std::max(rt.lastSent, (double)c.lastSent), ds.retryAt = std::max(rt.retryAt, (double)c.retryAt);
                ds.sessionEnded = s.sessionEnded;
                sy::Plan plan = sy::plan(d.schedule, sy::limitsFor(d.target), ds, now, localMinutes());
                st.state = ds.retryAt > now ? State::Held : State::Waiting;
                st.line = trf("{n} waiting: {why}",
                              {{"n", std::to_string(c.waiting)}, {"why", rt.retryAt > now && !rt.last.empty() ? rt.last : plan.why}});
            } else {
                st.state = State::Idle;
                st.line = !rt.last.empty() ? rt.last : c.sent ? trf("{n} sent.", {{"n", std::to_string(c.sent)}}) : tr("Nothing to send yet.");
            }
            out.push_back(std::move(st));
        }
    return out;
}

#pragma mark - Lifetime

void startIfWanted() {
    load();
    if (s.timer) return;
    s.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(s.timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTickSeconds * NSEC_PER_SEC)),
                              (uint64_t)(kTickSeconds * NSEC_PER_SEC), NSEC_PER_SEC / 2);
    dispatch_source_set_event_handler(s.timer, ^{ tick(); });
    dispatch_resume(s.timer);
    static dispatch_once_t observed;
    dispatch_once(&observed, ^{
        settings::observeOnMain({&settings::offline.spec}, nil, ^(NSNotification *) {
            changed();
            tick();
        });
        // An account set up or changed: the destinations stopped for want of it try again.
        ui::observeOnMain(ADIFAccountsChangedNotification, nil, nil, ^(NSNotification *) {
            for (auto &[key, rt] : s.runtime)
                if (rt.stopped) rt.stopped = false, rt.failures = 0, rt.retryAt = 0, rt.last.clear();
            changed();
            tick();
        });
    });
    markLogs();
}

void documentActivated() {
    dispatch_async(dispatch_get_main_queue(), ^{
        markLogs();
        changed();
    });
}

void shutdown() {
    if (s.timer) dispatch_source_cancel(s.timer), s.timer = nil;
}

}  // namespace syncengine
