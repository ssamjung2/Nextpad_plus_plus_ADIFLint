// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Spotting as New QSO logs a QSO: see LogSpot.h. Its parts: when each target was last spotted, the boxes as saved, what each
// box can do now (ready, with the accounts as last asked), and what is sent after logging (afterLog).
#import "Services/LogSpot.h"

#import "Foundation/L10n.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"

#include "Foundation/PluginHost.h"
#include "adif_services.h"
#include "adif_spots.h"

#include <cmath>
#include <cstdlib>
#include <ctime>
#include <functional>
#include <map>
#include <memory>
#include <vector>

using adif::i18n::tr;
using adif::i18n::trf;

namespace logspot {

namespace {

// When each was last spotted, so it isn't again within 10 minutes: call|band on the cluster,
// park|band|mode on pota.app and ClubsOTA.
std::map<std::string, long long> clusterSpotted, potaSpotted, clubsotaSpotted;

constexpr long long kRespot = 600;

std::string field(const adif::FieldList &fields, const char *name) {
    for (const auto &f : fields)
        if (f.first == name) return f.second;
    return "";
}

std::string upperText(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

std::string potaRef(const adif::FieldList &fields) {
    std::string ref = field(fields, "MY_POTA_REF");
    if (ref.empty() && upperText(field(fields, "MY_SIG")) == "POTA") ref = field(fields, "MY_SIG_INFO");
    return ref;
}

bool recent(const std::map<std::string, long long> &spotted, const std::string &key, long long now) {
    auto last = spotted.find(key);
    return last != spotted.end() && now - last->second < kRespot;
}

}  // namespace

Wanted wanted() {
    Wanted w;
    w.cluster = settings::spotClusterOnLog.get();
    w.pota = settings::spotPotaOnLog.get();
    w.clubsota = settings::spotClubsotaOnLog.get();
    w.hrdlog = settings::spotHrdlogOnLog.get();
    w.openhamclock = settings::spotOpenHamClockOnLog.get();
    return w;
}

void setWanted(const Wanted &w) {
    settings::spotClusterOnLog.set(w.cluster);
    settings::spotPotaOnLog.set(w.pota);
    settings::spotClubsotaOnLog.set(w.clubsota);
    settings::spotHrdlogOnLog.set(w.hrdlog);
    settings::spotOpenHamClockOnLog.set(w.openhamclock);
}

namespace {

// Whether each integration has an account ready, as last asked, and when: New QSO asks on each check and each spots change, and an
// account's credential is the Keychain's, so it is asked again only after the accounts change or once 30 seconds have passed.
struct ReadyKept {
    std::map<std::string, bool> ready;
    CFAbsoluteTime at = 0;
    id observer = nil;
};
ReadyKept &readyKept() {
    static ReadyKept kept;
    if (!kept.observer)
        kept.observer = ui::observe(ADIFAccountsChangedNotification, nil, nil, ^(NSNotification *) { readyKept().ready.clear(); });
    if (CFAbsoluteTimeGetCurrent() - kept.at > 30) kept.ready.clear(), kept.at = CFAbsoluteTimeGetCurrent();
    return kept;
}

// An account of this integration is set up, on, and its provider does `capability` (Integrations.h).
bool accountReady(const char *id, adif::integrations::Capability capability) {
    const integrations::Integration *in = integrations::find(id);
    if (!in || !(integrations::capabilities(*in) & capability)) return false;
    ReadyKept &kept = readyKept();
    if (auto it = kept.ready.find(id); it != kept.ready.end()) return it->second;
    bool ready = false;
    for (const adif::integrations::Account &a : integrations::config().accounts)
        if (a.integration == id && integrations::usable(a)) ready = true;
    return kept.ready[id] = ready;
}

// The QSO's mode as spots give it: its SUBMODE (FT8), else its MODE.
std::string spotMode(const adif::FieldList &fields) {
    std::string sub = field(fields, "SUBMODE");
    return upperText(sub.empty() ? field(fields, "MODE") : sub);
}

// When On Air last said each frequency (kHz) and mode, so it isn't said again within 5 minutes.
std::map<std::string, long long> onAirSent;
constexpr long long kOnAirAgain = 300;

// Who you spot as: the cluster's login when connected, else the QSO's STATION_CALLSIGN, else the station's call.
std::string myCallFor(const adif::FieldList &fields) {
    std::string station = upperText(field(fields, "STATION_CALLSIGN"));
    if (!spotfeeds::clusterNode().empty()) return spotfeeds::clusterCall();
    return !station.empty() ? station : upperText(settings::stationCall.get());
}

// Yourself on pota.app at `ref`: its spots page, whose Spot button takes your call, park, frequency and mode. `always` opens it even
// when it was opened for this park, band and mode in the last 10 minutes (Spot Myself, asked for); either way that time is kept.
void spotOnPota(const adif::FieldList &fields, const std::string &ref, bool always, std::function<void(const std::string &)> put) {
    std::string band = field(fields, "BAND"), mode = spotMode(fields), key = ref + "|" + band + "|" + mode;
    long long now = (long long)time(nullptr);
    double hz = std::atof(field(fields, "FREQ").c_str()) * 1e6;
    if (!always && recent(potaSpotted, key, now))
        put(tr("pota.app: opened for this park, band and mode in the last 10 minutes."));
    else if (ADIFOpenURL(@"https://pota.app/", ^(NSString *why) { put(ADIFStd(why)); })) {
        potaSpotted[key] = now;
        put(trf("pota.app opened: spot {call} at {ref}, {khz} kHz {mode}.",
                {{"call", myCallFor(fields)}, {"ref", ref}, {"khz", adif::spotKhz(hz)}, {"mode", mode}}));
    }
}

// Yourself on ClubsOTA, at the park (the first of a two-fer, the others in its comment); not again for the same park, band and mode
// within 10 minutes.
void spotOnClubsota(const adif::FieldList &fields, const std::string &ref, std::function<void(const std::string &)> put) {
    std::string first = ref.substr(0, ref.find(',')), others = ref.find(',') == std::string::npos ? "" : ref.substr(ref.find(',') + 1);
    std::string key = first + "|" + field(fields, "BAND") + "|" + spotMode(fields);
    if (recent(clubsotaSpotted, key, (long long)time(nullptr)))
        put(tr("ClubsOTA: spotted for this park, band and mode in the last 10 minutes."));
    else if (field(fields, "FREQ").empty())
        put(tr("ClubsOTA: not spotted (no frequency)."));
    else {
        std::string json = adif::services::clubsotaSpotJson(myCallFor(fields), first, field(fields, "FREQ"), spotMode(fields),
                                                            others.empty() ? "" : trf("also {refs}", {{"refs", others}}));
        put(tr("ClubsOTA: sending…"));
        ADIFClubsotaSpot(ADIFString(json), ^(BOOL ok, NSString *message) {
            if (ok) clubsotaSpotted[key] = (long long)time(nullptr);
            put(ok ? trf("ClubsOTA: spotted at {ref}.", {{"ref", first}})
                   : trf("ClubsOTA: not spotted: {why}", {{"why", ADIFStd(message ?: @"")}}));
        });
    }
}

// The line under the boxes: each target's part in its slot's order, said again as each answers.
std::function<void(size_t, const std::string &)> partsSaid(size_t slots, void (^said)(const std::string &text)) {
    auto parts = std::make_shared<std::vector<std::string>>(slots);
    return [parts, said](size_t slot, const std::string &text) {
        (*parts)[slot] = text;
        std::string line;
        for (const std::string &p : *parts)
            if (!p.empty()) line += (line.empty() ? "" : " ") + p;
        if (!line.empty()) said(line);
    };
}

}  // namespace

Ready ready(const adif::FieldList &fields, bool contest) {
    Ready r;
    std::string why = contest ? tr("Not during a contest: contests limit spotting.")
                      : ADIFOffline() ? tr("Not in Offline Mode.")
                                      : "";
    std::string node = spotfeeds::clusterNode();
    r.cluster = why.empty() && !node.empty();
    r.clusterTip = !why.empty() ? why
                   : node.empty()
                       ? tr("Spot each station you log on the DX cluster, once the Map's Spots layer is connected to one (Settings, Spot Sources).")
                       : trf("Spot each station you log on the DX cluster ({node}), with the QSO's program, reference and mode as its "
                             "comment: never your own callsign, nor a station spotted on that band in the last 10 minutes.",
                             {{"node", node}});
    std::string ref = potaRef(fields);
    r.pota = why.empty() && !ref.empty();
    r.potaTip = !why.empty() ? why
                : ref.empty() ? tr("Spot yourself on pota.app during a POTA activation (Start Activation, or MY_POTA_REF).")
                              : trf("Open pota.app in your browser to spot yourself at {ref}: when you start, and again when the band or "
                                    "mode changes or 10 minutes have passed.",
                                    {{"ref", ref}});
    // ClubsOTA: yourself, at the park you activate.
    spotfeeds::Config sources = spotfeeds::config();  // each switched on or off in Settings, Spot Sources
    r.clubsotaShown = accountReady("clubsota", adif::integrations::kSpotsPost) && sources.clubsota;
    r.clubsota = r.clubsotaShown && why.empty() && !ref.empty();
    r.clubsotaTip = !why.empty() ? why
                    : ref.empty() ? tr("Spot yourself on ClubsOTA while you activate a park (Start Activation, or MY_POTA_REF).")
                                  : trf("Spot yourself on ClubsOTA at {ref}: when you start, and again when the band or mode changes or 10 "
                                        "minutes have passed.",
                                        {{"ref", ref}});
    // HRDLog.net On Air: your frequency, mode and rig.
    r.hrdlogShown = accountReady("hrdlog", adif::integrations::kSpotsPost) && sources.hrdlog;
    r.hrdlog = r.hrdlogShown && why.empty();
    r.hrdlogTip = !why.empty() ? why
                               : tr("Put the frequency, mode and rig you log on HRDLog.net On Air, where others see you're on the air: again when "
                                    "they change or 5 minutes have passed.");
    // OpenHamClock: the QSO on its map. Your own display, so not a spot: a contest doesn't stop it.
    r.openhamclockShown = accountReady("openhamclock", adif::integrations::kMapQsos);
    bool place = !field(fields, "GRIDSQUARE").empty();
    r.openhamclock = r.openhamclockShown && !ADIFOffline() && place;
    r.openhamclockTip = ADIFOffline() ? tr("Not in Offline Mode.")
                        : place       ? tr("Show each QSO you log on your OpenHamClock's map (its Logged QSOs layer).")
                                      : tr("Show each QSO you log on your OpenHamClock's map: it needs the station's grid (GRIDSQUARE).");
    return r;
}

void afterLog(const adif::FieldList &fields, bool contest, const Wanted &wanted, void (^said)(const std::string &text)) {
    if (ADIFOffline()) return;
    if (contest && !wanted.openhamclock) return;
    std::string call = upperText(field(fields, "CALL")), band = field(fields, "BAND");
    std::string mode = spotMode(fields);
    double khz = std::atof(field(fields, "FREQ").c_str()) * 1000;
    std::string station = upperText(field(fields, "STATION_CALLSIGN"));
    std::string node = spotfeeds::clusterNode();
    std::string myCall = myCallFor(fields);
    long long now = (long long)time(nullptr);
    enum Slot { kPota, kClubsota, kCluster, kHrdlog, kOpenHamClock, kSlots };
    std::function<void(size_t, const std::string &)> put = partsSaid(kSlots, said);
    std::string ref = potaRef(fields);
    if (!contest) {
        if (wanted.pota && !ref.empty()) spotOnPota(fields, ref, false, [put](const std::string &t) { put(kPota, t); });
        if (wanted.clubsota && !ref.empty()) spotOnClubsota(fields, ref, [put](const std::string &t) { put(kClubsota, t); });
        // The station worked, on the cluster: connected, a callsign that isn't yours, not spotted on this band in 10 minutes.
        if (wanted.cluster) {
            std::string key = call + "|" + band;
            std::string command = adif::clusterSpotCommand(call, khz, adif::qsoSpotComment(fields), myCall);
            if (node.empty())
                put(kCluster, tr("DX cluster: not connected, so not spotted."));
            else if (recent(clusterSpotted, key, now))
                put(kCluster, trf("DX cluster: {call} was spotted on {band} in the last 10 minutes.", {{"call", call}, {"band", band}}));
            else if (command.empty())
                put(kCluster, tr("DX cluster: not sent (that callsign or frequency can't be spotted)."));
            else {
                put(kCluster, tr("DX cluster: sending…"));  // first: clusterPost answers at once when the connection is down
                spotfeeds::clusterPost(command, call, ^(bool ok, const std::string &answer) {
                    if (ok) clusterSpotted[key] = (long long)time(nullptr);
                    bool unconfirmed = ok && answer == tr(spotfeeds::kPostUnconfirmed);  // posted, but the node didn't echo it
                    put(kCluster, unconfirmed ? trf("DX cluster: {answer}.", {{"answer", answer}})
                                  : ok        ? trf("DX cluster: spotted ({answer}).", {{"answer", answer}})
                                              : trf("DX cluster: not spotted: {answer}", {{"answer", answer}}));
                });
            }
        }
        // Your frequency, mode and rig, on HRDLog.net On Air.
        if (wanted.hrdlog) {
            std::string key = adif::spotKhz(khz * 1000) + "|" + mode;
            auto last = onAirSent.find(key);
            bool saidLately = last != onAirSent.end() && now - last->second < kOnAirAgain;  // nothing new to say
            if (khz <= 0)
                put(kHrdlog, tr("HRDLog.net On Air: not sent (no frequency)."));
            else if (!saidLately) {
                put(kHrdlog, tr("HRDLog.net On Air: sending…"));
                long long hz = (long long)std::llround(khz * 1000);
                ADIFHrdlogOnAir(hz, ADIFString(mode), ADIFString(field(fields, "MY_RIG")), ADIFString(station), ^(BOOL ok, NSString *message) {
                    if (ok) onAirSent[key] = (long long)time(nullptr);
                    put(kHrdlog, ok ? trf("HRDLog.net On Air: {khz} kHz {mode}.", {{"khz", adif::spotKhz(khz * 1000)}, {"mode", mode}})
                                    : trf("HRDLog.net On Air: not sent: {why}", {{"why", ADIFStd(message ?: @"")}}));
                });
            }
        }
    }
    // The QSO, on OpenHamClock's map.
    if (wanted.openhamclock) {
        std::string json = adif::services::openHamClockQsoJson(call, field(fields, "GRIDSQUARE"), field(fields, "FREQ"), band, mode,
                                                               field(fields, "QSO_DATE"), field(fields, "TIME_ON"));
        if (json.empty())
            put(kOpenHamClock, tr("OpenHamClock: not shown (it needs the station's grid)."));
        else {
            put(kOpenHamClock, tr("OpenHamClock: sending…"));
            ADIFOpenHamClockQso(ADIFString(json), ^(BOOL ok, NSString *message) {
                put(kOpenHamClock, ok ? tr("OpenHamClock: on its map.") : trf("OpenHamClock: not shown: {why}", {{"why", ADIFStd(message ?: @"")}}));
            });
        }
    }
}

std::string spotMyselfBlocked(const adif::FieldList &fields, bool contest) {
    if (ADIFOffline()) return tr("Not in Offline Mode.");
    if (contest) return tr("Not during a contest: contests limit spotting.");
    if (potaRef(fields).empty()) return tr("Spot yourself during a POTA activation (Start Activation, or MY_POTA_REF).");
    if (field(fields, "FREQ").empty()) return tr("Spot yourself once New QSO has your frequency (FREQ).");
    return "";
}

void spotMyself(const adif::FieldList &fields, bool contest, void (^said)(const std::string &text)) {
    if (!spotMyselfBlocked(fields, contest).empty()) return;
    std::string ref = potaRef(fields);
    enum Slot { kPota, kClubsota, kSlots };
    std::function<void(size_t, const std::string &)> put = partsSaid(kSlots, said);
    spotOnPota(fields, ref, true, [put](const std::string &t) { put(kPota, t); });
    if (accountReady("clubsota", adif::integrations::kSpotsPost) && spotfeeds::config().clubsota)
        spotOnClubsota(fields, ref, [put](const std::string &t) { put(kClubsota, t); });
}

}  // namespace logspot
