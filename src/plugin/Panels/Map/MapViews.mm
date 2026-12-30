// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map Views: ready-made sets of layers for what you are after (DX, POTA, satellites…), at the top of the map's right-click and in
// the Interactive Map menu. Choosing one sets every layer it names on and the others off, the contacts and their lines, the sun and
// propagation, and On the Air the hunt's ticks (the Spots panel's too), so that the spots are of that kind; the cities, the contact in
// New QSO, the labels of what it leaves out, the filters and the projection stay as they are. One is ticked while the map is as it sets it.
//
// Settings:     the layers' (MapLayerTable.h), mapContacts, mapPaths, mapGreyLine, mapDayNight, mapAurora, mapBeacons, mapSpotHeat,
//               mapSatelliteCoverage, mapQuickView; huntTicks by the hunt.
// Identifiers:  map.menu.view.<view>; map.menu.view.own for your own Quick Views.
// See:          docs/reference/map.md, "The Interactive Map"; QuickViews.mm (the sidebar's, and your own).
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapLayerTable.h"
#import "Services/Hunt.h"

#include <utility>
#include <vector>

using namespace mapview;

namespace map {
namespace {

constexpr unsigned bit(MapLayerId l) { return 1u << (unsigned)l; }
constexpr int kHuntAsItIs = -1;

struct MapViewSpec {
    NSString *ident, *title, *symbol;
    unsigned worked;  // the layers whose Worked (and Labels) it shows, a bit each
    unsigned all;     // those whose All it shows
    bool spots, satellites, contacts, greyLine, dayNight, propagation;  // contacts: with their lines; propagation: aurora, beacons, heat map
    int hunt;         // On the Air, the hunt's ticks (0 every spot), or as they are
};

const MapViewSpec kViews[] = {
    {@"dx", N(@"DX"), @"globe", bit(kLayerCountries), bit(kLayerCountries), true, false, false, true, true, false, adif::hunt::kDx},
    {@"pota", N(@"POTA"), @"leaf", bit(kLayerPota), bit(kLayerPota) | bit(kLayerStates), true, false, false, false, false, false, adif::hunt::kPota},
    {@"satellites", N(@"Satellites"), @"antenna.radiowaves.left.and.right", 0, bit(kLayerCountries), false, true, false, false, true, false,
     kHuntAsItIs},
    {@"grids", N(@"Grid Squares"), @"square.grid.3x3", bit(kLayerSquares), bit(kLayerSquares), true, false, false, false, false, false,
     adif::hunt::kGrids},
    {@"zones", N(@"CQ Zones"), @"circle.grid.cross", bit(kLayerCq), bit(kLayerCq), true, false, false, false, false, false, adif::hunt::kCqZones},
    {@"iota", N(@"IOTA"), @"drop", bit(kLayerIota), bit(kLayerIota) | bit(kLayerCountries), true, false, false, false, false, false, 0},
    {@"propagation", N(@"Propagation"), @"sun.max", 0, bit(kLayerCountries), true, false, false, true, true, true, 0},
    {@"contacts", N(@"My Contacts"), @"mappin.and.ellipse", 0, bit(kLayerCountries), false, false, true, false, false, false, kHuntAsItIs},
};

// What a view sets, each setting and its value. In Log History the spots don't show, so they are left alone.
std::vector<std::pair<const settings::Flag *, bool>> valuesOf(const MapViewSpec &v) {
    std::vector<std::pair<const settings::Flag *, bool>> out;
    for (const MapLayerSpec &l : mapLayers()) {
        if (l.boxes != LayerBoxes::WorkedAllLabels || !l.showSetting) continue;  // the cities stay
        out.emplace_back(l.showSetting, (v.worked & bit(l.id)) != 0);
        if (l.overlaySetting) out.emplace_back(l.overlaySetting, (v.all & bit(l.id)) != 0);
        if (l.labelsSetting && (v.worked & bit(l.id))) out.emplace_back(l.labelsSetting, true);
    }
    if (onAir()) out.emplace_back(&settings::mapShowSpots, v.spots);
    out.emplace_back(&settings::mapSatellites, v.satellites);
    if (v.satellites) out.emplace_back(&settings::mapSatelliteCoverage, true);
    out.emplace_back(&settings::mapContacts, v.contacts);
    out.emplace_back(&settings::mapPaths, v.contacts);
    out.emplace_back(&settings::mapGreyLine, v.greyLine);
    out.emplace_back(&settings::mapDayNight, v.dayNight);
    out.emplace_back(&settings::mapAurora, v.propagation);
    out.emplace_back(&settings::mapBeacons, v.propagation);
    out.emplace_back(&settings::mapSpotHeat, v.propagation);
    return out;
}

bool shows(const MapViewSpec &v) {
    for (const auto &[setting, on] : valuesOf(v))
        if (setting->get() != on) return false;
    return !onAir() || v.hunt == kHuntAsItIs || hunt::current().ticks == (unsigned)v.hunt;
}

void choose(const MapViewSpec &v) {
    mw.applyingView = true;
    {
        settings::Batch once;
        for (const auto &[setting, on] : valuesOf(v)) setting->set(on);
        settings::mapQuickView.set(onAir() ? 0 : -1);  // none of the sidebar's
    }
    if (onAir() && v.hunt != kHuntAsItIs) hunt::setTicks((unsigned)v.hunt);
    syncControls();
    mw.applyingView = false;
}

}  // namespace

void fillMapViewsMenu(NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    for (const MapViewSpec &v : kViews) {
        NSMenuItem *item = [menu addItemWithTitle:T(v.title) action:nil keyEquivalent:@""];
        item.identifier = [@"map.menu.view." stringByAppendingString:v.ident];
        item.image = [NSImage imageWithSystemSymbolName:v.symbol accessibilityDescription:nil];
        item.state = shows(v) ? NSControlStateValueOn : NSControlStateValueOff;
        const MapViewSpec *chosen = &v;
        ADIFBlockMenuItem(item, ^{ choose(*chosen); });
    }
    addOwnViews(menu);
}

}  // namespace map
