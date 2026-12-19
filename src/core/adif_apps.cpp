// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What other programs on this Mac say about the QSOs and the radio: see adif_apps.h. Its parts: dates and frequencies,
// MacLoggerDX's reports and Log Report, a radio's mode as ADIF, MacLoggerDX's and N1MM Logger+'s radio, and rigctld.
#include "adif_apps.h"

#include "adif_edit.h"
#include "adif_spec.h"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace adif {
namespace {

std::string trim(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

std::string upper(std::string_view s) {
    std::string o(s);
    for (char &c : o) c = (char)std::toupper((unsigned char)c);
    return o;
}

bool iequals(std::string_view a, std::string_view b) {
    if (a.size() != b.size()) return false;
    for (size_t i = 0; i < a.size(); ++i)
        if (std::tolower((unsigned char)a[i]) != std::tolower((unsigned char)b[i])) return false;
    return true;
}

bool isKeyChar(char c) { return std::isalnum((unsigned char)c) || c == '_'; }

// "21.08580" -> Hz, or 0.
long long mhzToHz(std::string_view v) {
    std::string t = trim(v);
    if (t.empty() || t.find_first_not_of("0123456789.") != std::string::npos) return 0;
    double mhz = std::strtod(t.c_str(), nullptr);
    return mhz > 0 && mhz < 300000 ? (long long)(mhz * 1e6 + 0.5) : 0;
}

// Days since 1970-01-01 for a civil date (H. Hinnant's days_from_civil), and back.
long long daysFromCivil(long long y, unsigned m, unsigned d) {
    y -= m <= 2;
    const long long era = (y >= 0 ? y : y - 399) / 400;
    const unsigned yoe = (unsigned)(y - era * 400);
    const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + (long long)doe - 719468;
}
void civilFromDays(long long z, long long *y, unsigned *m, unsigned *d) {
    z += 719468;
    const long long era = (z >= 0 ? z : z - 146096) / 146097;
    const unsigned doe = (unsigned)(z - era * 146097);
    const unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const unsigned mp = (5 * doy + 2) / 153;
    *d = doy - (153 * mp + 2) / 5 + 1;
    *m = mp < 10 ? mp + 3 : mp - 9;
    *y = (long long)yoe + era * 400 + (*m <= 2);
}

// "2014-12-30 17:33:57 +0000" -> "20141230", "173357" in UTC. False when it isn't that shape.
bool utcDateTime(std::string_view v, std::string *date, std::string *time) {
    std::string t = trim(v);
    int y = 0, mo = 0, d = 0, h = 0, mi = 0, s = 0;
    char sign = '+';
    int off = 0;
    int n = std::sscanf(t.c_str(), "%4d-%2d-%2d %2d:%2d:%2d %c%4d", &y, &mo, &d, &h, &mi, &s, &sign, &off);
    if (n < 6 || mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 60) return false;
    long long secs = (daysFromCivil(y, (unsigned)mo, (unsigned)d) * 24 + h) * 3600 + mi * 60LL + s;
    if (n == 8) secs -= (sign == '-' ? -1 : 1) * ((off / 100) * 3600LL + (off % 100) * 60LL);
    long long days = secs >= 0 ? secs / 86400 : (secs - 86399) / 86400, rest = secs - days * 86400;
    long long yy = 0;
    unsigned mm = 0, dd = 0;
    civilFromDays(days, &yy, &mm, &dd);
    char db[16], tb[8];
    std::snprintf(db, sizeof db, "%04lld%02u%02u", yy, mm, dd);
    std::snprintf(tb, sizeof tb, "%02lld%02lld%02lld", rest / 3600, rest / 60 % 60, rest % 60);
    *date = db;
    *time = tb;
    return true;
}

// The text of <tag>...</tag> (tag case-insensitive), or "".
std::string tagText(std::string_view xml, std::string_view tag) {
    std::string lower(xml);
    for (char &c : lower) c = (char)std::tolower((unsigned char)c);
    std::string open = "<" + std::string(tag) + ">", close = "</" + std::string(tag) + ">";
    for (char &c : open) c = (char)std::tolower((unsigned char)c);
    for (char &c : close) c = (char)std::tolower((unsigned char)c);
    size_t b = lower.find(open);
    if (b == std::string::npos) return {};
    b += open.size();
    size_t e = lower.find(close, b);
    return e == std::string::npos ? std::string() : trim(xml.substr(b, e - b));
}

const std::string kEmpty;

}  // namespace

const std::string &MacLoggerReport::get(std::string_view key) const {
    for (const auto &kv : values)
        if (iequals(kv.first, key)) return kv.second;
    return kEmpty;
}

bool parseMacLoggerReport(std::string_view text, MacLoggerReport *out) {
    std::string t = trim(text);
    while (!t.empty() && (t.back() == '\0' || t.back() == '\n' || t.back() == '\r')) t.pop_back();
    if (!t.empty() && t.front() == '[') t.erase(0, 1);
    if (!t.empty() && t.back() == ']') t.pop_back();
    size_t colon = t.find(':');
    if (colon == std::string::npos || colon > 20) return false;
    std::string kind = trim(std::string_view(t).substr(0, colon));
    static const char *const kKinds[] = {"Log Report", "Radio Report", "Spot Report", "SpotTune", "Rotor Report", "Lookup Report"};
    bool known = false;
    for (const char *k : kKinds) known |= iequals(kind, k);
    if (!known) return false;
    MacLoggerReport r;
    r.kind = kind;
    // Values run to the next ", Key:" (a word of letters, digits or '_' and then ':').
    std::string_view body = std::string_view(t).substr(colon + 1);
    size_t pos = 0;
    while (pos < body.size()) {
        while (pos < body.size() && body[pos] == ' ') ++pos;
        size_t k = pos;
        while (k < body.size() && isKeyChar(body[k])) ++k;
        if (k == pos || k >= body.size() || body[k] != ':') break;
        std::string key(body.substr(pos, k - pos));
        size_t v = k + 1, end = body.size(), next = body.size();
        for (size_t c = body.find(',', v); c != std::string_view::npos; c = body.find(',', c + 1)) {
            size_t s = c + 1;
            while (s < body.size() && body[s] == ' ') ++s;
            size_t e = s;
            while (e < body.size() && isKeyChar(body[e])) ++e;
            if (e > s && e < body.size() && body[e] == ':') {
                end = c;
                next = s;
                break;
            }
        }
        std::string value = trim(body.substr(v, end - v));
        if (value == "(null)") value.clear();
        r.values.emplace_back(key, value);
        pos = next;
    }
    if (r.values.empty()) return false;
    *out = std::move(r);
    return true;
}

std::vector<CapturedQso> parseMacLoggerDx(std::string_view text) {
    MacLoggerReport r;
    if (!parseMacLoggerReport(text, &r) || !iequals(r.kind, "Log Report")) return {};
    CapturedQso q;
    q.source = "MacLoggerDX";
    auto put = [&](const char *name, const std::string &v) {
        if (!v.empty()) q.fields.emplace_back(name, v);
    };
    put("CALL", r.get("Call"));
    long long tx = mhzToHz(r.get("TxMHz")), rx = mhzToHz(r.get("RxMHz"));
    if (!tx) tx = rx;
    if (tx) put("FREQ", mhzText(tx));
    if (rx && rx != tx) put("FREQ_RX", mhzText(rx));
    std::string band = r.get("Band");
    for (char &c : band) c = (char)std::tolower((unsigned char)c);
    put("BAND", band);
    std::pair<std::string, std::string> mode = radioMode(r.get("Mode"));
    put("MODE", mode.first.empty() ? upper(r.get("Mode")) : mode.first);
    put("SUBMODE", mode.second);
    std::string power = r.get("Power");
    if (!power.empty() && power.find_first_not_of("0123456789.") == std::string::npos && std::strtod(power.c_str(), nullptr) > 0)
        put("TX_PWR", power);
    std::string dxcc = r.get("dxcc_num");
    if (!dxcc.empty() && dxcc.find_first_not_of("0123456789") == std::string::npos && dxcc != "0") put("DXCC", dxcc);
    put("COUNTRY", r.get("dxcc_string"));
    put("QTH", r.get("city"));
    std::string state = upper(r.get("state"));
    if (!state.empty() && state.size() <= 3 && std::all_of(state.begin(), state.end(), [](char c) { return std::isalnum((unsigned char)c); }))
        put("STATE", state);
    std::string name = trim(r.get("first_name") + " " + r.get("last_name"));
    put("NAME", name);
    std::string date, time;
    if (utcDateTime(r.get("logged_time"), &date, &time)) {
        put("QSO_DATE", date);
        put("TIME_ON", time);
    }
    normalizeCaptured(q.fields, &q.problem);
    return {q};
}

std::pair<std::string, std::string> radioMode(std::string_view token) {
    std::string t = upper(trim(token));
    if (t.empty()) return {};
    if (t == "USB" || t == "LSB") return {"SSB", t};
    if (t == "CW" || t == "CWR" || t == "CW-R") return {"CW", ""};
    if (t == "RTTY" || t == "RTTYR" || t == "FSK" || t == "AFSK" || t == "FSK-R") return {"RTTY", ""};
    if (t == "AM" || t == "AMS" || t == "SAM" || t == "SAL" || t == "SAH" || t == "ECSSUSB" || t == "ECSSLSB") return {"AM", ""};
    if (t == "FM" || t == "WFM" || t == "NFM") return {"FM", ""};
    if (t.rfind("PKT", 0) == 0 || t.rfind("DIG", 0) == 0 || t.rfind("DATA", 0) == 0) return {};
    const EnumDef *modes = findEnum("Mode"), *subs = findEnum("Submode");
    if (modes)
        if (const EnumValue *m = findEnumValue(*modes, t); m && !m->importOnly) return {m->value, ""};
    if (subs)
        if (const EnumValue *s = findEnumValue(*subs, t); s && s->scope) return {s->scope, s->value};
    return {};
}

std::string mhzText(long long hz) {
    char buf[32];
    std::snprintf(buf, sizeof buf, "%lld.%06lld", hz / 1000000, hz % 1000000);
    return buf;
}

bool macLoggerRadio(const MacLoggerReport &r, RadioState *out) {
    if (!iequals(r.kind, "Radio Report") && !iequals(r.kind, "SpotTune")) return false;
    RadioState s;
    s.hz = mhzToHz(r.get("RxMHz"));
    s.txHz = mhzToHz(r.get("TxMHz"));
    if (!s.hz) s.hz = s.txHz;
    std::pair<std::string, std::string> mode = radioMode(r.get("Mode"));
    s.mode = mode.first;
    s.submode = mode.second;
    if (!s.hz) return false;
    *out = s;
    return true;
}

bool parseN1mmRadioInfo(std::string_view xml, RadioState *out) {
    std::string lower(xml.substr(0, std::min<size_t>(xml.size(), 400)));
    for (char &c : lower) c = (char)std::tolower((unsigned char)c);
    if (lower.find("<radioinfo>") == std::string::npos) return false;
    auto tens = [](const std::string &v) -> long long {  // 10 Hz units
        if (v.empty() || v.find_first_not_of("0123456789") != std::string::npos) return 0;
        return std::strtoll(v.c_str(), nullptr, 10) * 10;
    };
    RadioState s;
    s.hz = tens(tagText(xml, "Freq"));
    s.txHz = tens(tagText(xml, "TXFreq"));
    if (!s.hz) s.hz = s.txHz;
    std::pair<std::string, std::string> mode = radioMode(tagText(xml, "Mode"));
    s.mode = mode.first;
    s.submode = mode.second;
    s.radio = tagText(xml, "RadioName");
    std::string tx = tagText(xml, "IsTransmitting");
    s.ptt = iequals(tx, "True") ? 1 : iequals(tx, "False") ? 0 : -1;
    if (!s.hz) return false;
    *out = s;
    return true;
}

std::string rigctldRequest() { return "+\\get_freq\n+\\get_mode\n+\\get_ptt\n"; }

int parseRigctldReply(std::string_view reply, RadioState *out) {
    int blocks = 0;
    std::vector<std::pair<std::string, std::string>> records;
    size_t pos = 0;
    while (pos < reply.size()) {
        size_t nl = reply.find('\n', pos);
        if (nl == std::string_view::npos) break;  // a line still arriving
        std::string line = trim(reply.substr(pos, nl - pos));
        pos = nl + 1;
        if (line.rfind("RPRT", 0) == 0) {
            ++blocks;
            if (std::atoi(line.c_str() + 4) == 0)
                for (const auto &kv : records) {
                    if (kv.first == "Frequency") out->hz = std::strtoll(kv.second.c_str(), nullptr, 10);
                    else if (kv.first == "Mode") {
                        std::pair<std::string, std::string> m = radioMode(kv.second);
                        out->mode = m.first;
                        out->submode = m.second;
                    } else if (kv.first == "PTT") out->ptt = std::atoi(kv.second.c_str()) > 0 ? 1 : 0;
                }
            records.clear();
            continue;
        }
        size_t colon = line.find(':');
        if (colon == std::string::npos) continue;
        std::string key = trim(std::string_view(line).substr(0, colon)), value = trim(std::string_view(line).substr(colon + 1));
        if (size_t paren = key.find('('); paren != std::string::npos) key = trim(std::string_view(key).substr(0, paren));  // "Frequency(Hz)"
        if (!value.empty()) records.emplace_back(key, value);
    }
    return blocks;
}

}  // namespace adif
