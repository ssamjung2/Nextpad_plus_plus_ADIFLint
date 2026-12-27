// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' facts and choices: see AidsInternal.h. Its parts: the activity, each activity's settings and the look's choices, your
// QSOs with the call before and the log's uploads, and what the aids read of New QSO (the field Note writes in, the scripts' mode).
#import "Panels/Qso/AidsInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Services/Hunt.h"
#import "Services/Opportunities.h"
#import "Services/RunningContest.h"
#import "Services/Satellites.h"
#import "Services/Station.h"
#import "UI/Theme.h"
#include "adif_aids.h"
#include "adif_enrich.h"
#include "adif_satellites.h"
#include "adif_scripts.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <optional>
#include <set>
#include <sstream>
#include <string>
#include <string_view>
#include <vector>

namespace aidspanel {

AidsState gAids;

#pragma mark - The activity

bool aidsContest() { return runningcontest::setup().preset != adif::ContestPreset::None; }

// The harness's activity, in place of what is going on (+[ADIFAidsPanel useActivityForTests:]); none: what is going on.
static std::optional<aids::Activity> gActivityForTests;
void useActivityForTests(std::optional<aids::Activity> activity) { gActivityForTests = activity; }

// New QSO's contact is by a satellite.
static bool qsoBySatellite() { return gNewQso.qso && (qsoValue("PROP_MODE") == "SAT" || !qsoValue("SAT_NAME").empty()); }

std::string aidsSatellite() {
    const std::string named = gNewQso.qso ? qsoValue("SAT_NAME") : "";
    if (named.empty()) return satellites::inHand();
    // Between contacts New QSO still has the last one's: the Map's choice is the newer.
    const bool between = qsoValue("CALL").empty() && !satellites::inHand().empty() && !aidsContest();
    return between ? satellites::inHand() : named;
}

bool aidsSatelliteInHand() { return aidsActivity() == aids::Activity::Satellite; }

aids::Activity aidsActivity() {
    if (gActivityForTests) return *gActivityForTests;
    if (qsoBySatellite()) return aids::Activity::Satellite;
    if (!satellites::inHand().empty() && !aidsContest()) {
        const std::string used = gNewQso.qso ? qsoValue("CALL") : "";
        if (used.empty() || adif::lookupCall(used) != gNewQso.spotCall) return aids::Activity::Satellite;
    }
    if (station::activation().active || aidsContest()) return aids::Activity::Activating;
    const std::string call = gNewQso.qso ? qsoValue("CALL") : "";
    if (call.empty()) return aids::Activity::Everyday;
    if (!gNewQso.spotCall.empty() && adif::lookupCall(call) == gNewQso.spotCall) return aids::Activity::Hunting;
    if (hunt::shows(call)) return aids::Activity::Hunting;  // one the Spots panel or the Map shows from the hunt
    return opportunities::spotInfoFor(call, 1).empty() ? aids::Activity::Everyday : aids::Activity::Hunting;
}

#pragma mark - The settings

// A setting's comma-separated words.
static std::vector<std::string> aidsList(const std::string &v) {
    std::vector<std::string> out;
    std::stringstream in(v);
    for (std::string t; std::getline(in, t, ',');)
        if (!t.empty()) out.push_back(t);
    return out;
}

// The families aidsLevel, aidsTiming, aidsTopicsOff and aidsHistory, each activity's under its key (aids::activityKey):
// "aidsLevelSocial", "aidsTimingPortable".
std::set<std::string> aidsTopicsOff(aids::Activity a) {
    std::set<std::string> off;
    std::string v = settings::aidsTopicsOff.text(aids::activityKey(a));
    if (v.empty()) {  // as at first: age and career off
        for (int i = 0; i < aids::kCategoryCount; ++i)
            if (!aids::onAtFirst((aids::Category)i)) off.insert(std::string(aids::categoryId((aids::Category)i)));
    } else if (v != "-") {
        for (const std::string &t : aidsList(v)) off.insert(t);
    }
    return off;
}
void saveTopicsOff(aids::Activity a, const std::set<std::string> &off) {
    std::string v;
    for (const std::string &t : off) v += (v.empty() ? "" : ",") + t;
    settings::aidsTopicsOff.setText(aids::activityKey(a), v.empty() ? "-" : v);
}
std::set<std::string> aidsDismissed() {
    std::set<std::string> out;
    for (const std::string &t : aidsList(settings::aidsDismissed.get())) out.insert(t);
    return out;
}

int aidsChoice(const std::string &v, const std::vector<const char *> &ids, int otherwise) {
    for (size_t i = 0; i < ids.size(); ++i)
        if (v == ids[i]) return (int)i;
    return otherwise;
}
// "minimal", which development builds wrote before these three layouts, reads as the list; its line stays until another is chosen.
const std::vector<const char *> kAidsSizes = {"small", "medium", "large"}, kAidsLayouts = {"list", "cards", "display"},
                                       kAidsFonts = {"system", "rounded", "monospaced", "serif"},
                                       kAidsColours = {"plain", "style", "accent", "green", "amber", "blue"};
const std::vector<const char *> kAidsHistory = {"0", "1", "3", "10"};
size_t aidsHistoryCount(aids::Activity a) {
    int otherwise = a == aids::Activity::Activating ? 1 : 2;  // Activating brief
    return (size_t)std::atoi(kAidsHistory[(size_t)aidsChoice(settings::aidsHistory.text(aids::activityKey(a)), kAidsHistory, otherwise)]);
}

NSColor *aidsTint(aids::Activity a) {
    int colour = aidsChoice(settings::aidsColour.text(), kAidsColours, 0);
    switch (colour) {
        case 1: return theme::activityAccent((int)a);
        case 2: return NSColor.controlAccentColor;
        case 3:
        case 4:
        case 5: return theme::srgb(theme::statusDisplayColours(kAidsColours[(size_t)colour])->lit);
    }
    return nil;
}
theme::StatusDisplayColours aidsDisplayColours(aids::Activity a) {
    int colour = aidsChoice(settings::aidsColour.text(), kAidsColours, 0);
    if (colour == 1 || colour == 2) return theme::statusDisplayLitIn(aidsTint(a));
    return *theme::statusDisplayColours(colour >= 3 ? kAidsColours[(size_t)colour] : "white");
}

#pragma mark - The log

void aidsEarlier(NppHandle h, const std::string &call) {
    if (call == gAids.earlierFor && adifhost::editCount() == gAids.earlierEdit && adifhost::buffer() == gAids.earlierBuffer) return;
    gAids.earlierFor = call, gAids.earlierEdit = adifhost::editCount(), gAids.earlierBuffer = adifhost::buffer();
    gAids.earlier = 0, gAids.earlierNotes.clear(), gAids.lastQso.clear(), gAids.history.clear();
    if (call.empty()) return;
    std::string me = adif::lookupCall(call), lastWhen;
    for (const adif::Record &rec : adif::records(adifhost::text(h), adifhost::lint(h).model)) {
        if (adif::lookupCall(rec.get("CALL")) != me) continue;
        ++gAids.earlier;
        AidsEarlierQso q;
        for (const char *f : {"NOTES", "COMMENT"})
            if (std::string n = rec.get(f); !n.empty()) {
                gAids.earlierNotes += (gAids.earlierNotes.empty() ? "" : "  ·  ") + n;
                q.notes += (q.notes.empty() ? "" : "  ·  ") + n;
            }
        std::string d = rec.get("QSO_DATE");
        if (d.size() == 8) d = d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2);
        q.when = d, q.band = rec.get("BAND"), q.mode = rec.get("MODE"), q.name = rec.get("NAME"), q.qth = rec.get("QTH");
        q.sent = rec.get("RST_SENT"), q.rcvd = rec.get("RST_RCVD");
        std::string when = rec.get("QSO_DATE") + rec.get("TIME_ON");
        if (when >= lastWhen) {
            lastWhen = when;
            gAids.lastQso = trf("{date} on {band} {mode}", {{"date", d}, {"band", q.band}, {"mode", q.mode}});
        }
        q.when = when.size() >= 8
                     ? d + (rec.get("TIME_ON").size() >= 4 ? " " + rec.get("TIME_ON").substr(0, 2) + ":" + rec.get("TIME_ON").substr(2, 2) : "")
                     : d;
        gAids.history.push_back(std::move(q));
    }
    std::stable_sort(gAids.history.begin(), gAids.history.end(), [](const AidsEarlierQso &a, const AidsEarlierQso &b) { return a.when > b.when; });
}

