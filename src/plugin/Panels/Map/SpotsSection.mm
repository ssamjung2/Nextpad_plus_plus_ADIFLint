// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's spots: the stations the feeds spotted, through the Spots layer's filter (the Map's band, mode and places; Sources and
// Filters' age and sources) and the hunt (the Spots panel's ticks and Needed), with On the Air's counts and status line, its newest
// spots and Band conditions; Sources and Filters itself (a popover), Use in New QSO, and the layers' boxes. Its parts: the ages and
// sources, the filter, the spots marked, Band conditions, Use in New QSO, Sources and Filters, the layer boxes (MapInternal.h).
//
// Settings:       mapSpotsAgeAt, mapSpotsHidden, mapSpotsDxOnly (stored keys: never renamed); the hunt through Services/Hunt.h.
// Identifiers:    map.spots (the popover's content) and map.spots.age, .source.<n>, .dxonly, .status; map.recent(.<n>),
//                 map.bands, map.band.<band>.
// Notifications:  posts ADIFOpportunitiesChangedNotification each time the spots are marked.
// See:            docs/reference/map-on-the-air.md, "Spots on the map".
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/Map.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Foundation/Network.h"
#import "Services/PotaParks.h"
#import "Services/Satellites.h"
#import "Foundation/PluginHost.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#include "adif_geo.h"
#include "adif_world.h"

#include <algorithm>
#include <map>
#include <set>

using namespace adifhost;

