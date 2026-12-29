// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// New QSO, the QSO panel's logic: see NewQso.h and QsoInternal.h. Its parts: the check of its values, its spot boxes, logging, its
// rows and the panel made (with what it observes), the New QSO Fields window opened, the radio and spots followed, and the calls
// NewQso.h declares. Its lookup is in QsoLookup.mm, its view in QsoPanel.mm.
//
// Settings:       qsoLookup, qsoFields, qsoCarryHidden (stored keys: never renamed).
// Notifications:  posts ADIFQsoLoggedNotification (Services/CurrentQso.h) for each QSO it logs.
// Network:        the spots its ticked boxes ask for as it logs a QSO (Services/LogSpot.h).
#import "Panels/Qso/QsoInternal.h"

#import <Cocoa/Cocoa.h>

#import "Panels/Qso/AidsInternal.h"
#import "Services/Hunt.h"
#import "Services/Integrations.h"
#import "Foundation/L10n.h"
#import "Services/LogsFolder.h"
#import "Services/LogSpot.h"
#import "Services/Lookup.h"
#import "Foundation/Network.h"
#import "Services/Opportunities.h"
#import "Panels/Qso/QsoPanel.h"
#import "Panels/Qso/QsoFieldsWindow.h"
#import "Foundation/PluginHost.h"
#import "Services/PotaParks.h"
#import "Services/CurrentQso.h"
#import "Services/Radio.h"
#import "Services/RunningContest.h"
#import "Services/Satellites.h"
#import "Services/Spots.h"
#import "Services/Station.h"
#import "Foundation/Strings.h"
#import "Windowing/Panels.h"
#import "Windowing/Console.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Signposts.h"
#import "UI/Presenting.h"
#import "UI/Theme.h"
#include "Scintilla.h"
#include "adif_apps.h"
#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_layout.h"
#include "adif_lint.h"
#include "adif_profiles.h"
#include "adif_qsoform.h"
#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>
#include <cctype>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace newqso {

NewQsoState gNewQso;

#pragma mark - The check

static bool isBlank(std::string_view text) {
    for (char c : text)
        if (c != ' ' && c != '\t' && c != '\r' && c != '\n') return false;
    return true;
}

bool qsoVisible() { return gNewQso.qso.shown; }  // none until it is first made

struct QsoCheck {
    bool ok = true;
    std::vector<std::pair<int, std::string>> rows;  // per row: severity, message
    std::string summary;
    int severity = -1;
    std::string repeats;  // what it is a duplicate of
    std::string worked;  // the call in this log on other bands, modes or days, and in the logs folder (the lookup's facts)
    bool duplicate = false;            // the same contact already in the log (or the contest)
    std::vector<std::string> missing;  // the required fields still empty
    std::vector<std::pair<std::string, std::string>> fields;  // the values to log
};

