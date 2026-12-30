// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's selected panel: what was chosen on the map, its facts, why a spot is worth working and its description;
// Situation (the log at a glance, today, the spots most wanted, the bands, the sun); History's Awards. Its parts: the facts,
// showContact, describe, showList, spotInfo, selected, the awards, showSituation, makeSelectedPanel (interface in MapInternal.h).
//
// Hosting:      the body's third pane (MapPanes.mm), a column of cards the person rearranges, scrolling.
// Settings:     mapPanelOrder, mapDetailsOpen, mapRecentClosed, mapBandsClosed, mapAwardsClosed (stored keys: never renamed).
// Network:      the operator's name, from the callbook New QSO looks calls up in (QRZ.com or HamQTH), once a call (operatorName).
// Identifiers:  map.selected(.close), map.chosen.*, map.contact.*, map.why.<n>, map.details*, map.status, map.spots.use, map.center, map.viewqso,
//               map.watch, map.next, map.actions, map.situation, map.stat*, map.today, map.wanted*, map.air, map.bands.*, map.recent.*, map.awards*.
// See:          docs/reference/map.md, "The selected panel and the situation" and "Awards".

#import "Panels/Map/MapInternal.h"
#import "Services/ParkOutlines.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Services/LotwUsers.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/Network.h"
#import "Services/PotaParks.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#include "adif_chase.h"
#include "adif_beacons.h"
#include "adif_enrich.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_palette.h"
#include "adif_sun.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>
#include <tuple>

using namespace adifhost;

using namespace mapview;

namespace map {

#pragma mark - What was chosen

// The Selected card's last line: the band slots of a DXCC entity (in the palette's confirmed and worked colours, faint for not
// yet), its mode groups the same way, and your QSOs with the call.
static void showSlots(int dxcc, const std::string &entity, const std::string &call) {
    if (!mw.slots) return;
    mw.slots.hidden = dxcc <= 0;
    if (dxcc <= 0) {
        mw.slots.stringValue = @"";
        return;
    }
    const MapPalette &pal = adif::mapPalette(mw.view.look.palette);
    const adif::WorkedIndex &w = mw.view.worked;
    NSFont *font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
    NSFont *bold = theme::digits(NSFont.smallSystemFontSize, NSFontWeightBold);
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    auto add = [&](const std::string &text, NSColor *colour, NSFont *f) {
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:ADIFString(text)
                                                                    attributes:@{NSFontAttributeName : f, NSForegroundColorAttributeName : colour}]];
    };
    auto colourOf = [&](adif::SlotState st) {
        return st == adif::SlotState::Confirmed ? rgb(pal.confirmed) : st == adif::SlotState::Worked ? rgb(pal.worked) : faintInk();
    };
    add(entity + ":  ", theme::faint(), theme::small(NSFontWeightSemibold));
    for (const auto &[band, st] : adif::bandSlots(w, dxcc)) {
        std::string b = band.size() > 1 && band.back() == 'm' && isdigit((unsigned char)band[band.size() - 2]) ? band.substr(0, band.size() - 1)
                                                                                                               : band;
        add(b + " ", colourOf(st), st == adif::SlotState::None ? font : bold);
    }
    auto entityIt = w.entities.find(dxcc);
    static const char *const kModes[] = {"CW", N_("Phone"), N_("Data")};
    add("  ", NSColor.labelColor, font);
    for (int m = 0; m < 3; ++m) {
        adif::SlotState st = entityIt == w.entities.end()                  ? adif::SlotState::None
                             : entityIt->second.confirmedModes.count(m) ? adif::SlotState::Confirmed
                             : entityIt->second.modes.count(m)          ? adif::SlotState::Worked
                                                                        : adif::SlotState::None;
        add(tr(kModes[m]) + " ", colourOf(st), st == adif::SlotState::None ? font : bold);
    }
    if (!call.empty()) {
        auto c = w.calls.find(adif::lookupCall(call));
        std::string worked = c == w.calls.end() ? trf("{call} not in this log", {{"call", call}})
                                                : trp("{call}: {n} QSO", "{call}: {n} QSOs", (long long)c->second.qsos, {{"call", call}}) +
                                                      (c->second.confirmed ? ", " + tr("confirmed") : "");
        add("  \u00B7  " + worked, theme::faint(), theme::small());
    }
    mw.slots.attributedStringValue = out;
}

static std::string callsOf(const std::vector<size_t> &qsos);

// What was chosen, in a few words (the Selected card's title): a spot's call, frequency and mode; a spotter's, a beacon's or the
// contact in hand's call; a park's reference and name; a square; a contact's calls; an entity, area or IOTA group's name.
static std::string contactTitle(const ADIFMapHit &h) {
    switch (h.kind) {
        case ADIFMapHit::Spot: {
            if (h.index >= mw.view.spots.size()) return "";
            const adif::Spot &sp = mw.view.spots[h.index].spot;
            std::string t = sp.activator;
            if (!sp.khz.empty()) t += "  \u00B7  " + sp.khz + " kHz";
            if (!sp.mode.empty()) t += " " + sp.mode;
            if (!sp.reference.empty()) t += "  \u00B7  " + (sp.program.empty() ? "" : sp.program + " ") + sp.reference;
            return t;
        }
        case ADIFMapHit::Spotter: return h.index < mw.view.spotters.size() ? mw.view.spotters[h.index].call : "";
        case ADIFMapHit::Beacon: return h.index < adif::kBeaconCount ? adif::kBeacons[h.index].call : "";
        case ADIFMapHit::Pota: {
            const adif::PotaParks &list = ADIFPotaParks();
            return h.index < list.size() ? list.parks()[h.index].ref + "  " + list.parks()[h.index].name : "";
        }
        case ADIFMapHit::Contact: return h.index < mw.view.contacts.size() ? callsOf(mw.view.contacts[h.index].qsos) : "";
        case ADIFMapHit::Square:
        case ADIFMapHit::Empty: return h.square;
        case ADIFMapHit::Dxcc: return h.index < mw.dxcc.size() ? mw.dxcc[h.index].name : "";
        case ADIFMapHit::Area: {
            const adif::AreaIndex &index = adif::areaIndex(layerOverlay(h.layer));
            return h.index < index.size() ? index.area(h.index).name : "";
        }
        case ADIFMapHit::Iota: return h.index < ADIFIotaGroups().size() ? ADIFIotaGroups()[h.index].ref + "  " + ADIFIotaGroups()[h.index].name : "";
        case ADIFMapHit::Park: return h.index < mw.data.parks.size() ? mw.data.parks[h.index].program + " " + mw.data.parks[h.index].reference : "";
        case ADIFMapHit::InHand: return mw.view.inHand.call;
        case ADIFMapHit::Satellite: return h.index < mw.view.satellites.size() ? mw.view.satellites[h.index].name : "";
        default: return "";
    }
}

// "39.7500 N, 104.9583 W".
static std::string degreesText(double lat, double lon) {
    char at[64];
    snprintf(at, sizeof at, "%.4f %c, %.4f %c", std::fabs(lat), lat < 0 ? 'S' : 'N', std::fabs(lon), lon < 0 ? 'W' : 'E');
    return at;
}

// A place the contact in hand is at, by its name: its square, its park with the list's name for it, its country; its degrees when
// nothing names it.
static std::string inHandPlace(const adif::ContactPlace &p) {
    if (p.name.empty()) return degreesText(p.lat, p.lon);
    const adif::PotaPark *park = p.from == adif::PlaceFrom::Reference ? ADIFPotaParks().find(p.name) : nullptr;
    return park && !park->name.empty() ? p.name + " " + park->name : p.name;
}

// The contact in hand, where it is and how that is known.
static std::string describeInHand(const ADIFMapInHand &c) {
    const adif::i18n::Args said = {{"call", c.call}, {"place", inHandPlace(c.place)}};
    switch (c.place.from) {
        case adif::PlaceFrom::LatLon: return trf("{call}, not logged yet: at its LAT and LON, {place}.", said);
        case adif::PlaceFrom::Grid: return trf("{call}, not logged yet: at its grid square, {place}.", said);
        case adif::PlaceFrom::Reference: return trf("{call}, not logged yet: at its park, {place}.", said);
        case adif::PlaceFrom::Lookup: return trf("{call}, not logged yet: where the callbook puts it, {place}.", said);
        case adif::PlaceFrom::Spot: return trf("{call}, not logged yet: where its spot puts it, {place}.", said);
        case adif::PlaceFrom::Country: return trf("{call}, not logged yet: about here, only its country is known, {place}.", said);
        case adif::PlaceFrom::None: break;
    }
    return "";
}

std::vector<ADIFInfoRow> spotInfo(const ADIFMapHit &h);

std::string homeDistance(double lat, double lon) {
    double hlat, hlon;
    if (mw.home.empty() || !adif::gridToLatLon(mw.home, &hlat, &hlon)) return "";
    return adif::distanceText(adif::greatCircleKm(hlat, hlon, lat, lon), settings::mapListUnits.get() == "mi");
}

// When a beacon sends next on a band: "now", or the time ("12:03:20 UTC").
static std::string beaconNext(size_t beacon, size_t band, double now) {
    for (double t = std::floor(now / 10) * 10; t < now + 200; t += 10)
        if (adif::beaconOn(band, t) == beacon) return t <= now ? tr("now") : utcAt((long long)t, "%H:%M:%S UTC");
    return "";
}

// "62° up, to the south-east (143°)", or that it is below the horizon; "" without a station.
static std::string satelliteFromHere(const ADIFMapSatellite &s) {
    if (!s.fromStation) return "";
    if (s.look.elevation < 0) return tr("below your horizon");
    return trf("{elevation}° up, at {azimuth}°", {{"elevation", std::to_string(std::lround(s.look.elevation))},
                                                    {"azimuth", std::to_string(std::lround(s.look.azimuth) % 360)}});
}

// A distance in the list's unit, to the nearest 10.
static std::string roundDistance(double km) {
    return adif::distanceText(std::round(km / 10) * 10, settings::mapListUnits.get() == "mi");
}

static std::string beaconMHz(size_t band) {
    char m[16];
    snprintf(m, sizeof m, "%.3f", adif::kBeaconMHz[band % adif::kBeaconBands]);
    return m;
}

void showChosenFacts(const ADIFMapHit &h);

// The operator of a call, for the selected panel: the NAME of your latest QSO with it, else the
// callbook's that New QSO looks calls up in (QRZ.com or HamQTH, when chosen there and signed in,
// not in Offline Mode), asked once per call; the panel fills in when it answers.
static std::string operatorName(const std::string &call) {
    std::string key = adif::lookupCall(call);
    if (key.empty()) return "";
    const adif::MapQso *latest = nullptr;
    for (const adif::MapQso &q : mw.data.qsos)
        if (!q.name.empty() && adif::lookupCall(q.call) == key && (!latest || q.date8 + q.time > latest->date8 + latest->time)) latest = &q;
    if (latest) return latest->name;
    std::string lookup = settings::qsoLookup.get();
    NSInteger source = lookup == "qrz" ? ADIFSourceQRZ : lookup == "hamqth" ? ADIFSourceHamQTH : -1;
    std::string service = source < 0 ? std::string() : ADIFStd(ADIFSourceName((ADIFSource)source));
    if (auto it = mw.callbookNames.find(key); it != mw.callbookNames.end()) {
        if (!it->second.empty()) return it->second;
        return mw.callbookAsking.count(key) ? trf("asking {service}…", {{"service", service}})
                                            : trf("not in your log or {service}", {{"service", service}});
    }
    if (source < 0 || ADIFOffline() || !integrations::usableUser(source == ADIFSourceQRZ ? "qrz-xml" : "hamqth"))
        return tr("not in your log");
    if (!mw.callbook || mw.callbookSource != source) {
        mw.callbook = [[ADIFCallbookClient alloc] initWithSource:(ADIFSource)source agent:@"ADIFLint-" ADIFLINT_VERSION];
        mw.callbookSource = source;
    }
    mw.callbookNames[key] = "";
    mw.callbookAsking.insert(key);
    [mw.callbook lookup:ADIFString(key)
             completion:^(BOOL found, const std::map<std::string, std::string> &raw, NSString *, BOOL fatal) {
                 mw.callbookAsking.erase(key);
                 if (found) {
                     adif::FieldMap f = source == ADIFSourceQRZ ? adif::mapQrz(raw) : adif::mapHamQth(raw);
                     mw.callbookNames[key] = f["NAME"];
                 } else if (fatal) {
                     mw.callbook = nil;  // sign in again, and ask this call again, next time
                     mw.callbookNames.erase(key);
                 }
                 ADIFMapHit::Kind shown = mw.view.selectedHit.kind;
                 if (shown == ADIFMapHit::Spot || shown == ADIFMapHit::Contact) showChosenFacts(mw.view.selectedHit);
             }];
    return trf("asking {service}…", {{"service", service}});
}

