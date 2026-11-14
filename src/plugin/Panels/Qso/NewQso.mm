// New QSO's logic: its rows, the check of its values, logging, and following the radio and spots.
#import "Panels/Qso/QsoInternal.h"

#import <Cocoa/Cocoa.h>

#import "Contest.h"
#import "Integrations.h"
#import "L10n.h"
#import "LogSpot.h"
#import "LogTools.h"
#import "Lookup.h"
#import "Map.h"
#import "Network.h"
#import "NewQsoPanel.h"
#import "PluginHost.h"
#import "PluginState.h"
#import "PotaParks.h"
#import "QsoFieldsPanel.h"
#import "Radio.h"
#import "Spots.h"
#import "Station.h"
#import "ToolWindow.h"
#import "Workspace.h"
#include "Scintilla.h"
#include "adif_apps.h"
#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_profiles.h"
#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>
#include <cctype>
#include <ctime>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace pluginstate {

// ── New QSO ─────────────────────────────────────────────────────────────────

std::string utcNow(const char *format) {
    std::time_t now = std::time(nullptr);
    std::tm utc{};
    gmtime_r(&now, &utc);
    char buf[32];
    std::strftime(buf, sizeof buf, format, &utc);
    return buf;
}

std::string documentName() {
    std::string path = currentPath();
    size_t slash = path.find_last_of('/');
    return path.empty() ? adif::i18n::tr("an untitled document") : path.substr(slash == std::string::npos ? 0 : slash + 1);
}

static bool isBlank(std::string_view text) {
    for (char c : text)
        if (c != ' ' && c != '\t' && c != '\r' && c != '\n') return false;
    return true;
}

bool qsoVisible() { return g.qso && g.qso.window.visible; }


struct QsoCheck {
    bool ok = true;
    std::vector<std::pair<int, std::string>> rows;  // per row: severity, message
    std::string summary;
    int severity = -1;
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
    std::string freq = [g.qso valueForField:"FREQ"], band = [g.qso valueForField:"BAND"];
    std::string fromFreq = adif::bandForFrequency(freq);
    if (!fromFreq.empty() && !adif::equalsNoCase(band, fromFreq)) [g.qso setValue:fromFreq forField:"BAND"];
    std::string mode = [g.qso valueForField:"MODE"];
    const adif::LintResult &doc = freshLint(h);
    if (!adif::equalsNoCase(mode, g.qsoMode)) {
        auto lookup = [&](std::string_view k) { return k == "MODE" ? mode : std::string(); };
        [g.qso setChoices:adif::valueChoicesWith(doc.model, "SUBMODE", lookup) forField:"SUBMODE"];
        for (const char *rst : {"RST_SENT", "RST_RCVD"})
            if ([g.qso valueForField:rst] == adif::defaultReport(g.qsoMode))
                [g.qso setValue:adif::defaultReport(mode) forField:rst];
        g.qsoMode = mode;
    }

