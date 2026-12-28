// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's view, ADIFMapView, and the types its files share. MapView.mm holds the view (the plane, the pointer, the
// legend, the hit test); MapLayers.mm draws the map's parts, one method each; MapCaches.h is what they keep between frames;
// MapPicture.mm the picture's layers they are drawn in (MapLayerTable.h: which parts, and what makes each stale); MapGesture.mm
// follows a gesture with them, and MapTurn.mm turns the globe on the GPU meanwhile. Each category names its own file below.
//
// Hosting:   the map's area of the Map's window (map.host), made by MapWindow.mm (makeMapView).
// Threading: the main thread (AppKit and the drawing; Debug builds assert it where the kept drawing is used).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Panels/Map/MapSignposts.h"

#include "adif_detail.h"
#include "adif_needs.h"
#include "adif_palette.h"
#include "adif_place.h"
#include "adif_projection.h"
#include "adif_satellites.h"
#include "adif_spots.h"
#include "adif_world.h"
#include "adif_worked.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <tuple>
#include <unordered_map>
#include <utility>
#include <vector>


/// A DXCC entity the log worked, as the map shows it: where its dot goes, its QSOs and its own land.
struct ADIFMapEntity {
    int dxcc = 0;                     ///< its entity code (the country data's)
    double lat = 0, lon = 0;          ///< its place in the country data: where its dot goes
    std::vector<size_t> qsos;         ///< into MapData::qsos
    bool confirmed = false;           ///< a QSO with it is confirmed
    std::string name;                 ///< its name, as the country data gives it
    std::vector<adif::RingRef> land;  ///< the entity's own land (adif::dxccRings); empty: a dot
};

/// What the pointer is over, or what was clicked: its kind, and what `index` (and for an area, `layer`) points into.
struct ADIFMapHit {
    /// What was found; `index` points into what each kind names.
    enum Kind {
        None,     ///< nothing: no place there (off the map), or nothing asked yet
        Square,   ///< a worked grid square: into MapData::squares
        Dxcc,     ///< a worked DXCC entity, its land or its dot: into the view's entities
        Park,     ///< a program's reference at its QSOs' grid: into MapData::parks
        Contact,  ///< a contact's marker: into the view's contacts
        Iota,     ///< an IOTA group: into ADIFIotaGroups()
        Pota,     ///< a POTA park, its badge, dot or outline: into ADIFPotaParks()
        Area,     ///< a worked area of `layer` (a US state or county, a CQ or ITU zone): into adif::areaIndex
        Spot,     ///< a spotted station: into the view's spots
        Spotter,  ///< a station that heard spots: into the view's spotters
        Empty,    ///< a place with nothing of the layers' (open sea, a square not worked)
        Beacon,   ///< an NCDXF beacon: into adif::kBeacons
        InHand,   ///< the contact in New QSO, the only one: index 0
        Satellite ///< an amateur satellite: into the view's satellites
    } kind = None;
    std::string square;  ///< the 4-character square under the point (always set on the map)
    size_t index = 0;    ///< into what `kind` names
    int layer = 0;       ///< Area: the MapLayerId
};

/// The picture a legend row draws before its text, in its colour; a heading and plain text draw none.
enum class LegendMark : uint8_t {
    Swatch,         ///< a filled square: a colour of the map's
    Dot,            ///< a DXCC entity too small to shade
    Triangle,       ///< a POTA park at the QSO's grid
    Diamond,        ///< another program's reference
    Star,           ///< your station
    Line,           ///< a line to a contact, in the lines' style
    Contact,        ///< a contact's marker, as the look draws it (pin, dot or crosshair: Map Display)
    Heading,        ///< a section's heading, bold
    Text,           ///< plain text: the globe's centre, the hint under the rest
    DashedBox,      ///< an IOTA group not worked
    ParkHunted,     ///< a park badge: hunted
    ParkActivated,  ///< a park badge: activated
    ParkNotWorked,  ///< a park badge, smaller: not worked
    Spotter,        ///< a station that heard the spots
    Spot,           ///< a spotted station
    PotaSpot,       ///< a POTA activator spotted
    Beacon,         ///< an NCDXF beacon's mast
    InHand,         ///< the contact in New QSO
    InHandRough,    ///< the same, only its country known
    Satellite,           ///< an amateur satellite
    SatelliteFootprint,  ///< a satellite's footprint
    SatelliteTrack,      ///< the chosen satellite's next orbit
    Disclosure,          ///< a triangle, open or closed (`off`): a click shows or hides the rows under it
};

/// A row of the legend: what it shows (its picture and colour, its text), what a click turns off or on, and the layer it belongs to.
struct ADIFLegendRow {
    LegendMark mark;          ///< the picture before its text
    NSColor *color;           ///< the picture's colour (nil for a heading or text)
    std::string text;         ///< its text, in the language shown
    std::string toggle = "";  ///< what a click turns off or on (onLegendToggle); "" nothing
    bool off = false;         ///< turned off: drawn faded
    bool note = false;        ///< a hint under the rest, quieter
    int layer = -1;           ///< the MapLayerId whose section or colour key it is in; -1 the view's own
};

/// A row of the legend as VoiceOver reads it (MapAccessibility.mm): its text, where it was drawn last (the view's coordinates), its
/// layer, what a press turns off or on ("" nothing) and whether that is off; a heading starts a section of its own.
struct ADIFLegendSpoken {
    std::string text;            ///< its text, as drawn
    NSRect rect = NSZeroRect;    ///< where it was drawn last, in the view's coordinates
    int layer = -1;              ///< the MapLayerId of its section; -1 the view's own
    std::string toggle;          ///< what a press turns off or on; "" nothing
    bool off = false, heading = false;  ///< `off`: turned off; `heading`: a section's heading
    bool disclosure = false;            ///< a press opens or closes the lines under it
};

/// The Map's layers of areas. Each has Show (the areas worked in the log, shaded), Overlay (every area outlined) and Labels (their
/// names or numbers); Cities has no Show. Spots: Show marks the stations spotted now, Overlay draws a line from each spotter, Labels
/// their calls. The contact in hand (New QSO's): Show marks it. Their entries are in MapLayerTable.h (mapLayers).
enum MapLayerId {
    kLayerSquares,    ///< grid squares: the worked ones, the Maidenhead grid
    kLayerCountries,  ///< DXCC entities: their land or dots, the countries' outlines
    kLayerStates,     ///< US states
    kLayerCounties,   ///< US counties
    kLayerCq,         ///< CQ zones
    kLayerItu,        ///< ITU zones
    kLayerPota,       ///< POTA parks
    kLayerIota,       ///< IOTA groups
    kLayerCities,     ///< cities (no Show)
    kLayerSpots,      ///< the spots, their spotters and the lines from them
    kLayerInHand,     ///< the contact in hand
    kLayerSatellites, ///< the amateur satellites, the chosen one's footprint and track
    kLayerCount       ///< how many there are
};
/// One layer's three boxes in the sidebar.
struct LayerState {
    bool show = false, overlay = false, labels = true;  ///< its Show, Overlay and Labels boxes
};

/// How the map looks: Map Display's choices (Settings), the sidebar's palette and Colour by, and the layers' boxes, read from the
/// settings by savedLook (Map.mm); setLook: marks only the picture's layers that draw from the fields that changed.
struct ADIFMapLook {
    int colorBy = 0;    ///< 0 confirmation, 1 band, 2 mode, 3 QSO count, 4 year first worked
    int palette = 0;    ///< 0 standard, 1 colour-blind safe, 2 high contrast, 3 light (print), 4 Night (red: Night Mode's)
    int shape = 0;      ///< markers: 0 by layer (DXCC dots, park triangles, program diamonds), 1 circles, 2 squares
    int fill = 0;       ///< worked squares: 0 solid, 1 translucent, 2 outline
    int contact = 0;    ///< contacts: 0 pins, 1 dots, 2 crosshairs
    int lineStyle = 0;  ///< lines to contacts: 0 solid, 1 dashed, 2 dotted
    int lineWidth = 1;  ///< 0 thin, 1 medium, 2 thick
    double marker = 1;  ///< marker size factor
    int legend = 1;  ///< 0 off, 1 top right, 2 bottom left, 3 top left, 4 bottom right
    bool legendWide = false;  ///< across the map (along its bottom edge, or its top for 1 and 3), not a column
    bool spotRate = false;    ///< the Spots layer's rate (spots a minute) in the top right corner
    double textScale = 1;  ///< the map's text: 1 standard, 1.25 large
    bool hatch = false;    ///< worked areas not confirmed hatched: confirmation shown besides colour
    bool rings = false, paths = false, mine = true;  ///< distance rings round home; lines to contacts; your station's star
    /// The legend's entries clicked off ("need.newdxcc", "band.20m", "spot.pota"): those spots hidden while the legend shows the entry
    /// (adif "program.X" entries are hiddenPrograms instead).
    std::set<std::string> legendHidden;
    bool arcs = true;      ///< on the globe, lines to contacts arch over it
    int lineOpacity = 1;   ///< lines to contacts: 0 faint, 1 medium, 2 solid
    int areaShade = 1;     ///< worked areas (DXCC, states, counties, zones): 0 light, 1 medium, 2 strong
    bool dayNight = false; ///< the night side shaded, and the terminator
    bool greyLine = false; ///< the twilight band (sun from 0 to 6 degrees below the horizon) tinted
    int sunTime = 0;       ///< 0 now, 1 the selected QSO's time
    /// Spots: the stations that heard them: 0 hidden, 1 faint grey markers, 2 markers, 3 markers and calls.
    int spotters = 2;
    /// Spots: the lines from the spotters (Overlay): 0 the band's colour, 1 faint in it, 2 faint grey.
    int spotLines = 0;
    /// Spots: what the labels show under each call.
    adif::SpotLabel spotLabel;
    /// Spots: older spots fainter.
    bool spotFade = true;
    /// POTA: a park with a downloaded outline big enough to see shows the outline (and its label) without its badge.
    bool parkOutlineOnly = false;
    /// How strongly the reference layers show (the grid, the overlays' lines and names, the distance rings): 0 strong, 1 subtle,
    /// 2 faint.
    int reference = 1;
    /// The rest of the map dimmed round what is chosen.
    bool spotlight = false;
    int terrain = 0;  ///< the land's shaded relief (relief.jpg, Natural Earth): 0 off, 1 subtle, 2 strong
    bool flags = true;  ///< the DXCC entities' flags beside their names and calls (the list, the selected panel)
    /// Propagation: the OVATION aurora (solar::aurora), the NCDXF beacons, the spots shown as a heat map.
    bool aurora = false, beacons = false, spotHeat = false;
    /// Satellites: at their height on the globe; every one's track and footprint (coverage), the chosen one's always.
    bool satelliteOrbits = true, satelliteTracks = false, satelliteCoverage = false;
    int trackStyle = 1, trackWidth = 1, trackColour = 0;  ///< their tracks' line (Map Display)
    /// Each layer's boxes, by MapLayerId. Squares: Show the worked squares, Overlay the Maidenhead grid, Labels its names.
    /// Countries: Show each worked DXCC entity's land. POTA and IOTA need their lists (downloaded in Settings).
    std::array<LayerState, kLayerCount> layer;
    /// A layer's boxes.
    const LayerState &operator[](MapLayerId l) const { return layer[(size_t)l]; }
};

/// A station that heard a spotted station (a cluster's spotter, an RBN skimmer, a PSKReporter receiver's sender), where it is, and
/// what it reported.
struct ADIFSpotHeard {
    std::string call;  ///< as the source gives it ("W3LPL-#")
    double lat = 0, lon = 0;  ///< where it is
    long long epoch = 0;      ///< when it reported (Unix seconds)
    adif::SpotSource source = adif::SpotSource::Spothole;  ///< where the report came from
    bool hasSnr = false;  ///< it gave a signal-to-noise ratio
    int snr = 0;          ///< that ratio (dB)
};