// Each fact a label and a value a row; for a spot, its Details too. The description stays under them (showContact).
void showChosenFacts(const ADIFMapHit &h) {
    if (!mw.chosenBadge) return;
    struct Kind {
        const char *name;
        NSColor *colour;
    };
    Kind kind = {"", NSColor.clearColor};
    std::string subtitle;
    struct Fact {
        NSString *symbol;
        std::string label, value;  // an empty value: "Unavailable"
    };
    std::vector<Fact> facts;
    struct Reason {
        NSString *symbol;
        std::string text;
        std::string tip = "";      // what its arrow shows
        void (^go)(void) = nil;    // its arrow's action; nil: none
    };
    std::vector<Reason> why;
    std::string details;  // a spot's Details, a line each ("# " a heading)
    // The symbol for a fact from the map's information box, by its label.
    auto symbolFor = [](const std::string &label) -> NSString * {
        static const std::pair<const char *, NSString *> kSymbols[] = {
            {N_("Frequency"), @"waveform"}, {N_("Band"), @"waveform"},           {N_("Mode"), @"radio"},
            {N_("Spotted"), @"clock"},      {N_("Source"), @"tray.and.arrow.down"}, {N_("Position"), @"mappin"},
            {N_("Country"), @"globe"},      {N_("Continent"), @"map"},           {N_("Zones"), @"circle.grid.cross"},
            {N_("Distance"), @"ruler"},     {N_("Grid"), @"square.grid.3x3"},    {N_("Signal report"), @"antenna.radiowaves.left.and.right"},
            {N_("Reference"), @"leaf"},     {N_("Name"), @"tag"},                {N_("Location"), @"map"},
            {N_("Comment"), @"text.bubble"}};
        for (const auto &[l, sym] : kSymbols)
            if (label == tr(l)) return sym;
        return @"circle";
    };
    switch (h.kind) {
        case ADIFMapHit::Spot: {
            if (h.index >= mw.view.spots.size()) break;
            const ADIFMapSpot &ms = mw.view.spots[h.index];
            const adif::Spot &sp = ms.spot;
            const adif::SpotStatus &st = ms.status;
            kind = {sp.heardMe ? N_("Your signal") : sp.hearer ? N_("Heard the station") : N_("Live spot"), NSColor.systemGreenColor};
            std::string where = st.entity;
            if (!sp.grid.empty()) where += (where.empty() ? "" : "  \u00B7  ") + sp.grid;
            if (std::string d = homeDistance(ms.lat, ms.lon); !d.empty())
                where += (where.empty() ? "" : "  \u00B7  ") + std::string(ms.rough ? "\u2248 " : "") + d;
            subtitle = where;
            // What an operator needs first, as the station's own facts; then the rest as the map's
            // information box has them.
            if (!sp.khz.empty()) {
                char mhz[32];
                snprintf(mhz, sizeof mhz, "%.3f MHz", std::atof(sp.khz.c_str()) / 1000);
                facts.push_back({@"waveform", tr("Frequency"), std::string(mhz) + (sp.band.empty() ? "" : " (" + sp.band + ")")});
            }
            facts.push_back({@"radio", tr("Mode"), sp.mode});
            facts.push_back({@"person.text.rectangle", tr("Name"), operatorName(sp.activator)});
            std::string signal;
            if (sp.hasSnr)
                signal = trf("{snr} dB SNR", {{"snr", (sp.snr > 0 ? "+" : "") + std::to_string(sp.snr)}}) + "  \u00B7  " +
                         (sp.source == adif::SpotSource::PskReporter              ? tr("PSKReporter")
                          : sp.spotter.size() > 2 && sp.spotter.substr(sp.spotter.size() - 2) == "-#" ? tr("an RBN skimmer")
                                                                                                    : adif::spotSourceName(sp.source));
            facts.push_back({@"antenna.radiowaves.left.and.right", tr("Signal"), signal});
            if (!sp.spotter.empty()) {
                std::string by = sp.spotter + (sp.epoch > 0 ? "  \u00B7  " + adif::spotAge(sp.epoch, (long long)time(nullptr)) : "");
                if (ms.heard.size() > 1) by += "  " + trf("(+{n} more)", {{"n", std::to_string(ms.heard.size() - 1)}});
                facts.push_back({@"person", sp.hearer ? tr("It heard") : tr("Spotter"), by});
            }
            facts.push_back({@"globe", tr("DXCC"), st.entity.empty() ? "" : st.entity + (st.dxcc > 0 ? " (" + std::to_string(st.dxcc) + ")" : "")});
            facts.push_back({@"square.grid.3x3", tr("Grid"),
                             sp.grid.empty() && ms.rough ? tr("none in the spot: on the map at its country's centre") : sp.grid});
            if (!sp.reference.empty())
                facts.push_back({@"leaf", sp.program.empty() ? tr("Reference") : sp.program,
                                 sp.reference + (sp.park.empty() ? "" : "  \u00B7  " + sp.park)});
            facts.push_back({@"tray.and.arrow.down", tr("Source"), adif::spotSourceName(sp.source)});
            for (const ADIFInfoRow &r : spotInfo(h))
                if (!r.heading && (r.label == tr("Continent") || r.label == tr("Zones") || r.label == tr("Distance") || r.label == tr("Comment")))
                    facts.push_back({symbolFor(r.label), r.label, r.value});
            if (sp.heardMe) break;
            // Each reason that can show more has an arrow: the hunt or list that has it.
            int dxcc = st.dxcc;
            auto inDxcc = [&](NSString *symbol, const std::string &text) {
                int entity = dxcc;  // a copy: a block would keep the lambda's reference to it
                why.push_back({symbol, text, tr("This entity's bands and modes in your log (the list's DXCC)"), ^{ showDxccRow(entity); }});
            };
            if (!ms.watched.empty())
                why.push_back({@"star.fill", trf("On your watch list ({what})", {{"what", ms.watched}}),
                               tr("The watch list"), ^{ showWatchList(mw.whyBox); }});
            switch (st.need) {
                case adif::SpotNeed::NewDxcc:
                    why.push_back({@"star.circle.fill", trf("New DXCC entity ({entity})", {{"entity", st.entity}}),
                                   tr("Hunt only what you need (Needed only)"),
                                   ^{ hunt::setNeeded(adif::hunt::Needed::Only); }});
                    break;
                case adif::SpotNeed::NewBand:
                    inDxcc(@"plus.circle.fill", trf("Needed on {band}: {entity} not worked there", {{"band", sp.band}, {"entity", st.entity}}));
                    break;
                case adif::SpotNeed::NewMode:
                    inDxcc(@"plus.circle", trf("A new mode for {entity} on {band}", {{"band", sp.band}, {"entity", st.entity}}));
                    break;
                case adif::SpotNeed::Worked:
                    inDxcc(@"checkmark.circle", trf("{entity} worked on {band}, not confirmed", {{"band", sp.band}, {"entity", st.entity}}));
                    break;
                case adif::SpotNeed::Confirmed:
                    inDxcc(@"checkmark.circle.fill", trf("{entity} confirmed on {band}", {{"band", sp.band}, {"entity", st.entity}}));
                    break;
                default: break;
            }
            if (st.newPark && !sp.reference.empty())
                why.push_back({@"leaf.fill", trf("{program} {ref}: a park you haven't worked", {{"program", sp.program}, {"ref", sp.reference}}),
                               tr("Hunt POTA's parks you haven't worked (POTA, Needed only)"), ^{
                                   hunt::setTicks(adif::hunt::kPota);
                                   hunt::setNeeded(adif::hunt::Needed::Only);
                               }});
            if (std::string lotw = ADIFLotwNote(sp.activator); !lotw.empty()) why.push_back({@"checkmark.seal", lotw});
            double hlat, hlon;
            if (!mw.home.empty() && adif::gridToLatLon(mw.home, &hlat, &hlon)) {
                size_t near = 0;
                for (const ADIFSpotHeard &by : ms.heard) near += adif::greatCircleKm(hlat, hlon, by.lat, by.lon) <= 1500;
                if (near)
                    why.push_back({@"dot.radiowaves.left.and.right",
                                   trp("Heard by {n} station within 1,500 km of you",
                                       "Heard by {n} stations within 1,500 km of you", (long long)near),
                                   tr("How the bands are doing near you (Band conditions)"), ^{ revealBands(); }});
            }
            if (st.callQsos) {  // what you have with the station already, beside what it means now
                std::string bands;
                for (const std::string &b : st.callBands) bands += (bands.empty() ? "" : ", ") + b;
                std::string had = trp("{n} QSO with this call before", "{n} QSOs with this call before", (long long)st.callQsos);
                if (!bands.empty()) had += " (" + bands + ")";
                if (st.callFirstYear) had += ", " + trf("first in {year}", {{"year", std::to_string(st.callFirstYear)}});
                had += st.callConfirmed ? ", " + tr("confirmed") : ", " + tr("not confirmed");
                std::string key = adif::lookupCall(sp.activator);
                why.push_back({@"person.crop.circle", had, tr("Your QSOs with this call, in the list"), ^{
                                   std::vector<size_t> qsos;
                                   for (size_t i = 0; i < mw.data.qsos.size(); ++i)
                                       if (adif::lookupCall(mw.data.qsos[i].call) == key) qsos.push_back(i);
                                   if (mw.listPanel.hidden) showPane(1, true);
                                   showList(qsos, ADIFMapHit::None);
                                   showListKind(kListSelected);
                               }});
            } else {
                why.push_back({@"person.crop.circle", tr("No QSOs with this call yet")});
            }
            // Details: who heard it (when, how strong, how far from you); your QSOs with the call;
            // its references; its entity.
            {
                double hl = 0, ho = 0;
                bool home = !mw.home.empty() && adif::gridToLatLon(mw.home, &hl, &ho);
                long long now = (long long)time(nullptr);
                details += "# " + tr("Heard by") + "\n";
                for (const ADIFSpotHeard &by : ms.heard) {
                    std::string line = by.call;
                    if (by.epoch > 0) line += "  \u00B7  " + adif::spotAge(by.epoch, now);
                    if (by.hasSnr) line += "  \u00B7  " + std::string(by.snr > 0 ? "+" : "") + std::to_string(by.snr) + " dB";
                    if (home) line += "  \u00B7  " + trf("{distance} from you",
                                                         {{"distance", adif::distanceText(adif::greatCircleKm(hl, ho, by.lat, by.lon),
                                                                                          settings::mapListUnits.get() == "mi")}});
                    details += line + "\n";
                }
                if (ms.heard.empty() && !sp.spotter.empty())  // where the spotter is isn't known: the spot's own
                    details += sp.spotter + (sp.epoch > 0 ? "  \u00B7  " + adif::spotAge(sp.epoch, now) : "") +
                               (sp.hasSnr ? "  \u00B7  " + std::string(sp.snr > 0 ? "+" : "") + std::to_string(sp.snr) + " dB" : "") + "\n";
                std::string key = adif::lookupCall(sp.activator);
                std::vector<const adif::MapQso *> mine;
                for (const adif::MapQso &q : mw.data.qsos)
                    if (adif::lookupCall(q.call) == key) mine.push_back(&q);
                std::stable_sort(mine.begin(), mine.end(),
                                 [](const adif::MapQso *a, const adif::MapQso *b) { return a->date8 + a->time > b->date8 + b->time; });
                details += "# " + trf("Your QSOs with {call}", {{"call", key}}) + "\n";
                for (size_t i = 0; i < mine.size() && i < 6; ++i)
                    details += mine[i]->date + "  " + mine[i]->time + "  " + mine[i]->band + "  " + mine[i]->mode +
                               (mine[i]->confirmed ? "  \u2713" : "") + "\n";
                if (mine.empty()) details += tr("none yet") + "\n";
                else if (mine.size() > 6) details += trf("and {n} more", {{"n", std::to_string(mine.size() - 6)}}) + "\n";
                if (!sp.refs.empty()) {
                    details += "# " + tr("References") + "\n";
                    for (const std::string &ref : sp.refs) {
                        const adif::PotaPark *p = mapview::potaSpot(sp) ? ADIFPotaParks().find(ref) : nullptr;
                        details += ref + (p ? "  " + p->name + (p->location.empty() ? "" : " (" + p->location + ")") : "") + "\n";
                    }
                }
                adif::CountryInfo info;
                if (!ADIFCountries().empty() && ADIFCountries().lookup(sp.activator, &info)) {
                    details += "# " + tr("Entity") + "\n";
                    details += trf("{entity}, DXCC {dxcc}, {continent}, CQ {cq}, ITU {itu}",
                                   {{"entity", info.name}, {"dxcc", std::to_string(info.dxcc)}, {"continent", info.continent},
                                    {"cq", std::to_string(info.cq)}, {"itu", std::to_string(info.itu)}}) +
                               "\n";
                }
            }
            break;
        }
        case ADIFMapHit::Spotter:
            kind = {N_("Spotter"), NSColor.systemTealColor};
            for (const ADIFInfoRow &r : spotInfo(h))
                if (!r.heading) facts.push_back({symbolFor(r.label), r.label, r.value});
            break;
        case ADIFMapHit::Contact: {
            kind = {N_("QSO"), NSColor.systemBlueColor};
            if (h.index >= mw.view.contacts.size() || mw.view.contacts[h.index].qsos.empty()) break;
            const std::vector<size_t> &qsos = mw.view.contacts[h.index].qsos;
            if (std::string d = homeDistance(mw.view.contacts[h.index].lat, mw.view.contacts[h.index].lon); !d.empty()) subtitle = d;
            if (qsos.size() > 1) {
                subtitle = plural(qsos.size(), "QSO") + (subtitle.empty() ? "" : "  \u00B7  " + subtitle);
                std::string key = adif::lookupCall(mw.data.qsos[qsos[0]].call);  // one station's QSOs: its operator
                if (std::all_of(qsos.begin(), qsos.end(), [&](size_t i) { return adif::lookupCall(mw.data.qsos[i].call) == key; }))
                    facts.push_back({@"person.text.rectangle", tr("Name"), operatorName(key)});
                break;
            }
            const adif::MapQso &q = mw.data.qsos[qsos[0]];
            facts.push_back({@"person.text.rectangle", tr("Name"), q.name.empty() ? operatorName(q.call) : q.name});
            std::string when = q.date + (q.time.size() >= 4 ? " " + q.time.substr(0, 2) + ":" + q.time.substr(2, 2) + " UTC" : "");
            facts.push_back({@"clock", tr("Date"), when});
            facts.push_back({@"waveform", tr("Band"), q.band});
            facts.push_back({@"radio", tr("Mode"), q.mode});
            facts.push_back({@"square.grid.3x3", tr("Grid"), q.grid});
            facts.push_back({@"globe", tr("DXCC"), entityName(q.dxcc, q.call)});
            facts.push_back({@"checkmark.seal", tr("Confirmed"), q.confirmed ? tr("yes") : tr("no")});
            facts.push_back({@"number", tr("Record"), std::to_string(q.record)});
            break;
        }
        case ADIFMapHit::Square:
        case ADIFMapHit::Empty:
            if (!h.square.empty())
                kind = {h.kind == ADIFMapHit::Square ? N_("Grid square") : N_("Grid square, not worked"), NSColor.systemIndigoColor};
            break;
        case ADIFMapHit::Dxcc:
            kind = {N_("DXCC entity"), NSColor.systemPurpleColor};
            if (h.index < mw.dxcc.size())
                subtitle = trf("DXCC {n}", {{"n", std::to_string(mw.dxcc[h.index].dxcc)}}) + "  \u00B7  " +
                           plural(mw.dxcc[h.index].qsos.size(), "QSO") +
                           (mw.dxcc[h.index].confirmed ? "  \u00B7  " + tr("confirmed") : "");
            break;
        case ADIFMapHit::Area: {
            static const char *const kAreaKinds[] = {N_("Grid square"), N_("DXCC entity"), N_("US state"),
                                                     N_("US county"), N_("CQ zone"), N_("ITU zone")};
            kind = {h.layer >= 0 && h.layer < 6 ? kAreaKinds[h.layer] : N_("Area"), NSColor.systemPurpleColor};
            break;
        }
        case ADIFMapHit::Pota: kind = {N_("POTA park"), NSColor.systemGreenColor}; break;
        case ADIFMapHit::Beacon: {
            kind = {N_("NCDXF beacon"), NSColor.systemOrangeColor};
            if (h.index >= adif::kBeaconCount) break;
            const adif::Beacon &b = adif::kBeacons[h.index];
            double lat = 0, lon = 0, now = [[NSDate date] timeIntervalSince1970];
            subtitle = std::string(b.location) + "  \u00B7  " + b.grid;
            if (adif::gridToLatLon(b.grid, &lat, &lon))
                if (std::string d = homeDistance(lat, lon); !d.empty()) subtitle += "  \u00B7  " + d;
            for (size_t band = 0; band < adif::kBeaconBands; ++band)
                facts.push_back({@"dot.radiowaves.left.and.right", beaconMHz(band) + " MHz", beaconNext(h.index, band, now)});
            facts.push_back({@"waveform", tr("Sends"), tr("its call in CW, then dashes at 100 W to 0.1 W")});
            break;
        }
        case ADIFMapHit::Park: kind = {N_("Reference"), NSColor.systemBrownColor}; break;
        case ADIFMapHit::Iota: kind = {N_("IOTA group"), NSColor.systemTealColor}; break;
        case ADIFMapHit::InHand: {
            const ADIFMapInHand &c = mw.view.inHand;
            if (!c) break;
            kind = {N_("New QSO"), NSColor.systemBlueColor};
            if (std::string d = homeDistance(c.place.lat, c.place.lon); !d.empty()) subtitle = (c.place.approximate ? "\u2248 " : "") + d;
            facts.push_back({@"mappin", tr("Position"), inHandPlace(c.place)});
            facts.push_back({@"globe", tr("DXCC"), entityName(0, c.call)});
            break;
        }
        case ADIFMapHit::Satellite: {
            kind = {N_("Satellite"), NSColor.systemYellowColor};
            if (h.index >= mw.view.satellites.size()) break;
            const ADIFMapSatellite &s = mw.view.satellites[h.index];
            if (const satellites::Satellite *known = satelliteOf(s.catalog)) {
                const adif::sat::State state = satellites::stateOf(*known);
                NSString *symbol = state == adif::sat::State::Active     ? @"checkmark.circle"
                                   : state == adif::sat::State::Partial || state == adif::sat::State::Telemetry ? @"exclamationmark.circle"
                                   : state == adif::sat::State::Inactive || state == adif::sat::State::NotHeard ? @"xmark.circle"
                                                                         : @"questionmark.circle";
                facts.push_back({symbol, tr("Status"), satellites::stateName(state)});
                if (const std::string when = satellites::lastHeard(*known); !when.empty()) facts.push_back({@"ear", tr("Last heard"), when.substr(5)});  // no year: the panel is narrow
            }
            char at[64];
            snprintf(at, sizeof at, "%.1f° %c, %.1f° %c", std::fabs(s.lat), s.lat < 0 ? 'S' : 'N', std::fabs(s.lon), s.lon < 0 ? 'W' : 'E');
            facts.push_back({@"mappin", tr("Now over"), at});
            facts.push_back({@"arrow.up.to.line", tr("Height"), roundDistance(s.heightKm)});
            const bool miles = settings::mapListUnits.get() == "mi";
            auto speed = [&](double kmS) {
                char text[32];
                snprintf(text, sizeof text, miles ? "%.1f mi/s" : "%.1f km/s", miles ? kmS / 1.609344 : kmS);
                return std::string(text);
            };
            facts.push_back({@"speedometer", tr("Speed"), speed(s.speedKmS)});
            if (s.fromStation)
                facts.push_back({@"arrow.left.and.right", tr("Relative to you"),
                                 std::fabs(s.look.rangeRateKmS) < 0.05 ? tr("passing by")
                                 : s.look.rangeRateKmS < 0             ? trf("{speed} closer", {{"speed", speed(-s.look.rangeRateKmS)}})
                                                                       : trf("{speed} away", {{"speed", speed(s.look.rangeRateKmS)}})});
            facts.push_back({@"circle.dashed", tr("Footprint's radius"), roundDistance(s.footprintKm)});
            facts.push_back({@"antenna.radiowaves.left.and.right", tr("From your station"), satelliteFromHere(s)});
            std::vector<std::array<std::string, 3>> more;
            satelliteFacts(s.catalog, more, details);
            for (const auto &[symbol, label, value] : more) facts.push_back({ADIFString(symbol), label, value});
            break;
        }
        default: break;
    }
    mw.chosenBadge.stringValue = [NSString stringWithFormat:@" %@ ", ADIFString(tr(kind.name)).localizedUppercaseString];
    mw.chosenBadge.layer.backgroundColor = kind.colour.CGColor;
    mw.chosenBadge.hidden = !*kind.name;
    mw.chosenSubtitle.stringValue = ADIFString(subtitle);
    mw.chosenSubtitle.hidden = subtitle.empty();
    for (NSView *v in [mw.chosenFacts.subviews copy]) [v removeFromSuperview];  // a row removed keeps its views
    while (mw.chosenFacts.numberOfRows > 0) [mw.chosenFacts removeRowAtIndex:0];
    for (const Fact &f : facts) {
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:f.symbol accessibilityDescription:nil]
                                                            ?: [[NSImage alloc] init]];
        icon.contentTintColor = theme::faint();
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:NSFont.smallSystemFontSize weight:NSFontWeightRegular];
        [icon.widthAnchor constraintEqualToConstant:16].active = YES;
        NSTextField *l = [NSTextField labelWithString:ADIFString(f.label)];
        l.font = theme::small();
        l.textColor = theme::faint();
        NSStackView *name = [NSStackView stackViewWithViews:@[ icon, l ]];
        name.spacing = 5;
        // A fact the source doesn't give says so, rather than being left out.
        NSTextField *v = [NSTextField labelWithString:f.value.empty() ? T(@"Unavailable") : ADIFString(f.value)];
        v.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1 weight:f.value.empty() ? NSFontWeightRegular : NSFontWeightMedium];
        v.textColor = f.value.empty() ? faintInk() : NSColor.labelColor;
        v.lineBreakMode = NSLineBreakByTruncatingTail;
        v.alignment = l.alignment = NSTextAlignmentLeft;  // both columns from the left, at any width
        v.toolTip = v.stringValue;
        [v setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [mw.chosenFacts addRowWithViews:@[ name, v ]];
    }
    mw.chosenFacts.hidden = facts.empty();
    for (NSView *v in [mw.whyList.arrangedSubviews copy]) {
        [mw.whyList removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    size_t reasonAt = 0;
    for (const Reason &reason : why) {
        NSString *symbol = reason.symbol;
        const std::string &text = reason.text;
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]
                                                            ?: [[NSImage alloc] init]];
        icon.contentTintColor = theme::markColour(symbol);  // as QSO Details colours the same reason
        [icon.widthAnchor constraintEqualToConstant:16].active = YES;
        NSTextField *t = [NSTextField wrappingLabelWithString:ADIFString(text)];
        t.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1];
        NSStackView *row = [NSStackView stackViewWithViews:@[ icon, t ]];
        if (reason.go) {  // an arrow to what shows more
            NSButton *go = [NSButton buttonWithTitle:@"" target:nil action:nil];
            go.bordered = NO;
            go.image = [NSImage imageWithSystemSymbolName:@"arrow.right.circle" accessibilityDescription:nil];
            go.imagePosition = NSImageOnly;
            go.contentTintColor = NSColor.linkColor;
            go.toolTip = ADIFString(reason.tip);
            go.accessibilityLabel = ADIFString(reason.tip);
            go.identifier = [NSString stringWithFormat:@"map.why.%zu", reasonAt];
            ADIFOnAction(go, reason.go);
            [go setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
            [row addArrangedSubview:go];
        }
        row.spacing = 6;
        row.alignment = NSLayoutAttributeFirstBaseline;
        [mw.whyList addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:mw.whyList.widthAnchor].active = YES;
        ++reasonAt;
    }
    mw.whyBox.hidden = why.empty();
    // Details, a heading a part.
    mw.detailsSection.hidden = details.empty();
    if (!details.empty()) {
        NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
        NSFont *plain = theme::small(), *head = theme::small(NSFontWeightSemibold);
        // Pairs (a label, a tab, its value) as a table: the values in a column of their own, a long one wrapping under itself.
        CGFloat column = 60;
        for (size_t at = 0; at < details.size();) {
            const size_t end = std::min(details.find('\n', at), details.size()), tab = details.find('\t', at);
            if (tab < end)
                column = std::max(column, std::ceil([ADIFString(details.substr(at, tab - at)) sizeWithAttributes:@{NSFontAttributeName : plain}].width) + 12);
            at = end + 1;
        }
        column = std::min<CGFloat>(column, 130);
        NSMutableParagraphStyle *pairs = [[NSMutableParagraphStyle alloc] init], *above = [[NSMutableParagraphStyle alloc] init];
        pairs.tabStops = @[ [[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentLeft location:column options:@{}] ];
        pairs.headIndent = column;
        above.paragraphSpacingBefore = 6;
        std::string rest = details;
        while (!rest.empty()) {
            size_t nl = rest.find('\n');
            std::string line = rest.substr(0, nl);
            rest = nl == std::string::npos ? "" : rest.substr(nl + 1);
            const bool heading = line.rfind("# ", 0) == 0, item = line.rfind("## ", 0) == 0;
            const size_t tab = line.find('\t');
            if (out.length) [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
            [out appendAttributedString:[[NSAttributedString alloc]
                                            initWithString:ADIFString(heading ? line.substr(2) : item ? line.substr(3) : line)
                                                attributes:@{NSFontAttributeName : heading || item ? head : plain,
                                                             NSForegroundColorAttributeName : heading ? theme::faint() : NSColor.labelColor,
                                                             NSParagraphStyleAttributeName : tab != std::string::npos ? pairs
                                                                                             : heading || item        ? above
                                                                                                                      : NSParagraphStyle.defaultParagraphStyle}]];
            if (tab != std::string::npos)  // a pair's label, faint
                [out addAttribute:NSForegroundColorAttributeName
                            value:theme::faint()
                            range:NSMakeRange(out.length - ADIFString(line).length, ADIFString(line.substr(0, tab)).length)];
        }
        mw.detailsText.attributedStringValue = out;
    }
}

// A station is a spot (not your own signal), a contact, a DXCC entity or the contact in hand; the title carries its entity's flag.
void showContact(const ADIFMapHit &h, const std::string &text) {
    mw.status.stringValue = ADIFString(text);
    showChosenFacts(h);
    int dxcc = 0;
    std::string entity, call;
    const adif::CountryTable &countries = ADIFCountries();
    auto place = [&](const std::string &c, int fieldDxcc) {
        adif::CountryInfo info;
        call = c;
        if (fieldDxcc > 0) dxcc = fieldDxcc;
        else if (!countries.empty() && countries.lookup(c, &info)) dxcc = info.dxcc;
        entity = entityName(dxcc, c);
    };
    if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) {
        const ADIFMapSpot &ms = mw.view.spots[h.index];
        if (!ms.spot.heardMe) dxcc = ms.status.dxcc, entity = ms.status.entity, call = ms.spot.activator;
    } else if (h.kind == ADIFMapHit::Contact && h.index < mw.view.contacts.size() && !mw.view.contacts[h.index].qsos.empty()) {
        const adif::MapQso &q = mw.data.qsos[mw.view.contacts[h.index].qsos[0]];
        place(q.call, q.dxcc);
    } else if (h.kind == ADIFMapHit::Dxcc && h.index < mw.dxcc.size()) {
        dxcc = mw.dxcc[h.index].dxcc, entity = mw.dxcc[h.index].name;
    } else if (h.kind == ADIFMapHit::InHand && mw.view.inHand) {
        place(mw.view.inHand.call, 0);
    }
    if (mw.contactTitle) {  // the station's or the entity's flag before it
        std::string title = flagged(dxcc, contactTitle(h));
        mw.contactTitle.stringValue = ADIFString(title);
        mw.contactTitle.hidden = title.empty();
    }
    showSlots(dxcc, entity, call);
}

