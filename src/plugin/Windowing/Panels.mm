// The panels: see Panels.h.
#import "Windowing/Panels.h"

#import "Panels/Clocks/Clocks.h"
#import "Panels/SyncActivity/Monitor.h"
#import "Foundation/L10n.h"
#import "Tools/LogTools.h"
#import "Panels/Map/Map.h"
#import "Foundation/PluginHost.h"
#import "Windowing/Workspace.h"
#include "adif_layout.h"

#include <iterator>

namespace {

// How a panel closes when its module has only a toggle (the panel table's close).
void closeNewQso() {
    if (adifhost::newQsoShown()) adifhost::toggleNewQso();
}
void closeLogTable() {
    if (logtools::logTableShown()) logtools::toggleLogTable();
}
void closeSpots() {
    if (logtools::spotsShown()) logtools::toggleSpots();
}
void closeContactMap() {
    if (workspace::contactMapShown()) workspace::toggleContactMap();
}
void closeQsoDetails() {
    if (workspace::qsoDetailsShown()) workspace::toggleQsoDetails();
}

}  // namespace

// The Panels menu's target: its titles set as it opens (Show or Hide), a choice toggling that panel.
@interface ADIFPanelsMenu : NSObject <NSMenuDelegate>
@end

@implementation ADIFPanelsMenu
- (void)menuNeedsUpdate:(NSMenu *)menu {
    for (NSMenuItem *item in menu.itemArray) {
        const panels::Spec *spec = item.representedObject ? panels::find([item.representedObject UTF8String]) : nullptr;
        if (!spec) continue;
        item.title = TF(panels::shown(spec->id) ? @"Hide {panel}" : @"Show {panel}", @{@"panel" : T(spec->title)});  // HIG: the title says what it will do
    }
}
- (void)panelChosen:(NSMenuItem *)item {
    if (item.representedObject) panels::toggle([item.representedObject UTF8String]);
}
@end

NSString *const ADIFPanelShownNotification = @"ADIFPanelShownNotification";

void ADIFPanelShownChanged(void) {
    static bool queued = false;
    if (queued) return;
    queued = true;
    dispatch_async(dispatch_get_main_queue(), ^{  // after the window's own change has taken
        queued = false;
        [[NSNotificationCenter defaultCenter] postNotificationName:ADIFPanelShownNotification object:nil];
    });
}

