// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// New QSO's call lookup: see QsoInternal.h and NewQso.h. Its parts: what the lookup says (its facts, DISTANCE), QSO Details worked
// out, the lookup itself (the country data, then the callbook chosen) and the contact settled, and Look up's callbooks in Accounts'
// order.
//
// Network:    QRZ.com's XML service or HamQTH, with its account, for the callbook chosen in Look up (Services/Lookup.h); nothing
//             for Off or the country data. The answer comes on the main queue.
#import "Panels/Qso/QsoInternal.h"

#import <Cocoa/Cocoa.h>

#import "Panels/Qso/AidsInternal.h"
#import "Services/Country.h"
#import "Services/CurrentQso.h"
#import "Foundation/L10n.h"
#import "Services/LogsFolder.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Services/LotwUsers.h"
#import "Panels/Qso/QsoPanel.h"
#import "Foundation/PluginHost.h"
#import "Services/PotaParks.h"
#import "Foundation/Strings.h"
#import "Windowing/Panels.h"
#include "adif_country.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_facts.h"
#include "adif_geo.h"
#include "adif_layout.h"
#include "adif_lint.h"
#include "adif_needs.h"
#include "adif_tools.h"
#include "adif_world.h"

#include <algorithm>
#include <cctype>
#include <ctime>
#include <map>
#include <string>
#include <vector>