void aidsSync(NppHandle h) {
    if (adifhost::editCount() == gAids.syncEdit && adifhost::buffer() == gAids.syncBuffer && gAids.syncBuffer) return;
    gAids.syncEdit = adifhost::editCount(), gAids.syncBuffer = adifhost::buffer();
    gAids.services.clear(), gAids.waiting = 0;
    std::string_view text = adifhost::text(h);
    const adif::DocModel &m = adifhost::lint(h).model;
    std::set<int> waiting;
    for (size_t k = 0; k < adif::kUploadServices; ++k) {
        adif::UploadService s = (adif::UploadService)k;
        std::vector<adif::UploadItem> items = adif::uploadItems(text, m, s);
        if (std::none_of(items.begin(), items.end(), [](const adif::UploadItem &i) { return i.done; })) continue;
        gAids.services.push_back(adif::uploadServiceName(s));
        for (const adif::UploadItem &i : items)
            if (adif::uploadWanted(i)) waiting.insert(i.group);
    }
    gAids.waiting = waiting.size();
}

const AidsSatelliteQsos &aidsSatelliteQsos(NppHandle h, const std::string &name) {
    static AidsSatelliteQsos found;
    static adifhost::Version read;
    static std::string readFor;
    const std::string key = adif::sat::nameKey(name);
    if (adifhost::current(h, read) && key == readFor) return found;
    found = {};
    std::string newest;
    for (const adif::Record &rec : adif::records(adifhost::text(h), adifhost::lint(h).model)) {
        if (key.empty() || adif::sat::nameKey(rec.get("SAT_NAME")) != key) continue;
        ++found.count;
        newest = std::max(newest, rec.get("QSO_DATE"));
    }
    if (newest.size() == 8) found.last = newest.substr(0, 4) + "-" + newest.substr(4, 2) + "-" + newest.substr(6, 2);
    read = adifhost::version(h), readFor = key;
    return found;
}

#pragma mark - New QSO

std::string aidsNoteField() { return [gNewQso.qso hasField:"NOTES"] ? "NOTES" : [gNewQso.qso hasField:"COMMENT"] ? "COMMENT" : ""; }

std::optional<sc::ModeGroup> aidsModeGroup() {
    std::string chosen = settings::aidsScriptsMode.get();
    if (std::optional<sc::ModeGroup> g0 = sc::parseModeGroup(chosen)) return g0;
    return gNewQso.qso ? sc::modeGroupOf(qsoValue("MODE"), qsoValue("SUBMODE")) : std::nullopt;
}

}  // namespace aidspanel