static std::string callsOf(const std::vector<size_t> &qsos) {
    std::vector<std::string> calls;
    for (size_t i : qsos)
        if (i < mw.data.qsos.size() && std::find(calls.begin(), calls.end(), mw.data.qsos[i].call) == calls.end())
            calls.push_back(mw.data.qsos[i].call);
    std::string out;
    for (size_t k = 0; k < calls.size() && k < 5; ++k) out += (out.empty() ? "" : ", ") + calls[k];
    if (calls.size() > 5) out += ", +" + std::to_string(calls.size() - 5);
    return out;
}

#pragma mark - The description

// A spotted station in this log: worked on its band, on others, or not at all.
static std::string inLog(const adif::Spot &sp) {
    bool band = false, other = false;
    std::string call = adif::spotterCall(sp.activator);  // without a suffix after "-"
    for (const adif::MapQso &q : mw.data.qsos)
        if (adif::spotterCall(q.call) == call) (q.band == sp.band ? band : other) = true;
    return band ? trf("worked on {band}", {{"band", sp.band}}) : other ? tr("worked on other bands") : tr("not in this log");
}

// " {km} km at {bearing}° from {home}." from home to a place, or "" without a home.
static std::string fromHome(double lat, double lon) {
    double hlat, hlon;
    if (mw.home.empty() || !adif::gridToLatLon(mw.home, &hlat, &hlon)) return "";
    char bearing[16];
    snprintf(bearing, sizeof bearing, "%.0f", adif::initialBearing(hlat, hlon, lat, lon));
    return " " + trf("{km} km at {bearing}° from {home}.", {{"km", std::to_string(std::lround(adif::greatCircleKm(hlat, hlon, lat, lon)))},
                                                              {"bearing", bearing}, {"home", mw.home}});
}

