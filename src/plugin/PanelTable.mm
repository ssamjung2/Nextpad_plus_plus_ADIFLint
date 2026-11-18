// The panel table (Panels.h's all()): the shell's, as it names each panel's module; and QSO Details opened for New QSO's contact.
#import "Windowing/Panels.h"

#import "Panels/Spots/ActivationsSpots.h"
#import "Panels/Clocks/Clocks.h"
#import "Panels/QsoDetails/QsoDetails.h"
#import "Panels/StaticMap/StaticMap.h"
#import "Panels/SyncActivity/SyncActivity.h"
#import "Foundation/L10n.h"
#import "Panels/LogTable/LogTable.h"
#import "Panels/Map/Map.h"
#import "Foundation/PluginHost.h"
#import "PluginState.h"
#import "Windowing/Console.h"
#include "adif_layout.h"

#include <iterator>

using pluginstate::updateQsoDetails;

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
    // Each least size keeps its frame large enough to use; longer content scrolls inside its frame.
    static const Spec table[] = {
        {adif::layout::kNewQso, N(@"QSO"), @"square.and.pencil", N(@"QSO: log a contact (on while it shows; click again to close it)"), @"map.newqso",
         true,
         kDockNewQso, {420, 300}, NSZeroSize, adifhost::newQsoShown, adifhost::openNewQso, closeNewQso, nil},
        {adif::layout::kLogTable, N(@"Log Table"), @"tablecells",
         N(@"The log as a table: sort, search and edit its QSOs (on while it shows; click again to close it)"), @"map.logtable", true,
         kDockLog, {380, 240}, NSZeroSize, logtable::shown, logtable::open, closeLogTable, nil},
        // Room under its toolbar (its groups wrap below this width), header and footer for the zoom
        // buttons; and for its list under the map when that shows.
        {adif::layout::kMap, N(@"Interactive Map"), @"map", nil, nil, false,
         kDockMap, {720, 460}, {720, 600}, map::mapShown, map::cmdMap, map::closeMap, nil},
        {adif::layout::kSpots, N(@"Activations & Spots"), @"antenna.radiowaves.left.and.right",
         N(@"Activations & Spots: the activators and stations spotted now, as a table (on while it shows; click again to close it)"), @"map.spotstable", true,
         kDockSpots, {400, 220}, NSZeroSize, activationsspots::shown, activationsspots::open, closeSpots, nil},
        {adif::layout::kContactMap, N(@"Static Map"), @"mappin.and.ellipse",
         N(@"Static Map: where the QSO panel's contact is, from your station (on while it shows; click again to close it)"), @"map.contactmap", true,
         kDockStaticMap, {240, 200}, NSZeroSize, staticmap::shown, staticmap::open, closeStaticMap, nil},
        {adif::layout::kQsoDetails, N(@"QSO Details"), @"person.text.rectangle",
         N(@"QSO Details: who the QSO panel's contact is, why it's worth having, and your QSOs with the call (on while it shows; click again to close it)"),
         @"map.qsodetails", true,
         kDockQsoDetails, {320, 200}, NSZeroSize, qsodetails::shown, adifhost::openQsoDetails, closeQsoDetails, nil},
        {adif::layout::kMapStyle, N(@"Map Appearance"), @"paintpalette", nil, nil, false,  // the Interactive Map's own button opens it
         kDockMapStyle, {300, 260}, NSZeroSize, map::mapStyleShown, map::openMapStyle, map::closeMapStyle, nil},
        {adif::layout::kAids, N(@"Operating Aids"), @"text.bubble",
         N(@"Operating Aids: the operating style's facts and suggestions for the contact in the QSO panel (on while it shows; click again to close it)"),
         @"map.aids", true,
         kDockAids, {300, 160}, NSZeroSize, adifhost::aidsPanelShown, adifhost::openAidsPanel, adifhost::closeAidsPanel, nil},
        {adif::layout::kActivity, N(@"Sync Activity"), @"arrow.triangle.2.circlepath", nil, nil, false,
         kDockActivity, {460, 240}, NSZeroSize,  // its sources, its headline and a few rows
         syncactivity::shown, syncactivity::cmdMonitor, syncactivity::closePanel, nil},
        {adif::layout::kClocks, N(@"Clocks"), @"clock",
         N(@"Clocks: UTC, your local time and the time zones you choose (on while it shows; click again to close it)"), @"map.clocks", true,
         kDockClocks, {220, 100}, NSZeroSize, clocks::shown, clocks::open, clocks::close, nil},
        {adif::layout::kSpotSources, N(@"Spot Configuration"), @"dot.radiowaves.left.and.right", nil, nil, false,  // Settings' sections
         kDockSpotSources, {340, 300}, NSZeroSize, adifhost::spotSourcesShown, adifhost::openSpotSources, adifhost::closeSpotSources,
         @"settings.spots"},
        {adif::layout::kStation, N(@"Your Station"), @"house", nil, nil, false,
         kDockStation, {320, 220}, NSZeroSize, adifhost::stationShown, adifhost::openStation, adifhost::closeStation, @"settings.station"},
    };
    static_assert(std::size(table) == size_t(kDockCount - 1), "an entry for each dock item (Console.h)");
    static const std::vector<Spec> specs(std::begin(table), std::end(table));
    return specs;
}

}  // namespace panels

namespace adifhost {

void openQsoDetails() {
    qsodetails::open();
    updateQsoDetails();  // worked out only while it is open
}

}  // namespace adifhost
