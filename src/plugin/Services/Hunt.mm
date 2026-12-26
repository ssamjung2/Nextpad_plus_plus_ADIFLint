// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The hunt, one everywhere: see Hunt.h. Its parts: the hunt chosen (and the operating style moved in once), the band and mode
// group, what the hunt reads about the log, and the stations shown.
#import "Services/Hunt.h"
#import "Foundation/PluginHost.h"
#import "Services/Country.h"
#import "Services/LogsFolder.h"
#import "Services/PotaParks.h"
#include "adif_chase.h"
#include "adif_enrich.h"
#include "adif_settings.h"
#include "adif_tools.h"
#include "adif_world.h"

#include <map>
#include <set>

NSString *const ADIFHuntChangedNotification = @"ADIFHuntChangedNotification";
NSString *const ADIFHuntShownNotification = @"ADIFHuntShownNotification";

namespace {

std::string upper(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

void told() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFHuntChangedNotification object:nil]; }

struct State {
    std::string band;
    int modeGroup = -1;
    std::map<std::string, std::set<std::string>> shown;  // who -> calls
    std::map<std::string, std::vector<hunt::Placed>> placed;  // who -> those placed
    std::string chosen;
    // What the context was built from: the document and its edits, the UTC day, the folder's index, the activation, the callsign.
    intptr_t buffer = 0;
    uint64_t edits = UINT64_MAX;
    std::string date, folder, call;
    double indexed = -1;
    size_t logs = 0;
    bool activating = false;
    adif::WorkedIndex worked;
    std::set<std::string> refs;
    std::string logGrid;  // the log's most used MY_GRIDSQUARE
    adif::hunt::Context context;
};
State &st() {
    static State s;
    return s;
}

}  // namespace

