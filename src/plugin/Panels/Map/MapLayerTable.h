// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's picture layers: the map is drawn as these, bottom first, each a view of its own drawn again only when what it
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

#import "Panels/Map/MapView.h"

#include <array>
#include <cstdint>
#include <tuple>

namespace mapview {

/// The picture's layers, bottom first. Ground holds the base map past the view's edges (a layer of its own, MapPicture.mm: a pan by
/// less than its margin places it by whole pixels instead of drawing it again); Ground to Sky are the surface, Lines to Selection the
/// marks; Hover and Chrome stay where they are. (Declared in MapView.h, with PictureLayers, a set of them, and kPictureLayerCount.)
enum class PictureLayer : uint8_t { Ground, Map, Sky, Lines, SpotLines, Markers, Live, Selection, Hover, Chrome };
static_assert((size_t)PictureLayer::Chrome + 1 == kPictureLayerCount, "kPictureLayerCount (MapView.h) counts the layers");
constexpr PictureLayers layerBit(PictureLayer l) { return 1u << (unsigned)l; }
constexpr PictureLayers kAllPictureLayers = (1u << kPictureLayerCount) - 1;
/// How a layer follows a gesture: drawn again for the view at each step (the surface: the map's features; on the globe the turn shows
/// them while its pictures hold the zoom), moved and scaled by the marks' mover until the gesture's end or a pause (the marks: what is
/// drawn on the map; hidden on the globe, and past twice their scale), or not at all (above the picture's frame).
enum class Follows : uint8_t { None, Drawn, Moved };
/// The surface's layers and the marks', and both: the picture frame's.
constexpr PictureLayers kSurfaceLayers = layerBit(PictureLayer::Ground) | layerBit(PictureLayer::Map) | layerBit(PictureLayer::Sky);
constexpr PictureLayers kMarksLayers = layerBit(PictureLayer::Lines) | layerBit(PictureLayer::SpotLines) | layerBit(PictureLayer::Markers) |
                                       layerBit(PictureLayer::Live) | layerBit(PictureLayer::Selection);
constexpr PictureLayers kFrameLayers = kSurfaceLayers | kMarksLayers;

/// The layers the globe's turn draws into its pictures (MapTurn.mm): what lies on the surface and turns with it (the ground's base map
/// is the map layer's there). The marks (the lines, the markers, the spots, the selection) are hidden while the globe turns, and drawn
/// at the gesture's end.
constexpr PictureLayers kTurnedLayers = layerBit(PictureLayer::Map) | layerBit(PictureLayer::Sky);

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
};

/// A picture layer: its name (its view's identifier is "map.layer." and this), how it follows a gesture, the changes it shows, and
/// which of the sidebar's layers (MapLayerId) it draws.
struct PictureLayerSpec {
    PictureLayer layer;
    const char *name;
    Follows follows;
    uint32_t shows;
    std::array<bool, kLayerCount> draws;  // by MapLayerId
};

namespace layertable {
constexpr std::array<bool, kLayerCount> drawing(std::initializer_list<MapLayerId> ids) {
    std::array<bool, kLayerCount> out{};
    for (MapLayerId id : ids) out[(size_t)id] = true;
    return out;
}
}  // namespace layertable

/// The table, bottom first: what each layer draws (MapPicture.mm's drawing, by the parts' methods) and what makes it stale.
inline const std::array<PictureLayerSpec, kPictureLayerCount> &pictureLayers() {
    using namespace layertable;
    static const std::array<PictureLayerSpec, kPictureLayerCount> table = {{
        // The base map (drawBase) over the view and a margin round it, placed for a pan by whole pixels; at rest Map covers it (or,
        // with the terrain, draws none of it).
        {PictureLayer::Ground, "ground", Follows::Drawn, kChangeView | kChangeDetail, drawing({})},
        // The base map, Map Detail, the grid, the worked entities' land and areas, the overlays and their names, IOTA's boxes.
        {PictureLayer::Map, "map", Follows::Drawn, kChangeView | kChangeLog | kChangeDetail,
         drawing({kLayerSquares, kLayerCountries, kLayerStates, kLayerCounties, kLayerCq, kLayerItu, kLayerIota})},
        // Day and night and the grey line, the aurora, the spots' heat.
        {PictureLayer::Sky, "sky", Follows::Drawn, kChangeView | kChangeSpots | kChangeClock | kChangeSunAt, drawing({kLayerSpots})},
        // The cities and their names (and the counties' names after them), the lines to contacts.
        {PictureLayer::Lines, "lines", Follows::Moved, kChangeView | kChangeLog | kChangeDetail, drawing({kLayerCities, kLayerCounties})},
        // The lines from the stations that heard the spots.
        {PictureLayer::SpotLines, "spotlines", Follows::Moved, kChangeView | kChangeLog | kChangeSpots, drawing({kLayerSpots})},
        // The worked squares and the grid's names, the parks (outlines, badges, labels), the distance rings, the DXCC dots, the
        // contacts, the programs' references.
        {PictureLayer::Markers, "markers", Follows::Moved, kChangeView | kChangeLog | kChangeParks,
         drawing({kLayerSquares, kLayerCountries, kLayerPota})},
        // The beacons, the spotters, the spots and their labels (the chosen spot's always), your station.
        {PictureLayer::Live, "live", Follows::Moved, kChangeView | kChangeLog | kChangeSpots | kChangeClock | kChangeBeacons | kChangeChosenSpot,
         drawing({kLayerSpots})},
        // What is chosen, picked out, its path from home, its square, the spotlight, its halo; a search's find.
        {PictureLayer::Selection, "selection", Follows::Moved,
         kChangeView | kChangeLog | kChangeSpots | kChangeSelection | kChangeParks | kChangeDetail | kChangeChrome, drawing({})},
        // What is under the pointer, picked out (hidden during a gesture).
        {PictureLayer::Hover, "hover", Follows::None, kChangeView | kChangeLog | kChangeSpots | kChangeHover | kChangeParks | kChangeDetail,
         drawing({})},
        // The spot rate, the legend, the information box, the scale bar, the credit line.
        {PictureLayer::Chrome, "chrome", Follows::None,
         kChangeView | kChangeLog | kChangeSpots | kChangeClock | kChangeBeacons | kChangeSunAt | kChangeParks | kChangeDetail | kChangeChrome,
         drawing({})},
    }};
    return table;
}

