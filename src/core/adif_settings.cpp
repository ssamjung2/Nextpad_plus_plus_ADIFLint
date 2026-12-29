// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The settings registry's store and ADIFLint.ini's format: see adif_settings.h. Its parts: the owners' and Resets' names, what a
// declaration owns, the store and its reads and writes (each change told), the removals, Batch, the groups and the Resets, the file read
// and written, the declarations' readers, and the list of every declaration.
#include "adif_settings.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>
#include <sstream>

namespace adif::settings {

// MARK: - Owners

const char *ownerName(Owner o) {
    switch (o) {
        case Owner::editor: return "Editor";
        case Owner::checks: return "Checks (ADIF version)";
        case Owner::recordPanel: return "Record Panel";
        case Owner::qso: return "QSO (New QSO)";
        case Owner::aids: return "Operating Aids";
        case Owner::staticMap: return "Static Map";
        case Owner::logTable: return "Log Table";
        case Owner::activationsSpots: return "Spots";
        case Owner::clocks: return "Clocks";
        case Owner::console: return "Operating view";
        case Owner::map: return "Interactive Map";
        case Owner::mapDisplay: return "Map Display";
        case Owner::syncActivity: return "Sync Activity";
        case Owner::sync: return "Sync";
        case Owner::applications: return "Applications";
        case Owner::radio: return "Radio";
        case Owner::station: return "Your Station";
        case Owner::profiles: return "Profiles";
        case Owner::activations: return "Activations";
        case Owner::contest: return "Contest";
        case Owner::uploads: return "Uploads & Confirmations";
        case Owner::lookups: return "Lookups";
        case Owner::accounts: return "Online Accounts";
        case Owner::spotSources: return "Spot Sources";
        case Owner::postSpots: return "Posting spots";
        case Owner::database: return "Database";
        case Owner::countryData: return "Country data";
        case Owner::lotwUsers: return "LoTW users";
        case Owner::parks: return "POTA parks";
        case Owner::parkOutlines: return "Park outlines";
        case Owner::specUpdate: return "ADIF specification updates";
        case Owner::satellites: return "Satellites";
        case Owner::preferences: return "Preferences";
        case Owner::shortcuts: return "Keyboard shortcuts";
        case Owner::logTools: return "Log tools";
        case Owner::checkLog: return "Check Log";
        case Owner::awards: return "Awards";
        case Owner::labels: return "QSL Labels";
        case Owner::summary: return "Log Summary";
        case Owner::enrich: return "Enrich Log";
        case Owner::imports: return "Import, Export and Upload";
        case Owner::settings: return "Settings";
    }
    return "";
}

const char *resetName(unsigned reset) {
    switch (reset) {
        case kResetByMapDisplay: return "Map Display";
        case kResetByMapClear: return "the Map's Clear";
        case kResetByMoreFilters: return "More Filters' Clear";
        case kResetByListColumns: return "Reset Columns";
        case kResetByToolWindows: return "Reset Tool Windows";
        default: return "";
    }
}

// MARK: - What a declaration owns

bool Spec::owns(std::string_view k) const {
    std::string_view prefix(key), end(suffix);
    if (type == Type::record) return k.size() > prefix.size() && k.substr(0, prefix.size()) == prefix;
    if (!*varies) return k == prefix;
    return k.size() >= prefix.size() + end.size() && k.substr(0, prefix.size()) == prefix && k.substr(k.size() - end.size()) == end;
}

// MARK: - The store

namespace store {
ThreadCheck threadCheck = nullptr;
}  // namespace store
void setThreadCheck(ThreadCheck check) { store::threadCheck = check; }

namespace {

std::map<std::string, std::string, std::less<>> &values() {
    static std::map<std::string, std::string, std::less<>> kept;  // every key read or set, the head's included
    return kept;
}

std::function<void()> &saver() {
    static std::function<void()> save;
    return save;
}

// The changes told: at once, or kept while a Batch lives and told when the outermost ends.
std::function<void(const std::vector<Change> &, unsigned)> &teller() {
    static std::function<void(const std::vector<Change> &, unsigned)> tell;
    return tell;
}
struct Pending {
    int depth = 0;
    unsigned madeBy = 0;
    std::vector<Change> changes;
    bool unsaved = false;  // a change made while a Batch lives: the file saved when the outermost ends
};
Pending &pending() {
    static Pending p;
    return p;
}
// The file saved: at once, or once when the outermost Batch ends (a Reset's thirty keys are one write, not thirty).
void saved() {
    Pending &p = pending();
    if (p.depth > 0) {
        p.unsaved = true;
        return;
    }
    if (saver()) saver()();
}
void changed(const Spec *s, const std::string &key) {
    if (!s) return;  // a key no declaration owns (a newer version's): kept, nothing to tell
    Pending &p = pending();
    if (p.depth > 0) {
        for (const Change &c : p.changes)
            if (c.setting == s && c.key == key) return;  // told once a Batch
        p.changes.push_back({s, key});
        return;
    }
    if (teller()) teller()({{s, key}}, 0);
}
// Found by a std::string: libc++ compares two strings faster than a string with a string_view.
const std::string &stored(const std::string &key) {
    store::reached(key.c_str(), "read");
    auto it = values().find(key);
    return it == values().end() ? store::none : it->second;
}
const std::string &stored(const Spec &s) { return textOf(s); }
// A value kept, the file saved, and the change told; nothing done when it is so already (an absent key and "" are the same, so an
// absent key set empty isn't added). Named, the declaration is found only when the value changes (a style's or a view's values).
void keep(const Spec *s, const std::string &key, const std::string &value, bool named = false) {
    store::reached(key.c_str(), "written");
    if (stored(key) == value) return;
    auto [it, added] = values().insert_or_assign(key, value);
    if (added) ++store::changes;
    saved();
    changed(named ? declarationOf(key) : s, key);
}
bool isHead(std::string_view key) {
    for (const Spec *s : writtenFirst())
        if (key == s->key) return true;
    return false;
}

}  // namespace

namespace store {
// Counts the keys added and removed: a declaration's cached place in the store holds while the count is the one it was found at
// (a value changed in place keeps its place).
unsigned long changes = 1;
const std::string none;
const std::string &find(const Spec &s) {
    auto it = values().find(std::string(s.key));
    s.cached = it == values().end() ? nullptr : &it->second;
    s.cachedAt = changes;
    return s.cached ? *s.cached : none;
}
}  // namespace store

// A family's key made in one string kept for it, so a read (a DX cluster node's eight, as New QSO types) makes no new one.
const std::string &textOf(const Spec &s, std::string_view varying) {
    static std::string key;
    size_t prefix = std::strlen(s.key), suffix = std::strlen(s.suffix);
    key.resize(prefix + varying.size() + suffix);
    std::memcpy(key.data(), s.key, prefix);
    std::memcpy(key.data() + prefix, varying.data(), varying.size());
    std::memcpy(key.data() + prefix + varying.size(), s.suffix, suffix);
    return stored(key);
}
void setTextOf(const Spec &s, const std::string &value) { keep(&s, std::string(s.key), value); }
void setTextOf(const Spec &s, std::string_view varying, const std::string &value) { keep(&s, keyOf(s, varying), value); }
std::string keyOf(const Spec &s, std::string_view varying) {
    std::string key(s.key);
    key.append(varying).append(s.suffix);
    return key;
}

const Spec *declarationOf(std::string_view key) {
    const Spec *best = nullptr;
    size_t bestLength = 0;
    for (const Spec *s : all()) {
        if (!s->owns(key)) continue;
        if (!*s->varies && s->type != Type::record) return s;  // the key itself
        size_t length = std::string_view(s->key).size() + std::string_view(s->suffix).size();
        if (!best || length > bestLength) best = s, bestLength = length;
    }
    return best;
}
const std::string &textNamed(std::string_view key) { return stored(std::string(key)); }
void setTextNamed(std::string_view key, const std::string &value) { keep(nullptr, std::string(key), value, true); }

std::function<std::string(const std::string &key)> readerOf(std::initializer_list<const Spec *> owners) {
    std::vector<const Spec *> list(owners);
    return [list](const std::string &key) {
        for (const Spec *s : list)
            if (s->owns(key)) return stored(key);
        return std::string();
    };
}
std::function<void(const std::string &key, const std::string &value)> writerOf(std::initializer_list<const Spec *> owners) {
    std::vector<const Spec *> list(owners);
    return [list](const std::string &key, const std::string &value) {
        for (const Spec *s : list)
            if (s->owns(key)) return keep(s, key, value);
    };
}

namespace {
// The keys these declarations own removed (not the head's), the file saved once, then each told (a key that was "" is no change).
void removeOwned(const std::vector<const Spec *> &declared) {
    store::reached("", "removed");
    size_t before = values().size();
    std::vector<Change> told;
    for (auto it = values().begin(); it != values().end();) {
        const Spec *owner = nullptr;
        if (!isHead(it->first))
            for (const Spec *s : declared)
                if (s->owns(it->first)) {
                    owner = s;
                    break;
                }
        if (!owner) {
            ++it;
            continue;
        }
        if (!it->second.empty()) told.push_back({owner, it->first});
        it = values().erase(it);
    }
    if (values().size() == before) return;
    ++store::changes, saved();
    for (const Change &c : told) changed(c.setting, c.key);
}
}  // namespace

void remove(std::initializer_list<const Spec *> declared) { removeOwned(std::vector<const Spec *>(declared)); }
void removeUnder(const Spec &family, std::string_view varying) {
    std::string prefix = std::string(family.key) + std::string(varying) + ".";
    store::reached(prefix.c_str(), "removed");
    size_t before = values().size();
    std::vector<std::string> told;
    for (auto it = values().begin(); it != values().end();) {
        if (it->first.compare(0, prefix.size(), prefix) != 0) {
            ++it;
            continue;
        }
        if (!it->second.empty()) told.push_back(it->first);
        it = values().erase(it);
    }
    if (values().size() == before) return;
    ++store::changes, saved();
    for (const std::string &key : told) changed(&family, key);
}
void removeMoved(Owner owner) {
    std::vector<const Spec *> moved;
    for (const Spec *s : all())
        if (s->owner == owner && s->state == State::moved) moved.push_back(s);
    removeOwned(moved);
}

void setTeller(std::function<void(const std::vector<Change> &, unsigned)> tell) { teller() = std::move(tell); }

Batch::Batch(unsigned madeBy) {
    store::reached("", "a Batch made");
    ++pending().depth;
    pending().madeBy |= madeBy;
}
Batch::~Batch() {
    store::reached("", "a Batch ended");
    Pending &p = pending();
    if (--p.depth > 0) return;
    if (p.unsaved) {
        p.unsaved = false;
        saved();
    }
    std::vector<Change> changes;
    changes.swap(p.changes);
    unsigned madeBy = p.madeBy;
    p.madeBy = 0;
    if (!changes.empty() && teller()) teller()(changes, madeBy);
}

std::vector<const Spec *> inGroup(unsigned groups) {
    std::vector<const Spec *> out;
    for (const Spec *s : all())
        if (s->groups & groups) out.push_back(s);
    return out;
}

std::vector<std::string> setupKeys() {
    std::set<std::string> keys;
    for (const Spec *s : inGroup(kKeptByWorkflow | kKeptBySetup)) keys.insert(s->key);
    return {keys.begin(), keys.end()};
}

void reset(unsigned resets) {
    Batch batch(resets & kResets);
    for (const Spec *s : inGroup(resets & kResets))
        if (!*s->varies && s->type != Type::record) setTextOf(*s, std::string());
}
void reset(unsigned resets, std::string_view varying) {
    Batch batch(resets & kResets);
    for (const Spec *s : inGroup(resets & kResets))
        if (*s->varies) setTextOf(*s, varying, std::string());
}

void setSaver(std::function<void()> save) { saver() = std::move(save); }
std::vector<std::pair<std::string, std::string>> kept() { return {values().begin(), values().end()}; }
void forgetAll() {
    values().clear();
    ++store::changes;
}

// MARK: - ADIFLint.ini read and written

std::map<std::string, std::string> parse(std::string_view fileText) {
    std::map<std::string, std::string> out;
    std::istringstream in{std::string(fileText)};
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        size_t eq = line.find('=');
        if (eq == std::string::npos || eq == 0) continue;
        std::string key = line.substr(0, eq), value = line.substr(eq + 1);
        if (std::any_of(all().begin(), all().end(), [&](const Spec *s) { return s->state == State::dropped && s->owns(key); })) continue;
        if (key == qsoFields.key()) {
            // Its items without spaces (or a stray "\r"), the empty ones left out: kept as they are written.
            std::string list, item;
            for (size_t i = 0; i <= value.size(); ++i) {
                if (i == value.size() || value[i] == ',') {
                    if (!item.empty()) list += (list.empty() ? "" : ",") + item;
                    item.clear();
                } else if (value[i] != ' ' && value[i] != '\r') {
                    item.push_back(value[i]);
                }
            }
            out[key] = list;
        } else if (isHead(key)) {
            out[key] = value == "1" ? "1" : "0";  // a head's flag: "1" on, anything else off
        } else {
            out[key] = value;
        }
    }
    return out;
}