    c.fields = [g.qso values];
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
    std::string_view text = docText(h);
    std::string header;
    if (!doc.model.groups.empty() && doc.model.groups.front().header && doc.model.groups.front().markerE != adif::kNoPos)
        header = std::string(text.substr(0, doc.model.groups.front().markerE)) + "\n";
    adif::ContestSetup contestNow = contest::setup();
    bool fieldDay = contestNow.preset == adif::ContestPreset::FieldDay || contestNow.preset == adif::ContestPreset::WinterFieldDay;
    adif::FieldList lintFields = c.fields;
    // A word of the exchange that isn't one ADIF's field takes (DX for a section or state, KW for a
    // power): it goes into SRX_STRING only.
    std::vector<std::string> drops = adif::contestDrops(contestNow, c.fields);
    for (auto &f : lintFields)
        if (std::find(drops.begin(), drops.end(), f.first) != drops.end()) f.second.clear();
    adif::BuiltRecord br = adif::buildRecord(lintFields, adif::Layout::RecordPerLine, "\n", lengthUnit(), docUtf8(h));
    adif::LintOptions opt;
    opt.lengthUnit = lengthUnit();
    opt.utf8 = docUtf8(h);
    opt.today = adifhost::utcNow("%Y%m%d");
    opt.fileVersion = g.fileVersion;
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
            c.summary = trf("{call} is already in the contest on {band} {mode} (record {n}): {rule}.",
                            {{"call", call}, {"band", adif::effectiveBand(qso)}, {"mode", cat == "CW" ? "CW" : cat == "PH" ? tr("Phone") : tr("Digital")},
                             {"n", std::to_string(dup.back())}, {"rule", adif::dupeRuleText(contestNow)}});
            c.severity = 1;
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
            c.summary = trf("{call} is already in this log on {band} {mode} this UTC day (record {n}).",
                            {{"call", call}, {"band", get("BAND")}, {"mode", get("MODE")}, {"n", std::to_string(same.back())}});
            c.severity = 1;
        } else if (size_t n = adif::timesWorkedAs(text, doc.model, call)) {
            c.worked = trp("{n} time in this log on other bands, modes or days", "{n} times in this log on other bands, modes or days", (long long)n);
        }
    }
    if (!call.empty()) {
        std::string before = logtools::workedBefore(call);  // "K1ABC: 4 QSOs in 2 other logs; last ..."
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

// New QSO's spot boxes: what each can do for the QSO being entered (its fields, then the station's
// and those carried from the last record), or why it can't.
static void refreshSpotBoxes(const adif::FieldList &shown) {
    if (!g.qso) return;
    g.qsoSpotFields = shown;
    adif::FieldList fields = shown;
    for (const auto &f : station::stationFields()) fields.push_back(f);
    try {
        NppHandle h = currentScintilla();
        std::vector<std::string> names;
        for (const auto &f : shown) names.push_back(f.first);
        if (g.qsoCarryHidden)
            for (auto &f : adif::hiddenStationFields(docText(h), freshLint(h).model, names)) fields.push_back(std::move(f));
    } catch (...) {
    }
    logspot::Ready r = logspot::ready(fields, contest::setup().preset != adif::ContestPreset::None);
    [g.qso setSpotReady:r.cluster clusterTip:ADIFString(r.clusterTip) pota:r.pota potaTip:ADIFString(r.potaTip)];
    [g.qso setSpotClubsotaShown:r.clubsotaShown ready:r.clubsota tip:ADIFString(r.clubsotaTip)];
    [g.qso setSpotHrdlogShown:r.hrdlogShown ready:r.hrdlog tip:ADIFString(r.hrdlogTip)];
    [g.qso setSpotOpenHamClockShown:r.openhamclockShown ready:r.openhamclock tip:ADIFString(r.openhamclockTip)];
}

// The last check of New QSO's values, for Operating Aids: whether it is a duplicate, what is missing.
QsoState gQsoState;
// The lookup's last facts, for QSO Details.
DetailsLookup gDetailsLookup;

static void showQsoCheck(const QsoCheck &c) {
    [g.qso setRowStatus:c.rows];
    [g.qso setSummary:c.summary severity:c.severity];
    refreshSpotBoxes(c.fields);
    gQsoState = {c.duplicate, c.missing};
    if (c.worked != g.lookup.worked) {
        g.lookup.worked = c.worked;
        showLookupInfo();
    }
    updateAids(false, false);
}

void scheduleQsoCheck() {
    if (g.qso) workspace::setQsoFields([g.qso values]);
    updateQsoDetails();
    int64_t mine = ++g.qsoToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != g.qsoToken || !qsoVisible()) return;
        try {
            showQsoCheck(checkQso(currentScintilla()));
        } catch (...) {
        }
    });
}

