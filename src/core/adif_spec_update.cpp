// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A newer ADIF version, read at run time: see adif_spec_update.h. This file also holds the table accessors adif_spec.h
// declares (fieldTable, enumTable, bandTable, specVersions, dataTypeVersions): the generated ones (builtin...), or, once
// a newer version is installed, tables holding it too. Its parts: the merged tables and their helpers, the accessors, and
// the export read, compared and installed.
#include "adif_spec_update.h"

#include "adif_json.h"
#include "adif_spec.h"

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <map>
#include <memory>

namespace adif {

// The generated tables (adif_spec_tables.cpp).
const FieldDef *builtinFieldTable(size_t *count);
const EnumDef *builtinEnumTable(size_t *count);
const BandDef *builtinBandTable(size_t version, size_t *count);
const SpecVersion *builtinSpecVersions(size_t *count);
const DataTypeVersions *builtinDataTypeVersions(size_t *count);

// MARK: - The merged tables

namespace {

// The tables with a newer version in them. Built once, never freed: what a lookup returned stays valid.
struct Merged {
    std::deque<std::string> strings;
    const char *keep(const std::string &s) {
        strings.push_back(s);
        return strings.back().c_str();
    }
    std::vector<SpecVersion> versions;
    std::vector<FieldDef> fields;
    std::deque<std::vector<EnumValue>> values;
    std::vector<EnumDef> enums;
    std::vector<BandDef> bands;  // the new version's
    std::vector<DataTypeVersions> dataTypes;
    size_t index = 0;  // the new version's
    specupdate::Export source;
};
std::atomic<const Merged *> gMerged{nullptr};

size_t builtinCount() {
    size_t n = 0;
    builtinSpecVersions(&n);
    return n;
}

bool numbers(std::string_view v, int out[3]) {
    int k = 0;
    size_t i = 0;
    while (k < 3) {
        if (i >= v.size() || v[i] < '0' || v[i] > '9') return false;
        int n = 0;
        while (i < v.size() && v[i] >= '0' && v[i] <= '9') n = n * 10 + (v[i++] - '0');
        out[k++] = n;
        if (k < 3) {
            if (i >= v.size() || v[i] != '.') return false;
            ++i;
        }
    }
    return i == v.size();
}

DataType typeNamed(std::string_view name) {
    for (int t = 1; t <= (int)DataType::WWFFRef; ++t)
        if (equalsNoCase(typeName((DataType)t), name)) return (DataType)t;
    return DataType::Unknown;
}

std::string text(const json::Value &record, std::string_view column) {
    const json::Value *v = record.get(column);
    if (!v) return {};
    if (v->isString()) return v->text;
    if (v->isNumber()) {
        char buf[32];
        std::snprintf(buf, sizeof buf, "%.10g", v->number);
        return buf;
    }
    if (v->type == json::Value::Type::Bool) return v->boolean ? "true" : "false";
    return {};
}
bool yes(const std::string &s) { return equalsNoCase(s, "true") || equalsNoCase(s, "Y") || equalsNoCase(s, "yes"); }
std::string trimmed(std::string s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string::npos ? std::string() : s.substr(b, e - b + 1);
}

// The column holding each enumeration's values, and the one scoping them (as tools/gen_spec_tables.py reads them); an
// enumeration not listed: its second column.
struct EnumColumns {
    const char *name, *value, *scope;
};
const EnumColumns kEnumColumns[] = {
    {"Ant_Path", "Abbreviation", nullptr},  {"ARRL_Section", "Abbreviation", nullptr},  {"Award", "Award", nullptr},
    {"Award_Sponsor", "Sponsor", nullptr},  {"Band", "Band", nullptr},                   {"Contest_ID", "Contest-ID", nullptr},
    {"Continent", "Abbreviation", nullptr}, {"Credit", "Credit For", nullptr},          {"DXCC_Entity_Code", "Entity Code", nullptr},
    {"EQSL_AG", "Status", nullptr},          {"Mode", "Mode", nullptr},                  {"Morse_Key_Type", "Abbreviation", nullptr},
    {"Primary_Administrative_Subdivision", "Code", "DXCC Entity Code"},                   {"Propagation_Mode", "Enumeration", nullptr},
    {"QSL_Medium", "Medium", nullptr},      {"QSL_Rcvd", "Status", nullptr},             {"QSL_Sent", "Status", nullptr},
    {"QSL_Via", "Via", nullptr},            {"QSO_Complete", "Abbreviation", nullptr},  {"QSO_Download_Status", "Status", nullptr},
    {"QSO_Upload_Status", "Status", nullptr}, {"Region", "Region Entity Code", "DXCC Entity Code"},
    {"Secondary_Administrative_Subdivision", "Code", "DXCC Entity Code"},
    {"Secondary_Administrative_Subdivision_Alt", "Code", "DXCC Entity Code"},  {"Submode", "Submode", "Mode"},
};

const FieldDef *builtinField(std::string_view name) {
    size_t n = 0;
    const FieldDef *t = builtinFieldTable(&n);
    for (size_t i = 0; i < n; ++i)
        if (equalsNoCase(t[i].name, name)) return &t[i];
    return nullptr;
}
const EnumDef *builtinEnum(std::string_view name) {
    size_t n = 0;
    const EnumDef *t = builtinEnumTable(&n);
    for (size_t i = 0; i < n; ++i)
        if (equalsNoCase(t[i].name, name)) return &t[i];
    return nullptr;
}
// The newest built-in version has the value (with this scope, when one is given).
bool builtinHasValue(const EnumDef &e, const std::string &value, const std::string &scope) {
    unsigned newest = 1u << (builtinCount() - 1);
    for (size_t i = 0; i < e.count; ++i) {
        const EnumValue &v = e.values[i];
        if (!(v.versions & newest) || !equalsNoCase(v.value, value)) continue;
        if (scope.empty() || (v.scope && equalsNoCase(v.scope, scope))) return true;
    }
    return false;
}
const specupdate::ExportEnum *exportEnum(const specupdate::Export &x, std::string_view name) {
    for (const specupdate::ExportEnum &e : x.enumerations)
        if (equalsNoCase(e.name, name)) return &e;
    return nullptr;
}

}  // namespace

// MARK: - The accessors

const FieldDef *fieldTable(size_t *count) {
    if (const Merged *m = gMerged.load()) {
        *count = m->fields.size();
        return m->fields.data();
    }
    return builtinFieldTable(count);
}

const EnumDef *enumTable(size_t *count) {
    if (const Merged *m = gMerged.load()) {
        *count = m->enums.size();
        return m->enums.data();
    }
    return builtinEnumTable(count);
}

const BandDef *bandTable(size_t *count) {
    size_t v = specVersionIndex();
    const Merged *m = gMerged.load();
    if (m && v == m->index) {
        *count = m->bands.size();
        return m->bands.data();
    }
    return builtinBandTable(std::min(v, builtinCount() - 1), count);
}

const SpecVersion *specVersions(size_t *count) {
    if (const Merged *m = gMerged.load()) {
        *count = m->versions.size();
        return m->versions.data();
    }
    return builtinSpecVersions(count);
}

const DataTypeVersions *dataTypeVersions(size_t *count) {
    if (const Merged *m = gMerged.load()) {
        *count = m->dataTypes.size();
        return m->dataTypes.data();
    }
    return builtinDataTypeVersions(count);
}

// MARK: - The export read, compared and installed

namespace specupdate {

std::string releaseVersion(std::string_view t) {
    std::string s = trimmed(std::string(t));
    if (s.size() != 3 || !std::all_of(s.begin(), s.end(), [](char c) { return c >= '0' && c <= '9'; })) return {};
    return std::string(1, s[0]) + "." + s[1] + "." + s[2];
}

int compareVersions(std::string_view a, std::string_view b) {
    int x[3], y[3];
    bool ax = numbers(a, x), by = numbers(b, y);
    if (!ax || !by) return ax == by ? 0 : ax ? 1 : -1;
    for (int i = 0; i < 3; ++i)
        if (x[i] != y[i]) return x[i] < y[i] ? -1 : 1;
    return 0;
}

std::string newestBuiltin() {
    size_t n = 0;
    const SpecVersion *v = builtinSpecVersions(&n);
    return v[n - 1].name;
}

bool parseExport(std::string_view jsonText, Export *out, std::string *why) {
    json::Value root;
    std::string problem;
    if (!json::parse(jsonText, &root, &problem, 2'000'000) || !root.isObject()) {
        if (why) *why = "not JSON: " + problem;
        return false;
    }
    const json::Value *adifRoot = root.get("Adif");
    if (!adifRoot || !adifRoot->isObject()) {
        if (why) *why = "not an ADIF export (no \"Adif\")";
        return false;
    }
    Export x;
    x.version = adifRoot->str("Version"), x.status = adifRoot->str("Status"), x.date = adifRoot->str("Date"), x.created = adifRoot->str("Created");
    int v[3];
    if (!numbers(x.version, v)) {
        if (why) *why = "its version isn't X.Y.Z (\"" + x.version + "\")";
        return false;
    }
    auto records = [](const json::Value *table) -> const json::Value * {
        const json::Value *r = table && table->isObject() ? table->get("Records") : nullptr;
        return r && r->isObject() ? r : nullptr;
    };
    if (const json::Value *types = records(adifRoot->get("DataTypes")))
        for (const auto &[key, rec] : types->members)
            if (rec.isObject()) x.dataTypes.push_back(trimmed(text(rec, "Data Type Name").empty() ? key : text(rec, "Data Type Name")));
    const json::Value *fields = records(adifRoot->get("Fields"));
    if (!fields) {
        if (why) *why = "it has no Fields table";
        return false;
    }
    for (const auto &[key, rec] : fields->members) {
        if (!rec.isObject()) continue;
        ExportField f;
        f.name = trimmed(text(rec, "Field Name"));
        if (f.name.empty() || equalsNoCase(f.name, "USERDEFn")) continue;  // a pattern (USERDEF1, USERDEF2...), the code's, as the tables have it
        std::string type = text(rec, "Data Type");
        f.type = trimmed(type.substr(0, type.find(',')));
        f.enumeration = trimmed(text(rec, "Enumeration"));
        f.description = text(rec, "Description");
        f.min = trimmed(text(rec, "Minimum Value")), f.max = trimmed(text(rec, "Maximum Value"));
        f.header = yes(text(rec, "Header Field"));
        f.importOnly = yes(text(rec, "Import-only"));
        x.fields.push_back(std::move(f));
    }
    if (const json::Value *enums = adifRoot->get("Enumerations"); enums && enums->isObject())
        for (const auto &[name, table] : enums->members) {
            const json::Value *recs = records(&table);
            if (!recs) continue;
            ExportEnum e;
            e.name = name;
            std::string valueColumn, scopeColumn;
            for (const EnumColumns &c : kEnumColumns)
                if (equalsNoCase(c.name, name)) valueColumn = c.value, scopeColumn = c.scope ? c.scope : "";
            if (valueColumn.empty()) {  // not one the tables were built with: its second column
                const json::Value *header = table.get("Header");
                if (header && header->isArray() && header->items.size() > 1 && header->items[1].isString()) valueColumn = header->items[1].text;
            }
            for (const auto &[key, rec] : recs->members) {
                if (!rec.isObject()) continue;
                ExportValue val;
                val.value = trimmed(text(rec, valueColumn));
                if (val.value.empty()) continue;
                val.scope = scopeColumn.empty() ? std::string() : trimmed(text(rec, scopeColumn));
                val.meaning = text(rec, "Meaning");
                val.importOnly = yes(text(rec, "Import-only")) || yes(text(rec, "Deleted"));
                if (equalsNoCase(name, "Band")) {
                    ExportBand b;
                    b.name = val.value;
                    b.lowerMHz = std::atof(text(rec, "Lower Freq (MHz)").c_str());
                    b.upperMHz = std::atof(text(rec, "Upper Freq (MHz)").c_str());
                    if (b.upperMHz > 0) x.bands.push_back(b);
                }
                e.values.push_back(std::move(val));
            }
            x.enumerations.push_back(std::move(e));
        }
    *out = std::move(x);
    return true;
}

Delta compare(const Export &x) {
    Delta d;
    for (const std::string &t : x.dataTypes)
        if (typeNamed(t) == DataType::Unknown) d.unsupported.push_back("data type " + t);
    for (const ExportField &f : x.fields) {
        const FieldDef *b = builtinField(f.name);
        DataType t = typeNamed(f.type);
        if (!b) d.fields.push_back(f.name);
        else if (t != DataType::Unknown && t != b->type) d.unsupported.push_back(f.name + "'s data type is now " + f.type);
    }
    for (const ExportEnum &e : x.enumerations) {
        const EnumDef *b = builtinEnum(e.name);
        if (!b) {
            d.enumerations.push_back(e.name);
            continue;
        }
        for (const ExportValue &v : e.values)
            if (!builtinHasValue(*b, v.value, v.scope))
                d.values.push_back(e.name + ": " + v.value + (v.scope.empty() ? std::string() : " (" + v.scope + ")"));
    }
    size_t n = 0;
    const BandDef *bands = builtinBandTable(builtinCount() - 1, &n);
    for (const ExportBand &b : x.bands)
        if (std::none_of(bands, bands + n, [&](const BandDef &k) { return equalsNoCase(k.name, b.name); })) d.bands.push_back(b.name);
    return d;
}

bool install(const Export &x, std::string *why) {
    if (gMerged.load()) {
        if (why) *why = "a newer version is installed already";
        return false;
    }
    if (!equalsNoCase(x.status, "Released")) {
        if (why) *why = "ADIF " + x.version + " is " + (x.status.empty() ? std::string("not marked") : x.status) + ", not Released";
        return false;
    }
    if (compareVersions(x.version, newestBuiltin()) <= 0) {
        if (why) *why = "ADIF " + x.version + " is not newer than " + newestBuiltin();
        return false;
    }
    size_t builtins = builtinCount();
    if (builtins >= 31) {
        if (why) *why = "the version masks are full";
        return false;
    }
    auto m = std::make_unique<Merged>();
    m->source = x;
    m->index = builtins;
    const unsigned bit = 1u << m->index, newest = 1u << (builtins - 1);
    size_t n = 0;
    const SpecVersion *versions = builtinSpecVersions(&n);
    m->versions.assign(versions, versions + n);
    m->versions.push_back({m->keep(x.version), m->keep(x.date.substr(0, 10))});

    // Fields: each built-in one the new version has too (with its import-only mark), then its new ones.
    std::map<std::string, const ExportField *> byName;
    for (const ExportField &f : x.fields) {
        std::string upper = f.name;
        for (char &c : upper) c = (char)std::toupper((unsigned char)c);
        byName[upper] = &f;
    }
    const FieldDef *fields = builtinFieldTable(&n);
    for (size_t i = 0; i < n; ++i) {
        FieldDef f = fields[i];
        auto it = byName.find(f.name);
        if (it != byName.end() && (f.versions & newest)) {
            f.versions |= bit;
            if (it->second->importOnly) f.importOnlyIn |= bit;
        }
        m->fields.push_back(f);
    }
    for (const auto &[upper, ef] : byName) {
        if (builtinField(upper)) continue;
        FieldDef f{};
        f.name = m->keep(upper);
        f.type = typeNamed(ef->type) == DataType::Unknown ? DataType::String : typeNamed(ef->type);  // a type it doesn't know: read as text
        std::string en = ef->enumeration;
        size_t bracket = en.find('[');
        if (!en.empty()) {
            f.enumeration = m->keep(trimmed(en.substr(0, bracket)));
            if (bracket != std::string::npos) f.enumKey = m->keep(trimmed(en.substr(bracket + 1, en.find(']') - bracket - 1)));
        }
        f.header = ef->header;
        f.importOnly = ef->importOnly;
        f.hasMin = !ef->min.empty(), f.hasMax = !ef->max.empty();
        f.minValue = std::atof(ef->min.c_str()), f.maxValue = std::atof(ef->max.c_str());
        std::string brief = ef->description.substr(0, ef->description.find('\n'));
        f.description = m->keep(brief);
        f.details = m->keep(ef->description);
        f.versions = bit;
        f.importOnlyIn = ef->importOnly ? bit : 0;
        m->fields.push_back(f);
    }
    std::sort(m->fields.begin(), m->fields.end(), [](const FieldDef &a, const FieldDef &b) { return compareNoCase(a.name, b.name) < 0; });

    // Enumerations: each built-in one's values the newest built-in version has go on; then the new values, and the new
    // enumerations.
    const EnumDef *enums = builtinEnumTable(&n);
    for (size_t i = 0; i < n; ++i) {
        const EnumDef &e = enums[i];
        const ExportEnum *xe = exportEnum(x, e.name);
        std::vector<EnumValue> vals(e.values, e.values + e.count);
        for (EnumValue &v : vals) {
            if (!(v.versions & newest) || !xe) continue;
            v.versions |= bit;
            for (const ExportValue &ev : xe->values)
                if (equalsNoCase(ev.value, v.value) && (ev.scope.empty() || (v.scope && equalsNoCase(ev.scope, v.scope))) && ev.importOnly)
                    v.importOnlyIn |= bit;
        }
        if (xe)
            for (const ExportValue &ev : xe->values) {
                if (builtinHasValue(e, ev.value, ev.scope)) continue;
                EnumValue v{};
                v.value = m->keep(ev.value);
                v.scope = ev.scope.empty() ? nullptr : m->keep(ev.scope);
                v.importOnly = ev.importOnly;
                v.versions = bit;
                v.importOnlyIn = ev.importOnly ? bit : 0;
                vals.push_back(v);
            }
        std::stable_sort(vals.begin(), vals.end(), [](const EnumValue &a, const EnumValue &b) { return compareNoCase(a.value, b.value) < 0; });
        m->values.push_back(std::move(vals));
        m->enums.push_back({e.name, m->values.back().data(), m->values.back().size(), xe ? (e.versions | bit) : e.versions});
    }
    for (const ExportEnum &xe : x.enumerations) {
        if (builtinEnum(xe.name)) continue;
        std::vector<EnumValue> vals;
        for (const ExportValue &ev : xe.values) {
            EnumValue v{};
            v.value = m->keep(ev.value);
            v.scope = ev.scope.empty() ? nullptr : m->keep(ev.scope);
            v.importOnly = ev.importOnly;
            v.versions = bit;
            v.importOnlyIn = ev.importOnly ? bit : 0;
            vals.push_back(v);
        }
        std::stable_sort(vals.begin(), vals.end(), [](const EnumValue &a, const EnumValue &b) { return compareNoCase(a.value, b.value) < 0; });
        m->values.push_back(std::move(vals));
        m->enums.push_back({m->keep(xe.name), m->values.back().data(), m->values.back().size(), bit});
    }

    // Bands: the newest built-in version's, with the export's edges, and its new ones.
    const BandDef *bands = builtinBandTable(builtins - 1, &n);
    m->bands.assign(bands, bands + n);
    for (const ExportBand &b : x.bands) {
        auto it = std::find_if(m->bands.begin(), m->bands.end(), [&](const BandDef &k) { return equalsNoCase(k.name, b.name); });
        if (it != m->bands.end()) it->lowerMHz = b.lowerMHz, it->upperMHz = b.upperMHz;
        else m->bands.push_back({m->keep(b.name), b.lowerMHz, b.upperMHz});
    }
    std::sort(m->bands.begin(), m->bands.end(), [](const BandDef &a, const BandDef &b) { return a.lowerMHz < b.lowerMHz; });

    // Data types: those the newest built-in version has, and the export lists, are in it too.
    const DataTypeVersions *types = builtinDataTypeVersions(&n);
    for (size_t i = 0; i < n; ++i) {
        DataTypeVersions t = types[i];
        bool listed = x.dataTypes.empty() ||
                      std::any_of(x.dataTypes.begin(), x.dataTypes.end(), [&](const std::string &name) { return typeNamed(name) == t.type; });
        if ((t.versions & newest) && listed) t.versions |= bit;
        m->dataTypes.push_back(t);
    }
    gMerged.store(m.release());
    return true;
}

const Export *installed() {
    const Merged *m = gMerged.load();
    return m ? &m->source : nullptr;
}

}  // namespace specupdate
}  // namespace adif