// Check the window's values the way the validator would see them in this log,
// and look for the same contact already logged.
static QsoCheck checkQso(NppHandle h) {
    QsoCheck c;
    // Follow FREQ with BAND, and MODE with SUBMODE choices and default reports.
    std::string freq = [gNewQso.qso valueForField:"FREQ"], band = [gNewQso.qso valueForField:"BAND"];
    std::string fromFreq = adif::bandForFrequency(freq);
    if (!fromFreq.empty() && !adif::equalsNoCase(band, fromFreq)) [gNewQso.qso setValue:fromFreq forField:"BAND"];
    std::string mode = [gNewQso.qso valueForField:"MODE"];
    const adif::LintResult &doc = adifhost::lint(h);
    if (!adif::equalsNoCase(mode, gNewQso.qsoMode)) {
        auto lookup = [&](std::string_view k) { return k == "MODE" ? mode : std::string(); };
        [gNewQso.qso setChoices:adif::valueChoicesWith(doc.model, "SUBMODE", lookup) forField:"SUBMODE"];
        for (const char *rst : {"RST_SENT", "RST_RCVD"})
            if ([gNewQso.qso valueForField:rst] == adif::defaultReport(gNewQso.qsoMode))
                [gNewQso.qso setValue:adif::defaultReport(mode) forField:rst];
        gNewQso.qsoMode = mode;
    }

    c.fields = [gNewQso.qso values];
    for (auto &f : c.fields) {
        if (f.first == "CALL" || f.first == "CLASS" || f.first == "ARRL_SECT")
            for (char &ch : f.second) ch = (char)std::toupper((unsigned char)ch);
        while (!f.second.empty() && (f.second.back() == ' ' || f.second.back() == '\t')) f.second.pop_back();
        while (!f.second.empty() && (f.second.front() == ' ' || f.second.front() == '\t')) f.second.erase(0, 1);
    }
    c.rows.assign(c.fields.size(), {-1, std::string()});
    auto get = [&](const char *name) {
        for (const auto &f : c.fields)
            if (f.first == name) return f.second;
        return std::string();
    };
    auto mark = [&](const char *name, int severity, const std::string &message) {
        for (size_t i = 0; i < c.fields.size(); ++i)
            if (c.fields[i].first == name && c.rows[i].first < severity) c.rows[i] = {severity, message};
    };
    for (const char *req : {"CALL", "QSO_DATE", "TIME_ON", "MODE"})
        if (get(req).empty()) mark(req, 2, tr("Required")), c.missing.push_back(req);
    if (get("BAND").empty() && get("FREQ").empty()) {
        c.missing.push_back(tr("BAND or FREQ"));
        mark("BAND", 2, tr("BAND or FREQ is required"));
        mark("FREQ", 2, tr("BAND or FREQ is required"));
    }

    // Lint the record after this log's header, so USERDEF fields are known.
    std::string_view text = adifhost::text(h);
    std::string header;
    if (!doc.model.groups.empty() && doc.model.groups.front().header && doc.model.groups.front().markerE != adif::kNoPos)
        header = std::string(text.substr(0, doc.model.groups.front().markerE)) + "\n";
    adif::ContestSetup contestNow = runningcontest::setup();
    bool fieldDay = contestNow.preset == adif::ContestPreset::FieldDay || contestNow.preset == adif::ContestPreset::WinterFieldDay;
    adif::FieldList lintFields = c.fields;
    // A word of the exchange that isn't one ADIF's field takes (DX for a section or state, KW for a
    // power): it goes into SRX_STRING only.
    std::vector<std::string> drops = adif::contestDrops(contestNow, c.fields);
    for (auto &f : lintFields)
        if (std::find(drops.begin(), drops.end(), f.first) != drops.end()) f.second.clear();
    adif::BuiltRecord br = adif::buildRecord(lintFields, adif::Layout::RecordPerLine, "\n", adifhost::lengthUnit(), adifhost::utf8(h));
    adif::LintOptions opt;
    opt.lengthUnit = adifhost::lengthUnit();
    opt.utf8 = adifhost::utf8(h);
    opt.today = adifhost::utcNow("%Y%m%d");
    opt.fileVersion = adifhost::fileVersion();
    adif::LintResult r = adif::lint(header + br.text, opt);
    std::vector<std::string> recordProblems;
    for (const adif::Diagnostic &d : r.diagnostics) {
        if (d.start < header.size()) continue;
        size_t at = d.start - header.size();
        bool placed = false;
        for (size_t i = 0; i < br.ranges.size(); ++i) {
            if (br.ranges[i].first == adif::kNoPos || at < br.ranges[i].first || at >= br.ranges[i].second) continue;
            if (c.rows[i].first < (int)d.severity) c.rows[i] = {(int)d.severity, d.message};
            placed = true;
            break;
        }
        if (!placed && d.code != "minimum-fields") recordProblems.push_back(d.message);
    }

    std::string call = get("CALL");
    if (fieldDay) {
        std::string pc = adif::classProblem(contestNow.preset, get("CLASS")), ps = adif::sectionProblem(contestNow.preset, get("ARRL_SECT"));
        if (!pc.empty()) mark("CLASS", 1, pc);
        if (!ps.empty()) mark("ARRL_SECT", 1, ps);
    } else if (contestNow.preset == adif::ContestPreset::Defined) {  // the contest's exchange, row by row
        for (const std::string &row : adif::contestRows(contestNow))
            if (std::string p = adif::contestRowProblem(contestNow, row, get(row.c_str())); !p.empty()) mark(row.c_str(), 1, p);
    }
    if (contestNow.preset != adif::ContestPreset::None && !call.empty()) {
        adif::Record qso;
        qso.fields = c.fields;
        std::vector<int> dup = adif::contestDupes(text, doc.model, contestNow, qso);
        std::string cat = adif::modeCategory(get("MODE"));
        if (!dup.empty()) {
            c.duplicate = true;
            c.repeats = trf("{call} is already in the contest on {band} {mode} (record {n}): {rule}.",
                            {{"call", call}, {"band", adif::effectiveBand(qso)},
                             {"mode", cat == "CW" ? "CW" : cat == "PH" ? tr("Phone") : tr("Digital")},
                             {"n", std::to_string(dup.back())}, {"rule", adif::dupeRuleText(contestNow)}});
        }
        std::string rule = adif::contestRuleProblem(contestNow, qso);
        if (!rule.empty()) {
            c.summary += (c.summary.empty() ? "" : "\n") + rule;
            c.severity = std::max(c.severity, 1);
        }
    } else if (!call.empty()) {
        adif::Record qso;
        qso.fields = c.fields;
        std::vector<int> same = adif::sameContactAs(text, doc.model, qso);
        if (!same.empty()) {
            c.duplicate = true;
            c.repeats = trf("{call} is already in this log on {band} {mode} this UTC day (record {n}).",
                            {{"call", call}, {"band", get("BAND")}, {"mode", get("MODE")}, {"n", std::to_string(same.back())}});
        } else if (size_t n = adif::timesWorkedAs(text, doc.model, call)) {
            c.worked = trp("{n} time in this log on other bands, modes or days", "{n} times in this log on other bands, modes or days", (long long)n);
        }
    }
    if (!call.empty()) {
        std::string before = logsfolder::workedBefore(call);  // "K1ABC: 4 QSOs in 2 other logs; last ..."
        if (size_t colon = before.find(": "); colon != std::string::npos && colon < 20) before = before.substr(colon + 2);
        if (!before.empty()) c.worked += (c.worked.empty() ? "" : "; ") + before;
    }
    for (const std::string &p : recordProblems) {
        c.summary += (c.summary.empty() ? "" : "\n") + p;
        c.severity = std::max(c.severity, 1);
    }
    for (const auto &row : c.rows)
        if (row.first == 2) c.ok = false;
    return c;
}

#pragma mark - The spot boxes

// The station's details the window doesn't show, copied from the log's last record for a QSO on New QSO's band.
static adif::FieldList carriedHidden(std::string_view text, const adif::DocModel &m, const std::vector<std::string> &shown) {
    std::string band = qsoValue("BAND");
    if (band.empty()) band = adif::bandForFrequency(qsoValue("FREQ"));
    return adif::hiddenStationFieldsOn(band, text, m, shown);
}

// What spotting sees of the QSO being entered: its fields, then the station's and those carried from the last record.
static adif::FieldList spotFields(const adif::FieldList &shown) {
    adif::FieldList fields = shown;
    for (const auto &f : station::stationFields()) fields.push_back(f);
    try {
        NppHandle h = adifhost::scintilla();
        std::vector<std::string> names;
        for (const auto &f : shown) names.push_back(f.first);
        if (settings::qsoCarryHidden.get())
            for (auto &f : carriedHidden(adifhost::text(h), adifhost::lint(h).model, names)) fields.push_back(std::move(f));
    } catch (...) {
    }
    return fields;
}

static bool contestRuns() { return runningcontest::setup().preset != adif::ContestPreset::None; }

// New QSO's spot boxes: what each can do for the QSO being entered, or why it can't.
static void refreshSpotBoxes(const adif::FieldList &shown) {
    if (!gNewQso.qso) return;
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "spotBoxes", nullptr);  // it asks the accounts' Keychain
    gNewQso.qsoSpotFields = shown;
    adif::FieldList fields = spotFields(shown);
    logspot::Ready r = logspot::ready(fields, contestRuns());
    [gNewQso.qso setSpotReady:r.cluster clusterTip:ADIFString(r.clusterTip) pota:r.pota potaTip:ADIFString(r.potaTip)];
    [gNewQso.qso setSpotClubsotaShown:r.clubsotaShown ready:r.clubsota tip:ADIFString(r.clubsotaTip)];
    [gNewQso.qso setSpotHrdlogShown:r.hrdlogShown ready:r.hrdlog tip:ADIFString(r.hrdlogTip)];
    [gNewQso.qso setSpotOpenHamClockShown:r.openhamclockShown ready:r.openhamclock tip:ADIFString(r.openhamclockTip)];
}

#pragma mark - Logging

QsoState gQsoState;
DetailsLookup gDetailsLookup;

