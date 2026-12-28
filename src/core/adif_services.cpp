// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The online services' requests and replies: see adif_services.h, which names each fact's source. Its parts: ClubsOTA,
// eQSL.info, DxQSO, QRZCQ, Club Log, the awards (ClubsOTA's and eQSL.info's, POTA's, QRZ.com's, LoTW's DXCC credits), the
// badges and the awards' order, Wavelog and OpenHamClock.
#include "adif_services.h"

#include "adif_json.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>

namespace adif::services {
namespace {

long long number(const json::Value *v) { return v && v->isNumber() ? (long long)v->number : -1; }

std::string text(const json::Value *v) { return v && v->isString() ? v->text : std::string(); }

// A string's text, or a number written as an integer when it is one ("22", not "22.000000"); "" otherwise.
std::string idText(const json::Value *v) {
    if (!v) return {};
    if (v->isString()) return v->text;
    if (v->isNumber()) {
        double d = v->number;
        if (d == (double)(long long)d) return std::to_string((long long)d);
        std::string s = std::to_string(d);
        while (!s.empty() && s.back() == '0') s.pop_back();
        if (!s.empty() && s.back() == '.') s.pop_back();
        return s;
    }
    return {};
}

std::string trim(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

std::string upper(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

}  // namespace

// MARK: - ClubsOTA

ClubsotaReply parseClubsotaReply(std::string_view body) {
    ClubsotaReply r;
    json::Value root;
    std::string why;
    if (!json::parse(body, &root, &why, 100'000) || !root.isObject()) {
        r.error = "not a ClubsOTA reply";
        return r;
    }
    const json::Value *ok = root.get("ok");
    r.ok = ok && ok->type == json::Value::Type::Bool && ok->boolean;
    if (!r.ok) {
        r.error = root.str("error");
        r.code = root.str("code");
        if (r.error.empty()) r.error = r.code.empty() ? "unexpected reply" : r.code;
    }
    if (const json::Value *data = root.get("data"); data && data->isObject()) {
        r.callsign = data->str("callsign");
        if (const json::Value *id = data->get("id"); id && id->isNumber()) r.logId = std::to_string(number(id));
        else r.logId = text(id);
        r.mutableUntil = data->str("mutable_until");
        if (const json::Value *pe = data->get("parse_errors")) {
            if (pe->isArray()) r.parseErrors = (long long)pe->size();
            else if (pe->isNumber()) r.parseErrors = number(pe);
            else if (pe->isObject()) r.parseErrors = (long long)pe->members.size();
        }
    }
    return r;
}

std::string clubsotaLogJson(std::string_view adif, std::string_view park) {
    return "{\"adif\":" + jsonQuote(adif) + ",\"park_reference\":" + jsonQuote(trim(park)) + "}";
}

std::vector<ParkLog> clubsotaParkLogs(std::string_view text, const DocModel &m, const std::vector<int> &groups) {
    std::vector<ParkLog> out;
    std::map<std::string, size_t> at;
    std::vector<Record> recs = records(text, m);
    std::map<int, const Record *> byGroup;
    for (const Record &r : recs) byGroup[r.group] = &r;
    for (int g : groups) {
        auto it = byGroup.find(g);
        if (it == byGroup.end()) continue;
        for (std::string park : myParks(*it->second)) {
            if (size_t a = park.find('@'); a != std::string::npos) park.resize(a);  // US-0001@US-ME: the park alone
            park = trim(park);
            if (park.empty()) continue;
            auto [pos, added] = at.emplace(park, out.size());
            if (added) out.push_back({park, {}});
            std::vector<int> &list = out[pos->second].groups;
            if (std::find(list.begin(), list.end(), g) == list.end()) list.push_back(g);
        }
    }
    return out;
}

std::string clubsotaSpotJson(std::string_view activator, std::string_view park, std::string_view frequencyMhz, std::string_view mode,
                             std::string_view comments) {
    std::string out = "{\"activator_callsign\":" + jsonQuote(trim(activator)) + ",\"park_reference\":" + jsonQuote(trim(park)) +
                      ",\"frequency\":" + jsonQuote(trim(frequencyMhz)) + ",\"mode\":" + jsonQuote(trim(mode));
    if (!trim(comments).empty()) out += ",\"comments\":" + jsonQuote(trim(comments));
    return out + "}";
}

// MARK: - eQSL.info

EqslInfoReply parseEqslInfoReply(std::string_view body) {
    EqslInfoReply r;
    json::Value root;
    std::string why;
    if (!json::parse(body, &root, &why, 100'000) || !root.isObject()) {
        r.message = "not an eQSL.info reply";
        return r;
    }
    const json::Value *error = root.get("error");
    if (error && error->isObject()) {
        r.code = error->str("code");
        r.message = error->str("message");
        if (r.message.empty()) r.message = r.code.empty() ? "unexpected reply" : r.code;
        return r;
    }
    const json::Value *data = root.get("data");
    r.ok = data != nullptr;
    if (!r.ok) {
        r.message = "unexpected reply";
        return r;
    }
    if (data->isObject()) {
        r.callsign = text(data->get("callsign"));
        r.parsed = number(data->get("parsed"));
        r.imported = number(data->get("imported"));
        r.skippedDuplicates = number(data->get("skipped_duplicates"));
        r.invalid = number(data->get("invalid"));
    }
    return r;
}

// MARK: - DxQSO

DxqsoReply parseDxqsoReply(std::string_view body, long status) {
    DxqsoReply r;
    json::Value root;
    std::string why;
    bool parsed = json::parse(body, &root, &why, 2'000'000) && root.isObject();
    if (parsed) {
        r.message = root.str("message");
        r.inserted = number(root.get("inserted"));
        r.updated = number(root.get("updated"));
        r.rejected = number(root.get("rejected"));
        if (const json::Value *list = root.get("results"); list && list->isArray())
            for (const json::Value &v : list->items) {
                if (!v.isObject()) continue;
                DxqsoResult d;
                d.action = v.str("action");
                d.qsoId = idText(v.get("qso_id"));
                d.call = idText(v.get("call"));
                d.date = idText(v.get("qso_date"));
                d.time = idText(v.get("time_on"));
                d.band = idText(v.get("band"));
                r.results.push_back(std::move(d));
            }
    }
    r.ok = status >= 200 && status < 300;
    if (!r.ok && r.message.empty()) {
        if (parsed) r.message = root.str("error");
        if (r.message.empty()) r.message = "HTTP " + std::to_string(status);
    }
    return r;
}

const DxqsoResult *findDxqsoResult(const DxqsoReply &r, std::string_view call, std::string_view date, std::string_view time,
                                   std::string_view band) {
    auto digits = [](std::string_view s) {
        std::string out;
        for (char c : s)
            if (c >= '0' && c <= '9') out += c;
        return out;
    };
    std::string d = digits(date), t = digits(time).substr(0, 4);
    for (const DxqsoResult &x : r.results)
        if (equalsNoCase(trim(x.call), trim(call)) && digits(x.date) == d && digits(x.time).substr(0, 4) == t &&
            equalsNoCase(trim(x.band), trim(band)))
            return &x;
    return nullptr;
}

std::string dxqsoPageRecords(std::string_view page, bool first) {
    if (first) return std::string(page);
    std::string lower(page);
    for (char &c : lower) c = (char)std::tolower((unsigned char)c);
    // A header is the text before <EOH>, unless a record ends first (a page of records only).
    size_t eoh = lower.find("<eoh>"), eor = lower.find("<eor>");
    if (eoh == std::string::npos || (eor != std::string::npos && eor < eoh)) return std::string(page);
    return std::string(page.substr(eoh + 5));
}

// MARK: - QRZCQ

std::string qrzcqLogUploadJson(std::string_view call, std::string_view key, std::string_view adif) {
    return "{\"auth\":{\"call\":" + jsonQuote(trim(call)) + ",\"key\":" + jsonQuote(trim(key)) + "},\"data\":{\"adif\":" + jsonQuote(adif) +
           "}}";
}

QrzcqReply parseQrzcqReply(std::string_view body) {
    QrzcqReply r;
    json::Value root;
    std::string why;
    if (!json::parse(body, &root, &why, 100'000) || !root.isObject()) {
        r.message = "not a QRZCQ reply";
        return r;
    }
    r.status = root.str("status");
    r.message = root.str("message");
    r.ok = equalsNoCase(r.status, "OK");
    r.queued = r.ok && equalsNoCase(r.message, "DATA_QUEUED");
    if (!r.ok && r.message.empty()) r.message = r.status.empty() ? "unexpected reply" : r.status;
    return r;
}

// MARK: - Club Log

std::string clublogBatchJson(const std::vector<ClubLogQso> &qsos) {
    std::string out = "{\"qsos\":[";
    for (size_t i = 0; i < qsos.size(); ++i)
        out += (i ? "," : "") + std::string("{\"call\":") + jsonQuote(qsos[i].call) + ",\"adif\":" + jsonQuote(qsos[i].adif) + "}";
    return out + "]}";
}

namespace {
ClubLogResult clublogResult(const json::Value &o) {
    ClubLogResult r;
    r.status = o.str("status");
    for (char &c : r.status) c = (char)std::tolower((unsigned char)c);
    r.qsoid = idText(o.get("qsoid"));
    r.message = o.str("message");
    if (r.message.empty()) r.message = o.str("warning");
    const json::Value *test = o.get("test_mode");
    r.testMode = test && test->type == json::Value::Type::Bool && test->boolean;
    return r;
}
}  // namespace

ClubLogReply parseClubLogReply(int httpStatus, std::string_view body) {
    ClubLogReply r;
    r.http = httpStatus;
    json::Value root;
    std::string why;
    bool parsed = json::parse(body, &root, &why, 200'000) && root.isObject();
    if (parsed) {
        if (const json::Value *e = root.get("error"); e && e->isObject()) {
            r.code = e->str("code");
            r.message = e->str("message");
            if (const json::Value *d = e->get("details"); d && d->isObject()) r.retryAfter = std::max(0LL, number(d->get("retry_after")));
        } else if (const json::Value *list = root.get("results"); list && list->isArray()) {
            for (const json::Value &item : list->items)
                if (item.isObject()) r.results.push_back(clublogResult(item));
        } else if (root.get("status")) {
            r.results.push_back(clublogResult(root));
        }
        if (r.code.empty() && r.message.empty() && (httpStatus < 200 || httpStatus >= 300)) r.message = root.str("message");
    }
    if (httpStatus < 200 || httpStatus >= 300) {
        if (r.code.empty()) r.code = httpStatus == 401 ? "unauthorized" : httpStatus == 403 ? "forbidden" : httpStatus == 404 ? "not_found"
                                     : httpStatus == 422 ? "unprocessable" : httpStatus == 429 ? "rate_limited"
                                                                                               : "http_" + std::to_string(httpStatus);
        if (r.message.empty()) r.message = "HTTP " + std::to_string(httpStatus);
    } else if (!parsed) {
        r.code = "unreadable";
        r.message = "Club Log's reply could not be read";
    }
    return r;
}

// MARK: - Awards: ClubsOTA's and eQSL.info's

namespace {

// The first of these members that is there and not null.
const json::Value *member(const json::Value *o, std::initializer_list<const char *> keys) {
    if (!o || !o->isObject()) return nullptr;
    for (const char *k : keys)
        if (const json::Value *v = o->get(k); v && v->type != json::Value::Type::Null) return v;
    return nullptr;
}

std::string memberText(const json::Value *o, std::initializer_list<const char *> keys) { return idText(member(o, keys)); }

double memberNumber(const json::Value *o, std::initializer_list<const char *> keys) {
    const json::Value *v = member(o, keys);
    if (!v) return -1;
    if (v->isNumber()) return v->number;
    if (v->isString() && !v->text.empty() && v->text.find_first_not_of("0123456789.") == std::string::npos) return std::atof(v->text.c_str());
    return -1;
}

bool isTrue(const json::Value *v) { return v && v->type == json::Value::Type::Bool && v->boolean; }

std::string badgeColour(std::string c) {
    c = trim(c);
    if (c.size() == 7 && c[0] == '#' && c.find_first_not_of("0123456789abcdefABCDEF", 1) == std::string::npos) return c;
    return {};
}

// The array a reply carries its list in: the envelope's data, when it is one, else the first of `keys` inside data
// that is.
const json::Value *listIn(const json::Value &root, std::initializer_list<const char *> keys) {
    const json::Value *data = root.isArray() ? &root : root.get("data");
    if (!data) return nullptr;
    if (data->isArray()) return data;
    for (const char *k : keys)
        if (const json::Value *v = data->get(k); v && v->isArray()) return v;
    return nullptr;
}

// A failed reply's message: ClubsOTA's {"ok": false, "error"} or eQSL.info's {"error": {"message"}}; "" when it didn't fail.
std::string replyError(const json::Value &root) {
    if (!root.isObject()) return {};
    if (const json::Value *ok = root.get("ok"); ok && ok->type == json::Value::Type::Bool && !ok->boolean) {
        std::string e = root.str("error");
        return e.empty() ? (root.str("code").empty() ? std::string("unexpected reply") : root.str("code")) : e;
    }
    if (const json::Value *e = root.get("error"); e && e->isObject()) {
        std::string m = e->str("message");
        return m.empty() ? (e->str("code").empty() ? std::string("unexpected reply") : e->str("code")) : m;
    }
    if (const json::Value *e = root.get("error"); e && e->isString() && !e->text.empty()) return e->text;
    return {};
}

bool parseReply(std::string_view body, json::Value *root, std::string *error, const char *site) {
    std::string why;
    if (!json::parse(body, root, &why, 2'000'000) || !(root->isObject() || root->isArray())) {
        if (error) *error = std::string("not a ") + site + " reply";
        return false;
    }
    std::string e = replyError(*root);
    if (!e.empty()) {
        if (error) *error = e;
        return false;
    }
    return true;
}

// The award an item names: by an id kept for the award (`idKeys`, or the id of a nested "award" or "definition"), its
// code, its name, else the item's own id. nullptr when none matches.
Award *awardFor(const json::Value &item, std::vector<Award> *awards, std::initializer_list<const char *> idKeys, std::string *id,
                std::string *code, std::string *name) {
    const json::Value *nested = member(&item, {"award", "definition", "award_definition"});
    *id = memberText(&item, idKeys);
    if (id->empty()) *id = memberText(nested, {"id"});
    *code = memberText(&item, {"code", "award_code", "slug"});
    if (code->empty()) *code = memberText(nested, {"code", "slug"});
    *name = memberText(&item, {"name", "award_name", "title"});
    if (name->empty()) *name = memberText(nested, {"name", "title"});
    auto find = [&](auto same) -> Award * {
        for (Award &a : *awards)
            if (same(a)) return &a;
        return nullptr;
    };
    if (!id->empty())
        if (Award *a = find([&](const Award &a) { return a.id == *id; })) return a;
    if (!code->empty())
        if (Award *a = find([&](const Award &a) { return !a.code.empty() && equalsNoCase(a.code, *code); })) return a;
    if (!name->empty())
        if (Award *a = find([&](const Award &a) { return equalsNoCase(a.name, *name); })) return a;
    if (id->empty()) {
        *id = memberText(&item, {"id"});
        if (!id->empty())
            if (Award *a = find([&](const Award &a) { return a.id == *id; })) return a;
    }
    return nullptr;
}

// An award named by an item that isn't among the definitions: added as it came, when it has a name, code or id.
Award *addNamed(std::vector<Award> *awards, const std::string &id, const std::string &code, const std::string &name) {
    if (name.empty() && code.empty() && id.empty()) return nullptr;
    Award a;
    a.id = id;
    a.code = code;
    a.name = !name.empty() ? name : !code.empty() ? code : "#" + id;
    awards->push_back(std::move(a));
    return &awards->back();
}

}  // namespace

std::vector<Award> parseClubsotaAwardDefinitions(std::string_view body, std::string *error) {
    std::vector<Award> out;
    json::Value root;
    if (!parseReply(body, &root, error, "ClubsOTA")) return out;
    const json::Value *list = listIn(root, {"definitions", "awards"});
    if (!list) {
        if (error) *error = "no award definitions in the reply";
        return out;
    }
    for (const json::Value &v : list->items) {
        if (!v.isObject()) continue;
        Award a;
        a.id = idText(v.get("id"));
        a.code = v.str("code");
        a.name = trim(v.str("name"));
        a.description = trim(v.str("description"));
        a.category = v.str("category");
        a.metric = v.str("metric");
        if (const json::Value *t = v.get("threshold"); t && t->isNumber()) a.threshold = (long long)t->number;
        if (const json::Value *t = v.get("tier_rank"); t && t->isNumber()) a.tier = (int)t->number;
        a.colour = badgeColour(v.str("badge_color"));
        if (a.name.empty()) a.name = a.code;
        if (!a.name.empty()) out.push_back(std::move(a));
    }
    return out;
}

long long applyClubsotaEarned(std::string_view body, std::vector<Award> *awards, std::string *error) {
    json::Value root;
    if (!parseReply(body, &root, error, "ClubsOTA")) return -1;
    const json::Value *list = listIn(root, {"awards", "earned", "earned_awards", "items", "data"});
    if (!list) return 0;  // nothing earned yet, or a shape not documented: none shown as earned
    long long n = 0;
    if (list->stride == 1)  // bare ids: the reader keeps an array of numbers packed
        for (double id : list->packed) {
            json::Value v;
            v.type = json::Value::Type::Number;
            v.number = id;
            std::string key = idText(&v);
            for (Award &x : *awards)
                if (x.id == key && !x.earned) {
                    x.earned = true;
                    ++n;
                }
        }
    for (const json::Value &v : list->items) {
        std::string id, code, name;
        Award *a = nullptr;
        if (v.isObject()) {
            a = awardFor(v, awards, {"award_id", "definition_id", "award_definition_id"}, &id, &code, &name);
            if (!a) a = addNamed(awards, id, code, name);
        } else if (v.isNumber() || v.isString()) {  // a bare id or code
            std::string key = idText(&v);
            for (Award &x : *awards)
                if (x.id == key || (!x.code.empty() && equalsNoCase(x.code, key))) a = &x;
        }
        if (!a) continue;
        a->earned = true;
        if (v.isObject()) {
            std::string when = memberText(&v, {"earned_at", "awarded_at", "achieved_at", "created_at", "date"});
            if (!when.empty()) a->earnedOn = when;
        }
        ++n;
    }
    return n;
}

std::vector<Award> parseEqslInfoAwards(std::string_view body, std::string *error) {
    std::vector<Award> out;
    json::Value root;
    if (!parseReply(body, &root, error, "eQSL.info")) return out;
    const json::Value *list = listIn(root, {"awards", "definitions", "items"});
    if (!list) {
        if (error) *error = "no awards in the reply";
        return out;
    }
    for (const json::Value &v : list->items) {
        if (!v.isObject()) continue;
        Award a;
        a.id = memberText(&v, {"id", "award_id"});
        a.code = memberText(&v, {"code", "slug", "key"});
        a.name = trim(memberText(&v, {"name", "title"}));
        a.category = memberText(&v, {"category", "type"});
        a.description = trim(memberText(&v, {"description", "rules"}));
        double need = memberNumber(&v, {"required_count", "required", "requirement", "target", "threshold", "count"});
        if (need >= 0) a.threshold = (long long)need;
        if (a.name.empty()) a.name = !a.code.empty() ? a.code : a.id.empty() ? "" : "#" + a.id;
        if (!a.name.empty()) out.push_back(std::move(a));
    }
    return out;
}

long long applyEqslInfoProgress(std::string_view body, std::vector<Award> *awards, std::string *error) {
    json::Value root;
    if (!parseReply(body, &root, error, "eQSL.info")) return -1;
    const json::Value *list = listIn(root, {"awards", "progress", "items"});
    if (!list) return 0;
    long long n = 0;
    for (const json::Value &v : list->items) {
        if (!v.isObject()) continue;
        std::string id, code, name;
        Award *a = awardFor(v, awards, {"award_id", "definition_id"}, &id, &code, &name);
        if (!a) a = addNamed(awards, id, code, name);
        if (!a) continue;
        ++n;
        if (const json::Value *p = v.get("progress"); p && p->isNumber()) a->progress = p->number;
        else if (p && p->isObject()) a->progress = memberNumber(p, {"current", "count", "have", "value"});
        double pct = memberNumber(&v, {"percent", "percentage"});
        if (pct >= 0) a->percent = std::min(100.0, pct);
        double need = memberNumber(&v, {"required_count", "required", "target", "threshold"});
        if (a->threshold < 0 && need >= 0) a->threshold = (long long)need;
        a->status = memberText(&v, {"status"});
        if (equalsNoCase(a->status, "COMPLETE") || isTrue(v.get("eligible"))) a->earned = true;
        std::string when = memberText(&v, {"earned_at", "completed_at", "achieved_at"});
        if (!when.empty()) a->earnedOn = when;
    }
    return n;
}

long long applyEqslInfoCertificates(std::string_view body, std::vector<Award> *awards, std::string *error) {
    json::Value root;
    if (!parseReply(body, &root, error, "eQSL.info")) return -1;
    const json::Value *list = listIn(root, {"certificates", "items"});
    if (!list) return 0;
    long long n = 0;
    for (const json::Value &v : list->items) {
        if (!v.isObject() || isTrue(v.get("revoked"))) continue;
        std::string id, code, name;
        Award *a = awardFor(v, awards, {"award_id"}, &id, &code, &name);
        if (!a) a = addNamed(awards, id, code, name);
        if (!a) continue;
        ++n;
        a->earned = true;  // a certificate is issued only for an award COMPLETE
        a->certificate = memberText(&v, {"serial", "verification_code"});
        if (a->earnedOn.empty()) a->earnedOn = memberText(&v, {"issued_at"});
    }
    return n;
}

// MARK: - POTA's awards

bool potaNextTier(long long parks, std::string *name, long long *need) {
    static const std::pair<const char *, long long> kTiers[] = {{"Bronze", 10}, {"Silver", 20}, {"Gold", 30},
                                                                 {"Platinum", 40}, {"Diamond", 50}, {"Sapphire", 75}};
    for (const auto &t : kTiers)
        if (parks < t.second) {
            *name = t.first;
            *need = t.second;
            return true;
        }
    return false;
}

std::vector<Award> parsePotaProfile(std::string_view body, PotaStats *stats, std::string *error) {
    std::vector<Award> out;
    json::Value root;
    std::string why;
    if (!json::parse(body, &root, &why, 2'000'000) || !root.isObject() || !root.get("callsign")) {
        if (error) *error = "not a POTA profile";
        return out;
    }
    PotaStats st;
    st.callsign = root.str("callsign");
    if (const json::Value *sv = root.get("stats"); sv && sv->isObject()) {
        if (const json::Value *a = sv->get("activator"); a && a->isObject())
            st.activations = number(a->get("activations")), st.activatedParks = number(a->get("parks"));
        if (const json::Value *h = sv->get("hunter"); h && h->isObject()) st.huntedParks = number(h->get("parks"));
        st.awards = number(sv->get("awards"));
        st.endorsements = number(sv->get("endorsements"));
    }
    if (const json::Value *list = root.get("awards"); list && list->isArray())
        for (const json::Value &v : list->items) {
            if (!v.isObject()) continue;
            Award a;
            a.name = trim(v.str("name"));
            if (a.name.empty()) continue;
            a.id = a.name;
            a.earned = true;
            a.earnedOn = v.str("granted");
            if (const json::Value *e = v.get("endorsements"); e && e->isArray() && e->size()) {
                std::string list;
                for (const json::Value &x : e->items)
                    if (x.isString()) list += (list.empty() ? "" : ", ") + x.text;
                a.description = "Endorsements: " + list;
                a.progress = (double)e->size();
            }
            out.push_back(std::move(a));
        }
    // The next tiers, from the counts: the activator's parks and the hunter's.
    for (int k = 0; k < 2; ++k) {
        long long have = k == 0 ? st.activatedParks : st.huntedParks;
        std::string tier;
        long long need = 0;
        if (have < 0 || !potaNextTier(have, &tier, &need)) continue;
        Award a;
        a.name = std::string(k == 0 ? "Activator " : "Hunter ") + tier;
        a.id = "next." + a.name;
        a.category = "Next";
        a.metric = k == 0 ? "parks activated" : "parks hunted";
        a.threshold = need;
        a.progress = (double)have;
        a.description = k == 0 ? "Parks activated, as POTA's profile counts them" : "Parks hunted, as POTA's profile counts them";
        out.push_back(std::move(a));
    }
    if (stats) *stats = st;
    return out;
}

// MARK: - QRZ.com's awards

std::vector<Award> qrzLogAwards(std::string_view text, const DocModel &m, const CountryTable *countries, size_t *confirmed) {
    static const char *const kStates[] = {"AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY",
                                          "LA", "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND",
                                          "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY"};
    std::set<std::string> continents, states, grids;
    std::set<int> entities;
    size_t n = 0;
    for (const Record &r : records(text, m)) {
        std::string status = trim(r.get("APP_QRZLOG_STATUS"));
        if (!equalsNoCase(status, "C")) continue;
        ++n;
        CountryInfo info;
        bool looked = countries && countries->lookup(r.get("CALL"), &info);
        std::string cont = upper(trim(r.get("CONT")));
        if (cont.empty() && looked) cont = info.continent;
        if (cont == "NA" || cont == "SA" || cont == "EU" || cont == "AF" || cont == "AS" || cont == "OC") continents.insert(cont);
        int dxcc = std::atoi(r.get("DXCC").c_str());
        if (dxcc <= 0 && looked) dxcc = info.dxcc;
        if (dxcc > 0) entities.insert(dxcc);
        std::string state = upper(trim(r.get("STATE")));
        if (state == "DC") state = "MD";  // QRZ: the District of Columbia counts as Maryland
        if ((dxcc == 291 || dxcc == 6 || dxcc == 110) && std::find(std::begin(kStates), std::end(kStates), state) != std::end(kStates))
            states.insert(state);
        std::string g = upper(trim(r.get("GRIDSQUARE")));
        if (g.size() >= 4 && g[0] >= 'A' && g[0] <= 'R' && g[1] >= 'A' && g[1] <= 'R' && std::isdigit((unsigned char)g[2]) &&
            std::isdigit((unsigned char)g[3]))
            grids.insert(g.substr(0, 4));
    }
    if (confirmed) *confirmed = n;
    auto award = [](const char *code, const char *name, const char *metric, long long need, size_t have, const char *about) {
        Award a;
        a.id = code;
        a.code = code;
        a.name = name;
        a.metric = metric;
        a.threshold = need;
        a.progress = (double)have;
        a.earned = (long long)have >= need;
        a.description = about;
        return a;
    };
    return {award("WCA", "World Continents Award", "continents", 6, continents.size(),
                  "A QSO confirmed on QRZ.com with each of six continents (North and South America, Europe, Africa, Asia, Oceania)"),
            award("USA", "United States Award", "states", 50, states.size(), "All 50 states confirmed on QRZ.com; DC counts as Maryland"),
            award("GSA", "Grid Squared Award", "grid squares", 100, grids.size(),
                  "100 grid squares (two letters, two digits) confirmed on QRZ.com"),
            award("DXWA", "DX World Award", "DXCC entities", 100, entities.size(), "100 DXCC entities confirmed on QRZ.com")};
}

// MARK: - LoTW's DXCC credits

namespace {

// A header field's value (case-insensitive name) from the text before <EOH>; "" when absent.
std::string headerValue(std::string_view text, size_t eoh, std::string_view name) {
    for (size_t at = 0; (at = text.find('<', at)) != std::string_view::npos && at < eoh; ++at) {
        size_t colon = text.find(':', at), gt = text.find('>', at);
        if (colon == std::string_view::npos || gt == std::string_view::npos || colon > gt) continue;
        if (!equalsNoCase(text.substr(at + 1, colon - at - 1), name)) continue;
        size_t len = (size_t)std::strtoul(std::string(text.substr(colon + 1, gt - colon - 1)).c_str(), nullptr, 10);
        return std::string(text.substr(gt + 1, std::min(len, text.size() - gt - 1)));
    }
    return {};
}

// An HTML page's words, short: LoTW's explanation of a failed query, cut between letters.
std::string pageWords(std::string_view html) {
    constexpr size_t kMost = 244;  // 241 bytes of words and "…"
    std::string out;
    bool tag = false, space = false;
    size_t body = html.find("<body");
    if (body == std::string_view::npos) body = html.find("<BODY");
    for (char c : html.substr(body == std::string_view::npos ? 0 : body)) {
        if (c == '<') tag = true;
        else if (c == '>') tag = false, space = true;
        else if (!tag) {
            if (std::isspace((unsigned char)c)) space = true;
            else {
                if (space && !out.empty()) out += ' ';
                space = false;
                out += c;
            }
        }
        if (out.size() > kMost) break;  // enough to know it is cut
    }
    return shortened(out, kMost);
}

}  // namespace

std::vector<Award> parseLotwDxccCredits(std::string_view text, LotwDxccRecord *record, std::string *error) {
    std::vector<Award> out;
    std::string up = upper(std::string(text.substr(0, std::min<size_t>(text.size(), 200'000))));
    size_t eoh = up.find("<EOH>");
    if (eoh == std::string::npos) {
        if (error) *error = pageWords(text);
        if (error && error->empty()) *error = "not a LoTW DXCC credit report";
        return out;
    }
    LotwDxccRecord rec;
    rec.call = headerValue(text, eoh, "APP_LoTW_DXCCRecord_Call");
    rec.country = headerValue(text, eoh, "APP_LoTW_DXCCRecord_Country");
    rec.updated = headerValue(text, eoh, "APP_LoTW_DXCCRecord_Updated");
    rec.entity = std::atoi(headerValue(text, eoh, "APP_LoTW_DXCCRecord_Entity").c_str());
    std::string numrec = trim(headerValue(text, eoh, "APP_LoTW_NUMREC"));
    if (!numrec.empty()) rec.credits = std::atoll(numrec.c_str());
    rec.complete = upper(std::string(text)).find("<APP_LOTW_EOF") != std::string::npos;

    // The bands LoTW names its band awards by ("DXCC-20"), and the Challenge's (160 to 6 m, not 60 or 2).
    static const char *const kBands[] = {"160", "80", "40", "30", "20", "17", "15", "12", "10", "6", "2"};
    std::map<std::string, std::set<int>> credited;          // an award code: the entities credited
    std::map<std::string, std::set<int>> currentOnBand;     // a band: the current (not deleted) entities on it
    std::set<std::pair<int, std::string>> challenge;        // current band-entities, 160 to 6 m
    LintOptions lo;
    lo.buildModel = true;
    LintResult lr = lint(text, lo);
    for (const Record &r : records(text, lr.model)) {
        int dxcc = std::atoi(r.get("DXCC").c_str());
        if (dxcc <= 0) continue;
        ++rec.records;
        bool deleted = equalsNoCase(trim(r.get("APP_LOTW_DELETED_ENTITY")), "Yes");
        std::string band = upper(trim(r.get("BAND")));
        if (band.size() > 1 && band.back() == 'M') band.pop_back();
        std::set<std::string> codes;
        auto each = [](const std::string &list, auto add) {
            std::string item;
            for (size_t i = 0; i <= list.size(); ++i) {
                char c = i < list.size() ? list[i] : ',';
                if (c == ',' || c == ';' || std::isspace((unsigned char)c)) {
                    if (!item.empty()) add(item);
                    item.clear();
                } else item += (char)std::toupper((unsigned char)c);
            }
        };
        each(r.get("APP_LOTW_CREDIT_GRANTED"), [&](const std::string &c) { codes.insert(c); });
        // ADIF's own enumeration, as a second word for the same credits ("DXCC_BAND:LOTW": the award, then the medium).
        std::string group = upper(trim(r.get("APP_LOTW_MODEGROUP")));
        each(r.get("CREDIT_GRANTED"), [&](const std::string &c0) {
            std::string c = c0.substr(0, c0.find(':'));
            if (c == "DXCC") codes.insert("DXCC-M");
            else if (c == "DXCC_BAND" && !band.empty()) codes.insert("DXCC-" + band);
            else if (c == "DXCC_SATELLITE") codes.insert("DXCC-SAT");
            else if (c == "DXCC_MODE")
                codes.insert(group == "CW" ? "DXCC-CW" : group == "PHONE" ? "DXCC-PH" : group == "DATA" ? "DXCC-RTTY" : "");
        });
        for (const std::string &c : codes)
            if (!c.empty()) credited[c].insert(dxcc);
        bool onBand = !band.empty() && (codes.count("DXCC-" + band) || codes.count("DXCC-5B") || codes.count("DXCC-CHAL"));
        if (onBand && !deleted) {
            currentOnBand[band].insert(dxcc);
            if (band != "2" && band != "60" && std::find(std::begin(kBands), std::end(kBands), band) != std::end(kBands))
                challenge.insert({dxcc, band});
        }
    }
    const char *const kAbout = "Counted from the credits ARRL has granted to your DXCC record; ARRL issues the certificate when you apply.";
    auto award = [&](const std::string &code, const std::string &name, const char *category, const char *metric, long long need,
                     size_t have, const std::string &about) {
        Award a;
        a.id = a.code = code;
        a.name = name;
        a.category = category;
        a.metric = metric;
        a.threshold = need;
        a.progress = (double)have;
        a.earned = (long long)have >= need;
        a.description = about;
        out.push_back(std::move(a));
    };
    award("DXCC-M", "DXCC Mixed", "DXCC", "entities", 100, credited["DXCC-M"].size(), kAbout);
    award("DXCC-PH", "DXCC Phone", "DXCC", "entities", 100, credited["DXCC-PH"].size(), kAbout);
    award("DXCC-CW", "DXCC CW", "DXCC", "entities", 100, credited["DXCC-CW"].size(), kAbout);
    award("DXCC-RTTY", "DXCC Digital", "DXCC", "entities", 100, credited["DXCC-RTTY"].size(), kAbout);
    award("DXCC-SAT", "DXCC Satellite", "DXCC", "entities", 100, credited["DXCC-SAT"].size(), kAbout);
    for (const char *b : kBands)
        award(std::string("DXCC-") + b, std::string("DXCC ") + b + " m", "Band", "entities", 100, credited[std::string("DXCC-") + b].size(),
              kAbout);
    size_t fewest = SIZE_MAX;
    std::string fewestBand;
    for (const char *b : {"80", "40", "20", "15", "10"})
        if (currentOnBand[b].size() < fewest) fewest = currentOnBand[b].size(), fewestBand = b;
    award("DXCC-5B", "5-Band DXCC", "5-Band", "current entities on each of 80, 40, 20, 15 and 10 m", 100, fewest,
          "100 current entities on each of 80, 40, 20, 15 and 10 m (deleted ones don't count); this is the fewest, on " + fewestBand +
              " m. " + kAbout);
    award("DXCC-CHAL", "DXCC Challenge", "Challenge", "band-entities", 1000, challenge.size(),
          std::string("Current entities on each band from 160 to 6 m (not 60 m), one for each band; deleted ones don't count. ") + kAbout);
    if (record) *record = rec;
    return out;
}

// MARK: - Badges, and the awards' order

namespace {

bool hasWord(const std::string &text, std::string_view word) {  // `word`, whole, in upper-case `text`
    for (size_t at = text.find(word); at != std::string::npos; at = text.find(word, at + 1)) {
        size_t end = at + word.size();
        if ((at == 0 || !std::isalnum((unsigned char)text[at - 1])) && (end >= text.size() || !std::isalnum((unsigned char)text[end])))
            return true;
    }
    return false;
}

std::vector<std::string> words(const std::string &s) {
    std::vector<std::string> out;
    std::string w;
    for (char c : s + " ") {
        if (c == ' ' || c == '\t') {
            if (!w.empty()) out.push_back(w);
            w.clear();
        } else w += c;
    }
    return out;
}

// "DXCC", "WAS", "VUCC", "5BDXCC": an acronym, not a word (letters and digits, upper case, 2 to 6, a letter among them).
bool acronym(const std::string &w) {
    if (w.size() < 2 || w.size() > 6) return false;
    bool letter = false;
    for (char c : w) {
        if (std::isupper((unsigned char)c)) letter = true;
        else if (!std::isdigit((unsigned char)c)) return false;
    }
    return letter;
}

}  // namespace

BadgeLook badgeLook(const Award &a) {
    BadgeLook look;
    std::string name = trim(a.name), text = upper(name + " " + a.code + " " + a.category + " " + a.metric);
    for (char &c : text)
        if (c == '_' || c == '-') c = ' ';
    // The tier, from its metal's name.
    static const std::pair<const char *, BadgeMetal> kMetals[] = {{"BRONZE", BadgeMetal::Bronze},     {"SILVER", BadgeMetal::Silver},
                                                                  {"GOLD", BadgeMetal::Gold},         {"PLATINUM", BadgeMetal::Platinum},
                                                                  {"DIAMOND", BadgeMetal::Diamond},   {"SAPPHIRE", BadgeMetal::Sapphire}};
    std::string metalWord;
    for (const auto &m : kMetals)
        if (hasWord(upper(name), m.first)) metalWord = m.first, look.metal = m.second;
    // What it counts.
    auto any = [&](std::initializer_list<const char *> keys) {
        for (const char *k : keys)
            if (hasWord(text, k)) return true;
        return false;
    };
    using E = BadgeEmblem;
    look.emblem = any({"SATELLITE"})                                             ? E::Satellite
                  : any({"CHALLENGE", "5 BAND", "5BDXCC", "BANDS"})              ? E::Bands
                  : any({"SUMMIT", "SOTA"})                                      ? E::Summit
                  : any({"ISLAND", "IOTA"})                                      ? E::Island
                  : any({"CLUB", "CLUBS"})                                       ? E::Club
                  : any({"HUNTER", "HUNTED", "HUNTING"})                         ? E::Hunter
                  : any({"ROVER", "LOCATIONS"})                                  ? E::Rover
                  : any({"ACTIVATOR", "ACTIVATED", "ACTIVATION", "ACTIVATIONS"}) ? E::Activator
                  : any({"PARK", "PARKS", "POTA", "WWFF", "UNIQUE PARKS"})       ? E::Parks
                  : any({"CONTINENT", "CONTINENTS", "WAC", "WCA"})               ? E::Continents
                  : any({"ZONE", "ZONES", "WAZ"})                                ? E::Zones
                  : any({"STATE", "STATES", "WAS", "USA"})                       ? E::States
                  : any({"GRID", "GRIDS", "VUCC", "GSA", "SQUARES"})             ? E::Grid
                  : any({"PREFIX", "PREFIXES", "WPX"})                           ? E::Prefixes
                  : any({"DXCC", "ENTITY", "ENTITIES", "COUNTRY", "COUNTRIES", "DXWA", "DX"}) ? E::Globe
                                                                                 : E::Radio;
    // Its shape: a medal for a tier, an arch for an activity, else a shield.
    bool activity = look.emblem == E::Parks || look.emblem == E::Hunter || look.emblem == E::Activator || look.emblem == E::Rover ||
                    look.emblem == E::Summit || look.emblem == E::Island || look.emblem == E::Club;
    look.shape = !metalWord.empty() || a.tier > 0 ? BadgeShape::Medal : activity ? BadgeShape::Arch : BadgeShape::Shield;

    // The title: a short code ("WCA", "WAS"), else the name's acronym ("DXCC"), else its first word when short ("HUNTER").
    std::vector<std::string> ws = words(name);
    size_t titleAt = std::string::npos;
    std::string code = upper(trim(a.code));
    bool shortCode = !code.empty() && code.size() <= 5 &&
                     std::all_of(code.begin(), code.end(), [](char c) { return std::isalnum((unsigned char)c); });
    if (shortCode) look.title = code;
    for (size_t i = 0; i < ws.size() && !shortCode && titleAt == std::string::npos; ++i)
        if (acronym(ws[i])) titleAt = i, look.title = ws[i];
    if (look.title.empty() && !ws.empty() && ws[0].size() <= 10 && !std::isdigit((unsigned char)ws[0][0])) look.title = upper(ws[0]), titleAt = 0;

    // The ribbon: the tier; else what follows the title in the name ("MIXED", "20 M", "CHALLENGE"); else what it takes.
    static const std::pair<E, const char *> kCounted[] = {{E::Globe, "ENTITIES"},  {E::States, "STATES"},     {E::Continents, "CONTINENTS"},
                                                          {E::Zones, "ZONES"},     {E::Grid, "SQUARES"},      {E::Prefixes, "PREFIXES"},
                                                          {E::Parks, "PARKS"},     {E::Hunter, "PARKS"},      {E::Activator, "PARKS"},
                                                          {E::Summit, "SUMMITS"},  {E::Island, "ISLANDS"},    {E::Rover, "LOCATIONS"}};
    std::string rest;
    if (titleAt != std::string::npos)
        for (size_t i = 0; i < ws.size(); ++i)
            if (i != titleAt) rest += (rest.empty() ? "" : " ") + upper(ws[i]);
    bool numeric = !rest.empty() && std::all_of(rest.begin(), rest.end(), [](char c) { return std::isdigit((unsigned char)c) || c == ' '; });
    std::string counted;  // what the threshold counts, in a word or two
    if (!a.metric.empty()) {
        std::string m = upper(a.metric);
        for (char &c : m)
            if (c == '_') c = ' ';
        for (const char *cut : {" ON ", " IN ", " FROM "})
            if (size_t at = m.find(cut); at != std::string::npos) m.resize(at);
        for (const char *drop : {"UNIQUE ", "CURRENT ", "CONFIRMED "})
            if (m.rfind(drop, 0) == 0) m.erase(0, std::strlen(drop));
        counted = m;
    }
    if (counted.empty())
        for (const auto &k : kCounted)
            if (k.first == look.emblem) counted = k.second;
    if (look.emblem == E::Bands && any({"5 BAND", "5BDXCC"})) look.ribbon = "5 BANDS";
    else if (!metalWord.empty()) look.ribbon = metalWord;
    else if (!rest.empty() && !numeric && rest.size() <= 14) look.ribbon = rest;
    else if (a.threshold > 0) look.ribbon = std::to_string(a.threshold) + (counted.empty() ? "" : " " + counted);
    else if (!rest.empty() && rest.size() <= 14) look.ribbon = rest;
    if (look.ribbon == look.title) look.ribbon.clear();
    return look;
}

void sortAwards(std::vector<Award> *awards) {
    std::map<std::string, size_t> category, metric;
    for (const Award &a : *awards) {
        category.emplace(a.category, category.size());
        metric.emplace(a.category + "|" + a.metric, metric.size());
    }
    std::stable_sort(awards->begin(), awards->end(), [&](const Award &x, const Award &y) {
        size_t cx = category[x.category], cy = category[y.category];
        if (cx != cy) return cx < cy;
        size_t mx = metric[x.category + "|" + x.metric], my = metric[y.category + "|" + y.metric];
        if (mx != my) return mx < my;
        if (x.tier != y.tier && x.tier && y.tier) return x.tier < y.tier;
        if (x.threshold != y.threshold) return x.threshold < y.threshold;
        return false;
    });
}

// MARK: - The answers kept

std::string awardsAnswersJson(const std::map<std::string, AwardsAnswer> &answers) {
    auto number = [](double v) {
        char out[40];
        std::snprintf(out, sizeof out, "%.15g", v);
        return std::string(out);
    };
    std::string out = "{";
    for (const auto &[site, a] : answers) {
        out += (out.size() > 1 ? ",\n" : "\n") + jsonQuote(site) + ": {\"at\": " + number(a.at) + ", \"who\": " + jsonQuote(a.who) +
               ", \"message\": " + jsonQuote(a.message) + ", \"severity\": " + std::to_string(a.severity) + ", \"awards\": [";
        bool first = true;
        for (const Award &w : a.awards) {
            out += first ? "\n  {" : ",\n  {";
            first = false;
            const std::pair<const char *, const std::string *> texts[] = {
                {"id", &w.id}, {"code", &w.code}, {"name", &w.name}, {"description", &w.description}, {"category", &w.category},
                {"metric", &w.metric}, {"colour", &w.colour}, {"earnedOn", &w.earnedOn}, {"status", &w.status}, {"certificate", &w.certificate}};
            for (const auto &[name, value] : texts)
                if (!value->empty()) out += jsonQuote(name) + ": " + jsonQuote(*value) + ", ";
            out += "\"threshold\": " + std::to_string(w.threshold) + ", \"tier\": " + std::to_string(w.tier) + ", \"progress\": " +
                   number(w.progress) + ", \"percent\": " + number(w.percent) + ", \"earned\": " + (w.earned ? "true" : "false") + "}";
        }
        out += "]}";
    }
    return out + "\n}\n";
}

std::map<std::string, AwardsAnswer> parseAwardsAnswers(std::string_view text) {
    std::map<std::string, AwardsAnswer> out;
    json::Value root;
    std::string why;
    if (!json::parse(text, &root, &why, 1'000'000) || !root.isObject()) return out;
    auto real = [](const json::Value *v, double none) { return v && v->isNumber() ? v->number : none; };
    for (const auto &[site, v] : root.members) {
        const json::Value *list = v.get("awards");
        if (!list || !list->isArray()) continue;
        AwardsAnswer a;
        a.at = real(v.get("at"), 0), a.who = v.str("who"), a.message = v.str("message"), a.severity = (int)real(v.get("severity"), -1);
        for (const json::Value &i : list->items) {
            if (!i.isObject()) continue;
            Award w;
            w.id = i.str("id"), w.code = i.str("code"), w.name = i.str("name"), w.description = i.str("description");
            w.category = i.str("category"), w.metric = i.str("metric"), w.colour = i.str("colour"), w.earnedOn = i.str("earnedOn");
            w.status = i.str("status"), w.certificate = i.str("certificate");
            w.threshold = (long long)real(i.get("threshold"), -1), w.tier = (int)real(i.get("tier"), 0);
            w.progress = real(i.get("progress"), -1), w.percent = real(i.get("percent"), -1);
            const json::Value *earned = i.get("earned");
            w.earned = earned && earned->boolean;
            a.awards.push_back(std::move(w));
        }
        out[site] = std::move(a);
    }
    return out;
}

// MARK: - Wavelog

std::string wavelogQsoJson(std::string_view key, std::string_view stationId, std::string_view adifRecord) {
    return "{\"key\":" + jsonQuote(trim(key)) + ",\"station_profile_id\":" + jsonQuote(trim(stationId)) +
           ",\"type\":\"adif\",\"string\":" + jsonQuote(adifRecord) + "}";
}

WavelogReply parseWavelogReply(std::string_view body) {
    WavelogReply r;
    json::Value root;
    std::string why;
    if (!json::parse(body, &root, &why, 200'000) || !root.isObject()) {
        r.message = "not a Wavelog reply";
        return r;
    }
    r.status = root.str("status");
    r.reason = root.str("reason");
    r.count = number(root.get("adif_count"));
    r.errors = number(root.get("adif_errors"));
    if (const json::Value *msgs = root.get("messages"); msgs && msgs->isArray())
        for (const json::Value &m : msgs->items) {
            std::string t = m.isString() ? m.text : std::string();
            // The messages are HTML ("...Duplicate for K1ABC<br>"): tags out, spaces collapsed.
            std::string plain;
            bool tag = false;
            for (char c : t) {
                if (c == '<') tag = true;
                else if (c == '>') tag = false, plain += ' ';
                else if (!tag) plain += c;
            }
            plain = trim(plain);
            if (plain.find("Duplicate") != std::string::npos) r.duplicate = true;
            if (r.message.empty() && !plain.empty()) r.message = plain;
        }
    r.created = r.status == "created" && r.errors <= 0;
    if (r.message.empty()) r.message = !r.reason.empty() ? r.reason : r.status;
    return r;
}

bool parseWavelogAuth(std::string_view xml, bool *valid, std::string *rights, std::string *message) {
    auto element = [&](std::string_view name) {
        std::string open = "<" + std::string(name) + ">", close = "</" + std::string(name) + ">";
        size_t b = xml.find(open);
        if (b == std::string_view::npos) return std::string();
        b += open.size();
        size_t e = xml.find(close, b);
        return e == std::string_view::npos ? std::string() : trim(xml.substr(b, e - b));
    };
    if (xml.find("<auth>") == std::string_view::npos) return false;
    *valid = element("status") == "Valid";
    *rights = element("rights");
    *message = element("message");
    return true;
}

// MARK: - OpenHamClock

std::string openHamClockQsoJson(std::string_view call, std::string_view grid, std::string_view freqMhz, std::string_view band,
                                std::string_view mode, std::string_view qsoDate, std::string_view timeOn) {
    std::string c = trim(call), g = trim(grid);
    if (c.empty() || g.empty()) return {};
    std::string out = "{\"call\":" + jsonQuote(c) + ",\"grid\":" + jsonQuote(g);
    if (std::string f = trim(freqMhz); !f.empty() && f.find_first_not_of("0123456789.") == std::string::npos) out += ",\"freq\":" + f;
    if (std::string b = trim(band); !b.empty()) out += ",\"band\":" + jsonQuote(b);
    if (std::string m = trim(mode); !m.empty()) out += ",\"mode\":" + jsonQuote(m);
    // QSO_DATE YYYYMMDD and TIME_ON HHMM[SS] as ISO 8601 UTC.
    std::string d = trim(qsoDate), t = trim(timeOn);
    if (d.size() == 8 && (t.size() == 4 || t.size() == 6) && d.find_first_not_of("0123456789") == std::string::npos &&
        t.find_first_not_of("0123456789") == std::string::npos)
        out += ",\"timestamp\":\"" + d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2) + "T" + t.substr(0, 2) + ":" + t.substr(2, 2) +
               ":" + (t.size() == 6 ? t.substr(4, 2) : std::string("00")) + "Z\"";
    return out + "}";
}

OpenHamClockReply parseOpenHamClockReply(std::string_view body, long status) {
    OpenHamClockReply r;
    json::Value root;
    std::string why;
    bool parsed = json::parse(body, &root, &why, 100'000) && root.isObject();
    if (parsed) {
        r.accepted = number(root.get("accepted"));
        r.rejected = number(root.get("rejected"));
        r.stored = number(root.get("stored"));
        r.message = root.str("error");
        if (r.message.empty()) r.message = root.str("message");
    }
    const json::Value *ok = parsed ? root.get("ok") : nullptr;
    r.ok = status >= 200 && status < 300 && ok && ok->type == json::Value::Type::Bool && ok->boolean;
    if (!r.ok && r.message.empty()) r.message = status == 401   ? "it needs its write key"
                                                : status == 403 ? "it didn't accept the write key"
                                                : status == 429 ? "too many requests: OpenHamClock takes 20 a minute"
                                                                : "HTTP " + std::to_string(status);
    return r;
}

}  // namespace adif::services