// "3 QSOs, confirmed (K1AB, W2CD)" or "3 QSOs (K1AB, W2CD)".
static std::string worked(const std::vector<size_t> &qsos, bool confirmed) {
    return trf(confirmed ? "{qsos}, confirmed ({calls})" : "{qsos} ({calls})", {{"qsos", plural(qsos.size(), "QSO")}, {"calls", callsOf(qsos)}});
}

std::string describe(const ADIFMapHit &h) {
    std::string where;
    if (!mw.home.empty() && !h.square.empty()) {
        std::string d = adif::gridDistanceText(mw.home, h.square);
        if (!d.empty()) where = " " + trf("{distance} from {home}.", {{"distance", d}, {"home", mw.home}});
    }
    switch (h.kind) {
        case ADIFMapHit::Square: {
            const adif::MapSquare &sq = mw.data.squares[h.index];
            return sq.grid + ": " + worked(sq.qsoIndex, sq.confirmed) + "." + where;
        }
        case ADIFMapHit::Beacon: {
            if (h.index >= adif::kBeaconCount) break;
            const adif::Beacon &b = adif::kBeacons[h.index];
            double now = [[NSDate date] timeIntervalSince1970], lat = 0, lon = 0;
            size_t sending = adif::beaconBand(h.index, now),
                   band = mw.view.beaconBand >= 0 ? (size_t)mw.view.beaconBand : sending < adif::kBeaconBands ? sending : 0;
            std::string when = beaconNext(h.index, band, now);
            std::string text = trf("NCDXF beacon {call}, {place} ({grid})", {{"call", b.call}, {"place", b.location}, {"grid", b.grid}}) + ": " +
                               (when == tr("now") ? trf("sending on {mhz} MHz now.", {{"mhz", beaconMHz(band)}})
                                                  : trf("next on {mhz} MHz at {time}.", {{"mhz", beaconMHz(band)}, {"time", when}}));
            return adif::gridToLatLon(b.grid, &lat, &lon) ? text + fromHome(lat, lon) : text;
        }
        case ADIFMapHit::Dxcc: {
            const ADIFMapEntity &e = mw.dxcc[h.index];
            return trf("{name} (DXCC {n})", {{"name", e.name}, {"n", std::to_string(e.dxcc)}}) + ": " + worked(e.qsos, e.confirmed);
        }
        case ADIFMapHit::Park: {
            const adif::MapPark &p = mw.data.parks[h.index];
            size_t n = 0;
            for (const adif::MapPark &o : mw.data.parks) n += o.reference == p.reference && o.program == p.program;
            const adif::MapQso &q = mw.data.qsos[p.qso];
            return trf("{program} {ref}: {qsos}, in {grid} ({call} {date})",
                       {{"program", p.program}, {"ref", p.reference}, {"qsos", plural(n, "QSO")},
                        {"grid", p.grid}, {"call", q.call}, {"date", q.date}});
        }
        case ADIFMapHit::Contact: {
            const ADIFMapContact &c = mw.view.contacts[h.index];
            const adif::MapQso &q = mw.data.qsos[c.qsos[0]];
            return trf("{calls}: {qsos} at {place} (from {source}).",
                       {{"calls", callsOf(c.qsos)}, {"qsos", plural(c.qsos.size(), "QSO")},
                        {"place", degreesText(c.lat, c.lon)}, {"source", q.locatedBy}}) +
                   fromHome(c.lat, c.lon);
        }
        case ADIFMapHit::Pota: {
            if (h.index >= ADIFPotaParks().size()) break;
            const adif::PotaPark &p = ADIFPotaParks().parks()[h.index];
            ADIFParkWork w = [mw.view parkWork:p.ref];
            std::string what;
            if (!w.hunted.empty()) {
                bool confirmed = false;
                for (size_t qi : w.hunted) confirmed |= qi < mw.data.qsos.size() && mw.data.qsos[qi].confirmed;
                what = trf("hunted, {qsos}", {{"qsos", worked(w.hunted, confirmed)}});
            }
            if (!w.activated.empty())
                what += (what.empty() ? "" : "; ") + trf("activated by you, {qsos}", {{"qsos", plural(w.activated.size(), "QSO")}});
            if (what.empty()) what = tr("not worked");
            // Where its outline came from, and what a match by name took it to be.
            std::string outline;
            if (const adif::ParkOutline *o = parkoutlines::find(p.ref))
                outline = " " + (o->matched ? trf("Outline: {source}, matched by name: {name}.", {{"source", o->source}, {"name", o->name}})
                                            : trf("Outline: {source}.", {{"source", o->source}}));
            return trf(p.active ? "POTA {ref} {name} ({location}): {what}." : "POTA {ref} {name} ({location}, inactive): {what}.",
                       {{"ref", p.ref}, {"name", p.name}, {"location", p.location}, {"what", what}}) +
                   outline + fromHome(p.lat, p.lon);
        }
        case ADIFMapHit::Area: {
            const adif::AreaIndex &index = adif::areaIndex(layerOverlay(h.layer));
            if (h.index >= index.size()) break;
            std::string name = index.area(h.index).name;
            std::vector<size_t> qsos = [mw.view areaQsos:h.layer name:name];
            bool confirmed = false;
            size_t byField = 0, byPlace = 0, byCty = 0;
            for (size_t qi : qsos) {
                if (qi >= mw.data.qsos.size()) continue;
                const adif::QsoAreas &a = mw.data.qsos[qi].areas;
                confirmed |= mw.data.qsos[qi].confirmed;
                adif::AreaFrom from = h.layer == kLayerStates     ? a.stateFrom
                                      : h.layer == kLayerCounties ? a.countyFrom
                                      : h.layer == kLayerCq       ? a.cqFrom
                                                                  : a.ituFrom;
                byField += from == adif::AreaFrom::Field, byPlace += from == adif::AreaFrom::Location, byCty += from == adif::AreaFrom::CountryFile;
            }
            static const char *const kField[] = {"", "", "STATE", "CNTY", "CQZ", "ITUZ"};
            std::string title = h.layer == kLayerCq    ? trf("CQ zone {n}", {{"n", name}})
                                : h.layer == kLayerItu ? trf("ITU zone {n}", {{"n", name}})
                                : h.layer == kLayerCounties && name.size() > 3 ? name.substr(3) + ", " + name.substr(0, 2)
                                                                                 : name;
            std::string from;
            auto part = [&](size_t n, const std::string &how) {
                if (n) from += (from.empty() ? "" : ", ") + how;
            };
            part(byField, trf("{n} by {field}", {{"n", std::to_string(byField)}, {"field", kField[h.layer]}}));
            part(byPlace, trf("{n} by where the QSO was", {{"n", std::to_string(byPlace)}}));
            part(byCty, trf("{n} by the country data", {{"n", std::to_string(byCty)}}));
            return title + ": " + worked(qsos, confirmed) + (from.empty() ? "" : "; " + from) + "." + where;
        }
        case ADIFMapHit::Iota: {
            if (h.index >= ADIFIotaGroups().size()) break;
            const adif::IotaGroup &g = ADIFIotaGroups()[h.index];
            std::vector<size_t> qsos = [mw.view iotaQsos:g.ref];
            bool confirmed = false;
            for (size_t qi : qsos) confirmed |= qi < mw.data.qsos.size() && mw.data.qsos[qi].confirmed;
            return "IOTA " + g.ref + " " + g.name + ": " + (qsos.empty() ? tr("not worked") : worked(qsos, confirmed)) + "." + where;
        }
        case ADIFMapHit::Spot: {
            if (h.index >= mw.view.spots.size()) break;
            const ADIFMapSpot &ms = mw.view.spots[h.index];
            const adif::Spot &sp = ms.spot;
            std::string what = sp.khz + " kHz" + (sp.mode.empty() ? "" : " " + sp.mode);
            std::string ref = sp.reference.empty() ? "" : " " + trf("at {ref}",
                                                                    {{"ref", sp.program.empty() ? sp.reference : sp.program + " " + sp.reference}}) +
                                                        (sp.park.empty() ? "" : " (" + sp.park + ")");
            long long age = sp.epoch > 0 ? std::max<long long>(0, (long long)time(nullptr) - sp.epoch) / 60 : -1;
            std::string when = age < 0 ? "" : age == 0 ? tr("just now") : trp("{n} minute ago", "{n} minutes ago", age);
            std::string by = sp.spotter.empty() ? tr(adif::spotSourceName(sp.source))
                                                : trf("by {spotter} ({source})", {{"spotter", sp.spotter},
                                                                                  {"source", tr(adif::spotSourceName(sp.source))}});
            std::string log = inLog(sp);
            if (sp.hearer) {  // Who hears: this station heard the one chosen (the spotter, turned around)
                std::string text = trf("{call} heard {station} on {what}, {when} ({source}); {log}.",
                                       {{"call", sp.activator}, {"station", sp.spotter}, {"what", what}, {"when", when},
                                        {"source", tr(adif::spotSourceName(sp.source))}, {"log", log}});
                if (sp.hasSnr) text += " " + trf("Its report: {snr}.", {{"snr", adif::spotSnr(sp)}});
                return text + fromHome(ms.lat, ms.lon);
            }
            if (sp.heardMe)  // PSKReporter: your own signal, and the stations that heard it
                return trp("Your signal ({call}) on {what}, {when}: heard by {n} station (PSKReporter).",
                           "Your signal ({call}) on {what}, {when}: heard by {n} stations (PSKReporter).", (long long)ms.heard.size(),
                           {{"call", sp.activator}, {"what", what}, {"when", when}}) +
                       fromHome(ms.lat, ms.lon);
            std::string text = trf("{call} on {what}{ref}, spotted {when} {by}; {log}.",
                                   {{"call", sp.activator}, {"what", what}, {"ref", ref}, {"when", when}, {"by", by}, {"log", log}});
            if (sp.hasSnr) text += " " + trf("Signal report {snr}.", {{"snr", adif::spotSnr(sp)}});
            if (ms.heard.size() > 1)
                text += " " + trp("Heard by {n} spotter.", "Heard by {n} spotters.", (long long)ms.heard.size());
            if (!sp.comments.empty()) text += " \u201c" + sp.comments + "\u201d";
            return text + fromHome(ms.lat, ms.lon);
        }
        case ADIFMapHit::Spotter: {
            if (h.index >= mw.view.spotters.size()) break;
            const ADIFMapSpotter &st = mw.view.spotters[h.index];
            // The stations it heard, newest first.
            std::string list;
            for (size_t n = 0; n < st.spots.size() && n < 6; ++n) {
                const adif::Spot &sp = mw.view.spots[st.spots[n]].spot;
                list += (list.empty() ? "" : ", ") + sp.activator + " " + sp.band;
            }
            if (st.spots.size() > 6) list += ", +" + std::to_string(st.spots.size() - 6);
            // Who hears: the station chosen, and the stations that heard it (the reports turned around).
            if (!st.spots.empty() && mw.view.spots[st.spots[0]].spot.hearer)
                return trp("{call}: heard by {n} station: {list}.", "{call}: heard by {n} stations: {list}.", (long long)st.spots.size(),
                           {{"call", st.call}, {"list", list}}) +
                       fromHome(st.lat, st.lon);
            std::string text = trp("{call}, a spotter: heard {n} station: {list}.", "{call}, a spotter: heard {n} stations: {list}.",
                                   (long long)st.spots.size(), {{"call", st.call}, {"list", list}});
            if (st.call.size() > 2 && st.call.compare(st.call.size() - 2, 2, "-#") == 0)
                text += " " + tr("A Reverse Beacon Network skimmer.");
            return text + fromHome(st.lat, st.lon);
        }
        case ADIFMapHit::Empty: return trf("{square}: no QSOs.", {{"square", h.square}}) + where;
        case ADIFMapHit::InHand: {
            const ADIFMapInHand &c = mw.view.inHand;
            return c ? describeInHand(c) + fromHome(c.place.lat, c.place.lon) : "";
        }
        case ADIFMapHit::Satellite: {
            if (h.index >= mw.view.satellites.size()) break;
            const ADIFMapSatellite &s = mw.view.satellites[h.index];
            const std::string here = satelliteFromHere(s);
            return trf("{name}, a satellite {height} up", {{"name", s.name}, {"height", roundDistance(s.heightKm)}}) + (here.empty() ? "" : ": " + here) + "." +
                   (s.inactive ? " " + tr("Not active") + "." : "");
        }
        case ADIFMapHit::None: break;
    }
    return "";
}