static void logQso() {
    ++g.qsoToken;  // a check scheduled before the click must not overwrite this result
    try {
        NppHandle h = currentScintilla();
        if (sci(h, SCI_GETREADONLY)) {
            [g.qso setSummary:"This document is read-only." severity:2];
            NSBeep();
            return;
        }
        QsoCheck c = checkQso(h);
        showQsoCheck(c);
        if (!c.ok) {
            [g.qso setSummary:"Fix the fields marked in red, then log." severity:2];
            NSBeep();
            return;
        }
        std::string_view text = docText(h);
        bool blank = isBlank(text);
        adif::LintResult r = lintNow(h);  // a copy: the edit below changes the document
        if (!blank && r.model.fields.empty() && r.model.groups.empty()) {
            [g.qso setSummary:"This document is not an ADIF log. Open an .adi file, or start a new empty document." severity:2];
            NSBeep();
            return;
        }
        if (!r.model.groups.empty() && !r.model.groups.back().header && r.model.groups.back().markerB == adif::kNoPos) {
            [g.qso setSummary:"The log's last record has no <EOR>, so a new record would run into it. Add <EOR> first."
                     severity:2];
            NSBeep();
            return;
        }
        // Station details the window does not show, copied from the log's last record.
        std::vector<std::string> shown;
        for (const auto &f : c.fields) shown.push_back(f.first);
        adif::FieldList hidden;
        if (g.qsoCarryHidden) hidden = adif::hiddenStationFields(text, r.model, shown);
        // The station profile and activation win over the last record, for the fields not shown.
        for (const auto &f : station::stationFields())
            if (std::find(shown.begin(), shown.end(), f.first) == shown.end()) hidden = adif::overlay(hidden, {f});
        for (auto &f : hidden) c.fields.push_back(std::move(f));
        // A running contest's fields: CONTEST_ID, the exchanges, the serial number (for the fields not shown).
        adif::ContestSetup contestNow = contest::setup();
        if (contestNow.preset != adif::ContestPreset::None) {
            int serial = adif::contestSerial(contestNow) ? adif::nextSerial(text, r.model, adif::contestIdFor(contestNow)) : 0;
            adif::FieldList extra = adif::contestFields(contestNow, [g.qso values], serial);
            std::vector<std::string> drops = adif::contestDrops(contestNow, [g.qso values]);  // kept in SRX_STRING only
            c.fields.erase(std::remove_if(c.fields.begin(), c.fields.end(),
                                          [&](const auto &f) { return std::find(drops.begin(), drops.end(), f.first) != drops.end(); }),
                           c.fields.end());
            c.fields = adif::overlay(c.fields, extra);  // the contest's own values win over carried ones
        }
        std::string eol = eolString(h);
        adif::BuiltRecord br = adif::buildRecord(c.fields, adif::recordLayout(text, r.model), eol, lengthUnit(), docUtf8(h));
        adif::TextEdit edit;
        size_t start = 0;
        if (blank) {
            std::string headerText = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), eol);
            edit = {0, text.size(), headerText + br.text};
            start = headerText.size();
        } else {
            edit = adif::appendRecord(text, r.model, br.text, eol, &start);
        }
        applyEdits(h, {edit});
        g.manualBuffers.insert(currentBuffer());
        const adif::LintResult &after = validateNow(h, g.autoValidate);
        sci(h, SCI_GOTOPOS, start);
        sci(h, SCI_SCROLLCARET);

        std::string call, mode;
        for (const auto &f : c.fields) {
            if (f.first == "CALL") call = f.second;
            if (f.first == "MODE") mode = f.second;
        }
        std::string done = trf("Logged {call} as record {n}.", {{"call", call}, {"n", std::to_string(adif::recordCount(after.model))}});
        if (c.severity == 1) done += " " + c.summary;
        // Ready for the next contact: carried fields keep their values.
        for (const adif::QsoField &q : g.qsoFields) {
            if (q.carry || q.name == "QSO_DATE" || q.name == "TIME_ON") continue;
            [g.qso setValue:(q.name == "RST_SENT" || q.name == "RST_RCVD") ? adif::defaultReport(mode) : std::string()
                   forField:q.name];
        }
        if (g.qso.useCurrentTime) [g.qso refreshTime];
        [g.qso setRowStatus:std::vector<std::pair<int, std::string>>(g.qsoFields.size(), {-1, std::string()})];
        [g.qso setSummary:done severity:c.severity == 1 ? 1 : -1];
        refreshQsoTarget();
        workspace::setStatus(done + "  ·  " + g.qsoTargetLine);
        [g.qso focusField:"CALL"];
        updateAids(true, true);
        for (const auto &f : c.fields)  // Chasing: on to the next opportunity
            if (f.first == "CALL") worldmap::qsoLogged(f.second);
        if (workspace::active()) {  // the new QSO chosen on the Map and in the Log Table
            worldmap::showRecord((int)adif::recordCount(after.model));
            logtools::showRecordInTable(start);
        }
        // Spot it, as its boxes say: the station worked on the DX cluster, yourself on pota.app when activating.
        [g.qso setSpotStatus:@""];
        logspot::Wanted wanted;
        wanted.cluster = g.qso.spotCluster && g.qso.spotClusterReady;
        wanted.pota = g.qso.spotPota && g.qso.spotPotaReady;
        wanted.clubsota = g.qso.spotClubsota && g.qso.spotClubsotaReady;
        wanted.hrdlog = g.qso.spotHrdlog && g.qso.spotHrdlogReady;
        wanted.openhamclock = g.qso.spotOpenHamClock && g.qso.spotOpenHamClockReady;
        logspot::afterLog(c.fields, contestNow.preset != adif::ContestPreset::None, wanted,
                          ^(const std::string &said) { [g.qso setSpotStatus:ADIFString(said)]; });
    } catch (...) {
    }
}