// The spots Log QSO will also send, by name.
static std::vector<std::string> spotsToSend() {
    std::vector<std::string> out;
    ADIFQsoPanel *p = gNewQso.qso;
    if (p.spotCluster && p.spotClusterReady) out.push_back(tr("the station, on the DX cluster"));
    if (p.spotPota && p.spotPotaReady) out.push_back(tr("you, on pota.app"));
    if (p.spotClubsota && p.spotClubsotaReady) out.push_back(tr("you, on ClubsOTA"));
    if (p.spotHrdlog && p.spotHrdlogReady) out.push_back(tr("your frequency, on HRDLog.net"));
    if (p.spotOpenHamClock && p.spotOpenHamClockReady) out.push_back(tr("the QSO, on OpenHamClock"));
    return out;
}

// The line over Log QSO: with no call yet, only a problem that is not of the contact; then what stops it, or that it is ready.
static void sayReady(const QsoCheck &c, bool asked) {
    const bool empty = qsoValue("CALL").empty();
    if (empty && !asked) {
        [gNewQso.qso setSummary:c.summary severity:c.severity];
        return;
    }
    std::string problem, warned;
    for (const auto &[severity, message] : c.rows) {
        if (severity == 2 && problem.empty()) problem = message;
        if (severity == 1) warned += (warned.empty() ? "" : "\n") + message;
    }
    std::vector<std::string> missing;
    for (const std::string &m : c.missing) missing.push_back(m == tr("BAND or FREQ") ? tr("Band or frequency") : m);
    if (!c.summary.empty()) warned = c.summary + (warned.empty() ? "" : "\n" + warned);
    const adif::qsoform::Ready r = adif::qsoform::ready(missing, problem, spotsToSend());
    std::string text = (r.ok ? "\u2713 " : "\u2715 ") + r.text;
    if (r.ok && !warned.empty()) text += "\n" + warned;
    [gNewQso.qso setSummary:text severity:!r.ok ? 2 : warned.empty() ? 3 : 1];
}

// The line under the call: a duplicate (here, or in the contest), else the first of the reasons to have the contact.
static void sayVerdict(const QsoCheck &c) {
    if (qsoValue("CALL").empty() || editingLogged()) return [gNewQso.qso setVerdict:"" symbol:nil colour:nil];
    using K = adif::InterestKind;
    if (c.duplicate) {
        NSString *mark = theme::interestSymbol((int)K::Duplicate);
        return [gNewQso.qso setVerdict:c.repeats symbol:mark colour:theme::markColour(mark)];
    }
    if (contestRuns()) {
        std::string where = qsoValue("BAND") + (qsoValue("MODE").empty() ? "" : " " + qsoValue("MODE"));
        NSString *mark = theme::interestSymbol((int)K::NewForActivation);
        return [gNewQso.qso setVerdict:trf("New in the contest on {where}", {{"where", where}}) symbol:mark colour:theme::markColour(mark)];
    }
    const std::vector<adif::Interest> why = contactReasons();
    const adif::Interest *one = adif::qsoform::verdict(why);
    NSString *mark = one ? theme::interestSymbol((int)one->kind) : nil;
    [gNewQso.qso setVerdict:one ? one->text : "" symbol:mark colour:mark ? theme::markColour(mark) : nil];
}

// The check shown. With no call typed nothing is marked, unless Log QSO was pressed (`asked`): an empty form has no mistakes yet.
static void showQsoCheck(const QsoCheck &c, bool asked = false) {
    const bool empty = qsoValue("CALL").empty();
    [gNewQso.qso setRowStatus:empty && !asked ? std::vector<std::pair<int, std::string>>(c.rows.size(), {-1, std::string()}) : c.rows];
    refreshSpotBoxes(c.fields);
    sayReady(c, asked);
    sayVerdict(c);
    gQsoState = {c.duplicate, c.missing};
    if (c.worked != gNewQso.lookup.worked) {
        gNewQso.lookup.worked = c.worked;
        showLookupInfo();
    }
    aidspanel::updateAids(false, false);
}

bool holdingLogged() { return currentqso::logged() && qsoValue("CALL").empty(); }

void handOnFields() {
    if (gNewQso.qso && !holdingLogged()) currentqso::setFields([gNewQso.qso values], gNewQso.lookup.filled);
}

void scheduleQsoCheck() {
    handOnFields();
    updateQsoDetails();
    int64_t mine = ++gNewQso.qsoToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != gNewQso.qsoToken || !qsoVisible() || editingLogged()) return;  // a logged QSO edited: in the log already
        try {
            showQsoCheck(checkQso(adifhost::scintilla()));
        } catch (...) {
        }
    });
}

void checkQsoNow() {
    handOnFields();
    updateQsoDetails();
    ++gNewQso.qsoToken;  // a check scheduled before must not overwrite what is said after this one
    if (!qsoVisible() || editingLogged()) return;
    try {
        showQsoCheck(checkQso(adifhost::scintilla()));
    } catch (...) {
    }
}

