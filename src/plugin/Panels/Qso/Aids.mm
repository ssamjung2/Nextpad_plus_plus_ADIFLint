// Operating Aids' facts and choices: each style's settings, your QSOs with the call before, the log's uploads.
#import "Panels/Qso/AidsInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#include "adif_aids.h"
#include "adif_enrich.h"
#include "adif_scripts.h"
#include "adif_styles.h"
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

// ── Operating Aids (adif_aids.h, adif_scripts.h): each operating style's facts, your QSOs with the
// call before, the scripts for the mode, and suggestions ──

AidsState gAids;

// A setting's comma-separated words.
static std::vector<std::string> aidsList(const std::string &v) {
    std::vector<std::string> out;
    std::stringstream in(v);
    for (std::string t; std::getline(in, t, ',');)
        if (!t.empty()) out.push_back(t);
    return out;
}

std::optional<adif::styles::OperatingStyle> aidsStyle() {
    return adif::styles::parse(settings::mapOperatingStyle.get());  // every style has its aids
}
// Each style's own choices are kept under its id capitalised: "aidsLevelSocial", "aidsTimingPortable", "aidsTopicsOffSocial",
// "aidsHistoryContest" (the families aidsLevel, aidsTiming, aidsTopicsOff and aidsHistory).
std::string aidsStyleKey(adif::styles::OperatingStyle s) {
    std::string id(adif::styles::id(s));
    id[0] = (char)std::toupper((unsigned char)id[0]);
    return id;
}
std::set<std::string> aidsTopicsOff(adif::styles::OperatingStyle s) {
    std::set<std::string> off;
    std::string v = settings::aidsTopicsOff.text(aidsStyleKey(s));
    if (v.empty()) {  // as at first: age and career off
        for (int i = 0; i < aids::kCategoryCount; ++i)
            if (!aids::onAtFirst((aids::Category)i)) off.insert(std::string(aids::categoryId((aids::Category)i)));
    } else if (v != "-") {
        for (const std::string &t : aidsList(v)) off.insert(t);
    }
    return off;
}
void saveTopicsOff(adif::styles::OperatingStyle s, const std::set<std::string> &off) {
    std::string v;
    for (const std::string &t : off) v += (v.empty() ? "" : ",") + t;
    settings::aidsTopicsOff.setText(aidsStyleKey(s), v.empty() ? "-" : v);
}
std::set<std::string> aidsDismissed() {
    std::set<std::string> out;
    for (const std::string &t : aidsList(settings::aidsDismissed.get())) out.insert(t);
    return out;
}

// A choice kept as one of its ids (`v`, as stored): its index, or `otherwise` when unset or not one.
int aidsChoice(const std::string &v, const std::vector<const char *> &ids, int otherwise) {
    for (size_t i = 0; i < ids.size(); ++i)
        if (v == ids[i]) return (int)i;
    return otherwise;
}
// The layouts: a list, cards, a status display. A layout kept from before these three ("minimal") reads as the list; its line stays
// in the settings until another is chosen.
const std::vector<const char *> kAidsSizes = {"small", "medium", "large"}, kAidsLayouts = {"list", "cards", "display"},
                                       kAidsFonts = {"system", "rounded", "monospaced", "serif"},
                                       kAidsColours = {"plain", "style", "accent", "green", "amber", "blue"};
// How many earlier QSOs Before lists: none, the last, three, ten. At first three for Social and
// Chasing, the last one for Portable and Contest (brief).
const std::vector<const char *> kAidsHistory = {"0", "1", "3", "10"};
size_t aidsHistoryCount(adif::styles::OperatingStyle s) {
    int otherwise = s == adif::styles::OperatingStyle::Social || s == adif::styles::OperatingStyle::Chasing ? 2 : 1;
    return (size_t)std::atoi(kAidsHistory[(size_t)aidsChoice(settings::aidsHistory.text(aidsStyleKey(s)), kAidsHistory, otherwise)]);
}

// The aids' tint: none (plain grey), the style's own colour, the system accent, or the Clocks' green, amber or blue (a status
// display's lit colour, Theme.h).
NSColor *aidsTint(adif::styles::OperatingStyle s) {
    int colour = aidsChoice(settings::aidsColour.text(), kAidsColours, 0);
    switch (colour) {
        case 1: return theme::styleAccent((int)s);
        case 2: return NSColor.controlAccentColor;
        case 3:
        case 4:
        case 5: return theme::srgb(theme::statusDisplayColours(kAidsColours[(size_t)colour])->lit);
    }
    return nil;
}
// The Status Display's colours: the Clocks' green, amber or blue; plain, their white; else lit in the style's colour or the accent.
theme::StatusDisplayColours aidsDisplayColours(adif::styles::OperatingStyle s) {
    int colour = aidsChoice(settings::aidsColour.text(), kAidsColours, 0);
    if (colour == 1 || colour == 2) return theme::statusDisplayLitIn(aidsTint(s));
    return *theme::statusDisplayColours(colour >= 3 ? kAidsColours[(size_t)colour] : "white");
}

// The earlier QSOs with the call in this log (worked out again when the log changes).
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
        q.when = when.size() >= 8 ? d + (rec.get("TIME_ON").size() >= 4 ? " " + rec.get("TIME_ON").substr(0, 2) + ":" + rec.get("TIME_ON").substr(2, 2) : "") : d;
        gAids.history.push_back(std::move(q));
    }
    std::stable_sort(gAids.history.begin(), gAids.history.end(), [](const AidsEarlierQso &a, const AidsEarlierQso &b) { return a.when > b.when; });
}

// The upload services this log uses (any QSO uploaded to it), and the QSOs not yet uploaded to them.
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

// The field Note writes in: NOTES, else COMMENT; "" when New QSO asks for neither.
std::string aidsNoteField() { return [gNewQso.qso hasField:"NOTES"] ? "NOTES" : [gNewQso.qso hasField:"COMMENT"] ? "COMMENT" : ""; }

// The mode group the scripts are for: the menu's choice, else New QSO's MODE and SUBMODE.
std::optional<sc::ModeGroup> aidsModeGroup() {
    std::string chosen = settings::aidsScriptsMode.get();
    if (std::optional<sc::ModeGroup> g0 = sc::parseModeGroup(chosen)) return g0;
    return gNewQso.qso ? sc::modeGroupOf(qsoValue("MODE"), qsoValue("SUBMODE")) : std::nullopt;
}

}  // namespace aidspanel