static void openQsoFields();
static void showQsoRows(NppHandle h, const adif::LintResult &r);

// (Re)build the New QSO rows from the field list (or the log's own fields).
// With keepValues, what the user has typed into fields that remain is kept.
void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation) {
    std::string_view text = docText(h);
    std::map<std::string, std::string> typed;
    if (keepValues && g.qso)
        for (const auto &v : [g.qso values])
            if (!v.second.empty() && (keepStation || !adif::isStationField(v.first))) typed[v.first] = v.second;
    g.qsoFields = g.qsoFieldList.empty()
                      ? adif::newQsoTemplate(text, r.model, utcNow("%Y%m%d"), utcNow("%H%M%S"))
                      : adif::newQsoTemplateFor(text, r.model, utcNow("%Y%m%d"), utcNow("%H%M%S"), g.qsoFieldList);
    for (adif::QsoField &q : g.qsoFields) {
        auto it = typed.find(q.name);
        if (it != typed.end() && q.name != "QSO_DATE" && q.name != "TIME_ON") q.value = it->second;
    }
    // A log that doesn't name your station yet: the callsign and grid from Settings (Your Station).
    std::vector<std::pair<std::string, std::string>> carried = adif::hiddenStationFields(text, r.model, {});
    for (const auto &mine : {std::pair<std::string, std::string>{"STATION_CALLSIGN", adifhost::setting("stationCall")},
                             std::pair<std::string, std::string>{"MY_GRIDSQUARE", adifhost::setting("stationGrid")}}) {
        const std::string &name = mine.first, &value = mine.second;
        if (value.empty() || std::any_of(carried.begin(), carried.end(), [&](const auto &c) { return c.first == name; })) continue;
        auto row = std::find_if(g.qsoFields.begin(), g.qsoFields.end(), [&](const adif::QsoField &q) { return q.name == name; });
        if (row != g.qsoFields.end()) {
            if (row->value.empty()) row->value = value;
        } else if (g.qsoFieldList.empty()) {
            g.qsoFields.push_back(adif::QsoField{name, value, true});
        }
    }
    // The chosen station profile and the running activation fill their rows (the others are
    // written at logging, see logQso).
    for (const auto &f : station::stationFields())
        for (adif::QsoField &q : g.qsoFields)
            if (q.name == f.first) q.value = f.second;
    // A running contest fills its rows; a contest just stopped leaves them empty, not carried.
    adif::ContestSetup cs = contest::setup();
    adif::FieldList contestValues = adif::contestFields(cs, {}, 0);
    bool stopped = adifhost::setting("contestStopped") == "1";
    if (stopped) adifhost::setSetting("contestStopped", "");
    for (adif::QsoField &q : g.qsoFields) {
        for (const auto &f : contestValues)
            if (q.name == f.first) q.value = f.second;
        if (stopped && (q.name == "CONTEST_ID" || q.name == "STX_STRING" || q.name == "SRX_STRING" || q.name == "STX" || q.name == "SRX" ||
                        q.name == "CLASS" || q.name == "ARRL_SECT"))
            q.value.clear();
    }
    // A running contest asks for the other station's exchange.
    for (const std::string &name : adif::contestRows(cs))
        if (std::none_of(g.qsoFields.begin(), g.qsoFields.end(), [&](const adif::QsoField &q) { return q.name == name; })) {
            auto it = typed.find(name);
            g.qsoFields.push_back(adif::QsoField{name, keepValues && it != typed.end() ? it->second : std::string(), false});
        }
    showQsoRows(h, r);
}