void read(std::string_view fileText) {
    store::reached("", "the file read");
    for (auto &[key, value] : parse(fileText)) values()[key] = value;
    ++store::changes;
}

std::string written() {
    std::string out;
    for (const Spec *s : writtenFirst()) {
        out += s->key;
        out += "=";
        out += s->type == Type::flag ? flagText(readFlag(*s, stored(*s), s->flag != FlagDefault::off)) : stored(*s);
        out += "\n";
    }
    for (const auto &[key, value] : values())
        if (!isHead(key) && value.find('\n') == std::string::npos) out += key + "=" + value + "\n";
    return out;
}

// MARK: - The declarations' readers

int readNumber(const Spec &s, const std::string &text, long long whenEmpty) {
    long long n = text.empty() ? whenEmpty : std::atoi(text.c_str());
    if (s.low <= s.high) n = std::clamp(n, s.low, s.high);
    return (int)n;
}
std::string flagText(bool on) { return on ? "1" : "0"; }
std::string numberText(long long n) { return std::to_string(n); }

void Flag::set(bool on) const { setText(flagText(on)); }

int Number::get() const { return readNumber(spec, textOf(spec), spec.byNumber); }
int Number::get(int whenEmpty) const { return readNumber(spec, textOf(spec), whenEmpty); }
long long Number::get64() const {
    const std::string &t = textOf(spec);
    return t.empty() ? spec.byNumber : std::atoll(t.c_str());
}
void Number::set(long long n) const { setText(numberText(n)); }

