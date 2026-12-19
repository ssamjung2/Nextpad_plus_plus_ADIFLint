// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's layer tables: the sidebar's layers (mapLayers: what a layer is to the person, its boxes and their settings),
// and the picture's layers (pictureLayers: how the map is drawn, and which sidebar layers each draws).
//
// The sidebar's layers: a layer (MapLayerId) is its entry here and its own drawing. The sidebar's rows, the boxes' identifiers,
//            settings and tooltips, the layer's menu, What Changed's names, the boxes a Quick View sets and the saved look come from
//            its entry (MapSidebar.mm, MapShortcuts.mm, OperatingStyles.mm, QuickViews.mm, SpotsSection.mm, Map.mm).
//
// The picture's layers: the map is drawn as these, bottom first, each a view of its own drawn again only when what it
// shows changes. Each is a run of the drawing's parts in their order, so drawn in this order into one picture they give the bytes
// one drawing of them all gives. During a gesture (MapGesture.mm) the surface's layers are drawn again for the view at each step on
// the flat maps, and on the globe turned on the GPU (MapTurn.mm) or drawn again; the marks' layers are children of the marks' mover,
// moved and scaled by its transform until the gesture's end (hidden on the globe); hover and the chrome (the legend, the scale bar,
// the information box, the spot rate, the credit line) are above the picture's frame and stay where they are.
//
// Staleness: each layer's entry says which changes it shows (Shows) and lookChanges which of the look's fields it draws from; a change
//            marks the layers that show it (-[ADIFMapView markChanges:]) and only those are drawn again. The globe's turn's pictures
//            (kTurnedLayers, MapTurn.mm) keep their own keys, checked when a gesture needs them.
// See:       Panels/Map/MapPicture.mm (the views and their drawing); docs/WINDOWING_ARCHITECTURE.md, G5 and 10.6.
#pragma once

#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"

#include "adif_settings.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <tuple>
#include <vector>