namespace panels {

const std::vector<Spec> &all() {
    // Each least size keeps its frame large enough to use; longer content scrolls inside its frame.
    static const Spec table[] = {
        {adif::layout::kNewQso, N(@"QSO"), @"square.and.pencil", N(@"QSO: log a contact (on while it shows; click again to close it)"), @"map.newqso",
         true,
         kDockNewQso, {420, 300}, NSZeroSize, adifhost::newQsoShown, adifhost::openNewQso, closeNewQso, nil},
        {adif::layout::kLogTable, N(@"Log Table"), @"tablecells",
         N(@"The log as a table: sort, search and edit its QSOs (on while it shows; click again to close it)"), @"map.logtable", true,
         kDockLog, {380, 240}, NSZeroSize, logtools::logTableShown, logtools::cmdLogTable, closeLogTable, nil},
        // Room under its toolbar (its groups wrap below this width), header and footer for the zoom
        // buttons; and for its list under the map when that shows.
        {adif::layout::kMap, N(@"Interactive Map"), @"map", nil, nil, false,
         kDockMap, {720, 460}, {720, 600}, worldmap::mapShown, worldmap::cmdMap, worldmap::closeMap, nil},
        {adif::layout::kSpots, N(@"Activations & Spots"), @"antenna.radiowaves.left.and.right",
         N(@"Activations & Spots: the activators and stations spotted now, as a table (on while it shows; click again to close it)"), @"map.spotstable", true,
         kDockSpots, {400, 220}, NSZeroSize, logtools::spotsShown, logtools::cmdPotaSpots, closeSpots, nil},
        {adif::layout::kContactMap, N(@"Static Map"), @"mappin.and.ellipse",
         N(@"Static Map: where the QSO panel's contact is, from your station (on while it shows; click again to close it)"), @"map.contactmap", true,
         kDockContactMap, {240, 200}, NSZeroSize, workspace::contactMapShown, workspace::openContactMap, closeContactMap, nil},
        {adif::layout::kQsoDetails, N(@"QSO Details"), @"person.text.rectangle",
         N(@"QSO Details: who the QSO panel's contact is, why it's worth having, and your QSOs with the call (on while it shows; click again to close it)"),
         @"map.qsodetails", true,
         kDockQsoInfo, {320, 200}, NSZeroSize, workspace::qsoDetailsShown, adifhost::openQsoDetails, closeQsoDetails, nil},
        {adif::layout::kMapStyle, N(@"Map Appearance"), @"paintpalette", nil, nil, false,  // the Interactive Map's own button opens it
         kDockMapStyle, {300, 260}, NSZeroSize, worldmap::mapStyleShown, worldmap::openMapStyle, worldmap::closeMapStyle, nil},
        {adif::layout::kAids, N(@"Operating Aids"), @"text.bubble",
         N(@"Operating Aids: the operating style's facts and suggestions for the contact in the QSO panel (on while it shows; click again to close it)"),
         @"map.aids", true,
         kDockAids, {300, 160}, NSZeroSize, adifhost::aidsPanelShown, adifhost::openAidsPanel, adifhost::closeAidsPanel, nil},
        {adif::layout::kActivity, N(@"Sync Activity"), @"arrow.triangle.2.circlepath", nil, nil, false,
         kDockActivity, {460, 240}, NSZeroSize,  // its sources, its headline and a few rows
         monitor::shown, monitor::cmdMonitor, monitor::closePanel, nil},
        {adif::layout::kClocks, N(@"Clocks"), @"clock",
         N(@"Clocks: UTC, your local time and the time zones you choose (on while it shows; click again to close it)"), @"map.clocks", true,
         kDockClocks, {220, 100}, NSZeroSize, clocks::shown, clocks::open, clocks::close, nil},
        {adif::layout::kSpotSources, N(@"Spot Configuration"), @"dot.radiowaves.left.and.right", nil, nil, false,  // Settings' sections
         kDockSpotSources, {340, 300}, NSZeroSize, adifhost::spotSourcesShown, adifhost::openSpotSources, adifhost::closeSpotSources,
         @"settings.spots"},
        {adif::layout::kStation, N(@"Your Station"), @"house", nil, nil, false,
         kDockStation, {320, 220}, NSZeroSize, adifhost::stationShown, adifhost::openStation, adifhost::closeStation, @"settings.station"},
    };
    static_assert(std::size(table) == size_t(kDockCount - 1), "an entry for each dock item (Workspace.h)");
    static const std::vector<Spec> specs(std::begin(table), std::end(table));
    return specs;
}

const Spec *find(const std::string &id) {
    for (const Spec &s : all())
        if (id == s.id) return &s;
    return nullptr;
}

bool shown(const std::string &id) {
    const Spec *s = find(id);
    return s && s->shown();
}

void setShown(const std::string &id, bool on) {
    const Spec *s = find(id);
    if (!s) return;
    if (on) s->open();  // opened, or brought forward
    else if (s->shown()) s->close();
    ADIFPanelShownChanged();
}

void toggle(const std::string &id) { setShown(id, !shown(id)); }

NSMenuItem *menuItem() {
    static NSMenuItem *item;
    static ADIFPanelsMenu *target;
    if (item) return item;
    target = [[ADIFPanelsMenu alloc] init];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:T(@"Panels")];
    menu.delegate = target;
    for (const Spec &s : all()) {
        NSMenuItem *mi = [menu addItemWithTitle:TF(@"Show {panel}", @{@"panel" : T(s.title)}) action:@selector(panelChosen:) keyEquivalent:@""];
        mi.target = target;
        mi.representedObject = @(s.id);
        mi.image = [NSImage imageWithSystemSymbolName:s.symbol accessibilityDescription:nil];
        mi.identifier = [@"org.nextpad.adiflint.panels." stringByAppendingString:@(s.id)];
    }
    item = [[NSMenuItem alloc] initWithTitle:T(@"Panels") action:nil keyEquivalent:@""];
    item.identifier = @"org.nextpad.adiflint.menu.panels";
    item.submenu = menu;
    return item;
}

}  // namespace panels