static void logQso() {
    ++gNewQso.qsoToken;  // a check scheduled before the click must not overwrite this result
    if (editingLogged()) {  // Save Changes, while a logged QSO is edited
        saveEdit();
        return;
    }
    try {
        NppHandle h = adifhost::scintilla();
        if (adifhost::sci(h, SCI_GETREADONLY)) {
            [gNewQso.qso setSummary:"This document is read-only." severity:2];
            [gNewQso.qso announceSummary];
            NSBeep();
            return;
        }
        QsoCheck c = checkQso(h);
        showQsoCheck(c, true);
        if (!c.ok) {  // the line says what stops it
            [gNewQso.qso announceSummary];
            NSBeep();
            return;
        }
        std::string_view text = adifhost::text(h);
        bool blank = isBlank(text);
        adif::LintResult r = adifhost::lintNow(h);  // a copy: the edit below changes the document
        adifhost::Version v = adifhost::version(h);
        if (!blank && r.model.fields.empty() && r.model.groups.empty()) {
            [gNewQso.qso setSummary:"This document is not an ADIF log. Open an .adi file, or start a new empty document." severity:2];
            [gNewQso.qso announceSummary];
            NSBeep();
            return;
        }
        if (!r.model.groups.empty() && !r.model.groups.back().header && r.model.groups.back().markerB == adif::kNoPos) {
            [gNewQso.qso setSummary:"The log's last record has no <EOR>, so a new record would run into it. Add <EOR> first."
                           severity:2];
            [gNewQso.qso announceSummary];
            NSBeep();
            return;
        }
        // Station details the window does not show, copied from the log's last record.
        std::vector<std::string> shown;
        for (const auto &f : c.fields) shown.push_back(f.first);
        adif::FieldList hidden;
        if (settings::qsoCarryHidden.get()) hidden = carriedHidden(text, r.model, shown);
        // The station profile and activation win over the last record, for the fields not shown.
        for (const auto &f : station::stationFields())
            if (std::find(shown.begin(), shown.end(), f.first) == shown.end()) hidden = adif::overlay(hidden, {f});
        for (auto &f : hidden) c.fields.push_back(std::move(f));
        // A running contest's fields: CONTEST_ID, the exchanges, the serial number (for the fields not shown).
        adif::ContestSetup contestNow = runningcontest::setup();
        if (contestNow.preset != adif::ContestPreset::None) {
            int serial = adif::contestSerial(contestNow) ? adif::nextSerial(text, r.model, adif::contestIdFor(contestNow)) : 0;
            adif::FieldList extra = adif::contestFields(contestNow, [gNewQso.qso values], serial);
            std::vector<std::string> drops = adif::contestDrops(contestNow, [gNewQso.qso values]);  // kept in SRX_STRING only
            c.fields.erase(std::remove_if(c.fields.begin(), c.fields.end(),
                                          [&](const auto &f) { return std::find(drops.begin(), drops.end(), f.first) != drops.end(); }),
                           c.fields.end());
            c.fields = adif::overlay(c.fields, extra);  // the contest's own values win over carried ones
        }
        std::string eol = adifhost::eol(h);
        adif::BuiltRecord br = adif::buildRecord(c.fields, adif::recordLayout(text, r.model), eol, adifhost::lengthUnit(), adifhost::utf8(h));
        adif::TextEdit edit;
        size_t start = 0;
        if (blank) {
            std::string headerText = adif::newLogHeader(ADIFLINT_VERSION, adifhost::utcNow("%Y%m%d %H%M%S"), eol);
            edit = {0, text.size(), headerText + br.text};
            start = headerText.size();
        } else {
            edit = adif::appendRecord(text, r.model, br.text, eol, &start);
        }
        const adif::LintResult *written = adifhost::apply(h, v, {edit});
        if (!written) return;  // worked out in this turn: never stale
        const adif::LintResult &after = *written;
        adifhost::sci(h, SCI_GOTOPOS, start);
        adifhost::sci(h, SCI_SCROLLCARET);
        // The QSO as logged is the one the panels hold until the next call, whatever is handed on while the form is made ready.
        handOnFields();
        currentqso::setLogged();
        gNewQso.loggedBuffer = adifhost::buffer();

        std::string call, mode;
        for (const auto &f : c.fields) {
            if (f.first == "CALL") call = f.second;
            if (f.first == "MODE") mode = f.second;
        }
        std::string done = trf("Logged {call} as record {n}.", {{"call", call}, {"n", std::to_string(adif::recordCount(after.model))}});
        if (c.duplicate) done += " " + c.repeats;
        if (c.severity == 1) done += " " + c.summary;
        // Ready for the next contact: carried fields keep their values.
        for (const adif::QsoField &q : gNewQso.qsoFields) {
            if (q.carry || q.name == "QSO_DATE" || q.name == "TIME_ON") continue;
            [gNewQso.qso setValue:(q.name == "RST_SENT" || q.name == "RST_RCVD") ? adif::defaultReport(mode) : std::string()
                         forField:q.name];
        }
        forgetLookup();
        if (gNewQso.qso.useCurrentTime) [gNewQso.qso refreshTime];
        [gNewQso.qso setRowStatus:std::vector<std::pair<int, std::string>>(gNewQso.qsoFields.size(), {-1, std::string()})];
        [gNewQso.qso setSummary:done severity:c.severity == 1 || c.duplicate ? 1 : -1];
        [gNewQso.qso setVerdict:"" symbol:nil colour:nil];
        [gNewQso.qso announceSummary];
        refreshQsoTarget();
        console::setStatus(done + "  ·  " + gNewQso.qsoTargetLine);
        [gNewQso.qso focusField:"CALL"];
        aidspanel::updateAids(true, true);
        // Logged: the shell takes it on (a station spotted: on to the next opportunity; the new QSO chosen on the Map and in the Log
        // Table).
        NSMutableArray<NSString *> *calls = [NSMutableArray array];
        for (const auto &f : c.fields)
            if (f.first == "CALL") [calls addObject:ADIFString(f.second)];
        updateQsoDetails();
        [NSNotificationCenter.defaultCenter postNotificationName:ADIFQsoLoggedNotification object:nil
                                                        userInfo:@{ADIFQsoLoggedCallsKey : calls,
                                                                   ADIFQsoLoggedRecordKey : @((int)adif::recordCount(after.model)),
                                                                   ADIFQsoLoggedStartKey : @(start)}];
        // Spot it, as its ticked boxes say, where each can spot now (Services/LogSpot.h).
        [gNewQso.qso setSpotStatus:@""];
        logspot::Wanted wanted;
        wanted.cluster = gNewQso.qso.spotCluster && gNewQso.qso.spotClusterReady;
        wanted.pota = gNewQso.qso.spotPota && gNewQso.qso.spotPotaReady;
        wanted.clubsota = gNewQso.qso.spotClubsota && gNewQso.qso.spotClubsotaReady;
        wanted.hrdlog = gNewQso.qso.spotHrdlog && gNewQso.qso.spotHrdlogReady;
        wanted.openhamclock = gNewQso.qso.spotOpenHamClock && gNewQso.qso.spotOpenHamClockReady;
        logspot::afterLog(c.fields, contestNow.preset != adif::ContestPreset::None, wanted,
                          ^(const std::string &said) { [gNewQso.qso setSpotStatus:ADIFString(said)]; });
    } catch (...) {
    }
}

static void openQsoFields();
static void showQsoRows(NppHandle h, const adif::LintResult &r);

#pragma mark - The rows