// Give the New QSO window one row per g.qsoFields entry.
static void showQsoRows(NppHandle h, const adif::LintResult &r) {
    std::string_view text = docText(h);
    std::string mode;
    for (const adif::QsoField &q : g.qsoFields)
        if (q.name == "MODE") mode = q.value;
    auto lookup = [&](std::string_view k) { return k == "MODE" ? mode : std::string(); };
    int timeDigits = 6;
    std::vector<ADIFQsoRow> rows;
    std::vector<std::string> shown;
    for (const adif::QsoField &q : g.qsoFields) {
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
    if (!g.qso) {
        g.qso = [[ADIFNewQsoPanel alloc] init];
        g.qso.onChange = ^{
            workspace::setQsoFields([g.qso values]);
            scheduleQsoCheck();
            scheduleLookup();
        };
        g.qso.onLookupChanged = ^(NSInteger source) {
            static const char *const kNames[] = {"off", "country", "qrz", "hamqth"};
            adifhost::setSetting("qsoLookup", kNames[std::clamp<NSInteger>(source, 0, 3)]);
            g.lookup.call.clear();  // look the current call up again
            runLookup();
        };
        g.qso.onEditLookupSettings = ^(NSInteger source) {
            openSettings(source == 2 ? ADIFSourceQRZ : source == 3 ? ADIFSourceHamQTH : source == 1 ? -3 : -1);
        };
        {
            std::string s = adifhost::setting("qsoLookup");
            g.qso.lookupSource = s == "off" ? 0 : s == "qrz" ? 2 : s == "hamqth" ? 3 : 1;  // country data by default
            refreshLookupAccounts(true);
        }
        g.qso.onLog = ^{ logQso(); };
        [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): the Map's button follows
                                                          object:g.qso.window
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { ADIFPanelShownChanged(); }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOperatingStyleChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { updateAids(true, false); }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOpportunitiesChangedNotification  // Chasing's aids follow the spots
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) {
                                                          if (aidsStyle() == adif::styles::OperatingStyle::Chasing) updateAids(false, false);
                                                      }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOfflineChangedNotification  // Portable says so
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { updateAids(false, false); }];
        g.qso.onStationChosen = ^(NSInteger index) {
            if (index >= 0) {
                station::chooseProfile(index);
                return;
            }
            station::cmdStationProfiles();  // "Edit Profiles...": the popup goes back to the profile in use
            NSMutableArray *names = [NSMutableArray array];
            for (const adif::StationProfile &p : station::profiles()) [names addObject:@(p.name.c_str())];
            [g.qso setStations:names selected:station::chosenProfile()];
        };
        g.qso.onCustomize = ^{ openQsoFields(); };
        g.qso.onSpots = ^{ logtools::cmdPotaSpots(); };
        g.qso.onContest = ^{ contest::cmdContest(); };
        logspot::Wanted spotWanted = logspot::wanted();
        g.qso.spotCluster = spotWanted.cluster;
        g.qso.spotPota = spotWanted.pota;
        g.qso.spotClubsota = spotWanted.clubsota;
        g.qso.spotHrdlog = spotWanted.hrdlog;
        g.qso.spotOpenHamClock = spotWanted.openhamclock;
        g.qso.onSpotChanged = ^{
            logspot::Wanted w;
            w.cluster = g.qso.spotCluster, w.pota = g.qso.spotPota, w.clubsota = g.qso.spotClubsota;
            w.hrdlog = g.qso.spotHrdlog, w.openhamclock = g.qso.spotOpenHamClock;
            logspot::setWanted(w);
        };
        // The cluster connecting or dropping changes what its box can do.
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSpotsChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { refreshSpotBoxes(g.qsoSpotFields); }];
        // An account set up, removed or switched shows or hides its box (ClubsOTA, HRDLog.net, OpenHamClock).
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFAccountsChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { refreshSpotBoxes(g.qsoSpotFields); }];
    }
    g.qso.timeDigits = timeDigits;
    g.qsoMode = mode;
    [g.qso setRows:rows];
    // Say which station details will be written without being shown.
    std::string note, fromStation;
    adif::FieldList mine = station::stationFields();
    for (const auto &f : mine)
        if (std::find(shown.begin(), shown.end(), f.first) == shown.end())
            fromStation += (fromStation.empty() ? "" : ", ") + f.first + " " + f.second;
    if (g.qsoCarryHidden)
        for (const auto &f : adif::hiddenStationFields(text, r.model, shown))
            if (std::none_of(mine.begin(), mine.end(), [&](const auto &m) { return m.first == f.first; }))
                note += (note.empty() ? "" : ", ") + f.first + " " + f.second;
    if (!note.empty()) note = trf("Also written, from the last record: {fields}", {{"fields", note}});
    if (!fromStation.empty())
        note = trf("Also written, from the {station}: {fields}", {{"station", station::stationLabel()}, {"fields", fromStation}}) +
               (note.empty() ? "" : ". " + note);
    [g.qso setNote:@(note.c_str())];
    // The station's key fields beside its popup: the window's, else the profile's or activation's,
    // else the last record's.
    {
        adif::FieldList carried = adif::hiddenStationFields(text, r.model, {});
        auto effective = [&](const char *name) -> std::string {
            for (const adif::QsoField &q : g.qsoFields)
                if (q.name == name && !q.value.empty()) return q.value;
            for (const auto &f : mine)
                if (f.first == name && !f.second.empty()) return f.second;
            if (g.qsoCarryHidden)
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
        [g.qso setStationSummary:ADIFString(line.empty() ? tr("nothing set yet: Settings, Your Station, or a profile") : line)];
    }
    std::vector<adif::StationProfile> profiles = station::profiles();
    NSMutableArray *names = [NSMutableArray array];
    for (const adif::StationProfile &p : profiles) [names addObject:@(p.name.c_str())];
    [g.qso setStations:names selected:station::chosenProfile()];
}