double Decimal::get() const {
    double v = std::atof(textOf(spec).c_str());
    return low_ <= high_ ? std::clamp(v, low_, high_) : v;
}
void Decimal::setRounded(double v) const { setText(std::to_string(std::lround(v))); }

std::string Text::get() const {
    const std::string &t = textOf(spec);
    return t.empty() ? std::string(spec.byDefault) : t;
}
std::vector<std::string> Text::items() const { return splitItems(textOf(spec), spec.values[0]); }
void Text::setItems(const std::vector<std::string> &items) const { setText(joinItems(items, spec.values[0])); }

// A list read in the format the Map's lists are stored in: each item's spaces trimmed from its ends, empty items left out.
std::vector<std::string> splitItems(const std::string &v, char sep) {
    std::vector<std::string> out;
    for (size_t b = 0; b <= v.size();) {
        size_t e = v.find(sep, b);
        if (e == std::string::npos) e = v.size();
        std::string item = v.substr(b, e - b);
        while (!item.empty() && item.front() == ' ') item.erase(item.begin());
        while (!item.empty() && item.back() == ' ') item.pop_back();
        if (!item.empty()) out.push_back(item);
        b = e + 1;
    }
    return out;
}
// Joined in the same format: no separator before an item while the text so far is empty.
std::string joinItems(const std::vector<std::string> &items, char sep) {
    std::string v;
    for (const std::string &i : items) v += (v.empty() ? "" : std::string(1, sep)) + i;
    return v;
}

