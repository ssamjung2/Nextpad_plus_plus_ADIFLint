// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The ADIF specification's lookups: see adif_spec.h (the tables are generated, in adif_spec_tables.cpp). Its parts: the version in
// use, the case-insensitive comparison, the lookups, and the data types' indicators and names.
#include "adif_spec.h"

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstring>

namespace adif {

// MARK: - The version in use

namespace {
std::atomic<size_t> gVersion{SIZE_MAX};  // SIZE_MAX: the newest
thread_local size_t tVersion = SIZE_MAX;  // this thread's SpecVersionScope, SIZE_MAX: none
}

size_t newestSpecVersion() {
    size_t n = 0;
    specVersions(&n);
    return n - 1;
}

void useSpecVersion(size_t index) { gVersion = index < newestSpecVersion() ? index : SIZE_MAX; }

size_t specVersionIndex() {
    if (tVersion != SIZE_MAX) return tVersion;
    size_t v = gVersion;
    return v == SIZE_MAX ? newestSpecVersion() : v;
}

SpecVersionScope::SpecVersionScope(size_t index) : saved_(tVersion) {
    tVersion = index <= newestSpecVersion() ? index : SIZE_MAX;
}

SpecVersionScope::~SpecVersionScope() { tVersion = saved_; }

const char *specVersion() {
    size_t n = 0;
    return specVersions(&n)[specVersionIndex()].name;
}

const char *specDate() {
    size_t n = 0;
    const char *d = specVersions(&n)[specVersionIndex()].date;
    return d ? d : "";
}

size_t findSpecVersion(std::string_view name) {
    size_t n = 0;
    const SpecVersion *v = specVersions(&n);
    for (size_t i = 0; i < n; ++i)
        if (name == v[i].name) return i;
    return SIZE_MAX;
}

bool inSpecVersion(unsigned versions) { return (versions >> specVersionIndex()) & 1u; }

const char *firstSpecVersion(unsigned versions) {
    size_t n = 0;
    const SpecVersion *v = specVersions(&n);
    for (size_t i = 0; i < n; ++i)
        if ((versions >> i) & 1u) return v[i].name;
    return nullptr;
}

DataType fieldType(const FieldDef &f) {
    size_t n = 0;
    const FieldTypeVariant *t = fieldTypeVariants(&n);
    for (size_t i = 0; i < n; ++i)
        if (inSpecVersion(t[i].versions) && std::strcmp(t[i].field, f.name) == 0) return t[i].type;
    return f.type;
}

bool fieldImportOnly(const FieldDef &f) { return inSpecVersion(f.importOnlyIn); }
bool valueImportOnly(const EnumValue &v) { return inSpecVersion(v.importOnlyIn); }

bool dataTypeInSpecVersion(DataType t) {
    size_t n = 0;
    const DataTypeVersions *d = dataTypeVersions(&n);
    for (size_t i = 0; i < n; ++i)
        if (d[i].type == t) return inSpecVersion(d[i].versions);
    return true;
}

// MARK: - Case-insensitive comparison

static inline unsigned char upperAscii(unsigned char c) {
    return (c >= 'a' && c <= 'z') ? (unsigned char)(c - 'a' + 'A') : c;
}

int compareNoCase(std::string_view a, std::string_view b) {
    size_t n = std::min(a.size(), b.size());
    for (size_t i = 0; i < n; ++i) {
        unsigned char x = upperAscii((unsigned char)a[i]);
        unsigned char y = upperAscii((unsigned char)b[i]);
        if (x != y) return x < y ? -1 : 1;
    }
    if (a.size() == b.size()) return 0;
    return a.size() < b.size() ? -1 : 1;
}

bool equalsNoCase(std::string_view a, std::string_view b) {
    return a.size() == b.size() && compareNoCase(a, b) == 0;
}

// MARK: - Lookups

const FieldDef *findField(std::string_view name) {
    size_t n = 0;
    const FieldDef *t = fieldTable(&n);
    const FieldDef *end = t + n;
    const FieldDef *it = std::lower_bound(t, end, name, [](const FieldDef &f, std::string_view key) {
        return compareNoCase(f.name, key) < 0;
    });
    return (it != end && compareNoCase(it->name, name) == 0) ? it : nullptr;
}

const EnumDef *findEnum(std::string_view name) {
    size_t n = 0;
    const EnumDef *t = enumTable(&n);
    for (size_t i = 0; i < n; ++i)
        if (equalsNoCase(t[i].name, name)) return &t[i];
    return nullptr;
}

const EnumValue *findEnumValue(const EnumDef &e, std::string_view value, std::string_view scope) {
    const EnumValue *end = e.values + e.count;
    const EnumValue *it = std::lower_bound(e.values, end, value, [](const EnumValue &v, std::string_view key) {
        return compareNoCase(v.value, key) < 0;
    });
    for (; it != end && compareNoCase(it->value, value) == 0; ++it) {
        if (!inSpecVersion(it->versions)) continue;
        if (scope.empty() || (it->scope && equalsNoCase(it->scope, scope))) return it;
    }
    return nullptr;
}

std::pair<const EnumValue *, const EnumValue *> enumValueRows(const EnumDef &e, std::string_view value) {
    const EnumValue *end = e.values + e.count;
    const EnumValue *first = std::lower_bound(e.values, end, value, [](const EnumValue &v, std::string_view key) {
        return compareNoCase(v.value, key) < 0;
    });
    const EnumValue *last = first;
    while (last != end && compareNoCase(last->value, value) == 0) ++last;
    return {first, last};
}

bool validOn(const EnumValue &v, std::string_view date) {
    if (date.empty()) return true;
    if (v.from && date < std::string_view(v.from)) return false;
    return !(v.before && date >= std::string_view(v.before));
}

bool enumHasScope(const EnumDef &e, std::string_view scope) {
    for (size_t i = 0; i < e.count; ++i)
        if (e.values[i].scope && equalsNoCase(e.values[i].scope, scope)) return true;
    return false;
}

const BandDef *findBand(std::string_view name) {
    size_t n = 0;
    const BandDef *t = bandTable(&n);
    for (size_t i = 0; i < n; ++i)
        if (equalsNoCase(t[i].name, name)) return &t[i];
    return nullptr;
}

const char *dxccEntityName(std::string_view code) {
    if (code.empty() || code.size() > 4) return nullptr;
    int n = 0;
    for (char c : code) {
        if (c < '0' || c > '9') return nullptr;
        n = n * 10 + (c - '0');
    }
    size_t count = 0;
    const DxccName *t = dxccTable(&count);
    const DxccName *it = std::lower_bound(t, t + count, n, [](const DxccName &d, int key) { return d.code < key; });
    return (it != t + count && it->code == n) ? it->name : nullptr;
}

// MARK: - Data types

DataType typeFromIndicator(char c) {
    switch (upperAscii((unsigned char)c)) {
        case 'B': return DataType::Boolean;
        case 'N': return DataType::Number;
        case 'D': return DataType::Date;
        case 'T': return DataType::Time;
        case 'S': return DataType::String;
        case 'I': return DataType::IntlString;
        case 'M': return DataType::MultilineString;
        case 'G': return DataType::IntlMultilineString;
        case 'E': return DataType::Enumeration;
        case 'L': return DataType::Location;
        default: return DataType::Unknown;
    }
}

const char *typeName(DataType t) {
    switch (t) {
        case DataType::Unknown: return "Unknown";
        case DataType::AwardList: return "AwardList";
        case DataType::CreditList: return "CreditList";
        case DataType::SponsoredAwardList: return "SponsoredAwardList";
        case DataType::Boolean: return "Boolean";
        case DataType::Digit: return "Digit";
        case DataType::Integer: return "Integer";
        case DataType::Number: return "Number";
        case DataType::PositiveInteger: return "PositiveInteger";
        case DataType::Character: return "Character";
        case DataType::IntlCharacter: return "IntlCharacter";
        case DataType::Date: return "Date";
        case DataType::Time: return "Time";
        case DataType::IOTARefNo: return "IOTARefNo";
        case DataType::String: return "String";
        case DataType::IntlString: return "IntlString";
        case DataType::MultilineString: return "MultilineString";
        case DataType::IntlMultilineString: return "IntlMultilineString";
        case DataType::Enumeration: return "Enumeration";
        case DataType::GridSquare: return "GridSquare";
        case DataType::GridSquareExt: return "GridSquareExt";
        case DataType::GridSquareList: return "GridSquareList";
        case DataType::Location: return "Location";
        case DataType::POTARef: return "POTARef";
        case DataType::POTARefList: return "POTARefList";
        case DataType::SecondarySubdivisionList: return "SecondarySubdivisionList";
        case DataType::SecondaryAdministrativeSubdivisionListAlt: return "SecondaryAdministrativeSubdivisionListAlt";
        case DataType::SOTARef: return "SOTARef";
        case DataType::WWFFRef: return "WWFFRef";
    }
    return "Unknown";
}

}  // namespace adif