/// A station spotted, where it is on the map, and the stations that heard it.
struct ADIFMapSpot {
    adif::Spot spot;  ///< the newest spot of this station on this band
    double lat = 0, lon = 0;  ///< where it is marked
    bool exact = false;  ///< at its 6-character grid; else its grid square or country
    bool rough = false;  ///< no grid and no exact place: at its country's (from the country data or Spothole), so its distance is rough
    std::vector<ADIFSpotHeard> heard;  ///< newest first, one per spotter, at most 12, each where it is
    adif::SpotStatus status;           ///< what it means for the log (set by the view)
    std::string watched;               ///< what on your watch list it is for (adif::watchedFor), "" when nothing
    /// Hunting's (adif_chase.h, set by the Map): how much it offers you.
    int score = 0;
    /// Hunting's: why, in words.
    std::string why;
    /// Hunting's: its place in the order (1 the best; 0 no opportunity).
    size_t rank = 0;
    int reason = -1;  ///< its most valuable reason (adif::chase::Reason); -1 none
};

/// A line of the information box (what is known about a clicked spot or spotter): a heading, or a label and its value.
struct ADIFInfoRow {
    std::string label, value;  ///< a heading's text is its label
    bool heading = false;      ///< a heading, bold, across the box
};

/// A station that heard spotted stations, one marker for all of them.
struct ADIFMapSpotter {
    std::string call;  ///< the first spot's spotter, as the source gives it
    double lat = 0, lon = 0;    ///< where it is
    std::vector<size_t> spots;  ///< into the view's spots
};

/// QSOs at one exact place (MapQso::located), for the Contacts layer.
struct ADIFMapContact {
    double lat = 0, lon = 0;   ///< the place
    std::vector<size_t> qsos;  ///< into MapData::qsos
};

/// The contact in hand (the one New QSO holds, not logged yet), for its marker: its call, and where it is and how that is known.
struct ADIFMapInHand {
    std::string call;          ///< as typed in New QSO
    adif::ContactPlace place;  ///< where it is, and how that is known
    /// Whether there is one to mark: a call and a place.
    explicit operator bool() const { return !call.empty() && place; }
    /// The same call at the same place, known the same way.
    bool operator==(const ADIFMapInHand &o) const { return call == o.call && place == o.place; }
    /// Not the same.
    bool operator!=(const ADIFMapInHand &o) const { return !(*this == o); }
};

/// An amateur satellite where it is now (worked out each second by the Map: MapSatellites.mm).
struct ADIFMapSatellite {
    long long catalog = 0;                ///< its catalog number, which it is known by from one second to the next
    std::string name;                     ///< the name amateurs know it by
    double lat = 0, lon = 0;              ///< the place under it
    double heightKm = 0;                  ///< its height over it
    double speedKmS = 0;                  ///< its speed along its orbit
    double footprintKm = 0;               ///< its footprint's radius over the ground
    adif::SpacePoint at{0, 0, 0};         ///< where it is drawn in space (mapSatelliteHeight), turning with the Earth
    bool fromStation = false;             ///< `look` is known: your station has a place
    adif::sat::Look look;                 ///< how it looks from your station
    unsigned kind = 0;                    ///< its type, which colours it: the adif::sat::Kind of its main transmitter, 0 none to work
    bool inactive = false;                ///< it doesn't work now: drawn faint
};
/// What the legend says of the satellite in hand (SatellitePasses.mm): its name, its frequencies and orbit in words, a line each, and
/// its six Keplerian elements, shown while `open`.
struct ADIFMapSatelliteNotes {
    std::string name;                   ///< "" none in hand
    std::vector<std::string> lines;     ///< frequencies, then the orbit in words
    std::vector<std::string> elements;  ///< the six elements and the catalog number
    bool open = false;                  ///< the elements show
    /// Whether they read the same.
    bool operator==(const ADIFMapSatelliteNotes &o) const { return name == o.name && lines == o.lines && elements == o.elements && open == o.open; }
};
/// A satellite's path: at each step the place under it (lon, lat), and where it is drawn in space as ADIFMapSatellite's `at`.
struct ADIFMapSatellitePath {
    std::vector<std::pair<double, double>> ground;
    std::vector<adif::SpacePoint> space;  ///< as many
};
/// A satellite's track.
struct ADIFMapSatelliteTrack {
    long long catalog = -1;           ///< whose
    unsigned kind = 0;                ///< its type, as ADIFMapSatellite's
    ADIFMapSatellitePath past, next;  ///< the last ten minutes; as far ahead as Map Display says
    /// Its passes over your station, while Show Its Passes marks them: when each rises, and its path meanwhile.
    std::vector<std::pair<std::string, ADIFMapSatellitePath>> passes;
};

/// What colours a square or a DXCC dot, over its QSOs.
struct ADIFMapAgg {
    std::string band;  ///< the band with the most QSOs (ties: the lower band)
    int mode = 2;      ///< the mode group with the most QSOs: 0 CW, 1 phone, 2 data
    size_t count = 0;  ///< how many QSOs
    int year = 0;      ///< the first QSO's year
    bool confirmed = false;  ///< any of them confirmed
};

/// Your QSOs with a POTA park: hunting it (POTA_REF) and activating it (MY_POTA_REF).
struct ADIFParkWork {
    std::vector<size_t> hunted, activated;  ///< into MapData::qsos
};
/// A POTA park's marker in the view: its index in ADIFPotaParks(), and where it is (the park's place, the middle of its badge).
struct ADIFParkSpot {
    size_t park = 0;         ///< into ADIFPotaParks()
    NSPoint at = NSZeroPoint;  ///< where it is in the view
    bool pin = false;        ///< a park you worked (a larger badge); else one you haven't
    bool activated = false;  ///< a park you activated
    ADIFMapAgg agg;          ///< a hunted park's QSOs, for its colour
    bool small = false;      ///< a smaller badge, where many parks show
    bool dot = false;        ///< a small dot, where too many badges would show
    bool outlined = false;   ///< its outline drawn instead of a badge (Map Display: outline only)
};

namespace mapview {

/// The most the map zooms in where no Map Detail region is: city level, a kilometre some 30 points across.
constexpr double kMaxZoom = 1024;
/// A contact pin's head radius (times the look's marker size); the head is 2.2 of these above the point.
constexpr double kPin = 4;

/// The map's palettes (adif_palette.h).
using adif::MapPalette;
/// A colour from 0xRRGGBB, in sRGB.
NSColor *rgb(unsigned hex, CGFloat a = 1);
/// A palette by its number (ADIFMapLook::palette); the palettes and band colours are adif_palette's, which the tests check.
const MapPalette &paletteAt(int i);
/// The context's fill colour from 0xRRGGBB.
void setFill(CGContextRef ctx, unsigned hex, CGFloat a = 1);
/// The context's stroke colour from 0xRRGGBB.
void setStroke(CGContextRef ctx, unsigned hex, CGFloat a = 1);
/// Whether a mark in this colour needs a light edge to show on a dark map (60m's navy): its luminance under 0.22.
bool darkColour(NSColor *c);
/// Whether a mark in this colour takes a light edge on this palette: a dark colour on a dark map, and by Night every colour.
bool lightEdge(NSColor *c, const MapPalette &pal);
/// A light edge's alpha by Night, white over its mark: 4.1:1 against Night's land, 5.1:1 against its ocean.
constexpr CGFloat kNightEdge = 0.85;
/// POTA's conifer, h tall, its middle at c.
NSBezierPath *ADIFTreePath(NSPoint c, double h);
/// Whether a spot is a POTA activator's.
bool potaSpot(const adif::Spot &s);

/// Another program the map lists, with what its references are; any other SIG in the log follows.
struct ProgramInfo {
    const char *key, *label;  ///< its SIG ("WWFF"); its name and what it counts ("WWFF (parks)"), to translate
};
/// The programs the map lists, in their order.
extern const ProgramInfo kPrograms[];
/// How many kPrograms has.
extern const size_t kProgramCount;

/// An overlay's areas, read once, with each area's extent for deciding when its name fits.
struct OverlayCache {
    std::vector<adif::OverlayArea> areas;           ///< the overlay's areas, in its order
    std::vector<std::pair<double, double>> span;  ///< each area's longitude and latitude extent
};
/// An overlay's areas, read the first time they are asked for and kept while the plugin runs (their addresses don't change).
const OverlayCache &overlay(adif::Overlay o);
/// Natural Earth's 1:10m detail (basemap::detail); empty without its file (the map then stays on the 1:50m
/// maps).
const adif::MapDetail &mapDetail();
/// The web map zoom level the map's zoom matches (Natural Earth's zoom levels are a web map's: the whole world is about 2 at 1x).
double webZoom(double zoom);
/// A base map layer projected onto the plane, its shapes up to `maxRank`; on the globe cut where they go behind
/// (adif::projectShape). Kept for the last three projections used (the view's, the globe's turn's world, the one before), and owned
/// by that store: don't release it. Main thread only.
CGPathRef projectedLayer(const adif::Projector &pr, adif::MapLayer l, int maxRank = 99);
/// The overlay a layer of worked areas is drawn from (states, counties, CQ and ITU zones).
inline adif::Overlay layerOverlay(int layer) {
    return layer == kLayerStates ? adif::Overlay::UsStates : layer == kLayerCounties ? adif::Overlay::UsCounties
           : layer == kLayerCq   ? adif::Overlay::CqZones
                                 : adif::Overlay::ItuZones;
}

/// The plane as the view shows it: the view's middle, the plane point there and the points (pixels) a plane unit takes. The one
/// place a plane point becomes a view point and back, so a path made from pieces kept on the plane has the same numbers as one made
/// from the shape again.
struct ViewTransform {
    double midX = 0, midY = 0, cx = 0, cy = 0, ppu = 1;  ///< the view's middle; the plane point there; the points a plane unit takes
    /// A plane point in the view.
    NSPoint toView(double x, double y) const { return NSMakePoint(midX + (x - cx) * ppu, midY + (y - cy) * ppu); }
    /// A view point on the plane.
    void toPlane(NSPoint p, double *x, double *y) const {
        *x = cx + (p.x - midX) / ppu;
        *y = cy + (p.y - midY) / ppu;
    }
    /// A box of the plane in the view. A plane point's view point grows with it, so the box's corners are the view points of the
    /// plane box's: exactly the bounds of a path made of the points inside it.
    NSRect toView(double minX, double minY, double maxX, double maxY) const {
        NSPoint a = toView(minX, minY), b = toView(maxX, maxY);
        return NSMakeRect(a.x, a.y, b.x - a.x, b.y - a.y);
    }
};

/// What the drawing keeps between frames (MapCaches.h).
struct MapCaches;
/// A shape's pieces kept on the plane (MapCaches.h).
struct PlaneShape;
/// detailPath's path, kept in `caches` while the projection, the layer and the shapes in the box stay the same; owned by the cache
/// (valid for this frame and the next: don't release it).
CGPathRef keptDetailPath(MapCaches &caches, const adif::Projector &pr, adif::DetailLayer l, bool polygons, double west, double south,
                         double east, double north, const std::function<bool(int)> &keep);
/// A base map layer's path for a tile of the globe's turn's pictures (MapTurn.mm): its pieces projected once for `caches`' projection,
/// thinned to its tolerance (MapCaches::thin) and cut to the tile's box on the plane (cutPieces). The caller releases it.
CGPathRef turnBasePath(MapCaches &caches, const adif::Projector &pr, adif::MapLayer l, int maxRank, double minX, double minY, double maxX,
                       double maxY);
/// That layer's pieces projected into `caches` for `pr` shape by shape until `deadline` (seconds of CLOCK_UPTIME_RAW; one shape at
/// least): true once all are.
bool keepTurnBase(MapCaches &caches, const adif::Projector &pr, adif::MapLayer l, int maxRank, double deadline);

/// One of the picture's layers (MapLayerTable.h, where they are listed and defined).
enum class PictureLayer : uint8_t;
/// A set of the picture's layers, a bit each (layerBit).
using PictureLayers = uint32_t;
/// How many layers the picture has.
constexpr size_t kPictureLayerCount = 12;

/// Where the ground (MapPicture.mm) was drawn from: the plane point at its corner, on a lattice of the map's own, and what it was drawn
/// for. A pan that keeps that point moves the ground by whole pixels rather than drawing it again.
struct GroundPlace {
    bool drawn = false;                   ///< it has been drawn
    double ax = 0, ay = 0, ppu = 0;       ///< the plane point at the ground's corner; the points a plane unit takes
    int kind = -1;                        ///< the projection
    double lat = 0, lon = 0;              ///< where the globe is turned
    int palette = -1, terrain = 0;        ///< the look's palette and terrain it shows
    bool full = false;                    ///< the whole base map, the terrain's (shown at rest), or only a margin round the view
    double width = 0, height = 0, scale = 0;  ///< the view's size and backing scale
    /// Where the plane point fell within its pixel when the ground was drawn (in points, under a pixel): kept, not compared, so a pan
    /// by whole pixels moves the ground to exactly where drawing it again would put it.
    double phaseX = 0, phaseY = 0;
    /// Drawn for the same place, view and look (the phase aside).
    bool operator==(const GroundPlace &o) const {
        return drawn == o.drawn && ax == o.ax && ay == o.ay && ppu == o.ppu && kind == o.kind && lat == o.lat && lon == o.lon &&
               palette == o.palette && terrain == o.terrain && full == o.full && width == o.width && height == o.height && scale == o.scale;
    }
};

/// The view a picture was drawn for: the plane's centre and the points a plane unit takes, the zoom; on the globe, where it is turned.
struct DrawnView {
    int kind = -1;  ///< the projection
    double cx = 0, cy = 0, ppu = 1, zoom = 1, lat = 0, lon = 0;  ///< the plane's centre, points a unit, zoom; where the globe is turned
    /// The same view.
    bool operator==(const DrawnView &o) const {
        return kind == o.kind && cx == o.cx && cy == o.cy && ppu == o.ppu && zoom == o.zoom && lat == o.lat && lon == o.lon;
    }
    /// Another view.
    bool operator!=(const DrawnView &o) const { return !(*this == o); }
};

/// A gesture under way (MapGesture.mm): a run of steps the user is in the middle of. Each step changes the view's numbers as a single
/// change does; the surface (the map's features) follows each step, drawn again or (the globe) turned on the GPU, and the marks are
/// moved with it (hidden on the globe); the marks are drawn sharp when the gesture ends (or a zoom pauses).
struct Gesture {
    /// What is moving the view, and so what ends it: a drag (its mouseUp), a trackpad's or Magic Mouse's scroll (its phase ended or
    /// cancelled, then its momentum's end), a pinch (its phase), a mouse's wheel (a quiet time), a held key's repeats (its keyUp).
    enum class Kind { None, Drag, Scroll, Pinch, Wheel, Keys };
    Kind kind = Kind::None;  ///< None: no gesture under way
    /// The view when it began, and the views the surface's and the marks' layers were last drawn for (the surface's at each step it
    /// is drawn; the marks' at a pause).
    DrawnView began, surface, marks;
    bool globe = false;           ///< on the globe
    bool zoomed = false;          ///< the zoom changed: a pause draws the marks for the view then
    bool cut = false;             ///< a frame's terrain drawn from a cut of it (MapRelief.mm): the surface drawn again at its end
    int drawn = 0;                ///< steps whose surface was drawn (not turned)
    int turnedSteps = 0;          ///< steps turned on the GPU (MapTurn.mm)
    PictureLayers held = 0;       ///< the layers marked meanwhile (the spots, data, a setting): drawn in the end's frame
    bool turned = false;          ///< the globe turned on the GPU at this step (MapTurn.mm), over the surface
    bool momentumAwaited = false;  ///< a scroll's fingers lifted: its momentum may follow (the quiet time waits for it)
    uint64_t start = 0;           ///< its signpost interval's start (mach_absolute_time), for the benchmark's hook
    /// After it ended: the interval from its end until its sharp frame is drawn ("gestureSettle"), kept over the next gesture's state.
    bool settling = false;
    /// That interval's start (mach_absolute_time).
    uint64_t settleStart = 0;
};

}  // namespace mapview