static void openQsoFields() {
    try {
        NppHandle h = currentScintilla();
        const adif::LintResult &r = freshLint(h);
        if (!g.qsoFieldsPanel) {
            g.qsoFieldsPanel = [[ADIFQsoFieldsPanel alloc] init];
            g.qsoFieldsPanel.onSave = ^(const std::vector<std::string> &fields, BOOL automatic, BOOL carryHidden) {
                g.qsoFieldList = automatic ? std::vector<std::string>() : fields;
                g.qsoCarryHidden = carryHidden;
                saveSettings();
                try {
                    NppHandle hh = currentScintilla();
                    loadQsoRows(hh, freshLint(hh), true);
                    scheduleQsoCheck();
                } catch (...) {
                }
            };
        }
        std::vector<std::string> current;
        for (const adif::QsoField &q : g.qsoFields) current.push_back(q.name);
        std::vector<ADIFFieldChoice> choices;
        std::set<std::string> listed;
        auto addChoice = [&](const std::string &n) {
            if (n == "EOR" || !listed.insert(n).second) return;
            adif::FieldInfo fi = adif::fieldInfo(r.model, n);
            choices.push_back({fi.name, fi.type, fi.brief, fi.details, fi.hasValues});
        };
        for (const std::string &n : adif::fieldNameChoices(r.model, false)) addChoice(n);
        for (const std::string &n : current) addChoice(n);  // e.g. a field already in the list
        [g.qsoFieldsPanel showFields:current carryHidden:g.qsoCarryHidden choices:choices];
    } catch (...) {
    }
}

static bool qsoHasField(const char *name) {
    for (const adif::QsoField &q : g.qsoFields)
        if (q.name == name) return true;
    return false;
}

