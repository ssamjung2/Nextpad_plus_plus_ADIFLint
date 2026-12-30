// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map: the log on a world map, offline (Natural Earth's land, adif_world.h), with the spots on it On the Air. What the
// rest of the plugin asks of it: open and close it, its commands, the operating styles' control, the log changed or logged to,
// reference data downloaded, and what New QSO and Operating Aids read of its spots and opportunities. Its parts are in Panels/Map
// (MapInternal.h).
//
// Hosting:    its own window, or a frame in the one window, through its host (windowing::makeHost).
// Threading:  the main thread; the calls that read its spots check it in Debug builds (ADIF_ASSERT_MAIN).
// See:        docs/reference/map.md, "The Interactive Map".
#pragma once

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif

#import "Services/Opportunities.h"

#include "adif_tools.h"

#include <array>
#include <string>
#include <utility>
#include <vector>

namespace map {

/// The panel table's open: the Map made from its parts the first time, then shown, the log read again, the
/// spots fetched while it shows.
void cmdMap();
/// The Map On the Air (On the Air Map..., after the World Map view is chosen): showing who is on the air now.
void cmdOnAirMap();
/// At the plugin's start, before anything shows: an earlier version's DX Chase and POTA read once into On the Air, and the Map's
/// set-up following the one window's view from then on (the World Map view's, or the Operating view's: Setups.mm).
void prepare();
/// Whether the Map is open: its window, or its frame in the one window (false until it is first made).
bool mapShown();
/// The Map closed, while it shows: its window, or its frame in the console.
void closeMap();
#ifdef __OBJC__
/// Its commands added to a menu (MapCommands.mm; the panel table's `commands`): the plugin's menu's (`inFrame` false: what its keys
/// do, its toolbar's items and More's actions) or its frame's ⋯ menu's (More's actions), each enabled only while it shows.
void addCommands(NSMenu *menu, bool inFrame);
#endif
// Hunting: the spots ranked as opportunities (adif_chase.h).
/// Next Opportunity: the one after the spot chosen (the best when none is; `step` -1 the one before), chosen on the map; false
/// when there is none.
bool nextOpportunity(int step);
/// A QSO logged in New QSO: with the station spotted, the next opportunity (the station logged isn't one once the log has it).
void qsoLogged(const std::string &call);
/// What Operating Aids say while Hunting for New QSO's call (empty: the next opportunity).
std::vector<opportunities::ChaseLine> chaseLines(const std::string &call, const std::string &freqMHz, const std::string &mode);
/// The newest spot of a call on the map, in short: its first rows of the spot's information (what to tune, why it's worth having,
/// its park, how fresh), `most` of them at most, as label and value; none when it isn't spotted.
std::vector<std::pair<std::string, std::string>> spotInfoFor(const std::string &call, size_t most);
/// Where the newest spot of a call places it (and its grid, "" when the spot gives none); false when it isn't spotted, or is placed
/// only at its country.
bool spotPlaceFor(const std::string &call, double *lat, double *lon, std::string *grid);
/// Your station's grid as the Map has it: Your Station's, else the log's most used MY_GRIDSQUARE ("" none).
std::string stationHome();
/// Start Logging: the Map, once it is open, as an operating map (in the Operating set-up): On the Air, all spots of the last five
/// minutes, plain DX (no POTA parks or activators at them: the toolbar's program menu brings them back), at 2.5× about the Home View
/// you set, else about where the map is (your station when that can't be told yet).
void showForLogging();
/// The log changed or another became active: read again, while the Map shows.
void documentChanged();
/// IOTA's group list was downloaded (Settings): its layer drawn again.
void iotaGroupsChanged();
/// POTA's park list was downloaded (Settings): the parks drawn again, the park filter and the contact in hand follow.
void parkListChanged();
/// The longitudes and latitudes the Map shows (west, south, east, north), when it is open and not showing the whole world:
/// Settings → Reference Data → Offline map regions' "the area shown on the Map".
bool shownArea(std::array<double, 4> *box);
/// Map Detail regions were downloaded or removed: drawn again.
void detailChanged();
/// Where a spot's Use in New QSO sends its fields (New QSO, set up by ADIFLint.mm).
void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields));
/// Where a spot chosen on the map (by you, not by chooseStation) is told, with its call and band: the shell has the Spots panel
/// choose it (ADIFLint.mm).
void setStationChosenHandler(void (^handler)(const std::string &call, const std::string &band));
/// A station's spot on a band chosen and shown on the map (the Spots panel chose it), when the Map shows On the Air and has it; nothing
/// is told to the station-chosen handler.
void chooseStation(const std::string &call, const std::string &band);
/// The Map's own list hidden (true) while the Log Table shows the same records beside it in the console, shown again after (the
/// layout's choice of showing it stays as it was).
void setListSuppressed(bool on);
/// The panes as the console's arrangement has them now (one of your layouts chosen).
void applyPanes();
/// The QSO with this record number shown on the Map, when it is open (after New QSO logs it): listed in Selected, its square
/// chosen; chosen again when the log's own check after the write finds the same log.
void showRecord(int record);
/// Show on World Map (the Log Table's rows' menu): the Map, made and shown if it isn't, in History (your log; On the Air left), with
/// the QSO numbered `record` chosen as showRecord chooses it.
void showLogged(int record);
/// World Map of These QSOs: History with only `records` shown (the active log's QSOs the Logbook chose, else showed), found in the
/// log at each refresh, listed in Selected; the filter bar's other filters still apply, and a tag ("These 12 QSOs ✕") or Clear lets
/// them go, as another log does.
void showThese(const std::vector<adif::Record> &records);

}  // namespace map