namespace map {

#pragma mark - Ages, sources and the filter

using adif::kSpotAges;  // Last heard's ages (adif_spots.h), shared with the feeds
const char *const kSpotAgeTitles[] = {N_("1 minute"), N_("5 minutes"), N_("10 minutes"), N_("15 minutes"), N_("30 minutes"),
                                      N_("1 hour"),   N_("3 hours"),   N_("6 hours"),    N_("12 hours"),   N_("24 hours")};
const char *const kSpotAgeBarTitles[] = {N_("Last 1 minute"), N_("Last 5 minutes"), N_("Last 10 minutes"), N_("Last 15 minutes"),
                                         N_("Last 30 minutes"), N_("Last 1 hour"), N_("Last 3 hours"), N_("Last 6 hours"),
                                         N_("Last 12 hours"), N_("Last 24 hours")};
constexpr int kSpotAgeCount = (int)(sizeof kSpotAges / sizeof kSpotAges[0]);
constexpr int kSpotAgeDefault = 4;  // 30 minutes
// The saved choice: an index into kSpotAges (mapSpotsAgeAt).
static_assert(kSpotAgeDefault == 4 && kSpotAgeCount == 10, "mapSpotsAgeAt's default and range (adif_settings.h)");
static int spotAgeChoice() { return settings::mapSpotsAgeAt.get(); }
const adif::SpotSource kSpotSources[] = {adif::SpotSource::Spothole, adif::SpotSource::Cluster, adif::SpotSource::PskReporter,
                                         adif::SpotSource::ClubsOTA, adif::SpotSource::Wsjtx};
constexpr size_t kSpotSourceCount = sizeof kSpotSources / sizeof kSpotSources[0];

// Each source turned on in Settings, as kSpotSources (WSJT-X's decodes come only while Sync Activity listens: always on).
static std::vector<bool> sourcesOn() {
    spotfeeds::Config c = spotfeeds::config();
    return {c.spothole, c.cluster(), c.psk, c.clubsota, true};
}

static bool sourceHidden(size_t i) {
    return settings::mapSpotsHidden.get().find(adif::spotSourceName(kSpotSources[i])) != std::string::npos;
}

std::set<adif::SpotSource> shownSources() {
    const std::vector<bool> on = sourcesOn();
    std::set<adif::SpotSource> shown;
    bool every = true;
    for (size_t i = 0; i < kSpotSourceCount; ++i)
        if (on[i] && !sourceHidden(i)) shown.insert(kSpotSources[i]);
        else if (on[i]) every = false;
    return every ? std::set<adif::SpotSource>() : shown;  // none ticked: every source, as none chosen means all
}

void setSourceShown(size_t i, bool shown) {
    std::string hidden;
    for (size_t k = 0; k < kSpotSourceCount; ++k)
        if (k == i ? !shown : sourceHidden(k)) hidden += (hidden.empty() ? "" : ",") + std::string(adif::spotSourceName(kSpotSources[k]));
    settings::mapSpotsHidden.set(hidden);
    fillSpotsPopover();
    fillSourceBoxes(mw.moreSource);
    refreshSpots();
}

NSStackView *sourceBoxes(NSButton *__strong *checks, NSString *prefix) {
    NSMutableArray *boxes = [NSMutableArray array];
    for (size_t i = 0; i < kSpotSourceCount; ++i) {
        NSButton *box = ADIFCheckbox(@(adif::spotSourceName(kSpotSources[i])), true);
        box.identifier = [NSString stringWithFormat:@"%@.%zu", prefix, i];
        ADIFOnAction(box, ^{ setSourceShown(i, box.state == NSControlStateValueOn); });
        checks[i] = box;
        [boxes addObject:box];
    }
    fillSourceBoxes(checks);
    NSStackView *row = [NSStackView stackViewWithViews:boxes];
    row.spacing = 12;
    return row;
}

void fillSourceBoxes(NSButton *__strong *checks) {
    const std::vector<bool> on = sourcesOn();
    for (size_t i = 0; i < kSpotSourceCount; ++i) {
        if (!checks[i]) continue;
        checks[i].enabled = on[i];
        checks[i].state = on[i] && !sourceHidden(i) ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

// The Spots filter: the Map's band, mode and places, and the popover's age and sources (the hunt keeps the programs).
static adif::SpotFilter spotFilter() {
    adif::SpotFilter f;
    adif::MapFilter places = savedPlaceFilter();
    f.map.continents = places.continents, f.map.dxcc = places.dxcc, f.map.cq = places.cq, f.map.itu = places.itu, f.map.states = places.states,
    f.map.counties = places.counties, f.map.regions = places.regions, f.map.potaLocations = places.potaLocations;
    f.map.withinKm = places.withinKm, f.map.homeLat = places.homeLat, f.map.homeLon = places.homeLon;
    f.map.band = mw.band.indexOfSelectedItem > 0 ? ADIFStd(mw.band.titleOfSelectedItem) : "";
    f.map.mode = mw.mode.indexOfSelectedItem > 0 ? ADIFStd(mw.mode.titleOfSelectedItem) : "";
    f.map.modeGroup = modeGroupNow();  // the hunt's in On the Air
    f.maxAge = kSpotAges[spotAgeChoice()];
    f.sources = shownSources();  // the sources ticked (mapSpotsHidden names those unticked); none: all
    if (settings::mapSpotsOnly.get()) {  // one station's spots: who heard it
        std::string call = settings::mapSpotsOnlyCall.get();
        f.onlyCall = call.empty() ? settings::stationCall.get() : call;
    }
    f.stations = settings::mapSpotsStations.items();  // More Filters' Spots
    f.spotters = settings::mapSpotsSpotters.items();
    if (int home = dxOnlyEntity()) f.notDxcc = {home};
    return f;
}

std::optional<ADIFMapSpot> newestSpotOf(const std::string &call, bool closely) {
    const long long now = (long long)time(nullptr), maxAge = kSpotAges[spotAgeChoice()];
    const adif::CountryTable *countries = &ADIFCountries();
    for (const adif::Spot &sp : spotfeeds::spots().spots()) {  // newest first
        if (maxAge > 0 && sp.epoch > 0 && now - sp.epoch > maxAge) continue;
        if (sp.heardMe || !adif::sameStation(sp.activator, call)) continue;
        const adif::SpotPlace at = adif::spotPlace(sp, countries);
        const bool rough = !at.exact && sp.grid.empty();
        if (!at.ok || (closely && rough)) continue;
        ADIFMapSpot m;
        m.spot = sp;
        m.lat = at.lat, m.lon = at.lon, m.exact = at.exact, m.rough = rough;
        m.status = adif::spotStatus(mw.view.worked, sp, countries);
        return m;
    }
    return std::nullopt;
}

void fillSpotsPopover() {
    if (!mw.spotsPopover) return;
    spotfeeds::Config c = spotfeeds::config();
    fillSourceBoxes(mw.spotSource);
    [mw.spotAge selectItemAtIndex:spotAgeChoice()];
    int home = homeEntity();
    mw.spotDxOnly.state = dxOnly() ? NSControlStateValueOn : NSControlStateValueOff;
    mw.spotDxOnly.enabled = home != 0;
    mw.spotDxOnly.title = home ? TF(@"Only DX: not {country}", @{@"country" : ADIFString(entityName(home, ""))}) : T(@"Only DX");
    mw.spotDxOnly.toolTip =
        home ? T(@"Leave out the stations in your own DXCC entity: the one your grid is in (Settings, Your Station), else your "
                 @"callsign's. Only spots of shows all of one station's spots")
             : T(@"Your grid or callsign first (Settings, Your Station): Only DX leaves out the stations in your own DXCC entity");
    std::string st = spotfeeds::status();
    if (!c.spothole && !c.cluster() && !c.psk && !c.clubsota) st = tr("No spot source is turned on: choose them in Settings (Spot Sources).");
    else if (st.empty()) st = tr("Tick Show under Spots to fetch them.");
    else
        st = trp("{n} station on the map, from {all} spots.", "{n} stations on the map, from {all} spots.", (long long)mw.view.spots.size(),
                 {{"all", std::to_string(spotfeeds::spots().spots().size())}}) +
             "\n" + st;
    mw.spotStatus.stringValue = ADIFString(st);
}

// On the Air's newest spots, a row each (fainter after 15 minutes), each call a link that chooses its spot; View all spots shows the list's
// Spots.
static void fillRecentSpots() {
    if (!mw.recentHost) return;
    for (NSView *v in [mw.recentHost.subviews copy]) [v removeFromSuperview];
    const std::vector<ADIFMapSpot> &spots = mw.view.spots;
    bool show = onAir() && mw.view.look[kLayerSpots].show && !spots.empty();
    mw.recentSection.hidden = !show;
    if (!show) return;
    std::vector<size_t> order(spots.size());
    for (size_t i = 0; i < order.size(); ++i) order[i] = i;
    std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) { return spots[a].spot.epoch > spots[b].spot.epoch; });
    NSGridView *g = [NSGridView gridViewWithNumberOfColumns:5 rows:0];
    g.rowSpacing = 2;
    g.columnSpacing = 10;
    g.identifier = @"map.recent";
    long long now = (long long)time(nullptr);
    for (size_t i = 0; i < order.size() && i < 5; ++i) {
        const adif::Spot &sp = spots[order[i]].spot;
        bool old = sp.epoch > 0 && now - sp.epoch > 900;
        NSColor *ink = old ? faintInk() : NSColor.labelColor;
        std::string activator = sp.activator, band = sp.band;
        NSButton *call = [NSButton buttonWithTitle:@"" target:nil action:nil];
        call.bordered = NO;
        call.attributedTitle = [[NSAttributedString alloc]
            initWithString:ADIFString(activator)
                attributes:@{NSFontAttributeName : theme::small(NSFontWeightSemibold),
                             NSForegroundColorAttributeName : old ? faintInk() : NSColor.linkColor}];
        call.identifier = [NSString stringWithFormat:@"map.recent.%zu", i];
        ADIFOnAction(call, ^{  // the spot (found again: the spots may have changed), chosen on the map
            const std::vector<ADIFMapSpot> &now = mw.view.spots;
            for (size_t k = 0; k < now.size(); ++k)
                if (now[k].spot.activator == activator && now[k].spot.band == band) {
                    ADIFMapHit h;
                    h.kind = ADIFMapHit::Spot, h.index = k, h.square = adif::squareAt(now[k].lon, now[k].lat);
                    [mw.view selectHit:h];
                    return;
                }
        });
        auto cell = [&](const std::string &text, bool right) {
            NSTextField *f = [NSTextField labelWithString:ADIFString(text)];
            f.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
            f.textColor = ink;
            f.alignment = right ? NSTextAlignmentRight : NSTextAlignmentLeft;
            return f;
        };
        [g addRowWithViews:@[ call, cell(sp.khz, true), cell(sp.band, false), cell(sp.mode, false), cell(adif::spotAge(sp.epoch, now), true) ]];
    }
    for (NSInteger r = 0; r < g.numberOfRows; ++r) [g rowAtIndex:r].yPlacement = NSGridCellPlacementCenter;
    g.translatesAutoresizingMaskIntoConstraints = NO;
    [mw.recentHost addSubview:g];
    [NSLayoutConstraint activateConstraints:@[
        [g.topAnchor constraintEqualToAnchor:mw.recentHost.topAnchor], [g.bottomAnchor constraintEqualToAnchor:mw.recentHost.bottomAnchor],
        [g.leadingAnchor constraintEqualToAnchor:mw.recentHost.leadingAnchor],
        [g.trailingAnchor constraintLessThanOrEqualToAnchor:mw.recentHost.trailingAnchor]
    ]];
}

#pragma mark - The spots marked

void refreshSpots() {
    if (!mw.host) return;
    ADIFMapLook st = mw.view.look;
    bool show = st[kLayerSpots].show;
    spotfeeds::setHomeGrid(mw.home);
    spotfeeds::setFocusCall(spotFilter().onlyCall);
    spotfeeds::setWanted(show && mapShown());
    fillModeChoices();
    std::vector<ADIFMapSpot> marks;
    long long now = (long long)time(nullptr);
    adif::SpotFilter f = spotFilter();
    if (show) {
        const adif::CountryTable *countries = &ADIFCountries();
        const adif::PotaParks *parks = ADIFPotaParks().size() ? &ADIFPotaParks() : nullptr;
        std::vector<adif::Spot> keep;
        adif::SpotFilter rateFilter = f;
        rateFilter.maxAge = 0;  // the rate counts every spot, not only those still showing
        int lastMinute = 0, lastFive = 0;
        for (const adif::Spot &sp : spotfeeds::spots().spots()) {
            if (adif::spotMatches(f, sp, now, countries, parks)) keep.push_back(sp);
            if (sp.epoch >= now - 300 && adif::spotMatches(rateFilter, sp, now, countries, parks)) {
                ++lastFive;
                if (sp.epoch >= now - 60) ++lastMinute;
            }
        }
        [mw.view setSpotsLastMinute:lastMinute average5:lastFive / 5.0];
        // Only spots of a station: the map is about who hears it. Each report is turned around, so
        // the stations hearing it are the spots (markers, heat map) and the station itself is the one
        // spotter (the triangle) they all point to.
        if (!f.onlyCall.empty())
            for (adif::Spot &sp : keep) sp = adif::turnedAround(sp);  // said as "heard", never "spotted by"
        // Every spot of a station on a band, newest first: who heard it.
        std::map<std::string, std::vector<const adif::Spot *>> byStation;
        for (const adif::Spot &sp : keep) byStation[adif::spotterCall(sp.activator) + "|" + sp.band].push_back(&sp);
        for (auto &kv : byStation)
            std::stable_sort(kv.second.begin(), kv.second.end(), [](const adif::Spot *a, const adif::Spot *b) { return a->epoch > b->epoch; });
        for (adif::Spot &sp : adif::latestPerStation(keep)) {
            adif::SpotPlace at = adif::spotPlace(sp, countries);
            if (!at.ok) continue;
            ADIFMapSpot m;
            m.lat = at.lat, m.lon = at.lon, m.exact = at.exact, m.rough = !at.exact && sp.grid.empty();  // no grid: the country's place
            std::set<std::string> seen;
            // Up to 12 spotters a station; your own signal (PSKReporter) keeps up to 100: who heard you.
            size_t most = sp.heardMe || !f.onlyCall.empty() ? 100 : 12;
            for (const adif::Spot *by : byStation[adif::spotterCall(sp.activator) + "|" + sp.band]) {
                if (m.heard.size() >= most) break;
                if (by->spotter.empty() || !seen.insert(adif::spotterCall(by->spotter)).second) continue;
                adif::SpotPlace from = adif::spotterPlace(*by, countries);
                if (!from.ok) continue;
                ADIFSpotHeard h;
                h.call = by->spotter, h.lat = from.lat, h.lon = from.lon, h.epoch = by->epoch, h.source = by->source;
                h.hasSnr = by->hasSnr, h.snr = by->snr;
                m.heard.push_back(h);
            }
            m.spot = std::move(sp);
            marks.push_back(std::move(m));
        }
    }
    // On the Air's hunt (Services/Hunt.h): only the stations it keeps, read against the whole log as the Spots panel reads them (the
    // colours follow the Map's own filters).
    std::vector<std::string> spotBands;  // before the legend hides any: its entries
    mw.watchedSpots.clear();
    mw.newestSpot = 0;
    if (show) {
        const adif::CountryTable *countries = &ADIFCountries();
        std::vector<ADIFMapSpot> kept;
        std::vector<std::string> watch = watchList();
        const adif::hunt::Hunt hunted = hunt::current();
        const adif::hunt::Context &hc = hunt::context();
        // The legend's entries clicked off: those spots hidden, while the legend shows the entry.
        ADIFMapLook look = mw.view.look;
        auto legendHides = [&](const adif::Spot &sp, const adif::SpotStatus &st) {
            const std::set<std::string> &off = look.legendHidden;
            if (!look.legend || off.empty()) return false;
            if (mapview::potaSpot(sp) && off.count("spot.pota")) return true;
            if (mapview::potaSpot(sp) && look.colorBy == 0) return off.count(st.newPark ? "spot.pota.new" : "spot.pota.hunted") > 0;  // by its park
            if (look.colorBy == 1) return off.count("band." + sp.band) > 0;
            if (look.colorBy != 0) return false;
            switch (st.need) {
                case adif::SpotNeed::NewDxcc: return off.count("need.newdxcc") > 0;
                case adif::SpotNeed::NewBand:
                case adif::SpotNeed::NewMode: return off.count("need.newband") > 0;
                case adif::SpotNeed::Worked: return off.count("need.worked") > 0;
                case adif::SpotNeed::Confirmed: return off.count("need.confirmed") > 0;
                default: return false;
            }
        };
        for (ADIFMapSpot &m : marks) {
            adif::SpotStatus st = adif::spotStatus(mw.view.worked, m.spot, countries);
            mw.newestSpot = std::max(mw.newestSpot, m.spot.epoch);
            if (!m.spot.heardMe) m.watched = adif::watchedFor(watch, m.spot, st.entity);
            if (!m.watched.empty()) mw.watchedSpots.push_back({m.spot.activator, m.spot.band, m.spot.khz, m.spot.mode, m.watched, m.spot.epoch});
            if (!m.spot.band.empty() && std::find(spotBands.begin(), spotBands.end(), m.spot.band) == spotBands.end())
                spotBands.push_back(m.spot.band);
            if (legendHides(m.spot, st)) continue;
            // Who hears a station (its spots turned around): every listener, whatever the hunt.
            if (f.onlyCall.empty() &&
                !adif::hunt::keeps(hunted, m.spot, adif::spotStatus(*hc.worked, m.spot, countries), hc, !m.watched.empty()))
                continue;
            kept.push_back(std::move(m));
        }
        marks = std::move(kept);
        std::stable_sort(mw.watchedSpots.begin(), mw.watchedSpots.end(),
                         [](const ADIFWatchedSpot &a, const ADIFWatchedSpot &b) { return a.epoch > b.epoch; });
    }
    fillBell();
    long long newest = 0;
    for (const ADIFMapSpot &m : marks) newest = std::max(newest, m.spot.epoch);
    if (onAir()) {
        // How many stations the feeds have (one a band) when the filters keep fewer.
        size_t spotted = show ? adif::latestPerStation(spotfeeds::spots().spots()).size() : 0;
        std::string live = !show                     ? tr("Spots off")
                           : spotted > marks.size() ? trp("{shown} of {n} station on the map", "{shown} of {n} stations on the map",
                                                          (long long)spotted, {{"shown", std::to_string(marks.size())}})
                                                    : trp("{n} station on the map", "{n} stations on the map", (long long)marks.size());
        if (show && (spotfeeds::lastUpdate() > 0 || newest > 0)) {  // when a feed last brought spots, else the newest spot's time
            char hhmm[8];
            time_t t = (time_t)(spotfeeds::lastUpdate() > 0 ? spotfeeds::lastUpdate() : newest);
            strftime(hhmm, sizeof hhmm, "%H:%M", gmtime(&t));
            live += "  \u00B7  " + (spotfeeds::lastUpdate() > 0 ? trf("updated {time} UTC", {{"time", hhmm}})
                                                                : trf("newest {time} UTC", {{"time", hhmm}}));
        }
        // The feeds' state before it (withFeedState): up to date with a spot in the last 15 minutes and every source
        // turned on answering; late when the spots are older or a source is failing (named after it); off.
        std::vector<std::string> trouble = show ? spotfeeds::troubled() : std::vector<std::string>{};
        const FeedState state = !show ? FeedState::Off : newest > 0 && now - newest < 900 && trouble.empty() ? FeedState::Fine : FeedState::Late;
        if (ADIFOffline() && !trouble.empty()) live += "  \u00B7  " + tr("Offline Mode: nothing is fetched");
        else if (!trouble.empty()) {
            std::string names;
            for (const std::string &t : trouble) names += (names.empty() ? "" : ", ") + t;
            live += "  \u00B7  " + trf("{sources} not answering", {{"sources", names}});
        }
        mw.scopeLabel.attributedStringValue = withFeedState(live, state, mw.scopeLabel.font);
        mw.scopeLabel.accessibilityLabel = feedStateSaid(state);  // VoiceOver: the state, then the line
        mw.scopeLabel.toolTip = show ? ADIFString(tr("Live data: when a spot source last brought spots, and each source's state (the header's "
                                                     "QSL synced is when your log's confirmations were last downloaded):") +
                                                  "\n" + spotfeeds::status() + "\n" + tr("Click for Sources and Filters."))
                                     : nil;
        [mw.spotAgeBar selectItemAtIndex:spotAgeChoice()];
        {  // the source: all, one, or "2 sources"
            const std::set<adif::SpotSource> sources = shownSources();
            std::vector<NSInteger> shown;
            for (size_t k = 0; k < kSpotSourceCount; ++k)
                if (sources.count(kSpotSources[k])) shown.push_back((NSInteger)k + 1);
            const NSInteger summary = (NSInteger)kSpotSourceCount + 1;  // "2 sources", after All and each source
            while (mw.spotSourceBar.numberOfItems > summary) [mw.spotSourceBar removeItemAtIndex:summary];
            if (shown.empty()) [mw.spotSourceBar selectItemAtIndex:0];
            else if (shown.size() == 1) [mw.spotSourceBar selectItemAtIndex:shown[0]];
            else {
                [mw.spotSourceBar addItemWithTitle:TP(@"{n} source", @"{n} sources", (long long)shown.size())];
                [mw.spotSourceBar selectItemAtIndex:summary];
            }
        }
        fillQuickViews();
        updateFilterButton();  // Clear and the tags, as the spots' filters are
    }
    mw.view.legendSpotBands = spotBands;
    {  // the stations shown from the hunt, for Operating Aids (Hunting)
        std::vector<std::string> calls;
        std::vector<hunt::Placed> placed;  // and where, for the Static Map
        if (onAir() && mapShown() && f.onlyCall.empty())
            for (const ADIFMapSpot &m : marks) {
                calls.push_back(m.spot.activator);
                placed.push_back({m.spot.activator, m.lat, m.lon, m.rank > 0});
            }
        hunt::setShown("map", calls, std::move(placed));
    }
    rankOpportunities(marks, now);
    [mw.view setSpots:marks now:now maxAge:f.maxAge];
    mw.nextButton.hidden = mw.opportunities == 0;
    [[NSNotificationCenter defaultCenter] postNotificationName:ADIFOpportunitiesChangedNotification object:nil];
    fillRecentSpots();
    fillBandConditions();
    queueViewList();
    showSituation();
    mw.refreshSpotsButton.enabled = show;
    // The information box follows the chosen spot or spotter (its age, who else heard it), or goes with it.
    ADIFMapHit chosen = mw.view.selectedHit;
    if (chosen.kind == ADIFMapHit::Spot || chosen.kind == ADIFMapHit::Spotter) [mw.view setInfo:spotInfo(chosen)];
    else if (!mw.view.info.empty()) [mw.view setInfo:std::vector<ADIFInfoRow>()];
    fillSpotsPopover();
}

#pragma mark - Band conditions

void fillBandConditions() {
    if (!mw.bandHost) return;
    for (NSView *v in [mw.bandHost.subviews copy]) [v removeFromSuperview];
    bool show = onAir() && mw.view.look[kLayerSpots].show;
    std::vector<adif::BandActivity> act;
    double hlat = 0, hlon = 0;
    bool home = !mw.home.empty() && adif::gridToLatLon(mw.home, &hlat, &hlon);
    if (show) {
        adif::SpotFilter f = spotFilter();
        f.map.band.clear();  // every band, the filter's in focus
        long long now = (long long)time(nullptr);
        const adif::CountryTable *countries = &ADIFCountries();
        std::vector<adif::Spot> kept;
        for (const adif::Spot &sp : spotfeeds::spots().spots())
            if (adif::spotMatches(f, sp, now, countries, &ADIFPotaParks())) kept.push_back(sp);
        act = adif::bandActivity(kept, home, hlat, hlon, 1500, countries);
    }
    mw.bandSection.hidden = act.empty();
    if (act.empty()) return;
    std::string focus = mw.band.indexOfSelectedItem > 0 ? ADIFStd(mw.band.titleOfSelectedItem) : "";
    for (char &c : focus) c = (char)tolower((unsigned char)c);
    // Every band, whatever the band filter: say so while it is on (the other filters apply).
    mw.bandCaption.stringValue = focus.empty() ? T(@"Band conditions")
                                               : TF(@"Band conditions: every band, {band} in focus", @{@"band" : ADIFString(focus)});
    mw.bandCaption.toolTip = focus.empty() ? nil : T(@"Band conditions compares every band, so it ignores the band filter; the other filters apply");
    ADIFMapHit h = mw.view.selectedHit;
    if (focus.empty() && h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) {
        focus = mw.view.spots[h.index].spot.band;
        for (char &c : focus) c = (char)tolower((unsigned char)c);
    }
    const adif::BandActivity *in = nullptr;
    for (const adif::BandActivity &a : act)
        if (a.band == focus) in = &a;
    if (!in)
        for (const adif::BandActivity &a : act)
            if (!in || a.nearStations > in->nearStations || (a.nearStations == in->nearStations && a.stations > in->stations)) in = &a;
    // The band in focus, in words.
    std::string conts;
    for (size_t i = 0; i < in->continents.size() && i < 4; ++i)
        conts += (conts.empty() ? "" : ", ") + in->continents[i].first + " " + std::to_string(in->continents[i].second);
    std::string line = trp("{band}: {n} station spotted", "{band}: {n} stations spotted", (long long)in->stations, {{"band", in->band}});
    if (!conts.empty()) line += " (" + conts + ")";
    if (home && in->nearStations)
        line += "; " + trp("heard near you: {n} station", "heard near you: {n} stations", (long long)in->nearStations) + ", " +
                trp("by {n} spotter within 1,500 km", "by {n} spotters within 1,500 km", (long long)in->nearSpotters) +
                (in->nearSnr ? ", " + trf("best {snr} dB", {{"snr", (in->bestNearSnr > 0 ? "+" : "") + std::to_string(in->bestNearSnr)}}) : "");
    else if (home) line += "; " + tr("none heard within 1,500 km of you yet");
    if (in->newest > 0) line += "; " + trf("newest {age}", {{"age", adif::spotAge(in->newest, (long long)time(nullptr))}});
    line += ".";
    if (std::string sun = settings::mapSolar.get() ? solarSummary() : ""; !sun.empty()) line += " " + sun + " (NOAA SWPC).";
    mw.bandLine.stringValue = ADIFString(line);
    // A row a band.
    NSGridView *g = [NSGridView gridViewWithNumberOfColumns:4 rows:0];
    g.rowSpacing = 2;
    g.columnSpacing = 12;
    g.identifier = @"map.bands";
    auto cell = [](const std::string &text, bool head, bool bold) {
        NSTextField *f = [NSTextField labelWithString:ADIFString(text)];
        f.font = head ? [NSFont systemFontOfSize:NSFont.smallSystemFontSize - 1 weight:NSFontWeightMedium]
                      : [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
        f.textColor = head ? theme::faint() : NSColor.labelColor;
        f.alignment = NSTextAlignmentRight;
        return f;
    };
    [g addRowWithViews:@[
        [NSGridCell emptyContentView], cell(tr("Stations##band"), true, false), cell(tr("Near you"), true, false), cell(tr("Best"), true, false)
    ]];
    for (const adif::BandActivity &a : act) {
        bool focused = &a == in;
        std::string band = a.band;
        NSButton *b = [NSButton buttonWithTitle:@"" target:nil action:nil];
        b.bordered = NO;
        b.alignment = NSTextAlignmentLeft;
        b.attributedTitle = [[NSAttributedString alloc]
            initWithString:ADIFString(band)
                attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:NSFont.smallSystemFontSize
                                                                     weight:focused ? NSFontWeightSemibold : NSFontWeightRegular],
                             NSForegroundColorAttributeName : NSColor.linkColor}];
        b.toolTip = T(@"Show only this band (the band filter); again, every band");
        b.identifier = [@"map.band." stringByAppendingString:ADIFString(band)];
        ADIFOnAction(b, ^{
            NSInteger at = -1;
            for (NSInteger i = 1; i < mw.band.numberOfItems; ++i)
                if ([[mw.band itemAtIndex:i].title caseInsensitiveCompare:ADIFString(band)] == NSOrderedSame) at = i;
            if (at < 0) {  // a band spotted that the menu doesn't have yet
                [mw.band addItemWithTitle:ADIFString(band)];
                at = mw.band.numberOfItems - 1;
            }
            [mw.band selectItemAtIndex:mw.band.indexOfSelectedItem != at ? at : 0];
            [mw.band sendAction:mw.band.action to:mw.band.target];
        });
        std::string best = home && a.nearSnr ? (a.bestNearSnr > 0 ? "+" : "") + std::to_string(a.bestNearSnr) + " dB" : "";
        [g addRowWithViews:@[
            b, cell(ADIFCount(a.stations), false, focused), cell(home ? ADIFCount(a.nearStations) : "", false, focused), cell(best, false, focused)
        ]];
    }
    for (NSInteger r = 0; r < g.numberOfRows; ++r) [g rowAtIndex:r].yPlacement = NSGridCellPlacementCenter;
    g.translatesAutoresizingMaskIntoConstraints = NO;
    [mw.bandHost addSubview:g];
    [NSLayoutConstraint activateConstraints:@[
        [g.topAnchor constraintEqualToAnchor:mw.bandHost.topAnchor], [g.bottomAnchor constraintEqualToAnchor:mw.bandHost.bottomAnchor],
        [g.leadingAnchor constraintEqualToAnchor:mw.bandHost.leadingAnchor],
        [g.trailingAnchor constraintLessThanOrEqualToAnchor:mw.bandHost.trailingAnchor]
    ]];
}