/// What the map's parts share while a frame or a layer is drawn: set up by prepareFrame:in: (drawBase draws from it), read by the rest.
struct MapDrawCtx {
    CGContextRef ctx = nullptr;                       ///< the context drawn in; nil when there is no room yet
    NSRect b = NSZeroRect;                            ///< the area drawn: the view's bounds, or the ground's with its margin
    const adif::MapPalette *pal = nullptr;            ///< the look's palette
    CGFloat ink = 0;  ///< 1 on a dark map, 0 on a light one
    double ppu = 1;                                   ///< the points a plane unit takes
    bool globe = false, curved = false;               ///< on the globe; a projection that curves the grid's lines
    NSBezierPath *world = nil;                       ///< the world's outline in the view
    double west = 0, south = 0, east = 0, north = 0;  ///< the longitudes and latitudes in view
    double squareW = 0, fieldW = 0;                  ///< a grid square's and field's width on screen
    /// County names wait for city names, and go only where they're clear of them.
    bool countiesAfterCities = false;
    /// The county names waiting, and where each goes.
    std::vector<std::pair<NSString *, NSRect>> countyNames;
    /// Their attributes.
    NSDictionary *countyAttrs = nil;
    std::vector<NSRect> taken;  ///< city names and dots
    CGFloat ref = 1;            ///< the reference layers' strength (Map Display), times their alphas
    /// Places worked out for a later layer without drawing (the counties' names for the lines layer's cities, the cities' boxes for
    /// the spots' labels): drawOverlays and drawCities do what they do but draw nothing.
    bool collectOnly = false;
    bool margin = false;  ///< the ground's margin: the base map without its terrain (MapPicture.mm)
};

/// Map Detail's tiles, decoded (MapOsm.mm).
struct OsmCache;