/// The layers that show any of `changes`.
inline PictureLayers layersShowing(uint32_t changes) {
    PictureLayers out = 0;
    for (const PictureLayerSpec &s : pictureLayers())
        if (s.shows & changes) out |= layerBit(s.layer);
    return out;
}

/// The look's fields each layer draws from: a change of the look marks the layers whose fields changed. Hover, the selection and
/// the chrome draw from nearly all of it (their items as the layers below draw them; the legend says what every field shows) and
/// are cheap: any change marks them.
inline PictureLayers lookChanges(const ADIFMapLook &a, const ADIFMapLook &b) {
    auto layers = [](const ADIFMapLook &l, std::initializer_list<MapLayerId> ids) {
        uint32_t bits = 0;
        for (MapLayerId id : ids) bits = bits << 3 | (uint32_t)l[id].show << 2 | (uint32_t)l[id].overlay << 1 | (uint32_t)l[id].labels;
        return bits;
    };
    auto ground = [](const ADIFMapLook &l) { return std::make_tuple(l.palette, l.terrain); };
    auto map = [&](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.terrain, l.textScale, l.reference, l.colorBy, l.areaShade, l.hatch,
                               layers(l, {kLayerSquares, kLayerCountries, kLayerStates, kLayerCounties, kLayerCq, kLayerItu, kLayerIota,
                                          kLayerCities}));
    };
    auto sky = [&](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.dayNight, l.greyLine, l.sunTime, l.aurora, l.spotHeat, layers(l, {kLayerSpots}));
    };
    auto lines = [&](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.textScale, l.reference, l.paths, l.colorBy, l.lineStyle, l.lineWidth, l.lineOpacity, l.arcs,
                               layers(l, {kLayerCities, kLayerCounties}));
    };
    auto spotLines = [&](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.colorBy, l.spotLines, l.spotFade, l.arcs, layers(l, {kLayerSpots}));
    };
    auto markers = [&](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.textScale, l.reference, l.colorBy, l.shape, l.fill, l.contact, l.marker, l.hatch, l.rings,
                               l.parkOutlineOnly, layers(l, {kLayerSquares, kLayerCountries, kLayerPota}));
    };
    auto live = [&](const ADIFMapLook &l) {
        return std::make_tuple(l.palette, l.textScale, l.colorBy, l.marker, l.mine, l.beacons, l.spotters, l.spotFade, l.spotLabel.mode,
                               l.spotLabel.khz, l.spotLabel.age, l.spotLabel.snr, l.spotLabel.time,
                               layers(l, {kLayerSpots, kLayerCities}));  // the cities' names: the spots' labels keep clear of them
    };
    PictureLayers out = layerBit(PictureLayer::Selection) | layerBit(PictureLayer::Hover) | layerBit(PictureLayer::Chrome);
    if (ground(a) != ground(b)) out |= layerBit(PictureLayer::Ground);
    if (map(a) != map(b)) out |= layerBit(PictureLayer::Map);
    if (sky(a) != sky(b)) out |= layerBit(PictureLayer::Sky);
    if (lines(a) != lines(b)) out |= layerBit(PictureLayer::Lines);
    if (spotLines(a) != spotLines(b)) out |= layerBit(PictureLayer::SpotLines);
    if (markers(a) != markers(b)) out |= layerBit(PictureLayer::Markers);
    if (live(a) != live(b)) out |= layerBit(PictureLayer::Live);
    return out;
}

}  // namespace mapview
