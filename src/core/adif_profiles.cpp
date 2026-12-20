// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Station profiles and activations: see adif_profiles.h. Its parts: a profile's fields, facts and links; a field as typed and
// a profile's name; the profiles file read and written; and an activation's references, fields and file name.
#include "adif_profiles.h"
#include "adif_i18n.h"

#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include <algorithm>

namespace adif {
using i18n::tr;
using i18n::trf;
using i18n::trp;
namespace {

std::string upper(std::string_view s) {
    std::string o(s);
    for (char &c : o)
        if (c >= 'a' && c <= 'z') c = (char)(c - 32);
    return o;
}

std::string trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

// "US-7929, US-1234" or "US-7929 US-1234": the items, split at commas, semicolons and white space.
std::vector<std::string> items(std::string_view s) {
    std::vector<std::string> out;
    std::string cur;
    for (size_t i = 0; i <= s.size(); ++i) {
        char c = i < s.size() ? s[i] : ',';
        if (c == ',' || c == ';' || c == ' ' || c == '\t' || c == '\n' || c == '\r') {
            if (!cur.empty()) out.push_back(cur);
            cur.clear();
        } else {
            cur.push_back(c);
        }
    }
    return out;
}

std::string dashed(std::string s) {
    for (char &c : s)
        if (c == '/' || c == '\\' || c == ':') c = '-';
    return s;
}

}  // namespace

std::string StationProfile::get(std::string_view field) const {
    for (const auto &[n, v] : fields)
        if (equalsNoCase(n, field)) return v;
    return {};
}

void StationProfile::set(std::string_view field, std::string value) {
    std::string name = upper(field);
    value = trimmed(value);
    auto it = std::find_if(fields.begin(), fields.end(), [&](const auto &f) { return f.first == name; });
    if (value.empty()) {
        if (it != fields.end()) fields.erase(it);
    } else if (it != fields.end()) {
        it->second = value;
    } else {
        fields.emplace_back(name, value);
    }
}

std::string StationProfile::fact(std::string_view key) const {
    for (const auto &[k, v] : facts)
        if (equalsNoCase(k, key)) return v;
    return {};
}

void StationProfile::setFact(std::string_view key, std::string value) {
    std::string name = upper(key);
    value = trimmed(value);
    auto it = std::find_if(facts.begin(), facts.end(), [&](const auto &f) { return f.first == name; });
    if (value.empty()) {
        if (it != facts.end()) facts.erase(it);
    } else if (it != facts.end()) {
        it->second = value;
    } else {
        facts.emplace_back(name, value);
    }
}

std::string StationProfile::link(std::string_view integration) const {
    for (const auto &[k, v] : links)
        if (k == integration) return v;
    return {};
}

void StationProfile::setLink(std::string_view integration, std::string account) {
    account = trimmed(account);
    auto it = std::find_if(links.begin(), links.end(), [&](const auto &l) { return l.first == integration; });
    if (account.empty()) {
        if (it != links.end()) links.erase(it);
    } else if (it != links.end()) {
        it->second = account;
    } else {
        links.emplace_back(std::string(integration), account);
    }
}

namespace {

// "qrz-logbook" as a field name's end, QRZ_LOGBOOK, and back.
std::string linkField(std::string_view integration) {
    std::string s = "APP_ADIFLINT_LINK_" + upper(integration);
    for (char &c : s)
        if (c == '-') c = '_';
    return s;
}

std::string linkIntegration(std::string_view fieldEnd) {
    std::string s(fieldEnd);
    for (char &c : s) c = c == '_' ? '-' : (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c;
    return s;
}

}  // namespace

std::string normalizeProfileField(std::string_view field, std::string_view typed, std::string *problem) {
    std::string v = trimmed(typed), name = upper(field);
    problem->clear();
    if (name == "STATION_CALLSIGN" || name == "OPERATOR" || name == "MY_STATE") v = upper(v);
    double watts = 0;
    if (name == "MY_GRIDSQUARE" && !v.empty() && !isAdifGridSquare(v))
        *problem = tr("A grid is a 4, 6 or 8 character Maidenhead locator, such as EN52 or EN52wa.");
    else if (name == "TX_PWR" && !v.empty() && !parseAdifNumber(v, &watts))
        *problem = tr("Power is a number of watts, such as 5 or 100.");
    if (name == "MY_GRIDSQUARE" && v.size() >= 4) {
        for (size_t i = 0; i < 2; ++i) v[i] = (char)std::toupper((unsigned char)v[i]);
        for (size_t i = 4; i < v.size() && i < 6; ++i) v[i] = (char)std::tolower((unsigned char)v[i]);
    }
    return v;
}

std::string profileNameProblem(const std::vector<StationProfile> &profiles, size_t index, std::string_view name) {
    std::string n = trimmed(name);
    if (n.empty()) return tr("A profile needs a name.");
    for (size_t i = 0; i < profiles.size(); ++i)
        if (i != index && profiles[i].name == n) return trf("Another profile is called {name}.", {{"name", n}});
    return {};
}

std::string newProfileName(const std::vector<StationProfile> &profiles) {
    for (int n = (int)profiles.size() + 1;; ++n) {
        std::string name = trf("Profile {n}", {{"n", std::to_string(n)}});
        if (std::none_of(profiles.begin(), profiles.end(), [&](const StationProfile &p) { return p.name == name; })) return name;
    }
}

std::vector<StationProfile> parseProfiles(std::string_view text) {
    LintOptions opt;
    opt.buildModel = true;
    opt.maxDiagnostics = 0;
    LintResult r = lint(text, opt);
    std::vector<StationProfile> out;
    for (const Record &rec : records(text, r.model)) {
        StationProfile p;
        for (const auto &[name, value] : rec.fields) {
            std::string n = upper(name);
            if (n == "APP_ADIFLINT_PROFILE") p.name = trimmed(value);
            else if (n == "APP_ADIFLINT_TQSL") p.tqslLocation = trimmed(value);
            else if (n == "APP_ADIFLINT_TQSL_CALL") p.tqslCall = upper(trimmed(value));
            else if (n == "APP_ADIFLINT_TQSL_SERIAL") p.tqslSerial = trimmed(value);
            else if (n.rfind("APP_ADIFLINT_FACT_", 0) == 0) p.setFact(n.substr(18), std::string(value));
            else if (n.rfind("APP_ADIFLINT_LINK_", 0) == 0 && n.size() > 18) p.setLink(linkIntegration(n.substr(18)), std::string(value));
            else if (!value.empty()) p.fields.emplace_back(n, value);
        }
        if (!p.name.empty()) out.push_back(std::move(p));
    }
    return out;
}

std::string profilesText(const std::vector<StationProfile> &profiles, std::string_view programVersion,
                         std::string_view utcTimestamp) {
    std::string out = "ADIF Lint station profiles: one record per profile, named by APP_ADIFLINT_PROFILE.\n";
    out += makeSpecifier("ADIF_VER", specVersion(), LengthUnit::Bytes, false) + "\n";
    out += makeSpecifier("PROGRAMID", "ADIF Lint", LengthUnit::Bytes, false) + "\n";
    out += makeSpecifier("PROGRAMVERSION", programVersion, LengthUnit::Bytes, false) + "\n";
    out += makeSpecifier("CREATED_TIMESTAMP", utcTimestamp, LengthUnit::Bytes, false) + "\n";
    out += "<EOH>\n";
    for (const StationProfile &p : profiles) {
        FieldList fields{{"APP_ADIFLINT_PROFILE", p.name}};
        fields.insert(fields.end(), p.fields.begin(), p.fields.end());
        if (!p.tqslLocation.empty()) fields.emplace_back("APP_ADIFLINT_TQSL", p.tqslLocation);
        if (!p.tqslCall.empty()) fields.emplace_back("APP_ADIFLINT_TQSL_CALL", p.tqslCall);
        if (!p.tqslSerial.empty()) fields.emplace_back("APP_ADIFLINT_TQSL_SERIAL", p.tqslSerial);
        for (const auto &[key, value] : p.facts) fields.emplace_back("APP_ADIFLINT_FACT_" + key, value);
        for (const auto &[integration, account] : p.links) fields.emplace_back(linkField(integration), account);
        out += buildRecord(fields, Layout::RecordPerLine, "\n", LengthUnit::Characters, true).text;
    }
    return out;
}

std::vector<std::string> parseReferences(Program p, std::string_view typed, std::vector<std::string> *bad, std::string *why) {
    std::vector<std::string> refs;
    for (const std::string &item : items(typed)) {
        std::string ref = upper(trimmed(item));
        if (ref.empty() || std::find(refs.begin(), refs.end(), ref) != refs.end()) continue;
        bool ok = p == Program::POTA ? isPotaRef(ref) : p == Program::WWFF ? isAdifWwffRef(ref) : isAdifSotaRef(ref);
        if (ok) refs.push_back(ref);
        else if (bad) bad->push_back(ref);
    }
    if (why) {
        why->clear();
        if (bad && !bad->empty())
            *why = trf("Not a {program} reference: {ref} (e.g. {example})",
                       {{"program", programName(p)},
                        {"ref", bad->front()},
                        {"example", p == Program::POTA ? "US-7929" : p == Program::WWFF ? "KFF-1234" : "W7A/AE-001"}});
        else if (p != Program::POTA && refs.size() > 1)
            *why = trf("{program} takes one reference per log ({field} holds one).",
                       {{"program", programName(p)}, {"field", p == Program::WWFF ? "MY_WWFF_REF" : "MY_SOTA_REF"}});
        else if (refs.empty())
            *why = tr("Type the reference you're activating.");
    }
    return refs;
}

FieldList activationFields(Program p, const std::vector<std::string> &refs) {
    if (refs.empty()) return {};
    std::string list;
    for (const std::string &r : refs) list += (list.empty() ? "" : ",") + r;
    switch (p) {
        case Program::POTA: return {{"MY_SIG", "POTA"}, {"MY_SIG_INFO", list}, {"MY_POTA_REF", list}};
        case Program::WWFF: return {{"MY_SIG", "WWFF"}, {"MY_SIG_INFO", refs.front()}, {"MY_WWFF_REF", refs.front()}};
        case Program::SOTA: return {{"MY_SOTA_REF", refs.front()}};
    }
    return {};
}

std::string activationFileName(Program p, std::string_view call, const std::vector<std::string> &refs, std::string_view date) {
    std::string c = call.empty() ? std::string("NOCALL") : dashed(upper(call));
    std::string joined;
    for (const std::string &r : refs) joined += (joined.empty() ? "" : "+") + dashed(r);
    switch (p) {
        case Program::POTA: return c + "@" + joined + "-" + std::string(date) + ".adi";
        case Program::WWFF: return c + " @ " + joined + " " + std::string(date) + ".adi";
        case Program::SOTA: return c + "_" + joined + "_" + std::string(date) + ".adi";
    }
    return c + "_" + std::string(date) + ".adi";
}

FieldList overlay(const FieldList &base, const FieldList &over) {
    FieldList out = base;
    for (const auto &field : over) {
        auto it = std::find_if(out.begin(), out.end(), [&](const auto &f) { return equalsNoCase(f.first, field.first); });
        if (it != out.end()) it->second = field.second;
        else out.push_back(field);
    }
    return out;
}

}  // namespace adif