// MARK: - Every declaration

const std::vector<const Spec *> &all() {
    static const std::vector<const Spec *> list = {
        // The editor (Settings → Editor and Linting, the menu): the head, written first
        &autoValidate.spec, &colour.spec, &autocomplete.spec, &countCharacters.spec, &checkAdx.spec, &checkLogOnOpen.spec, &recordPanel.spec,
        &qsoCarryHidden.spec, &qsoFields.spec,
        // The checks and the ADIF specification
        &adifVersion.spec, &adifCheckWeekly.spec, &adifCheckedAt.spec, &adifUpdateNote.spec,
        // The satellites' data
        &satelliteElementsNextAt.spec, &satelliteCatalogNextAt.spec, &satelliteReportsNextAt.spec, &satelliteReportNamesNextAt.spec, &satelliteMoreNextAt.spec, &satelliteTransmittersNextAt.spec,
        // The Record Panel
        &panelSort.spec,
        // QSO (New QSO)
        &qsoFoldsOpen.spec, &qsoLookup.spec, &qsoProfile.spec, &spotClusterOnLog.spec, &spotPotaOnLog.spec, &spotClubsotaOnLog.spec, &spotHrdlogOnLog.spec,
        &spotOpenHamClockOnLog.spec,
        // Operating Aids
        &aidsOpportunities.spec, &aidsScriptsMode.spec, &aidsDismissed.spec, &aidsTextSize.spec, &aidsLayout.spec, &aidsFont.spec, &aidsColour.spec,
        &aidsLevel.of.spec, &aidsTiming.of.spec, &aidsTopicsOff.of.spec, &aidsHistory.of.spec,
        // Static Map
        &contactMapSpotInfo.spec, &staticMapSize.spec, &staticMapShow.spec, &staticMapOverlays.spec, &staticMapRegion.spec,
        &staticMapMyRegion.spec, &staticMapSpotsColour.spec, &staticMapChosenColour.spec, &staticMapHistoryColour.spec,
        // Log Table
        &tableHidden.spec, &tableLotw.spec, &tableSort.spec, &tableButtonsHidden.spec, &tableFiltersHidden.spec, &tablePanels.spec,
        &tableSummary.spec, &tableAwards.spec, &tableAwardsShown.spec, &tableAwardsBands.spec,
        &tableToolbarAdded.spec, &tableSideWidth.spec, &tableSidePlace.spec, &tableSideShare.spec, &tableRecent.spec,
        // Spots
        &spotsProgram.spec, &spotsSpotholeProgram.spec, &huntTicks.spec, &huntNeeded.spec, &spotsFiltersHidden.spec,
        &spotsButtonsHidden.spec, &spotsColumns.spec,
        // Clocks
        &clockZones.spec, &clockLooks.spec,
        // Operating view
        &consoleLayout.spec, &consoleLayoutPreset.spec, &consoleLayouts.spec, &consoleLayoutsAdjusted.spec, &consoleStyleLayout.of.spec,
        &consoleStyleLayoutsMoved.spec, &stylesArrangePanels.spec, &layoutPreset.spec, &layoutItemsV3.spec, &mapSidebar.spec, &mapList.spec,
        &mapSelected.spec,
        // Interactive Map: its workflows, views and lists
        &mapWorkflow.spec, &mapQuickView.spec, &mapUserViews.spec, &mapWf.of.spec, &mapWfSaved.of.spec, &mapSetup.of.spec,
        &mapSetupSaved.of.spec, &mapSetupInForce.spec, &mapSetupStyle.spec, &mapOperatingStyle.spec, &mapStyle.spec,
        &mapContacts.spec, &mapPaths.spec, &mapMine.spec, &mapColorBy.spec, &mapListKind.spec, &mapListFrom.spec, &mapListGrid.spec,
        &mapListUnits.spec, &mapListPageSize.spec, &mapListWithin.spec, &mapListColumns.of.spec, &mapListSort.of.spec, &mapListHeight.spec,
        &mapSidebarWidth.spec, &mapSelectedWidth.spec, &mapSectionsClosed.spec, &mapSectionsOpen.spec, &mapSidebarOrder.spec, &mapPanelOrder.spec,
        &mapLayerGroupsClosed.spec, &mapDetailsOpen.spec, &mapRecentClosed.spec, &mapBandsClosed.spec, &mapAwardsClosed.spec, &mapLegendHidden.spec,
        &mapFilterBar.spec, &mapToolbarAdded.spec,
        &mapHomeView.spec, &mapWatch.spec, &mapWatchSatellites.spec, &mapProjection.spec, &mapTerrain.spec, &mapTerrainStrength.spec, &mapHiddenPrograms.spec,
        &mapHiddenProgramsSet.spec, &mapHiddenProgramsBefore.spec,
        // Interactive Map: its layers (Layers' Show, Overlay and Labels boxes)
        &mapSquares.spec, &mapGrid.spec, &mapLabels.spec, &mapDxcc.spec, &mapCountries.spec, &mapCountryLabels.spec, &mapShowStates.spec,
        &mapUsStates.spec, &mapStateLabels.spec, &mapShowCounties.spec, &mapCounties.spec, &mapCountyLabels.spec, &mapShowCq.spec, &mapCqZones.spec,
        &mapCqLabels.spec, &mapShowItu.spec, &mapItuZones.spec, &mapItuLabels.spec, &mapShowPota.spec, &mapPota.spec, &mapPotaLabels.spec,
        &mapParks.spec, &mapShowIota.spec, &mapIota.spec, &mapIotaLabels.spec, &mapCities.spec, &mapCityLabels.spec, &mapShowSpots.spec,
        &mapSpotLines.spec, &mapSpotLabels.spec, &mapShowNewQso.spec, &mapSatellites.spec, &mapSatelliteLabels.spec,
        &mapSatelliteTracks.spec, &mapSatelliteCoverage.spec, &mapSatelliteFootprint.spec, &mapSatelliteTrack.spec, &mapSatellitesInOrbit.spec, &mapGreyLine.spec, &mapDayNight.spec,
        &mapSolar.spec, &mapAurora.spec, &mapBeacons.spec, &mapSpotHeat.spec,
        // Interactive Map: More Filters, the dates and the spots' filters
        &mapFilterContinents.spec, &mapFilterDxcc.spec, &mapFilterCq.spec, &mapFilterItu.spec, &mapFilterStates.spec, &mapFilterCounties.spec,
        &mapFilterRegions.spec, &mapFilterPota.spec, &mapFilterWithinKm.spec, &mapFilterRecords.spec, &mapFilterSatellite.spec, &mapFilterSatelliteState.spec, &mapFilterParks.spec,
        &mapDateFrom.spec,
        &mapDateTo.spec, &mapSpotsAgeAt.spec, &mapSpotsHidden.spec, &mapSpotsOnly.spec, &mapSpotsOnlyCall.spec, &mapSpotsProgram.spec,
        &mapSpotsDxOnly.spec, &mapSpotsStations.spec, &mapSpotsSpotters.spec, &mapParkPlaces.spec, &mapParkCounties.spec,
        // Map Display (Settings → Map Display, and some in the Map's sidebar)
        &mapPalette.spec, &mapMarkerSize.spec, &mapMarkerShape.spec, &mapContactMarker.spec, &mapSquareFill.spec, &mapAreaShade.spec,
        &mapHatch.spec, &mapLineStyle.spec, &mapLineWidth.spec, &mapLineOpacity.spec, &mapArcs.spec, &mapSpotterStyle.spec, &mapSpotLineStyle.spec,
        &mapSpotLabelMode.spec, &mapSpotLabelFreq.spec, &mapSpotLabelAge.spec, &mapSpotLabelTime.spec, &mapSpotLabelSnr.spec, &mapSpotFade.spec,
        &mapSpotRate.spec, &mapSpotsKept.spec, &mapSpotters.spec, &mapParkOutlines.spec, &mapSunTime.spec, &mapSatelliteHeight.spec, &mapSatelliteTrackLength.spec, &mapSatelliteTrackStyle.spec, &mapSatelliteTrackWidth.spec,
        &mapSatelliteTrackColour.spec, &mapReference.spec,
        &mapLegend.spec, &mapLegendLayout.spec,
        &mapTextSize.spec, &mapFlags.spec, &mapSpotlight.spec, &mapRings.spec, &mapStyleGroupsOpen.spec,
        // Sync Activity and capture (Applications, Sync)
        &monitorAutoStart.spec, &monitorRemote.spec, &monitorTarget.spec, &activityButtonsHidden.spec, &monitorFileOffsets.spec,
        &monitorWsjtx.spec, &monitorWsjtxPort.spec,
        &monitorAdif.spec, &monitorAdifPort.spec, &monitorN1mm.spec, &monitorN1mmPort.spec, &monitorTcp.spec, &monitorTcpPort.spec,
        &monitorMaclogger.spec, &monitorMacloggerPort.spec, &monitorFiles.spec, &monitorMulticast.spec, &applications.spec, &application.spec,
        &applicationsMoved.spec, &syncPipelines.spec, &syncPipeline.spec,
        // The radio
        &radioSource.spec, &radioRigctld.spec, &radioFollow.spec, &radioKind.spec, &radioHost.spec, &radioPort.spec,
        // Your station, profiles and activations
        &stationCall.spec, &stationGrid.spec, &logsFolder.spec, &profileDefault.spec, &activationActive.spec, &activationProgram.spec,
        &activationRefs.spec, &activationLog.spec, &activationFolder.spec, &trackerProgram.spec, &potaFolder.spec, &potaStation.spec,
        // Contest
        &contestActive.spec, &contestStopped.spec, &contestPreset.spec, &contestDef.spec, &contestId.spec, &contestParty.spec, &contestSent.spec,
        // Uploads & Confirmations
        &tqslPath.spec, &eqslNickname.spec, &clublogCall.spec, &wavelogStation.spec, &tqslLocation.spec, &tqslCall.spec, &tqslLocationFor.of.spec,
        &tqslCallFor.of.spec, &lastDownloadQRZ.spec, &lastDownloadLoTW.spec, &lastDownloadEQSL.spec, &lastDownloadEqslInfo.spec,
        &lastDownloadDxqso.spec, &qrzcqLastUpload.spec,
        // Lookups and accounts
        &qrzRefusedUntil.spec, &accounts.spec, &lookupDefault.spec, &accountOn.of.spec,
        // Spot Sources (Settings → Spot Sources, and as a panel)
        &spotsSpothole.spec, &spotsSpotholePrograms.spec, &spotsSpotholeDx.spec, &spotsClusterIds.spec, &clusterName.of.spec, &clusterHost.of.spec,
        &clusterPort.of.spec, &clusterLogin.of.spec, &clusterCommands.of.spec, &clusterOn.of.spec, &clusterNoSkimmer.of.spec, &clusterPost.of.spec,
        &clusterNode.spec, &spotsCluster.spec, &spotsClusterHost.spec, &spotsClusterPort.spec, &spotsClusterLogin.spec, &spotsClusterCommands.spec,
        &spotsClustersMoved.spec, &spotsPsk.spec, &spotsPskQuery.spec, &spotsPskCall.spec, &spotsPskArea.spec, &spotsPskEmail.spec,
        &spotsPskLast.spec, &spotsClubsotaAdded.spec, &spotsClubsota.spec, &spotsClubsotaBoard.spec, &spotsHrdlog.spec, &spotsOrder.spec,
        // Database
        &dbRecordSpots.spec, &dbKeepSpotDays.spec, &dbAutoBackup.spec, &dbLastBackup.spec, &dbLastBackupEpoch.spec, &dbPath.spec,
        // Reference Data (the country data and the park outlines)
        &countryRelease.spec, &outlinesLocation.spec, &parkOutlinesOn.spec,
        // General (the Settings page)
        &uiLanguage.spec, &nightMode.spec, &offline.spec, &slowNetwork.spec, &shortcut.of.spec, &firstRunDone.spec, &windowContainment.spec,
        // The Settings window
        &settingsPage.spec,
        // Where the windows were left
        &windowFrames.spec,
        // The log tools' windows
        &checkLogGroup.spec, &awardsSite.spec, &awardsShow.spec, &labelSheet.spec, &labelClosing.spec, &organizeDo.spec, &organizeSort.spec,
        &organizeFields.spec, &summaryView.spec, &enrichLast.spec, &importLast.spec, &exportLast.spec, &uploadLast.spec, &timeShiftZone.spec,
    };
    return list;
}

const std::vector<const Spec *> &writtenFirst() {
    static const std::vector<const Spec *> head = {&autoValidate.spec,   &colour.spec,      &autocomplete.spec,
                                                   &countCharacters.spec, &checkAdx.spec,    &checkLogOnOpen.spec,
                                                   &recordPanel.spec,     &qsoCarryHidden.spec, &qsoFields.spec};
    return head;
}

}  // namespace adif::settings