void fillViewList();
void showListKind(int kind);

#pragma mark - The list and the information box

// That kind of thing: a park while the list shows parks, a spot or spotter while it shows spots, a contact or square while it shows
// contacts, a DXCC entity while it shows DXCC. A choice made from the list itself leaves the list as it is.
void showList(const std::vector<size_t> &qsos, ADIFMapHit::Kind kind) {
    mw.listed = qsos;
    mw.listPage[0] = 0;
    NSInteger shown = mw.listKind.selectedSegment;
    if (kind == ADIFMapHit::Satellite && !mw.choosingFromList) {  // no QSOs of its own: its row in the Satellites tab
        mw.pageToChosen = true;
        return showListKind(kListSatellites);
    }
    bool same = (shown == 2 && kind == ADIFMapHit::Pota) || (shown == 3 && (kind == ADIFMapHit::Spot || kind == ADIFMapHit::Spotter)) ||
                (shown == 1 && (kind == ADIFMapHit::Contact || kind == ADIFMapHit::Square)) || (shown == kListDxcc && kind == ADIFMapHit::Dxcc) ||
                (shown == kListSatellites && kind == ADIFMapHit::Satellite);
    if (!qsos.empty() && !mw.choosingFromList && !same) {
        if (shown != kListSelected) mw.listBackKind = (int)shown;  // Back to it
        showListKind(0);
    } else {
        fillViewList();
    }
}

// What a spot means for the log, in words: "new DXCC: Japan", "new band for Germany (17m)",
// "Germany worked on 40m"; and "new park" for a POTA park not hunted.
static std::string spotNeedLine(const adif::SpotStatus &st, const std::string &band) {
    std::string out;
    switch (st.need) {
        case adif::SpotNeed::NewDxcc: out = trf("new DXCC: {entity}", {{"entity", st.entity}}); break;
        case adif::SpotNeed::NewBand: out = trf("new band for {entity} ({band})", {{"entity", st.entity}, {"band", band}}); break;
        case adif::SpotNeed::NewMode: out = trf("new mode on {band} for {entity}", {{"entity", st.entity}, {"band", band}}); break;
        case adif::SpotNeed::Worked: out = trf("{entity} worked on {band}, not confirmed", {{"entity", st.entity}, {"band", band}}); break;
        case adif::SpotNeed::Confirmed: out = trf("{entity} confirmed on {band}", {{"entity", st.entity}, {"band", band}}); break;
        default: break;
    }
    if (st.newPark) out += (out.empty() ? "" : "; ") + tr("new park");
    return out;
}

// A spot's rows, or a spotter's (the other null).
static std::vector<ADIFInfoRow> infoRows(const ADIFMapSpot *spot, const ADIFMapSpotter *spotter) {
    std::vector<ADIFInfoRow> rows;
    auto row = [&](const char *label, const std::string &value) {
        if (!value.empty()) rows.push_back({tr(label), value, false});
    };
    long long now = (long long)time(nullptr);
    const adif::CountryTable *countries = &ADIFCountries();
    auto position = [&](double lat, double lon, const std::string &from) {
        char b[64];
        snprintf(b, sizeof b, "%.2f\u00B0 %c, %.2f\u00B0 %c", std::fabs(lat), lat >= 0 ? 'N' : 'S', std::fabs(lon), lon >= 0 ? 'E' : 'W');
        std::string how = from == "grid"           ? tr("from its grid")
                          : from == "country data" ? tr("the country's, from the country data")
                          : from == "spot"         ? tr("from the spot")
                                                   : "";
        row(N_("Position"), std::string(b) + (how.empty() ? "" : " (" + how + ")"));
    };
    auto country = [&](const std::string &call) {
        adif::CountryInfo ci;
        if (!countries->lookup(adif::spotterCall(call), &ci)) return;
        row(N_("Country"), ci.name + " (DXCC " + std::to_string(ci.dxcc) + ")");
        row(N_("Continent"), ci.continent);
        row(N_("Zones"), trf("CQ {cq}, ITU {itu}", {{"cq", std::to_string(ci.cq)}, {"itu", std::to_string(ci.itu)}}));
    };
    auto distance = [&](double lat, double lon, bool rough) {  // rough: from the country's centre, the spot giving no place
        double hlat, hlon;
        if (mw.home.empty() || !adif::gridToLatLon(mw.home, &hlat, &hlon)) return;
        char bearing[16];
        snprintf(bearing, sizeof bearing, "%.0f", adif::initialBearing(hlat, hlon, lat, lon));
        std::string km = std::to_string(std::lround(adif::greatCircleKm(hlat, hlon, lat, lon)));
        row(N_("Distance"), rough ? trf("about {km} km at {bearing}\u00B0 from {home} (to its country's centre: the spot gives no grid)",
                                        {{"km", km}, {"bearing", bearing}, {"home", mw.home}})
                                  : trf("{km} km at {bearing}\u00B0 from {home}", {{"km", km}, {"bearing", bearing}, {"home", mw.home}}));
    };
    auto heard = [&](const std::string &call, bool hasSnr, int snr, long long epoch) {
        std::string s = call;
        if (hasSnr) {
            char db[16];
            snprintf(db, sizeof db, "   %+d dB", snr);
            s += db;
        }
        std::string age = adif::spotAge(epoch, now);
        return age.empty() ? s : s + "   " + age;
    };
    // A list, the first row labelled, at most 15 rows and then how many more.
    auto list = [&](const char *label, const std::vector<std::string> &items) {
        for (size_t i = 0; i < items.size() && i < 15; ++i) rows.push_back({i ? "" : tr(label), items[i], false});
        if (items.size() > 15) rows.push_back({"", trf("and {n} more", {{"n", std::to_string(items.size() - 15)}}), false});
    };
    if (spot) {
        const ADIFMapSpot &ms = *spot;
        const adif::Spot &sp = ms.spot;
        // In the order you work a station: what to tune, why it's worth it, what to log (its
        // park), how fresh the spot is, where to point; then whether you have it, the facts of
        // the place, and who heard it.
        rows.push_back({sp.heardMe  ? trf("{call}: your signal", {{"call", sp.activator}})
                        : sp.hearer ? trf("{call}: heard {station}", {{"call", sp.activator}, {"station", sp.spotter}})
                                    : sp.activator,
                        "", true});
        row(N_("Frequency"), sp.khz.empty() ? "" : sp.khz + " kHz");
        row(N_("Mode"), sp.mode);
        row(N_("Band"), sp.band);
        if (!sp.heardMe) row(N_("For this log"), spotNeedLine(ms.status, sp.band));
        // Spothole keeps where it had the spot from (Cluster, RBN, POTA...) where POTA keeps the location.
        bool via = sp.source == adif::SpotSource::Spothole && !sp.location.empty();
        std::string refs;
        for (const std::string &r : sp.refs) refs += (refs.empty() ? "" : ", ") + r;
        if (refs.empty()) refs = sp.reference;
        if (!refs.empty()) row(N_("Reference"), sp.program.empty() ? refs : sp.program + " " + refs);
        row(N_("Name"), sp.park);
        if (!via && sp.location != sp.program) row(N_("Location"), sp.location);
        std::string age = adif::spotAge(sp.epoch, now);
        if (!sp.time.empty()) row(sp.hearer ? N_("Heard") : N_("Spotted"), sp.time + " UTC" + (age.empty() ? "" : " (" + age + ")"));
        row(N_("Comment"), sp.comments);
        row(N_("Signal report"), adif::spotSnr(sp));
        distance(ms.lat, ms.lon, ms.rough);
        if (!sp.heardMe) row(N_("In this log"), inLog(sp));
        row(N_("Grid"), sp.grid);
        country(sp.activator);
        position(ms.lat, ms.lon, adif::spotPlace(sp, countries).from);
        row(N_("Source"), tr(adif::spotSourceName(sp.source)) + (via ? " (" + sp.location + ")" : ""));
        std::vector<std::string> by;
        for (const ADIFSpotHeard &hd : ms.heard) by.push_back(heard(hd.call, hd.hasSnr, hd.snr, hd.epoch));
        list(sp.hearer ? N_("It heard") : N_("Heard by"), by);
    } else if (spotter) {
        const ADIFMapSpotter &st = *spotter;
        rows.push_back({st.call, "", true});
        if (st.call.size() > 2 && st.call.compare(st.call.size() - 2, 2, "-#") == 0) row(N_("Station"), tr("A Reverse Beacon Network skimmer."));
        std::string grid, from = "country data";
        std::vector<std::string> items;
        for (size_t k : st.spots) {
            const ADIFMapSpot &ms = mw.view.spots[k];
            for (const ADIFSpotHeard &hd : ms.heard) {
                if (adif::spotterCall(hd.call) != adif::spotterCall(st.call)) continue;
                std::string what = ms.spot.activator + " " + ms.spot.band + (ms.spot.mode.empty() ? "" : " " + ms.spot.mode);
                items.push_back(heard(what, hd.hasSnr, hd.snr, hd.epoch));
                break;
            }
            if (grid.empty() && adif::spotterCall(ms.spot.spotter) == adif::spotterCall(st.call)) {
                grid = ms.spot.spotterGrid;
                from = adif::spotterPlace(ms.spot, countries).from;
            }
        }
        row(N_("Grid"), grid);
        position(st.lat, st.lon, from);
        country(st.call);
        distance(st.lat, st.lon, grid.empty());
        list(N_("Heard"), items);
    }
    return rows;
}

std::vector<ADIFInfoRow> spotInfo(const ADIFMapSpot &spot) { return infoRows(&spot, nullptr); }

std::vector<ADIFInfoRow> spotInfo(const ADIFMapHit &h) {
    if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) return infoRows(&mw.view.spots[h.index], nullptr);
    if (h.kind == ADIFMapHit::Spotter && h.index < mw.view.spotters.size()) return infoRows(nullptr, &mw.view.spotters[h.index]);
    return {};
}

void showListRow(const ADIFMapHit &h);

#pragma mark - Something chosen

static void (^gStationChosen)(const std::string &call, const std::string &band) = nil;  // setStationChosenHandler's

void setStationChosenHandler(void (^handler)(const std::string &call, const std::string &band)) { gStationChosen = handler; }