void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation) {
    std::string_view text = adifhost::text(h);
    std::map<std::string, std::string> typed;
    if (keepValues && gNewQso.qso)
        for (const auto &v : [gNewQso.qso values])
            if (!v.second.empty() && (keepStation || !adif::isStationField(v.first))) typed[v.first] = v.second;
    gNewQso.qsoFields = settings::qsoFields.empty()
                      ? adif::newQsoTemplate(text, r.model, adifhost::utcNow("%Y%m%d"), adifhost::utcNow("%H%M%S"))
                      : adif::newQsoTemplateFor(text, r.model, adifhost::utcNow("%Y%m%d"), adifhost::utcNow("%H%M%S"),
                                                settings::qsoFields.items());
    for (adif::QsoField &q : gNewQso.qsoFields) {
        auto it = typed.find(q.name);
        if (it != typed.end() && q.name != "QSO_DATE" && q.name != "TIME_ON") q.value = it->second;
    }
    // A log that doesn't name your station yet: the callsign and grid from Settings (Your Station).
    std::vector<std::pair<std::string, std::string>> carried = adif::hiddenStationFields(text, r.model, {});
    for (const auto &mine : {std::pair<std::string, std::string>{"STATION_CALLSIGN", settings::stationCall.get()},
                             std::pair<std::string, std::string>{"MY_GRIDSQUARE", settings::stationGrid.get()}}) {
        const std::string &name = mine.first, &value = mine.second;
        if (value.empty() || std::any_of(carried.begin(), carried.end(), [&](const auto &c) { return c.first == name; })) continue;
        auto row = std::find_if(gNewQso.qsoFields.begin(), gNewQso.qsoFields.end(), [&](const adif::QsoField &q) { return q.name == name; });
        if (row != gNewQso.qsoFields.end()) {
            if (row->value.empty()) row->value = value;
        } else if (settings::qsoFields.empty()) {
            gNewQso.qsoFields.push_back(adif::QsoField{name, value, true});
        }
    }
    // The chosen station profile and the running activation fill their rows (the others are
    // written at logging, see logQso).
    for (const auto &f : station::stationFields())
        for (adif::QsoField &q : gNewQso.qsoFields)
            if (q.name == f.first) q.value = f.second;
    // A running contest fills its rows; a contest just stopped leaves them empty, not carried.
    adif::ContestSetup cs = runningcontest::setup();
    adif::FieldList contestValues = adif::contestFields(cs, {}, 0);
    bool stopped = settings::contestStopped.get();
    if (stopped) settings::contestStopped.clear();
    for (adif::QsoField &q : gNewQso.qsoFields) {
        for (const auto &f : contestValues)
            if (q.name == f.first) q.value = f.second;
        if (stopped && (q.name == "CONTEST_ID" || q.name == "STX_STRING" || q.name == "SRX_STRING" || q.name == "STX" || q.name == "SRX" ||
                        q.name == "CLASS" || q.name == "ARRL_SECT"))
            q.value.clear();
    }
    // A running contest asks for the other station's exchange.
    for (const std::string &name : adif::contestRows(cs))
        if (std::none_of(gNewQso.qsoFields.begin(), gNewQso.qsoFields.end(), [&](const adif::QsoField &q) { return q.name == name; })) {
            auto it = typed.find(name);
            gNewQso.qsoFields.push_back(adif::QsoField{name, keepValues && it != typed.end() ? it->second : std::string(), false});
        }
    showQsoRows(h, r);
}