/// The map, in one of four projections. Scroll or pinch to zoom (a trackpad's two-finger scroll pans), drag to pan, double-click to
/// zoom in, + and - keys, 0 for the whole world. On the globe, dragging, a two-finger scroll and the arrow keys turn it instead.
/// Its instance variables are here so the categories in the Map's other files can read them.
@interface ADIFMapView : NSView {
    adif::MapData _data;                      ///< the log's map data (setData:entities:)
    std::vector<ADIFMapEntity> _entities;     ///< the DXCC entities worked
    std::vector<ADIFMapContact> _contacts;    ///< the QSOs at each exact place (setData:entities:)
    std::vector<ADIFMapAgg> _squareAgg, _entityAgg, _contactAgg;  ///< what colours each square, entity and contact, by index
    std::vector<bool> _entityDot;  ///< drawn as a dot: no land at this scale, or too small on screen
    /// The worked areas of the States, Counties, CQ and ITU layers: area name -> its QSOs.
    std::array<std::map<std::string, std::vector<size_t>>, kLayerCount> _areaQsos;
    /// What colours each of those areas.
    std::array<std::map<std::string, ADIFMapAgg>, kLayerCount> _areaAgg;
    std::map<std::string, std::vector<size_t>> _iotaQsos;  ///< IOTA reference -> its QSOs (into _data.qsos)
    std::map<std::string, ADIFParkWork> _potaWork;         ///< a POTA park, as the list writes it -> your QSOs there
    std::vector<ADIFParkSpot> _potaSpots;                  ///< where the parks' markers are (placeParks)
    adif::MapFilter _parkFilter;  ///< the Filters' places, for parks not worked
    BOOL _filterParks;             ///< "Apply to POTA parks"
    adif::ParkPlaces _parkPlaces;  ///< the park filter (POTA parks in), for parks not worked
    std::string _parkPlacesName;   ///< its name, for the legend
    std::unordered_map<size_t, std::string> _parkCounties;  ///< a park's county (parkCounty), as asked for
    uintptr_t _parkCountiesFor;                              ///< the park list they are for
    /// What the parks were last placed for (placeParks): placed again when any of it changes.
    std::tuple<double, double, double, double, double, int, double, double, double, int, uintptr_t, size_t, int, uintptr_t, size_t> _parksPlacedFor;
    int _dataGeneration;                                   ///< counts setData, for placeParks
    std::vector<std::string> _bands;  ///< in the data, frequency order
    int _minYear, _maxYear;           ///< the log's first and last QSOs' years (0: none)
    adif::Projector _pr;    ///< in use: the globe turned to wherever you dragged it
    adif::Projector _base;  ///< as chosen: the globe centred on home
    bool _hasHome;                   ///< your station's place is known
    double _homeLat, _homeLon;       ///< where it is
    NSString *_homeGrid;             ///< its grid ("" none)
    double _cx, _cy, _zoom;  ///< the view's centre on the plane, and its zoom
    ADIFMapHit _hover, _selected;  ///< what is under the pointer; what was chosen
    NSPoint _down;     ///< where the button went down, in the view
    BOOL _held;  ///< the button went down on the map, and hasn't come up
    BOOL _dragged;     ///< the pointer moved with the button down: no click
    NSTrackingArea *_tracking;  ///< the view's, for mouseMoved and mouseExited
    /// Backs showContacts, here so the layers (MapLayers.mm) can read it; the four below back their properties too.
    BOOL _showContacts;
    std::set<std::string> _hiddenPrograms;  ///< backs hiddenPrograms
    std::map<std::string, size_t> _qsosPerBand;  ///< backs qsosPerBand
    ADIFMapLook _look;                     ///< backs look
    BOOL _newQsoOpen;                      ///< backs newQsoOpen
    std::shared_ptr<OsmCache> _osm;        ///< Map Detail's tiles decoded (MapOsm.mm); dropped when the regions change
    BOOL _osmDrawn;  ///< OpenStreetMap detail is showing: credit it
    int _osmZoom;    ///< the zoom of the tiles it drew last (for the tests)
    uint8_t _outlineCredit;  ///< park outlines drawn from: 1 OSM, 2 PAD-US, 4 pota-map.info
    std::vector<ADIFMapSpot> _spots;  ///< newest first
    std::vector<ADIFMapSpotter> _spotters;  ///< the stations that heard them, from _spots
    std::vector<ADIFInfoRow> _info;         ///< the information box, bottom right; empty: none
    ADIFMapInHand _inHand;                  ///< the contact in hand; none: no marker (ContactInHand.mm)
    std::vector<ADIFMapSatellite> _satellites;  ///< the satellites shown, where they are now (MapSatellites.mm)
    std::vector<ADIFMapSatelliteTrack> _satelliteTracks;  ///< the tracks drawn
    ADIFMapSatelliteNotes _satelliteNotes;      ///< the legend's section for the one in hand
    adif::WorkedIndex _worked;              ///< what the whole log has worked, for the spots
    long long _spotsNow;             ///< when the spots were given, for their age
    long long _spotMaxAge;           ///< the Spots filter's age (fading); 0 any
    NSEdgeInsets _clearInsets;       ///< the edges the window's floating controls cover
    NSRect _legendFrame;             ///< where the legend was drawn last; empty: none
    NSArray<NSString *> *_foundLines;     ///< the card's lines under its heading
    std::string _foundGrid, _foundLabel;  ///< a search's grid square; its station's call
    BOOL _foundPlace;                     ///< a station is marked at _foundLat, _foundLon
    double _foundLat, _foundLon;          ///< where that station is
    NSRect _rateFrame;               ///< the spot rate's box, top right; empty: none
    NSRect _infoFrame;               ///< the information box, bottom right; empty: none
    BOOL _satellitesFiltered;        ///< the satellites' filter left some out
    BOOL _legendPressed, _legendDragging;  ///< the pointer went down on the legend; it is being moved
    NSPoint _legendGrab, _legendDragOrigin;  ///< where in the box it was taken; where the box is while it moves
    int _spotsLastMinute;            ///< spots made in the last minute
    double _spotsAvg5;               ///< and, a minute at a time, in the last five
    std::vector<std::pair<NSRect, std::string>> _legendKeys;  ///< its entries that a click turns off or on
    std::vector<std::pair<std::string, bool>> _legendNames;   ///< theirs as they read, and whether off (accessibility actions)
    std::vector<int> _legendLayers;                            ///< the layers whose rows it drew last, in their order (MapLayerId)
    std::vector<ADIFLegendSpoken> _legendSpoken;               ///< its rows as VoiceOver reads them, as drawn last
    id _spoken;                                                ///< the VoiceOver elements given out (MapAccessibility.mm)
    std::shared_ptr<struct ReliefShown> _reliefShown;          ///< the globe's terrain as last drawn (MapRelief.mm)
    std::shared_ptr<struct ReliefKept> _reliefKept;            ///< the terrain's shadows and light kept as grey images (MapRelief.mm)
    size_t _reliefMade, _reliefFreed, _reliefDrawn[2];          ///< those made, let go; drawings from them, from the indexed images
    BOOL _reliefIndexedForTests;                                ///< the terrain drawn from the indexed images alone (the harness's)
    NSRect _frameArea;                                          ///< what the frame draws: the view's bounds, or the ground's with its margin
    NSView *_hoverRingsView;                                    ///< over the map: the spot under the pointer's turning ring
    std::shared_ptr<mapview::MapCaches> _caches;                ///< what the drawing keeps between frames (MapCaches.h)
    /// While a frame is drawn, the plane as it shows (planeToView and viewToPlane use it instead of asking the projection's
    /// bounds at every point); nothing that moves the view runs inside a layer's drawing.
    mapview::ViewTransform _frameTransform;
    BOOL _inFrame;                 ///< a frame is being drawn: _frameTransform holds
    size_t _parksPlacedCount;      ///< counts placeParks' new placements: the park labels are placed again after one
    size_t _qsosPerBandGeneration;  ///< counts setQsosPerBand: the colour-blind safe palette's band colours follow it
    /// The picture (MapGesture.mm, MapPicture.mm): the map is drawn in layers (_pictureLayerViews, MapLayerTable.h's order), the
    /// surface's and the marks' inside _pictureFrame, which clips them to the view, the marks' inside _marksMove, whose layer's
    /// transform moves and scales them during a gesture.
    NSView *_marksMove, *_pictureFrame;
    /// The picture's layers' views, in MapLayerTable.h's order.
    NSArray<NSView *> *_pictureLayerViews;
    /// While a layer is drawn: what it picks out (lit), hover's and the selection's; the picture frame's layers draw nothing lit.
    ADIFMapHit _litHover, _litSelected;
    /// Whether the layer being drawn draws only what is lit (hover's and the selection's layers).
    BOOL _litOnly;
    NSString *_creditDrawn;                         ///< the credit line the chrome drew last
    mapview::GroundPlace _ground;                   ///< where the ground is drawn from (MapPicture.mm)
    BOOL _groundMarked;  ///< the ground drawn again when next placed, wherever it is: what it draws changed, not only where
    BOOL _picturesLetGo;  ///< closed, its pictures let go (letGoOfPictures): every layer drawn when it next shows
    BOOL _markNow;       ///< layers marked during a gesture for its step (the surface) or a pause (the marks), not held to its end
    NSTimer *_gesturePause;  ///< a zoom paused part-way: the marks drawn for the view then (MapGesture.mm)
    BOOL _drawingOne;                               ///< the picture drawn as one (drawPicture:): the map layer draws the base map itself
    BOOL _drawingForScreen;  ///< a layer drawn for the screen (Core Animation's display of it), not through a parent (MapPicture.mm)
    size_t _layerDraws[mapview::kPictureLayerCount];  ///< each layer's drawings since the view was made (for the tests)
    mapview::Gesture _gesture;   ///< the gesture under way, if any
    BOOL _gestureStep;           ///< inside a gesture's step: a view change moves the picture instead of drawing the map
    NSTimer *_gestureQuiet;      ///< ends a gesture whose events have no end of their own (a wheel, a held key, a lifted scroll)
    CFRunLoopObserverRef _gestureIdle;  ///< starts the quiet time once the run loop is about to wait, the step's commit done
    double _quietPending;        ///< the quiet time it starts (0: none)
    NSPoint _pointer;            ///< where the pointer was last seen in the view (NAN: not in it), for hover after a gesture
    /// The globe turned on the GPU during a gesture (MapTurn.mm): its view, its pictures and what they were drawn for.
    id _turn;
    /// The drawing kept for the turn's world picture (the Equirectangular projection's, apart from the globe's).
    std::shared_ptr<mapview::MapCaches> _turnCaches;
    uint64_t _turnGeneration;     ///< counts the look's changes to what the pictures show: drawn again before one is shown after one
    uint64_t _turnLogGeneration;  ///< counts the log's (and the whole map's): shown a little behind, drawn again ahead with the pointer over
    BOOL _drawingTurn;            ///< a tile of the turn's pictures is being drawn
    NSRect _turnArea;             ///< while it is, the area the parts draw over
}
/// The contacts' markers shown (the sidebar's QSO markers box).
@property(nonatomic) BOOL showContacts;
/// The programs whose references are hidden (the legend's entries clicked off), by their SIG.
@property(nonatomic) std::set<std::string> hiddenPrograms;
/// QSOs a band over the whole log, for the colour-blind safe palette's band colours; set at every refresh (unchanged: nothing marked).
@property(nonatomic) std::map<std::string, size_t> qsosPerBand;
/// How the map looks; set, only the layers that draw from the fields that changed are marked (MapLayerTable.h's lookChanges).
@property(nonatomic) ADIFMapLook look;
/// The zoom: 1 the whole world, more closer in (to kMaxZoom, more where Map Detail is downloaded); on the globe down to 0.05.
@property(nonatomic, readonly) double zoom;
/// Told what is under the pointer whenever that changes (a hit of kind None: nothing).
@property(nonatomic, copy) void (^onHover)(const ADIFMapHit &hit);
/// Told what a click chose (or selectHit:); a hit of kind None: nothing chosen.
@property(nonatomic, copy) void (^onSelect)(const ADIFMapHit &hit);
/// The menu a right-click (or Control-click) shows at what it is on; nil, none.
@property(nonatomic, copy) NSMenu * (^menuAt)(const ADIFMapHit &hit);
/// Told after each change of the view, each step of a gesture included.
@property(nonatomic, copy) void (^onViewChanged)(void);
/// A gesture ended (MapGesture.mm): its steps' view changes are over and the map is being drawn sharp. What waits for the view to
/// rest (the list's refill) goes then; each step still calls onViewChanged.
@property(nonatomic, copy) void (^onViewSettled)(void);
/// A gesture under way: a drag, a trackpad's pan and its momentum, a pinch, a wheel's turns or a held key's repeats, whose steps move
/// the picture last drawn rather than draw the map.
@property(nonatomic, readonly) BOOL gesturing;
/// The edges of the view the window's own controls float over (its bar, cards and zoom buttons): Fit Log, a region and a place are
/// fitted inside the rest, and the legend keeps clear of them.
@property(nonatomic) NSEdgeInsets clearInsets;
/// What of that the zoom buttons really cover, from the view's top left corner: a satellite beside or under them is drawn where it is.
@property(nonatomic) NSSize controlsCorner;
/// New QSO is open: the legend explains its contact's marker from then on, so that typing a call doesn't draw the legend again.
@property(nonatomic) BOOL newQsoOpen;
/// The legend's box as drawn last, in the view's coordinates; empty when it is off.
@property(nonatomic, readonly) NSRect legendFrame;
/// The legend's box changed: told on the main queue's next turn, after the drawing.
@property(nonatomic, copy) void (^onLegendMoved)(void);
/// A legend entry clicked off or on (or its VoiceOver action): its key ("band.20m", "program.WWFF").
@property(nonatomic, copy) void (^onLegendToggle)(const std::string &key);
/// What a hit is, in words, for VoiceOver (the Map's own description: the selected panel's); nil, its grid square alone.
@property(nonatomic, copy) NSString * (^describeHit)(const ADIFMapHit &hit);
/// The legend dropped after a drag: the corner nearest its middle (ADIFMapLook::legend's 1 to 4).
@property(nonatomic, copy) void (^onLegendPlaced)(int position);
/// The spots made in the last minute, and the last five minutes' average a minute, for the rate (the look's spotRate).
- (void)setSpotsLastMinute:(int)lastMinute average5:(double)average5;
/// ] or [ with the map focused: the next or previous row of the list.
@property(nonatomic, copy) void (^onStep)(int by);
/// Return with the map focused: act on what is chosen.
@property(nonatomic, copy) void (^onReturn)(void);
/// The spots' bands before the legend hid any, so the legend keeps an entry for a band it hid.
@property(nonatomic) std::vector<std::string> legendSpotBands;
/// The beacons' band picked out (adif::kBeaconMHz's index; -1 all five), from the band filter.
@property(nonatomic) int beaconBand;
/// The log's map data and its DXCC entities: what colours each worked out again; `worked`, what the whole log has worked (the
/// spots' meaning, whatever the filters keep); hover and the selection cleared.
- (void)setData:(const adif::MapData &)data entities:(const std::vector<ADIFMapEntity> &)entities worked:(const adif::WorkedIndex &)worked;
/// The projection as chosen, and home: a new projection shows the whole world; the same one keeps the view (home's change marked).
- (void)setProjector:(const adif::Projector &)projector home:(NSString *)homeGrid lat:(double)lat lon:(double)lon;
/// Zoom by a factor about the middle of what is clear.
- (void)zoomBy:(double)factor;
/// The whole world at zoom 1, the globe facing home.
- (void)showWorld;
/// Zoom to what the log shows: the worked squares and entities (where their layers show), the contacts, your station; else the world.
- (void)fitLog;
/// Zoom to the spots shown and your station; with no spots, as fitLog.
- (void)fitSpots;
/// Your station in the middle, at the zoom the map has (the globe turned back to face it).
- (void)goHome;
/// The distance scale's unit.
@property(nonatomic) BOOL scaleInMiles;
/// Zoom to a box of longitudes and latitudes (a continent), at least 8 by 4 degrees: the flat maps fit it, the globe turns to face its
/// middle (a pole, for a box that reaches one) and fits it.
- (void)showWest:(double)w south:(double)s east:(double)e north:(double)n;
/// A place in view coordinates; far outside the view (-1e6, -1e6) when it has no place there (the globe's far side).
- (NSPoint)viewPointForLon:(double)lon lat:(double)lat;
/// The QSOs grouped by exact place (to about 10 m), for the Contacts layer.
- (const std::vector<ADIFMapContact> &)contacts;
/// A worked area's QSOs (into MapData::qsos); none when the area isn't worked.
- (std::vector<size_t>)areaQsos:(int)layer name:(const std::string &)name;
/// The Filters, for parks not worked, and whether they apply to them; set again unchanged, nothing is marked.
- (void)setParkFilter:(const adif::MapFilter &)filter on:(BOOL)on;
/// The park filter, for the parks not worked, and its name for the legend ("US-IL"; "" for none); set again unchanged, nothing is
/// marked.
- (void)setParkPlaces:(const adif::ParkPlaces &)places named:(const std::string &)name;
/// The QSOs with this IOTA reference.
- (std::vector<size_t>)iotaQsos:(const std::string &)ref;
/// Your QSOs with this POTA park (as the list writes it), the log's references matched through the list (K-0001 is US-0001).
- (ADIFParkWork)parkWork:(const std::string &)ref;
/// Where the chosen thing is (a contact, square, park, DXCC entity, IOTA group, the contact in hand) and what to call it; with nothing
/// chosen, the middle of the map and no name.
- (void)selectedPlace:(double *)lat lon:(double *)lon name:(std::string *)name;
/// The spots to mark (the Spots layer), as of `now` (Unix seconds); older ones fade toward maxAge. The spot and the spotter under the
/// pointer and chosen stay so, a spot found again by its station and band, a spotter by its call.
- (void)setSpots:(const std::vector<ADIFMapSpot> &)spots now:(long long)now maxAge:(long long)maxAge;
/// The spots, newest first, each with what it means for the log.
- (const std::vector<ADIFMapSpot> &)spots;
/// What the whole log has worked (setData's `worked`): what a spot means, whatever the filters keep.
- (const adif::WorkedIndex &)worked;
/// A spot's colour, as the map's Colour by says: its band, its mode, what it means for the log (a new DXCC, a new band, worked,
/// confirmed; a POTA activator's by its park), your QSOs with the call, or the year you first did.
- (NSColor *)spotColor:(const ADIFMapSpot &)s;
/// The stations that heard the spots, one each per call and place.
- (const std::vector<ADIFMapSpotter> &)spotters;
/// The information box's rows ({} hides it); the view's accessibility value follows. The same rows again mark nothing.
- (void)setInfo:(const std::vector<ADIFInfoRow> &)rows;
/// The box not drawn (another panel shows it), its rows kept.
@property(nonatomic) BOOL infoHidden;
/// The information box's rows.
- (const std::vector<ADIFInfoRow> &)info;
/// The box as text, a line a row ("Band: 20m"): the view's accessibility value too.
- (NSString *)infoText;
/// What was chosen last (a click, a key, selectHit:).
- (ADIFMapHit)selectedHit;
/// Chosen as if clicked: marked, and onSelect told.
- (void)selectHit:(const ADIFMapHit &)hit;
/// What a search found, marked apart from the data: a grid square (2 to 8 characters) outlined, with the card's lines under its
/// heading. At most one find at a time, cleared by Escape or the next search.
- (void)setFoundGrid:(const std::string &)grid lines:(NSArray<NSString *> *)lines;
/// A station a search found: its place, marked with its call (`label`), and the card's lines.
- (void)setFoundLon:(double)lon lat:(double)lat label:(const std::string &)label lines:(NSArray<NSString *> *)lines;
/// The find cleared (nothing when there is none).
- (void)clearFound;
/// A search's find is marked.
@property(readonly) BOOL hasFound;
/// Zoom right in to a small place (a park, or its outline's box), as close as the map goes there.
- (void)showPlaceWest:(double)w south:(double)s east:(double)e north:(double)n;
/// A place in the middle of what is clear, at the zoom the map has (the globe turns to face it).
- (void)centerOnLon:(double)lon lat:(double)lat;
/// The view as it is, for a Home view: the place in the middle of what is clear, and the zoom; NO when no place is there.
- (BOOL)viewLon:(double *)lon lat:(double *)lat zoom:(double *)zoom;
/// Back to such a view, the zoom kept within the projection's (a Home view saved on the globe, shown on a flat map).
- (void)showLon:(double)lon lat:(double)lat zoom:(double)zoom;
/// How many areas of a layer the QSOs reached, and how many of them have a confirmed QSO: US states, counties, CQ and ITU zones; POTA
/// parks hunted or activated; IOTA groups.
- (std::pair<size_t, size_t>)workedCount:(int)layer;
/// The same, confirmed only by the services in `accept` (1 card, 2 LoTW, 4 eQSL): an award's own.
- (std::pair<size_t, size_t>)workedCount:(int)layer accepting:(int)accept;
/// The benchmark's timing hook (MapSignposts.h): told each signposted interval as it ends; nullptr, as it starts, turns it off.
/// For the Map benchmark only (tools/map-benchmark.sh).
+ (void)setTimingHook:(mapview::TimingHook)hook;
/// Everything the drawing keeps between frames dropped, so the next frame is drawn as a newly opened Map's is. For the harness's
/// checks that a change makes each kept thing stale.
- (void)dropCachesForTests;
/// What the drawing keeps, a line a cache: its name, its entries and its size in bytes (estimated). For the benchmark.
- (NSString *)cacheSizesForTests;
/// The sidebar's layers as their table has them (MapLayerTable.h), a line a layer in its order, tab-separated: its identifier, its
/// name, its sub-card, its boxes, its settings' keys (Show's "-" for none), whether it has words for VoiceOver; its colour key ("-"
/// none), its legend section's place and whether the view has its method (0 none); its hit test parts' places ("-" none) and whether
/// the view has their methods. For the harness.
+ (NSString *)layerTableForTests;
/// The layers whose rows the legend drew last, by their identifiers, in the legend's order (the colour key's, then each section's).
/// For the harness.
- (NSString *)legendLayersForTests;
/// What the hit test finds at a point of the window, and which part found it: "<kind> <the layer's identifier, or the view's own
/// part's method>"; "empty" for nothing. For the harness.
- (NSString *)hitForTests:(NSPoint)inWindow;
@end

