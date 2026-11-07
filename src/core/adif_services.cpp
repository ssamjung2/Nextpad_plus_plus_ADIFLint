#include "adif_services.h"

#include "adif_json.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <map>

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

}  // namespace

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

// ── Awards ──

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

// An award named by an item that isn't among the definitions: added as it came, when it has a name or id.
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