// New QSO follows the radio (Radio.h): a new frequency gives FREQ and BAND (and FREQ_RX when split), a new mode MODE
// and SUBMODE, in the rows it shows. A value typed since stays until the radio changes again.
void followRadio() {
    static long long lastHz = 0;
    static std::string lastMode, lastSubmode;
    const adif::RadioState &s = radio::state();
    if (!g.qso || !radio::follow() || !s.any()) {
        if (!s.any()) lastHz = 0, lastMode.clear(), lastSubmode.clear();
        return;
    }
    bool changed = false;
    long long hz = s.txHz ? s.txHz : s.hz;  // FREQ is where you transmit
    if (hz != lastHz) {
        lastHz = hz;
        std::string mhz = adif::mhzText(hz), band = adif::bandForFrequency(mhz);
        if ([g.qso hasField:"FREQ"]) [g.qso setValue:mhz forField:"FREQ"], changed = true;
        if (!band.empty() && [g.qso hasField:"BAND"]) [g.qso setValue:band forField:"BAND"], changed = true;
        if ([g.qso hasField:"FREQ_RX"]) [g.qso setValue:s.txHz && s.hz != s.txHz ? adif::mhzText(s.hz) : "" forField:"FREQ_RX"];
    }
    if (!s.mode.empty() && (s.mode != lastMode || s.submode != lastSubmode)) {
        lastMode = s.mode;
        lastSubmode = s.submode;
        if ([g.qso hasField:"MODE"]) {
            [g.qso setValue:s.mode forField:"MODE"];
            if ([g.qso hasField:"SUBMODE"]) [g.qso setValue:s.submode forField:"SUBMODE"];
            changed = true;
        }
    }
    if (changed) scheduleQsoCheck();
}

// A spot picked in POTA Spots: fill New QSO, adding SIG and SIG_INFO rows when
// the window shows neither SIG_INFO nor POTA_REF, so the park is logged.
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields) {
    try {
        if (!qsoVisible()) cmdNewQso();
        if (!qsoVisible()) return;
        NppHandle h = currentScintilla();
        bool program = std::any_of(fields.begin(), fields.end(), [](const auto &f) { return f.first == "SIG"; });  // not a plain DX spot
        if (program && !qsoHasField("SIG_INFO") && !qsoHasField("POTA_REF") && !qsoHasField("WWFF_REF")) {
            std::map<std::string, std::string> typed;
            for (const auto &v : [g.qso values]) typed[v.first] = v.second;
            for (const char *name : {"SIG", "SIG_INFO"})
                if (!qsoHasField(name)) g.qsoFields.push_back({name, "", false});
            for (adif::QsoField &q : g.qsoFields)
                if (typed.count(q.name)) q.value = typed[q.name];
            showQsoRows(h, freshLint(h));
        }
        bool mode = false, submode = false;
        for (const auto &f : fields) {
            [g.qso setValue:f.second forField:f.first];
            mode |= f.first == "MODE";
            submode |= f.first == "SUBMODE";
        }
        if (mode && !submode) [g.qso setValue:"" forField:"SUBMODE"];  // a CW spot must not keep an earlier USB
        scheduleQsoCheck();
        scheduleLookup();  // the spot's call and park: country, distance and the park's history
        [g.qso show];
        [g.qso focusField:"RST_RCVD"];
    } catch (...) {
    }
}

// "Logging to: log.adi  ·  US-7929 today: 8 of 10".
void refreshQsoTarget() {
    if (!g.qso) return;
    std::string line = documentName();
    try {
        NppHandle h = currentScintilla();
        std::string progress = station::activationProgress(docText(h), freshLint(h).model);
        if (!progress.empty()) line += "  ·  " + progress;
        adif::ContestSetup cs = contest::setup();
        if (adif::contestSerial(cs))
            line += "  ·  " + contest::label() + ": STX " + std::to_string(adif::nextSerial(docText(h), freshLint(h).model, adif::contestIdFor(cs))) + " next";
        else if (cs.preset != adif::ContestPreset::None)
            line += "  ·  " + contest::label();
    } catch (...) {
    }
    [g.qso setTarget:line];
    g.qsoTargetLine = line;
    workspace::setStatus(line);
}

void cmdNewQso() {
    try {
        NppHandle h = currentScintilla();
        std::string_view text = docText(h);
        const adif::LintResult &r = lintNow(h);
        if (!isBlank(text) && r.model.fields.empty() && r.model.groups.empty()) {
            showTip(h, sci(h, SCI_GETCURRENTPOS),
                    tr("ADIF Lint: New QSO adds records to an ADIF log. Open an .adi file, or start a new empty document."));
            return;
        }
        g.manualBuffers.insert(currentBuffer());
        loadQsoRows(h, r, false);
        workspace::setQsoFields([g.qso values]);
        refreshQsoTarget();
        [g.qso setSummary:"" severity:-1];
        [g.qso show];
        [g.qso focusField:"CALL"];
        scheduleQsoCheck();
        ADIFPanelShownChanged();
    } catch (...) {
    }
}

}  // namespace pluginstate