/// The contact in hand: its marker, the legend's section and the hit test's parts (ContactInHand.mm).
@interface ADIFMapView (InHand)
/// The contact in hand, for its marker (none: no marker). Only its own layer is drawn again, and only when it changed; chosen, the
/// selected panel follows it, and lets it go with the marker.
- (void)setInHand:(const ADIFMapInHand &)contact;
/// The contact in hand; false when there is none.
- (const ADIFMapInHand &)inHand;
/// Where its marker is in the view, and its ring's radius: NO when there is none (the layer off, no contact, no place) or the globe
/// hides it.
- (BOOL)inHandAt:(NSPoint *)p radius:(double *)r;
/// The map moved no further than brings its marker in, clear of the view's edges, the legend, the boxes drawn on the map and `covers`
/// (the window's floating controls, in the view's coordinates), at the zoom it has: a flat map slides, the globe turns; at once, with
/// no animation. Nothing when the marker is in view or there is none; nor while the operator moves the map, or presses on it.
- (void)bringInHandInClearOf:(const std::vector<NSRect> &)covers;
/// Its marker drawn: the ring about its place and its call on a card beside it, over the edge of the world where they reach past
/// it. `lit`: under the pointer.
- (void)drawInHand:(MapDrawCtx &)d lit:(BOOL)lit;
/// The ring alone, as the legend shows it too: a middle dot for a place that is known, dashed and empty when only the country is.
- (void)drawInHandRingAt:(NSPoint)p radius:(double)r approximate:(BOOL)approximate lit:(BOOL)lit;
/// Its section of the legend, while New QSO is open.
- (void)inHandLegend:(std::vector<ADIFLegendRow> &)rows;
/// The hit test's part before anything else: its ring and its card.
- (BOOL)hitInHand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// Its part after the marks that can stand inside the ring: all of the ring.
- (BOOL)hitInsideInHand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
@end

namespace mapview {
/// How a satellite is seen in the view.
enum class SatelliteSeen : uint8_t {
    No,       ///< not at all: outside the view, or on the globe's far side
    Here,     ///< where it is
    Behind,   ///< in space, the globe before it: faint
    PastEdge  ///< in space, too far out to fit: an arrow at the edge
};
}  // namespace mapview

/// The amateur satellites: their markers, the chosen one's footprint and track, their orbits, the legend's section and the hit test's
/// part (MapSatellites.mm).
@interface ADIFMapView (Satellites)
/// The satellites shown, where they are now, and the tracks to draw. Only their own layer is drawn again. The one under the pointer
/// and the one chosen stay so; when the chosen one goes, nothing is chosen.
- (void)setSatellites:(std::vector<ADIFMapSatellite>)list tracks:(std::vector<ADIFMapSatelliteTrack>)tracks;
/// None shown because the filter keeps none, which the legend says.
@property(nonatomic) BOOL satellitesFiltered;
/// The legend's section for the satellite in hand; the legend is drawn again only when it reads otherwise.
- (void)setSatelliteNotes:(ADIFMapSatelliteNotes)notes;
/// The satellites shown.
- (const std::vector<ADIFMapSatellite> &)satellites;
/// They show in space at their height: on the globe, while the look says so.
- (BOOL)satellitesInOrbit;
/// In space, and the globe zoomed out (0.65 and less): those behind the globe show too, faint.
- (BOOL)satellitesFar;
/// Where a satellite is in the view and how it is seen; `turned`, an arrow's direction (radians).
- (NSPoint)satellitePoint:(const ADIFMapSatellite &)s seen:(mapview::SatelliteSeen *)seen turned:(double *)turned;
/// All of the layer.
- (void)drawSatellites:(MapDrawCtx &)d;
/// Their section of the legend.
- (void)satellitesLegend:(std::vector<ADIFLegendRow> &)rows;
/// A legend row's picture: Satellite, SatelliteFootprint or SatelliteTrack, in `colour` (nil: the chosen one's).
- (void)drawSatelliteLegendMark:(LegendMark)mark colour:(NSColor *)colour at:(NSPoint)p;
/// The hit test's part: the nearest marker or arrow within reach.
- (BOOL)hitSatellite:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// The satellites as drawn, a line each, tab-separated. For the harness.
- (NSString *)satellitesForTests;
@end

/// The layers' own parts that their entries in the layer table name (MapLayerTable.h; MapView.mm). The hit test's parts, each a
/// layer's (its entry names it) or the view's own: given what is under view point `p` (at lon, lat; its square in h.square), each says
/// whether it found its own there and, if so, sets h.
@interface ADIFMapView (LayerParts)
/// POTA's section of the legend: its parks hunted and activated, and the parks not worked.
- (void)potaLegend:(std::vector<ADIFLegendRow> &)rows;
/// The spots' section of the legend: their colours as Colour by says, POTA's activators, the spotters.
- (void)spotsLegend:(std::vector<ADIFLegendRow> &)rows;
/// IOTA's section of the legend: its groups confirmed, worked, and not worked.
- (void)iotaLegend:(std::vector<ADIFLegendRow> &)rows;
/// The spots' markers (drawn on top).
- (BOOL)hitSpot:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// The spotters' markers.
- (BOOL)hitSpotter:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// The NCDXF beacons sending now (the view's own).
- (BOOL)hitBeacon:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// POTA's parks: a worked park's badge first (on top), else the nearest other badge or dot within reach, else the outline the point
/// is in.
- (BOOL)hitPotaPark:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// The programs' references at their QSOs' grids, POTA's not pinned at its park (the view's own: the Others row's and POTA's).
- (BOOL)hitProgramPlace:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// The contacts' markers (the view's own: QSO markers).
- (BOOL)hitContact:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// A worked DXCC entity too small to shade: its dot.
- (BOOL)hitEntityDot:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// A worked grid square.
- (BOOL)hitSquare:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// A worked area of `layer` (a US state or county, a CQ or ITU zone), from where the point is.
- (BOOL)hitWorkedArea:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// A worked DXCC entity's shaded land: the point inside an odd number of its rings.
- (BOOL)hitEntityLand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
/// The smallest IOTA group's box the point is in, worked (Show) or not (All).
- (BOOL)hitIotaGroup:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
@end