// A row in the panel for each of gNewQso.qsoFields, the panel made the first time with its calls and what it observes.
static void showQsoRows(NppHandle h, const adif::LintResult &r) {
    std::string_view text = adifhost::text(h);
    std::string mode;
    for (const adif::QsoField &q : gNewQso.qsoFields)
        if (q.name == "MODE") mode = q.value;
    auto lookup = [&](std::string_view k) { return k == "MODE" ? mode : std::string(); };
    int timeDigits = 6;
    std::vector<ADIFQsoRow> rows;
    std::vector<std::string> shown;
    for (const adif::QsoField &q : gNewQso.qsoFields) {
        ADIFQsoRow row;
        row.name = q.name;
        row.value = q.value;
        row.description = adif::describeField(r.model, q.name);
        row.choices = adif::valueChoicesWith(r.model, q.name, lookup);
        if (q.name == "POTA_REF" || q.name == "MY_POTA_REF") row.suggest = ^(NSString *part) { return ADIFParkSuggestions(part); };  // a park by name
        row.required = adif::isRequiredQsoField(q.name);
        if (q.name == "TIME_ON") timeDigits = q.value.size() == 4 ? 4 : 6;
        shown.push_back(q.name);
        rows.push_back(std::move(row));
    }
    if (!gNewQso.qso) {
        gNewQso.qso = [[ADIFQsoPanel alloc] init];
        gNewQso.qso.onChange = ^{
            scheduleQsoCheck();  // hands the fields on first
            scheduleLookup();
        };
        // A field left: what was typed is meant. (Each of New QSO's has its panel as its delegate, in its window or the console's.)
        ui::observe(NSControlTextDidEndEditingNotification, nil, nil, ^(NSNotification *note) {
            NSTextField *field = [note.object isKindOfClass:NSTextField.class] ? (NSTextField *)note.object : nil;
            if (field && (id)field.delegate == (id)gNewQso.qso) settleQso();
        });
        gNewQso.qso.onLookupChanged = ^(NSInteger source) {
            static const char *const kNames[] = {"off", "country", "qrz", "hamqth"};
            settings::qsoLookup.set(kNames[std::clamp<NSInteger>(source, 0, 3)]);
            gNewQso.lookup.call.clear();  // look the current call up again
            runLookup();
        };
        gNewQso.qso.onEditLookupSettings = ^(NSInteger source) {
            adifhost::openSettings(source == 2 ? ADIFSourceQRZ : source == 3 ? ADIFSourceHamQTH : source == 1 ? -3 : -1);
        };
        {
            std::string s = settings::qsoLookup.get();
            gNewQso.qso.lookupSource = s == "off" ? 0 : s == "qrz" ? 2 : s == "hamqth" ? 3 : 1;  // country data by default
            refreshLookupAccounts(true);
        }
        gNewQso.qso.onLog = ^{ logQso(); };
        gNewQso.qso.onCancelEdit = ^{ cancelEdit(); };
        // The spots changed: whether the contact is one the Map has spotted or the hunt shows (Hunting), and Hunting's facts,
        // follow them.
        for (NSString *name in @[ ADIFOpportunitiesChangedNotification, ADIFHuntShownNotification ])
            ui::observe(name, nil, nil, ^(NSNotification *) {
                if (!qsoValue("CALL").empty()) aidspanel::updateAids(false, false);
            });
        // Another satellite in hand on the Map, or its data arrived: Satellite's help.
        ui::observe(ADIFSatelliteInHandChangedNotification, nil, nil, ^(NSNotification *) { aidspanel::updateAids(false, false); });
        ui::observe(ADIFSatellitesChangedNotification, nil, nil, ^(NSNotification *) {
            if (aidspanel::aidsSatelliteInHand()) aidspanel::updateAids(false, false);
        });
        // Offline Mode: Activating says so.
        settings::observe({&settings::offline.spec}, nil, ^(NSNotification *) { aidspanel::updateAids(false, false); });
        // The call settled (its lookup answered, or a field left): the aids for it, at the moment the Map moves to the contact.
        ui::observe(ADIFCurrentQsoChangedNotification, nil, nil, ^(NSNotification *note) {
            if (currentqso::partOf(note) == currentqso::Part::Settled) aidspanel::updateAids(false, false);
        });
        gNewQso.qso.onStationChosen = ^(NSInteger index) {
            if (index >= 0) {
                station::chooseProfile(index);
                return;
            }
            station::cmdStationProfiles();  // "Edit Profiles...": the popup goes back to the profile in use
            NSMutableArray *names = [NSMutableArray array];
            for (const adif::StationProfile &p : station::profiles()) [names addObject:@(p.name.c_str())];
            [gNewQso.qso setStations:names selected:station::chosenProfile()];
        };
        gNewQso.qso.onCustomize = ^{ openQsoFields(); };
        gNewQso.qso.onSpots = ^{ panels::setShown(adif::layout::kSpots, true); };
        gNewQso.qso.onContest = ^{ adifhost::openContest(); };
        logspot::Wanted spotWanted = logspot::wanted();
        gNewQso.qso.spotCluster = spotWanted.cluster;
        gNewQso.qso.spotPota = spotWanted.pota;
        gNewQso.qso.spotClubsota = spotWanted.clubsota;
        gNewQso.qso.spotHrdlog = spotWanted.hrdlog;
        gNewQso.qso.spotOpenHamClock = spotWanted.openhamclock;
        gNewQso.qso.onSpotChanged = ^{
            logspot::Wanted w;
            w.cluster = gNewQso.qso.spotCluster, w.pota = gNewQso.qso.spotPota, w.clubsota = gNewQso.qso.spotClubsota;
            w.hrdlog = gNewQso.qso.spotHrdlog, w.openhamclock = gNewQso.qso.spotOpenHamClock;
            logspot::setWanted(w);
            if (!qsoValue("CALL").empty()) scheduleQsoCheck();  // what Log QSO will spot, in the line over it
        };
        {
            const std::vector<std::string> open = settings::qsoFoldsOpen.items();
            gNewQso.qso.openFolds = std::set<std::string>(open.begin(), open.end());
            gNewQso.qso.onFoldsChanged = ^{
                std::string left;
                for (const std::string &f : gNewQso.qso.openFolds) left += (left.empty() ? "" : ",") + f;
                settings::qsoFoldsOpen.set(left);
            };
        }
        // The cluster connecting or dropping changes what its box can do. Only while New QSO is shown: shown again, its check
        // refreshes them (cmdNewQso).
        ui::observe(ADIFSpotsChangedNotification, nil, nil, ^(NSNotification *) {
            if (qsoVisible()) refreshSpotBoxes(gNewQso.qsoSpotFields);
        });
        // An account set up, removed or switched shows or hides its box (ClubsOTA, HRDLog.net, OpenHamClock).
        ui::observe(ADIFAccountsChangedNotification, nil, nil, ^(NSNotification *) {
            if (qsoVisible()) refreshSpotBoxes(gNewQso.qsoSpotFields);
        });
    }
    gNewQso.qso.timeDigits = timeDigits;
    gNewQso.qsoMode = mode;
    [gNewQso.qso setExchange:adif::contestRows(runningcontest::setup())];
    [gNewQso.qso setRows:rows];
    // Say which station details will be written without being shown.
    std::string note, fromStation;
    adif::FieldList mine = station::stationFields();
    for (const auto &f : mine)
        if (std::find(shown.begin(), shown.end(), f.first) == shown.end())
            fromStation += (fromStation.empty() ? "" : ", ") + f.first + " " + f.second;
    if (settings::qsoCarryHidden.get())
        for (const auto &f : carriedHidden(text, r.model, shown))
            if (std::none_of(mine.begin(), mine.end(), [&](const auto &m) { return m.first == f.first; }))
                note += (note.empty() ? "" : ", ") + f.first + " " + f.second;
    if (!note.empty()) note = trf("Also written, from the last record: {fields}", {{"fields", note}});
    if (!fromStation.empty())
        note = trf("Also written, from the {station}: {fields}", {{"station", station::stationLabel()}, {"fields", fromStation}}) +
               (note.empty() ? "" : ". " + note);
    [gNewQso.qso setNote:@(note.c_str())];
    // The station's key fields beside its popup: the window's, else the profile's or activation's,
    // else the last record's.
    {
        adif::FieldList carried = adif::hiddenStationFields(text, r.model, {});
        auto effective = [&](const char *name) -> std::string {
            for (const adif::QsoField &q : gNewQso.qsoFields)
                if (q.name == name && !q.value.empty()) return q.value;
            for (const auto &f : mine)
                if (f.first == name && !f.second.empty()) return f.second;
            if (settings::qsoCarryHidden.get())
                for (const auto &f : carried)
                    if (f.first == name && !f.second.empty()) return f.second;
            return "";
        };
        std::vector<std::string> parts;
        for (const char *f : {"STATION_CALLSIGN", "MY_GRIDSQUARE"})
            if (std::string v = effective(f); !v.empty()) parts.push_back(v);
        if (std::string w = effective("TX_PWR"); !w.empty()) parts.push_back(w + " W");
        if (std::string rig = effective("MY_RIG"); !rig.empty()) parts.push_back(rig);
        std::string park = effective("MY_POTA_REF");
        std::string sig = effective("MY_SIG");
        for (char &c : sig) c = (char)std::toupper((unsigned char)c);
        if (park.empty() && sig == "POTA") park = effective("MY_SIG_INFO");
        if (!park.empty()) parts.push_back(park);
        std::string line;
        for (const std::string &p : parts) line += (line.empty() ? "" : " \u00B7 ") + p;
        [gNewQso.qso setStationSummary:ADIFString(line.empty() ? tr("nothing set yet: Settings, Your Station, or a profile") : line)];
    }
    std::vector<adif::StationProfile> profiles = station::profiles();
    NSMutableArray *names = [NSMutableArray array];
    for (const adif::StationProfile &p : profiles) [names addObject:@(p.name.c_str())];
    [gNewQso.qso setStations:names selected:station::chosenProfile()];
}

#pragma mark - The New QSO Fields window