#pragma mark - Use in New QSO

void useSelectedSpot() {
    ADIFMapHit h = mw.view.selectedHit;
    if (h.kind == ADIFMapHit::Satellite) return useSelectedSatellite();
    if (h.kind != ADIFMapHit::Spot || h.index >= mw.view.spots.size() || !mw.spotHandler) return;
    const adif::Spot &sp = mw.view.spots[h.index].spot;
    mw.spotHandler(adif::spotQsoFields(sp));
    setStatus(trf("Copied {call} ({khz} kHz {mode}) to New QSO.", {{"call", sp.activator}, {"khz", sp.khz}, {"mode", sp.mode}}));
}

#pragma mark - Sources and Filters

void showSpotsPopover() {
    if (!mw.spotsPopover) {
        NSTextField *help = [NSTextField
            wrappingLabelWithString:T(@"The spots the Spots layer shows. Where they come from is set in Settings (Spot Sources); "
                                      @"the Map's band, mode and place filters apply to them too.")];
        help.font = theme::small();
        help.textColor = theme::faint();
        NSMutableArray *ageTitles = [NSMutableArray array];
        for (const char *t : kSpotAgeTitles) [ageTitles addObject:@(t)];
        mw.spotAge = ADIFPopup(ageTitles);
        mw.spotAge.identifier = @"map.spots.age";
        ADIFOnAction(mw.spotAge, ^{
            settings::mapSpotsAgeAt.set(mw.spotAge.indexOfSelectedItem);
            refreshSpots();
        });
        NSStackView *sourceRow = sourceBoxes(mw.spotSource, @"map.spots.source");
        mw.spotDxOnly = ADIFCheckbox(@"Only DX", dxOnly());
        mw.spotDxOnly.identifier = @"map.spots.dxonly";
        ADIFOnAction(mw.spotDxOnly, ^{
            settings::mapSpotsDxOnly.set(mw.spotDxOnly.state == NSControlStateValueOn);
            refreshSpots();
        });
        mw.spotStatus = [NSTextField wrappingLabelWithString:@""];
        mw.spotStatus.font = theme::small();
        mw.spotStatus.textColor = theme::faint();
        mw.spotStatus.identifier = @"map.spots.status";
        NSButton *settings = [NSButton buttonWithTitle:T(@"Settings…") target:nil action:nil];
        ADIFOnAction(settings, ^{ openSettings(-4); });
        NSGridView *grid = [NSGridView gridViewWithViews:@[
            @[ ADIFLabel(@"Newer than:"), mw.spotAge ], @[ ADIFLabel(@"From:"), sourceRow ],
            @[ [NSGridCell emptyContentView], mw.spotDxOnly ], @[ [NSGridCell emptyContentView], settings ]
        ]];
        grid.rowSpacing = 8;
        grid.columnSpacing = 10;
        [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        content.identifier = @"map.spots";
        for (NSView *v in @[ help, grid, mw.spotStatus ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [content addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [help.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
            [help.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [help.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            [help.widthAnchor constraintEqualToAnchor:grid.widthAnchor],
            [grid.widthAnchor constraintGreaterThanOrEqualToConstant:420],
            [grid.topAnchor constraintEqualToAnchor:help.bottomAnchor constant:10],
            [grid.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [mw.spotStatus.topAnchor constraintEqualToAnchor:grid.bottomAnchor constant:10],
            [mw.spotStatus.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [mw.spotStatus.widthAnchor constraintEqualToAnchor:grid.widthAnchor],
            [mw.spotStatus.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
        ]];
        mw.spotsPopover = ui::popover(NSPopoverBehaviorTransient, content);
    }
    fillSpotsPopover();
    revealSection(@"spots");  // beside its section, open
    [mw.spotsPopover showRelativeToRect:mw.spotsButton.bounds ofView:mw.spotsButton preferredEdge:NSRectEdgeMaxX];
}

#pragma mark - The layer boxes

// Off, a Labels box is faded too, so that it doesn't look like a box merely unticked.
void labelsFollow() {
    for (const MapLayerSpec &l : mapLayers()) {
        NSButton *b = mw.labels[l.id];
        if (!b) continue;
        b.enabled = mw.overlay[l.id].state == NSControlStateValueOn || (mw.show[l.id] && mw.show[l.id].state == NSControlStateValueOn);
        b.alphaValue = b.enabled ? 1 : moreContrast() ? 0.55 : 0.35;
        b.toolTip = b.enabled ? T(l.labelsTip)
                              : [T(l.labelsTip) stringByAppendingFormat:@"\n%@", T(@"Labels work while the layer shows: tick Worked or All")];
    }
}

// Ticking Show turns that layer's Labels on too, and its Overlay where Show is Worked (the worked areas among all of them, named; the
// spots' Overlay, the lines from the spotters, only when asked).
void layerChanged(MapLayerId id, int which) {
    if (which == 0 && mw.show[id].state == NSControlStateValueOn) {
        if (mapLayer(id).boxes == LayerBoxes::WorkedAllLabels) mw.overlay[id].state = NSControlStateValueOn;
        mw.labels[id].state = NSControlStateValueOn;  // none (the contact in hand's): nothing set
    }
    for (const MapLayerSpec &l : mapLayers()) {
        if (l.showSetting) l.showSetting->set(mw.show[l.id].state == NSControlStateValueOn);
        if (l.overlaySetting) l.overlaySetting->set(mw.overlay[l.id].state == NSControlStateValueOn);
        if (l.labelsSetting) l.labelsSetting->set(mw.labels[l.id].state == NSControlStateValueOn);
    }
    labelsFollow();
    applyLook();
    fillLook();
    if (id == kLayerSpots) refreshSpots();
    bool on = which != 2 && (which == 0 ? mw.show[id] : mw.overlay[id]).state == NSControlStateValueOn;
    if (on && id == kLayerIota && ADIFIotaGroups().empty())
        setStatus("IOTA: download IOTA's group list first, in Settings (Reference Data, IOTA groups).");
    if (on && id == kLayerPota && !ADIFPotaParks().size())
        setStatus("POTA: download POTA's park list first, in Settings (Reference Data, POTA parks). Until then, the parks you hunted show at the "
                  "QSO's grid.");
    if (on && id == kLayerSatellites) setStatus(satellites::status());
    // A Quick View sets it (not the contact in hand, nor the satellites).
    const bool viewed = mapLayer(id).boxes != LayerBoxes::All && mapLayer(id).boxes != LayerBoxes::AllLabels;
    if (viewed && !mw.applyingView && !onAir() && quickView() != -1) {  // History's layers as you set them: no Quick View
        settings::mapQuickView.set(-1);
        fillQuickViews();
    }
}

}  // namespace map
