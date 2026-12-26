// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// CSV import and Cabrillo export: see adif_formats.h. Its parts: a column's field from its heading (with the usual other
// names), dates and times made ADIF's, the CSV reader and import, and Cabrillo's freq, mo and log.
#include "adif_formats.h"

#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_i18n.h"

#include "adif_spec.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <set>

namespace adif {
using i18n::tr;
using i18n::trf;
using i18n::trp;
namespace {

std::string trim(std::string_view s) {
    size_t b = 0, e = s.size();
    while (b < e && (s[b] == ' ' || s[b] == '\t' || s[b] == '\r' || s[b] == '\n')) ++b;
    while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t' || s[e - 1] == '\r' || s[e - 1] == '\n')) --e;
    return std::string(s.substr(b, e - b));
}

std::string up(std::string_view s) {
    std::string o(s);
    for (char &c : o)
        if (c >= 'a' && c <= 'z') c = (char)(c - 32);
    return o;
}

std::string low(std::string_view s) {
    std::string o(s);
    for (char &c : o)
        if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
    return o;
}

bool digits(std::string_view s) {
    if (s.empty()) return false;
    for (char c : s)
        if (c < '0' || c > '9') return false;
    return true;
}

// A header cell as a key: "RST Sent" -> "RST_SENT".
std::string key(std::string_view h) {
    std::string k = up(trim(h));
    if (k.size() >= 3 && (unsigned char)k[0] == 0xEF && (unsigned char)k[1] == 0xBB && (unsigned char)k[2] == 0xBF) k.erase(0, 3);
    std::string out;
    for (char c : k) {
        if (c == '(' || c == ')' || c == '[' || c == ']') continue;  // "Freq (kHz)" -> FREQ_KHZ
        out.push_back(c == ' ' || c == '-' || c == '.' || c == '/' ? '_' : c);
    }
    while (out.find("__") != std::string::npos) out.erase(out.find("__"), 1);
    while (!out.empty() && out.back() == '_') out.pop_back();
    return out;
}

std::string columnField(std::string_view header, bool *kHz) {
    std::string k = key(header);
    *kHz = k == "FREQ_KHZ" || k == "KHZ" || k == "FREQUENCY_KHZ";
    if (*kHz) return "FREQ";
    static const std::map<std::string, std::string> aliases = {
        {"CALLSIGN", "CALL"},       {"CALL_SIGN", "CALL"},       {"THEIR_CALL", "CALL"},      {"WORKED", "CALL"},
        {"DATE", "QSO_DATE"},       {"UTC_DATE", "QSO_DATE"},    {"QSODATE", "QSO_DATE"},     {"TIME", "TIME_ON"},
        {"UTC", "TIME_ON"},         {"UTC_TIME", "TIME_ON"},     {"TIME_UTC", "TIME_ON"},     {"START", "TIME_ON"},
        {"QSO_TIME", "TIME_ON"},    {"FREQUENCY", "FREQ"},       {"FREQ_MHZ", "FREQ"},        {"MHZ", "FREQ"},
        {"RST_S", "RST_SENT"},      {"RSTS", "RST_SENT"},        {"SENT", "RST_SENT"},        {"RST_TX", "RST_SENT"},
        {"RST_R", "RST_RCVD"},      {"RSTR", "RST_RCVD"},        {"RCVD", "RST_RCVD"},        {"RECEIVED", "RST_RCVD"},
        {"RST_RX", "RST_RCVD"},     {"GRID", "GRIDSQUARE"},      {"LOCATOR", "GRIDSQUARE"},   {"GRID_SQUARE", "GRIDSQUARE"},
        {"THEIR_GRID", "GRIDSQUARE"}, {"NOTES", "COMMENT"},      {"NOTE", "COMMENT"},         {"COMMENTS", "COMMENT"},
        {"REMARKS", "COMMENT"},     {"PARK", "POTA_REF"},        {"PARK_REF", "POTA_REF"},    {"THEIR_PARK", "POTA_REF"},
        {"MY_PARK", "MY_POTA_REF"}, {"MY_CALL", "STATION_CALLSIGN"}, {"COUNTY", "CNTY"},     {"POWER", "TX_PWR"},
        {"TX_POWER", "TX_PWR"},     {"PWR", "TX_PWR"},           {"MY_GRID", "MY_GRIDSQUARE"}, {"SUMMIT", "SOTA_REF"},
    };
    auto it = aliases.find(k);
    if (it != aliases.end()) return it->second;
    const FieldDef *f = findField(k);
    if (f && !f->header && !f->importOnly) return f->name;
    if (k.rfind("APP_", 0) == 0 && k.size() > 4) return k;
    return "";
}

std::string normalDate(const std::string &v) {
    std::string d;
    for (char c : v)
        if (c != '-' && c != '/') d.push_back(c);
    // Only year-first forms: "10/06/26" could be either month or day first.
    if (v.size() == 10 && (v[4] == '-' || v[4] == '/') && digits(d) && d.size() == 8) return d;
    if (v.size() == 8 && digits(v)) return v;
    return "";
}

std::string normalTime(const std::string &v) {
    std::string t;
    for (char c : v)
        if (c != ':') t.push_back(c);
    if (digits(t) && (t.size() == 4 || t.size() == 6)) return t;
    if (digits(t) && t.size() == 3) return "0" + t;  // "930"
    return "";
}

}  // namespace

std::vector<std::vector<std::string>> parseCsv(std::string_view csv) {
    if (csv.size() >= 3 && (unsigned char)csv[0] == 0xEF && (unsigned char)csv[1] == 0xBB && (unsigned char)csv[2] == 0xBF)
        csv.remove_prefix(3);  // UTF-8 byte order mark
    char delim = ',';
    {
        size_t nl = csv.find('\n');
        std::string_view first = csv.substr(0, nl);
        size_t c = 0, s = 0, t = 0;
        for (char ch : first) c += ch == ',', s += ch == ';', t += ch == '\t';
        if (s > c && s >= t) delim = ';';
        else if (t > c && t > s) delim = '\t';
    }
    std::vector<std::vector<std::string>> rows;
    std::vector<std::string> row;
    std::string cell;
    bool quoted = false, any = false;
    for (size_t i = 0; i < csv.size(); ++i) {
        char ch = csv[i];
        if (quoted) {
            if (ch == '"') {
                if (i + 1 < csv.size() && csv[i + 1] == '"') cell.push_back('"'), ++i;
                else quoted = false;
            } else {
                cell.push_back(ch);
            }
            continue;
        }
        if (ch == '"' && cell.empty()) quoted = true, any = true;
        else if (ch == delim) row.push_back(cell), cell.clear(), any = true;
        else if (ch == '\r') continue;
        else if (ch == '\n') {
            if (any || !cell.empty()) row.push_back(cell), rows.push_back(row);
            row.clear(), cell.clear(), any = false;
        } else {
            cell.push_back(ch), any = true;
        }
    }
    if (any || !cell.empty()) row.push_back(cell), rows.push_back(row);
    return rows;
}

CsvImport importCsv(std::string_view csv) {
    CsvImport out;
    std::vector<std::vector<std::string>> rows = parseCsv(csv);
    if (rows.empty()) return out;
    std::vector<std::string> fields;
    std::vector<bool> kHz;
    for (const std::string &h : rows[0]) {
        bool k = false;
        std::string f = columnField(h, &k);
        // A field named twice: the first column wins.
        for (const std::string &seen : fields)
            if (!f.empty() && seen == f) f.clear();
        fields.push_back(f);
        kHz.push_back(k);
        out.columns.emplace_back(trim(h), f);
    }
    for (size_t r = 1; r < rows.size(); ++r) {
        std::vector<std::pair<std::string, std::string>> rec;
        for (size_t c = 0; c < rows[r].size() && c < fields.size(); ++c) {
            if (fields[c].empty()) continue;
            std::string v = trim(rows[r][c]);
            if (v.size() > 1 && v[0] == '\'' && std::string("=+-@\t\r").find(v[1]) != std::string::npos) v.erase(0, 1);
            if (v.empty()) continue;
            const std::string &f = fields[c];
            std::string row = std::to_string(r + 1);
            if (f == "QSO_DATE" || f == "QSO_DATE_OFF") {
                std::string d = normalDate(v);
                if (d.empty()) out.notes.push_back(trf("row {n}: date \"{value}\" not understood (use YYYY-MM-DD)", {{"n", row}, {"value", v}}));
                else v = d;
            } else if (f == "TIME_ON" || f == "TIME_OFF") {
                std::string t = normalTime(v);
                if (t.empty()) out.notes.push_back(trf("row {n}: time \"{value}\" not understood (use HH:MM)", {{"n", row}, {"value", v}}));
                else v = t;
            } else if (f == "FREQ" || f == "FREQ_RX") {
                double x = std::atof(v.c_str());
                if (kHz[c] || x >= 1000) {
                    std::string mhz = khzToMHz(v);
                    if (!mhz.empty()) v = mhz;
                }
            } else if (f == "BAND" || f == "BAND_RX") {
                v = low(v);
            } else if (f == "CALL" || f == "MODE" || f == "SUBMODE" || f == "STATION_CALLSIGN" || f == "OPERATOR" ||
                       f == "GRIDSQUARE" || f == "POTA_REF" || f == "MY_POTA_REF" || f == "SOTA_REF" || f == "WWFF_REF") {
                v = up(v);
            }
            rec.emplace_back(f, v);
        }
        if (!rec.empty()) out.records.push_back(std::move(rec));
    }
    return out;
}

std::string cabrilloFreq(const Record &r) {
    std::string band = effectiveBand(r);
    static const std::map<std::string, std::string> vhf = {
        {"6m", "50"},     {"4m", "70"},      {"2m", "144"},    {"1.25m", "222"}, {"70cm", "432"},  {"33cm", "902"},
        {"23cm", "1.2G"}, {"13cm", "2.3G"},  {"9cm", "3.4G"},  {"6cm", "5.7G"},  {"3cm", "10G"},   {"1.25cm", "24G"},
        {"6mm", "47G"},   {"4mm", "75G"},    {"2.5mm", "122G"}, {"2mm", "134G"}, {"1mm", "241G"}};
    auto v = vhf.find(band);
    if (v != vhf.end()) return v->second;
    double mhz = 0;
    if (parseAdifNumber(r.get("FREQ"), &mhz) && mhz > 0) return std::to_string((long)std::lround(mhz * 1000));
    static const std::map<std::string, std::string> hf = {{"160m", "1800"}, {"80m", "3500"}, {"40m", "7000"},
                                                          {"20m", "14000"}, {"15m", "21000"}, {"10m", "28000"}};
    auto h = hf.find(band);
    if (h != hf.end()) return h->second;
    if (const BandDef *b = findBand(band)) return std::to_string((long)std::lround(b->lowerMHz * 1000));
    return "";
}

std::string cabrilloMode(const Record &r) {
    std::string m = up(r.get("MODE"));
    if (m.empty()) m = effectiveMode(r);
    if (m == "CW") return "CW";
    if (m == "SSB" || m == "AM" || m == "USB" || m == "LSB") return "PH";
    if (m == "FM") return "FM";
    if (m == "RTTY") return "RY";
    if (m.empty()) return "";
    return "DG";
}

CabrilloLog toCabrillo(const std::vector<Record> &recs, const CabrilloOptions &o) {
    CabrilloLog out;
    std::string t = "START-OF-LOG: 3.0\n";
    auto tag = [&](const char *name, const std::string &v) {
        if (!v.empty()) t += std::string(name) + ": " + v + "\n";
    };
    std::string contest;
    for (char c : up(o.contest))
        if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-') contest.push_back(c);
    if (contest.size() > 32) contest.resize(32);
    tag("CONTEST", contest);
    tag("CALLSIGN", up(o.callsign));
    tag("CATEGORY-OPERATOR", o.categoryOperator);
    tag("CATEGORY-POWER", o.categoryPower);
    tag("CATEGORY-STATION", o.categoryStation);
    tag("GRID-LOCATOR", o.grid);
    tag("LOCATION", o.location);
    tag("OPERATORS", up(o.operators));
    tag("CREATED-BY", o.createdBy);
    for (const Record &r : recs) {
        std::string call = up(trim(r.get("CALL"))), date = r.get("QSO_DATE"), time = r.get("TIME_ON");
        std::string freq = cabrilloFreq(r), mode = cabrilloMode(r);
        if (call.empty() || !parseAdifDate(date, nullptr) || !parseAdifTime(time, nullptr) || freq.empty() || mode.empty()) {
            ++out.skipped;
            continue;
        }
        std::string mine = stationCall(r);
        if (mine.empty()) mine = up(o.callsign);
        auto value = [](const std::string &a, const std::string &b) { return !a.empty() ? a : b; };
        // The Field Days: no reports; class and section as their own words (W1AW 2A CT K1ABC 3A EMA).
        std::string contest = up(trim(r.get("CONTEST_ID")));
        if (contest == "ARRL-FIELD-DAY" || contest == "WFD") {
            std::string sent = up(trim(r.get("STX_STRING")));
            std::string rcvd = up(trim(r.get("SRX_STRING")));
            if (rcvd.empty()) rcvd = up(trim(trim(r.get("CLASS")) + " " + trim(r.get("ARRL_SECT"))));
            bool missing = sent.empty() || rcvd.empty();
            out.incomplete += missing;
            std::string l = "QSO: " + std::string(5 - std::min<size_t>(5, freq.size()), ' ') + freq + " " + mode + (mode.size() < 2 ? " " : "") +
                            " " + date.substr(0, 4) + "-" + date.substr(4, 2) + "-" + date.substr(6, 2) + " " + time.substr(0, 4) + " " +
                            (mine.empty() ? "-" : mine) + " " + (sent.empty() ? "-" : sent) + " " + call + " " + (rcvd.empty() ? "-" : rcvd) + "\n";
            t += l;
            ++out.qsos;
            continue;
        }
        // A contest ADIF Lint knows: its exchange's words in order (the report where it has one, the
        // serial, then the rest), a space between, "-" for one missing.
        if (const ContestDef *def = findContestDef(contest)) {
            auto words = [&](const char *rst, const char *serial, const char *rest) {
                std::vector<std::string> w;
                if (def->rst) w.push_back(up(trim(r.get(rst))));
                if (std::string n = trim(r.get(serial)); !n.empty() || def->serial) w.push_back(n);
                std::string more = up(trim(r.get(rest)));
                size_t at = 0;
                while (at < more.size()) {
                    size_t sp = more.find(' ', at);
                    std::string part = more.substr(at, sp == std::string::npos ? std::string::npos : sp - at);
                    if (!part.empty()) w.push_back(part);
                    at = sp == std::string::npos ? more.size() : sp + 1;
                }
                if (more.empty()) w.push_back("");
                std::string out;
                bool gap = false;
                for (std::string &x : w) {
                    if (x.empty()) x = "-", gap = true;
                    out += (out.empty() ? "" : " ") + x;
                }
                return std::make_pair(out, gap);
            };
            auto [sent, gapS] = words("RST_SENT", "STX", "STX_STRING");
            auto [rcvd, gapR] = words("RST_RCVD", "SRX", "SRX_STRING");
            out.incomplete += gapS || gapR;
            t += "QSO: " + std::string(5 - std::min<size_t>(5, freq.size()), ' ') + freq + " " + mode + (mode.size() < 2 ? " " : "") + " " +
                 date.substr(0, 4) + "-" + date.substr(4, 2) + "-" + date.substr(6, 2) + " " + time.substr(0, 4) + " " + (mine.empty() ? "-" : mine) +
                 " " + sent + " " + call + " " + rcvd + "\n";
            ++out.qsos;
            continue;
        }
        std::string rstS = trim(r.get("RST_SENT")), rstR = trim(r.get("RST_RCVD"));
        std::string exS = value(trim(r.get("STX_STRING")), trim(r.get("STX"))), exR = value(trim(r.get("SRX_STRING")), trim(r.get("SRX")));
        bool missing = false;
        for (std::string *f : {&rstS, &rstR, &exS, &exR}) {
            for (char &c : *f)
                if (c == ' ') c = '-';
            if (f->empty()) *f = "-", missing = true;
        }
        out.incomplete += missing;
        char line[256];
        std::snprintf(line, sizeof line, "QSO: %5s %-2s %s-%s-%s %s %-13s %3s %-6s %-13s %3s %-6s\n", freq.c_str(), mode.c_str(),
                      date.substr(0, 4).c_str(), date.substr(4, 2).c_str(), date.substr(6, 2).c_str(), time.substr(0, 4).c_str(),
                      mine.empty() ? "-" : mine.c_str(), rstS.c_str(), exS.c_str(), call.c_str(), rstR.c_str(), exR.c_str());
        std::string l = line;
        while (l.size() > 1 && l[l.size() - 2] == ' ') l.erase(l.size() - 2, 1);
        t += l;
        ++out.qsos;
    }
    t += "END-OF-LOG:\n";
    out.text = t;
    return out;
}

// MARK: - Reading Cabrillo

namespace {

// A QSO: line's freq as BAND, and FREQ when it is a frequency (kHz); false when it is neither.
bool cabrilloBand(const std::string &freq, Record &r) {
    static const std::map<std::string, std::string> bands = {
        // QSO Data's list, 50 MHz and up; then the names it had before (Change Log: 119G and 142G until 2016, 123G until 2021) and
        // Cabrillo 2's 75 for 75 GHz (2004).
        {"50", "6m"},     {"70", "4m"},     {"144", "2m"},     {"222", "1.25m"}, {"432", "70cm"},  {"902", "33cm"},  {"1.2G", "23cm"},
        {"2.3G", "13cm"}, {"3.4G", "9cm"},  {"5.7G", "6cm"},   {"10G", "3cm"},   {"24G", "1.25cm"}, {"47G", "6mm"},  {"75G", "4mm"},
        {"122G", "2.5mm"}, {"134G", "2mm"}, {"241G", "1mm"},   {"LIGHT", "submm"}, {"119G", "2.5mm"}, {"123G", "2.5mm"},
        {"142G", "2mm"},  {"75", "4mm"},
        // HF's bands, where a frequency may be given instead.
        {"1800", "160m"}, {"3500", "80m"},  {"7000", "40m"},   {"14000", "20m"}, {"21000", "15m"}, {"28000", "10m"}};
    auto b = bands.find(up(freq));
    if (b != bands.end()) {
        r.fields.emplace_back("BAND", b->second);
        return true;
    }
    bool point = false;
    for (char c : freq) {
        if (c == '.' && !point) point = true;
        else if (c < '0' || c > '9') return false;
    }
    double khz = std::atof(freq.c_str());
    if (!(khz > 0)) return false;
    char mhz[32];
    std::snprintf(mhz, sizeof mhz, "%.6f", khz / 1000);
    std::string v = mhz;
    for (char &c : v)
        if (c == ',') c = '.';
    while (v.back() == '0') v.pop_back();
    if (v.back() == '.') v.pop_back();
    std::string band = bandForFrequency(v);
    if (band.empty()) return false;
    r.fields.emplace_back("BAND", band);
    r.fields.emplace_back("FREQ", v);
    return true;
}

// A report as Cabrillo's exchanges give one: 59 or 599 (readability 1–5, strength 1–9, tone 1–9).
bool looksLikeReport(const std::string &w) {
    return (w.size() == 2 || w.size() == 3) && digits(w) && w[0] >= '1' && w[0] <= '5' && w[1] >= '1' && (w.size() == 2 || w[2] >= '1');
}

// A call: only A-Z, 0-9 and / (QSO Data), with a letter and a digit, so that an exchange's number or word isn't taken for one.
bool cabrilloCall(const std::string &w) {
    bool letter = false, digit = false;
    for (char c : w) {
        if (c >= 'A' && c <= 'Z') letter = true;
        else if (c >= '0' && c <= '9') digit = true;
        else if (c != '/') return false;
    }
    return letter && digit;
}

// One side's exchange as fields, as toCabrillo writes it (see fromCabrillo).
void cabrilloExchange(std::vector<std::string> words, const std::string &contest, const char *rst, const char *serial,
                      const char *rest, Record &r) {
    for (std::string &w : words)
        if (w == "-") w.clear();
    auto put = [&](const char *field, const std::string &v) {
        if (!v.empty()) r.fields.emplace_back(field, v);
    };
    auto joined = [&](size_t from) {
        std::string v;
        for (size_t i = from; i < words.size(); ++i)
            if (!words[i].empty()) v += (v.empty() ? "" : " ") + words[i];
        return v;
    };
    if (contest == "ARRL-FIELD-DAY" || contest == "WFD") return put(rest, joined(0));
    size_t at = 0;
    if (const ContestDef *def = findContestDef(contest)) {
        if (def->rst && at < words.size()) put(rst, words[at++]);
        if (def->serial && at < words.size() && (words[at].empty() || digits(words[at]))) put(serial, words[at++]);
        return put(rest, joined(at));
    }
    if (words.size() >= 2 && looksLikeReport(words[0])) put(rst, words[at++]);
    if (words.size() == at + 1 && digits(words[at])) return put(serial, words[at]);
    put(rest, joined(at));
}

}  // namespace

bool isCabrillo(std::string_view text) {
    size_t at = 0;
    if (text.substr(0, 3) == "\xEF\xBB\xBF") at = 3;
    while (at < text.size() && (text[at] == ' ' || text[at] == '\t' || text[at] == '\r' || text[at] == '\n')) ++at;
    return up(text.substr(at, 13)) == "START-OF-LOG:";
}

CabrilloImport fromCabrillo(std::string_view text) {
    CabrilloImport out;
    // The QSO lines kept until the tags are all read: they may come in any order (Header).
    std::vector<std::pair<size_t, std::vector<std::string>>> qsos;
    size_t number = 0;
    for (size_t at = 0; at < text.size();) {
        size_t end = text.find('\n', at);
        if (end == std::string_view::npos) end = text.size();
        std::string line = trim(text.substr(at, end - at));
        at = end + 1;
        ++number;
        if (number == 1 && line.compare(0, 3, "\xEF\xBB\xBF") == 0) line = trim(line.substr(3));
        const size_t colon = line.find(':');
        if (colon == std::string::npos) continue;
        const std::string tag = up(trim(line.substr(0, colon))), value = trim(line.substr(colon + 1));
        if (tag == "CONTEST") out.contest = value;
        else if (tag == "CALLSIGN") out.callsign = value;
        else if (tag == "X-QSO") ++out.ignored;
        else if (tag == "END-OF-LOG") break;
        else if (tag == "QSO") {
            std::vector<std::string> items;
            for (size_t i = 0; i < value.size();) {
                while (i < value.size() && (value[i] == ' ' || value[i] == '\t')) ++i;
                size_t j = i;
                while (j < value.size() && value[j] != ' ' && value[j] != '\t') ++j;
                if (j > i) items.push_back(value.substr(i, j - i));
                i = j;
            }
            qsos.emplace_back(number, std::move(items));
        }
    }
    const std::string contest = up(out.contest);
    for (auto &[line, t] : qsos) {
        auto note = [&, line = line](const std::string &why) {
            out.notes.push_back(trf("line {n}: {why}", {{"n", std::to_string(line)}, {"why", why}}));
        };
        std::vector<std::string> rest(t.size() > 4 ? t.begin() + 4 : t.end(), t.end());
        if (rest.size() % 2 && rest.size() >= 3 && (rest.back() == "0" || rest.back() == "1")) rest.pop_back();  // the transmitter
        if (rest.size() < 2 || rest.size() % 2) {
            note(tr("its items can't be told apart (the two exchanges have different lengths, or a value has a space in it)"));
            continue;
        }
        const size_t k = (rest.size() - 2) / 2;
        const std::string call = up(rest[k + 1]), date = t[2], time = t[3];
        if (!cabrilloCall(call)) {
            note(trf("{item} isn't a call sign where the call worked should be", {{"item", rest[k + 1]}}));
            continue;
        }
        if (date.size() != 10 || date[4] != '-' || date[7] != '-' || !digits(date.substr(0, 4) + date.substr(5, 2) + date.substr(8, 2)) ||
            time.size() != 4 || !digits(time)) {
            note(trf("the date and time {date} {time} aren't yyyy-mm-dd and hhmm", {{"date", date}, {"time", time}}));
            continue;
        }
        Record r;
        r.fields.emplace_back("CALL", call);
        r.fields.emplace_back("QSO_DATE", date.substr(0, 4) + date.substr(5, 2) + date.substr(8, 2));
        r.fields.emplace_back("TIME_ON", time);
        if (!cabrilloBand(t[0], r)) {
            note(trf("{freq} is neither a band nor a frequency in kHz", {{"freq", t[0]}}));
            continue;
        }
        static const std::map<std::string, std::string> modes = {{"CW", "CW"}, {"PH", "SSB"}, {"FM", "FM"}, {"RY", "RTTY"}};
        const std::string mo = up(t[1]);
        if (auto m = modes.find(mo); m != modes.end()) r.fields.emplace_back("MODE", m->second);
        else if (mo == "DG") ++out.digital;
        else {
            note(trf("{mode} isn't a Cabrillo mode (CW, PH, FM, RY or DG)", {{"mode", t[1]}}));
            continue;
        }
        if (const std::string mine = up(rest[0]); mine != "-" && !mine.empty()) r.fields.emplace_back("STATION_CALLSIGN", mine);
        if (!contest.empty()) r.fields.emplace_back("CONTEST_ID", contest);
        cabrilloExchange({rest.begin() + 1, rest.begin() + 1 + (long)k}, contest, "RST_SENT", "STX", "STX_STRING", r);
        cabrilloExchange({rest.begin() + 2 + (long)k, rest.end()}, contest, "RST_RCVD", "SRX", "SRX_STRING", r);
        out.records.push_back(std::move(r));
    }
    return out;
}

// MARK: - ADI and ADX

namespace {

// A user field's USERDEFn value: its name, then its enumeration in braces when it has one (ADIF §III.C.2).
std::string userDefValue(const UserFieldInfo &u) {
    if (u.values.empty()) return u.name;
    std::string v = u.name + ",{";
    for (size_t i = 0; i < u.values.size(); ++i) v += (i ? "," : "") + u.values[i];
    return v + "}";
}

std::string upperAscii(std::string_view s) {
    std::string o(s);
    for (char &c : o)
        if (c >= 'a' && c <= 'z') c = (char)(c - 'a' + 'A');
    return o;
}

// Text as XML holds it: & < > escaped (and " in an attribute); the control characters XML 1.0 can't hold left out.
std::string xmlText(std::string_view v, bool attribute) {
    std::string o;
    o.reserve(v.size());
    for (char ch : v) {
        const unsigned char c = (unsigned char)ch;
        if (c < 0x20 && c != '\t' && c != '\n' && c != '\r') continue;
        if (ch == '&') o += "&amp;";
        else if (ch == '<') o += "&lt;";
        else if (ch == '>') o += "&gt;";
        else if (ch == '"' && attribute) o += "&quot;";
        else o += ch;
    }
    return o;
}

}  // namespace

std::string toAdi(const std::vector<Record> &recs, const LogExportOptions &o, LengthUnit unit, bool utf8) {
    std::string header = newLogHeader(o.programVersion, o.created, "\n");
    std::string userDefs;
    for (size_t i = 0; i < o.userFields.size(); ++i)
        userDefs += makeSpecifier("USERDEF" + std::to_string(i + 1), userDefValue(o.userFields[i]), unit, utf8,
                                  o.userFields[i].indicator) +
                    "\n";
    header.insert(header.find("<EOH>"), userDefs);
    std::string out = header;
    for (const Record &r : recs) out += buildRecord(r.fields, Layout::RecordPerLine, "\n", unit, utf8).text;
    return out;
}

AdxLog toAdx(const std::vector<Record> &recs, const LogExportOptions &o) {
    AdxLog out;
    std::map<std::string, char> apps;
    for (const auto &[name, indicator] : o.appFields) apps[upperAscii(name)] = indicator;
    std::set<std::string> users;  // upper case, as adx318generic.xsd wants them
    for (const UserFieldInfo &u : o.userFields) users.insert(upperAscii(u.name));
    std::string t = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ADX>\n  <HEADER>\n";
    auto element = [&](std::string &to, const char *indent, std::string_view name, std::string_view value) {
        to += indent;
        ((((to += '<') += name) += '>') += xmlText(value, false)) += "</";
        (to += name) += ">\n";
    };
    element(t, "    ", "ADIF_VER", specVersion());
    if (!o.created.empty()) element(t, "    ", "CREATED_TIMESTAMP", o.created);
    element(t, "    ", "PROGRAMID", "ADIF Lint");
    if (!o.programVersion.empty()) element(t, "    ", "PROGRAMVERSION", o.programVersion);
    for (size_t i = 0; i < o.userFields.size(); ++i) {
        const UserFieldInfo &u = o.userFields[i];
        t += "    <USERDEF FIELDID=\"" + std::to_string(i + 1) + "\" TYPE=\"" + std::string(1, u.indicator ? u.indicator : 'S') + "\"";
        if (!u.values.empty()) {
            std::string list;
            for (size_t k = 0; k < u.values.size(); ++k) list += (k ? "," : "") + u.values[k];
            t += " ENUM=\"{" + xmlText(list, true) + "}\"";
        }
        t += ">" + xmlText(upperAscii(u.name), false) + "</USERDEF>\n";
    }
    t += "  </HEADER>\n  <RECORDS>\n";
    std::set<std::string> leftOut;
    for (const Record &r : recs) {
        t += "    <RECORD>\n";
        for (const auto &[field, value] : r.fields) {
            if (value.empty()) continue;
            const std::string name = upperAscii(field);
            if (name.rfind("APP_", 0) == 0) {
                const size_t cut = name.find('_', 4);
                if (cut == std::string::npos || cut == 4 || cut + 1 >= name.size()) {
                    leftOut.insert(name);
                    continue;
                }
                auto it = apps.find(name);
                const char type = it == apps.end() ? 0 : it->second;
                t += "      <APP PROGRAMID=\"" + xmlText(field.substr(4, cut - 4), true) + "\" FIELDNAME=\"" +
                     xmlText(field.substr(cut + 1), true) + "\"";
                if (type) t += " TYPE=\"" + std::string(1, type) + "\"";
                t += ">" + xmlText(value, false) + "</APP>\n";
            } else if (findField(name)) {
                element(t, "      ", name, value);
            } else if (users.count(name)) {
                t += "      <USERDEF FIELDNAME=\"" + xmlText(name, true) + "\">" + xmlText(value, false) + "</USERDEF>\n";
            } else {
                leftOut.insert(name);
            }
        }
        t += "    </RECORD>\n";
        ++out.records;
    }
    t += "  </RECORDS>\n</ADX>\n";
    out.text = std::move(t);
    out.leftOut.assign(leftOut.begin(), leftOut.end());
    return out;
}

// MARK: - KML

namespace {

// Degrees as KML writes them: a point for the decimal mark whatever the locale, six places (about 0.1 m).
std::string kmlDegrees(double v) {
    char b[32];
    std::snprintf(b, sizeof b, "%.6f", v);
    for (char *c = b; *c; ++c)
        if (*c == ',') *c = '.';
    return b;
}

bool allDigits(std::string_view s) {
    return !s.empty() && std::all_of(s.begin(), s.end(), [](char c) { return c >= '0' && c <= '9'; });
}

}  // namespace

KmlPlacemark kmlPlacemark(const Record &r, double lat, double lon, bool approximate, bool confirmed) {
    KmlPlacemark m;
    m.name = r.get("CALL");
    m.lat = lat, m.lon = lon;
    m.confirmed = confirmed;
    const std::string &d = r.get("QSO_DATE"), &t = r.get("TIME_ON");
    std::string said;
    if (d.size() == 8 && allDigits(d)) {
        const std::string date = d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2);
        m.when = said = date;
        if ((t.size() == 4 || t.size() == 6) && allDigits(t)) {
            const std::string hm = t.substr(0, 2) + ":" + t.substr(2, 2);
            m.when = date + "T" + hm + ":" + (t.size() == 6 ? t.substr(4, 2) : "00") + "Z";
            said = date + " " + hm + " UTC";
        }
    }
    std::vector<std::string> parts;
    if (!said.empty()) parts.push_back(said);
    std::string bandMode = r.get("BAND");
    const std::string &mode = r.get("SUBMODE").empty() ? r.get("MODE") : r.get("SUBMODE");
    if (!mode.empty()) bandMode += (bandMode.empty() ? "" : " ") + mode;
    if (!bandMode.empty()) parts.push_back(bandMode);
    parts.push_back(confirmed ? tr("Confirmed") : tr("Not confirmed"));
    if (approximate) parts.push_back(tr("Placed by its country only"));
    for (size_t i = 0; i < parts.size(); ++i) m.description += (i ? " \u00b7 " : "") + parts[i];
    return m;
}