/// What MapView.mm implements for the layers and the window.
@interface ADIFMapView ()
/// The view, its picture's layers made (makePicture); the Squares, Countries and POTA layers shown, zoom 1.
- (instancetype)initWithFrame:(NSRect)frame;
/// NO: the view's y grows upwards, as the plane's does.
- (BOOL)isFlipped;
/// YES: the map takes the keyboard (its keys, ] and [, Return, Escape).
- (BOOL)acceptsFirstResponder;
/// YES: a click in an inactive window acts on the map at once.
- (BOOL)acceptsFirstMouse:(NSEvent *)event;
/// The zoom (zoom's getter).
- (double)zoom;
/// The tracking area made again for the view's visible rect: the pointer's moves and exits, while the window is key.
- (void)updateTrackingAreas;
/// What colours a thing with these QSOs (into MapData::qsos).
- (ADIFMapAgg)aggregate:(const std::vector<size_t> &)qsos;
/// showContacts' setter: the layers it changes marked.
- (void)setShowContacts:(BOOL)on;
/// look's setter: only the layers the changed fields draw marked; the Night filters with the palette; the terrain's kept images let
/// go when it is turned off.
- (void)setLook:(ADIFMapLook)look;
/// hiddenPrograms' setter: the layers it changes marked.
- (void)setHiddenPrograms:(std::set<std::string>)hidden;
/// The points a plane unit takes in the view at its zoom.
- (double)ppu;
/// Whether the projection is the globe.
- (BOOL)globe;
/// The globe turned so the place at plane point (x, y) is its centre; nothing where no place is.
- (void)turnTo:(double)x y:(double)y;
/// The globe turned so its surface moves (dx, dy) plane units: exactly with the pointer at the centre, where a unit is a degree of
/// arc. North stays up, so it stops with a pole in the middle; near a pole, sideways moves spin the globe about it.
- (void)rotateBy:(double)dx y:(double)dy;
/// The least zoom: 0.05 on the globe, 1 on the flat maps.
- (double)minZoom;
/// Whether the projection in use is centred as chosen (the globe facing home).
- (BOOL)atHome;
/// The view's centre kept where the map fills the view: on the globe its centre; a flat map smaller than the view sits in its middle
/// across and at its top.
- (void)clampCenter;
/// A plane point in the view (through viewTransform).
- (NSPoint)planeToView:(double)x y:(double)y;
/// A view point on the plane (through viewTransform).
- (void)viewToPlane:(NSPoint)p x:(double *)x y:(double *)y;
/// The globe turned so the place under view point `from` comes under `to` (a drag's step), north kept up.
- (void)turnFrom:(NSPoint)from to:(NSPoint)to;
/// The plane as the view shows it: the frame's while one is drawn, else worked out now.
- (mapview::ViewTransform)viewTransform;
/// What the drawing keeps between frames (MapCaches.h), made when first asked for. Main thread only (asserted in Debug builds).
- (mapview::MapCaches &)caches;
/// The place at a view point: NO where there is none (off the map, or the globe's far side).
- (BOOL)lonLatAt:(NSPoint)p lon:(double *)lon lat:(double *)lat;
/// A run of (lon, lat) points as a path in view coordinates: on the globe, cut where it goes behind (a closed shape follows the rim
/// there); on a flat map, cut where it crosses the 180th meridian when it `wraps` (paths and rings do, the grid doesn't).
- (NSBezierPath *)viewPath:(const std::vector<std::pair<double, double>> &)pts close:(BOOL)close wraps:(BOOL)wraps;
/// Pieces on the plane (adif::projectShape's) added to `path` in view coordinates, as viewPath adds them; while a tile of the globe's
/// turn's pictures is drawn, only what reaches the tile.
- (void)appendPieces:(const std::vector<adif::ShapePiece> &)pieces to:(NSBezierPath *)path transform:(const mapview::ViewTransform &)xf;
/// Any 2 to 8 character locator's box, its edges curved as the projection bends them; nil for no locator.
- (NSBezierPath *)gridPath:(const std::string &)grid;
/// A 4-character square's outline, its edges curved as the projection bends them; nil when it isn't a square.
- (NSBezierPath *)squarePath:(const std::string &)grid;
/// A 4-character square's outline as (lon, lat) points, in steps where the projection curves its edges; NO when it isn't a square.
- (BOOL)squareOutline:(const std::string &)grid points:(std::vector<std::pair<double, double>> *)pts;
/// One box of an IOTA group (adif::iotaBoxes: west, south, east, north), its edges curved as the projection bends them.
- (NSBezierPath *)iotaBoxPath:(const std::array<double, 4> &)box;
/// The longitudes and latitudes in view, sampled, with a margin; the whole world when the edges show or the view wraps at a low zoom.
- (void)visibleWest:(double *)west south:(double *)south east:(double *)east north:(double *)north;
/// The same for an area of the view's coordinates (the ground's, with its margin).
- (void)visibleWest:(double *)west south:(double *)south east:(double *)east north:(double *)north in:(NSRect)area;
/// Points across a span of longitude at a place, for sizing labels and the square grid; 0 where it has no place.
- (double)pixelsForLon:(double)lon lat:(double)lat span:(double)span;
/// The view's numbers changed: the centre kept on the map; inside a gesture's step the picture moved, else a gesture under way
/// ended and the view's layers marked; onViewChanged told.
- (void)viewChanged;
/// Zoom by a factor about view point `p`, the place under it kept there (on the globe, turned toward it), between minZoom and the
/// most this place allows (maxZoomHere).
- (void)zoomBy:(double)factor at:(NSPoint)p;
/// The view fitted to a part of the plane, at least 8 by 4 degrees, in what is clear; on the globe, centred where it is turned to.
- (void)fitPlaneWest:(double)west south:(double)south east:(double)east north:(double)north;
/// The same with the least span given (a place: `minSpan`, as close as Map Detail allows there); 0 for a region's.
- (void)fitPlaneWest:(double)west south:(double)south east:(double)east north:(double)north minSpan:(double)minSpan;
/// A band's colour: PSKReporter's, or on the colour-blind safe palette its own set given to the log's most used bands (grey for the
/// rest).
- (NSColor *)bandColor:(const std::string &)band;
/// qsosPerBand's setter: the log's layers marked when it changed.
- (void)setQsosPerBand:(std::map<std::string, size_t>)counts;
/// What colours a thing with these QSOs, as Colour by says; `entity`: a DXCC entity's colours for confirmation.
- (NSColor *)colorFor:(const ADIFMapAgg &)a entity:(BOOL)entity;
/// A program's colour: its own for those kPrograms lists, else a stable one from its name.
- (NSColor *)programColor:(const std::string &)program;
/// A marker centred on p: kind 0 dot, 1 triangle, 2 diamond, 3 star, 4 pin (its point at p), 5 crosshair; the look's shape
/// (Map Display) overrides 0 to 2.
- (NSBezierPath *)marker:(int)kind at:(NSPoint)p size:(double)r;
/// A DXCC dot's radius for its QSOs, times the look's marker size.
- (double)dotRadius:(size_t)qsos;
/// An overlay area's outline in the view, from its shape kept on the plane (outlineShape:).
- (NSBezierPath *)outlineOf:(const adif::OverlayArea &)a;
/// An overlay area's outline on the plane, kept for the projection: each ring's edges followed in steps of a degree or so (zone lines
/// run along parallels and meridians), but not along the 180th meridian, where a shape is cut that goes on beyond, nor along 85 degrees
/// north or south, the edge of the web map the zone files were drawn for (no zone line runs there).
- (const mapview::PlaneShape &)outlineShape:(const adif::OverlayArea &)a;
/// A line to a contact styled as Map Display says: solid, dashed or dotted; thin, medium or thick.
- (void)styleLine:(NSBezierPath *)path;
/// The contact marker's shape and size, as Map Display says: a pin, a dot or a crosshair.
- (NSBezierPath *)contactMarkerAt:(NSPoint)p;
/// Whether a program's references show: POTA's by its layer's Show, the others unless hidden (hiddenPrograms).
- (BOOL)programShown:(const adif::MapPark &)pk;
/// A POTA park the POTA layer marks at the park itself, so the programs' references leave it out.
- (BOOL)parkPinned:(const adif::MapPark &)pk;
/// A label centred on p, in the map's ink at `alpha`, its size times the look's text scale.
- (void)drawLabel:(NSString *)text at:(NSPoint)p size:(CGFloat)size alpha:(CGFloat)alpha;
/// What the window's floating controls leave clear of the view (all of it, when they leave too little): fitting fits inside it, and
/// the zoom buttons zoom about its middle. On the globe, always turned to face the view's middle, as much each side of that as the
/// narrower side has.
- (NSRect)clearRect;
/// Where the legend was drawn, for the window's cards to keep clear of: onLegendMoved told when it changed.
- (void)legendAt:(NSRect)box;
/// A distance scale at the bottom left (beside the legend): four steps of a round distance, as measured across the middle of the
/// view, in kilometres or miles.
- (void)drawScaleBar;
/// The key to the colours and markers, in a corner or across the map (in the PNG too), and the layers' sections. The spots' kinds and
/// bands, and the other programs, are entries a click turns off or on (faded while off).
- (void)drawLegend;
/// The Spots layer's rate, top right: the spots made in the last minute, and the last five minutes' average a minute.
- (void)drawSpotRate;
/// The information box, bottom right (above the legend when that is there too): a heading, then each label and its value, a long
/// value wrapped; cut short with "…" when the map is too low for all of it.
- (void)drawInfoBox;
/// What is at a view point: the hit test's parts in their order (mapview::hitOrder), the first that finds its own there; a hit of kind
/// Empty for nothing, None off the map.
- (ADIFMapHit)hitAt:(NSPoint)p;
/// Hover worked out for the pointer, unless a gesture is under way (it waits for its end).
- (void)mouseMoved:(NSEvent *)event;
/// Nothing under the pointer once it leaves (after a gesture under way).
- (void)mouseExited:(NSEvent *)event;
/// A press: a gesture under way ended, the map made first responder; the legend picked up, or a double-click zooms in.
- (void)mouseDown:(NSEvent *)event;
/// The legend moved, or a drag's step: a flat map pans, the globe turns with the place under the pointer staying under it.
- (void)mouseDragged:(NSEvent *)event;
/// A drag's end (drawn sharp, hover again); the legend dropped at a corner; or a click: a legend entry turned off or on, else what is
/// under the pointer chosen.
- (void)mouseUp:(NSEvent *)event;
/// A trackpad's two-finger scroll pans (turns the globe); a mouse's wheel, or Option with a trackpad, zooms about the pointer.
- (void)scrollWheel:(NSEvent *)event;
/// A pinch zooms about the pointer.
- (void)magnifyWithEvent:(NSEvent *)event;
/// The map's keys: + and - zoom, 0 the whole world, the arrows pan (turn the globe), ] and [ the list's rows, Return, Escape.
- (void)keyDown:(NSEvent *)event;
/// A new size: a gesture under way ended and drawn sharp at it, the centre kept on the map, the ground marked.
- (void)setFrameSize:(NSSize)size;
/// What is under the pointer at a point of the window worked out, and told (mouseMoved's, and a gesture's end).
- (void)hoverAtWindowPoint:(NSPoint)at;
/// Nothing under the pointer any more, and told.
- (void)hoverCleared;
/// The pointer over the map: what a gesture would show made ahead once it rests, if it is behind.
- (void)pointerOverMap;
@end

