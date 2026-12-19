// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The ADI checker: see adif_lint.h. Its parts: text helpers, ADIF's data types, reading a data specifier, the file's
// structure, fields, the header and records, what services expect, values, the relations between fields, and the interface.
// Section references (§) are to the ADIF 3.1.7 specification (2026-03-22) unless marked "Resources", the ADIF 3.1.7
// Resources document.
#include "adif_lint.h"

#include "adif_i18n.h"

#include "adif_spec.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <set>

namespace adif {
using i18n::tr;
using i18n::trf;
using i18n::trp;
namespace {

// MARK: - Text helpers

// When ADIF versions other than the one checked have it: "It was added in ADIF 3.1.4." or "ADIF
// 3.0.2 to 3.1.2 list it.", else "".
static std::string versionNote(unsigned versions) {
    if (!versions) return "";
    size_t first = 0, last = 0, count = 0;
    specVersions(&count);
    for (size_t i = 0; i < count; ++i)
        if ((versions >> i) & 1u) last = i;
    while (!((versions >> first) & 1u)) ++first;
    const SpecVersion *v = specVersions(&count);
    if (first > specVersionIndex()) return " " + trf("It was added in ADIF {version}.", {{"version", v[first].name}});
    return " " + (first == last ? trf("ADIF {version} lists it.", {{"version", v[first].name}})
                                : trf("ADIF {first} to {last} list it.", {{"first", v[first].name}, {"last", v[last].name}}));
}


constexpr size_t npos = std::string_view::npos;
constexpr size_t kMaxTagScan = 512;      // longest '<...>' accepted; bounds the work per '<'
constexpr size_t kMaxLengthDigits = 18;  // always fits in uint64_t

bool isWs(unsigned char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }
bool isDigit(unsigned char c) { return c >= '0' && c <= '9'; }
bool isAlpha(unsigned char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
bool isAlnum(unsigned char c) { return isDigit(c) || isAlpha(c); }
unsigned char up(unsigned char c) { return (c >= 'a' && c <= 'z') ? (unsigned char)(c - 32) : c; }
bool isUtf8Continuation(unsigned char c) { return (c & 0xC0) == 0x80; }

bool allDigits(std::string_view s) {
    if (s.empty()) return false;
    for (unsigned char c : s)
        if (!isDigit(c)) return false;
    return true;
}

std::string upper(std::string_view s) {
    std::string out(s);
    for (char &c : out) c = (char)up((unsigned char)c);
    return out;
}

bool startsWithNoCase(std::string_view s, std::string_view prefix) {
    return s.size() >= prefix.size() && equalsNoCase(s.substr(0, prefix.size()), prefix);
}

// Printable, bounded rendering of data for messages.
std::string snippet(std::string_view s, size_t max = 40) {
    std::string out;
    size_t i = 0;
    for (; i < s.size() && out.size() < max; ++i) {
        unsigned char c = (unsigned char)s[i];
        if (c == '\r') out += "\\r";
        else if (c == '\n') out += "\\n";
        else if (c == '\t') out += "\\t";
        else if (c < 32 || c == 127) {
            char b[8];
            snprintf(b, sizeof b, "\\x%02X", c);
            out += b;
        } else out += (char)c;
    }
    if (i < s.size()) {
        while (!out.empty() && isUtf8Continuation((unsigned char)out.back())) out.pop_back();
        if (!out.empty() && (unsigned char)out.back() >= 0xC0) out.pop_back();  // drop a cut lead byte
        out += "…";
    }
    return out;
}

std::string fmtNumber(double v) {
    char b[32];
    snprintf(b, sizeof b, "%g", v);
    return b;
}

// The rule a value breaks when it is not of its data type (§III.A); Date and Time have their repairs' codes, date-format
// and time-format.
const char *typeCode(DataType t) {
    switch (t) {
        case DataType::Boolean: return "type-boolean";
        case DataType::Digit: return "type-digit";
        case DataType::Integer: return "type-integer";
        case DataType::PositiveInteger: return "type-positive-integer";
        case DataType::Number: return "type-number";
        case DataType::Character: return "type-character";
        case DataType::Date: return "date-format";
        case DataType::Time: return "time-format";
        case DataType::GridSquare: return "type-grid";
        case DataType::GridSquareExt: return "type-grid-ext";
        case DataType::GridSquareList: return "type-grid-list";
        case DataType::Location: return "type-location";
        case DataType::IOTARefNo: return "type-iota";
        case DataType::POTARef:
        case DataType::POTARefList: return "type-pota";
        case DataType::SOTARef: return "type-sota";
        case DataType::WWFFRef: return "type-wwff";
        case DataType::CreditList:
        case DataType::AwardList: return "type-credit";
        case DataType::SponsoredAwardList: return "type-sponsored-award";
        case DataType::SecondarySubdivisionList: return "type-county-list";
        case DataType::SecondaryAdministrativeSubdivisionListAlt: return "type-subdivision-alt";
        default: return "type-value";
    }
}

// What loggers write for "no value": none, n/a, -, --, ---, ?, unknown, null.
bool isPlaceholder(std::string_view v) {
    for (const char *p : {"none", "n/a", "-", "--", "---", "?", "unknown", "null"})
        if (equalsNoCase(v, p)) return true;
    return false;
}

// "HUNGARY" -> "Hungary", "UNITED STATES OF AMERICA" -> "United States Of America".
std::string titleCase(std::string_view s) {
    std::string out(s);
    bool start = true;
    for (char &c : out) {
        unsigned char u = (unsigned char)c;
        if (u >= 'A' && u <= 'Z' && !start) c = (char)(u + 32);
        start = !((u >= 'A' && u <= 'Z') || (u >= 'a' && u <= 'z') || (u >= '0' && u <= '9') || u == '\'');
    }
    for (const char *small : {" Of ", " And ", " The ", " De "}) {  // "United States of America"
        for (size_t at; (at = out.find(small)) != std::string::npos;) out[at + 1] = (char)(out[at + 1] + 32);
    }
    return out;
}

// MHz for a fix: up to 6 decimals, trailing zeros dropped (14.074, not 14.074000).
std::string fmtMHz(double v) {
    char b[48];
    snprintf(b, sizeof b, "%.6f", v);
    std::string out = b;
    while (!out.empty() && out.back() == '0') out.pop_back();
    if (!out.empty() && out.back() == '.') out.pop_back();
    return out;
}

// The band a frequency (MHz) is in, or nullptr.
const BandDef *bandAt(double mhz) {
    size_t n = 0;
    const BandDef *b = bandTable(&n);
    const double kTol = 1e-9;  // edges are inclusive; absorb binary rounding of decimal MHz
    for (size_t i = 0; i < n; ++i)
        if (mhz >= b[i].lowerMHz - kTol && mhz <= b[i].upperMHz + kTol) return &b[i];
    return nullptr;
}

std::vector<std::string_view> split(std::string_view s, char sep) {
    std::vector<std::string_view> out;
    size_t b = 0;
    for (;;) {
        size_t e = s.find(sep, b);
        out.push_back(s.substr(b, e == npos ? npos : e - b));
        if (e == npos) break;
        b = e + 1;
    }
    return out;
}

// MARK: - ADIF's data types

// ADIF Number (§III.A): optional '-', one or more digits, at most one '.'. Parsed by hand because strtod is
// locale-sensitive (Resources §III.A).
bool parseNumber(std::string_view v, double *out) {
    size_t i = 0;
    bool neg = false, digits = false, point = false;
    double value = 0, scale = 1;
    if (i < v.size() && v[i] == '-') {
        neg = true;
        ++i;
    }
    for (; i < v.size(); ++i) {
        unsigned char c = (unsigned char)v[i];
        if (isDigit(c)) {
            digits = true;
            if (!point) value = value * 10 + (c - '0');
            else {
                scale /= 10;
                value += (c - '0') * scale;
            }
        } else if (c == '.' && !point) point = true;
        else return false;
    }
    if (!digits) return false;
    if (out) *out = neg ? -value : value;
    return true;
}

bool parseInteger(std::string_view v, bool allowMinus) {
    if (allowMinus && !v.empty() && v[0] == '-') v.remove_prefix(1);
    return allDigits(v);
}

int twoDigits(std::string_view s, size_t at) { return (s[at] - '0') * 10 + (s[at + 1] - '0'); }

// Date (§III.A): YYYYMMDD, 1930 <= YYYY, valid month and day.
const char *dateProblem(std::string_view v) {
    if (v.size() != 8 || !allDigits(v)) return N_("a Date is 8 digits, YYYYMMDD");
    int y = twoDigits(v, 0) * 100 + twoDigits(v, 2), m = twoDigits(v, 4), d = twoDigits(v, 6);
    if (y < 1930) return N_("the year must be 1930 or later");
    if (m < 1 || m > 12) return N_("the month must be 01-12");
    static const int kDays[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    bool leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    int dim = kDays[m - 1] + (m == 2 && leap ? 1 : 0);
    if (d < 1 || d > dim) return N_("the day is not in that month");
    return nullptr;
}

// YYYYMMDD -> YYYY-MM-DD, for messages.
std::string dashedDate(std::string_view d) {
    return d.size() == 8 ? std::string(d.substr(0, 4)) + "-" + std::string(d.substr(4, 2)) + "-" + std::string(d.substr(6, 2))
                         : std::string(d);
}

// The QSO dates an enumeration value is valid for, in words: "before 2012-09-01".
std::string validityText(const EnumValue &x) {
    std::string out;
    if (x.from) out = trf("from {date}", {{"date", dashedDate(x.from)}});
    if (x.before) out += (out.empty() ? "" : " " + tr("and") + " ") + trf("before {date}", {{"date", dashedDate(x.before)}});
    return out;
}

// Time (§III.A): HHMM or HHMMSS.
const char *timeProblem(std::string_view v) {
    if ((v.size() != 4 && v.size() != 6) || !allDigits(v)) return N_("a Time is HHMM or HHMMSS");
    if (twoDigits(v, 0) > 23) return N_("the hour must be 00-23");
    if (twoDigits(v, 2) > 59) return N_("the minutes must be 00-59");
    if (v.size() == 6 && twoDigits(v, 4) > 59) return N_("the seconds must be 00-59");
    return nullptr;
}

// GridSquare (§III.A): 2, 4, 6 or 8 character Maidenhead locator, case-insensitive.
bool isGridSquare(std::string_view v) {
    if (v.size() != 2 && v.size() != 4 && v.size() != 6 && v.size() != 8) return false;
    for (size_t i = 0; i < v.size(); ++i) {
        unsigned char c = up((unsigned char)v[i]);
        switch (i) {
            case 0: case 1: if (c < 'A' || c > 'R') return false; break;
            case 4: case 5: if (c < 'A' || c > 'X') return false; break;
            default: if (!isDigit(c)) return false; break;
        }
    }
    return true;
}

// GridSquareExt (§III.A): characters 9-10 (A-X) and optionally 11-12 (digits).
bool isGridSquareExt(std::string_view v) {
    if (v.size() != 2 && v.size() != 4) return false;
    for (size_t i = 0; i < 2; ++i) {
        unsigned char c = up((unsigned char)v[i]);
        if (c < 'A' || c > 'X') return false;
    }
    return v.size() == 2 || (isDigit((unsigned char)v[2]) && isDigit((unsigned char)v[3]));
}

// Location (§III.A): XDDD MM.MMM, X in {E,W,N,S}, 0 <= DDD <= 180, 00.000 <= MM.MMM <= 59.999.
const char *locationProblem(std::string_view v) {
    if (v.size() != 11) return N_("a Location is 11 characters, XDDD MM.MMM");
    unsigned char x = up((unsigned char)v[0]);
    if (x != 'N' && x != 'S' && x != 'E' && x != 'W') return N_("it must start with N, S, E or W");
    if (!isDigit(v[1]) || !isDigit(v[2]) || !isDigit(v[3]) || v[4] != ' ' || !isDigit(v[5]) || !isDigit(v[6]) ||
        v[7] != '.' || !isDigit(v[8]) || !isDigit(v[9]) || !isDigit(v[10]))
        return N_("the form is XDDD MM.MMM");
    int deg = (v[1] - '0') * 100 + twoDigits(v, 2);
    if (deg > 180) return N_("degrees must be 000-180");
    if (twoDigits(v, 5) > 59) return N_("minutes must be below 60");
    bool minutes = twoDigits(v, 5) > 0 || v.substr(8) != "000";
    if ((x == 'N' || x == 'S') && (deg > 90 || (deg == 90 && minutes))) return N_("a latitude cannot exceed 90 degrees");
    if (deg == 180 && minutes) return N_("a longitude cannot exceed 180 degrees");
    return nullptr;
}

// A Maidenhead locator of 4 or 6 characters as (east, north) steps of its own size.
std::pair<long, long> gridCell(std::string_view g) {
    long x = (up(g[0]) - 'A') * 10 + (g[2] - '0'), y = (up(g[1]) - 'A') * 10 + (g[3] - '0');
    if (g.size() == 6) x = x * 24 + (up(g[4]) - 'A'), y = y * 24 + (up(g[5]) - 'A');
    return {x, y};
}

// VUCC_GRIDS (§III.A.1): two adjacent locators side by side, or four in a square.
bool vuccAdjacent(const std::vector<std::string_view> &grids) {
    const long width = grids[0].size() == 6 ? 180 * 24 : 180;  // longitude steps around the world
    std::set<std::pair<long, long>> cells;
    std::set<long> xs, ys;
    for (std::string_view g : grids) {
        auto c = gridCell(g);
        cells.insert(c), xs.insert(c.first), ys.insert(c.second);
    }
    auto next = [&](long a, long b) { return (b - a + width) % width == 1 || (a - b + width) % width == 1; };
    auto nextY = [](long a, long b) { return a - b == 1 || b - a == 1; };
    if (cells.size() != grids.size() || xs.size() > 2 || ys.size() > 2) return false;
    if (xs.size() == 2 && !next(*xs.begin(), *xs.rbegin())) return false;
    if (ys.size() == 2 && !nextY(*ys.begin(), *ys.rbegin())) return false;
    return grids.size() == 2 ? xs.size() + ys.size() == 3 : xs.size() == 2 && ys.size() == 2;
}

// IOTARefNo (§III.A): CC-XXX, CC a Continent, 001 <= XXX <= 999.
bool isIota(std::string_view v) {
    if (v.size() != 6 || v[2] != '-' || !allDigits(v.substr(3))) return false;
    const EnumDef *cont = findEnum("Continent");
    if (cont && !findEnumValue(*cont, v.substr(0, 2))) return false;
    return v.substr(3) != "000";
}

// POTARef (§III.A): xxxx-nnnnn[@yyyyyy], 6-17 characters.
bool isPotaRef(std::string_view v) {
    if (v.size() < 6 || v.size() > 17) return false;
    size_t dash = v.find('-');
    if (dash == npos || dash < 1 || dash > 4) return false;
    for (size_t i = 0; i < dash; ++i)
        if (!isAlnum((unsigned char)v[i])) return false;
    std::string_view rest = v.substr(dash + 1);
    size_t at = rest.find('@');
    std::string_view number = rest.substr(0, at);
    if ((number.size() != 4 && number.size() != 5) || !allDigits(number)) return false;
    if (at == npos) return true;
    std::string_view loc = rest.substr(at + 1);
    if (loc.size() < 4 || loc.size() > 6) return false;
    for (unsigned char c : loc)
        if (!isAlnum(c) && c != '-') return false;
    return true;
}

// WWFFRef (§III.A): xxFF-nnnn, 8-11 characters, xx 1-4 characters.
bool isWwffRef(std::string_view v) {
    if (v.size() < 8 || v.size() > 11) return false;
    size_t ff = v.size() - 7;  // "FF-nnnn" is the last 7 characters
    if (ff < 1 || ff > 4) return false;
    for (size_t i = 0; i < ff; ++i)
        if (!isAlnum((unsigned char)v[i])) return false;
    return up(v[ff]) == 'F' && up(v[ff + 1]) == 'F' && v[ff + 2] == '-' && allDigits(v.substr(ff + 3));
}

// SOTARef (§III.A): association, '/', region-number, e.g. W2/WE-003, G/LD-003.
// The spec's wording is loose, so a mismatch is only a warning. The published
// schemas pin the parts down: 1 to 8 letters or digits, two letters, three digits
// but not 000 (adx318.xsd, SOTARef).
bool isSotaRef(std::string_view v) {
    size_t slash = v.find('/');
    if (slash == npos || slash == 0 || slash > 8 || v.size() != slash + 7) return false;
    for (size_t i = 0; i < slash; ++i)
        if (!isAlnum((unsigned char)v[i])) return false;
    std::string_view rest = v.substr(slash + 1);  // XX-nnn
    if (!isAlpha((unsigned char)rest[0]) || !isAlpha((unsigned char)rest[1]) || rest[2] != '-' || !allDigits(rest.substr(3))) return false;
    return rest.substr(3) != "000";
}

// MARK: - Reading a data specifier

// Strictly (§IV.A.1), <F:L:T> is followed by exactly L units of data, and any text between specifiers is ignored (§IV.A.6).
// A wrong L therefore never "fails" for an importer: it silently truncates the value, or swallows the next specifier. To
// report what the user meant, each specifier is checked against the next well-formed tag:
//
//   consistent  the declared data ends at or before the next tag and only whitespace separates them, or it deliberately
//               contains tag-like text and whitespace follows its end;
//   too short   non-whitespace text sits between the declared end and the next tag;
//   too long    the declared data runs into the next tag (or past the end).
//
// For an inconsistent length the intended value is the text up to the next tag, minus trailing whitespace; validation
// continues on that value, and a LengthFix sets L to its length.

enum class TagKind { Field, EOH, EOR };

struct Tag {
    size_t lt = 0, gt = 0;      // '<' and '>'
    size_t nameB = 0, nameE = 0;
    size_t lenB = 0, lenE = 0;  // length digits
    size_t typePos = npos;      // type indicator letter
    TagKind kind = TagKind::Field;
    uint64_t length = 0;
    bool overflow = false;      // more digits than we accept
};

struct Spec {
    Tag tag;
    std::string name;            // upper case
    size_t valueB = 0, valueE = 0;
    size_t cleanE = 0;           // valueE without a trailing CR/LF
    bool lengthOk = true;
};

struct UserDef {
    DataType type = DataType::String;
    std::vector<std::string> values;  // enumeration, if given
    bool hasRange = false;
    double lo = 0, hi = 0;
};

class Linter {
public:
    Linter(std::string_view text, const LintOptions &opt) : t_(text), n_(text.size()), opt_(opt) {}
    LintResult run();
    bool noteVersion = false;  // the file's own version was asked for, and it names none this build knows

private:
    using Fields = std::map<std::string, const Spec *, std::less<>>;

    std::string_view t_;
    size_t n_;
    LintOptions opt_;
    LintResult r_;

    bool startsWithLt_ = false;
    bool sawTag_ = false;
    bool sawEOH_ = false;
    size_t eohB_ = 0, eohE_ = 0;               // the first <EOH>
    size_t dependsCount_[4] = {};              // records with STATE, CNTY, MY_STATE, MY_CNTY but no (MY_)DXCC
    size_t dependsDiag_[4] = {npos, npos, npos, npos};
    bool sawRecord_ = false;
    size_t firstTag_ = 0;
    std::vector<Spec> cur_;                    // specifiers since the last <EOH>/<EOR>
    size_t groupFirstField_ = 0;               // model index of cur_[0]
    std::map<std::string, UserDef> userDefs_;  // by upper-case field name
    std::map<std::string, char> appTypes_;     // APP_ field -> indicator of first occurrence
    size_t lastDiag_ = npos;                   // index of the diagnostic just stored, npos when not stored
    std::map<std::string, size_t> stations_;   // STATION_CALLSIGN values, for the pota-station fix
    std::vector<size_t> potaStation_;          // pota-station diagnostics awaiting that fix
    // Characters mode: code points before each kCpBlock-byte block, built on first use.
    static constexpr size_t kCpBlock = 256;
    mutable std::vector<uint64_t> cpBlocks_;

    // Every finding names its rule, a code in the catalogue (adif_rules.h); the field, when
    // it is about one, comes from diagTag and diagValue.
    void diag(Severity s, size_t b, size_t e, std::string msg, bool structural, const char *code);
    bool stored() const { return lastDiag_ != npos; }  // the diagnostic just made was kept
    // Give the diagnostic just made its code, field and repair (no-op when it was not stored).
    void annotate(const char *code, std::string field, std::vector<FieldFix> fixes = {}, std::string label = {}) {
        if (lastDiag_ == npos) return;
        Diagnostic &d = r_.diagnostics[lastDiag_];
        d.code = code;
        d.field = std::move(field);
        d.fixes = std::move(fixes);
        d.fixLabel = std::move(label);
    }
    static FieldFix setTo(std::string field, std::string value) {
        return FieldFix{FixKind::SetValue, std::move(field), std::move(value), kNoPos};
    }
    void diagTag(Severity s, const Spec &sp, std::string msg, const char *code) {
        diag(s, sp.tag.lt, sp.tag.gt + 1, std::move(msg), false, code);
        if (stored()) r_.diagnostics[lastDiag_].field = sp.name;
    }
    void diagValue(Severity s, const Spec &sp, size_t valueEnd, std::string msg, const char *code) {
        if (valueEnd > sp.valueB) {
            diag(s, sp.valueB, valueEnd, std::move(msg), false, code);
            if (stored()) r_.diagnostics[lastDiag_].field = sp.name;
        } else {
            diagTag(s, sp, std::move(msg), code);
        }
    }

    std::string_view view(size_t b, size_t e) const { return t_.substr(b, e - b); }
    bool allWs(size_t b, size_t e) const;
    size_t trimEnd(size_t b, size_t e) const;
    size_t advance(size_t from, uint64_t units, LengthUnit unit) const;
    size_t advanceChars(size_t from, uint64_t units) const;
    bool consistentAt(size_t dataB, uint64_t len, LengthUnit unit, size_t next) const;
    bool parseTag(size_t lt, Tag &tag, std::string *why) const;
    size_t findNextTag(size_t from) const;
    std::string unitCount(size_t count) const;  // "4 bytes", or characters

    void ignored(size_t b, size_t e);
    bool strayTagGap(size_t b, size_t e) const;
    void closeGroup(bool header, const Tag *marker);
    size_t readField(const Tag &tag);
    void endHeader(const Tag &tag);
    void endRecord(const Tag &tag);
    void endOfFile();

    Fields index(const std::vector<Spec> &group, const char *where);
    std::string_view value(const Fields &f, const char *name) const;
    void validateHeader(const std::vector<Spec> &group);
    void defineUserField(const Spec &sp);
    void validateRecord(const std::vector<Spec> &group, const Tag *eor);
    void validateField(const Spec &sp, const Fields &f, bool inHeader);
    DataType appFieldType(const Spec &sp);
    void checkIndicator(const Spec &sp, DataType expected);
    void checkValue(const Spec &sp, DataType type, std::string_view v, size_t vEnd, const FieldDef *fd,
                    const UserDef *ud, const Fields &f);
    void checkChars(const Spec &sp, std::string_view v, size_t vEnd, bool multiline);
    void checkEnumeration(const Spec &sp, std::string_view v, size_t vEnd, const FieldDef &fd, bool strict,
                          const Fields &f);
    void checkSubdivisionAlt(const Spec &sp, std::string_view v, size_t vEnd, const Fields &f);
    void checkRelations(const Fields &f, const std::vector<Spec> &group, const Tag *eor);
    void checkFreqInBand(const Fields &f, const char *freqName, const char *bandName);
    void checkPractice(const std::vector<Spec> &group, const Fields &f, const Tag *eor);
};

void Linter::diag(Severity s, size_t b, size_t e, std::string msg, bool structural, const char *code) {
    if (n_ == 0) return;
    if (b >= n_) b = n_ - 1;
    if (e > n_) e = n_;
    if (e <= b) e = b + 1;
    switch (s) {
        case Severity::Error: ++r_.errors; break;
        case Severity::Warning: ++r_.warnings; break;
        case Severity::Info: ++r_.infos; break;
    }
    if (structural && s == Severity::Error) ++r_.structuralErrors;
    lastDiag_ = npos;
    if (r_.diagnostics.size() >= opt_.maxDiagnostics) {
        r_.truncated = true;
        return;
    }
    Diagnostic d;
    d.start = b, d.end = e, d.severity = s, d.structural = structural, d.message = std::move(msg), d.code = code;
    r_.diagnostics.push_back(std::move(d));
    lastDiag_ = r_.diagnostics.size() - 1;
}

bool Linter::allWs(size_t b, size_t e) const {
    for (size_t i = b; i < e; ++i)
        if (!isWs((unsigned char)t_[i])) return false;
    return true;
}

size_t Linter::trimEnd(size_t b, size_t e) const {
    while (e > b && isWs((unsigned char)t_[e - 1])) --e;
    return e;
}

// Position after `units` units of data starting at `from`, or npos past the end.
size_t Linter::advance(size_t from, uint64_t units, LengthUnit unit) const {
    if (units > n_ - from) return npos;  // every unit is at least one byte
    if (unit == LengthUnit::Bytes || !opt_.utf8) return from + (size_t)units;
    return advanceChars(from, units);
}

// A character is counted at each byte that is not a UTF-8 continuation byte
// (so malformed sequences still advance). A block index keeps each lookup at
// O(log n + kCpBlock) instead of walking the data, which matters when a file
// is full of wrong, large lengths.
size_t Linter::advanceChars(size_t from, uint64_t units) const {
    if (units == 0) return from;
    if (cpBlocks_.empty()) {
        cpBlocks_.reserve(n_ / kCpBlock + 2);
        uint64_t c = 0;
        for (size_t i = 0; i < n_; ++i) {
            if (i % kCpBlock == 0) cpBlocks_.push_back(c);
            c += !isUtf8Continuation((unsigned char)t_[i]);
        }
        cpBlocks_.push_back(c);  // sentinel: total, for the block starting at n_ (rounded up)
    }
    size_t blockStart = from - from % kCpBlock;
    uint64_t before = cpBlocks_[from / kCpBlock];
    for (size_t i = blockStart; i < from; ++i) before += !isUtf8Continuation((unsigned char)t_[i]);
    uint64_t target = before + units;  // the end is the start of character number `target`
    if (target > cpBlocks_.back()) return npos;
    if (target == cpBlocks_.back()) return n_;
    size_t k = (size_t)(std::upper_bound(cpBlocks_.begin(), cpBlocks_.end() - 1, target) - cpBlocks_.begin()) - 1;
    uint64_t c = cpBlocks_[k];
    for (size_t i = k * kCpBlock; i < n_; ++i) {
        if (isUtf8Continuation((unsigned char)t_[i])) continue;
        if (c == target) return i;
        ++c;
    }
    return n_;
}

// Would a length of `len` units be consistent ("Reading a data specifier", above)?
bool Linter::consistentAt(size_t dataB, uint64_t len, LengthUnit unit, size_t next) const {
    size_t end = advance(dataB, len, unit);
    if (end == npos) return false;
    if (end <= next) return allWs(end, next);
    return allWs(end, findNextTag(end));
}

// Parse the tag starting at '<' (lt). Returns false for text that is not a
// well-formed <F:L[:T]>, <EOH> or <EOR>; `why` (optional) says what is wrong.
bool Linter::parseTag(size_t lt, Tag &tag, std::string *why) const {
    tag = Tag{};
    tag.lt = tag.gt = lt;
    size_t limit = std::min(n_, lt + kMaxTagScan);
    size_t gt = npos;
    for (size_t i = lt + 1; i < limit; ++i) {
        unsigned char c = (unsigned char)t_[i];
        if (c == '>') {
            gt = i;
            break;
        }
        if (c == '<' || c == '\r' || c == '\n') break;
    }
    if (gt == npos) {
        if (why) *why = N_("it is not closed by '>'");
        return false;
    }
    tag.gt = gt;
    std::string_view inner = view(lt + 1, gt);
    size_t c1 = inner.find(':');
    std::string_view name = inner.substr(0, c1);
    tag.nameB = lt + 1;
    tag.nameE = tag.nameB + name.size();
    if (equalsNoCase(name, "EOH") || equalsNoCase(name, "EOR")) {
        tag.kind = equalsNoCase(name, "EOH") ? TagKind::EOH : TagKind::EOR;
        if (c1 == npos) return true;
        if (why) *why = N_("<EOH> and <EOR> take no length");
        return false;
    }
    if (c1 == npos) {
        if (why) *why = inner.empty() ? N_("it is empty") : N_("it has no data length (expected <NAME:LENGTH>)");
        return false;
    }
    if (name.empty()) {
        if (why) *why = N_("it has no field name");
        return false;
    }
    for (unsigned char c : name) {
        if (c < 32 || c == 127 || c == ',' || c == '{' || c == '}') {
            if (why) *why = N_("the field name contains a character that is not allowed");
            return false;
        }
    }
    if (name.front() == ' ' || name.back() == ' ') {
        if (why) *why = N_("the field name begins or ends with a space");
        return false;
    }
    size_t c2 = inner.find(':', c1 + 1);
    std::string_view len = inner.substr(c1 + 1, c2 == npos ? npos : c2 - c1 - 1);
    tag.lenB = tag.nameE + 1;
    tag.lenE = tag.lenB + len.size();
    if (!allDigits(len)) {
        if (why) *why = len.empty() ? N_("it has no data length") : N_("the data length must be an unsigned whole number");
        return false;
    }
    if (len.size() > kMaxLengthDigits) {
        tag.overflow = true;
    } else {
        for (unsigned char c : len) tag.length = tag.length * 10 + (c - '0');
    }
    if (c2 != npos) {
        std::string_view type = inner.substr(c2 + 1);
        if (type.size() != 1 || !isAlpha((unsigned char)type[0])) {
            if (why) *why = N_("the data type indicator must be a single letter");
            return false;
        }
        tag.typePos = tag.lenE + 1;
    }
    tag.kind = TagKind::Field;
    return true;
}

size_t Linter::findNextTag(size_t from) const {
    Tag tag;
    while (from < n_) {
        const void *hit = memchr(t_.data() + from, '<', n_ - from);
        if (!hit) return n_;
        size_t lt = (size_t)((const char *)hit - t_.data());
        if (parseTag(lt, tag, nullptr)) return lt;
        from = lt + 1;
    }
    return n_;
}

std::string Linter::unitCount(size_t count) const {
    bool chars = opt_.lengthUnit == LengthUnit::Characters && opt_.utf8;
    return chars ? trp("{n} character", "{n} characters", (long long)count, {{"n", std::to_string(count)}})
                 : trp("{n} byte", "{n} bytes", (long long)count, {{"n", std::to_string(count)}});
}

// MARK: - The file's structure

LintResult Linter::run() {
    if (n_ >= 3 && (unsigned char)t_[0] == 0xEF && (unsigned char)t_[1] == 0xBB && (unsigned char)t_[2] == 0xBF)
        diag(Severity::Warning, 0, 3,
             tr("UTF-8 byte-order mark at the start of the file. ADI files are ASCII (§III.A); some importers reject it."), false, "bom");
    if (n_ >= 3 && (unsigned char)t_[0] == 0xEF && (unsigned char)t_[1] == 0xBB && (unsigned char)t_[2] == 0xBF)
        annotate("bom", "", {FieldFix{FixKind::DeleteText, "", "", kNoPos}}, tr("remove the byte-order mark"));
    startsWithLt_ = n_ > 0 && t_[0] == '<';
    r_.model.hasBom = n_ >= 3 && (unsigned char)t_[0] == 0xEF && (unsigned char)t_[1] == 0xBB &&
                      (unsigned char)t_[2] == 0xBF;

    size_t pos = 0;
    size_t textStart = 0;  // end of the last specifier or marker: text from here on is outside them
    while (pos < n_) {
        const void *hit = memchr(t_.data() + pos, '<', n_ - pos);
        if (!hit) break;
        size_t lt = (size_t)((const char *)hit - t_.data());

        Tag tag;
        std::string why;
        if (!parseTag(lt, tag, &why)) {
            if (r_.diagnostics.size() >= opt_.maxDiagnostics) {  // only counting now: skip the message
                diag(Severity::Warning, lt, lt + 1, std::string(), false, "tag-syntax");
                pos = lt + 1;
                continue;
            }
            // Errors for things meant as specifiers; warnings for stray '<' in text.
            size_t innerEnd = tag.gt;
            if (tag.gt == lt) {  // unclosed: look as far as the scan did
                innerEnd = lt + 1;
                while (innerEnd < std::min(n_, lt + kMaxTagScan) && t_[innerEnd] != '<' && t_[innerEnd] != '\r' &&
                       t_[innerEnd] != '\n')
                    ++innerEnd;
            }
            std::string_view inner = view(lt + 1, innerEnd);
            bool meant = inner.find(':') != npos || findField(inner) != nullptr || tag.kind != TagKind::Field;
            size_t end = tag.gt > lt ? tag.gt + 1 : lt + 1;
            diag(meant ? Severity::Error : Severity::Warning, lt, end,
                 trf("'{text}' is not a valid data specifier: {why}.", {{"text", snippet(view(lt, end))}, {"why", tr(why)}}), meant, "tag-syntax");
            pos = lt + 1;
            continue;
        }
        ignored(textStart, lt);
        if (!sawTag_) {
            sawTag_ = true;
            firstTag_ = lt;
            r_.model.firstTag = lt;
        }
        if (tag.kind == TagKind::EOH) {
            endHeader(tag);
            pos = tag.gt + 1;
        } else if (tag.kind == TagKind::EOR) {
            endRecord(tag);
            pos = tag.gt + 1;
        } else {
            pos = readField(tag);
        }
        textStart = pos;
    }
    ignored(textStart, n_);
    bool openRecord = !cur_.empty();
    endOfFile();
    if (noteVersion)
        diag(Severity::Info, sawEOH_ ? eohB_ : 0, sawEOH_ ? eohE_ : 1,
             trf("The file declares no ADIF version this build knows, so these checks follow ADIF {spec}.", {{"spec", specVersion()}}), false,
             "version-missing");
    if (r_.records == 0 && sawEOH_ && !openRecord) {
        diag(Severity::Info, eohB_, eohE_, tr("The file has a header but no records yet; an ADI file holds one or more (§IV.A.2)."), false,
             "no-records");
        annotate("no-records", "");
    }
    static const char *const kDependsText[][2] = {{"STATE", "DXCC"}, {"CNTY", "DXCC"}, {"MY_STATE", "MY_DXCC"}, {"MY_CNTY", "MY_DXCC"}};
    for (size_t i = 0; i < 4; ++i) {
        if (dependsDiag_[i] == npos) continue;
        const char *dep = kDependsText[i][0], *on = kDependsText[i][1];
        size_t n = dependsCount_[i];
        r_.diagnostics[dependsDiag_[i]].message =
            n == 1
                ? trf("{field} depends on {on}, which this record lacks; ADIF exports {on} with it (§I.E), and without it {field} cannot be checked.",
                      {{"field", dep}, {"on", on}})
                : trp("{field} depends on {on}, which {n} record lacks, this one first; ADIF exports {on} with it (§I.E), and without it {field} "
                      "cannot be checked.",
                      "{field} depends on {on}, which {n} records lack, this one first; ADIF exports {on} with it (§I.E), and without it {field} "
                      "cannot be checked.",
                      (long long)n, {{"field", dep}, {"on", on}, {"n", std::to_string(n)}});
    }

    // pota-station: the log's usual STATION_CALLSIGN is the repair, when it has one.
    std::string usual;
    size_t most = 0;
    for (const auto &[call, n] : stations_)
        if (n > most) most = n, usual = call;
    if (!usual.empty())
        for (size_t i : potaStation_) {
            r_.diagnostics[i].fixes = {setTo("STATION_CALLSIGN", usual)};
            r_.diagnostics[i].fixLabel = "STATION_CALLSIGN " + usual;
        }

    std::stable_sort(r_.diagnostics.begin(), r_.diagnostics.end(), [](const Diagnostic &a, const Diagnostic &b) {
        if (a.start != b.start) return a.start < b.start;
        return a.severity > b.severity;
    });
    std::sort(r_.fixes.begin(), r_.fixes.end(),
              [](const LengthFix &a, const LengthFix &b) { return a.start < b.start; });
    return std::move(r_);
}

// Text between specifiers. A header may hold arbitrary text (§IV.A.3) and text
// between records is explicitly allowed and ignored (§IV.A.6), so it is only
// flagged when it contains what looks like a data specifier missing its '<'
// (e.g. "CALL:4>WF1B"): that data is silently lost on import.
void Linter::ignored(size_t b, size_t e) {
    if (b >= e) return;
    if (!sawTag_ && b == 0 && r_.model.hasBom) b = 3;
    size_t s = b;
    while (s < e && isWs((unsigned char)t_[s])) ++s;
    size_t se = trimEnd(s, e);
    if (opt_.buildModel && s < se) {
        if (!sawTag_) {
            r_.model.headerTextB = s;
            r_.model.headerTextE = se;
        } else {
            r_.model.otherText.emplace_back(s, se);
        }
    }
    if (!sawTag_) return;
    if (!sawEOH_ && !sawRecord_ && !startsWithLt_) return;  // still inside a possible header
    for (size_t gt = b; gt < e; ++gt) {
        if (t_[gt] != '>') continue;
        // Walk back over [:letter] digits ':' name.
        size_t i = gt;
        if (i >= b + 2 && isAlpha((unsigned char)t_[i - 1]) && t_[i - 2] == ':') i -= 2;
        size_t digitsEnd = i;
        while (i > b && isDigit((unsigned char)t_[i - 1])) --i;
        if (i == digitsEnd || i == b || t_[i - 1] != ':') continue;
        size_t nameEnd = --i;
        while (i > b && (isAlnum((unsigned char)t_[i - 1]) || t_[i - 1] == '_')) --i;
        if (i == nameEnd) continue;
        diag(Severity::Warning, i, gt + 1,
             trf("'{text}' looks like a data specifier without its '<', so importers ignore it and its data (§IV.A.6).",
                 {{"text", snippet(view(i, gt + 1))}}), false, "missing-lt");
        return;
    }
}

// Non-blank text after the declared data that starts with '<' is a malformed
// tag (reported separately), not data the length forgot: "<CALL:4>WF1B <grin>".
bool Linter::strayTagGap(size_t b, size_t e) const {
    while (b < e && isWs((unsigned char)t_[b])) ++b;
    return b < e && t_[b] == '<';
}

void Linter::closeGroup(bool header, const Tag *marker) {
    if (opt_.buildModel) {
        ModelGroup g;
        g.header = header;
        g.firstField = groupFirstField_;
        g.fieldCount = r_.model.fields.size() - groupFirstField_;
        if (marker) {
            g.markerB = marker->lt;
            g.markerE = marker->gt + 1;
        }
        r_.model.groups.push_back(g);
        groupFirstField_ = r_.model.fields.size();
    }
    cur_.clear();
}

size_t Linter::readField(const Tag &tag) {
    Spec sp;
    sp.tag = tag;
    sp.name = upper(view(tag.nameB, tag.nameE));
    const size_t dataB = tag.gt + 1;
    const size_t declaredEnd = tag.overflow ? npos : advance(dataB, tag.length, opt_.lengthUnit);
    const size_t next = findNextTag(dataB);
    std::string_view digits = view(tag.lenB, tag.lenE);

    bool ok;
    bool swallows = false;
    if (declaredEnd != npos && declaredEnd <= next) {
        ok = allWs(declaredEnd, next) || strayTagGap(declaredEnd, next);
    } else {
        ok = declaredEnd != npos && allWs(declaredEnd, findNextTag(declaredEnd));
        swallows = ok;  // consistent, but the data contains a well-formed tag
    }

    size_t resume;
    if (ok) {
        sp.valueB = dataB;
        sp.valueE = declaredEnd;
        resume = declaredEnd;
        if (digits.size() > 1 && digits[0] == '0') {
            diag(Severity::Warning, tag.lenB, tag.lenE,
                 tr("Leading zeros in a data length are import-only (Resources §III.B); exporters must not write them."), false, "length-zeros");
            annotate("length-zeros", upper(view(tag.nameB, tag.nameE)), {}, tr("Fix Field Lengths"));
            r_.fixes.push_back(LengthFix{tag.lenB, tag.lenE, std::to_string(tag.length)});
        }
        if (swallows) {
            Tag inner;
            parseTag(next, inner, nullptr);
            diag(Severity::Warning, dataB, declaredEnd,
                 trf("The data contains '{text}', which looks like a data specifier. If this length is too long, that field is lost.",
                     {{"text", snippet(view(next, inner.gt + 1))}}), false, "length-swallows");
        }
    } else {
        sp.lengthOk = false;
        sp.valueB = dataB;
        sp.valueE = trimEnd(dataB, next);
        resume = next;
        std::string_view intended = view(sp.valueB, sp.valueE);
        size_t want = measureLength(intended, opt_.lengthUnit, opt_.utf8);
        std::string msg = trf("Length {length} does not match the data '{data}' ({count}).",
                              {{"length", std::string(digits)}, {"data", snippet(intended)}, {"count", unitCount(want)}});
        if (declaredEnd == npos) {
            msg += " " + tr("It runs past the end of the file.");
        } else if (declaredEnd <= next) {
            msg += " " + trf("Importers read only '{text}'.", {{"text", snippet(view(dataB, declaredEnd))}});
        } else {
            msg += " " + trf("Importers also read '{text}', swallowing what follows.", {{"text", snippet(view(next, declaredEnd))}});
        }
        bool nonAscii = false;
        for (unsigned char c : intended) nonAscii |= c >= 0x80;
        if (nonAscii && opt_.utf8 && !tag.overflow) {
            LengthUnit other = opt_.lengthUnit == LengthUnit::Bytes ? LengthUnit::Characters : LengthUnit::Bytes;
            if (consistentAt(dataB, tag.length, other, next))
                msg += " " + (other == LengthUnit::Characters ? tr("(It would match if lengths counted characters instead of bytes.)")
                                                              : tr("(It would match if lengths counted bytes instead of characters.)"));
        }
        msg += " " + tr("Fix Field Lengths corrects it.");
        diag(Severity::Error, tag.lt, tag.gt + 1, std::move(msg), true, "length");
        annotate("length", upper(view(tag.nameB, tag.nameE)), {}, tr("Fix Field Lengths"));
        r_.fixes.push_back(LengthFix{tag.lenB, tag.lenE, std::to_string(want)});
    }
    sp.cleanE = sp.valueE;
    while (sp.cleanE > sp.valueB && (t_[sp.cleanE - 1] == '\r' || t_[sp.cleanE - 1] == '\n')) --sp.cleanE;
    if (opt_.buildModel) {
        ModelField mf;
        mf.tagB = tag.lt;
        mf.nameE = tag.nameE;
        mf.lenB = tag.lenB;
        mf.lenE = tag.lenE;
        mf.typePos = tag.typePos == npos ? kNoPos : tag.typePos;
        mf.gt = tag.gt;
        mf.valueE = sp.valueE;
        mf.lengthOk = sp.lengthOk;
        r_.model.fields.push_back(mf);
    }
    cur_.push_back(std::move(sp));
    return resume;
}

void Linter::endHeader(const Tag &tag) {
    if (sawEOH_) {
        diag(Severity::Error, tag.lt, tag.gt + 1, tr("Second <EOH>: a file has only one header (§IV.A.2)."), true, "eoh-twice");
    } else if (sawRecord_) {
        diag(Severity::Error, tag.lt, tag.gt + 1, tr("<EOH> after records: the header must come first (§IV.A.2)."), true, "eoh-late");
    } else if (startsWithLt_) {
        diag(Severity::Warning, 0, 1,
             tr("The file starts with '<', which means it has no header (§IV.A.3), yet <EOH> follows. "
                "Put a line of text before the first '<' so importers read these fields as the header."), false, "eoh-no-header");
    }
    validateHeader(cur_);
    closeGroup(true, &tag);
    if (!sawEOH_) eohB_ = tag.lt, eohE_ = tag.gt + 1;
    sawEOH_ = true;
    r_.hasHeader = true;
}

void Linter::endRecord(const Tag &tag) {
    if (cur_.empty()) {
        diag(Severity::Warning, tag.lt, tag.gt + 1, tr("Empty record: <EOR> with no fields before it."), false, "empty-record");
    } else {
        if (!sawEOH_ && !sawRecord_ && !startsWithLt_) {
            if (allWs(0, firstTag_) || (firstTag_ == 3 && n_ >= 3 && (unsigned char)t_[0] == 0xEF))
                diag(Severity::Info, firstTag_, firstTag_ + 1,
                     tr("The file does not start with '<', so strictly it begins with a header, but no <EOH> "
                        "ends it (§IV.A.3). Remove the leading whitespace or add <EOH>."), false, "eoh-missing");
            else
                diag(Severity::Warning, 0, trimEnd(0, firstTag_),
                     tr("Text before the first '<' begins a header (§IV.A.3), but no <EOH> ends it before the "
                        "first record. Add <EOH> after the header."), false, "eoh-missing");
        }
        validateRecord(cur_, &tag);
        ++r_.records;
    }
    sawRecord_ = true;
    closeGroup(false, &tag);
}

void Linter::endOfFile() {
    if (cur_.empty()) return;
    bool allHeaderFields = true;
    for (const Spec &sp : cur_) {
        const FieldDef *fd = findField(sp.name);
        bool userdef = startsWithNoCase(sp.name, "USERDEF");
        if (!(fd && fd->header) && !userdef) allHeaderFields = false;
    }
    const Spec &last = cur_.back();
    if (!sawEOH_ && !sawRecord_ && allHeaderFields) {
        diag(Severity::Error, last.tag.lt, last.tag.gt + 1, tr("The header is not ended by <EOH> (§IV.A.3)."), true, "eoh-missing");
        validateHeader(cur_);
        closeGroup(true, nullptr);
    } else {
        diag(Severity::Error, last.tag.lt, last.tag.gt + 1,
             tr("The last record is not ended by <EOR>, so importers may drop it (§IV.A.6)."), false, "no-eor");
        if (last.lengthOk)
            annotate("no-eor", "", {FieldFix{FixKind::InsertText, "", " <EOR>", last.cleanE}}, tr("add <EOR>"));
        validateRecord(cur_, nullptr);
        closeGroup(false, nullptr);
    }
}

// MARK: - Fields, the header and records

Linter::Fields Linter::index(const std::vector<Spec> &group, const char *where) {
    Fields f;
    for (const Spec &sp : group) {
        auto [it, added] = f.emplace(sp.name, &sp);
        if (added) continue;
        diagTag(Severity::Error, sp,
                std::strcmp(where, "header") == 0 ? trf("{field} appears more than once in this header (§III.C.1.a).", {{"field", sp.name}})
                                                  : trf("{field} appears more than once in this record (§III.C.1.b).",
                                                        {{"field", sp.name}}), "dup-field");
        if (!stored()) continue;
        // The same value twice, or one copy empty (a tool added the field instead of filling
        // <STATE:0>): keeping the value and removing a copy loses nothing.
        bool lengths = sp.lengthOk && it->second->lengthOk;
        std::string_view mine = view(sp.valueB, sp.cleanE), first = view(it->second->valueB, it->second->cleanE);
        if (lengths && (mine == first || mine.empty()))
            annotate("dup-field", sp.name, {FieldFix{FixKind::RemoveField, sp.name, "", kNoPos}},
                     mine.empty() && !first.empty() ? tr("remove this empty copy") : tr("remove this copy"));
        else if (lengths && first.empty())
            annotate("dup-field", sp.name, {setTo(sp.name, std::string(mine)), FieldFix{FixKind::RemoveField, sp.name, "", kNoPos}},
                     trf("{field} {value}, once", {{"field", sp.name}, {"value", std::string(mine)}}));
        else annotate("dup-field", sp.name);
    }
    return f;
}

std::string_view Linter::value(const Fields &f, const char *name) const {
    auto it = f.find(name);
    if (it == f.end()) return {};
    return view(it->second->valueB, it->second->cleanE);
}

void Linter::validateHeader(const std::vector<Spec> &group) {
    Fields f = index(group, "header");
    for (const Spec &sp : group) {
        if (startsWithNoCase(sp.name, "USERDEF") && allDigits(std::string_view(sp.name).substr(7))) {
            defineUserField(sp);
            continue;
        }
        const FieldDef *fd = findField(sp.name);
        if (!fd) {
            diagTag(Severity::Warning, sp, trf("Unknown header field {field}.", {{"field", sp.name}}), "unknown-field");
            continue;
        }
        if (!inSpecVersion(fd->versions)) {
            diagTag(Severity::Warning, sp,
                    trf("{field} is not an ADIF {spec} header field.",
                        {{"field", sp.name}, {"spec", specVersion()}}) + versionNote(fd->versions), "field-version");
            continue;
        }
        if (!fd->header) {
            diagTag(Severity::Warning, sp, trf("{field} is a QSO field, not a header field; importers may ignore it here.", {{"field", sp.name}}),
                    "field-place");
            continue;
        }
        validateField(sp, f, true);
    }
    std::string_view ver = value(f, "ADIF_VER");
    if (!ver.empty()) {
        auto parts = split(ver, '.');
        bool ok = parts.size() == 3 && allDigits(parts[0]) && parts[1].size() == 1 && allDigits(parts[1]) &&
                  parts[2].size() == 1 && allDigits(parts[2]);
        const Spec *sp = f.at("ADIF_VER");
        if (!ok)
            diagValue(Severity::Warning, *sp, sp->cleanE, tr("ADIF_VER should be X.Y.Z, e.g. 3.1.8."), "adif-ver");
        else if (compareNoCase(ver, specVersion()) > 0 && ver.size() == std::strlen(specVersion()))
            diagValue(Severity::Info, *sp, sp->cleanE,
                      trf("The file declares ADIF {version}; these checks follow ADIF {spec}.",
                          {{"version", std::string(ver)}, {"spec", specVersion()}}), "version-mismatch");
    }
    std::string_view ts = value(f, "CREATED_TIMESTAMP");
    if (!ts.empty()) {
        const Spec *sp = f.at("CREATED_TIMESTAMP");
        bool ok = ts.size() == 15 && ts[8] == ' ' && !dateProblem(ts.substr(0, 8)) && ts.substr(9).size() == 6 &&
                  !timeProblem(ts.substr(9));
        if (!ok)
            diagValue(Severity::Error, *sp, sp->cleanE,
                      tr("CREATED_TIMESTAMP must be 'YYYYMMDD HHMMSS' (15 characters, UTC)."), "created-timestamp");
    }
}

// <USERDEFn:L:T>FIELDNAME[,{A,B,C}|,{low:high}]  (§IV.A.5)
void Linter::defineUserField(const Spec &sp) {
    std::string_view n = std::string_view(sp.name).substr(7);
    if (n.find_first_not_of('0') == npos) {
        diagTag(Severity::Warning, sp, tr("In USERDEFn, n must be a positive integer (§IV.A.5)."), "userdef-id");
        annotate("userdef-id", sp.name);
    }
    UserDef ud;
    if (sp.tag.typePos == npos) {
        diagTag(Severity::Warning, sp, trf("{field} should give a data type indicator, e.g. <{field}:8:N> (§IV.A.5).", {{"field", sp.name}}),
                "userdef-type");
        annotate("userdef-type", sp.name);
    } else {
        char ind = t_[sp.tag.typePos];
        ud.type = typeFromIndicator(ind);
        if (ud.type == DataType::Unknown) {
            diagTag(Severity::Error, sp, trf("Unknown data type indicator '{indicator}'.", {{"indicator", std::string(1, ind)}}), "indicator");
            annotate("indicator", sp.name);
            ud.type = DataType::String;
        } else if (ud.type == DataType::IntlString || ud.type == DataType::IntlMultilineString) {
            diagTag(Severity::Info, sp,
                    trf("Type {type} cannot be used in ADI files (§IV.A.1), so this user field can only carry data in ADX.",
                        {{"type", typeName(ud.type)}}), "intl-adi");
            annotate("intl-adi", sp.name);
        }
    }
    std::string_view v = view(sp.valueB, sp.cleanE);
    size_t comma = v.find(',');
    std::string_view name = v.substr(0, comma);
    if (name.empty()) {
        diagValue(Severity::Error, sp, sp.cleanE, trf("{field} does not name a field.", {{"field", sp.name}}), "userdef-name");
        return;
    }
    if (const FieldDef *taken = findField(name); taken && inSpecVersion(taken->versions)) {
        diagValue(Severity::Error, sp, sp.cleanE, trf("'{name}' is an ADIF field name, so it cannot be a user-defined field (§IV.A.5).",
                                                      {{"name", std::string(name)}}), "userdef-name");
        return;
    }
    for (unsigned char c : name) {
        if (c == ':' || c == '<' || c == '>' || c == '{' || c == '}' || c < 32) {
            diagValue(Severity::Error, sp, sp.cleanE, tr("A user-defined field name may not contain , : < > { } (§IV.A.5)."), "userdef-name");
            return;
        }
    }
    if (name.front() == ' ' || name.back() == ' ') {
        diagValue(Severity::Error, sp, sp.cleanE, tr("A user-defined field name may not begin or end with a space (§IV.A.5)."), "userdef-name");
        return;
    }
    if (comma != npos) {
        std::string_view spec = v.substr(comma + 1);
        if (spec.size() < 2 || spec.front() != '{' || spec.back() != '}') {
            diagValue(Severity::Error, sp, sp.cleanE, tr("After the field name, expected ,{A,B,C} or ,{low:high} (§IV.A.5)."), "userdef-values");
        } else {
            std::string_view inner = spec.substr(1, spec.size() - 2);
            size_t colon = inner.find(':');
            if (colon != npos) {
                double lo = 0, hi = 0;
                if (!parseNumber(inner.substr(0, colon), &lo) || !parseNumber(inner.substr(colon + 1), &hi) || !(lo < hi)) {
                    diagValue(Severity::Error, sp, sp.cleanE, tr("A range must be {low:high} with low < high, both Numbers (§IV.A.5)."),
                              "userdef-values");
                } else {
                    ud.hasRange = true;
                    ud.lo = lo;
                    ud.hi = hi;
                }
            } else {
                for (std::string_view item : split(inner, ',')) ud.values.emplace_back(item);
            }
        }
    }
    std::string key = upper(name);
    if (userDefs_.count(key))
        diagValue(Severity::Error, sp, sp.cleanE, trf("'{name}' is defined by more than one USERDEF field.", {{"name", std::string(name)}}),
                  "userdef-dup");
    if (opt_.buildModel) {
        char ind = sp.tag.typePos == npos ? 0 : (char)up((unsigned char)t_[sp.tag.typePos]);
        r_.model.userFields.push_back(UserFieldInfo{std::string(name), ind, ud.values});
    }
    userDefs_[key] = std::move(ud);
}

void Linter::validateRecord(const std::vector<Spec> &group, const Tag *eor) {
    Fields f = index(group, "record");
    for (const Spec &sp : group) validateField(sp, f, false);

    checkFreqInBand(f, "FREQ", "BAND");
    checkFreqInBand(f, "FREQ_RX", "BAND_RX");
    checkRelations(f, group, eor);
    checkPractice(group, f, eor);

    // Resources §III.C: a guideline, not a rule, so only a note.
    std::string missing;
    auto need = [&](bool present, const char *what) {
        if (!present) missing += (missing.empty() ? "" : ", ") + std::string(what);
    };
    need(!value(f, "QSO_DATE").empty(), "QSO_DATE");
    need(!value(f, "TIME_ON").empty(), "TIME_ON");
    need(!value(f, "CALL").empty(), "CALL");
    std::string bandOrFreq = tr("BAND or FREQ");
    need(!value(f, "BAND").empty() || !value(f, "FREQ").empty(), bandOrFreq.c_str());
    need(!value(f, "MODE").empty(), "MODE");
    if (!missing.empty()) {
        std::string msg = trf("This record has no {fields}. ADIF's guideline minimum for a QSO is QSO_DATE, TIME_ON, CALL, BAND or FREQ, MODE "
                              "(Resources §III.C).",
                              {{"fields", missing}});
        if (eor) diag(Severity::Info, eor->lt, eor->gt + 1, std::move(msg), false, "minimum-fields");
        else diagTag(Severity::Info, group.back(), std::move(msg), "minimum-fields");
        annotate("minimum-fields", "");
    }
}

// MARK: - What services expect

// What services and award programs expect beyond the spec's rules.
void Linter::checkPractice(const std::vector<Spec> &group, const Fields &f, const Tag *eor) {
    auto at = [&](const char *name) -> const Spec * {
        auto it = f.find(name);
        return it == f.end() ? nullptr : it->second;
    };
    auto onRecord = [&](Severity sev, std::string msg, const char *code) {
        if (eor) diag(sev, eor->lt, eor->gt + 1, std::move(msg), false, code);
        else diagTag(sev, group.back(), std::move(msg), code);
    };
    std::string_view stationValue = value(f, "STATION_CALLSIGN");
    std::string station = stationValue.empty() ? std::string() : upper(stationValue);
    if (!station.empty()) ++stations_[station];

    // BAND missing while FREQ says it: POTA's log checker reads BAND, not FREQ
    // (docs.pota.app "ADIF for POTA reference", modified 2026-07-08).
    double mhz = 0;
    if (const Spec *fq = at("FREQ"); fq && value(f, "BAND").empty() && parseNumber(value(f, "FREQ"), &mhz)) {
        if (const BandDef *b = bandAt(mhz)) {
            diagValue(Severity::Info, *fq, fq->cleanE,
                      trf("No BAND; FREQ {freq} MHz is in the {band} band. Some services, POTA among them, read BAND only.",
                          {{"freq", std::string(value(f, "FREQ"))}, {"band", b->name}}), "band-missing");
            if (stored()) annotate("band-missing", "BAND", {setTo("BAND", b->name)}, std::string("BAND ") + b->name);
        }
    }

    // Callsigns and states are written in upper case by convention; some services compare them exactly.
    for (const char *name : {"CALL", "STATION_CALLSIGN", "OPERATOR", "STATE", "MY_STATE"}) {
        const Spec *sp = at(name);
        if (!sp || !sp->lengthOk) continue;
        std::string_view v = view(sp->valueB, sp->cleanE);
        bool lower = false;
        for (unsigned char c : v) lower |= c >= 'a' && c <= 'z';
        if (!lower) continue;
        diagValue(Severity::Info, *sp, sp->cleanE,
                  trf("{field} '{value}' is usually written in upper case.", {{"field", name}, {"value", snippet(v)}}), "case");
        if (stored()) annotate("case", name, {setTo(name, upper(v))}, upper(v));
    }

    // A date after today: POTA's checker refuses future dates (ADIF for POTA reference).
    std::string_view date = value(f, "QSO_DATE");
    if (!opt_.today.empty() && !dateProblem(date) && date > std::string_view(opt_.today)) {
        const Spec *sp = at("QSO_DATE");
        diagValue(Severity::Warning, *sp, sp->cleanE,
                  trf("QSO_DATE {date} is after today (UTC). POTA and other services refuse future dates.",
                      {{"date", std::string(date)}}), "future-date");
        annotate("future-date", "QSO_DATE");
    }

    // Satellites: LoTW matches a satellite QSO by PROP_MODE SAT and SAT_NAME
    // (lotw.arrl.org/lotw-help/satellite-qsos, checked 2026-10-09).
    std::string_view prop = value(f, "PROP_MODE"), sat = value(f, "SAT_NAME");
    if (equalsNoCase(prop, "SAT") && sat.empty()) {
        const Spec *sp = at("PROP_MODE");
        diagValue(Severity::Info, *sp, sp->cleanE, tr("PROP_MODE is SAT but SAT_NAME is missing; LoTW needs both for a satellite QSO."), "sat-name");
        annotate("sat-name", "SAT_NAME");
    } else if (!sat.empty() && !equalsNoCase(prop, "SAT")) {
        const Spec *sp = at("SAT_NAME");
        diagValue(Severity::Warning, *sp, sp->cleanE,
                  prop.empty() ? tr("SAT_NAME is set but PROP_MODE is missing; LoTW needs PROP_MODE SAT for a satellite QSO.")
                               : trf("SAT_NAME is set but PROP_MODE is {mode}; a satellite QSO is PROP_MODE SAT.",
                                     {{"mode", std::string(prop)}}), "sat-prop");
        annotate("sat-prop", "PROP_MODE", {setTo("PROP_MODE", "SAT")}, "PROP_MODE SAT");
    }

    // POTA activation records need STATION_CALLSIGN or OPERATOR (ADIF for POTA reference).
    bool pota = !value(f, "MY_POTA_REF").empty() || equalsNoCase(value(f, "MY_SIG"), "POTA");
    if (pota && station.empty() && value(f, "OPERATOR").empty()) {
        onRecord(Severity::Info, tr("POTA needs STATION_CALLSIGN or OPERATOR in each record of an activation log."), "pota-station");
        annotate("pota-station", "STATION_CALLSIGN");
        if (lastDiag_ != npos) potaStation_.push_back(lastDiag_);
    }
}

// MARK: - Values

void Linter::checkIndicator(const Spec &sp, DataType expected) {
    if (sp.tag.typePos == npos) return;
    char ind = t_[sp.tag.typePos];
    DataType given = typeFromIndicator(ind);
    if (given == DataType::Unknown)
        diagTag(Severity::Error, sp, trf("Unknown data type indicator '{indicator}'.", {{"indicator", std::string(1, ind)}}), "indicator");
    else if (given != expected)
        diagTag(Severity::Warning, sp,
                trf("Type indicator '{indicator}' ({given}) does not match {field}, which is {type}.",
                    {{"indicator", std::string(1, ind)}, {"given", typeName(given)}, {"field", sp.name}, {"type", typeName(expected)}}), "indicator");
    if (given != expected) annotate("indicator", sp.name);
}

DataType Linter::appFieldType(const Spec &sp) {
    std::string_view rest = std::string_view(sp.name).substr(4);
    size_t us = rest.find('_');
    if (us == npos || us == 0 || us + 1 >= rest.size())
        diagTag(Severity::Warning, sp, tr("Application-defined fields are named APP_PROGRAMID_FIELDNAME (§IV.A.4)."), "app-name");
    char ind = sp.tag.typePos != npos ? (char)up((unsigned char)t_[sp.tag.typePos]) : 0;
    auto it = appTypes_.find(sp.name);
    if (it == appTypes_.end()) {
        appTypes_[sp.name] = ind;
        if (opt_.buildModel) r_.model.appFields.emplace_back(sp.name, ind);
    } else if (ind && ind != (it->second ? it->second : 'M')) {
        // Untyped, the first occurrence was a MultilineString: that is its type too.
        diagTag(Severity::Error, sp,
                it->second ? trf("This APP_ field was first typed '{indicator}'; later occurrences must not change the type (§IV.A.4).",
                                 {{"indicator", std::string(1, it->second)}})
                           : tr("This APP_ field first appeared without a type, so it is a MultilineString; later occurrences must not change "
                                "the type (§IV.A.4)."), "app-type");
    } else if (!ind) {
        ind = it->second;
    }
    if (!ind) return DataType::MultilineString;  // no indicator: MultilineString (§IV.A.4)
    DataType t = typeFromIndicator(ind);
    if (t == DataType::Unknown) {
        diagTag(Severity::Error, sp, trf("Unknown data type indicator '{indicator}'.", {{"indicator", std::string(1, ind)}}), "indicator");
        annotate("indicator", sp.name);
    }
    return t;
}

void Linter::validateField(const Spec &sp, const Fields &f, bool inHeader) {
    const FieldDef *fd = findField(sp.name);
    if (fd && !inSpecVersion(fd->versions)) {  // a field of another version than the one checked
        diagTag(Severity::Warning, sp,
                trf("{field} is not an ADIF {spec} field.",
                    {{"field", sp.name}, {"spec", specVersion()}}) + versionNote(fd->versions), "field-version");
        return;
    }
    const UserDef *ud = nullptr;
    DataType type;
    if (fd) {
        type = fieldType(*fd);
        if (fd->header && !inHeader)
            diagTag(Severity::Warning, sp, trf("{field} is a header field; it does not belong in a record.", {{"field", sp.name}}), "field-place");
        if (fieldImportOnly(*fd)) {
            diagTag(Severity::Warning, sp, trf("{field} is import-only (deprecated); exporters must not write it.", {{"field", sp.name}}),
                    "import-only");
            annotate("import-only", sp.name);
        }
        checkIndicator(sp, type);
    } else if (startsWithNoCase(sp.name, "USERDEF") && allDigits(std::string_view(sp.name).substr(7))) {
        diagTag(Severity::Warning, sp, trf("{field} defines a user field and belongs in the header (§IV.A.5).", {{"field", sp.name}}), "field-place");
        return;
    } else if (startsWithNoCase(sp.name, "APP_")) {
        type = appFieldType(sp);
    } else if (auto it = userDefs_.find(sp.name); it != userDefs_.end()) {
        ud = &it->second;
        type = ud->type;
        checkIndicator(sp, type);
    } else {
        diagTag(Severity::Warning, sp,
                trf("Unknown field {field}: not an ADIF {spec} field, not APP_..., and not defined by a USERDEFn header field.",
                    {{"field", sp.name}, {"spec", specVersion()}}), "unknown-field");
        annotate("unknown-field", sp.name);
        return;
    }
    if (type == DataType::Unknown) return;
    if (type == DataType::IntlString || type == DataType::IntlMultilineString) {
        diagTag(Severity::Error, sp,
                trf("{field} is {type}, which ADI files cannot carry (§IV.A.1). Use the field without _INTL, or an ADX file.",
                    {{"field", sp.name}, {"type", typeName(type)}}), "intl-adi");
        annotate("intl-adi", sp.name);
        return;
    }

    size_t vEnd = sp.valueE;
    if (sp.lengthOk && sp.cleanE < sp.valueE && type != DataType::MultilineString) {
        size_t want = measureLength(view(sp.valueB, sp.cleanE), opt_.lengthUnit, opt_.utf8);
        diagTag(Severity::Error, sp,
                trf("The data ends with a line break, so length {length} is probably too long; it should be {want}. Fix Field Lengths corrects it.",
                    {{"length", std::string(view(sp.tag.lenB, sp.tag.lenE))}, {"want", std::to_string(want)}}), "length");
        annotate("length", sp.name, {}, tr("Fix Field Lengths"));
        r_.fixes.erase(std::remove_if(r_.fixes.begin(), r_.fixes.end(),
                                      [&](const LengthFix &x) { return x.start == sp.tag.lenB; }),
                       r_.fixes.end());
        r_.fixes.push_back(LengthFix{sp.tag.lenB, sp.tag.lenE, std::to_string(want)});
        vEnd = sp.cleanE;
    }
    std::string_view v = view(sp.valueB, vEnd);
    if (v.empty()) return;  // no data: the field's default applies (§III.C.1.b)
    checkValue(sp, type, v, vEnd, fd, ud, f);
}

void Linter::checkChars(const Spec &sp, std::string_view v, size_t vEnd, bool multiline) {
    bool nonAscii = false, control = false, bareBreak = false;
    unsigned char bad = 0;
    for (size_t i = 0; i < v.size(); ++i) {
        unsigned char c = (unsigned char)v[i];
        if (c >= 0x80) nonAscii = true;
        else if (multiline && c == '\r' && i + 1 < v.size() && v[i + 1] == '\n') ++i;
        else if (multiline && (c == '\r' || c == '\n')) bareBreak = true;
        else if (c < 32 || c == 127) {
            if (!control) bad = c;
            control = true;
        }
    }
    if (control) {
        char b[8];
        snprintf(b, sizeof b, "0x%02X", bad);
        diagValue(Severity::Error, sp, vEnd,
                  multiline ? trf("Control character {code} is not allowed in a MultilineString; only CR LF line breaks are (§III.A).", {{"code", b}})
                            : trf("Control character {code} is not allowed in a String; only ASCII 32-126 is (§III.A).",
                                  {{"code", b}}), "control-char");
    }
    if (bareBreak) {
        diagValue(Severity::Warning, sp, vEnd, tr("Line breaks in a MultilineString must be CR LF (§III.A); this one is a bare CR or LF."),
                  "line-break");
        annotate("line-break", sp.name);
    }
    if (nonAscii) {
        diagValue(Severity::Warning, sp, vEnd,
                  tr("Non-ASCII text. ADI fields are ASCII only (§III.A), and programs disagree on whether such lengths "
                     "count bytes or characters. International text belongs in _INTL fields in ADX files."), "non-ascii");
        annotate("non-ascii", sp.name);
    }
}

void Linter::checkEnumeration(const Spec &sp, std::string_view v, size_t vEnd, const FieldDef &fd, bool strict,
                              const Fields &f) {
    // DARC_DOK names no table (its values are an external list); Country is named
    // but not tabulated in the spec. Neither can be checked here.
    const EnumDef *e = fd.enumeration ? findEnum(fd.enumeration) : nullptr;
    if (!e || !inSpecVersion(e->versions)) return;
    const bool dxccCodes = equalsNoCase(e->name, "DXCC_Entity_Code");
    auto normalize = [](std::string_view s) {
        if (allDigits(s)) {
            size_t z = 0;
            while (z + 1 < s.size() && s[z] == '0') ++z;
            s.remove_prefix(z);
        }
        return std::string(s);
    };
    std::string key = dxccCodes ? normalize(v) : std::string(v);
    std::string_view qsoDate = value(f, "QSO_DATE");
    if (dateProblem(qsoDate)) qsoDate = {};
    // Deleted values (§II.C) are valid only for QSOs in their dates: ARRL sections,
    // regions and some subdivisions carry them. A code may have several rows (PM
    // was one Russian oblast before 2005-12-01 and another since): any one will do.
    auto dated = [&](std::string_view scope) {
        if (qsoDate.empty()) return;
        auto [first, last] = enumValueRows(*e, key);
        std::string when;
        const char *note = nullptr;
        for (const EnumValue *x = first; x != last; ++x) {
            if (!inSpecVersion(x->versions)) continue;
            if (!scope.empty() && !(x->scope && equalsNoCase(x->scope, scope))) continue;
            if (validOn(*x, qsoDate)) return;
            when += (when.empty() ? std::string() : tr(", or ##joins validity dates")) + validityText(*x);
            if (x->note) note = x->note;
        }
        if (when.empty()) return;
        std::string msg = trf("{field} {value} is valid only for QSOs {when} (§II.C); this QSO is on {date}.",
                              {{"field", sp.name}, {"value", std::string(v)}, {"when", when}, {"date", dashedDate(qsoDate)}});
        if (note) msg += " " + trf("ADIF: {note}.", {{"note", note}});
        diagValue(Severity::Warning, sp, vEnd, std::move(msg), "deleted-code");
        // "replaced by GH": one code, valid on this date, is the repair.
        std::string_view n = note ? std::string_view(note) : std::string_view();
        if (startsWithNoCase(n, "replaced by ") && n.find_first_of(" ,", 12) == npos) {
            std::string to(n.substr(12));
            auto [rf, rl] = enumValueRows(*e, to);
            for (const EnumValue *x = rf; x != rl; ++x)
                if (inSpecVersion(x->versions) && (scope.empty() || (x->scope && equalsNoCase(x->scope, scope))) && validOn(*x, qsoDate)) {
                    annotate("deleted-code", sp.name, {setTo(sp.name, to)}, sp.name + " " + to);
                    return;
                }
        }
        annotate("deleted-code", sp.name);
    };
    auto importOnly = [&](const EnumValue *ev) {
        if (!valueImportOnly(*ev)) return;
        std::string msg = trf("'{value}' is an import-only (deprecated) {field} value; exporters must not write it.",
                              {{"value", std::string(v)}, {"field", sp.name}});
        if (ev->note)
            msg += " " + (startsWithNoCase(ev->note, "replaced by ") ? trf("ADIF: {note}.", {{"note", ev->note}})
                                                                     : trf("ADIF: {note}", {{"note", ev->note}}));
        diagValue(Severity::Warning, sp, vEnd, std::move(msg), "import-only");
        // The spec names the new code ("replaced by CMX" for Mexico's DF).
        std::string_view note = ev->note ? std::string_view(ev->note) : std::string_view();
        std::string to(startsWithNoCase(note, "replaced by ") ? note.substr(12) : std::string_view());
        if (!to.empty() && to.find(' ') == std::string::npos)
            annotate("import-only", sp.name, {setTo(sp.name, to)}, sp.name + " " + to);
        else
            annotate("import-only", sp.name);
    };

    if (fd.enumKey) {
        const bool submode = equalsNoCase(e->name, "Submode");
        std::string scope = normalize(value(f, fd.enumKey));
        if (scope.empty()) {
            if (submode) {
                if (const EnumValue *ev = findEnumValue(*e, key)) {
                    diagValue(Severity::Warning, sp, vEnd,
                              trf("SUBMODE is set but MODE is missing; {submode} belongs to MODE {mode}.",
                                  {{"submode", std::string(v)}, {"mode", ev->scope}}), "mode-missing");
                    annotate("mode-missing", "MODE", {setTo("MODE", ev->scope)}, std::string("MODE ") + ev->scope);
                } else
                    diagValue(Severity::Info, sp, vEnd, trf("'{value}' is not a registered ADIF submode.", {{"value", std::string(v)}}),
                              "advisory-list");
            }
            return;
        }
        if (const EnumValue *ev = findEnumValue(*e, key, scope)) {
            importOnly(ev);
            if (!submode) dated(scope);
            return;
        }
        if (submode) {
            if (const EnumValue *other = findEnumValue(*e, key)) {
                diagValue(Severity::Error, sp, vEnd,
                          trf("SUBMODE {submode} belongs to MODE {mode}, not {given}.",
                              {{"submode", std::string(v)}, {"mode", other->scope}, {"given", scope}}), "submode-mode");
                annotate("submode-mode", "MODE", {setTo("MODE", other->scope)}, std::string("MODE ") + other->scope);
            } else {
                unsigned elsewhere = 0;
                auto [rf, rl] = enumValueRows(*e, key);
                for (const EnumValue *x = rf; x != rl; ++x)
                    if (x->scope && equalsNoCase(x->scope, scope)) elsewhere |= x->versions;
                diagValue(Severity::Info, sp, vEnd,
                          trf("'{value}' is not a registered ADIF submode of MODE {mode}.", {{"value", std::string(v)}, {"mode", scope}}) +
                              versionNote(elsewhere), "advisory-list");
            }
            return;
        }
        if (enumHasScope(*e, scope)) {
            // A code ADIF doesn't list for this entity: often a callbook's free text (QRZ.com
            // fills STATE from the other station's profile). Uploads still work, so a warning.
            bool keep = r_.diagnostics.size() < opt_.maxDiagnostics;
            const char *country = dxccEntityName(scope);
            std::string msg = trf("'{value}' is not one of ADIF's {field} codes for {entity}",
                                  {{"value", std::string(v)},
                                   {"field", sp.name},
                                   {"entity", country ? trf("{country} (DXCC {code})", {{"country", titleCase(country)}, {"code", scope}})
                                                      : trf("DXCC entity {code}", {{"code", scope}})}});
            if (keep) {
                std::string codes;
                size_t n = 0;
                const char *previous = "";
                for (size_t i = 0; i < e->count; ++i) {  // sorted, so a repeated code is adjacent
                    const EnumValue &x = e->values[i];
                    if (!x.scope || scope != x.scope || valueImportOnly(x) || !inSpecVersion(x.versions) || std::strcmp(x.value, previous) == 0)
                        continue;
                    previous = x.value;
                    if (n++ < 10) codes += (codes.empty() ? "" : ", ") + std::string(x.value);
                }
                if (n)
                    msg += n > 10 ? trf(", which are {codes} and {more} more (ADIF {table})",
                                        {{"codes", codes}, {"more", std::to_string(n - 10)}, {"table", e->name}})
                                  : trf(", which are {codes} (ADIF {table})", {{"codes", codes}, {"table", e->name}});
            }
            msg += tr(".##ends a sentence");
            diagValue(Severity::Warning, sp, vEnd, std::move(msg), "subdivision");
            if (stored()) {
                // ADIF's code spelled another way ("AK,Matanuska Susitna" for "AK,Matanuska-Susitna"):
                // the same letters and digits, so ADIF's spelling is the repair.
                auto letters = [](std::string_view s) {
                    std::string o;
                    for (unsigned char c : s)
                        if (isAlnum(c)) o.push_back((char)up(c));
                    return o;
                };
                std::string want = letters(v);
                const char *same = nullptr;
                for (size_t i = 0; i < e->count && !same; ++i) {
                    const EnumValue &x = e->values[i];
                    if (x.scope && scope == x.scope && inSpecVersion(x.versions) && !valueImportOnly(x) && !x.before && letters(x.value) == want)
                        same = x.value;
                }
                if (same) {
                    annotate("subdivision", sp.name, {setTo(sp.name, same)}, sp.name + " " + same);
                } else {
                    annotate("subdivision", sp.name, {FieldFix{FixKind::RemoveField, sp.name, "", kNoPos}},
                             trf("remove {field} {value}", {{"field", sp.name}, {"value", std::string(v)}}));
                    r_.diagnostics[lastDiag_].dropsData = true;
                }
            }
        }
        return;
    }

    // A MODE that is really a submode (USB, FT4, JS8, PSK31...): MODE its mode, SUBMODE the value.
    auto submodeFix = [&]() {
        if (sp.name != "MODE") return;
        const EnumDef *sub = findEnum("Submode");
        const EnumValue *sv = sub ? findEnumValue(*sub, v) : nullptr;
        if (!sv || !sv->scope) return;
        std::string_view current = value(f, "SUBMODE");
        if (!current.empty() && !equalsNoCase(current, sv->value)) return;
        annotate("mode-is-submode", "MODE", {setTo("MODE", sv->scope), setTo("SUBMODE", sv->value)},
                 std::string("MODE ") + sv->scope + ", SUBMODE " + sv->value);
    };
    const EnumValue *ev = findEnumValue(*e, key);
    if (!ev) {
        unsigned elsewhere = 0;  // the versions that do list it
        auto [rf, rl] = enumValueRows(*e, key);
        for (const EnumValue *x = rf; x != rl; ++x) elsewhere |= x->versions;
        if (strict)
            diagValue(Severity::Error, sp, vEnd,
                      trf("'{value}' is not a valid {field} (ADIF {spec} {table} enumeration).",
                          {{"value", std::string(v)}, {"field", sp.name}, {"spec", specVersion()}, {"table", e->name}}) +
                          versionNote(elsewhere), "enumeration");
        else
            diagValue(Severity::Info, sp, vEnd,
                      trf("'{value}' is not in ADIF's {table} list.",
                          {{"value", std::string(v)}, {"table", e->name}}) + versionNote(elsewhere), "advisory-list");
        submodeFix();
        // A Field Day class (1D, 2A, 12F) in ARRL_SECT: no section looks like that; it is CLASS.
        bool fieldDayClass = v.size() >= 2 && v.size() <= 3 && allDigits(v.substr(0, v.size() - 1)) &&
                             std::strchr("ABCDEFabcdef", v.back()) != nullptr;
        if (sp.name == "ARRL_SECT" && fieldDayClass && value(f, "CLASS").empty())
            annotate("field-day-class", "ARRL_SECT", {setTo("CLASS", upper(v)), FieldFix{FixKind::RemoveField, "ARRL_SECT", "", kNoPos}},
                     trf("move to CLASS {class}", {{"class", upper(v)}}));
        return;
    }
    // REGION: each code is a region of one DXCC entity (§III.B.21), KO of three over time; NONE of any.
    if (equalsNoCase(e->name, "Region") && !equalsNoCase(key, "NONE")) {
        std::string dxcc = normalize(value(f, "DXCC"));
        if (!dxcc.empty() && !findEnumValue(*e, key, dxcc)) {
            std::string within;
            auto [first, last] = enumValueRows(*e, key);
            for (const EnumValue *x = first; x != last; ++x) {
                if (!x->scope || !inSpecVersion(x->versions)) continue;
                const char *name = dxccEntityName(x->scope);
                within += (within.empty() ? std::string() : tr(" or ##joins DXCC entities")) +
                          (name && std::strcmp(x->scope, "0") != 0 ? trf("DXCC {code} ({country})",
                                                                         {{"code", x->scope}, {"country", titleCase(name)}})
                                                                   : trf("DXCC {code}", {{"code", x->scope}}));
            }
            const char *here = dxccEntityName(dxcc);
            diagValue(Severity::Warning, sp, vEnd,
                      trf("REGION {value} is within {within}, not {entity} (§III.B.21).",
                          {{"value", std::string(v)},
                           {"within", within},
                           {"entity", here && dxcc != "0" ? trf("DXCC {code} ({country})", {{"code", dxcc}, {"country", titleCase(here)}})
                                                          : trf("DXCC {code}", {{"code", dxcc}})}}), "region-dxcc");
            annotate("region-dxcc", "REGION");
            return;
        }
        dated(dxcc);
        return;
    }
    importOnly(ev);
    if (valueImportOnly(*ev)) submodeFix();
    dated("");
}

void Linter::checkValue(const Spec &sp, DataType type, std::string_view v, size_t vEnd, const FieldDef *fd,
                        const UserDef *ud, const Fields &f) {
    // A value that is not of its data type (§III.A); `code` for a field's own rule on top.
    auto bad = [&](Severity s, const std::string &why, const char *code = nullptr) {
        diagValue(s, sp, vEnd, trf("'{value}' is not a valid {type} for {field}: {why}.",
                                   {{"value", snippet(v)}, {"type", typeName(type)}, {"field", sp.name}, {"why", why}}),
                  code ? code : typeCode(type));
    };
    auto range = [&](double x) {
        bool hasMin = (fd && fd->hasMin) || (ud && ud->hasRange);
        bool hasMax = (fd && fd->hasMax) || (ud && ud->hasRange);
        double lo = fd ? fd->minValue : ud ? ud->lo : 0;
        double hi = fd ? fd->maxValue : ud ? ud->hi : 0;
        if ((hasMin && x < lo) || (hasMax && x > hi)) {
            std::string limits = hasMin && hasMax ? trf("{low} to {high}", {{"low", fmtNumber(lo)}, {"high", fmtNumber(hi)}})
                                 : hasMin       ? trf("at least {low}", {{"low", fmtNumber(lo)}})
                                                : trf("at most {high}", {{"high", fmtNumber(hi)}});
            // ANT_AZ and ANT_EL: "Values outside this range are import-only and must be
            // normalized for export (e.g. 370 is exported as 10)" (and 100 as 80).
            if (fd && (sp.name == "ANT_AZ" || sp.name == "ANT_EL")) {
                double n = std::fmod(x, 360);
                if (sp.name == "ANT_AZ") {
                    if (n < 0) n += 360;
                } else {
                    if (n > 180) n -= 360;
                    if (n <= -180) n += 360;
                    if (n > 90) n = 180 - n;
                    if (n < -90) n = -180 - n;
                }
                std::string to = fmtMHz(n == 0 ? 0 : n);
                diagValue(Severity::Warning, sp, vEnd,
                          trf("{field} outside {limits} is import-only; exporters write it normalized, {value} as {to}.",
                              {{"field", sp.name}, {"limits", limits}, {"value", snippet(v)}, {"to", to}}), "normalize");
                annotate("normalize", sp.name, {setTo(sp.name, to)}, sp.name + " " + to);
                return;
            }
            diagValue(Severity::Error, sp, vEnd,
                      trf("{field} must be {limits}; got {value}.", {{"field", sp.name}, {"limits", limits}, {"value", snippet(v)}}), "range");
        }
    };

    // A placeholder in a field that isn't free text ("none" for IOTA): the field means nothing,
    // so leaving it out loses nothing. Not for an enumeration that has the value.
    if (type != DataType::String && type != DataType::MultilineString && isPlaceholder(v)) {
        const EnumDef *e = fd && fd->enumeration ? findEnum(fd->enumeration) : nullptr;
        if (!(e && findEnumValue(*e, v))) {
            diagValue(Severity::Warning, sp, vEnd,
                      trf("'{value}' in {field} says there is no value; ADIF leaves the field out instead.",
                          {{"value", std::string(v)}, {"field", sp.name}}), "placeholder");
            annotate("placeholder", sp.name, {FieldFix{FixKind::RemoveField, sp.name, "", kNoPos}}, trf("remove {field}", {{"field", sp.name}}));
            return;
        }
    }

    switch (type) {
        case DataType::String:
            checkChars(sp, v, vEnd, false);
            break;
        case DataType::SecondarySubdivisionList: {
            // "a colon-delimited list of two or more members of the Secondary_Administrative_Subdivision
            // enumeration", here US counties as <state>,<county> (§III.A, §III.B.22): MA,Franklin:MA,Hampshire.
            checkChars(sp, v, vEnd, false);
            auto items = split(v, ':');
            if (items.size() < 2) {
                bad(Severity::Error, tr("it lists two or more counties separated by ':', such as MA,Franklin:MA,Hampshire"), "type-county-list");
                break;
            }
            const EnumDef *states = findEnum("Primary_Administrative_Subdivision");
            for (std::string_view item : items) {
                size_t comma = item.find(',');
                std::string_view st = item.substr(0, comma);
                bool usState = states && (findEnumValue(*states, st, "291") || findEnumValue(*states, st, "6") ||
                                          findEnumValue(*states, st, "110"));
                if (comma == npos || comma + 1 >= item.size() || !usState) {
                    bad(Severity::Warning, trf("'{item}' is not a US county written as state,county (MA,Franklin)", {{"item", snippet(item)}}),
                        "type-county-list");
                    break;
                }
            }
            break;
        }
        case DataType::SecondaryAdministrativeSubdivisionListAlt:
            checkChars(sp, v, vEnd, false);
            checkSubdivisionAlt(sp, v, vEnd, f);
            break;
        case DataType::MultilineString:
            checkChars(sp, v, vEnd, true);
            break;
        case DataType::Character:
            if (v.size() != 1 || (unsigned char)v[0] < 32 || (unsigned char)v[0] > 126) bad(Severity::Error, tr("expected one ASCII character"));
            break;
        case DataType::Digit:
            if (v.size() != 1 || !isDigit((unsigned char)v[0])) bad(Severity::Error, tr("expected one digit"));
            break;
        case DataType::Boolean:
            if (v.size() != 1 || std::strchr("YyNn", v[0]) == nullptr) bad(Severity::Error, tr("expected Y or N"));
            break;
        case DataType::Integer:
        case DataType::PositiveInteger: {
            bool positive = type == DataType::PositiveInteger;
            double x = 0;
            if (!parseInteger(v, !positive) || !parseNumber(v, &x))
                bad(Severity::Error, positive ? tr("expected digits only") : tr("expected digits with an optional leading minus"));
            else if (positive && x <= 0) bad(Severity::Error, tr("it must be greater than 0"));
            else range(x);
            break;
        }
        case DataType::Number: {
            double x = 0;
            if (!parseNumber(v, &x)) {
                bad(Severity::Error, tr("expected digits with an optional '-' and at most one '.' (no '+' or ',')"));
                // Power with its unit (WSJT-X writes what you type: 30W, 5 w, 1.5kW): ADIF wants watts.
                if ((sp.name == "TX_PWR" || sp.name == "RX_PWR") && stored()) {
                    std::string_view num = v, unit;
                    size_t at = 0;
                    while (at < num.size() && (isDigit((unsigned char)num[at]) || num[at] == '.')) ++at;
                    unit = num.substr(at);
                    num = num.substr(0, at);
                    while (!unit.empty() && unit.front() == ' ') unit.remove_prefix(1);
                    double w = 0;
                    bool kilo = equalsNoCase(unit, "kW");
                    bool watts = kilo || equalsNoCase(unit, "W") || equalsNoCase(unit, "watt") || equalsNoCase(unit, "watts");
                    if (watts && parseNumber(num, &w)) {
                        std::string value = kilo ? fmtMHz(w * 1000) : std::string(num);
                        annotate("power-unit", sp.name, {setTo(sp.name, value)}, sp.name + " " + value);
                    }
                }
            } else {
                range(x);
            }
            break;
        }
        case DataType::Date:
            if (const char *why = dateProblem(v)) {
                bad(Severity::Error, tr(why));
                // 2026-10-06, 2026/10/06, 2026.10.06: year first, so the order is not in doubt.
                std::string digits;
                for (char c : v)
                    if (isDigit((unsigned char)c)) digits += c;
                bool yearFirst = v.size() == 10 && allDigits(v.substr(0, 4)) && std::strchr("-/.", v[4]) && v[7] == v[4];
                if (yearFirst && !dateProblem(digits)) annotate("date-format", sp.name, {setTo(sp.name, digits)}, digits);
                else annotate("date-format", sp.name);
            }
            break;
        case DataType::Time:
            if (const char *why = timeProblem(v)) {
                bad(Severity::Error, tr(why));
                // 22:30 or 22:30:15.
                std::string digits;
                bool colons = (v.size() == 5 && v[2] == ':') || (v.size() == 8 && v[2] == ':' && v[5] == ':');
                for (char c : v)
                    if (isDigit((unsigned char)c)) digits += c;
                if (colons && !timeProblem(digits)) annotate("time-format", sp.name, {setTo(sp.name, digits)}, digits);
                else annotate("time-format", sp.name);
            }
            break;
        case DataType::Enumeration:
            checkChars(sp, v, vEnd, false);  // enumeration values are ASCII (§III.A)
            if (fd) {
                checkEnumeration(sp, v, vEnd, *fd, true, f);
            } else if (ud && !ud->values.empty()) {
                bool found = false;
                for (const std::string &x : ud->values) found |= equalsNoCase(x, v);
                if (!found) {
                    std::string list;
                    for (const std::string &x : ud->values) list += (list.empty() ? "" : ", ") + x;
                    diagValue(Severity::Error, sp, vEnd,
                              trf("'{value}' is not one of the values defined for {field}: {list}.",
                                  {{"value", snippet(v)}, {"field", sp.name}, {"list", list}}), "userdef-value");
                }
            }
            break;
        case DataType::GridSquare:
            if (!isGridSquare(v)) bad(Severity::Error, tr("expected a 2, 4, 6 or 8 character Maidenhead locator such as FN31pr"));
            break;
        case DataType::GridSquareExt:
            // "On export, the field length must be 2 or 4. On import, if the field length is
            // greater than 4, the additional characters must be ignored." (GRIDSQUARE_EXT)
            if (v.size() > 4 && isGridSquareExt(v.substr(0, 4))) {
                diagValue(Severity::Warning, sp, vEnd,
                          trf("{field} has {n} characters; it is 2 or 4, and importers ignore the rest.",
                              {{"field", sp.name}, {"n", std::to_string(v.size())}}), "grid-ext-length");
                annotate("grid-ext-length", sp.name, {setTo(sp.name, std::string(v.substr(0, 4)))}, sp.name + " " + std::string(v.substr(0, 4)));
            } else if (!isGridSquareExt(v)) {
                bad(Severity::Error, tr("expected locator characters 9-10 (A-X) and optionally 11-12 (digits)"));
            }
            break;
        case DataType::GridSquareList: {
            auto grids = split(v, ',');
            bool ok = true;
            for (std::string_view g : grids)
                if (!isGridSquare(g)) {
                    bad(Severity::Error, trf("'{item}' is not a 2, 4, 6 or 8 character locator", {{"item", snippet(g)}}));
                    ok = false;
                    break;
                }
            // VUCC_GRIDS, MY_VUCC_GRIDS: "two or four adjacent Maidenhead grid locators, each four
            // or six characters long" (field definitions; §III.A.1).
            if (ok && fd && (sp.name == "VUCC_GRIDS" || sp.name == "MY_VUCC_GRIDS")) {
                for (std::string_view g : grids)
                    if (g.size() != 4 && g.size() != 6) {
                        bad(Severity::Error, trf("'{item}' has {n} characters; {field} locators have 4 or 6",
                                                 {{"item", snippet(g)}, {"n", std::to_string(g.size())}, {"field", sp.name}}), "vucc-grids");
                        ok = false;
                        break;
                    }
                if (ok && grids.size() != 2 && grids.size() != 4)
                    diagValue(Severity::Warning, sp, vEnd,
                              trf("{field} lists two or four adjacent locators; this has {n}.",
                                  {{"field", sp.name}, {"n", std::to_string(grids.size())}}), "vucc-grids");
                else if (ok && !std::all_of(grids.begin(), grids.end(), [&](std::string_view g) { return g.size() == grids[0].size(); }))
                    // Adjacent squares are the same size; the schemas want all 4 or all 6 (adx318.xsd, GridSquareList4or6).
                    diagValue(Severity::Warning, sp, vEnd,
                              trf("{field} {value} mixes 4- and 6-character locators; adjacent squares are all one size.",
                                  {{"field", sp.name}, {"value", snippet(v)}}), "vucc-grids");
                else if (ok && !vuccAdjacent(grids))
                    diagValue(Severity::Warning, sp, vEnd,
                              trf("{field} {value}: the locators are not adjacent (two side by side, or four in a square).",
                                  {{"field", sp.name}, {"value", snippet(v)}}), "vucc-grids");
            }
            break;
        }
        case DataType::Location:
            if (const char *why = locationProblem(v)) {
                bad(Severity::Error, tr(why));
            } else if (fd) {  // LAT and MY_LAT are latitudes (N, S); LON and MY_LON longitudes (E, W)
                bool lat = sp.name == "LAT" || sp.name == "MY_LAT", lon = sp.name == "LON" || sp.name == "MY_LON";
                unsigned char x = up((unsigned char)v[0]);
                if (lat && x != 'N' && x != 'S')
                    bad(Severity::Error, trf("{field} is a latitude, so it starts with N or S", {{"field", sp.name}}), "lat-lon");
                if (lon && x != 'E' && x != 'W')
                    bad(Severity::Error, trf("{field} is a longitude, so it starts with E or W", {{"field", sp.name}}), "lat-lon");
            }
            break;
        case DataType::IOTARefNo:
            if (!isIota(v)) bad(Severity::Error, tr("expected CC-XXX, e.g. NA-001 (continent, dash, 3 digits)"));
            break;
        case DataType::POTARef:
            if (!isPotaRef(v)) bad(Severity::Error, tr("expected a park reference such as K-5033 or VE-5082@CA-AB"));
            break;
        case DataType::POTARefList:
            for (std::string_view p : split(v, ','))
                if (!isPotaRef(p)) {
                    bad(Severity::Error, trf("'{item}' is not a park reference such as K-5033", {{"item", snippet(p)}}));
                    break;
                }
            break;
        case DataType::SOTARef:
            if (!isSotaRef(v)) bad(Severity::Warning, tr("expected a SOTA reference such as W2/WE-003 or G/LD-003"));
            break;
        case DataType::WWFFRef:
            if (!isWwffRef(v)) bad(Severity::Error, tr("expected a WWFF reference such as KFF-4655"));
            break;
        case DataType::CreditList:
        case DataType::AwardList: {
            const EnumDef *credit = findEnum("Credit"), *award = findEnum("Award"), *medium = findEnum("QSL_Medium");
            for (std::string_view item : split(v, ',')) {
                size_t colon = item.find(':');
                std::string_view name = item.substr(0, colon);
                if (credit && findEnumValue(*credit, name)) {
                } else if (award && findEnumValue(*award, name)) {
                    diagValue(Severity::Warning, sp, vEnd, trf("'{value}' is an Award value; AwardList is import-only. Use Credit values.",
                                                               {{"value", std::string(name)}}), "import-only");
                    annotate("import-only", sp.name);
                } else {
                    bad(Severity::Error, trf("'{item}' is not a Credit value", {{"item", snippet(name)}}));
                    break;
                }
                if (colon != npos && medium) {
                    for (std::string_view m : split(item.substr(colon + 1), '&'))
                        if (!findEnumValue(*medium, m)) {
                            bad(Severity::Error, trf("'{item}' is not a QSL_Medium (CARD, EQSL, LOTW)", {{"item", snippet(m)}}));
                            break;
                        }
                }
            }
            break;
        }
        case DataType::SponsoredAwardList: {
            const EnumDef *sponsors = findEnum("Award_Sponsor");
            for (std::string_view item : split(v, ',')) {
                bool ok = false;
                for (size_t i = 0; sponsors && i < sponsors->count; ++i)
                    ok |= startsWithNoCase(item, sponsors->values[i].value) && item.size() > std::strlen(sponsors->values[i].value);
                if (!ok) {
                    bad(Severity::Warning, trf("'{item}' does not start with a sponsor such as ARRL_ or CQ_", {{"item", snippet(item)}}));
                    break;
                }
                // §III.B.24: SPONSOR_PROGRAM_AWARD; the sponsor names the rest, but not its shape.
                std::string_view rest = item.substr(item.find('_') + 1);
                size_t us = rest.find('_');
                if (us == npos || us == 0 || us + 1 >= rest.size() || rest.find_first_of(" ,") != npos) {
                    bad(Severity::Warning,
                        trf("'{item}' is not SPONSOR_PROGRAM_AWARD, such as ADIF_CENTURY_BASIC (§III.B.24)", {{"item", snippet(item)}}));
                    break;
                }
            }
            break;
        }
        default:
            checkChars(sp, v, vEnd, false);
            break;
    }

    // String-typed fields with a suggested list (CONTEST_ID, SUBMODE).
    if (fd && fd->enumeration && type != DataType::Enumeration && type != DataType::CreditList &&
        type != DataType::SponsoredAwardList)
        checkEnumeration(sp, v, vEnd, *fd, false, f);
}

// SecondaryAdministrativeSubdivisionListAlt (§III.A, §III.B.23): "enumeration-name:enumeration-code"
// items separated by ';', each enumeration-name at most once, e.g. NZ_Regions:Hawkes Bay/Wairoa.
void Linter::checkSubdivisionAlt(const Spec &sp, std::string_view v, size_t vEnd, const Fields &f) {
    const EnumDef *alt = findEnum("Secondary_Administrative_Subdivision_Alt");
    std::string dxcc(value(f, sp.name == "MY_CNTY_ALT" ? "MY_DXCC" : "DXCC"));
    while (dxcc.size() > 1 && dxcc[0] == '0') dxcc.erase(0, 1);
    std::set<std::string> names;
    for (std::string_view item : split(v, ';')) {
        size_t colon = item.find(':');
        if (colon == npos || colon == 0 || colon + 1 >= item.size()) {
            diagValue(Severity::Error, sp, vEnd,
                      trf("'{item}' in {field} is not enumeration-name:code, such as NZ_Regions:Hawkes Bay/Wairoa (§III.A).",
                          {{"item", snippet(item)}, {"field", sp.name}}), "type-subdivision-alt");
            return;
        }
        std::string_view name = item.substr(0, colon);
        if (!names.insert(upper(name)).second) {
            diagValue(Severity::Error, sp, vEnd,
                      trf("{field} lists {name} more than once; each enumeration-name appears once (§III.A).",
                          {{"field", sp.name}, {"name", std::string(name)}}), "type-subdivision-alt");
            return;
        }
        if (!alt) continue;
        const char *scope = nullptr;
        bool known = false;
        for (size_t i = 0; i < alt->count && !known; ++i) {
            std::string_view c = alt->values[i].value;
            if (c.size() > colon && c[colon] == ':' && equalsNoCase(c.substr(0, colon), name)) known = true, scope = alt->values[i].scope;
        }
        if (!known) {
            diagValue(Severity::Info, sp, vEnd, trf("ADIF {spec} lists no {name} codes (§III.B.23).",
                                                    {{"spec", specVersion()}, {"name", std::string(name)}}), "subdivision-alt");
        } else if (!dxcc.empty() && scope && dxcc != scope) {
            const char *country = dxccEntityName(scope);
            diagValue(Severity::Warning, sp, vEnd,
                      trf("{name} codes are for {entity}, not DXCC {code} (§III.B.23).",
                          {{"name", std::string(name)},
                           {"entity", country ? trf("DXCC {code} ({country})", {{"code", scope}, {"country", titleCase(country)}})
                                              : trf("DXCC {code}", {{"code", scope}})},
                           {"code", dxcc}}), "subdivision-alt");
        } else if (!findEnumValue(*alt, item)) {
            diagValue(Severity::Warning, sp, vEnd, trf("'{item}' is not one of ADIF's {name} codes (§III.B.23).",
                                                       {{"item", snippet(item)}, {"name", std::string(name)}}), "subdivision-alt");
        }
    }
}

// MARK: - Relations between fields

// Fields whose meaning depends on another field (their definitions; §III.A.1).
void Linter::checkRelations(const Fields &f, const std::vector<Spec> &group, const Tag *eor) {
    (void)group, (void)eor;
    auto at = [&](const char *name) -> const Spec * {
        auto it = f.find(name);
        return it == f.end() ? nullptr : it->second;
    };
    // "STATE depends on DXCC ... if STATE is exported, DXCC should be exported too" (§I.E):
    // without it the code means nothing and cannot be checked.
    // Logs often lack it in every record (QRZ.com writes MY_STATE without MY_DXCC), so one
    // note per field at its first record, counted when the file is done.
    static const char *const kDepends[][2] = {{"STATE", "DXCC"}, {"CNTY", "DXCC"}, {"MY_STATE", "MY_DXCC"}, {"MY_CNTY", "MY_DXCC"}};
    for (size_t i = 0; i < 4; ++i) {
        const char *dep = kDepends[i][0], *on = kDepends[i][1];
        const Spec *sp = at(dep);
        if (!sp || value(f, dep).empty() || !value(f, on).empty()) continue;
        if (dependsCount_[i]++) continue;
        diagValue(Severity::Info, *sp, sp->cleanE, std::string(), "depends");
        annotate("depends", on);
        dependsDiag_[i] = lastDiag_;
    }
    // GRIDSQUARE_EXT holds characters 9-12 of a locator whose first 8 are in GRIDSQUARE.
    for (auto [ext, grid] : {std::pair<const char *, const char *>{"GRIDSQUARE_EXT", "GRIDSQUARE"}, {"MY_GRIDSQUARE_EXT", "MY_GRIDSQUARE"}}) {
        const Spec *sp = at(ext);
        std::string_view g = value(f, grid);
        if (!sp || value(f, ext).empty() || g.size() == 8) continue;
        diagValue(Severity::Warning, *sp, sp->cleanE,
                  g.empty() ? trf("{field} holds characters 9 and on of a locator, so {grid} should hold the first 8; it is missing.",
                                  {{"field", ext}, {"grid", grid}})
                            : trf("{field} holds characters 9 and on of a locator, so {grid} should hold the first 8; it has {n}.",
                                  {{"field", ext}, {"grid", grid}, {"n", std::to_string(g.size())}}), "grid-ext-base");
    }
    // "If both GRIDSQUARE and VUCC_GRIDS are exported in a QSO record, the locator in GRIDSQUARE
    // should be consistent with the locators in VUCC_GRIDS" (§III.A.1).
    for (auto [vucc, grid] : {std::pair<const char *, const char *>{"VUCC_GRIDS", "GRIDSQUARE"}, {"MY_VUCC_GRIDS", "MY_GRIDSQUARE"}}) {
        std::string_view list = value(f, vucc), g = value(f, grid);
        if (list.empty() || !isGridSquare(g)) continue;
        bool consistent = false, valid = true;
        for (std::string_view item : split(list, ',')) {
            valid &= isGridSquare(item);
            size_t n = std::min(item.size(), g.size());
            consistent |= equalsNoCase(item.substr(0, n), g.substr(0, n));
        }
        if (!valid || consistent) continue;
        const Spec *sp = at(grid);
        diagValue(Severity::Warning, *sp, sp->cleanE,
                  trf("{grid} {value} is not in {list}; the two should agree (§III.A.1).",
                      {{"grid", grid}, {"value", std::string(g)}, {"list", std::string(vucc) + " " + snippet(list)}}), "grid-agree");
    }
    // QSL dates: "date QSL received (only valid if QSL_RCVD is Y, I, or V)", "date QSL sent
    // (only valid if QSL_SENT is Y, Q, or I)"; each status defaults to N.
    static const struct { const char *date, *status, *allowed, *words; } kQsl[] = {
        {"QSLRDATE", "QSL_RCVD", "YIV", N_("Y, I or V")},           {"QSLSDATE", "QSL_SENT", "YQI", N_("Y, Q or I")},
        {"LOTW_QSLRDATE", "LOTW_QSL_RCVD", "YIV", N_("Y, I or V")}, {"LOTW_QSLSDATE", "LOTW_QSL_SENT", "YQI", N_("Y, Q or I")},
        {"EQSL_QSLRDATE", "EQSL_QSL_RCVD", "YIV", N_("Y, I or V")}, {"EQSL_QSLSDATE", "EQSL_QSL_SENT", "YQI", N_("Y, Q or I")},
        {"DCL_QSLRDATE", "DCL_QSL_RCVD", "YIV", N_("Y, I or V")},   {"DCL_QSLSDATE", "DCL_QSL_SENT", "YQI", N_("Y, Q or I")},
    };
    for (const auto &q : kQsl) {
        const Spec *sp = at(q.date);
        if (!sp || value(f, q.date).empty()) continue;
        std::string status = upper(value(f, q.status));
        if (status.size() == 1 && std::strchr(q.allowed, status[0])) continue;
        diagValue(Severity::Warning, *sp, sp->cleanE,
                  status.empty() ? trf("{date} is only valid when {status} is {allowed}; here it is N (the default: {status} is missing).",
                                       {{"date", q.date}, {"status", q.status}, {"allowed", tr(q.words)}})
                                 : trf("{date} is only valid when {status} is {allowed}; here it is {value}.",
                                       {{"date", q.date}, {"status", q.status}, {"allowed", tr(q.words)}, {"value", status}}), "qsl-date");
        annotate("qsl-date", q.status);
    }
}

void Linter::checkFreqInBand(const Fields &f, const char *freqName, const char *bandName) {
    std::string_view band = value(f, bandName), freq = value(f, freqName);
    if (band.empty() || freq.empty()) return;
    const BandDef *b = findBand(band);
    double mhz = 0;
    if (!b || !parseNumber(freq, &mhz)) return;
    // Band edges are inclusive; the tolerance absorbs binary rounding of decimal MHz values.
    const double kTolMHz = 1e-9;
    if (mhz < b->lowerMHz - kTolMHz || mhz > b->upperMHz + kTolMHz) {
        const Spec *sp = f.at(freqName);
        diagValue(Severity::Warning, *sp, sp->cleanE,
                  trf("{freqField} {freq} MHz is outside {bandField} {band} ({low}-{high} MHz).",
                      {{"freqField", freqName}, {"freq", std::string(freq)}, {"bandField", bandName}, {"band", b->name},
                       {"low", fmtNumber(b->lowerMHz)}, {"high", fmtNumber(b->upperMHz)}}), "freq-band");
        // Written in kHz (14074 for 14.074 MHz)? Otherwise BAND follows FREQ.
        double inMHz = mhz / 1000;
        if (inMHz >= b->lowerMHz - kTolMHz && inMHz <= b->upperMHz + kTolMHz)
            annotate("freq-band", freqName, {setTo(freqName, fmtMHz(inMHz))},
                     trf("{field} {value} (it was kHz)", {{"field", freqName}, {"value", fmtMHz(inMHz)}}));
        else if (const BandDef *right = bandAt(mhz))
            annotate("freq-band", bandName, {setTo(bandName, right->name)}, std::string(bandName) + " " + right->name);
        else
            annotate("freq-band", freqName);
    }
}

}  // namespace

// MARK: - The interface

size_t measureLength(std::string_view data, LengthUnit unit, bool utf8) {
    if (unit == LengthUnit::Bytes || !utf8) return data.size();
    size_t count = 0;
    for (unsigned char c : data) count += !isUtf8Continuation(c);
    return count;
}

bool parseAdifNumber(std::string_view v, double *out) { return parseNumber(v, out); }
bool isAdifGridSquare(std::string_view v) { return isGridSquare(v); }
bool isAdifWwffRef(std::string_view v) { return isWwffRef(v); }
bool isAdifSotaRef(std::string_view v) { return isSotaRef(v); }

const char *severityName(Severity s) {
    switch (s) {
        case Severity::Error: return "error";
        case Severity::Warning: return "warning";
        case Severity::Info: return "note";
    }
    return "note";
}

// ADIF_VER from an ADI file's header (§IV.A.3): text not starting with '<', up to <EOH>.
std::string declaredAdiVersion(std::string_view t) {
    if (t.compare(0, 3, "\xEF\xBB\xBF") == 0) t.remove_prefix(3);
    if (t.empty() || t[0] == '<') return "";
    std::string head(t.substr(0, std::min<size_t>(t.size(), 1 << 20)));
    for (char &c : head) c = (char)up((unsigned char)c);
    size_t eoh = head.find("<EOH>");
    size_t at = head.find("<ADIF_VER:");
    if (at == npos || (eoh != npos && at > eoh)) return "";
    size_t p = at + 10, len = 0;
    while (p < head.size() && isDigit((unsigned char)head[p]) && len < 100) len = len * 10 + (size_t)(head[p++] - '0');
    size_t gt = head.find('>', p);
    if (gt == npos || gt > p + 2) return "";
    std::string_view v = t.substr(gt + 1, std::min(len, t.size() - gt - 1));
    while (!v.empty() && isWs((unsigned char)v.back())) v.remove_suffix(1);
    while (!v.empty() && isWs((unsigned char)v.front())) v.remove_prefix(1);
    return std::string(v);
}

LintResult lint(std::string_view text, const LintOptions &options) {
    std::string declared = declaredAdiVersion(text);
    size_t version = options.specVersion != kNoPos ? options.specVersion : specVersionIndex();
    bool fromFile = false;
    if (options.fileVersion) {
        size_t v = findSpecVersion(declared);
        if (v != SIZE_MAX) version = v, fromFile = true;
    }
    SpecVersionScope scope(version);
    Linter linter(text, options);
    // A version newer than this build's has its own note ("The file declares ADIF 3.1.9...").
    linter.noteVersion = options.fileVersion && !fromFile && !(declared.size() == 5 && compareNoCase(declared, specVersion()) > 0);
    LintResult r = linter.run();
    r.checkedVersion = specVersion();
    r.declaredVersion = std::move(declared);
    return r;
}

std::string applyFixes(std::string_view text, const std::vector<LengthFix> &fixes) {
    std::string out;
    out.reserve(text.size() + fixes.size());
    size_t pos = 0;
    for (const LengthFix &f : fixes) {
        if (f.start < pos || f.end > text.size() || f.end < f.start) continue;  // defensive: skip overlaps
        out.append(text.substr(pos, f.start - pos));
        out.append(f.digits);
        pos = f.end;
    }
    out.append(text.substr(pos));
    return out;
}

}  // namespace adif