namespace mapview {

#pragma mark - The sidebar's layers

/// The Layers card's sub-cards a layer's row can be in, in the card's order.
enum class LayerCard : uint8_t { Areas, Programs, Places };

/// A layer's boxes. Most have Worked (Show: what the log worked on it), All (the overlay: the whole layer) and Labels in their row;
/// ticking Worked ticks All and Labels too. Spots are never worked: All (Show) and Labels in their row, the overlay (the lines from
/// the spotters) a box of the Spots card's; ticking All ticks Labels. The contact in hand is one thing: All (Show) alone, no overlay
/// and no labels of its own (their settings and boxes none).
enum class LayerBoxes : uint8_t { WorkedAllLabels, AllLabelsLines, All };

/// The legend's colour key a layer's Show is drawn in: none, the map's colours (confirmed, worked), or DXCC's.
enum class ColourKey : uint8_t { None, Worked, Dxcc };

/// One of a layer's parts the view does: its place among the others of its kind (a lower one first), and the view's method.
struct LayerPart {
    int place = 0;
    SEL method = nullptr;  // none: nullptr
};

/// One of a layer's hit test parts: its place among all the hit test's (hitOrder: a lower one first), the kind of hit it finds, and
/// the view's method.
struct HitPart {
    int place = 0;
    ADIFMapHit::Kind finds = ADIFMapHit::None;
    SEL method = nullptr;  // none: nullptr
};

/// A sidebar layer: who it is (its identifier and name), its row (the sub-card, the boxes), the settings its boxes keep, their
/// tooltips, what it shows in a sentence, its legend row and its hit test.
struct MapLayerSpec {
    MapLayerId id;
    NSString *ident;  // its boxes' identifiers (map.show., map.overlay., map.labels. and this) and its name's (map.layername.)
    NSString *title;  // its name: in its row, its boxes' spoken names, What Changed
    LayerCard card;
    LayerBoxes boxes;
    const adif::settings::Flag *showSetting, *overlaySetting, *labelsSetting;  // no such box: nullptr
    const adif::settings::Flag *showDefault;  // Show's default while Show was never set: another setting's (a box before it), else nullptr
    NSString *showTip, *overlayTip, *labelsTip;
    bool shadingMenu;  // its menu has Worked Areas' Shading (the layers that shade what was worked: the Areas card's)
    NSString *about;   // what it shows, for VoiceOver: nil when its Worked box's tooltip says it (else its All box's)
    // Its legend row: the colour key its Show is drawn in, or its own section (-[ADIFMapView drawLegend] adds the sections after the
    // view's own, in their places; a layer with neither, the cities, draws nothing a key would explain).
    ColourKey key;
    LayerPart legend;  // (std::vector<ADIFLegendRow> &rows)
    // Its hit test: up to two parts, each in its place among all the hit test's (hitOrder); none for the cities, names on the map
    // that a click goes through to what is under them.
    std::array<HitPart, 2> hits;  // (ADIFMapHit &h, MapLayerId layer, NSPoint p, double lon, double lat) -> BOOL found
};

/// The sidebar's layers, in MapLayerId's order: the sidebar's rows are in this order, each in its sub-card. The keys are the ones the
/// earlier Show, Overlays and Labels rows saved, so choices carry over.
inline const std::array<MapLayerSpec, kLayerCount> &mapLayers() {
    namespace settings = adif::settings;
    using C = LayerCard;
    using B = LayerBoxes;
    using K = ColourKey;
    using H = ADIFMapHit;
    static const std::array<MapLayerSpec, kLayerCount> table = {{
        {kLayerSquares, @"grid", N(@"Grid squares"), C::Areas, B::WorkedAllLabels, &settings::mapSquares, &settings::mapGrid, &settings::mapLabels, nullptr,
         N(@"Each grid square worked, in the map's colours"),
         N(@"The Maidenhead grid: its fields (20 x 10 degrees), and its squares (2 x 1) when zoomed in"),
         N(@"Field names (FN, EM…), and square names (FN31) when zoomed in"), true, nil, K::Worked, {},
         {{{80, H::Square, @selector(hitSquare:layer:at:lon:lat:)}}}},
        {kLayerCountries, @"countries", N(@"Countries"), C::Areas, B::WorkedAllLabels, &settings::mapDxcc, &settings::mapCountries, &settings::mapCountryLabels,
         nullptr,
         N(@"Each DXCC entity worked, its own land shaded (Alaska apart from the United States, Sardinia from Italy, Scotland from England); "
         @"a dot for one too small to shade"),
         N(@"Every country outlined, coasts and borders (Natural Earth, public domain)"), N(@"Each country's name, where it fits inside the country on screen"),
         true, nil, K::Dxcc, {},
         {{{70, H::Dxcc, @selector(hitEntityDot:layer:at:lon:lat:)}, {110, H::Dxcc, @selector(hitEntityLand:layer:at:lon:lat:)}}}},
        {kLayerStates, @"states", N(@"US states"), C::Areas, B::WorkedAllLabels, &settings::mapShowStates, &settings::mapUsStates, &settings::mapStateLabels, nullptr,
         N(@"Each US state worked, shaded: from STATE, else where the QSO was"), N(@"State lines (Natural Earth, public domain)"),
         N(@"Each state's postal code, where it fits"), true, nil, K::Worked, {}, {{{100, H::Area, @selector(hitWorkedArea:layer:at:lon:lat:)}}}},
        {kLayerCounties, @"counties", N(@"US counties"), C::Areas, B::WorkedAllLabels, &settings::mapShowCounties, &settings::mapCounties, &settings::mapCountyLabels,
         nullptr, N(@"Each US county worked, shaded: from CNTY, else where the QSO was (LAT/LON or a 6-character grid)"),
         N(@"County lines (Natural Earth, public domain), from 2.5x zoom"), N(@"Each county's name, where it fits"), true, nil, K::Worked, {},
         {{{90, H::Area, @selector(hitWorkedArea:layer:at:lon:lat:)}}}},
        {kLayerCq, @"cq", N(@"CQ zones"), C::Areas, B::WorkedAllLabels, &settings::mapShowCq, &settings::mapCqZones, &settings::mapCqLabels, nullptr,
         N(@"Each CQ zone worked, shaded: from CQZ, else where the QSO was, else the country data"),
         N(@"CQ zones 1-40 (HB9HIL's hamradio-zones-geojson, MIT); approximate"), N(@"The CQ zones' numbers"), true, nil, K::Worked, {},
         {{{120, H::Area, @selector(hitWorkedArea:layer:at:lon:lat:)}}}},
        {kLayerItu, @"itu", N(@"ITU zones"), C::Areas, B::WorkedAllLabels, &settings::mapShowItu, &settings::mapItuZones, &settings::mapItuLabels, nullptr,
         N(@"Each ITU zone worked, shaded: from ITUZ, else where the QSO was, else the country data"),
         N(@"ITU zones 1-90 (HB9HIL's hamradio-zones-geojson, MIT); approximate"), N(@"The ITU zones' numbers"), true, nil, K::Worked, {},
         {{{130, H::Area, @selector(hitWorkedArea:layer:at:lon:lat:)}}}},
        // POTA's Show was the Parks box (mapParks): its default while Show was never set.
        {kLayerPota, @"pota", N(@"POTA"), C::Programs, B::WorkedAllLabels, &settings::mapShowPota, &settings::mapPota, &settings::mapPotaLabels, &settings::mapParks,
         N(@"The POTA parks you hunted (a badge with a tree, in the map's colours) and activated (with a star), at the parks themselves with "
         @"POTA's park list (Settings, Reference Data, POTA parks), else at the QSO's grid"),
         N(@"Every active POTA park you haven't worked, as a smaller badge (a dot where very many show; needs POTA's park list, from Settings)"),
         N(@"Each park's reference (US-1234) in a box by its badge: the parks you worked always, the others once zoomed in to a few hundred, and "
         @"names once zoomed in to fewer"),
         false, nil, K::None, {1, @selector(potaLegend:)}, {{{40, H::Pota, @selector(hitPotaPark:layer:at:lon:lat:)}}}},
        {kLayerIota, @"iota", N(@"IOTA"), C::Programs, B::WorkedAllLabels, &settings::mapShowIota, &settings::mapIota, &settings::mapIotaLabels, nullptr,
         N(@"The IOTA groups in your log, filled in (needs IOTA's group list, from Settings)"), N(@"Every IOTA group's box, dashed"),
         N(@"Each group's reference (EU-005), and its name where there is room"), false, nil, K::None, {2, @selector(iotaLegend:)},
         {{{140, H::Iota, @selector(hitIotaGroup:layer:at:lon:lat:)}}}},
        {kLayerCities, @"cities", N(@"Cities"), C::Places, B::WorkedAllLabels, nullptr, &settings::mapCities, &settings::mapCityLabels, nullptr, nil,
         N(@"7,300 cities and towns (Natural Earth, public domain), more as you zoom in"), N(@"City names, where they don't run into each other"),
         false, nil, K::None, {}, {}},
        {kLayerSpots, @"spots", N(@"Spots"), C::Places, B::AllLabelsLines, &settings::mapShowSpots, &settings::mapSpotLines, &settings::mapSpotLabels, nullptr,
         N(@"All: the stations spotted now, from the sources chosen in Spots (Spothole, a DX cluster, PSKReporter), coloured as Colour by says"),
         N(@"A line from each spotter to the station it heard (while Show is on)"), N(@"Each spotted station's call, where there's room"), false,
         N(@"The stations spotted now, from the sources chosen in Spots… (Spothole, a DX cluster, PSKReporter), coloured as Colour by says "
         @"(by confirmation: a new DXCC, a new band or mode, worked, confirmed); older spots fade"),
         K::None, {3, @selector(spotsLegend:)},
         {{{10, H::Spot, @selector(hitSpot:layer:at:lon:lat:)}, {20, H::Spotter, @selector(hitSpotter:layer:at:lon:lat:)}}}},
        // Its ring and card first, as they are drawn over the rest; inside the ring the marks there (a spot, a park, a contact) first.
        {kLayerInHand, @"newqso", N(@"New QSO"), C::Places, B::All, &settings::mapShowNewQso, nullptr, nullptr, nullptr,
         N(@"The contact in New QSO, until you log it: a ring where its details put it (its LAT and LON, grid square or park, else the callbook's "
         @"place, its spot, or roughly its country), with its call"),
         nil, nil, false, nil, K::None, {4, @selector(inHandLegend:)},
         {{{5, H::InHand, @selector(hitInHand:layer:at:lon:lat:)}, {65, H::InHand, @selector(hitInsideInHand:layer:at:lon:lat:)}}}},
    }};
    return table;
}

/// A layer's entry.
inline const MapLayerSpec &mapLayer(MapLayerId id) { return mapLayers()[(size_t)id]; }

/// The layers with a section of their own in the legend, in their places.
inline const std::vector<const MapLayerSpec *> &layersInLegend() {
    static const std::vector<const MapLayerSpec *> out = [] {
        std::vector<const MapLayerSpec *> v;
        for (const MapLayerSpec &l : mapLayers())
            if (l.legend.method) v.push_back(&l);
        std::stable_sort(v.begin(), v.end(), [](const MapLayerSpec *a, const MapLayerSpec *b) { return a->legend.place < b->legend.place; });
        return v;
    }();
    return out;
}

/// A part of the hit test: its place, the layer it is (kLayerCount: the view's own), the kind of hit it finds and the view's method.
struct HitStep {
    int place;
    MapLayerId layer;
    ADIFMapHit::Kind finds;
    SEL method;
};

/// The hit test's parts in their order: the layers' (their entries' hits) and the view's own among them, the beacons after the
/// spotters, the programs' references and the contacts after POTA's parks.
inline const std::vector<HitStep> &hitOrder() {
    static const std::vector<HitStep> out = [] {
        std::vector<HitStep> v = {{30, kLayerCount, ADIFMapHit::Beacon, @selector(hitBeacon:layer:at:lon:lat:)},
                                  {50, kLayerCount, ADIFMapHit::Park, @selector(hitProgramPlace:layer:at:lon:lat:)},
                                  {60, kLayerCount, ADIFMapHit::Contact, @selector(hitContact:layer:at:lon:lat:)}};
        for (const MapLayerSpec &l : mapLayers())
            for (const HitPart &part : l.hits)
                if (part.method) v.push_back({part.place, l.id, part.finds, part.method});
        std::stable_sort(v.begin(), v.end(), [](const HitStep &a, const HitStep &b) { return a.place < b.place; });
        return v;
    }();
    return out;
}

/// The sidebar layer a hit is of, whether the pointer found it or another part made it (a list's row, a search, VoiceOver's own
/// elements): the layer whose hit test part finds its kind, an area its own `layer`; -1 for what the view finds itself (beacons, other
/// programs' references, contacts), for none and for an empty place.
inline int layerOf(const ADIFMapHit &h) {
    if (h.kind == ADIFMapHit::Area) return h.layer;
    for (const HitStep &s : hitOrder())
        if (s.finds == h.kind) return s.layer < kLayerCount ? (int)s.layer : -1;
    return -1;
}

/// What a layer shows, in a sentence (untranslated): its own words, else its Worked box's tooltip, else its All box's.
inline NSString *layerAbout(const MapLayerSpec &l) { return l.about ?: l.showTip ?: l.overlayTip; }

#pragma mark - The picture's layers

/// The picture's layers, bottom first. Ground holds the base map past the view's edges (a layer of its own, MapPicture.mm: a pan by
/// less than its margin places it by whole pixels instead of drawing it again); Ground to Sky are the surface, Lines to InHand the
/// marks; Hover and Chrome stay where they are. (Declared in MapView.h, with PictureLayers, a set of them, and kPictureLayerCount.)
enum class PictureLayer : uint8_t { Ground, Map, Sky, Lines, SpotLines, Markers, Live, Selection, InHand, Hover, Chrome };
static_assert((size_t)PictureLayer::Chrome + 1 == kPictureLayerCount, "kPictureLayerCount (MapView.h) counts the layers");
constexpr PictureLayers layerBit(PictureLayer l) { return 1u << (unsigned)l; }
constexpr PictureLayers kAllPictureLayers = (1u << kPictureLayerCount) - 1;
/// How a layer follows a gesture: drawn again for the view at each step (the surface: the map's features; on the globe the turn shows
/// them while its pictures hold the zoom), moved and scaled by the marks' mover until the gesture's end or a pause (the marks: what is
/// drawn on the map; hidden on the globe, and past twice their scale), or not at all (above the picture's frame).
enum class Follows : uint8_t { None, Drawn, Moved };

/// What changes the picture. Each layer shows some of these; a change marks those layers.
enum PictureChange : uint32_t {
    kChangeView = 1u << 0,       // the view: its centre, zoom and projection, the globe's turn, its size and backing scale
    kChangeLog = 1u << 1,        // the log (setData): its QSOs, areas, parks and spots' meaning; home; the band counts' colours
    kChangeSpots = 1u << 2,      // the spots and their spotters
    kChangeClock = 1u << 3,      // the minute: the sun's place, the spots' ages in their labels; the aurora's grid
    kChangeBeacons = 1u << 4,    // the beacons' turn (every 10 seconds)
    kChangeHover = 1u << 5,      // what is under the pointer
    kChangeSelection = 1u << 6,  // what is chosen (picked out, its halo, its path from home); a search's find
    kChangeParks = 1u << 7,      // POTA's park list, the park filters, the parks' outlines, the hidden programs, Contacts
    kChangeDetail = 1u << 8,     // Map Detail's regions; IOTA's group list
    kChangeChrome = 1u << 9,     // what only the chrome shows: the information box, the spot rate, the scale's unit, the legend's place
                                 // and drag, the floating controls' insets
    kChangeChosenSpot = 1u << 10,  // the spot chosen, or no longer: its label is the live layer's, always shown, the others placed round it
    kChangeSunAt = 1u << 11,       // the QSO whose time the sun is drawn for (Sun at: the selected QSO's), with the sun shown
    kChangeInHand = 1u << 12,      // the contact in hand: its call, its place
};

/// A picture layer: its name (its view's identifier is "map.layer." and this), how it follows a gesture, the changes it shows, which
/// of the sidebar's layers (MapLayerId) it draws, and which others' boxes it reads (what it draws keeps clear of theirs): a change of
/// those layers' boxes marks it (lookChanges).
struct PictureLayerSpec {
    PictureLayer layer;
    const char *name;
    Follows follows;
    uint32_t shows;
    std::array<bool, kLayerCount> draws;  // by MapLayerId
    std::array<bool, kLayerCount> reads;  // by MapLayerId
};

namespace layertable {
constexpr std::array<bool, kLayerCount> drawing(std::initializer_list<MapLayerId> ids) {
    std::array<bool, kLayerCount> out{};
    for (MapLayerId id : ids) out[(size_t)id] = true;
    return out;
}
}  // namespace layertable

/// The table, bottom first: what each layer draws (MapPicture.mm's drawing, by the parts' methods) and what makes it stale.
inline constexpr std::array<PictureLayerSpec, kPictureLayerCount> kPictureLayerTable = {{
    // The base map (drawBase) over the view and a margin round it, placed for a pan by whole pixels; at rest Map covers it (or, with
    // the terrain, draws none of it).
    {PictureLayer::Ground, "ground", Follows::Drawn, kChangeView | kChangeDetail, layertable::drawing({}), {}},
    // The base map, Map Detail, the grid, the worked entities' land and areas, the overlays and their names, IOTA's boxes. The
    // counties' names wait for the cities' names (MapLayers.mm, countiesAfterCities).
    {PictureLayer::Map, "map", Follows::Drawn, kChangeView | kChangeLog | kChangeDetail,
     layertable::drawing({kLayerSquares, kLayerCountries, kLayerStates, kLayerCounties, kLayerCq, kLayerItu, kLayerIota}),
     layertable::drawing({kLayerCities})},
    // Day and night and the grey line, the aurora, the spots' heat.
    {PictureLayer::Sky, "sky", Follows::Drawn, kChangeView | kChangeSpots | kChangeClock | kChangeSunAt, layertable::drawing({kLayerSpots}), {}},
    // The cities and their names (and the counties' names after them), the lines to contacts.
    {PictureLayer::Lines, "lines", Follows::Moved, kChangeView | kChangeLog | kChangeDetail, layertable::drawing({kLayerCities, kLayerCounties}),
     {}},
    // The lines from the stations that heard the spots.
    {PictureLayer::SpotLines, "spotlines", Follows::Moved, kChangeView | kChangeLog | kChangeSpots, layertable::drawing({kLayerSpots}), {}},
    // The worked squares and the grid's names, the parks (outlines, badges, labels), the distance rings, the DXCC dots, the contacts,
    // the programs' references.
    {PictureLayer::Markers, "markers", Follows::Moved, kChangeView | kChangeLog | kChangeParks,
     layertable::drawing({kLayerSquares, kLayerCountries, kLayerPota}), {}},
    // The beacons, the spotters, the spots and their labels (the chosen spot's always), your station. The spots' labels keep clear of
    // the cities' names.
    {PictureLayer::Live, "live", Follows::Moved, kChangeView | kChangeLog | kChangeSpots | kChangeClock | kChangeBeacons | kChangeChosenSpot,
     layertable::drawing({kLayerSpots}), layertable::drawing({kLayerCities})},
    // What is chosen, picked out, its path from home, its square, the spotlight, its halo; a search's find.
    {PictureLayer::Selection, "selection", Follows::Moved,
     kChangeView | kChangeLog | kChangeSpots | kChangeSelection | kChangeParks | kChangeDetail | kChangeChrome, layertable::drawing({}), {}},
    // The contact in hand: its ring and its call, over every other mark.
    {PictureLayer::InHand, "inhand", Follows::Moved, kChangeView | kChangeInHand, layertable::drawing({kLayerInHand}), {}},
    // What is under the pointer, picked out (hidden during a gesture).
    {PictureLayer::Hover, "hover", Follows::None, kChangeView | kChangeLog | kChangeSpots | kChangeHover | kChangeParks | kChangeDetail,
     layertable::drawing({}), {}},
    // The spot rate, the legend, the information box, the scale bar, the credit line.
    {PictureLayer::Chrome, "chrome", Follows::None,
     kChangeView | kChangeLog | kChangeSpots | kChangeClock | kChangeBeacons | kChangeSunAt | kChangeParks | kChangeDetail | kChangeChrome,
     layertable::drawing({}), {}},
}};
constexpr const std::array<PictureLayerSpec, kPictureLayerCount> &pictureLayers() { return kPictureLayerTable; }

namespace layertable {
// Whether each entry is at its layer's place: code takes a layer's entry by its number.
constexpr bool inOrder() {
    for (size_t i = 0; i < kPictureLayerCount; ++i)
        if ((size_t)kPictureLayerTable[i].layer != i) return false;
    return true;
}
// The layers that follow a gesture as `f` says.
constexpr PictureLayers following(Follows f) {
    PictureLayers out = 0;
    for (const PictureLayerSpec &s : kPictureLayerTable)
        if (s.follows == f) out |= layerBit(s.layer);
    return out;
}
// Whether every layer of `low` lies below every layer of `high`.
constexpr bool below(PictureLayers low, PictureLayers high) {
    for (size_t i = 0; i < kPictureLayerCount; ++i)
        for (size_t j = 0; j <= i; ++j)
            if ((low & layerBit((PictureLayer)i)) && (high & layerBit((PictureLayer)j))) return false;
    return true;
}
}  // namespace layertable
static_assert(layertable::inOrder(), "the picture layers' table is in PictureLayer's order");

/// The surface's layers and the marks', and both: the picture frame's (each by its entry's `follows`).
constexpr PictureLayers kSurfaceLayers = layertable::following(Follows::Drawn);
constexpr PictureLayers kMarksLayers = layertable::following(Follows::Moved);
constexpr PictureLayers kFrameLayers = kSurfaceLayers | kMarksLayers;
// makeLayers puts the surface's views below the marks' mover, and the views that follow no gesture above the frame; the Night path
// draws the frame's layers bottom first into one picture. Both need the table's order to agree.
static_assert(layertable::below(kSurfaceLayers, kMarksLayers) && layertable::below(kFrameLayers, layertable::following(Follows::None)),
              "the surface lies below the marks, and the picture's frame below the layers that follow no gesture");
static_assert(kSurfaceLayers & layerBit(PictureLayer::Ground), "the ground is the surface's (placed by placeGround during a pan)");

/// The layers the globe's turn draws into its pictures (MapTurn.mm): what lies on the surface and turns with it (the ground's base map
/// is the map layer's there). The marks (the lines, the markers, the spots, the selection, the contact in hand) are hidden while the
/// globe turns, and drawn at the gesture's end.
constexpr PictureLayers kTurnedLayers = layerBit(PictureLayer::Map) | layerBit(PictureLayer::Sky);
static_assert((kTurnedLayers & ~kSurfaceLayers) == 0, "the globe's turn draws only the surface's layers");

/// The layers that show any of `changes`.
inline PictureLayers layersShowing(uint32_t changes) {
    PictureLayers out = 0;
    for (const PictureLayerSpec &s : pictureLayers())
        if (s.shows & changes) out |= layerBit(s.layer);
    return out;
}

// A field added to the look changes its size: name it in the entry below of each layer that draws from it, then set the size here.
// (The same on both of the Mac's 64-bit architectures, as libc++'s set is.)
static_assert(sizeof(ADIFMapLook) == 176, "a new field of ADIFMapLook: add it to lookChanges for the layers that draw from it");

/// The look's fields each layer draws from: a change of the look marks the layers whose fields changed. Hover, the selection and
/// the chrome draw from nearly all of it (their items as the layers below draw them; the legend says what every field shows) and
/// are cheap: any change marks them.
inline PictureLayers lookChanges(const ADIFMapLook &a, const ADIFMapLook &b) {
    auto ground = [](const ADIFMapLook &l) { return std::make_tuple(l.palette, l.terrain); };
    auto map = [](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.terrain, l.textScale, l.reference, l.colorBy, l.areaShade, l.hatch);
    };
    auto sky = [](const ADIFMapLook &l) { return std::make_tuple(l.palette, l.dayNight, l.greyLine, l.sunTime, l.aurora, l.spotHeat); };
    auto lines = [](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.textScale, l.reference, l.paths, l.colorBy, l.lineStyle, l.lineWidth, l.lineOpacity, l.arcs);
    };
    auto spotLines = [](const ADIFMapLook &l) { return std::make_tuple(l.palette, l.colorBy, l.spotLines, l.spotFade, l.arcs); };
    auto markers = [](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.textScale, l.reference, l.colorBy, l.shape, l.fill, l.contact, l.marker, l.hatch, l.rings,
                               l.parkOutlineOnly);
    };
    auto live = [](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.textScale, l.colorBy, l.marker, l.mine, l.beacons, l.spotters, l.spotFade, l.spotLabel.mode,
                               l.spotLabel.khz, l.spotLabel.age, l.spotLabel.snr, l.spotLabel.time);
    };
    auto inHand = [](const ADIFMapLook &l) { return std::make_tuple(l.palette, l.textScale, l.marker); };
    // The boxes of the sidebar's layers an entry draws or reads differ between the two looks.
    auto boxesDiffer = [&](PictureLayer p) {
        const PictureLayerSpec &s = pictureLayers()[(size_t)p];
        for (size_t id = 0; id < kLayerCount; ++id)
            if ((s.draws[id] || s.reads[id]) && (a.layer[id].show != b.layer[id].show || a.layer[id].overlay != b.layer[id].overlay ||
                                                 a.layer[id].labels != b.layer[id].labels))
                return true;
        return false;
    };
    PictureLayers out = layerBit(PictureLayer::Selection) | layerBit(PictureLayer::Hover) | layerBit(PictureLayer::Chrome);
    auto mark = [&](PictureLayer p, bool fieldsDiffer) {
        if (fieldsDiffer || boxesDiffer(p)) out |= layerBit(p);
    };
    mark(PictureLayer::Ground, ground(a) != ground(b));
    mark(PictureLayer::Map, map(a) != map(b));
    mark(PictureLayer::Sky, sky(a) != sky(b));
    mark(PictureLayer::Lines, lines(a) != lines(b));
    mark(PictureLayer::SpotLines, spotLines(a) != spotLines(b));
    mark(PictureLayer::Markers, markers(a) != markers(b));
    mark(PictureLayer::Live, live(a) != live(b));
    mark(PictureLayer::InHand, inHand(a) != inHand(b));
    return out;
}

}  // namespace mapview