void selected(const ADIFMapHit &h) {
    if (h.kind != mw.markedFor.kind || h.index != mw.markedFor.index) mw.markedDxcc = 0;  // something else chosen: its own row
    std::vector<size_t> qsos;
    if (h.kind == ADIFMapHit::Square) qsos = mw.data.squares[h.index].qsoIndex;
    else if (h.kind == ADIFMapHit::Dxcc) qsos = mw.dxcc[h.index].qsos;
    else if (h.kind == ADIFMapHit::Contact) qsos = mw.view.contacts[h.index].qsos;
    else if (h.kind == ADIFMapHit::Area) {
        const adif::AreaIndex &index = adif::areaIndex(layerOverlay(h.layer));
        if (h.index < index.size()) qsos = [mw.view areaQsos:h.layer name:index.area(h.index).name];
    } else if (h.kind == ADIFMapHit::Iota && h.index < ADIFIotaGroups().size()) qsos = [mw.view iotaQsos:ADIFIotaGroups()[h.index].ref];
    else if (h.kind == ADIFMapHit::Pota && h.index < ADIFPotaParks().size()) {
        ADIFParkWork w = [mw.view parkWork:ADIFPotaParks().parks()[h.index].ref];
        qsos = w.hunted;
        for (size_t qi : w.activated)
            if (std::find(qsos.begin(), qsos.end(), qi) == qsos.end()) qsos.push_back(qi);
    }
    else if (h.kind == ADIFMapHit::Park)
        for (const adif::MapPark &p : mw.data.parks)
            if (p.reference == mw.data.parks[h.index].reference && p.program == mw.data.parks[h.index].program) qsos.push_back(p.qso);
    showList(qsos, h.kind);
    mw.useSpot.hidden = h.kind != ADIFMapHit::Spot && h.kind != ADIFMapHit::Satellite;
    mw.useSpot.toolTip = h.kind == ADIFMapHit::Satellite
                             ? T(@"Fill New QSO for this satellite: PROP_MODE SAT, its name, SAT_MODE, both bands, and an FM satellite's frequencies")
                             : [T(@"Fill New QSO with the spot chosen on the map: its call, frequency, band, mode and reference")
                                   stringByAppendingString:@"  (\u2318\u21A9)"];
    mw.viewQso.hidden = qsos.size() != 1;  // one QSO chosen: its record, a click away
    showWatchButton(h);
    showSatelliteButtons(h);
    fillBandConditions();  // the chosen spot's band
    mw.centerButton.enabled = h.kind != ADIFMapHit::None;
    mw.centerButton.hidden = h.kind == ADIFMapHit::None;
    mw.actions.needsLayout = YES;
    [mw.view setInfo:h.kind == ADIFMapHit::Spot || h.kind == ADIFMapHit::Spotter ? spotInfo(h) : std::vector<ADIFInfoRow>{}];
    mw.chosen = h.kind == ADIFMapHit::None ? "" : describe(h) + (qsos.empty() ? "" : " " + tr("Double-click a QSO to go to it in the log."));
    mw.chosenHit = h;
    showContact(h, mw.chosen.empty() ? idleStatus() : mw.chosen);
    showListRow(h);
    if (h.kind == ADIFMapHit::Spot && !mw.choosingStation && gStationChosen && h.index < mw.view.spots.size())
        gStationChosen(mw.view.spots[h.index].spot.activator, mw.view.spots[h.index].spot.band);  // the Spots panel chooses it too
}

#pragma mark - Awards and the situation

// History's Awards: how far the log (as the filters keep it) is toward the awards whose rules were read from their sponsors
// (2026-10-24): a goal where the rules say one, counting the confirmations they accept; else a count of what there is to work. A
// name shows its layer.
static void fillAwards() {
    if (!mw.awardsHost) return;
    for (NSView *v in [mw.awardsHost.subviews copy]) [v removeFromSuperview];
    mw.awardsSection.hidden = onAir() || mw.data.qsos.empty();
    if (mw.awardsSection.hidden) return;
    const int kCardLotw = 1 | 2, kAny = 1 | 2 | 4;
    auto byAccepted = [](const adif::MapQso &q, int accept) {
        return ((accept & 1) && q.byCard) || ((accept & 2) && q.byLotw) || ((accept & 4) && q.byEqsl);
    };
    struct Award {
        std::string name;
        size_t have = 0, goal = 0, total = 0;  // goal 0: no award goal shown, only a count (of total, when known)
        std::string tip;
        int layer = -1;  // the Quick View its name shows
    };
    std::vector<Award> awards;
    // ARRL DXCC: 100 current entities, by LoTW or paper card (eQSL not accepted); 340 current entities.
    size_t dxcc = 0;
    for (const ADIFMapEntity &e : mw.dxcc)
        dxcc += std::any_of(e.qsos.begin(), e.qsos.end(),
                            [&](size_t i) { return i < mw.data.qsos.size() && byAccepted(mw.data.qsos[i], kCardLotw); });
    awards.push_back({"DXCC", dxcc, 100, 340,
                      tr("ARRL DXCC: 100 current entities confirmed by LoTW or a QSL card (eQSL isn't accepted), of 340 (arrl.org/dxcc-rules, read "
                         "2026-10-24)"),
                      kLayerCountries});
    // ARRL WAS: all 50 states, by LoTW or an original card.
    awards.push_back({"WAS", [mw.view workedCount:kLayerStates accepting:kCardLotw].second, 50, 50,
                      tr("ARRL Worked All States: all 50 states confirmed by LoTW or a QSL card; DC counts for Maryland, 60m doesn't count "
                         "(arrl.org/was, read 2026-10-24)"),
                      kLayerStates});
    // WAZ: all 40 CQ zones (managed by N4BAA since 2022: n4baa.com, read 2026-10-24).
    awards.push_back({"WAZ", [mw.view workedCount:kLayerCq accepting:kAny].second, 40, 40,
                      tr("Worked All Zones: all 40 CQ zones confirmed (managed by N4BAA since 2022; check its rules for the confirmations it "
                         "accepts: n4baa.com, read 2026-10-24)"),
                      kLayerCq});
    // ARRL VUCC: 100 grid squares on 6m, and on 2m, by LoTW or card (a VHF and up award).
    for (const char *band : {"6m", "2m"}) {
        std::set<std::string> worked, confirmed;
        for (const adif::MapQso &q : mw.data.qsos) {
            if (strcasecmp(q.band.c_str(), band) != 0 || q.grid.size() < 4 || adif::isPlaceholderGrid(q.grid)) continue;
            std::string g = q.grid.substr(0, 4);
            for (char &c : g) c = (char)toupper((unsigned char)c);
            worked.insert(g);
            if (byAccepted(q, kCardLotw)) confirmed.insert(g);
        }
        if (worked.empty()) continue;  // only for a band in the log
        awards.push_back({trf("VUCC {band}", {{"band", band}}), confirmed.size(), 100, 0,
                          trf("ARRL VUCC on {band}: 100 grid squares confirmed by LoTW or a QSL card, from within 200 km (arrl.org/vucc, read "
                              "2026-10-24)",
                              {{"band", band}}),
                          kLayerSquares});
    }
    // US counties: MARAC's USA-CA award (its sponsor since November 2024) counts worked counties, on its honour system.
    awards.push_back({tr("US counties"), [mw.view workedCount:kLayerCounties].first, 0, 3077,
                      tr("US counties worked, of 3,077; MARAC's USA-CA award (sponsor since November 2024) counts them on its honor system "
                         "(marac.org, read 2026-10-24)"),
                      kLayerCounties});
    std::set<std::string> continents;
    for (const adif::MapQso &q : mw.data.qsos)
        if (q.confirmed && !q.areas.cont.empty() && q.areas.cont != "AN") continents.insert(q.areas.cont);
    awards.push_back({tr("Continents"), continents.size(), 0, 6, tr("The continents (AF, AS, EU, NA, OC, SA) you have a confirmed QSO with"), -1});
    if (!ADIFIotaGroups().empty())
        awards.push_back({tr("IOTA groups"), [mw.view workedCount:kLayerIota].second, 0, ADIFIotaGroups().size(),
                          tr("IOTA groups confirmed, of those in IOTA's list"), kLayerIota});
    std::set<std::string> hunted;
    for (const adif::MapQso &q : mw.data.qsos) hunted.insert(q.potaHunted.begin(), q.potaHunted.end());
    if (!hunted.empty())
        awards.push_back({tr("POTA parks hunted"), hunted.size(), 0, ADIFPotaParks().size(),
                          tr("The POTA parks you have QSOs with (hunted)"), kLayerPota});
    NSGridView *g = [NSGridView gridViewWithNumberOfColumns:3 rows:0];
    g.rowSpacing = 4;
    g.columnSpacing = 10;
    g.identifier = @"map.awards";
    for (const Award &a : awards) {
        NSButton *name = [NSButton buttonWithTitle:ADIFString(a.name) target:nil action:nil];
        name.bordered = NO;
        name.alignment = NSTextAlignmentLeft;
        name.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1];
        name.contentTintColor = a.layer >= 0 ? NSColor.linkColor : NSColor.labelColor;
        name.toolTip = ADIFString(a.tip);
        if (a.layer >= 0) {
            int view = historyViewOf(a.layer);
            ADIFOnAction(name, ^{ chooseQuickView(view); });
        } else {
            name.enabled = NO;
        }
        std::string count =
            ADIFCount(a.have) + (a.goal ? " / " + ADIFCount(a.goal) : a.total ? " " + trf("of {n}", {{"n", ADIFCount(a.total)}}) : "");
        NSTextField *n = [NSTextField labelWithString:ADIFString(count)];
        n.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightMedium);
        n.alignment = NSTextAlignmentRight;
        n.toolTip = name.toolTip;
        NSProgressIndicator *bar = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect];
        bar.style = NSProgressIndicatorStyleBar;
        bar.indeterminate = NO;
        bar.controlSize = NSControlSizeSmall;
        bar.minValue = 0;
        bar.maxValue = (double)std::max<size_t>(1, a.goal ? a.goal : a.total);
        bar.doubleValue = std::min<double>((double)a.have, bar.maxValue);
        bar.toolTip = name.toolTip;
        NSLayoutConstraint *wide = [bar.widthAnchor constraintEqualToConstant:70];  // narrower before the words are cut
        wide.priority = NSLayoutPriorityDefaultLow;
        wide.active = YES;
        [bar.widthAnchor constraintGreaterThanOrEqualToConstant:24].active = YES;
        // A panel narrower than the rows: the bars give way first, then the names, the counts last. (Were the names and the
        // counts alike, AppKit would choose between them as the window's constraints happened to be made.)
        [name setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [n setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 2 forOrientation:NSLayoutConstraintOrientationHorizontal];
        bar.hidden = !a.goal && !a.total;
        [g addRowWithViews:@[ name, n, bar ]];
    }
    for (NSInteger r = 0; r < g.numberOfRows; ++r) [g rowAtIndex:r].yPlacement = NSGridCellPlacementCenter;
    g.translatesAutoresizingMaskIntoConstraints = NO;
    [mw.awardsHost addSubview:g];
    [NSLayoutConstraint activateConstraints:@[
        [g.topAnchor constraintEqualToAnchor:mw.awardsHost.topAnchor], [g.bottomAnchor constraintEqualToAnchor:mw.awardsHost.bottomAnchor],
        [g.leadingAnchor constraintEqualToAnchor:mw.awardsHost.leadingAnchor],
        [g.trailingAnchor constraintLessThanOrEqualToAnchor:mw.awardsHost.trailingAnchor]  // the bars give way first
    ]];
}