/// Map Detail on the map (MapOsm.mm): OpenStreetMap's paths from the regions downloaded, and the credits.
@interface ADIFMapView (Osm)
/// Map Detail's regions installed, updated or removed: its decoded tiles dropped, and only the layers that draw its paths marked.
- (void)osmChanged;
/// The most the map zooms in at the view's middle: 16,384× where a downloaded region is (its zoom 15 needs it), else kMaxZoom.
- (double)maxZoomHere;
/// Map Detail's paths over the base map, where a downloaded region has tiles and the view is close enough in for them.
- (void)drawOsm:(MapDrawCtx &)d;
/// The credit line in the bottom right corner, whenever it has anything to credit (creditLine).
- (void)drawOsmCredit;
/// The credits for what the map shows (OpenStreetMap, PAD-US, pota-map.info), as their licences ask; "" when nothing needs crediting.
- (NSString *)creditLine;
@end

/// Propagation: the aurora, the spots' heat map, the NCDXF beacons (MapPropagation.mm).
@interface ADIFMapView (Propagation)
/// The aurora: NOAA SWPC's chance of seeing it overhead, from 5% faint green to 50% and more red, as SWPC's own maps colour it.
- (void)drawAurora:(MapDrawCtx &)d;
/// The spots shown, as a heat map: warmer where many stations are spotted.
- (void)drawSpotHeat:(MapDrawCtx &)d;
/// The beacons: each a small mast; the ones sending now (on the band picked out, else on each band) ringed in their band's colour
/// with the frequency.
- (void)drawBeacons:(MapDrawCtx &)d;
/// The beacon whose marker is under a point (into adif::kBeacons), or (size_t)-1.
- (size_t)beaconAt:(NSPoint)p;
@end

/// The picture's layers (MapPicture.mm, MapLayerTable.h): a view each, drawn only when marked.
@interface ADIFMapView (Picture)
/// The layers' views, in the mover (the moved ones) and above the picture's frame (hover, the chrome), made as the view is.
- (void)makeLayers;
/// The layers that show any of `changes` (mapview::PictureChange) marked to be drawn.
- (void)markChanges:(uint32_t)changes;
/// Layers marked to be drawn: held while a gesture is under way (drawn at its end).
- (void)markLayers:(mapview::PictureLayers)layers;
/// The shown layers marked and not drawn yet.
- (mapview::PictureLayers)layersMarked;
/// Each layer's view drawn at once: those marked, or (`always`) every one.
- (void)displayLayers:(BOOL)always;
/// A layer's view.
- (NSView *)pictureLayerView:(mapview::PictureLayer)layer;
/// A layer drawn into the current graphics context (its view's drawRect:): for the screen as by day (by Night its view's or the
/// frame's filter recolours it); through a parent by Night recoloured as those filters recolour it.
- (void)drawPictureLayer:(mapview::PictureLayer)layer;
/// `draw` (Core Animation's display of a layer view, or of the ground) marked as the screen's drawing: drawPictureLayer: draws it as
/// by day, and the terrain draws for Core Animation's rendering (MapRelief.mm).
- (void)drawForScreen:(void (NS_NOESCAPE ^)(void))draw;
/// The Night palette's filters set on the picture's frame, hover's and the chrome's views for the window's colour space, or taken off
/// by day: called when the palette, the window or its colour space changes.
- (void)updateNightFilters;
/// Whether a layer view's own mark (AppKit's) waits for the gesture's end: during a gesture, but for its step's surface or a pause.
- (BOOL)holdsMarks;
/// The ground drawn into its layer's context (Core Animation's): the base map over the view and its margin.
- (void)drawGround:(CGContextRef)ctx;
/// The ground drawn through a parent (a picture of the view, the layer's renderInContext:): what it shows at rest.
- (void)renderGround:(CGContextRef)ctx;
/// The map drawn into the current graphics context, as the view shows it: the parts of each layer the view shows, in order (Export
/// PNG and Copy draw it into a bitmap). On the Night palette recoloured as the screen's filters recolour it.
- (void)drawPicture:(NSRect)dirty;
/// Layers' parts, by day and unlit, into the current graphics context over `area`, the plane drawn by `xf` (a tile of the globe's turn's
/// pictures, MapTurn.mm, which sets the projection and the area the parts draw over).
- (void)drawLayers:(mapview::PictureLayers)layers in:(NSRect)area transform:(const mapview::ViewTransform &)xf;
/// Each picture layer's drawings since the view was made ("map 3, sky 0, ..."). For the harness's checks of what a change draws.
- (NSString *)layerDrawsForTests;
/// Each picture layer's backing store, estimated in MB ("map 19.8, sky.hidden 0.0, ..."): its pixels at 4 bytes when its layer holds
/// contents. For the benchmark's memory by store.
- (NSString *)pictureStoresForTests;
/// The Map closed: what it keeps of its drawing let go (the globe's turn's pictures and kept drawings, the terrain's kept images,
/// each layer's store), none of it marked to be drawn while closed; drawPicturesAgain draws it when the Map next shows.
- (void)letGoOfPictures;
/// The Map about to show again: after letGoOfPictures, every layer marked to be drawn (nothing when nothing was let go).
- (void)drawPicturesAgain;
@end

/// The picture and its gestures (MapGesture.mm): the frame that moves and scales the picture's layers, the layers round it, and a
/// gesture's state from its first step to its end.
@interface ADIFMapView (Gesture)
/// The picture's frame and mover, and its layers in them, made as the view is.
- (void)makePicture;
/// A gesture's step begun, before its event changes the view (a gesture begun with the first; none when the view can't show one, and
/// the step is then drawn as any change). `p`: where the pointer is, in the view (NAN: not known).
- (void)gestureStepBegins:(mapview::Gesture::Kind)kind at:(NSPoint)p;
/// The step ended, after its event: its phases say whether the gesture ends at once, waits for a momentum or a quiet time, or goes on.
- (void)gestureStepEnded:(NSEventPhase)phase momentum:(NSEventPhase)momentum;
/// The picture moved to where the view's numbers put it (viewChanged's, inside a step).
- (void)moveGesturePicture;
/// A gesture's own end (a mouseUp, a keyUp): the gesture under way ended if it is of that kind.
- (void)gestureEndedBy:(mapview::Gesture::Kind)kind;
/// A gesture under way ended at once and the map drawn sharp, for what can't wait for its end (a command that moves the view does it
/// itself). Nothing when none is under way.
- (void)endGesture;
/// A gesture under way put away, the Map closed or hidden: its picture and timer gone, the map marked to be drawn when it shows.
- (void)putAwayGesture;
/// `layers` (the surface's or the marks' sets) drawn for the view as it is during a gesture: the surface at a step, the marks at a
/// pause, their mover put back in place.
- (void)drawForStep:(mapview::PictureLayers)layers;
/// The view as it is, as a picture drawn for it keeps it.
- (mapview::DrawnView)drawnNow;
@end

/// The globe turned on the GPU during a gesture (MapTurn.mm): pictures of the map's features (the whole world's, Equirectangular, and
/// the view's region's, in the globe's projection), wrapped onto the disc at each step by the inverse of the globe's projection.
@interface ADIFMapView (Turn)
/// Whether the turn's pictures show the view as it is at a texel a device pixel or more wherever it shows (checked at points over
/// the view): NO when none is ready, or the zoom is past them; the gesture then draws the surface at each step.
- (BOOL)turnCovers;
/// The same with `margin` times the texels a device pixel the sharpness keeps (a gesture's steps back to the turn need some to spare,
/// so the turn and the drawn steps don't take turns at the line).
- (BOOL)turnCoversBy:(double)margin;
/// The turn shown for a gesture on the globe, if its pictures cover the view (turnCovers): NO when they don't (or no Metal device).
- (BOOL)beginTurn;
/// The turned globe drawn for the view as it is (a step's).
- (void)showTurn;
/// The turn hidden (the gesture's end: in the commit that shows the sharp frame; or a step its pictures don't cover).
- (void)endTurn;
/// The turn's state: shown or not, its pictures' sizes, the one being drawn, and the last frame's numbers (where the globe was turned,
/// the disc's radius and centre in the view, points, whether the region's picture was bound), whether they cover the view (and the
/// last point found short: where, which part, each picture's texels a pixel), the last step's GPU time. For the harness.
- (NSString *)turnForTests;
/// The pictures made at once, every tile, and how long it took (the harness's: it waits for no run loop).
- (NSString *)makeTurnForTests;
/// The pieces' and the slices' times since this was last asked: how many, the median, the longest, and the pieces' sum (ms). For the
/// benchmark; asking clears them.
- (NSString *)turnTilesForTests;
/// The turn's textures' memory in MB ("turn.world 280.0, turn.region 132.0, turn.drawing 0.0"). For the benchmark's memory by store.
- (NSString *)turnStoresForTests;
/// The texel each of the turn's pictures holds at a place, as stored (premultiplied): "region A R G B, world A R G B", "none" for a
/// picture not made or not reaching it. For the harness (the ocean left clear for the shader).
- (NSString *)turnTexelsForTests:(double)lon lat:(double)lat;
/// The region being made ahead during a gesture finished at once, every piece (as if the run loop had the time): NO when none is
/// under way. For the harness.
- (BOOL)finishTurnAheadForTests;
/// A block run after each slice of the turn's pictures' making (nil: none). For the harness.
- (void)setTurnSliceHookForTests:(void (^)(void))hook;
/// The area the layers' parts draw over: the view's bounds, or the tile's while one is drawn.
- (NSRect)partsArea;
/// What a gesture on the globe would show, made ahead a moment after the Map has drawn and while it is still (its pictures, drawn a
/// slice at a time), so a gesture's first step shows it at once.
- (void)gestureWillComeLater;
/// Whether what a gesture would show (the turn's pictures) is behind what the Map shows: made ahead when the pointer is over the map.
- (BOOL)gesturePartsBehind;
/// A gesture's step on the globe taken (turned or drawn): the region's picture made again, in slices between the steps, where the turn
/// is heading (from the last two steps), or round the view's middle once the gesture pauses.
- (void)turnStepTaken;
/// A step on the globe about to be shown: the region made ahead taken for the turn once it is made and covers the view where the
/// region shown doesn't (the one it replaces kept in its place).
- (void)takeTurnAhead;
/// A gesture on the globe ended: the region being made for it given up (made again round the view at rest), its memory let go.
- (void)turnGestureEnded;
/// The turn's pictures, the one being made and the drawings kept for them let go (the Map closed); made again a moment after the
/// Map is next still on the globe.
- (void)letGoOfTurn;
@end

/// The terrain (MapRelief.mm).
@interface ADIFMapView (Relief)
/// The terrain drawn over the land just filled (`land`, in plane units), as the look's terrain says; nothing when it is off or there
/// is no land.
- (void)drawRelief:(CGContextRef)ctx land:(CGPathRef)land;
/// The terrain's shadows and light kept as grey images let go (the terrain turned off).
- (void)letGoOfRelief;
/// The terrain's memory in MB ("relief.grey 42.5, relief.kept 64.0"): the image and its smaller copies, and the bytes of the shadows
/// and light kept as grey images still mapped (given back with their last image, Core Animation's drawings' included). For the
/// benchmark's memory by store and the harness.
- (NSString *)reliefStoresForTests;
/// The terrain's drawings since the view was made, those that drew from the kept images and those that drew from the indexed ones;
/// the kept images made, let go, and whether they are held. For the harness.
- (NSString *)reliefDrawsForTests;
/// The terrain drawn from the indexed images alone (YES) or as the Map chooses, the layers that draw it drawn again: the harness's
/// reference for the screen's picture.
- (void)setReliefIndexedForTests:(BOOL)indexed;
@end

