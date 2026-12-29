// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO panel's form as it shows: see adif_qsoform.h.
#include "adif_qsoform.h"

#include "adif_edit.h"
#include "adif_i18n.h"
#include "adif_upload.h"

#include <algorithm>
#include <cctype>

namespace adif::qsoform {

namespace {

std::string upperOf(std::string_view s) {
    std::string out(s);
    for (char &c : out) c = (char)std::toupper((unsigned char)c);
    return out;
}

template <size_t N>
bool in(const std::string &name, const char *const (&list)[N]) {
    return std::any_of(std::begin(list), std::end(list), [&](const char *f) { return name == f; });
}

constexpr const char *kRadio[] = {"BAND", "FREQ", "MODE", "SUBMODE", "BAND_RX", "FREQ_RX", "PROP_MODE", "SAT_NAME", "SAT_MODE"};
constexpr const char *kTime[] = {"QSO_DATE", "TIME_ON", "QSO_DATE_OFF", "TIME_OFF"};
constexpr const char *kLookup[] = {"DXCC", "COUNTRY", "CQZ", "ITUZ", "CONT", "LAT", "LON", "DISTANCE", "PFX"};
constexpr const char *kReports[] = {"RST_SENT", "RST_RCVD"};
constexpr const char *kLong[] = {"NOTES", "COMMENT", "ADDRESS", "QSLMSG", "QSLMSG_RCVD"};

// Where a field goes in its group before the order given: the pairs read together.
int placeIn(Group g, const std::string &name, const std::vector<std::string> &exchange) {
    auto at = [&](const auto &list) {
        auto it = std::find_if(std::begin(list), std::end(list), [&](const auto &f) { return name == f; });
        return (int)(it - std::begin(list));
    };
    if (g == Group::Radio) return at(kRadio);
    if (g == Group::Time) return at(kTime);
    if (g != Group::Contact) return 0;
    if (int r = at(kReports); r < 2) return r;
    if (in(name, kLong)) return 1000;  // under the short fields
    return 2 + at(exchange);  // past the end for a field that isn't of the exchange
}

double weightOf(const std::string &name) {
    if (in(name, kLong)) return 4;
    for (const char *f : {"POTA_REF", "SIG_INFO", "WWFF_REF", "SOTA_REF", "NAME", "FREQ", "FREQ_RX", "SAT_NAME"})
        if (name == f) return 1.3;
    if (name == "QTH" || name == "COUNTRY" || name == "MY_RIG" || name == "MY_ANTENNA") return 2;
    return 1;
}

// The widest a line gets, in weights. Four fields fill the panel's least width in a console frame with a report still whole.
constexpr double kLineWeight = 4.6;

}  // namespace

Group groupOf(std::string_view field, const std::vector<std::string> &exchange) {
    const std::string name = upperOf(field);
    if (name == "CALL") return Group::Call;
    if (std::find(exchange.begin(), exchange.end(), name) != exchange.end()) return Group::Contact;
    if (in(name, kRadio)) return Group::Radio;
    if (in(name, kTime)) return Group::Time;
    if (isStationField(name)) return Group::Station;
    if (in(name, kLookup)) return Group::Lookup;
    if (isTrackingField(name)) return Group::Status;
    return Group::Contact;
}

bool folds(Group group) { return group == Group::Station || group == Group::Lookup || group == Group::Status; }

std::vector<Line> lines(const std::vector<std::string> &fields, const std::vector<std::string> &exchange) {
    std::vector<Line> out;
    for (Group g : {Group::Station, Group::Call, Group::Contact, Group::Radio, Group::Time, Group::Lookup, Group::Status}) {
        std::vector<size_t> mine;
        for (size_t i = 0; i < fields.size(); ++i)
            if (groupOf(fields[i], exchange) == g) mine.push_back(i);
        std::stable_sort(mine.begin(), mine.end(), [&](size_t a, size_t b) {
            return placeIn(g, upperOf(fields[a]), exchange) < placeIn(g, upperOf(fields[b]), exchange);
        });
        double used = 0;
        bool fresh = true;  // the group's first line, or the one after a full one
        for (size_t i : mine) {
            const double w = weightOf(upperOf(fields[i]));
            if (fresh || used + w > kLineWeight) {
                out.push_back({g, {}});
                used = 0;
                fresh = false;
            }
            out.back().cells.push_back({i, w});
            used += w;
        }
    }
    return out;
}

std::string label(std::string_view field) {
    static const std::pair<const char *, const char *> kLabels[] = {
        {"CALL", N_("Call")},
        {"RST_SENT", N_("Report sent")},
        {"RST_RCVD", N_("Report received")},
        {"BAND", N_("Band")},
        {"FREQ", N_("Frequency (MHz)")},
        {"MODE", N_("Mode")},
        {"SUBMODE", N_("Submode")},
        {"BAND_RX", N_("Receive band")},
        {"FREQ_RX", N_("Receive frequency (MHz)")},
        {"PROP_MODE", N_("Propagation")},
        {"SAT_NAME", N_("Satellite")},
        {"SAT_MODE", N_("Satellite mode")},
        {"QSO_DATE", N_("Date (UTC)")},
        {"TIME_ON", N_("Time (UTC)")},
        {"QSO_DATE_OFF", N_("End date (UTC)")},
        {"TIME_OFF", N_("End time (UTC)")},
        {"NAME", N_("Name")},
        {"QTH", N_("QTH")},
        {"STATE", N_("State")},
        {"CNTY", N_("County")},
        {"GRIDSQUARE", N_("Grid")},
        {"COMMENT", N_("Comment")},
        {"NOTES", N_("Notes")},
        {"IOTA", N_("IOTA")},
        {"QSL_VIA", N_("QSL via")},
        {"POTA_REF", N_("Their park")},
        {"SOTA_REF", N_("Their summit")},
        {"WWFF_REF", N_("Their WWFF reference")},
        {"SIG", N_("Their program")},
        {"SIG_INFO", N_("Their reference")},
        {"RX_PWR", N_("Their power")},
        {"CLASS", N_("Class")},
        {"ARRL_SECT", N_("Section")},
        {"SRX", N_("Serial received")},
        {"STX", N_("Serial sent")},
        {"SRX_STRING", N_("Exchange received")},
        {"STX_STRING", N_("Exchange sent")},
        {"PRECEDENCE", N_("Precedence")},
        {"CHECK", N_("Check")},
        {"DXCC", N_("DXCC")},
        {"COUNTRY", N_("Country")},
        {"CQZ", N_("CQ zone")},
        {"ITUZ", N_("ITU zone")},
        {"CONT", N_("Continent")},
        {"DISTANCE", N_("Distance (km)")},
        {"STATION_CALLSIGN", N_("My call")},
        {"OPERATOR", N_("Operator")},
        {"OWNER_CALLSIGN", N_("Owner's call")},
        {"TX_PWR", N_("My power (W)")},
        {"MY_GRIDSQUARE", N_("My grid")},
        {"MY_STATE", N_("My state")},
        {"MY_CNTY", N_("My county")},
        {"MY_RIG", N_("My rig")},
        {"MY_ANTENNA", N_("My antenna")},
        {"MY_SIG", N_("My program")},
        {"MY_SIG_INFO", N_("My reference")},
        {"MY_POTA_REF", N_("My park")},
        {"MY_SOTA_REF", N_("My summit")},
        {"MY_WWFF_REF", N_("My WWFF reference")},
        {"CONTEST_ID", N_("Contest")},
    };
    const std::string name = upperOf(field);
    for (const auto &[f, words] : kLabels)
        if (name == f) return i18n::tr(words);
    return std::string(field);
}

std::string foldedText(Group group, const FieldList &fields) {
    std::string out;
    auto add = [&](const std::string &part) { out += (out.empty() ? "" : " \u00B7 ") + part; };
    auto value = [&](const char *name) {
        for (const auto &f : fields)
            if (equalsNoCase(f.first, name)) return f.second;
        return std::string();
    };
    if (group == Group::Lookup) {
        if (std::string v = value("COUNTRY"); !v.empty()) add(v);
        else if (std::string d = value("DXCC"); !d.empty()) add("DXCC " + d);
        if (std::string v = value("CQZ"); !v.empty()) add("CQ " + v);
        if (std::string v = value("ITUZ"); !v.empty()) add("ITU " + v);
        if (std::string v = value("CONT"); !v.empty()) add(v);
        if (std::string v = value("DISTANCE"); !v.empty()) add(v + " km");
        return out;
    }
    if (group == Group::Status)
        for (const auto &f : fields)
            if (!f.second.empty() && groupOf(f.first) == Group::Status) add(f.first + " " + f.second);
    return out;
}

const Interest *verdict(const std::vector<Interest> &why) {
    for (InterestKind k : {InterestKind::Duplicate, InterestKind::ParkToPark, InterestKind::Watched, InterestKind::NewDxcc, InterestKind::NewBand,
                           InterestKind::NewMode, InterestKind::NewPark, InterestKind::NewForActivation, InterestKind::Before,
                           InterestKind::FirstQso, InterestKind::Confirmed, InterestKind::Worked})
        for (const Interest &i : why)
            if (i.kind == k) return &i;
    return nullptr;
}

Ready ready(const std::vector<std::string> &missing, const std::string &problem, const std::vector<std::string> &spots) {
    if (!missing.empty()) {
        std::string names;
        for (const std::string &m : missing) names += (names.empty() ? "" : ", ") + label(m);
        return {false, i18n::trf("Still needed: {fields}", {{"fields", names}})};
    }
    if (!problem.empty()) return {false, problem};
    if (spots.empty()) return {true, i18n::tr("Ready to log")};
    std::string where;
    for (const std::string &s : spots) where += (where.empty() ? "" : ", ") + s;
    return {true, i18n::trf("Ready to log. Will also spot: {where}", {{"where", where}})};
}

}  // namespace adif::qsoform