static void openQsoFields() {
    try {
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lint(h);
        if (!gNewQso.qsoFieldsPanel) {
            gNewQso.qsoFieldsPanel = [[ADIFQsoFieldsWindow alloc] init];
            gNewQso.qsoFieldsPanel.onSave = ^(const std::vector<std::string> &fields, BOOL automatic, BOOL carryHidden) {
                settings::qsoFields.setItems(automatic ? std::vector<std::string>() : fields);
                settings::qsoCarryHidden.set(carryHidden);
                adifhost::saveSettings();
                try {
                    NppHandle hh = adifhost::scintilla();
                    loadQsoRows(hh, adifhost::lint(hh), true);
                    scheduleQsoCheck();
                } catch (...) {
                }
            };
        }
        std::vector<std::string> current;
        for (const adif::QsoField &q : gNewQso.qsoFields) current.push_back(q.name);
        std::vector<ADIFFieldChoice> choices;
        std::set<std::string> listed;
        auto addChoice = [&](const std::string &n) {
            if (n == "EOR" || !listed.insert(n).second) return;
            adif::FieldInfo fi = adif::fieldInfo(r.model, n);
            choices.push_back({fi.name, fi.type, fi.brief, fi.details, fi.hasValues});
        };
        for (const std::string &n : adif::fieldNameChoices(r.model, false)) addChoice(n);
        for (const std::string &n : current) addChoice(n);  // e.g. a field already in the list
        [gNewQso.qsoFieldsPanel showFields:current carryHidden:settings::qsoCarryHidden.get() choices:choices];
    } catch (...) {
    }
}

#pragma mark - The radio and spots

static bool qsoHasField(const char *name) {
    for (const adif::QsoField &q : gNewQso.qsoFields)
        if (q.name == name) return true;
    return false;
}

// A new frequency gives FREQ and BAND (and FREQ_RX when split), a new mode MODE and SUBMODE. A value typed after the radio's last
// change stays until it changes again.
void followRadio() {
    static long long lastHz = 0;
    static std::string lastMode, lastSubmode;
    const adif::RadioState &s = radio::state();
    if (!gNewQso.qso || !radio::follow() || !s.any()) {
        if (!s.any()) lastHz = 0, lastMode.clear(), lastSubmode.clear();
        return;
    }
    bool changed = false;
    long long hz = s.txHz ? s.txHz : s.hz;  // FREQ is where you transmit
    if (hz != lastHz) {
        lastHz = hz;
        std::string mhz = adif::mhzText(hz), band = adif::bandForFrequency(mhz);
        if ([gNewQso.qso hasField:"FREQ"]) [gNewQso.qso setValue:mhz forField:"FREQ"], changed = true;
        if (!band.empty() && [gNewQso.qso hasField:"BAND"]) [gNewQso.qso setValue:band forField:"BAND"], changed = true;
        if ([gNewQso.qso hasField:"FREQ_RX"]) [gNewQso.qso setValue:s.txHz && s.hz != s.txHz ? adif::mhzText(s.hz) : "" forField:"FREQ_RX"];
    }
    if (!s.mode.empty() && (s.mode != lastMode || s.submode != lastSubmode)) {
        lastMode = s.mode;
        lastSubmode = s.submode;
        if ([gNewQso.qso hasField:"MODE"]) {
            [gNewQso.qso setValue:s.mode forField:"MODE"];
            if ([gNewQso.qso hasField:"SUBMODE"]) [gNewQso.qso setValue:s.submode forField:"SUBMODE"];
            changed = true;
        }
    }
    if (changed) scheduleQsoCheck();
}

// A program's spot (one with SIG) adds SIG and SIG_INFO rows when the window shows none of SIG_INFO, POTA_REF and WWFF_REF, so its
// reference is logged.
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields) {
    try {
        if (!qsoVisible()) cmdNewQso();
        if (!qsoVisible()) return;
        NppHandle h = adifhost::scintilla();
        bool program = std::any_of(fields.begin(), fields.end(), [](const auto &f) { return f.first == "SIG"; });  // not a plain DX spot
        if (program && !qsoHasField("SIG_INFO") && !qsoHasField("POTA_REF") && !qsoHasField("WWFF_REF")) {
            std::map<std::string, std::string> typed;
            for (const auto &v : [gNewQso.qso values]) typed[v.first] = v.second;
            for (const char *name : {"SIG", "SIG_INFO"})
                if (!qsoHasField(name)) gNewQso.qsoFields.push_back({name, "", false});
            for (adif::QsoField &q : gNewQso.qsoFields)
                if (typed.count(q.name)) q.value = typed[q.name];
            showQsoRows(h, adifhost::lint(h));
        }
        // A satellite's fields each in a row of its own; and an ordinary spot after a satellite's QSO lets go of them.
        const bool satellite = std::any_of(fields.begin(), fields.end(), [](const auto &f) { return f.first == "PROP_MODE"; });
        static const char *const kSatelliteFields[] = {"PROP_MODE", "SAT_NAME", "SAT_MODE", "BAND_RX", "FREQ_RX"};
        if (satellite) {
            std::map<std::string, std::string> typed;
            for (const auto &v : [gNewQso.qso values]) typed[v.first] = v.second;
            bool added = false;
            for (const char *name : kSatelliteFields)
                if (!qsoHasField(name) && std::any_of(fields.begin(), fields.end(), [&](const auto &f) { return f.first == name; }))
                    gNewQso.qsoFields.push_back({name, "", true}), added = true;
            if (added) {
                for (adif::QsoField &q : gNewQso.qsoFields)
                    if (typed.count(q.name)) q.value = typed[q.name];
                showQsoRows(h, adifhost::lint(h));
            }
        } else if (qsoValue("PROP_MODE") == "SAT") {
            for (const char *name : kSatelliteFields)
                if (qsoHasField(name)) [gNewQso.qso setValue:"" forField:name];
        }
        bool mode = false, submode = false;
        for (const auto &f : fields) {
            [gNewQso.qso setValue:f.second forField:f.first];
            mode |= f.first == "MODE";
            submode |= f.first == "SUBMODE";
        }
        if (mode && !submode) [gNewQso.qso setValue:"" forField:"SUBMODE"];  // a CW spot must not keep an earlier USB
        for (const auto &f : fields)
            if (f.first == "CALL") gNewQso.spotCall = adif::lookupCall(f.second);
        scheduleQsoCheck();
        scheduleLookup();  // the spot's call and park: country, distance and the park's history
        settleQso();
        [gNewQso.qso show];
        [gNewQso.qso focusField:satellite && qsoValue("CALL").empty() ? "CALL" : "RST_RCVD"];
    } catch (...) {
    }
}