void showSituation() {
    if (!mw.situation) return;
    mw.situation.stringValue = ADIFString(mw.summary);  // the whole of it, as the rows' tooltip
    std::string today = utcNow("%Y%m%d");
    adif::LogGlance g = adif::logGlance(mw.data.qsos, mw.shownWorked, today);  // the QSOs the filters keep, their entities too
    // The log at a glance: a row a layer, how many you worked and confirmed; its name shows that
    // layer in History. Then today's QSOs, and those the map can't place.
    for (NSView *v in [mw.statHost.subviews copy]) [v removeFromSuperview];
    NSGridView *stats = [NSGridView gridViewWithNumberOfColumns:3 rows:0];  // afresh: a row with merged cells can't be removed
    stats.rowSpacing = 3;
    stats.columnSpacing = 14;
    stats.identifier = @"map.stats";
    auto number = [](const std::string &text, bool head) {
        NSTextField *f = [NSTextField labelWithString:ADIFString(text)];
        f.font = head ? [NSFont systemFontOfSize:NSFont.smallSystemFontSize - 1 weight:NSFontWeightMedium]
                      : theme::digits(NSFont.smallSystemFontSize + 1, NSFontWeightMedium);
        f.textColor = head ? theme::faint() : NSColor.labelColor;
        f.alignment = NSTextAlignmentRight;
        // A panel narrower than the rows: the names give way before the numbers and their heads, as the Awards card's do.
        [f setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 2 forOrientation:NSLayoutConstraintOrientationHorizontal];
        return f;
    };
    [stats addRowWithViews:@[ [NSGridCell emptyContentView], number(tr("Worked"), true), number(tr("Confirmed"), true) ]];
    auto statRow = [&](const std::string &label, NSView *worked, NSView *confirmed, NSInteger view) {
        NSButton *b = [NSButton buttonWithTitle:ADIFString(label) target:nil action:nil];
        b.bordered = NO;
        b.alignment = NSTextAlignmentLeft;
        b.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1];
        b.contentTintColor = view >= 0 ? NSColor.linkColor : theme::faint();
        [b setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        b.identifier = [NSString stringWithFormat:@"map.stat.%ld", (long)stats.numberOfRows - 1];
        b.toolTip = view >= 0 ? T(@"Show this layer in Log History") : mw.situation.stringValue;
        if (view >= 0) ADIFOnAction(b, ^{
            if (onAir()) switchWorkflow(0);
            chooseQuickView(view);
        });
        else b.enabled = NO;
        [stats addRowWithViews:@[ b, worked ?: [NSGridCell emptyContentView], confirmed ?: [NSGridCell emptyContentView] ]];
    };
    size_t squaresConfirmed = 0, dxccConfirmed = 0;
    for (const adif::MapSquare &sq : mw.data.squares) squaresConfirmed += sq.confirmed;
    for (const ADIFMapEntity &e : mw.dxcc) dxccConfirmed += e.confirmed;
    std::pair<size_t, size_t> states = [mw.view workedCount:kLayerStates], parks = [mw.view workedCount:kLayerPota];
    statRow(tr("Grid squares"), number(ADIFCount(mw.data.squares.size()), false), number(ADIFCount(squaresConfirmed), false),
            historyViewOf(kLayerSquares));
    statRow(tr("DXCC entities"), number(ADIFCount(mw.dxcc.size()), false), number(ADIFCount(dxccConfirmed), false), historyViewOf(kLayerCountries));
    statRow(tr("US states"), number(ADIFCount(states.first), false), number(ADIFCount(states.second), false), historyViewOf(kLayerStates));
    statRow(tr("POTA parks"), number(ADIFCount(parks.first), false), number(ADIFCount(parks.second), false), historyViewOf(kLayerPota));
    auto spanning = [&](const std::string &text) {  // across both columns
        NSTextField *f = number(text, false);
        f.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1];
        f.textColor = theme::faint();
        return f;
    };
    statRow(tr("Today"), spanning(g.today ? plural(g.today, "QSO") : tr("no QSOs yet")), nil, -1);
    [stats mergeCellsInHorizontalRange:NSMakeRange(1, 2) verticalRange:NSMakeRange(stats.numberOfRows - 1, 1)];
    if (mw.data.withoutGrid) {
        statRow(tr("No grid"), spanning(plural(mw.data.withoutGrid, "QSO")), nil, -1);
        [stats mergeCellsInHorizontalRange:NSMakeRange(1, 2) verticalRange:NSMakeRange(stats.numberOfRows - 1, 1)];
    }
    for (NSInteger r = 0; r < stats.numberOfRows; ++r) [stats rowAtIndex:r].yPlacement = NSGridCellPlacementCenter;
    stats.translatesAutoresizingMaskIntoConstraints = NO;
    [mw.statHost addSubview:stats];
    [NSLayoutConstraint activateConstraints:@[
        [stats.topAnchor constraintEqualToAnchor:mw.statHost.topAnchor], [stats.bottomAnchor constraintEqualToAnchor:mw.statHost.bottomAnchor],
        [stats.leadingAnchor constraintEqualToAnchor:mw.statHost.leadingAnchor],
        [stats.trailingAnchor constraintLessThanOrEqualToAnchor:mw.statHost.trailingAnchor]
    ]];
    std::string line;
    if (!g.today) line = tr("Today (UTC): no QSOs yet.");
    else {
        std::string bands;
        for (const std::string &b : g.todayBands) bands += (bands.empty() ? "" : ", ") + b;
        std::string time = g.lastTime.substr(0, 5);  // "08:54": written already (adif::displayTime), its seconds left out
        line = trp("Today (UTC): {n} QSO (CW {cw}, phone {phone}, data {data}) on {bands}; the last at {time}, {call}.",
                   "Today (UTC): {n} QSOs (CW {cw}, phone {phone}, data {data}) on {bands}; the last at {time}, {call}.", (long long)g.today,
                   {{"cw", std::to_string(g.todayModes[0])}, {"phone", std::to_string(g.todayModes[1])}, {"data", std::to_string(g.todayModes[2])},
                    {"bands", bands}, {"time", time}, {"call", g.lastCall}});
    }
    if (g.states) line += " " + trp("{n} US state worked.", "{n} US states worked.", (long long)g.states);
    mw.today.stringValue = ADIFString(line);
    // The spots most wanted, in Hunting's order (adif_chase.h).
    for (NSView *v in [mw.wanted.arrangedSubviews copy])
        if (v != mw.wantedLabel) [mw.wanted removeView:v];
    const std::vector<ADIFMapSpot> &spots = mw.view.spots;
    std::vector<size_t> wanted;
    for (size_t k = 0; k < spots.size(); ++k)
        if (spots[k].rank > 0) wanted.push_back(k);
    std::stable_sort(wanted.begin(), wanted.end(), [&](size_t a, size_t b) { return spots[a].rank < spots[b].rank; });
    if (!mw.view.look[kLayerSpots].show)
        mw.wantedLabel.stringValue = !onAir() ? T(@"Spots: On the Air shows the stations spotted now, and which of them you need.")
                                                     : T(@"Spots: tick the Spots layer's Show for who is on the air, and which you need.");
    else if (wanted.empty())
        mw.wantedLabel.stringValue = TP(@"Wanted now: none of the {n} station spotted.",
                                        @"Wanted now: none of the {n} stations spotted.", (long long)spots.size());
    else mw.wantedLabel.stringValue = T(@"Wanted now:");
    for (size_t i = 0; i < wanted.size() && i < 6; ++i) {
        const ADIFMapSpot &ms = spots[wanted[i]];
        using R = adif::chase::Reason;
        std::string need = ms.reason == (int)R::NewDxcc || ms.reason == (int)R::NewBand
                           || ms.reason == (int)R::NewMode    ? adif::spotNeedText(ms.status.need)
                           : ms.reason == (int)R::Watched     ? tr("watched")
                           : ms.reason == (int)R::NewIota     ? tr("new IOTA")
                           : ms.reason == (int)R::Unconfirmed ? tr("to confirm")
                                                              : tr("new park");
        std::string activator = ms.spot.activator, band = ms.spot.band;
        NSButton *b = [NSButton buttonWithTitle:@"" target:nil action:nil];
        b.bordered = NO;
        NSMutableAttributedString *t = [[NSMutableAttributedString alloc]
            initWithString:ADIFString(activator)
                attributes:@{NSFontAttributeName : theme::small(NSFontWeightSemibold),
                             NSForegroundColorAttributeName : NSColor.linkColor}];
        [t appendAttributedString:[[NSAttributedString alloc] initWithString:ADIFString(" " + band + " " + need)
                                                                  attributes:@{NSFontAttributeName : theme::small(),
                                                                               NSForegroundColorAttributeName : [mw.view spotColor:ms]}]];
        b.attributedTitle = t;
        b.identifier = [NSString stringWithFormat:@"map.wanted.%zu", i];
        b.toolTip = ADIFString(spotNeedLine(ms.status, band));
        ADIFOnAction(b, ^{  // the spot (found again: the list may have changed), chosen on the map
            const std::vector<ADIFMapSpot> &now = mw.view.spots;
            for (size_t k = 0; k < now.size(); ++k)
                if (now[k].spot.activator == activator && now[k].spot.band == band) {
                    ADIFMapHit h;
                    h.kind = ADIFMapHit::Spot, h.index = k, h.square = adif::squareAt(now[k].lon, now[k].lat);
                    mw.choosingFromList = true;
                    [mw.view selectHit:h];
                    mw.choosingFromList = false;
                    return;
                }
        });
        [mw.wanted addArrangedSubview:b];
    }
    if (wanted.size() > 6) {
        NSTextField *more = [NSTextField labelWithString:TF(@"and {n} more", @{@"n" : @(wanted.size() - 6)})];
        more.font = theme::small();
        more.textColor = theme::faint();
        [mw.wanted addArrangedSubview:more];
    }
    // The busiest bands (stations spotted on each), and the sun where you are.
    std::string air;
    if (mw.view.look[kLayerSpots].show && !spots.empty() && !onAir()) {  // On the Air has Band conditions
        std::map<std::string, std::set<std::string>> byBand;
        for (const ADIFMapSpot &ms : spots)
            if (!ms.spot.band.empty()) byBand[ms.spot.band].insert(ms.spot.activator);
        std::vector<std::pair<std::string, size_t>> busy;
        for (const auto &kv : byBand) busy.emplace_back(kv.first, kv.second.size());
        std::stable_sort(busy.begin(), busy.end(), [](const auto &a, const auto &b) { return a.second > b.second; });
        std::string list;
        for (size_t i = 0; i < busy.size() && i < 6; ++i) list += (list.empty() ? "" : ", ") + busy[i].first + " " + std::to_string(busy[i].second);
        air = trf("On the air: {bands} (stations spotted).", {{"bands", list}});
    }
    double lat, lon;
    if (!mw.home.empty() && adif::gridToLatLon(mw.home, &lat, &lon)) {
        double now = (double)time(nullptr), at = 0;
        bool rising = false;
        double up = adif::solarElevation(adif::sunAt(now), lat, lon);
        std::string next;
        if (adif::nextSunCrossing(now, lat, lon, 0, &at, &rising)) {
            time_t t = (time_t)at;
            struct tm tm{};
            gmtime_r(&t, &tm);
            char hm[16];
            strftime(hm, sizeof hm, "%H:%M", &tm);
            next = rising ? trf("rises at {time} UTC", {{"time", hm}}) : trf("sets at {time} UTC", {{"time", hm}});
        }
        char deg[16];
        snprintf(deg, sizeof deg, "%.0f", std::fabs(up));
        std::string sun = up >= 0 ? trf("Sun at {grid}: up {deg}\u00B0", {{"grid", mw.home}, {"deg", deg}})
                                  : trf("Sun at {grid}: down {deg}\u00B0", {{"grid", mw.home}, {"deg", deg}});
        if (!next.empty()) sun += ", " + next;
        if (std::fabs(up) < adif::kGreyLineDegrees) sun += " " + tr("(the grey line is here)");
        air += (air.empty() ? "" : "  ") + sun + ".";
    }
    mw.air.stringValue = ADIFString(air);
    showPassesLine();
    fillAwards();
}

#pragma mark - The selected panel, made with the window

