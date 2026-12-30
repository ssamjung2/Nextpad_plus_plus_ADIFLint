// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panel table (Panels.h's all()): every operating panel's entry, the shell's as it names each panel's module; and QSO Details
// opened for New QSO's contact (adifhost::openQsoDetails).
//
// Identifiers: each panel's id (adif_layout.h; stored in the layouts: never renamed).
// See:         docs/design/WINDOWING_ARCHITECTURE.md, 10.6 "Adding a surface".
#import "Windowing/Panels.h"

#import "Panels/Spots/ActivationsSpots.h"
#import "Panels/Clocks/Clocks.h"
#import "Panels/QsoDetails/QsoDetails.h"
#import "Panels/StaticMap/StaticMap.h"
#import "Panels/SyncActivity/SyncActivity.h"
#import "Foundation/L10n.h"
#import "Panels/LogTable/LogTable.h"
#import "Panels/Map/Map.h"
#import "Panels/Qso/NewQso.h"
#import "Foundation/PluginHost.h"
#import "Settings/SettingsWindow.h"
#include "adif_layout.h"

#include <iterator>

namespace {

// How a panel closes when its module has only a toggle (the panel table's close).
void closeNewQso() {
    if (adifhost::newQsoShown()) adifhost::toggleNewQso();
}
void closeLogTable() {
    if (logtable::shown()) logtable::toggle();
}
void closeSpots() {
    if (activationsspots::shown()) activationsspots::toggle();
}
void closeStaticMap() {
    if (staticmap::shown()) staticmap::toggle();
}
void closeQsoDetails() {
    if (qsodetails::shown()) qsodetails::toggle();
}

}  // namespace

namespace panels {

const std::vector<Spec> &all() {
    // Each least size keeps its frame large enough to use; longer content scrolls inside its frame. Its own window's least size is
    // what its content needs there (the Map's is set by its module, as it follows its panes). Each panel with settings of its own
    // names Settings' page for them (its frame's "{Panel} Settings..."): QSO, Station & Profiles; the Map, Map Display; Activations &
    // Spots, Spot Sources; Sync Activity, Sync. The others have none (“Elmer” Operating Aids' own settings have no page).
    static const Spec table[] = {
        {adif::layout::kNewQso, N(@"QSO"), @"square.and.pencil", N(@"QSO: log a contact (on while it shows; click again to close it)"), 0, true,
         {420, 300}, NSZeroSize, {420, 260}, adifhost::newQsoShown, newqso::openPanel, closeNewQso, nil, "station", false},
        {adif::layout::kLogTable, N(@"Log Table"), @"tablecells",
         N(@"The log as a table: sort, search and edit its QSOs (on while it shows; click again to close it)"), 1, true,
         {380, 240}, NSZeroSize, {520, 320}, logtable::shown, logtable::open, closeLogTable, nil, nullptr, false, logtable::addCommands},
        // Room under its filter bar (its groups wrap below this width), header and footer for the zoom
        // buttons; and for its list under the map when that shows. Its window titled by its module, with its log's name.
        {adif::layout::kMap, N(@"Interactive Map"), @"map", nil, 4, false,
         {720, 460}, {720, 600}, NSZeroSize, map::mapShown, map::cmdMap, map::closeMap, nil, "map-display", true,
         map::addCommands},
        {adif::layout::kSpots, N(@"Spots"), @"antenna.radiowaves.left.and.right",
         N(@"Spots: the activators and stations spotted now, as a table (on while it shows; click again to close it)"), 2, true,
         {400, 220}, NSZeroSize, {520, 320}, activationsspots::shown, activationsspots::open, closeSpots, nil, "spot-sources", false,
         activationsspots::addCommands},
        {adif::layout::kStaticMap, N(@"Static Map"), @"mappin.and.ellipse",
         N(@"Static Map: where the QSO panel's contact is, from your station (on while it shows; click again to close it)"), 3, true,
         {240, 160}, NSZeroSize, {240, 160}, staticmap::shown, staticmap::open, closeStaticMap, nil, nullptr, false,
         staticmap::addCommands},
        {adif::layout::kQsoDetails, N(@"QSO Details"), @"person.text.rectangle",
         N(@"QSO Details: who the QSO panel's contact is, why it's worth having, and your QSOs with the call (on while it shows; click again to close it)"),
         3, true,
         {320, 200}, NSZeroSize, {240, 160}, qsodetails::shown, adifhost::openQsoDetails, closeQsoDetails, nil, nullptr, false},
        {adif::layout::kAids, N(@"“Elmer” Operating Aids"), @"text.bubble",
         N(@"“Elmer” Operating Aids: facts and suggestions for the contact in the QSO panel, for what you are doing (Everyday, Hunting, "
           @"Activating or a satellite's pass; on while it shows; click again to close it)"),
         5, true,
         {300, 90}, NSZeroSize, {300, 90}, adifhost::aidsPanelShown, adifhost::openAidsPanel, adifhost::closeAidsPanel, nil, nullptr, false},
        {adif::layout::kActivity, N(@"Sync Activity"), @"arrow.triangle.2.circlepath", nil, 2, false,
         {460, 240}, NSZeroSize, {520, 320},  // its sources, its headline and a few rows
         syncactivity::shown, syncactivity::cmdSyncActivity, syncactivity::closePanel, nil, "sync", false, syncactivity::addCommands},
        {adif::layout::kClocks, N(@"Clocks"), @"clock",
         N(@"Clocks: UTC, your local time and the time zones you choose (on while it shows; click again to close it)"), 6, true,
         {220, 100}, NSZeroSize, {220, 90}, clocks::shown, clocks::open, clocks::close, nil, nullptr, false},
        {adif::layout::kSpotSources, N(@"Spot Configuration"), @"dot.radiowaves.left.and.right", nil, 6, false,  // Settings' sections
         {340, 300}, NSZeroSize, {320, 200}, adifhost::spotSourcesShown, adifhost::openSpotSources, adifhost::closeSpotSources,
         @"settings.spots", nullptr, false},
        {adif::layout::kStation, N(@"Your Station"), @"house", nil, 6, false,
         {320, 220}, NSZeroSize, {320, 200}, adifhost::stationShown, adifhost::openStation, adifhost::closeStation,
         @"settings.station", nullptr, false},
    };
    static const std::vector<Spec> specs(std::begin(table), std::end(table));
    return specs;
}

bool showSettings(const Spec &spec) { return spec.settings && settingswindow::showSetting(spec.settings); }

}  // namespace panels

namespace adifhost {

void openQsoDetails() {
    qsodetails::open();
    newqso::updateQsoDetails();  // worked out only while it is open
}

}  // namespace adifhost