namespace hunt {

#pragma mark - The hunt chosen

adif::hunt::Hunt current() {
    static bool moved = false;  // an earlier version's operating style and On the Air's program, read once
    if (!moved) {
        moved = true;
        std::string style = settings::mapOperatingStyle.get();
        if (!style.empty()) {
            if (style == "chasing" && settings::huntTicks.get().empty()) {
                settings::huntTicks.set(adif::hunt::ticksText(adif::hunt::kDx));
                settings::huntNeeded.set(adif::hunt::neededText(adif::hunt::Needed::First));
            }
            settings::remove({&settings::mapOperatingStyle.spec});
        }
        std::string program = settings::mapSpotsProgram.get();
        if (!program.empty()) {
            unsigned tick = program == "-" ? adif::hunt::kDx : adif::hunt::readTicks(program);
            if (tick && settings::huntTicks.get().empty()) settings::huntTicks.set(adif::hunt::ticksText(tick));
            settings::remove({&settings::mapSpotsProgram.spec});
        }
    }
    adif::hunt::Hunt h;
    h.ticks = adif::hunt::readTicks(settings::huntTicks.get());
    h.needed = adif::hunt::readNeeded(settings::huntNeeded.get());
    return h;
}

void setTicks(unsigned ticks) {
    if (ticks == current().ticks) return;
    settings::huntTicks.set(adif::hunt::ticksText(ticks));
    told();
}

void setNeeded(adif::hunt::Needed needed) {
    if (needed == current().needed) return;
    settings::huntNeeded.set(adif::hunt::neededText(needed));
    told();
}

#pragma mark - The band and the mode group

std::string band() { return st().band; }

void setBand(const std::string &band) {
    if (band == st().band) return;
    st().band = band;
    told();
}

int modeGroup() { return st().modeGroup; }

void setModeGroup(int group) {
    if (group < -1 || group > 2 || group == st().modeGroup) return;
    st().modeGroup = group;
    told();
}

#pragma mark - What the hunt reads about the log

const adif::hunt::Context &context() {
    State &s = st();
    const std::string date = adifhost::utcNow("%Y%m%d"), call = settings::stationCall.get();
    const bool activating = settings::activationActive.get();
    if (s.buffer == adifhost::buffer() && s.edits == adifhost::editCount() && s.date == date && s.folder == logsfolder::idx.folder &&
        s.indexed == logsfolder::idx.builtAt && s.logs == logsfolder::idx.logs.size() && s.activating == activating && s.call == call) {
        s.context.hunted = adif::hunt::ticksInForce(current(), s.context);  // the ticks change without the log: asked each time
        return s.context;
    }
    s.worked = {};
    s.refs.clear();
    std::set<std::string> today;
    auto addRefs = [&](const adif::Contact &c) {
        for (const std::string &r : c.theirRefs) s.refs.insert(upper(r.substr(0, r.find('@'))));
    };
    try {
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lint(h);
        adif::MapContext mc;
        mc.countries = &ADIFCountries();
        mc.parks = &ADIFPotaParks();
        std::vector<adif::MapQso> qsos = adif::mapData(adifhost::text(h), r.model, adif::MapFilter(), mc).qsos;
        s.worked = adif::workedIndex(qsos, &ADIFCountries());
        for (const adif::MapQso &q : qsos)
            if (q.date8 == date) today.insert(adif::chase::todayKey(q.call, q.band, q.mode));
        for (const adif::Contact &c : adif::contacts(adifhost::text(h), r.model)) addRefs(c);
        std::map<std::string, size_t> grids;
        for (const adif::Record &rec : adif::records(adifhost::text(h), r.model))
            if (std::string g = upper(rec.get("MY_GRIDSQUARE")); g.size() >= 4) ++grids[g];
        s.logGrid.clear();
        size_t most = 0;
        for (const auto &[g, n] : grids)
            if (n > most) s.logGrid = g, most = n;
    } catch (...) {  // no log: nothing worked
        s.logGrid.clear();
    }
    for (const auto &log : logsfolder::indexedLogs())
        for (const adif::Contact &c : log->contacts) addRefs(c);
    adif::CountryInfo info;
    s.context = {};
    s.context.worked = &s.worked, s.context.refsWorked = &s.refs, s.context.countries = &ADIFCountries();
    s.context.home = !call.empty() && ADIFCountries().lookup(call, &info) ? info.dxcc : 0;
    s.context.activating = activating;
    s.context.workedToday = std::move(today);
    s.context.hunted = adif::hunt::ticksInForce(current(), s.context);
    s.buffer = adifhost::buffer(), s.edits = adifhost::editCount(), s.date = date, s.folder = logsfolder::idx.folder;
    s.indexed = logsfolder::idx.builtAt, s.logs = logsfolder::idx.logs.size(), s.activating = activating, s.call = call;
    return s.context;
}

const adif::WorkedIndex &worked() { return *context().worked; }

std::string homeGrid() {
    std::string g = settings::stationGrid.get();
    if (g.size() >= 4) return g;
    context();
    return st().logGrid;
}

#pragma mark - The stations shown

void setShown(const char *who, const std::vector<std::string> &calls, std::vector<Placed> placed) {
    std::set<std::string> now;
    for (const std::string &c : calls) now.insert(adif::lookupCall(c));
    std::set<std::string> &mine = st().shown[who];
    std::vector<Placed> &where = st().placed[who];
    if (now == mine && placed == where) return;
    mine = std::move(now);
    where = std::move(placed);
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFHuntShownNotification object:nil];
}

const std::vector<Placed> &placed() {
    const std::vector<Placed> &spots = st().placed["spots"];
    return !spots.empty() || !st().shown["spots"].empty() ? spots : st().placed["map"];
}

void setChosen(const std::string &call) {
    if (call == st().chosen) return;
    st().chosen = call;
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFHuntShownNotification object:nil];
}

std::string chosen() { return st().chosen; }

bool shows(const std::string &call) {
    std::string key = adif::lookupCall(call);
    if (key.empty()) return false;
    for (const auto &[who, calls] : st().shown)
        if (calls.count(key)) return true;
    return false;
}

}  // namespace hunt