std::string toKml(const std::vector<KmlPlacemark> &marks, std::string_view name) {
    // A colour is aabbggrr (kml:colorType): opaque green and orange.
    std::string t = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<kml xmlns=\"http://www.opengis.net/kml/2.2\">\n  <Document>\n";
    t += "    <name>" + xmlText(name, false) + "</name>\n";
    t += "    <Style id=\"confirmed\"><IconStyle><color>ff00b400</color></IconStyle></Style>\n";
    t += "    <Style id=\"worked\"><IconStyle><color>ff0080ff</color></IconStyle></Style>\n";
    for (const KmlPlacemark &m : marks) {
        t += "    <Placemark>\n      <name>" + xmlText(m.name, false) + "</name>\n";
        // Google Earth reads a description as HTML: the log's text escaped for that, then for XML, shows as written.
        if (!m.description.empty()) t += "      <description>" + xmlText(xmlText(m.description, false), false) + "</description>\n";
        if (!m.when.empty()) t += "      <TimeStamp><when>" + m.when + "</when></TimeStamp>\n";
        t += std::string("      <styleUrl>#") + (m.confirmed ? "confirmed" : "worked") + "</styleUrl>\n";
        t += "      <Point><coordinates>" + kmlDegrees(m.lon) + "," + kmlDegrees(m.lat) + "</coordinates></Point>\n    </Placemark>\n";
    }
    t += "  </Document>\n</kml>\n";
    return t;
}

}  // namespace adif