NSView *makeSelectedPanel() {
    // What VoiceOver says of a hit on the map (the selection, a point it asks about, a spot in its rotor): as the footer says it.
    mw.view.describeHit = ^NSString *(const ADIFMapHit &h) { return ADIFString(describe(h)); };
    // The panel of what was chosen: its name, what it is, its entity's bands and modes, New QSO
    // and Center; then the situation.
    mw.status = [NSTextField wrappingLabelWithString:@""];
    mw.status.identifier = @"map.status";
    mw.status.maximumNumberOfLines = 16;
    mw.status.font = theme::small();
    mw.useSpot = smallButton(@"New QSO", @"Fill New QSO with the spot chosen on the map: its call, frequency, band, mode and reference",
                             ^{ useSelectedSpot(); });
    mw.useSpot.image = [NSImage imageWithSystemSymbolName:@"plus.circle" accessibilityDescription:nil];
    mw.useSpot.imagePosition = NSImageLeading;
    mw.useSpot.bezelColor = NSColor.systemGreenColor;
    mw.useSpot.keyEquivalent = @"";
    mw.useSpot.identifier = @"map.spots.use";
    mw.useSpot.toolTip = [mw.useSpot.toolTip stringByAppendingString:@"  (\u2318\u21A9)"];
    mw.useSpot.hidden = YES;
    mw.slots = [NSTextField wrappingLabelWithString:@""];
    mw.slots.identifier = @"map.contact.slots";
    mw.slots.maximumNumberOfLines = 4;
    mw.slots.toolTip = T(@"This station's DXCC entity in your log: its bands and modes, green confirmed, orange worked, grey not yet; and "
                         @"your QSOs with the call");
    auto small = [](NSString *ident, NSInteger lines) {
        NSTextField *f = [NSTextField wrappingLabelWithString:@""];
        f.identifier = ident;
        f.maximumNumberOfLines = lines;
        f.font = theme::small();
        return f;
    };
    mw.situation = small(@"map.situation", 8);
    mw.situation.hidden = YES;  // the rows say it (and it is their tooltip)
    mw.today = small(@"map.today", 4);
    mw.today.hidden = YES;      // a row says it
    mw.statHost = [[NSView alloc] initWithFrame:NSZeroRect];
    mw.air = small(@"map.air", 4);
    mw.passesLine = small(@"map.situation.passes", 8);
    mw.passesLine.hidden = YES;
    mw.wantedLabel = [NSTextField wrappingLabelWithString:@""];
    mw.wantedLabel.font = theme::small();
    mw.wanted = [NSStackView stackViewWithViews:@[ mw.wantedLabel ]];
    mw.wanted.orientation = NSUserInterfaceLayoutOrientationVertical;
    mw.wanted.alignment = NSLayoutAttributeLeading;
    mw.wanted.spacing = 2;
    mw.wanted.identifier = @"map.wanted";
    mw.wanted.detachesHiddenViews = YES;
    [mw.wantedLabel.widthAnchor constraintEqualToAnchor:mw.wanted.widthAnchor].active = YES;
    mw.contactTitle = [NSTextField labelWithString:@""];
    mw.contactTitle.identifier = @"map.contact.title";
    mw.contactTitle.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 3 weight:NSFontWeightSemibold];
    mw.contactTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    mw.contactTitle.allowsDefaultTighteningForTruncation = YES;
    mw.centerButton = smallButton(@"Center", @"Centre the map on what you chose, at the zoom it has", ^{ centerChosen(); });
    mw.centerButton.image = [NSImage imageWithSystemSymbolName:@"scope" accessibilityDescription:nil];
    mw.centerButton.imagePosition = NSImageLeading;
    mw.centerButton.identifier = @"map.center";
    mw.centerButton.toolTip = [mw.centerButton.toolTip stringByAppendingString:@"  (\u2318L)"];
    mw.centerButton.enabled = NO;
    mw.centerButton.hidden = YES;
    mw.viewQso = smallButton(@"View QSO", @"This QSO's record in the log", ^{
        if (mw.listed.size() == 1) goToQso(mw.listed[0]);
    });
    mw.viewQso.image = [NSImage imageWithSystemSymbolName:@"doc.text.magnifyingglass" accessibilityDescription:nil];
    mw.viewQso.imagePosition = NSImageLeading;
    mw.viewQso.identifier = @"map.viewqso";
    mw.viewQso.hidden = YES;
    mw.watchButton = smallButton(@"Watch", @"Watch this station", ^{
        if (chosenSatellite() >= 0) return toggleSatelliteWatch(chosenSatellite());
        toggleWatch(watchTokenFor(mw.view.selectedHit));
    });
    mw.watchButton.image = [NSImage imageWithSystemSymbolName:@"star" accessibilityDescription:nil];
    mw.watchButton.imagePosition = NSImageLeading;
    mw.watchButton.identifier = @"map.watch";
    mw.watchButton.hidden = YES;
    ADIFWrapRow *actions = [[ADIFWrapRow alloc] initWithFrame:NSZeroRect];  // a second line when the panel is narrow
    actions.spacing = actions.lineSpacing = 8;
    actions.identifier = @"map.actions";
    mw.nextButton = smallButton(@"Next Opportunity",
        @"The next spot in Hunting's order: what each brings your log, weighed (\u2325\u2318G; \u2325\u21E7\u2318G the one before)",
        ^{ stepOpportunity(1); });
    mw.nextButton.image = [NSImage imageWithSystemSymbolName:@"arrow.forward.circle" accessibilityDescription:nil];
    mw.nextButton.imagePosition = NSImageLeading;
    mw.nextButton.identifier = @"map.next";
    mw.nextButton.hidden = YES;
    mw.passesButton = smallButton(@"Show Its Passes", @"When this satellite is over your station in the next 24 hours, and how high",
                                  ^{ showPassesPopover(); });
    mw.passesButton.image = [NSImage imageWithSystemSymbolName:@"clock" accessibilityDescription:nil];
    mw.passesButton.imagePosition = NSImageLeading;
    mw.passesButton.identifier = @"map.passes";
    mw.passesButton.hidden = YES;
    mw.followButton = smallButton(@"Follow", @"Keep this satellite in the middle as it moves; moving the map yourself stops it",
                                  ^{ followChosen(mw.followButton.state == NSControlStateValueOn); });
    [mw.followButton setButtonType:NSButtonTypePushOnPushOff];
    mw.followButton.image = [NSImage imageWithSystemSymbolName:@"location" accessibilityDescription:nil];
    mw.followButton.imagePosition = NSImageLeading;
    mw.followButton.identifier = @"map.follow";
    mw.followButton.hidden = YES;
    for (NSView *v in @[ mw.centerButton, mw.passesButton, mw.followButton, mw.viewQso, mw.watchButton, mw.nextButton ]) [actions addSubview:v];
    mw.actions = actions;
    mw.useSpot.controlSize = NSControlSizeLarge;  // the panel's one main action: a system push button, tinted green
    mw.useSpot.bezelStyle = NSBezelStyleRounded;
    // What kind of thing is chosen, beside its name; a line under it; its facts; why it's worth working.
    mw.chosenBadge = [NSTextField labelWithString:@""];
    mw.chosenBadge.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize - 1 weight:NSFontWeightBold];
    mw.chosenBadge.textColor = NSColor.whiteColor;
    mw.chosenBadge.wantsLayer = YES;
    mw.chosenBadge.layer.cornerRadius = 4;
    mw.chosenBadge.identifier = @"map.chosen.kind";
    mw.chosenBadge.hidden = YES;
    [mw.chosenBadge setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *titleRow = controlLine(@[ mw.contactTitle, mw.chosenBadge ]);
    titleRow.detachesHiddenViews = YES;
    mw.chosenSubtitle = [NSTextField labelWithString:@""];
    mw.chosenSubtitle.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize + 1];
    mw.chosenSubtitle.textColor = theme::faint();
    mw.chosenSubtitle.lineBreakMode = NSLineBreakByTruncatingTail;
    mw.chosenSubtitle.identifier = @"map.chosen.subtitle";
    mw.chosenFacts = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
    mw.chosenFacts.rowSpacing = 6;
    mw.chosenFacts.columnSpacing = 12;
    for (NSInteger c = 0; c < 2; ++c) [mw.chosenFacts columnAtIndex:c].xPlacement = NSGridCellPlacementLeading;
    mw.chosenFacts.identifier = @"map.chosen.facts";
    mw.chosenFacts.hidden = YES;
    mw.whyList = controlRows(@[], 5);
    NSTextField *whyCaption = [NSTextField labelWithString:T(@"Why it's interesting")];  // sentence style, as the cards' groups
    whyCaption.font = theme::small(NSFontWeightSemibold);
    NSStackView *whyStack = controlRows(@[ whyCaption, mw.whyList ], 6);
    [mw.whyList.widthAnchor constraintEqualToAnchor:whyStack.widthAnchor].active = YES;
    mw.whyBox = [[ADIFInsetBox alloc] initWithTint:NSColor.systemGreenColor];  // set apart by a green tint, not a border
    mw.whyBox.identifier = @"map.chosen.why";
    mw.whyBox.hidden = YES;
    whyStack.translatesAutoresizingMaskIntoConstraints = NO;
    [mw.whyBox addSubview:whyStack];
    [NSLayoutConstraint activateConstraints:@[
        [whyStack.topAnchor constraintEqualToAnchor:mw.whyBox.topAnchor constant:10],
        [whyStack.bottomAnchor constraintEqualToAnchor:mw.whyBox.bottomAnchor constant:-10],
        [whyStack.leadingAnchor constraintEqualToAnchor:mw.whyBox.leadingAnchor constant:12],
        [whyStack.trailingAnchor constraintEqualToAnchor:mw.whyBox.trailingAnchor constant:-12],
    ]];
    // A spot's Details: a group in Selected, closed at first (remembered).
    mw.detailsText = [NSTextField wrappingLabelWithString:@""];
    mw.detailsText.selectable = YES;
    mw.detailsText.identifier = @"map.details";
    ADIFCard *detailsSection = [[ADIFCard alloc] initWithIdentifier:@"map.details.section"
                                                              title:N(@"Details")
                                                             symbol:nil
                                                               body:mw.detailsText
                                                              level:1];
    detailsSection.header.identifier = @"map.details.toggle";
    detailsSection.hidden = YES;
    detailsSection.open = settings::mapDetailsOpen.get();
    detailsSection.onToggle = ^(BOOL open) { settings::mapDetailsOpen.set(open); };
    mw.detailsSection = detailsSection;
    mw.status.textColor = theme::faint();  // the description, under the facts
    NSButton *closeChosen = smallButton(@"Hide", @"Hide this panel (the button at the right of the header shows it again)", ^{ showPane(2, false); });
    iconOnly(closeChosen, @"xmark");
    closeChosen.bordered = NO;
    closeChosen.accessibilityLabel = T(@"Hide the selected panel");
    closeChosen.identifier = @"map.selected.close";
    // On the Air's newest spots, and View all spots.
    NSButton *allSpots = smallButton(@"View all spots →", @"The list's Spots: every station spotted in view", ^{
        mw.listKind.selectedSegment = kListSpots;
        settings::mapListKind.set(kListSpots);
        if (mw.listPanel.hidden) showPane(1, true);
        fillViewList();
    });
    allSpots.bordered = NO;
    allSpots.font = theme::small();
    allSpots.contentTintColor = NSColor.linkColor;
    allSpots.identifier = @"map.recent.all";
    mw.recentHost = [[NSView alloc] initWithFrame:NSZeroRect];
    ADIFCard *recentSection = [[ADIFCard alloc] initWithIdentifier:@"map.recent.section"
                                                             title:N(@"Recent spots")
                                                            symbol:nil
                                                              body:mw.recentHost
                                                             level:1];
    recentSection.header.identifier = @"map.recent.toggle";
    [recentSection.header addAccessory:allSpots];
    recentSection.hidden = YES;
    recentSection.open = !settings::mapRecentClosed.get();
    recentSection.onToggle = ^(BOOL open) { settings::mapRecentClosed.set(!open); };
    mw.recentSection = recentSection;
    // On the Air's Band conditions, a group in Situation (remembered).
    mw.bandLine = [NSTextField wrappingLabelWithString:@""];
    mw.bandLine.font = theme::small();
    mw.bandLine.identifier = @"map.bands.line";
    mw.bandHost = [[NSView alloc] initWithFrame:NSZeroRect];
    NSStackView *bandBody = controlRows(@[ mw.bandLine, mw.bandHost ], 6);
    mw.bandBody = bandBody;
    bandBody.identifier = @"map.bands.body";
    [mw.bandLine.widthAnchor constraintEqualToAnchor:bandBody.widthAnchor].active = YES;
    [mw.bandHost.widthAnchor constraintEqualToAnchor:bandBody.widthAnchor].active = YES;
    ADIFCard *bandSection = [[ADIFCard alloc] initWithIdentifier:@"map.bands.section"
                                                           title:N(@"Band conditions")
                                                          symbol:nil
                                                            body:bandBody
                                                           level:1];
    bandSection.header.identifier = @"map.bands.toggle";
    mw.bandCaption = bandSection.header.titleField;
    mw.bandCaption.identifier = @"map.bands.caption";
    bandSection.hidden = YES;
    bandSection.toolTip = T(@"How the bands are doing, from the spots: the stations spotted on each, those heard by spotters within 1,500 km of "
                            @"your station, and the best report they gave");
    bandSection.open = !settings::mapBandsClosed.get();
    bandSection.onToggle = ^(BOOL open) { settings::mapBandsClosed.set(!open); };
    mw.bandSection = bandSection;
    // History's award-by-award progress, in its own card.
    mw.awardsHost = [[NSView alloc] initWithFrame:NSZeroRect];
    // The panel's cards: Selected (what was chosen), Situation (the log's or the air's) and History's Awards. Each is remembered
    // open or closed.
    NSStackView *chosenBody = controlRows(@[ titleRow, mw.chosenSubtitle, mw.chosenFacts, mw.whyBox,
                                             detailsSection, mw.useSpot, actions, mw.status, mw.slots ], 6);
    for (NSView *v in @[ titleRow, mw.chosenSubtitle, mw.chosenFacts, mw.whyBox, detailsSection, mw.useSpot, actions, mw.status, mw.slots ])
        [v.widthAnchor constraintEqualToAnchor:chosenBody.widthAnchor].active = YES;
    // On a 4-point rhythm: the name with its line, then each part 12 apart, a part's own pieces 8.
    [chosenBody setCustomSpacing:2 afterView:titleRow];
    [chosenBody setCustomSpacing:12 afterView:mw.chosenSubtitle];
    [chosenBody setCustomSpacing:12 afterView:mw.chosenFacts];
    [chosenBody setCustomSpacing:8 afterView:mw.whyBox];
    [chosenBody setCustomSpacing:12 afterView:detailsSection];
    [chosenBody setCustomSpacing:8 afterView:mw.useSpot];
    [chosenBody setCustomSpacing:12 afterView:actions];
    [chosenBody setCustomSpacing:8 afterView:mw.status];
    NSStackView *situationBody = controlRows(@[ mw.statHost, mw.situation, mw.today, mw.wanted, mw.air, mw.passesLine, bandSection, recentSection ], 6);
    for (NSView *v in @[ mw.statHost, mw.situation, mw.today, mw.wanted, mw.air, mw.passesLine, bandSection, recentSection ])
        [v.widthAnchor constraintEqualToAnchor:situationBody.widthAnchor].active = YES;
    [situationBody setCustomSpacing:10 afterView:mw.air];
    NSView *chosenCard = sectionCard(@"selected", N(@"Selected"), @"scope", chosenBody);
    [mw.sectionCards[@"selected"].header addAccessory:closeChosen];
    NSView *situationCard = sectionCard(@"situation", N(@"Situation"), @"chart.bar", situationBody);
    ADIFCard *awardsCard = sectionCard(@"awards", N(@"Awards"), @"rosette", mw.awardsHost);
    awardsCard.header.identifier = @"map.awards.toggle";
    awardsCard.hidden = YES;
    awardsCard.open = !settings::mapAwardsClosed.get();
    awardsCard.onToggle = ^(BOOL open) { settings::mapAwardsClosed.set(!open); };
    mw.awardsSection = awardsCard;
    NSMutableArray<NSView *> *cards = [NSMutableArray arrayWithArray:@[ chosenCard, situationCard, awardsCard ]];
    NSStackView *selectedColumn = cardColumn(cards, &settings::mapPanelOrder);
    mw.selectedPanel = scrollingPane(selectedColumn, @"map.selected", NO);
    return mw.selectedPanel;
}

}  // namespace map