bool canSetMode() {
    return gNewQso.qso && [gNewQso.qso hasField:"MODE"] && !(radio::follow() && !radio::state().mode.empty());
}

// SSB's sideband isn't carried from an earlier QSO, which may have been on another band: SUBMODE is left empty.
void setModeGroup(int group) {
    if (!canSetMode() || group < 0 || group > 2) return;
    std::pair<std::string, std::string> mode = {group == 0 ? "CW" : group == 1 ? "SSB" : "FT8", ""};
    if (group > 0) try {
            NppHandle h = adifhost::scintilla();
            auto last = adif::lastModeIn(adifhost::text(h), adifhost::lint(h).model, group);
            if (!last.first.empty()) mode = last;
        } catch (...) {
        }
    if (mode.first == "SSB") mode.second.clear();
    [gNewQso.qso setValue:mode.first forField:"MODE"];
    if ([gNewQso.qso hasField:"SUBMODE"]) [gNewQso.qso setValue:mode.second forField:"SUBMODE"];
    scheduleQsoCheck();
}

// A running contest doesn't block Spot Myself: spotMyself asks first (contests often limit spotting yourself).
std::string spotMyselfBlocked() {
    if (!gNewQso.qso) return tr("Spot yourself once New QSO is open.");
    return logspot::spotMyselfBlocked(spotFields([gNewQso.qso values]), false);
}

// Spot Myself: at once, or, while a contest runs, after asking on `window` (the one clicked): End Contest and Spot, Spot Anyway,
// or Cancel.
void spotMyself(NSWindow *window) {
    if (!spotMyselfBlocked().empty()) return;
    void (^spot)(void) = ^{
        if (!gNewQso.qso || !spotMyselfBlocked().empty()) return;
        logspot::spotMyself(spotFields([gNewQso.qso values]), false, ^(const std::string &said) {
            [gNewQso.qso setSpotStatus:ADIFString(said)];
            console::setStatus(said);
        });
    };
    if (!contestRuns()) return spot();
    ui::ask(window, @"spotmyself.contest",
            TF(@"A contest is running: {name}", @{@"name" : ADIFString(runningcontest::label())}),
            T(@"Contests often don't allow spotting yourself. End the contest and spot yourself, or spot yourself anyway?"),
            @[ T(@"End Contest and Spot"), T(@"Spot Anyway"), T(@"Cancel") ], ^(NSInteger chosen) {
                if (chosen == 0) runningcontest::end();
                if (chosen == 0 || chosen == 1) spot();
            });
}

#pragma mark - The calls for the shell

// "log.adi  ·  US-7929 today: 8 of 10", after "Logging to: " in the panel.
void refreshQsoTarget() {
    if (!gNewQso.qso) return;
    std::string line = adifhost::documentName();
    try {
        NppHandle h = adifhost::scintilla();
        std::string progress = station::activationProgress(adifhost::text(h), adifhost::lint(h).model);
        if (!progress.empty()) line += "  ·  " + progress;
        adif::ContestSetup cs = runningcontest::setup();
        if (adif::contestSerial(cs))
            line += "  ·  " + runningcontest::label() + ": STX " +
                    std::to_string(adif::nextSerial(adifhost::text(h), adifhost::lint(h).model, adif::contestIdFor(cs))) + " next";
        else if (cs.preset != adif::ContestPreset::None)
            line += "  ·  " + runningcontest::label();
    } catch (...) {
    }
    [gNewQso.qso setTarget:line];
    gNewQso.qsoTargetLine = line;
    console::setStatus(line);
}

// Whether the active document can take New QSO's records: not text that isn't a log, which a tip says.
static bool takesRecords(NppHandle h, const adif::LintResult &r) {
    if (isBlank(adifhost::text(h)) || !r.model.fields.empty() || !r.model.groups.empty()) return true;
    adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS),
            tr("ADIF Lint: New QSO adds records to an ADIF log. Open an .adi file, or start a new empty document."));
    return false;
}

void cmdNewQso() {
    try {
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lintNow(h);
        if (!takesRecords(h, r)) return;
        adifhost::treatAsAdif();
        loadQsoRows(h, r, false);
        handOnFields();
        refreshQsoTarget();
        [gNewQso.qso setSummary:"" severity:-1];
        [gNewQso.qso show];
        [gNewQso.qso focusField:"CALL"];
        scheduleQsoCheck();
        ADIFPanelShownChanged();
    } catch (...) {
    }
}

void openPanel() {
    const bool away = gNewQso.qso.putAway;  // by the one window, going to a view or a layout without it
    if (!away && !qsoVisible()) return cmdNewQso();
    // A view, a layout or Start Logging moves it or brings it back, and what is typed stays. On text that isn't a log it stays where
    // it is, as New QSO... refuses.
    try {
        NppHandle h = adifhost::scintilla();
        if (!takesRecords(h, adifhost::lintNow(h))) return;
    } catch (...) {
        return;
    }
    [gNewQso.qso show];
    if (away) {  // what it didn't follow meanwhile: the document
        refreshQsoTarget();
        scheduleQsoCheck();
    }
    // The keyboard in its call field, as when it opens, or where it was: in the console its host keeps the request until the panel has
    // its frame.
    if (!away || ![gNewQso.qso focusAgain]) [gNewQso.qso focusField:"CALL"];
    ADIFPanelShownChanged();
}

void toggleNewQso() {
    if (!qsoVisible()) return cmdNewQso();
    [gNewQso.qso hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

void stationChanged() {
    if (!qsoVisible() && !gNewQso.qso.putAway) return;  // put away, it comes back with its rows
    try {
        NppHandle h = adifhost::scintilla();
        loadQsoRows(h, adifhost::lint(h), true, false);
        refreshQsoTarget();
        scheduleQsoCheck();
    } catch (...) {
    }
}

void documentActivated(bool isLog) {
    endEditOnAnotherLog();
    if (!isLog || !holdingLogged() || adifhost::buffer() == gNewQso.loggedBuffer) return;
    // The QSO just logged belongs to the log left, so the panels let it go. CALL is empty while it is held, so QSO Details has no
    // contact, as updateQsoDetails would say; set here also when QSO Details is closed, for when it opens.
    currentqso::setFields([gNewQso.qso values], gNewQso.lookup.filled);
    currentqso::setDetails({});
}

}  // namespace newqso
