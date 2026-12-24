// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's opportunities (Chasing): the spots ranked by what they bring the log, Next Opportunity, and the lines New QSO shows for
// the call it holds. Reached through Map.h (nextOpportunity, qsoLogged) and Services/Opportunities.h. Its parts: a spot's rank by
// the workflow's goal, the ranking, Next Opportunity's step, the step after a QSO logged, New QSO's lines (interface in
// MapInternal.h).
//
// Notifications:  posts ADIFOpportunitiesChangedNotification when Next Opportunity chooses a spot.
// See:            docs/USER_GUIDE.md, "Chase DX" and "Operating styles".
#import "Panels/Map/MapInternal.h"
#import "Foundation/MainThread.h"
#import "Panels/Map/Map.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Services/Country.h"
#import "Services/LotwUsers.h"
#import "Foundation/Strings.h"
#include "adif_chase.h"
#include "adif_enrich.h"
#include "adif_styles.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <set>

namespace map {

// Chasing's order (adif_chase.h: every need a spot meets, weighed); in the parks' Quick Views (New POTA parks, POTA activators) your
// watch list, the parks you haven't hunted, then the other activators, then the rest. Your own signal (heardMe) last.
int opportunity(const ADIFMapSpot &ms) {
    if (ms.spot.heardMe) return 99;
    if (onAir() && (mw.spotLens == 5 || mw.spotLens == 6))
        return !ms.watched.empty() ? -1 : ms.status.newPark ? 0 : mapview::potaSpot(ms.spot) ? 1 : 2 + adif::spotPriority(ms.status);
    return ms.rank ? (int)ms.rank - 100000 : 0;
}

void rankOpportunities(std::vector<ADIFMapSpot> &marks, long long now) {
    std::vector<adif::Spot> spots;
    for (const ADIFMapSpot &m : marks) spots.push_back(m.spot);
    adif::chase::Inputs in;
    in.worked = &mw.view.worked;
    in.countries = &ADIFCountries();
    in.watch = watchList();
    in.now = now;
    char today[16];
    time_t t = (time_t)now;
    strftime(today, sizeof today, "%Y%m%d", gmtime(&t));
    for (const adif::MapQso &q : mw.data.qsos)
        if (q.date8 == today) in.workedToday.insert(adif::chase::todayKey(q.call, q.band, q.mode));
    in.usesLotw = [](const std::string &call) { return !ADIFLotwLastUpload(call).empty(); };
    std::vector<adif::chase::Opportunity> ranked = adif::chase::rank(spots, in);
    for (ADIFMapSpot &m : marks) m.score = 0, m.why.clear(), m.rank = 0, m.reason = -1;
    for (size_t r = 0; r < ranked.size(); ++r) {
        ADIFMapSpot &m = marks[ranked[r].spot];
        m.score = ranked[r].score, m.why = ranked[r].why, m.rank = r + 1, m.reason = (int)ranked[r].reasons.front();
    }
    mw.opportunities = ranked.size();
}

// The spots ranked, by place: the index of each (the best first). None before the Map first opens (its view, which holds
// the spots, is made then), as for a Map with no spots.
static std::vector<size_t> rankedSpots() {
    if (!mw.view) return {};
    std::vector<size_t> out(mw.opportunities, SIZE_MAX);
    for (size_t k = 0; k < mw.view.spots.size(); ++k)
        if (size_t r = mw.view.spots[k].rank; r > 0 && r <= out.size()) out[r - 1] = k;
    out.erase(std::remove(out.begin(), out.end(), SIZE_MAX), out.end());
    return out;
}

// The place in Chasing's order that Next Opportunity goes to: the one after the spot chosen (before it, step -1), the best when
// none is chosen (the last, step -1); 0 when there are none.
static size_t opportunityAfterChosen(const std::vector<size_t> &ranked, int step) {
    if (ranked.empty()) return 0;
    ADIFMapHit now = mw.view.selectedHit;
    size_t at = ranked.size();
    if (now.kind == ADIFMapHit::Spot)
        for (size_t r = 0; r < ranked.size(); ++r)
            if (ranked[r] == now.index) at = r;
    if (at == ranked.size()) return step >= 0 ? 0 : ranked.size() - 1;
    return (at + (step >= 0 ? 1 : ranked.size() - 1)) % ranked.size();
}

bool stepOpportunity(int step) {
    ADIF_ASSERT_MAIN("the Map's next opportunity (opportunities::nextOpportunity)");
    std::vector<size_t> ranked = rankedSpots();
    if (!mw.host || ranked.empty()) {
        NSBeep();
        return false;
    }
    size_t next = opportunityAfterChosen(ranked, step);
    size_t k = ranked[next];
    const ADIFMapSpot &ms = mw.view.spots[k];
    ADIFMapHit h;
    h.kind = ADIFMapHit::Spot, h.index = k, h.square = adif::squareAt(ms.lon, ms.lat);
    [mw.view selectHit:h];
    centerChosen();
    NSString *said = TF(@"Opportunity {n} of {count}: {call}, {band} {mode}. {why}",
                        @{@"n" : @(next + 1), @"count" : @(ranked.size()), @"call" : ADIFString(ms.spot.activator),
                          @"band" : ADIFString(ms.spot.band), @"mode" : ADIFString(ms.spot.mode), @"why" : ADIFString(ms.why)});
    announce(said);
    [[NSNotificationCenter defaultCenter] postNotificationName:ADIFOpportunitiesChangedNotification object:nil];
    return true;
}

void advanceAfterLog(const std::string &call) {
    ADIF_ASSERT_MAIN("the Map told of a QSO logged (its next opportunity queued)");
    if (!mw.host || operatingStyle() != adif::styles::OperatingStyle::Chasing || call.empty()) return;
    bool spotted = false;  // a station on the map (the log's change may have cleared what was chosen)
    for (const ADIFMapSpot &ms : mw.view.spots) spotted |= adif::lookupCall(ms.spot.activator) == adif::lookupCall(call);
    if (!spotted) return;
    // Once the log has it (and the spot is no longer an opportunity), the next one.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ stepOpportunity(1); });
}

std::vector<opportunities::ChaseLine> chaseLinesFor(const std::string &call, const std::string &freqMHz, const std::string &mode) {
    ADIF_ASSERT_MAIN("the Map's opportunities read (opportunities::chaseLines)");
    std::vector<opportunities::ChaseLine> out;
    std::vector<size_t> ranked = rankedSpots();
    std::string key = adif::lookupCall(call);
    const ADIFMapSpot *theirs = nullptr;
    if (mw.view)  // the Map not opened yet: no spots
        for (const ADIFMapSpot &ms : mw.view.spots)
            if (!key.empty() && adif::lookupCall(ms.spot.activator) == key && (!theirs || ms.rank > 0)) theirs = &ms;
    if (theirs && theirs->rank > 0) {
        out.push_back({trf("Opportunity {n} of {count}: {why}",
                           {{"n", std::to_string(theirs->rank)}, {"count", std::to_string(ranked.size())}, {"why", theirs->why}}),
                       0, "scope", false});
    } else if (theirs) {
        out.push_back({trf("{call} is spotted, but brings nothing new: {need} on {band}", {{"call", theirs->spot.activator},
                                                                                           {"need", adif::spotNeedText(theirs->status.need)},
                                                                                           {"band", theirs->spot.band}}),
                       1, "info.circle", false});
    }
    if (theirs) {  // ready to log: the spot's frequency and mode as New QSO has them
        double spotKhz = std::atof(theirs->spot.khz.c_str()), qsoKhz = std::atof(freqMHz.c_str()) * 1000;
        bool freqOff = spotKhz > 0 && qsoKhz > 0 && std::fabs(spotKhz - qsoKhz) > 1;
        bool modeOff = !mode.empty() && !theirs->spot.mode.empty() && adif::modeGroup(mode) != adif::modeGroup(theirs->spot.mode);
        if (freqOff || modeOff)
            out.push_back({trf("The spot says {khz} kHz {mode}: check the frequency and mode before logging",
                               {{"khz", theirs->spot.khz}, {"mode", theirs->spot.mode}}),
                           1, "exclamationmark.circle", false});
    }
    if (!ranked.empty()) {  // what Next chooses: the one after the spot chosen on the map (the best when none is)
        const ADIFMapSpot &ms = mw.view.spots[ranked[opportunityAfterChosen(ranked, 1)]];
        if (&ms != theirs || ranked.size() > 1)
            out.push_back({trf("Next: {call} on {khz} kHz {mode}. {why}",
                               {{"call", ms.spot.activator}, {"khz", ms.spot.khz}, {"mode", ms.spot.mode}, {"why", ms.why}}),
                           0, "arrow.forward.circle", true});
    }
    if (ranked.empty())
        out.push_back({mw.view && onAir() && mw.view.look[kLayerSpots].show
                           ? tr("No opportunities among the spots now: none brings anything new to your log")
                           : tr("No opportunities: On the Air shows the spots, with the Spots layer on"),
                       0, "binoculars", false});
    return out;
}

}  // namespace map