namespace newqso {

#pragma mark - What the lookup says

static std::string trimmed(std::string v) {
    while (!v.empty() && (v.back() == ' ' || v.back() == '\t')) v.pop_back();
    while (!v.empty() && (v.front() == ' ' || v.front() == '\t')) v.erase(0, 1);
    return v;
}

std::string qsoValue(const char *name) { return trimmed([gNewQso.qso valueForField:name]); }

// Fill a shown, still empty field, remembering it so a new call can take it back.
static void lookupFill(const std::string &name, const std::string &value) {
    if (value.empty() || ![gNewQso.qso hasField:name] || !qsoValue(name.c_str()).empty()) return;
    [gNewQso.qso setValue:value forField:name];
    gNewQso.lookup.filled[name] = value;
}

static std::string myGrid() {
    std::string grid = qsoValue("MY_GRIDSQUARE");
    if (!grid.empty()) return grid;
    try {
        NppHandle h = adifhost::scintilla();
        for (const auto &f : adif::hiddenStationFields(adifhost::text(h), adifhost::lint(h).model, {}))
            if (f.first == "MY_GRIDSQUARE") return f.second;
    } catch (...) {
    }
    return settings::stationGrid.get();  // Settings: Your Station
}

// The facts: what the lookup and the window say (the operator, country, grid, distance and bearings, local time), then LoTW, your
// QSOs with the call, and its references (POTA, WWFF, SOTA), with what the logs say of each.
void showLookupInfo() {
    if (!gNewQso.qso) return;
    std::string call = qsoValue("CALL");
    bool lookingUp = gNewQso.qso.lookupSource > 0;
    auto known = [](const char *f) {  // the window's, else the callbook's
        std::string v = qsoValue(f);
        return !v.empty() ? v : gNewQso.lookup.callbook.count(f) ? gNewQso.lookup.callbook[f] : std::string();
    };
    adif::LookupSubject s;
    s.call = call;
    s.name = known("NAME"), s.qth = known("QTH"), s.state = known("STATE");
    s.grid = qsoValue("GRIDSQUARE");
    if (s.grid.empty() && gNewQso.lookup.callbook.count("GRIDSQUARE")) s.grid = gNewQso.lookup.callbook["GRIDSQUARE"], s.gridFromCallbook = true;
    s.away = gNewQso.lookup.away;
    adif::CountryInfo entity;
    if (lookingUp && !call.empty() && !ADIFCountries().empty() && ADIFCountries().lookup(call, &entity)) s.entity = &entity;
    if (s.entity) s.country = adif::countryFields(ADIFCountries(), call)["COUNTRY"];  // ADIF's name for it
    s.myGrid = myGrid();
    s.miles = settings::mapListUnits.get() == "mi";
    s.now = (long long)time(nullptr);
    std::vector<adif::LookupFact> facts = adif::lookupFacts(s);
    if (std::string lotw = ADIFLotwNote(call); !lotw.empty()) facts.push_back({tr("QSL"), lotw, ""});  // "LoTW user (last upload ...)"
    if (!gNewQso.lookup.worked.empty()) facts.push_back({tr("Worked before"), gNewQso.lookup.worked, ""});
    for (const char *f : {"SIG_INFO", "POTA_REF", "WWFF_REF", "SOTA_REF"}) {
        std::string refs = qsoValue(f);
        size_t start = 0;
        while (start < refs.size()) {
            size_t comma = refs.find(',', start);
            std::string ref = refs.substr(start, comma == std::string::npos ? std::string::npos : comma - start);
            start = comma == std::string::npos ? refs.size() : comma + 1;
            if (adif::isPotaRef(ref) || adif::isAdifWwffRef(ref) || adif::isAdifSotaRef(ref)) {
                std::string line = logsfolder::referenceLine(ref);
                if (std::none_of(facts.begin(), facts.end(), [&](const adif::LookupFact &x) { return x.value == line; }))
                    facts.push_back({tr("Reference"), line, ""});
            }
        }
    }
    // DISTANCE, when the window asks for it and you haven't typed one.
    std::string km = adif::gridDistanceKm(s.myGrid, s.grid);
    if (!km.empty() && [gNewQso.qso hasField:"DISTANCE"] && (qsoValue("DISTANCE").empty() || gNewQso.lookup.filled.count("DISTANCE"))) {
        [gNewQso.qso setValue:km forField:"DISTANCE"];
        gNewQso.lookup.filled["DISTANCE"] = km;
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (const adif::LookupFact &f : facts) [rows addObject:@[ ADIFString(f.label), ADIFString(f.value), ADIFString(f.tip) ]];
    [gNewQso.qso setLookupFacts:rows message:ADIFString(gNewQso.lookup.message) severity:-1];
    gDetailsLookup = {call, s.name, s.qth, s.state, s.country.empty() && s.entity ? s.entity->name : s.country, facts};
    handOnFields();  // what the lookup filled or took back, before its grid
    auto home = gNewQso.lookup.callbook.find("GRIDSQUARE");  // for the call it was looked up for, not always the one typed
    currentqso::setLookupGrid(gNewQso.lookup.call, home != gNewQso.lookup.callbook.end() ? home->second : "");
    updateQsoDetails();
    aidspanel::updateAids(true, false);  // the lookup filled what it could: a natural pause
}

#pragma mark - QSO Details

// The active log: its QSOs, and what has been worked (kept until the log changes).
struct LogKnown {
    intptr_t buffer = 0;
    uint64_t edit = UINT64_MAX;
    std::vector<adif::MapQso> qsos;
    adif::WorkedIndex worked;
};
static const LogKnown &logKnown() {
    static LogKnown log;
    try {
        NppHandle h = adifhost::scintilla();
        if (log.buffer != adifhost::buffer() || log.edit != adifhost::editCount()) {
            const adif::LintResult &r = adifhost::lint(h);
            adif::MapContext context;
            context.countries = &ADIFCountries();
            context.parks = &ADIFPotaParks();
            log.qsos = adif::mapData(adifhost::text(h), r.model, adif::MapFilter(), context).qsos;
            log.worked = adif::workedIndex(log.qsos, &ADIFCountries());
            log.buffer = adifhost::buffer(), log.edit = adifhost::editCount();
        }
    } catch (...) {
    }
    return log;
}

// The contact as contactInterest needs it, its fields' values from `value`; `now`: on today's UTC day.
template <class Value>
static adif::ContactSubject subjectOf(const std::string &call, Value value, bool now) {
    adif::ContactSubject c;
    c.call = call, c.band = value("BAND"), c.mode = value("MODE");
    c.date8 = value("QSO_DATE");
    if (c.date8.empty() || now) c.date8 = adifhost::utcNow("%Y%m%d");
    std::string refs = value("POTA_REF"), sig = value("SIG");
    c.program = !refs.empty() ? "POTA" : sig;
    if (refs.empty()) refs = value("SIG_INFO");
    for (size_t start = 0; start < refs.size();) {
        size_t comma = refs.find(',', start);
        std::string ref = refs.substr(start, comma == std::string::npos ? std::string::npos : comma - start);
        ref.erase(0, ref.find_first_not_of(' '));
        if (!ref.empty()) c.refs.push_back(ref);
        start = comma == std::string::npos ? refs.size() : comma + 1;
    }
    if (c.program.empty() && !c.refs.empty() && adif::isPotaRef(c.refs[0])) c.program = "POTA";
    c.activating = settings::activationActive.get();
    return c;
}

std::vector<adif::Interest> contactReasons() {
    std::string call = qsoValue("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    if (call.empty()) return {};
    const LogKnown &log = logKnown();
    return adif::contactInterest(log.worked, log.qsos, subjectOf(call, qsoValue, gNewQso.qso.useCurrentTime), &ADIFCountries(),
                                 adif::watchList(settings::mapWatch.get()));
}

// Who New QSO's call is and where, why the contact is worth having (adif::contactInterest, against this log, as the Map's selected
// panel says it for a spot), the lookup's facts, this QSO, and your QSOs with the call. After Log QSO, until the next call: the QSO
// as logged, marked so, with no reasons to have it (it is in the log, so what made it new is worked).
void updateQsoDetails() {
    if (!gNewQso.qso || !panels::shown(adif::layout::kQsoDetails)) return;
    currentqso::Details d;
    d.logged = holdingLogged();
    auto value = [&](const char *name) {
        if (!d.logged) return qsoValue(name);
        for (const auto &[f, v] : currentqso::fields())
            if (f == name) return trimmed(v);
        return std::string();
    };
    std::string call = value("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    if (call.empty()) return currentqso::setDetails(d);
    d.call = call;
    bool looked = gDetailsLookup.call == call;  // the lookup's facts are for this call
    std::string name = value("NAME"), qth = value("QTH"), state = value("STATE");
    if (looked) {
        if (name.empty()) name = gDetailsLookup.name;
        if (qth.empty()) qth = gDetailsLookup.qth;
        if (state.empty()) state = gDetailsLookup.state;
    }
    d.who = name;
    for (const std::string &part : {qth, state, looked ? gDetailsLookup.country : std::string()})
        if (!part.empty()) d.where += (d.where.empty() ? "" : " \u00B7 ") + part;
    if (looked)
        for (const adif::LookupFact &f : gDetailsLookup.facts)
            if (f.label != tr("Operator")) d.facts.push_back({f.label, f.value});  // the operator is the heading

    const LogKnown &log = logKnown();
    const adif::ContactSubject c = subjectOf(call, value, gNewQso.qso.useCurrentTime && !d.logged);
    if (!d.logged)
        for (const adif::Interest &i : contactReasons()) d.why.push_back({(int)i.kind, i.text});

    // This QSO, as it will be logged (or was).
    std::string freq = value("FREQ"), rstS = value("RST_SENT"), rstR = value("RST_RCVD");
    for (const std::string &part : {c.band, freq.empty() ? std::string() : freq + " MHz", c.mode})
        if (!part.empty()) d.qso += (d.qso.empty() ? "" : " \u00B7 ") + part;
    if (!rstS.empty() || !rstR.empty())
        d.qso += (d.qso.empty() ? "" : " \u00B7 ") +
                 trf("{sent} sent, {rcvd} received", {{"sent", rstS.empty() ? "-" : rstS}, {"rcvd", rstR.empty() ? "-" : rstR}});

    // Your QSOs with the call, newest first.
    std::string key = adif::lookupCall(call);
    std::vector<const adif::MapQso *> mine;
    for (const adif::MapQso &q : log.qsos)
        if (adif::lookupCall(q.call) == key) mine.push_back(&q);
    std::stable_sort(mine.begin(), mine.end(), [](const adif::MapQso *a, const adif::MapQso *b) { return a->date8 + a->time > b->date8 + b->time; });
    for (size_t i = 0; i < mine.size() && i < 6; ++i)
        d.history.push_back(mine[i]->date + "  " + mine[i]->time + "  " + mine[i]->band + "  " + mine[i]->mode +
                            (mine[i]->confirmed ? "  \u2713" : ""));
    if (mine.size() > 6) d.history.push_back(trf("and {n} more", {{"n", std::to_string(mine.size() - 6)}}));
    currentqso::setDetails(d);
}

#pragma mark - The lookup

// CALL as it is looked up.
static std::string callTyped() {
    std::string call = qsoValue("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    return call;
}

void settleQso() {
    if (!gNewQso.qso) return;
    const std::string call = callTyped();
    if (call.empty()) return;
    // Asked, or about to be (scheduleLookup: the call was typed a moment ago).
    currentqso::settle(gNewQso.qso.lookupSource >= 2 && (call != gNewQso.lookup.call || gNewQso.lookup.asking));
}

// The lookup has all it will have for its call, which has settled, unless another is typed already.
static void lookupAnswered() {
    gNewQso.lookup.asking = false;
    if (callTyped() == gNewQso.lookup.call) currentqso::settle(false);
}

void runLookup() {
    if (!qsoVisible()) return;
    const std::string call = callTyped();
    if (call == gNewQso.lookup.call) {
        showLookupInfo();
        return;
    }
    // A new call: take back what the last lookup filled, if you haven't changed it.
    for (const auto &f : gNewQso.lookup.filled)
        if (qsoValue(f.first.c_str()) == f.second) [gNewQso.qso setValue:"" forField:f.first];
    gNewQso.lookup.filled.clear();
    gNewQso.lookup.callbook.clear();
    gNewQso.lookup.service.clear();
    gNewQso.lookup.message.clear();
    gNewQso.lookup.away = false;
    gNewQso.lookup.asking = false;
    gNewQso.lookup.call = call;
    NSInteger source = gNewQso.qso.lookupSource;
    if (call.empty() || source == 0) {
        showLookupInfo();
        if (!call.empty()) lookupAnswered();  // Look up Off: nothing to wait for, so the call has settled at its pause
        return;
    }
    adif::FieldMap country = adif::countryFields(ADIFCountries(), call);
    for (const char *f : {"DXCC", "COUNTRY", "CQZ", "ITUZ", "CONT"})
        if (country.count(f)) lookupFill(f, country[f]);
    showLookupInfo();
    scheduleQsoCheck();
    if (source < 2) return lookupAnswered();
    ADIFSource src = source == 2 ? ADIFSourceQRZ : ADIFSourceHamQTH;
    if (!integrations::usableUser(src == ADIFSourceQRZ ? "qrz-xml" : "hamqth")) {
        gNewQso.lookup.message = trf("No {service} account: add one in Settings", {{"service", ADIFSourceName(src).UTF8String}});
        showLookupInfo();
        lookupAnswered();
        return;
    }
    if (!gNewQso.lookup.client || gNewQso.lookup.clientSource != source) {
        gNewQso.lookup.client = [[ADIFCallbookClient alloc] initWithSource:src agent:@"ADIFLint-" ADIFLINT_VERSION];
        gNewQso.lookup.clientSource = source;
    }
    std::string base = adif::lookupCall(call);
    gNewQso.lookup.asking = true;
    [gNewQso.lookup.client lookup:@(base.c_str())
                       completion:^(BOOL found, const std::map<std::string, std::string> &raw, NSString *error, BOOL fatal) {
                           if (gNewQso.lookup.call != call) return;
                           gNewQso.lookup.asking = false;
                           if (!qsoVisible()) return;
                           std::string name = ADIFSourceName(src).UTF8String;
                           if (!found) {
                               gNewQso.lookup.message = name + ": " + (error ? std::string(error.UTF8String)
                                                                             : trf("{call} not found", {{"call", base}}));
                               if (fatal) gNewQso.lookup.client = nil;  // sign in again next time
                               showLookupInfo();
                               lookupAnswered();
                               return;
                           }
                           adif::FieldMap f = src == ADIFSourceQRZ ? adif::mapQrz(raw) : adif::mapHamQth(raw);
                           // A callbook gives the station's home: not where a portable or park station is.
                           bool away = adif::isPortableCall(call);
                           for (const char *ref : {"SIG_INFO", "POTA_REF", "SOTA_REF", "WWFF_REF"}) away |= !qsoValue(ref).empty();
                           for (const char *k : {"NAME", "QTH", "STATE", "CNTY", "GRIDSQUARE", "COUNTRY", "DXCC", "CQZ", "ITUZ", "CONT",
                                                 "IOTA", "LAT", "LON"})
                               if (f.count(k) && !(away && adif::isLocationField(k))) lookupFill(k, f[k]);
                           if (away)
                               for (const char *k : {"GRIDSQUARE", "STATE", "CNTY", "QTH", "LAT", "LON"}) f.erase(k);
                           gNewQso.lookup.callbook = f;
                           gNewQso.lookup.service = name;
                           gNewQso.lookup.away = away;
                           showLookupInfo();
                           scheduleQsoCheck();
                           lookupAnswered();
                       }];
}

void forgetLookup() {
    ++gNewQso.lookup.token;  // a lookup scheduled for the logged call
    gNewQso.lookup.call.clear();  // its answer fails the completion's guard
    gNewQso.lookup.filled.clear();  // the fields were emptied: a value typed in the next contact is the user's, never taken back
    gNewQso.lookup.callbook.clear();
    gNewQso.lookup.service.clear();
    gNewQso.lookup.message.clear();
    gNewQso.lookup.away = false;
    gNewQso.lookup.asking = false;
}

void scheduleLookup() {
    if (editingLogged()) return;  // a logged QSO's rows are as it was logged: nothing filled into them
    int64_t mine = ++gNewQso.lookup.token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == gNewQso.lookup.token) runLookup();
    });
}

#pragma mark - The callbooks

// Look up's callbooks in the order of Accounts, with the default marked: the first callbook account that is on, which
// Look up starts with (dragging another above it in Settings changes it).
void refreshLookupAccounts(bool startWithDefault) {
    if (!gNewQso.qso) return;
    NSMutableArray<NSNumber *> *order = [NSMutableArray array];
    auto tagOf = [](const std::string &integration) -> NSInteger { return integration == "qrz-xml" ? 2 : integration == "hamqth" ? 3 : -1; };
    for (const integrations::Account &a : integrations::listed(integrations::Scope::Account))
        if (a.label.empty() && tagOf(a.integration) > 0) [order addObject:@(tagOf(a.integration))];
    for (NSNumber *tag in @[ @2, @3 ])
        if (![order containsObject:tag]) [order addObject:tag];
    const integrations::Account *chosen = integrations::lookupAccount();
    NSInteger tag = chosen ? tagOf(chosen->integration) : -1;
    [gNewQso.qso setLookupOrder:order default:tag];
    if (startWithDefault && tag > 0 && gNewQso.qso.lookupSource != tag) {
        gNewQso.qso.lookupSource = tag;
        settings::qsoLookup.set(tag == 2 ? "qrz" : "hamqth");
        gNewQso.lookup.call.clear();
        runLookup();
    }
}

}  // namespace newqso