/// The map's parts (MapLayers.mm): a method each, drawn by the picture's layers whose entries name them (MapLayerTable.h), and what
/// they share.
@interface ADIFMapView (Layers)
/// The time the sun is drawn for (Unix seconds): the selected QSO's (qsoSunSeconds) when there is one, else the current time.
- (double)sunSeconds;
/// The selected QSO's time (its first, for a square or entity), when Sun at is the selected QSO's and one is selected; else -1.
- (double)qsoSunSeconds;
/// Day and night: the night side shaded, deeper towards astronomical twilight, and the grey line tinted gold.
- (void)drawDayNight:(MapDrawCtx &)d;
/// The areas worked: each CQ and ITU zone, US state and county in the log, shaded in the map's colours, the most particular on top.
- (void)drawWorkedAreas:(MapDrawCtx &)d;
/// A worked area of `layer` at a place: its index (adif::areaIndex), or npos when none is there or it isn't worked.
- (size_t)workedAreaAt:(MapLayerId)layer lon:(double)lon lat:(double)lat;
/// Whether a park you haven't worked may show: in the park filter's places, and in the Filters' places when they apply to parks.
- (BOOL)parkFiltered:(const adif::PotaPark &)p;
/// What the frame's parts share, worked out for `area` (the view's bounds; the ground's, with its margin) without drawing: NO when the
/// view can't show the map yet (no room, or no view to fit).
- (BOOL)prepareFrame:(MapDrawCtx &)d in:(NSRect)area;
/// The base map (MapDrawCtx prepared): it leaves the two clips the later parts draw in, d.ctx set; none (d.ctx nil) when no room yet.
- (void)drawBase:(MapDrawCtx &)d;
/// Maidenhead fields (20 x 10 degrees), and squares (2 x 1) when they are big enough to see.
- (void)drawGridLines:(MapDrawCtx &)d;
/// Each worked DXCC entity's own land, shaded; one with no land at this scale, or too small on screen, is a dot (drawDxccDots).
- (void)drawDxccLand:(MapDrawCtx &)d;
/// The shapes the map layer's parts keep on the plane for the projection (MapCaches.h: the worked land, the worked areas, the
/// overlays' outlines) projected as those parts project them, until `deadline` (seconds of CLOCK_UPTIME_RAW; one shape at least):
/// YES once all are kept, so a drawing after it projects none at once.
- (BOOL)keepShapesUntil:(double)deadline;
/// Whether an overlay's outlines are drawn (its Overlay box; the counties' from 2.5x).
- (BOOL)outlines:(adif::Overlay)o;
/// How many of the worked land's regions and the worked areas meet `area`, the plane drawn by `xf` (from the shapes kept).
- (size_t)turnedItemsIn:(NSRect)area transform:(const mapview::ViewTransform &)xf;
/// The overlays (countries, US states, ITU and CQ zones) outlined, each named where its Labels box is on and its name fits inside it.
- (void)drawOverlays:(MapDrawCtx &)d;
/// IOTA's island groups: the log's filled (Show), the rest dashed (Overlay), each named where there is room.
- (void)drawIota:(MapDrawCtx &)d;
/// Natural Earth's cities, more as the map zooms in, the most populous first, each name only where it doesn't run into another.
- (void)drawCities:(MapDrawCtx &)d;
/// Lines to contacts from your station, along great circles, coloured as the map colours; arched over the globe when the look says.
- (void)drawLines:(MapDrawCtx &)d;
/// A line arched over the globe, rising with the distance and leaning to one side, as drawLines draws them: the pieces that show
/// (none where it is all behind the globe). `middle`, if given: the middle of the longest piece, where a label goes (NaN if none).
- (NSBezierPath *)archedViewPathFromLat:(double)lat1 lon:(double)lon1 toLat:(double)lat2 lon:(double)lon2 middle:(NSPoint *)middle;
/// The worked squares.
- (void)drawSquares:(MapDrawCtx &)d;
/// Field and square names, once there is room for them.
- (void)drawGridLabels:(MapDrawCtx &)d;
/// Distance rings round home (and bearings on the globe, when it is centred there).
- (void)drawRings:(MapDrawCtx &)d;
/// DXCC dots, for the entities whose land isn't shaded.
- (void)drawDxccDots:(MapDrawCtx &)d;
/// Contacts: a marker at each QSO's own place (LAT and LON, else a 6 or 8 character grid).
- (void)drawContacts:(MapDrawCtx &)d;
/// Parks (triangles) and other programs' references (diamonds, a colour each) at their QSOs' grids.
- (void)drawPrograms:(MapDrawCtx &)d;
/// Your station: a star at each MY_GRIDSQUARE.
- (void)drawMine:(MapDrawCtx &)d;
/// The square under the pointer and the one chosen, outlined.
- (void)drawSelection:(MapDrawCtx &)d;
/// The POTA parks marked in the view (a badge, dot or outline each).
- (std::vector<ADIFParkSpot>)parksInView;
/// A park's colour in the view: its tree's, as the legend gives it (activated, hunted in the map's colours, or not worked).
- (NSColor *)parkColor:(const ADIFParkSpot &)spot;
/// POTA's conifer, h tall, its middle at c (ADIFTreePath).
- (NSBezierPath *)treeAt:(NSPoint)c size:(double)h;
/// A park's badge's radius: larger for a park you worked, smaller where many show.
- (double)parkBadgeRadius:(const ADIFParkSpot &)spot;
/// A park's badge, as on POTA's own map: a pale disc with a tree for a park you haven't worked; the disc in its colour for one you
/// worked, with a star for one you activated; ringed in ink when lit.
- (void)drawParkBadgeAt:(NSPoint)c radius:(double)r color:(NSColor *)tree worked:(BOOL)worked activated:(BOOL)activated lit:(BOOL)lit;
/// Where the POTA layer's markers go in the view as it is: worked out again only when the view, the log, the list, the filters or the
/// outlines change.
- (void)placeParks;
/// The parks' badges: those you haven't worked (`worked` NO) or those you worked; not where the outline is drawn instead.
- (void)drawParkBadges:(BOOL)worked;
/// Where the chosen thing's marker is, and its size: false when it has none in view (its land, area or outline shows it).
- (bool)selectionAt:(NSPoint *)p radius:(double *)r;
/// The chosen thing's own shape (a square, an area, an IOTA group's boxes, a park's outline big enough to see), else nil.
- (NSBezierPath *)selectionShape;
/// A glowing ring in the system's accent colour round the chosen marker.
- (void)drawSelectionHalo;
/// A search's find, over everything: a grid square outlined, or a station as a map pin, each with its card.
- (void)drawFound:(MapDrawCtx &)d;
/// The find's card, kept inside `bounds`: `anchor` is where its top left (or, for a locator, top centre) goes.
- (void)drawFoundCard:(NSPoint)anchor in:(NSRect)bounds;
/// Map Display's spotlight: with something chosen, the rest of the map dimmed, the chosen thing left clear.
- (void)drawSpotlight:(MapDrawCtx &)d;
/// POTA parks' outlines (Settings, Reference Data, Park outlines), under the rings and pins.
- (void)drawParkOutlines;
/// The park (into ADIFPotaParks()) whose drawn outline holds the place, or npos.
- (size_t)parkOutlineAt:(double)lon lat:(double)lat;
/// Each park's reference in a box under its badge (and its name once few show), where it doesn't run into another, in `b`.
- (void)drawParkLabelsIn:(NSRect)b;
/// A spot's marker: a dot inside a ring, like a station calling.
- (NSBezierPath *)spotMarkerAt:(NSPoint)p;
/// A spot's marker's radius, ring and all (a POTA activator's badge larger), times the look's marker size.
- (double)spotRadius:(const ADIFMapSpot &)s;
/// The spot under the pointer's own ring, turning (held still with Reduce Motion), on a layer over the map so the map isn't drawn
/// again to turn it.
- (void)placeHoverRings;
/// A POTA activator's spot: the park badge in the spot's colour with the spot's ring round it, fainter as it ages.
- (void)drawPotaSpotAt:(NSPoint)p radius:(double)r color:(NSColor *)c alpha:(CGFloat)alpha lit:(BOOL)lit spot:(const ADIFMapSpot &)s
               hovered:(BOOL)hovered;
/// A spot's ring, its shape saying what it means for the log: a new DXCC two rings, a new band or mode a dashed one.
- (void)strokeSpotRings:(const ADIFMapSpot &)s at:(NSPoint)p radius:(double)ring color:(NSColor *)c lit:(BOOL)lit hovered:(BOOL)hovered;
/// A spot's alpha by its age: full for the first 10 minutes, then down to 0.45 at the Spots filter's age (or an hour), unless Map
/// Display turns fading off.
- (CGFloat)spotAlpha:(const ADIFMapSpot &)s;
/// Whether the item of this kind and index is picked out in the layer being drawn (MapPicture.mm: hover's or the selection's layer).
- (bool)lit:(ADIFMapHit::Kind)kind index:(size_t)i;
/// Whether a spot is under the pointer or chosen.
- (bool)spotLit:(size_t)k;
/// Whether a spotter is so, or a spotter of such a spot.
- (bool)spotterLit:(size_t)j;
/// Overlay: a line from each spotter to the station it heard; the lines of the spot or spotter lit drawn in the spot's colour, on top.
- (void)drawSpotLines:(MapDrawCtx &)d;
/// The great-circle path from your station to the spot or contact chosen, dashed, with its distance and bearing at its middle.
- (void)drawChosenPath:(MapDrawCtx &)d;
/// Diagonal lines across a worked area not yet confirmed, from the corner of `whole` (the path's bounds; for a tile of the globe's
/// turn's pictures, the whole shape's, so the lines are the same in every tile).
- (void)hatch:(NSBezierPath *)path within:(NSRect)whole;
/// Show: a marker at each station spotted; Labels: its call beside it, where there is room, with what Map Display chooses under it.
- (void)drawSpots:(MapDrawCtx &)d;
/// The stations that heard the spots (Map Display's Spotters), bigger and solid for those lit.
- (void)drawSpotters:(MapDrawCtx &)d;
/// A spotter's marker, a see-through triangle like a listening antenna, centred on p; solid ink when lit; only a pale grey outline
/// when `faint`.
- (void)drawSpotterAt:(NSPoint)p radius:(double)r lit:(BOOL)lit dark:(BOOL)dark faint:(BOOL)faint;
/// A spotter's marker's radius, lit or not, times the look's marker size.
- (double)spotterRadius:(bool)lit;
/// The spot whose marker is under the point (the nearest, newest on top), or npos.
- (size_t)spotAt:(NSPoint)p;
/// The spotter whose marker is under the point, or npos.
- (size_t)spotterAt:(NSPoint)p;
@end

/// VoiceOver on the map (MapAccessibility.mm): the view a group named the map, its value the information box; its children the
/// legend (a group of sections, a section a layer's or a heading's, its rows text or, those a click turns off or on, checkboxes a
/// press turns), the selection and its own subviews; what is under a point named by its layer's entry; a rotor over the spots.
@interface ADIFMapView (Accessibility) <NSAccessibilityCustomRotorItemSearchDelegate>
/// The legend's rows as VoiceOver reads them forgotten, as drawLegend begins.
- (void)forgetSpokenLegend;
/// A legend row kept as VoiceOver reads it, where it was drawn (drawLegend's, each in its turn).
- (void)speakLegendRow:(const ADIFLegendRow &)row at:(NSRect)rect;
/// A hit in words, named by the layer whose part found it (its entry's title; the view's own parts, theirs): "Spots: K1ABC, 20m FT8".
- (NSString *)spokenHit:(const ADIFMapHit &)hit;
@end
