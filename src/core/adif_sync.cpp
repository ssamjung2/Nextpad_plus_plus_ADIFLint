// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Sync's engine: see adif_sync.h. Its parts: what each service documents, timing, the token bucket, failures, what is
// due, the pipelines read and written, the steps, park and program data, and a pipeline's summary.
#include "adif_sync.h"

#include "adif_enrich.h"
#include "adif_settings.h"
#include "adif_spec.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <ctime>

namespace adif::sync {
namespace {

// MARK: - What each service documents

// What each service documents (read 2026-11-07 unless said; docs/SYNC_PLAN.md, section 6). Where a service publishes no
// number, minSeconds is ADIF Lint's own conservative choice, said so in `source`.
const Limits kLimits[] = {
    {"qrz-logbook", 1.0, 0, 0, false, 0, Timing::AsLogged,
     "QRZ Logbook API Developer Guide (updated 2025-03-07, read 2026-11-08 from the user's saved copy): INSERT \"inserts one "
     "record\" and needs a subscription; no rate published, though a generic user agent \"could be subject to rate limiting\" "
     "(one a second is ADIF Lint's choice)"},
    {"clublog", 1.0, 60, 1000, true, 2, Timing::AsLogged,
     "Club Log REST API (clublog.org/support/knowledgebase/rest-api, updated 2026-10-30, read 2026-11-08): \"60 requests in a minute and "
     "1,000 requests in a UTC day, for the account\"; POST /qso for a contact just made, \"not the way to send a backlog\"; "
     "/qso/batch takes one to a hundred and counts as one request"},
    {"lotw", 60.0, 0, 0, true, 1, Timing::EndOfSession,
     "LoTW: \"Uploading all of a log's QSOs should not be routine\"; TQSL signs a file, so every upload is a batch (a minute apart is "
     "ADIF Lint's choice)"},
    {"eqsl", 1.0, 0, 0, true, 25, Timing::AsLogged, "eQSL.cc ImportADIF (revised 1 March 2026): one QSO in real time, or several by POST"},
    {"hamqth", 1.0, 0, 0, false, 0, Timing::AsLogged, "HamQTH API v2 (3 October 2026): one QSO a request; not for thousands"},
    {"wrl", 1.0, 60, 5000, true, 50, Timing::AsLogged,
     "World Radio League API 1.1.0: 60 writes a minute, 5,000 a day, one contact a POST, /v1/imports for files"},
    {"wavelog", 1.0, 0, 0, true, 25, Timing::AsLogged, "Wavelog API: several QSOs a request; limits are the instance owner's"},
    {"qrzcq-log", 60.0, 1, 0, true, 1, Timing::AsLogged, "QRZCQ: \"You should post no more than 1x per minute\""},
    {"eqsl-info", 0.5, 120, 0, true, 25, Timing::AsLogged, "eQSL.info: 120 requests a minute per key"},
    {"hrdlog", 1.0, 0, 0, false, 0, Timing::AsLogged, "HRDLog.net: no current documentation found (one a second is ADIF Lint's choice)"},
    {"clubsota", 5.0, 0, 0, true, 1, Timing::EndOfSession, "ClubsOTA: one activation log per park, so a session's QSOs go together"},
    {"dxqso", 5.0, 0, 0, true, 1, Timing::EndOfSession, "DxQSO: files of up to 500 QSOs"},
};
const Limits kDefault = {"", 1.0, 0, 0, false, 0, Timing::AsLogged, "not documented: one request a second"};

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

std::string join(const std::vector<std::string> &v, const std::string &sep, const std::string &last) {
    std::string out;
    for (size_t i = 0; i < v.size(); ++i) out += (i == 0 ? "" : i + 1 == v.size() ? last : sep) + v[i];
    return out;
}

int number(const std::string &s, int fallback) {
    char *end = nullptr;
    long v = std::strtol(s.c_str(), &end, 10);
    return end && *end == 0 && !s.empty() ? (int)v : fallback;
}

int minutesOf(const std::string &hhmm) {  // "23:00" -> 1380; -1 not a time
    int h = 0, m = 0;
    char extra = 0;
    if (std::sscanf(hhmm.c_str(), "%d:%d%c", &h, &m, &extra) != 2 || h < 0 || h > 23 || m < 0 || m > 59) return -1;
    return h * 60 + m;
}

std::string phrase(const Schedule &s) {
    switch (s.timing) {
        case Timing::AsLogged: return "each as it's logged";
        case Timing::EndOfSession: return "at the end of the session";
        case Timing::EveryMinutes: return "every " + std::to_string(std::max(15, s.everyMinutes)) + " minutes";
        case Timing::Daily: return "daily at " + s.dailyAt;
        case Timing::OnRequest: return "when you ask";
    }
    return "";
}

}  // namespace

// MARK: - Timing

const char *timingName(Timing t) {
    switch (t) {
        case Timing::AsLogged: return "as-logged";
        case Timing::EndOfSession: return "end-of-session";
        case Timing::EveryMinutes: return "every";
        case Timing::Daily: return "daily";
        case Timing::OnRequest: return "on-request";
    }
    return "as-logged";
}

Timing timingFromName(std::string_view n) {
    if (n == "end-of-session") return Timing::EndOfSession;
    if (n == "every") return Timing::EveryMinutes;
    if (n == "daily") return Timing::Daily;
    if (n == "on-request") return Timing::OnRequest;
    return Timing::AsLogged;
}

const Limits &limitsFor(std::string_view destination) {
    for (const Limits &l : kLimits)
        if (destination == l.destination) return l;
    return kDefault;
}

// MARK: - Token bucket

void TokenBucket::refill(double now) {
    if (last_ >= 0 && now > last_) tokens_ = std::min(capacity_, tokens_ + (now - last_) * rate_);
    last_ = now;
}

bool TokenBucket::take(double now) {
    refill(now);
    if (tokens_ < 1) return false;
    tokens_ -= 1;
    return true;
}

double TokenBucket::waitFor(double now) {
    refill(now);
    return tokens_ >= 1 || rate_ <= 0 ? 0 : (1 - tokens_) / rate_;
}

TokenBucket bucketFor(const Limits &l) {
    double rate = l.minSeconds > 0 ? 1.0 / l.minSeconds : 1.0;
    if (l.perMinute > 0) rate = std::min(rate, l.perMinute / 60.0);
    return TokenBucket(1, rate);  // no bursts: one request, then the next when its time comes
}

// MARK: - Failures

Outcome classify(int status, bool networkFailed, bool serviceSaysDuplicate) {
    if (networkFailed) return Outcome::Retry;
    if (serviceSaysDuplicate) return Outcome::Sent;
    if (status >= 200 && status < 300) return Outcome::Sent;
    if (status == 401 || status == 403) return Outcome::Stop;
    if (status == 408 || status == 429 || status >= 500) return Outcome::Retry;
    if (status == 400 || status == 409 || status == 413 || status == 422) return Outcome::Drop;
    return Outcome::Retry;
}

double backoffSeconds(int attempt, double random, double retryAfter) {
    if (retryAfter > 0) return retryAfter;
    double base = std::min(3600.0, 60.0 * std::pow(2.0, std::max(0, attempt - 1)));
    double r = std::clamp(random, 0.0, 1.0);
    return base / 2 + r * base / 2;
}

// MARK: - What is due

Plan plan(const Schedule &s, const Limits &l, const DestinationState &d, double now, int nowLocalMinutes) {
    Plan p;
    if (d.stopped) {
        p.why = "stopped: its account needs fixing";
        return p;
    }
    if (d.waiting == 0) {
        p.why = "nothing waiting";
        return p;
    }
    if (s.timing == Timing::OnRequest) {
        p.why = "only when you ask";
        return p;
    }
    double rateAt = d.lastSent > 0 ? d.lastSent + l.minSeconds : 0;
    double holdAt = d.oldestWaiting + s.holdMinutes * 60.0;
    double at = std::max(rateAt, holdAt);
    p.batch = l.batches && l.batchAt > 0 && d.waiting >= (size_t)l.batchAt;
    switch (s.timing) {
        case Timing::AsLogged: p.why = "as logged"; break;
        case Timing::EndOfSession: {
            p.batch = l.batches;
            double quiet = d.newestWaiting + std::max(1, s.idleMinutes) * 60.0;
            if (!d.sessionEnded) at = std::max(at, quiet);
            p.why = d.sessionEnded ? "the session ended" : "after a quiet " + std::to_string(std::max(1, s.idleMinutes)) + " minutes";
            break;
        }
        case Timing::EveryMinutes: {
            p.batch = l.batches;
            int n = std::max(15, s.everyMinutes);
            at = std::max(at, (d.lastSent > 0 ? d.lastSent : d.oldestWaiting) + n * 60.0);
            p.why = "every " + std::to_string(n) + " minutes";
            break;
        }
        case Timing::Daily: {
            p.batch = l.batches;
            int target = minutesOf(s.dailyAt);
            if (target < 0) target = 23 * 60;
            // Sent in the last 12 hours counts as today's: a day's send is never twice, nor missed when Nextpad++ starts late.
            bool doneToday = d.lastSent > 0 && now - d.lastSent < 12 * 3600.0;
            double next = nowLocalMinutes >= target && !doneToday ? now                                              // its time came
                          : nowLocalMinutes < target          ? now + (target - nowLocalMinutes) * 60.0             // later today
                                                              : now + (1440 - nowLocalMinutes + target) * 60.0;     // tomorrow
            at = std::max(at, next);
            p.why = "daily at " + s.dailyAt;
            break;
        }
        case Timing::OnRequest: break;
    }
    if (d.retryAt > at) at = d.retryAt, p.why = "retrying after a failure";
    if (s.holdMinutes > 0 && holdAt >= at && holdAt > now) p.why = "waiting for the " + std::to_string(s.holdMinutes) + "-minute hold";
    p.due = at <= now;
    p.at = p.due ? now : at;
    return p;
}

// MARK: - Pipelines

std::vector<Pipeline> load(const Get &get) {
    std::vector<Pipeline> out;
    for (const std::string &id : split(get(settings::syncPipelines.key()), ',')) {
        std::string k = settings::syncPipeline.key() + id + ".";
        Pipeline p;
        p.id = id;
        p.name = get(k + "name");
        p.on = get(k + "on") != "0";
        // One key each (a file's path or a field's value may hold a comma); the comma lists an earlier version kept still read.
        int nSources = number(get(k + "sourceCount"), -1), nSteps = number(get(k + "stepCount"), -1);
        if (nSources >= 0)
            for (int i = 0; i < nSources; ++i) {
                std::string v = get(k + "source." + std::to_string(i));
                if (!v.empty()) p.sources.push_back(v);
            }
        else p.sources = split(get(k + "sources"), ',');
        if (nSteps >= 0)
            for (int i = 0; i < nSteps; ++i) {
                std::string v = get(k + "step." + std::to_string(i));
                if (!parseStep(v).kind.empty()) p.steps.push_back(v);
            }
        else p.steps = split(get(k + "steps"), ',');
        int n = number(get(k + "to"), 0);
        for (int i = 0; i < n; ++i) {
            std::string dk = k + "to." + std::to_string(i) + ".";
            Destination d;
            d.kind = get(dk + "kind");
            d.target = get(dk + "target");
            if (d.kind.empty() || d.target.empty()) continue;
            d.on = get(dk + "on") != "0";
            d.schedule.timing = timingFromName(get(dk + "timing"));
            d.schedule.everyMinutes = std::max(15, number(get(dk + "every"), 30));
            std::string daily = get(dk + "daily");
            if (minutesOf(daily) >= 0) d.schedule.dailyAt = daily;
            d.schedule.idleMinutes = std::max(1, number(get(dk + "idle"), 20));
            d.schedule.holdMinutes = std::max(0, number(get(dk + "hold"), 0));
            p.destinations.push_back(std::move(d));
        }
        out.push_back(std::move(p));
    }
    return out;
}

void save(const std::vector<Pipeline> &pipelines, const Set &set) {
    std::string ids;
    for (const Pipeline &p : pipelines) {
        ids += (ids.empty() ? "" : ",") + p.id;
        std::string k = settings::syncPipeline.key() + p.id + ".";
        set(k + "name", p.name);
        set(k + "on", p.on ? "1" : "0");
        set(k + "sources", "");
        set(k + "steps", "");
        set(k + "sourceCount", std::to_string(p.sources.size()));
        for (size_t i = 0; i < p.sources.size(); ++i) set(k + "source." + std::to_string(i), p.sources[i]);
        set(k + "stepCount", std::to_string(p.steps.size()));
        for (size_t i = 0; i < p.steps.size(); ++i) set(k + "step." + std::to_string(i), p.steps[i]);
        set(k + "to", std::to_string(p.destinations.size()));
        for (size_t i = 0; i < p.destinations.size(); ++i) {
            const Destination &d = p.destinations[i];
            std::string dk = k + "to." + std::to_string(i) + ".";
            set(dk + "kind", d.kind);
            set(dk + "target", d.target);
            set(dk + "on", d.on ? "1" : "0");
            set(dk + "timing", timingName(d.schedule.timing));
            set(dk + "every", std::to_string(d.schedule.everyMinutes));
            set(dk + "daily", d.schedule.dailyAt);
            set(dk + "idle", std::to_string(d.schedule.idleMinutes));
            set(dk + "hold", std::to_string(d.schedule.holdMinutes));
        }
    }
    set(settings::syncPipelines.key(), ids);
}

bool isFileSource(std::string_view source) { return source.rfind("file:", 0) == 0; }
std::string fileOf(std::string_view source) { return isFileSource(source) ? std::string(source.substr(5)) : std::string(); }

// MARK: - Steps

namespace {
std::string upperOf(std::string_view s) {
    std::string out(s);
    for (char &c : out) c = (char)std::toupper((unsigned char)c);
    return out;
}
std::string trimmedOf(std::string_view s) {
    size_t b = s.find_first_not_of(" \t"), e = s.find_last_not_of(" \t");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}
bool fieldName(const std::string &n) {
    if (n.empty()) return false;
    for (char c : n)
        if (!std::isalnum((unsigned char)c) && c != '_') return false;
    return true;
}
const std::string *find(const FieldList &f, std::string_view name) {
    for (const auto &p : f)
        if (equalsNoCase(p.first, name)) return &p.second;
    return nullptr;
}
bool has(const FieldList &f, std::string_view name) {
    const std::string *v = find(f, name);
    return v && !trimmedOf(*v).empty();
}
void put(FieldList &f, const std::string &name, const std::string &value) {
    for (auto &p : f)
        if (equalsNoCase(p.first, name)) {
            p.second = value;
            return;
        }
    f.emplace_back(name, value);
}
}  // namespace

Step parseStep(std::string_view text) {
    Step s;
    std::string t = trimmedOf(text);
    if (t == "station" || t == "country" || t == "park" || t == "program") {
        s.kind = t;
        return s;
    }
    if (t.rfind("remove:", 0) == 0) {
        s.field = upperOf(trimmedOf(t.substr(7)));
        if (s.field.empty() || fieldName(s.field)) s.kind = "remove";  // empty: just added, its field still to type (it does nothing)
        return s;
    }
    bool set = t.rfind("set:", 0) == 0;
    if (t.rfind("add:", 0) == 0 || set) {
        std::string rest = t.substr(4);
        size_t eq = rest.find('=');
        s.field = upperOf(trimmedOf(rest.substr(0, eq)));
        s.value = eq == std::string::npos ? std::string() : rest.substr(eq + 1);
        s.replace = set;
        if (s.field.empty() || fieldName(s.field)) s.kind = "add";
    }
    return s;
}

std::string stepText(const Step &s) {
    if (s.kind == "add") return (s.replace ? "set:" : "add:") + s.field + "=" + s.value;
    if (s.kind == "remove") return "remove:" + s.field;
    return s.kind;
}

void applyFieldStep(const Step &s, FieldList &qso) {
    if (s.field.empty()) return;  // not finished yet
    if (s.kind == "remove") {
        qso.erase(std::remove_if(qso.begin(), qso.end(), [&](const auto &p) { return equalsNoCase(p.first, s.field); }), qso.end());
    } else if (s.kind == "add" && !s.value.empty() && (s.replace || !has(qso, s.field))) {
        put(qso, s.field, s.value);
    }
}

// MARK: - Park and program data

namespace {
// A QSO's start, Unix seconds UTC; 0 when it doesn't say.
long long startOf(const FieldList &qso) {
    const std::string *d = find(qso, "QSO_DATE"), *t = find(qso, "TIME_ON");
    if (!d || d->size() != 8 || !t || t->size() < 4) return 0;
    struct tm tm {};
    tm.tm_year = std::atoi(d->substr(0, 4).c_str()) - 1900, tm.tm_mon = std::atoi(d->substr(4, 2).c_str()) - 1,
    tm.tm_mday = std::atoi(d->substr(6, 2).c_str());
    tm.tm_hour = std::atoi(t->substr(0, 2).c_str()), tm.tm_min = std::atoi(t->substr(2, 2).c_str()),
    tm.tm_sec = t->size() >= 6 ? std::atoi(t->substr(4, 2).c_str()) : 0;
    return (long long)timegm(&tm);
}
bool parkProgram(const Spot &s) {
    if (s.source == SpotSource::Pota || s.source == SpotSource::ClubsOTA || s.source == SpotSource::Wwff) return true;
    return s.source == SpotSource::Spothole && (equalsNoCase(s.program, "POTA") || equalsNoCase(s.program, "WWFF"));
}
bool otherProgram(const Spot &s) { return s.source == SpotSource::Spothole && !s.program.empty() && !parkProgram(s); }
}  // namespace

void activationFromSpots(FieldList &qso, const std::vector<Spot> &spots, bool parks, long long before) {
    const std::string *call = find(qso, "CALL");
    if (!call || call->empty()) return;
    std::string base = lookupCall(*call);
    const std::string *band = find(qso, "BAND");
    long long start = startOf(qso);
    const Spot *best = nullptr;
    for (const Spot &s : spots) {
        if (!(parks ? parkProgram(s) : otherProgram(s))) continue;
        if (lookupCall(s.activator) != base) continue;
        if (band && !band->empty() && !s.band.empty() && !equalsNoCase(*band, s.band)) continue;
        if (start && s.epoch && (s.epoch < start - before || s.epoch > start + 600)) continue;
        if (!best || s.epoch > best->epoch) best = &s;
    }
    if (best) {
        bool hasSig = has(qso, "SIG");
        for (const auto &[name, value] : spotQsoFields(*best)) {
            if (name == "CALL" || name == "FREQ" || name == "BAND" || name == "MODE" || name == "SUBMODE" || value.empty()) continue;
            if ((name == "SIG" || name == "SIG_INFO") && hasSig) continue;  // the QSO's own program stays
            if (!has(qso, name)) put(qso, name, value);
        }
    }
    programRefs(qso, parks);
}

void programRefs(FieldList &qso, bool parks) {
    const std::string *sig = find(qso, "SIG"), *info = find(qso, "SIG_INFO");
    if (!sig || !info || trimmedOf(*info).empty()) return;
    std::string program = upperOf(trimmedOf(*sig)), field;
    if (parks) field = program == "POTA" ? "POTA_REF" : program == "WWFF" ? "WWFF_REF" : "";
    else field = program == "SOTA" ? "SOTA_REF" : program == "IOTA" ? "IOTA" : "";
    if (!field.empty() && !has(qso, field)) put(qso, field, upperOf(trimmedOf(*info)));
}

std::string gridOf(double lat, double lon) {
    if (!(lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180)) return {};
    double x = std::min(lon + 180, 359.9999999), y = std::min(lat + 90, 179.9999999);
    std::string g;
    g += (char)('A' + (int)(x / 20)), g += (char)('A' + (int)(y / 10));
    g += (char)('0' + (int)(std::fmod(x, 20) / 2)), g += (char)('0' + (int)std::fmod(y, 10));
    g += (char)('a' + (int)(std::fmod(x, 2) * 12)), g += (char)('a' + (int)(std::fmod(y, 1) * 24));
    return g;
}

void parkPlace(FieldList &qso, const PotaParks &parks) {
    const std::string *ref = find(qso, "POTA_REF");
    if (!ref || ref->empty()) return;
    std::string first = ref->substr(0, ref->find(','));
    const PotaPark *park = parks.find(first);
    if (!park) return;
    if (park->placed && !has(qso, "GRIDSQUARE")) put(qso, "GRIDSQUARE", gridOf(park->lat, park->lon));
    if (park->location.rfind("US-", 0) == 0 && park->location.find(',') == std::string::npos && !has(qso, "STATE"))
        put(qso, "STATE", park->location.substr(3));
}

// MARK: - Ids and summary

std::string newId(const std::vector<Pipeline> &pipelines) {
    for (int n = 1;; ++n) {
        std::string id = "p" + std::to_string(n);
        if (std::none_of(pipelines.begin(), pipelines.end(), [&](const Pipeline &p) { return p.id == id; })) return id;
    }
}

std::string summary(const Pipeline &p, const std::function<std::string(const std::string &, const std::string &)> &nameOf) {
    std::vector<std::string> from, steps, logs, accounts;
    for (const std::string &s : p.sources) from.push_back(nameOf("source", s));
    for (const std::string &s : p.steps) steps.push_back(nameOf("step", s));
    for (const Destination &d : p.destinations) {
        if (!d.on) continue;
        if (d.kind == "account") accounts.push_back(nameOf("account", d.target) + " " + phrase(d.schedule));
        else logs.push_back(nameOf(d.kind, d.target));
    }
    std::string out = "QSOs from " + (from.empty() ? std::string("no application yet") : join(from, ", ", " and "));
    out += logs.empty() ? " go nowhere yet: add a log" : " go into " + join(logs, ", ", " and ");
    if (!steps.empty()) out += " with " + join(steps, ", ", " and ");
    if (!accounts.empty()) {
        std::string first = accounts[0];
        accounts.erase(accounts.begin());
        out += "; " + first + (accounts.empty() ? "" : ", " + join(accounts, ", ", " and "));
    }
    return out + ".";
}

}  // namespace adif::sync
