// The Map's view, ADIFMapView, and what its files share: Map.mm builds the window around it,
// MapView.mm holds the view (the plane, the pointer, the legend), MapLayers.mm draws the
// map's parts, one method each, in the drawing's order, MapCaches.h is what they keep between
// frames, MapPicture.mm the picture's layers they are drawn in (MapLayerTable.h: which parts,
// and what makes each stale), MapGesture.mm follows a gesture with them, and MapTurn.mm turns
// the globe on the GPU then.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Panels/Map/MapSignposts.h"

#include "adif_detail.h"
#include "adif_needs.h"
#include "adif_palette.h"
#include "adif_place.h"
#include "adif_projection.h"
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


struct ADIFMapEntity {
    int dxcc = 0;
    double lat = 0, lon = 0;
    std::vector<size_t> qsos;  // into MapData::qsos
    bool confirmed = false;
    std::string name;
    std::vector<adif::RingRef> land;  // the entity's own land (adif::dxccRings); empty: a dot
};

// What the pointer is over, or what was clicked.
struct ADIFMapHit {
    enum Kind { None, Square, Dxcc, Park, Contact, Iota, Pota, Area, Spot, Spotter, Empty, Beacon, InHand } kind = None;
    std::string square;  // the 4-character square under the point (always set on the map)
    // Into squares, entities, parks, contacts, IOTA groups (ADIFIotaGroups), POTA's parks
    // (ADIFPotaParks), (Area) the layer's areas (adif::areaIndex), spots, spotters, or (Beacon)
    // adif::kBeacons. (InHand: the contact in New QSO, the only one: 0.)
    size_t index = 0;
    int layer = 0;  // Area: the MapLayerId
};

/// The picture a legend row draws before its text, in its colour; a heading and plain text draw none.
enum class LegendMark : uint8_t {
    Swatch,         // a filled square: a colour of the map's
    Dot,            // a DXCC entity too small to shade
    Triangle,       // a POTA park at the QSO's grid
    Diamond,        // another program's reference
    Star,           // your station
    Line,           // a line to a contact, in the lines' style
    Contact,        // a contact's marker, as the Style Options draw it (pin, dot or crosshair)
    Heading,        // a section's heading, bold
    Text,           // plain text: the globe's centre, the hint under the rest
    DashedBox,      // an IOTA group not worked
    ParkHunted,     // a park badge: hunted
    ParkActivated,  // a park badge: activated
    ParkNotWorked,  // a park badge, smaller: not worked
    Spotter,        // a station that heard the spots
    Spot,           // a spotted station
    PotaSpot,       // a POTA activator spotted
    Beacon,         // an NCDXF beacon's mast
    InHand,         // the contact in New QSO
    InHandRough,    // the same, only its country known
};

/// A row of the legend: what it shows (its picture and colour, its text), what a click turns off or on, and the layer it belongs to.
struct ADIFLegendRow {
    LegendMark mark;
    NSColor *color;
    std::string text;
    std::string toggle = "";  // what a click turns off or on (onLegendToggle)
    bool off = false;
    bool note = false;  // a hint under the rest, quieter
    int layer = -1;     // the MapLayerId whose section or colour key it is in; -1 the view's own
};

/// A row of the legend as VoiceOver reads it (MapAccessibility.mm): its text, where it was drawn last (the view's coordinates), its
/// layer, what a press turns off or on ("" nothing) and whether that is off; a heading starts a section of its own.
struct ADIFLegendSpoken {
    std::string text;
    NSRect rect = NSZeroRect;
    int layer = -1;
    std::string toggle;
    bool off = false, heading = false;
};

// The Map's layers of areas. Each has Show (the areas worked in the log, shaded), Overlay
// (every area outlined) and Labels (their names or numbers); Cities has no Show. Spots: Show
// marks the stations spotted now, Overlay draws a line from each spotter, Labels their calls.
// The contact in hand (New QSO's): Show marks it.
enum MapLayerId { kLayerSquares, kLayerCountries, kLayerStates, kLayerCounties, kLayerCq, kLayerItu, kLayerPota, kLayerIota, kLayerCities, kLayerSpots, kLayerInHand, kLayerCount };
struct LayerState {
    bool show = false, overlay = false, labels = true;
};

// How the map looks: the Style Options, the colour popup and the layer checkboxes.
struct ADIFMapLook {
    int colorBy = 0;    // 0 confirmation, 1 band, 2 mode, 3 QSO count, 4 year first worked
    int palette = 0;    // 0 standard, 1 colour-blind safe, 2 high contrast, 3 light (print)
    int shape = 0;      // markers: 0 by layer (DXCC dots, park triangles, program diamonds), 1 circles, 2 squares
    int fill = 0;       // worked squares: 0 solid, 1 translucent, 2 outline
    int contact = 0;    // contacts: 0 pins, 1 dots, 2 crosshairs
    int lineStyle = 0;  // lines to contacts: 0 solid, 1 dashed, 2 dotted
    int lineWidth = 1;  // 0 thin, 1 medium, 2 thick
    double marker = 1;  // marker size factor
    int legend = 1;  // 0 off, 1 top right, 2 bottom left, 3 top left, 4 bottom right
    bool legendWide = false;  // across the map (along its bottom edge, or its top for 1 and 3), not a column
    bool spotRate = false;    // the Spots layer's rate (spots a minute) in the top right corner
    double textScale = 1;  // the map's text: 1 standard, 1.25 large
    bool hatch = false;    // worked areas not confirmed hatched: confirmation shown besides colour
    bool rings = false, paths = false, mine = true;
    // The legend's entries clicked off ("need.newdxcc", "band.20m", "spot.pota"): those spots hidden
    // while the legend shows the entry (adif "program.X" entries are hiddenPrograms instead).
    std::set<std::string> legendHidden;
    bool arcs = true;      // on the globe, lines to contacts arch over it
    int lineOpacity = 1;   // lines to contacts: 0 faint, 1 medium, 2 solid
    int areaShade = 1;     // worked areas (DXCC, states, counties, zones): 0 light, 1 medium, 2 strong
    bool dayNight = false; // the night side shaded, and the terminator
    bool greyLine = false; // the twilight band (sun from 0 to 6 degrees below the horizon) tinted
    int sunTime = 0;       // 0 now, 1 the selected QSO's time
    // Spots: the stations that heard them (0 hidden, 1 faint grey markers, 2 markers, 3 markers
    // and calls), the lines from them (Overlay: 0 the band's colour, 1 faint in it, 2 faint grey),
    // what the labels show under each call, and older spots fainter.
    int spotters = 2;
    int spotLines = 0;
    adif::SpotLabel spotLabel;
    bool spotFade = true;
    // POTA: a park with a downloaded outline big enough to see shows the outline (and its label)
    // without its badge.
    bool parkOutlineOnly = false;
    // How strongly the reference layers show (the grid, the overlays' lines and names, the
    // distance rings): 0 strong, 1 subtle, 2 faint; and the rest dimmed round what is chosen.
    int reference = 1;
    bool spotlight = false;
    int terrain = 0;  // the land's shaded relief (relief.jpg, Natural Earth): 0 off, 1 subtle, 2 strong
    bool flags = true;  // the DXCC entities' flags beside their names and calls (the list, the selected panel)
    // Propagation: the OVATION aurora (solar::aurora), the NCDXF beacons, the spots shown as a heat map.
    bool aurora = false, beacons = false, spotHeat = false;
    // Squares: Show the worked squares, Overlay the Maidenhead grid, Labels its names. Countries:
    // Show each worked DXCC entity's land. POTA and IOTA need their lists (downloaded in Settings).
    std::array<LayerState, kLayerCount> layer;
    const LayerState &operator[](MapLayerId l) const { return layer[(size_t)l]; }
};

// A station that heard a spotted station (a cluster's spotter, an RBN skimmer, a PSKReporter
// receiver's sender), where it is, and what it reported.
struct ADIFSpotHeard {
    std::string call;  // as the source gives it ("W3LPL-#")
    double lat = 0, lon = 0;
    long long epoch = 0;
    adif::SpotSource source = adif::SpotSource::Spothole;
    bool hasSnr = false;
    int snr = 0;
};

// A station spotted, where it is on the map, and the stations that heard it.
struct ADIFMapSpot {
    adif::Spot spot;  // the newest spot of this station on this band
    double lat = 0, lon = 0;
    bool exact = false;  // at its 6-character grid; else its grid square or country
    bool rough = false;  // no grid and no exact place: at its country's (from the country data or Spothole), so its distance is rough
    std::vector<ADIFSpotHeard> heard;  // newest first, one per spotter, at most 12, each where it is
    adif::SpotStatus status;           // what it means for the log (set by the view)
    std::string watched;               // what on your watch list it is for (adif::watchedFor), "" when nothing
    // Chasing's (adif_chase.h, set by the Map): how much it offers you, why in words, and its place
    // in the order (1 the best; 0 no opportunity).
    int score = 0;
    std::string why;
    size_t rank = 0;
    int reason = -1;  // its most valuable reason (adif::chase::Reason); -1 none
};

// A line of the information box (what is known about a clicked spot or spotter): a heading, or
// a label and its value.
struct ADIFInfoRow {
    std::string label, value;
    bool heading = false;
};

// A station that heard spotted stations, one marker for all of them.
struct ADIFMapSpotter {
    std::string call;  // the first spot's spotter, as the source gives it
    double lat = 0, lon = 0;
    std::vector<size_t> spots;  // into the view's spots
};

// QSOs at one exact place (MapQso::located), for the Contacts layer.
struct ADIFMapContact {
    double lat = 0, lon = 0;
    std::vector<size_t> qsos;  // into MapData::qsos
};

/// The contact in hand (the one New QSO holds, not logged yet), for its marker: its call, and where it is and how that is known.
struct ADIFMapInHand {
    std::string call;
    adif::ContactPlace place;
    explicit operator bool() const { return !call.empty() && place; }
    bool operator==(const ADIFMapInHand &o) const { return call == o.call && place == o.place; }
    bool operator!=(const ADIFMapInHand &o) const { return !(*this == o); }
};

// What colours a square or a DXCC dot, over its QSOs.
struct ADIFMapAgg {
    std::string band;  // the band with the most QSOs
    int mode = 2;      // the mode group with the most QSOs: 0 CW, 1 phone, 2 data
    size_t count = 0;
    int year = 0;      // the first QSO's year
    bool confirmed = false;
};

// Your QSOs with a POTA park: hunting it (POTA_REF) and activating it (MY_POTA_REF).
struct ADIFParkWork {
    std::vector<size_t> hunted, activated;  // into MapData::qsos
};
// A POTA park's marker in the view: its index in ADIFPotaParks(), and where it is (the park's
// place, the middle of its badge).
struct ADIFParkSpot {
    size_t park = 0;
    NSPoint at = NSZeroPoint;
    bool pin = false;        // a park you worked (a larger badge); else one you haven't
    bool activated = false;  // a park you activated
    ADIFMapAgg agg;          // a hunted park's QSOs, for its colour
    bool small = false;      // a smaller badge, where many parks show
    bool dot = false;        // a small dot, where too many badges would show
    bool outlined = false;   // its outline drawn instead of a badge (Map Display: outline only)
};

namespace mapview {

constexpr double kMaxZoom = 1024;   // city level: a kilometre is some 30 points across
constexpr double kPin = 4;  // a contact pin's head radius (times Style's marker size); the head is 2.2 of these above the point

using adif::MapPalette;
NSColor *rgb(unsigned hex, CGFloat a = 1);
const MapPalette &paletteAt(int i);
void setFill(CGContextRef ctx, unsigned hex, CGFloat a = 1);
void setStroke(CGContextRef ctx, unsigned hex, CGFloat a = 1);
bool darkColour(NSColor *c);  // needs a light edge to show on a dark map (60m's navy)
/// Whether a mark in this colour takes a light edge on this palette: a dark colour on a dark map, and by Night every colour.
bool lightEdge(NSColor *c, const MapPalette &pal);
/// A light edge's alpha by Night, white over its mark: 4.1:1 against Night's land, 5.1:1 against its ocean.
constexpr CGFloat kNightEdge = 0.85;
NSBezierPath *ADIFTreePath(NSPoint c, double h);  // POTA's conifer, h tall, its middle at c
bool potaSpot(const adif::Spot &s);              // a POTA activator's spot

// Other programs the map lists, with what their references are; any other SIG in the log follows.
struct ProgramInfo {
    const char *key, *label;
};
extern const ProgramInfo kPrograms[];
extern const size_t kProgramCount;

// The overlays' areas, read once, with each area's extent for deciding when its name fits.
struct OverlayCache {
    std::vector<adif::OverlayArea> areas;
    std::vector<std::pair<double, double>> span;  // longitude and latitude extent
};
const OverlayCache &overlay(adif::Overlay o);
const adif::MapDetail &mapDetail();
double webZoom(double zoom);
CGPathRef projectedLayer(const adif::Projector &pr, adif::MapLayer l, int maxRank = 99);
// The overlay a layer of worked areas is drawn from (states, counties, CQ and ITU zones).
inline adif::Overlay layerOverlay(int layer) {
    return layer == kLayerStates ? adif::Overlay::UsStates : layer == kLayerCounties ? adif::Overlay::UsCounties
           : layer == kLayerCq   ? adif::Overlay::CqZones
                                 : adif::Overlay::ItuZones;
}

/// The plane as the view shows it: the view's middle, the plane point there and the points (pixels) a plane unit takes. The one
/// place a plane point becomes a view point and back, so a path made from pieces kept on the plane has the same numbers as one made
/// from the shape again.
struct ViewTransform {
    double midX = 0, midY = 0, cx = 0, cy = 0, ppu = 1;
    NSPoint toView(double x, double y) const { return NSMakePoint(midX + (x - cx) * ppu, midY + (y - cy) * ppu); }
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

struct MapCaches;   // MapCaches.h: what the drawing keeps between frames
struct PlaneShape;  // MapCaches.h: a shape's pieces kept on the plane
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

/// The picture's layers (MapLayerTable.h, where they are listed and defined): one, and a set of them, a bit each.
enum class PictureLayer : uint8_t;
using PictureLayers = uint32_t;
constexpr size_t kPictureLayerCount = 11;

/// Where the ground (MapPicture.mm) was drawn from: the plane point at its corner, on a lattice of the map's own, and what it was drawn
/// for. A pan that keeps that point moves the ground by whole pixels rather than drawing it again.
struct GroundPlace {
    bool drawn = false;
    double ax = 0, ay = 0, ppu = 0;       // the plane point at the ground's corner; the points a plane unit takes
    int kind = -1;                        // the projection, and where the globe is turned
    double lat = 0, lon = 0;
    int palette = -1, terrain = 0;
    bool full = false;                    // the whole base map, the terrain's (shown at rest), or only a margin round the view
    double width = 0, height = 0, scale = 0;  // the view's size and backing scale
    // Where the plane point fell within its pixel when the ground was drawn (in points, under a pixel): kept, not compared, so a pan
    // by whole pixels moves the ground to exactly where drawing it again would put it.
    double phaseX = 0, phaseY = 0;
    bool operator==(const GroundPlace &o) const {
        return drawn == o.drawn && ax == o.ax && ay == o.ay && ppu == o.ppu && kind == o.kind && lat == o.lat && lon == o.lon &&
               palette == o.palette && terrain == o.terrain && full == o.full && width == o.width && height == o.height && scale == o.scale;
    }
};

/// The view a picture was drawn for: the plane's centre and the points a plane unit takes, the zoom; on the globe, where it is turned.
struct DrawnView {
    int kind = -1;  // the projection
    double cx = 0, cy = 0, ppu = 1, zoom = 1, lat = 0, lon = 0;
    bool operator==(const DrawnView &o) const {
        return kind == o.kind && cx == o.cx && cy == o.cy && ppu == o.ppu && zoom == o.zoom && lat == o.lat && lon == o.lon;
    }
    bool operator!=(const DrawnView &o) const { return !(*this == o); }
};

/// A gesture under way (MapGesture.mm): a run of steps the user is in the middle of. Each step changes the view's numbers as a step
/// always did; the surface (the map's features) follows each step, drawn again or (the globe) turned on the GPU, and the marks are
/// moved with it (hidden on the globe); the marks are drawn sharp when the gesture ends (or a zoom pauses).
struct Gesture {
    /// What is moving the view, and so what ends it: a drag (its mouseUp), a trackpad's or Magic Mouse's scroll (its phase ended or
    /// cancelled, then its momentum's end), a pinch (its phase), a mouse's wheel (a quiet time), a held key's repeats (its keyUp).
    enum class Kind { None, Drag, Scroll, Pinch, Wheel, Keys };
    Kind kind = Kind::None;
    // The view when it began, and the views the surface's and the marks' layers were last drawn for (the surface's at each step it
    // is drawn; the marks' at a pause).
    DrawnView began, surface, marks;
    bool globe = false;
    bool zoomed = false;          // the zoom changed: a pause draws the marks for the view then
    bool cut = false;             // a frame's terrain drawn from a cut of it (MapRelief.mm): the surface drawn again at its end
    int drawn = 0;                // steps whose surface was drawn (not turned)
    int turnedSteps = 0;          // steps turned on the GPU (MapTurn.mm)
    PictureLayers held = 0;       // the layers marked meanwhile (the spots, data, a setting): drawn in the end's frame
    bool turned = false;          // the globe turned on the GPU now (MapTurn.mm), over the surface
    bool momentumAwaited = false;  // a scroll's fingers lifted: its momentum may follow (the quiet time waits for it)
    uint64_t start = 0;           // its signpost interval's start (mach_absolute_time), for the benchmark's hook
    // After it ended: the interval from its end until its sharp frame is drawn ("gestureSettle"), kept over the next gesture's state.
    bool settling = false;
    uint64_t settleStart = 0;
};

}  // namespace mapview

// What the map's parts share: set up by prepareFrame:in: (drawBase draws from it), read by the rest.
struct MapDrawCtx {
    CGContextRef ctx = nullptr;
    NSRect b = NSZeroRect;
    const adif::MapPalette *pal = nullptr;
    CGFloat ink = 0;  // 1 on a dark map, 0 on a light one
    double ppu = 1;
    bool globe = false, curved = false;
    NSBezierPath *world = nil;                       // the world's outline in the view
    double west = 0, south = 0, east = 0, north = 0;  // the longitudes and latitudes in view
    double squareW = 0, fieldW = 0;                  // a grid square's and field's width on screen
    // County names wait for city names, and go only where they're clear of them.
    bool countiesAfterCities = false;
    std::vector<std::pair<NSString *, NSRect>> countyNames;
    NSDictionary *countyAttrs = nil;
    std::vector<NSRect> taken;  // city names and dots
    CGFloat ref = 1;            // the reference layers' strength (Map Display), times their alphas
    // Places worked out for a later layer without drawing (the counties' names for the lines layer's cities, the cities' boxes for
    // the spots' labels): drawOverlays and drawCities do what they do but draw nothing.
    bool collectOnly = false;
    bool margin = false;  // the ground's margin: the base map without its terrain (MapPicture.mm)
};

// The map, in one of four projections. Scroll or pinch to zoom (a trackpad's two-finger
// scroll pans), drag to pan, double-click to zoom in, + and - keys, 0 for the whole world.
// On the globe, dragging, a two-finger scroll and the arrow keys turn it instead.
struct OsmCache;  // MapOsm.mm: Map Detail's tiles, decoded

@interface ADIFMapView : NSView {
    adif::MapData _data;
    std::vector<ADIFMapEntity> _entities;
    std::vector<ADIFMapContact> _contacts;
    std::vector<ADIFMapAgg> _squareAgg, _entityAgg, _contactAgg;
    std::vector<bool> _entityDot;  // drawn as a dot: no land at this scale, or too small on screen
    // The worked areas of the States, Counties, CQ and ITU layers: area name -> its QSOs.
    std::array<std::map<std::string, std::vector<size_t>>, kLayerCount> _areaQsos;
    std::array<std::map<std::string, ADIFMapAgg>, kLayerCount> _areaAgg;
    std::map<std::string, std::vector<size_t>> _iotaQsos;  // IOTA reference -> its QSOs (into _data.qsos)
    std::map<std::string, ADIFParkWork> _potaWork;         // a POTA park, as the list writes it -> your QSOs there
    std::vector<ADIFParkSpot> _potaSpots;                  // where the parks' markers are (placeParks)
    adif::MapFilter _parkFilter;  // the Filters' places, for parks not worked
    BOOL _filterParks;             // "Apply to POTA parks"
    adif::ParkPlaces _parkPlaces;  // the park filter (POTA parks in), for parks not worked
    std::string _parkPlacesName;   // its name, for the legend
    std::unordered_map<size_t, std::string> _parkCounties;  // a park's county (parkCounty), as asked for
    uintptr_t _parkCountiesFor;                              // the park list they are for
    std::tuple<double, double, double, double, double, int, double, double, double, int, uintptr_t, size_t, int, uintptr_t, size_t> _parksPlacedFor;
    int _dataGeneration;                                   // counts setData, for placeParks
    std::vector<std::string> _bands;  // in the data, frequency order
    int _minYear, _maxYear;
    adif::Projector _pr;    // in use: the globe turned to wherever you dragged it
    adif::Projector _base;  // as chosen: the globe centred on home
    bool _hasHome;
    double _homeLat, _homeLon;
    NSString *_homeGrid;
    double _cx, _cy, _zoom;  // the view's centre on the plane, and its zoom
    ADIFMapHit _hover, _selected;
    NSPoint _down;
    BOOL _held;  // the button went down on the map, and hasn't come up
    BOOL _dragged;
    NSTrackingArea *_tracking;
    // The properties' own, here so the layers (MapLayers.mm) can read them too.
    BOOL _showContacts;
    std::set<std::string> _hiddenPrograms;
    std::map<std::string, size_t> _qsosPerBand;
    ADIFMapLook _look;
    BOOL _newQsoOpen;
    std::shared_ptr<OsmCache> _osm;
    BOOL _osmDrawn;  // OpenStreetMap detail is showing: credit it
    int _osmZoom;    // the zoom of the tiles it drew last (for the tests)
    uint8_t _outlineCredit;  // park outlines drawn from: 1 OSM, 2 PAD-US, 4 pota-map.info
    std::vector<ADIFMapSpot> _spots;  // newest first
    std::vector<ADIFMapSpotter> _spotters;  // the stations that heard them, from _spots
    std::vector<ADIFInfoRow> _info;         // the information box, bottom right; empty: none
    ADIFMapInHand _inHand;                  // the contact in hand; none: no marker (ContactInHand.mm)
    adif::WorkedIndex _worked;              // what the log has worked, for the spots
    long long _spotsNow;             // when the spots were given, for their age
    long long _spotMaxAge;           // the Spots filter's age (fading); 0 any
    NSEdgeInsets _clearInsets;       // the edges the window's floating controls cover
    NSRect _legendFrame;             // where the legend was drawn last; empty: none
    NSArray<NSString *> *_foundLines;     // the card's lines under its heading
    std::string _foundGrid, _foundLabel;  // a search's grid square; its station's call
    BOOL _foundPlace;                     // a station is marked at _foundLat, _foundLon
    double _foundLat, _foundLon;
    NSRect _rateFrame;               // the spot rate's box, top right; empty: none
    NSRect _infoFrame;               // the information box, bottom right; empty: none
    BOOL _legendPressed, _legendDragging;  // the pointer went down on the legend; it is being moved
    NSPoint _legendGrab, _legendDragOrigin;  // where in the box it was taken; where the box is while it moves
    int _spotsLastMinute;            // spots made in the last minute and, a minute at a time, in the last five
    double _spotsAvg5;
    std::vector<std::pair<NSRect, std::string>> _legendKeys;  // its entries that a click turns off or on
    std::vector<std::pair<std::string, bool>> _legendNames;   // theirs as they read, and whether off (accessibility actions)
    std::vector<int> _legendLayers;                            // the layers whose rows it drew last, in their order (MapLayerId)
    std::vector<ADIFLegendSpoken> _legendSpoken;               // its rows as VoiceOver reads them, as drawn last
    id _spoken;                                                // the VoiceOver elements given out (MapAccessibility.mm)
    std::shared_ptr<struct ReliefShown> _reliefShown;          // the globe's terrain as last drawn (MapRelief.mm)
    std::shared_ptr<struct ReliefKept> _reliefKept;            // the terrain's shadows and light kept as grey images (MapRelief.mm)
    size_t _reliefMade, _reliefFreed, _reliefDrawn[2];          // those made, let go; drawings from them, from the indexed images
    BOOL _reliefIndexedForTests;                                // the terrain drawn from the indexed images alone (the harness's)
    NSRect _frameArea;                                          // what the frame draws: the view's bounds, or the ground's with its margin
    NSView *_hoverRingsView;                                    // over the map: the spot under the pointer's turning ring
    std::shared_ptr<mapview::MapCaches> _caches;                // what the drawing keeps between frames (MapCaches.h)
    // While a frame is drawn, the plane as it shows (planeToView and viewToPlane use it instead of asking the projection's
    // bounds at every point); nothing that moves the view runs inside a layer's drawing.
    mapview::ViewTransform _frameTransform;
    BOOL _inFrame;
    size_t _parksPlacedCount;      // counts placeParks' new placements: the park labels are placed again after one
    size_t _qsosPerBandGeneration;  // counts setQsosPerBand: the colour-blind safe palette's band colours follow it
    // The picture (MapGesture.mm, MapPicture.mm): the map is drawn in layers (_pictureLayerViews, MapLayerTable.h's order), the
    // surface's and the marks' inside _pictureFrame, which clips them to the view, the marks' inside _marksMove, whose layer's
    // transform moves and scales them during a gesture.
    NSView *_marksMove, *_pictureFrame;
    NSArray<NSView *> *_pictureLayerViews;
    // While a layer is drawn: what it picks out (lit), hover's and the selection's, and whether it draws only that (hover's and the
    // selection's layers); the picture frame's layers draw nothing lit.
    ADIFMapHit _litHover, _litSelected;
    BOOL _litOnly;
    NSString *_creditDrawn;                         // the credit line the chrome drew last
    mapview::GroundPlace _ground;                   // where the ground is drawn from (MapPicture.mm)
    BOOL _groundMarked;  // the ground drawn again when next placed, wherever it is: what it draws changed, not only where
    BOOL _picturesLetGo;  // closed, its pictures let go (letGoOfPictures): every layer drawn when it next shows
    BOOL _markNow;       // layers marked during a gesture for its step (the surface) or a pause (the marks), not held to its end
    NSTimer *_gesturePause;  // a zoom paused part-way: the marks drawn for the view then (MapGesture.mm)
    BOOL _drawingOne;                               // the picture drawn as one (drawPicture:): the map layer draws the base map itself
    BOOL _drawingForScreen;  // a layer drawn for the screen (Core Animation's display of it), not through a parent (MapPicture.mm)
    size_t _layerDraws[mapview::kPictureLayerCount];  // each layer's drawings since the view was made (for the tests)
    mapview::Gesture _gesture;
    BOOL _gestureStep;           // inside a gesture's step: a view change moves the picture instead of drawing the map
    NSTimer *_gestureQuiet;      // ends a gesture whose events have no end of their own (a wheel, a held key, a lifted scroll)
    CFRunLoopObserverRef _gestureIdle;  // starts the quiet time once the run loop is about to wait, the step's commit done
    double _quietPending;        // the quiet time it starts (0: none)
    NSPoint _pointer;            // where the pointer was last seen in the view (NAN: not in it), for hover after a gesture
    // The globe turned on the GPU during a gesture (MapTurn.mm): its view, its pictures and what they were drawn for; the drawing kept
    // for the world's picture (the Equirectangular projection's, apart from the globe's); and while a picture's tile is drawn, the
    // area the parts draw over.
    id _turn;
    std::shared_ptr<mapview::MapCaches> _turnCaches;
    uint64_t _turnGeneration;     // counts the look's changes to what the pictures show: drawn again before one is shown after one
    uint64_t _turnLogGeneration;  // counts the log's (and the whole map's): shown a little behind, drawn again ahead with the pointer over
    BOOL _drawingTurn;
    NSRect _turnArea;
}
@property(nonatomic) BOOL showContacts;
@property(nonatomic) std::set<std::string> hiddenPrograms;
@property(nonatomic) std::map<std::string, size_t> qsosPerBand;  // over the whole log, for the colour-blind safe band colours
@property(nonatomic) ADIFMapLook look;
@property(nonatomic, readonly) double zoom;
@property(nonatomic, copy) void (^onHover)(const ADIFMapHit &hit);
@property(nonatomic, copy) void (^onSelect)(const ADIFMapHit &hit);
@property(nonatomic, copy) void (^onViewChanged)(void);
/// A gesture ended (MapGesture.mm): its steps' view changes are over and the map is being drawn sharp. What waits for the view to
/// rest (the list's refill) goes now; each step still calls onViewChanged.
@property(nonatomic, copy) void (^onViewSettled)(void);
/// A gesture under way: a drag, a trackpad's pan and its momentum, a pinch, a wheel's turns or a held key's repeats, whose steps move
/// the picture last drawn rather than draw the map.
@property(nonatomic, readonly) BOOL gesturing;
// The edges of the view the window's own controls float over (its bar, cards and zoom buttons):
// Fit Log, a region and a place are fitted inside the rest.
@property(nonatomic) NSEdgeInsets clearInsets;
/// New QSO is open: the legend explains its contact's marker from then on, so that typing a call draws the legend no more.
@property(nonatomic) BOOL newQsoOpen;
@property(nonatomic, readonly) NSRect legendFrame;      // the legend's box; empty when it is off
@property(nonatomic, copy) void (^onLegendMoved)(void);  // the legend's box changed (after it was drawn)
@property(nonatomic, copy) void (^onLegendToggle)(const std::string &key);  // an entry clicked: its key
/// What a hit is, in words, for VoiceOver (the Map's own description: the selected panel's); nil, its grid square alone.
@property(nonatomic, copy) NSString * (^describeHit)(const ADIFMapHit &hit);
@property(nonatomic, copy) void (^onLegendPlaced)(int position);  // the legend dropped near a corner (ADIFMapLook::legend's 1 to 4)
// The spots made in the last minute, and the last five minutes' average a minute, for the rate (the style's spotRate).
- (void)setSpotsLastMinute:(int)lastMinute average5:(double)average5;
@property(nonatomic, copy) void (^onStep)(int by);      // ] or [ with the map focused: the next or previous row of the list
@property(nonatomic, copy) void (^onReturn)(void);      // Return with the map focused: act on what is chosen
@property(nonatomic) std::vector<std::string> legendSpotBands;  // the spots' bands before the legend hid any, for its entries
// The beacons' band picked out (adif::kBeaconMHz's index; -1 all five), from the band filter.
@property(nonatomic) int beaconBand;
- (void)setData:(const adif::MapData &)data entities:(const std::vector<ADIFMapEntity> &)entities;
- (void)setProjector:(const adif::Projector &)projector home:(NSString *)homeGrid lat:(double)lat lon:(double)lon;
- (void)zoomBy:(double)factor;  // about the middle of what is clear
- (void)showWorld;
- (void)fitLog;                 // zoom to what the log shows
- (void)fitSpots;               // zoom to the spots shown (and your station)
- (void)goHome;                 // your station in the middle, at the zoom the map has
@property(nonatomic) BOOL scaleInMiles;  // the distance scale's unit
- (void)showWest:(double)w south:(double)s east:(double)e north:(double)n;  // a region
- (NSPoint)viewPointForLon:(double)lon lat:(double)lat;
- (const std::vector<ADIFMapContact> &)contacts;
- (std::vector<size_t>)areaQsos:(int)layer name:(const std::string &)name;  // a worked area's QSOs
- (void)setParkFilter:(const adif::MapFilter &)filter on:(BOOL)on;      // the Filters, for parks not worked
// The park filter, for the parks not worked, and its name for the legend ("US-IL"; "" for none).
- (void)setParkPlaces:(const adif::ParkPlaces &)places named:(const std::string &)name;
- (std::vector<size_t>)iotaQsos:(const std::string &)ref;  // the QSOs with this IOTA reference
- (ADIFParkWork)parkWork:(const std::string &)ref;          // your QSOs with this POTA park (as the list writes it)
- (void)selectedPlace:(double *)lat lon:(double *)lon name:(std::string *)name;
// The spots to mark (the Spots layer), as of `now` (Unix seconds); older ones fade toward maxAge.
- (void)setSpots:(const std::vector<ADIFMapSpot> &)spots now:(long long)now maxAge:(long long)maxAge;
- (const std::vector<ADIFMapSpot> &)spots;
- (const adif::WorkedIndex &)worked;
// A spot's colour, as the map's Colour by says: its band, its mode, what it means for the log
// (a new DXCC, a new band, worked, confirmed), your QSOs with the call, or the year you first did.
- (NSColor *)spotColor:(const ADIFMapSpot &)s;
- (const std::vector<ADIFMapSpotter> &)spotters;
- (void)setInfo:(const std::vector<ADIFInfoRow> &)rows;  // the information box ({} hides it)
@property(nonatomic) BOOL infoHidden;  // the box not drawn (another panel shows it), its rows kept
- (const std::vector<ADIFInfoRow> &)info;
- (NSString *)infoText;  // the box as text, a line a row ("Band: 20m"): the view's accessibility value too
- (ADIFMapHit)selectedHit;  // what was clicked last
- (void)selectHit:(const ADIFMapHit &)hit;  // as if clicked
// What a search found, marked apart from the data: a grid square outlined, or a station's place
// with its call; at most one at a time, cleared by Escape or the next search.
- (void)setFoundGrid:(const std::string &)grid lines:(NSArray<NSString *> *)lines;  // 2 to 8 characters
- (void)setFoundLon:(double)lon lat:(double)lat label:(const std::string &)label lines:(NSArray<NSString *> *)lines;
- (void)clearFound;
@property(readonly) BOOL hasFound;
// Zoom right in to a small place (a park, or its outline's box), as close as the map goes there.
- (void)showPlaceWest:(double)w south:(double)s east:(double)e north:(double)n;
- (void)centerOnLon:(double)lon lat:(double)lat;  // at the zoom it has (the globe turns to face it)
- (BOOL)viewLon:(double *)lon lat:(double *)lat zoom:(double *)zoom;  // the middle of what is clear, and the zoom
- (void)showLon:(double)lon lat:(double)lat zoom:(double)zoom;        // back to such a view
// How many areas of a layer the QSOs reached, and how many of them have a confirmed QSO: US
// states, counties, CQ and ITU zones; POTA parks hunted or activated; IOTA groups.
- (std::pair<size_t, size_t>)workedCount:(int)layer;
// The same, confirmed only by the services in `accept` (1 card, 2 LoTW, 4 eQSL): an award's own.
- (std::pair<size_t, size_t>)workedCount:(int)layer accepting:(int)accept;
/// The benchmark's timing hook (MapSignposts.h): told each signposted interval as it ends; nullptr, as it starts, turns it off.
/// For the Map benchmark only (tools/map-benchmark.sh).
+ (void)setTimingHook:(mapview::TimingHook)hook;
/// Everything the drawing keeps between frames dropped, so the next frame is drawn as a newly opened Map's is. For the harness's
/// checks that a change makes each kept thing stale.
- (void)dropCachesForTests;
/// What the drawing keeps now, a line a cache: its name, its entries and its size in bytes (estimated). For the benchmark.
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

// The contact in hand: its marker, the legend's section and the hit test's parts (ContactInHand.mm).
@interface ADIFMapView (InHand)
/// The contact in hand, for its marker (none: no marker). Only its own layer is drawn again, and only when it changed; chosen, the
/// selected panel follows it, and lets it go with the marker.
- (void)setInHand:(const ADIFMapInHand &)contact;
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
/// Its ring and its card, before anything else; and, after the marks that can stand inside the ring, all of the ring.
- (BOOL)hitInHand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
- (BOOL)hitInsideInHand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat;
@end

// The layers' own parts that their entries in the layer table name (MapLayerTable.h; MapView.mm).
@interface ADIFMapView (LayerParts)
/// POTA's section of the legend: its parks hunted and activated, and the parks not worked.
- (void)potaLegend:(std::vector<ADIFLegendRow> &)rows;
/// The spots' section of the legend: their colours as Colour by says, POTA's activators, the spotters.
- (void)spotsLegend:(std::vector<ADIFLegendRow> &)rows;
/// IOTA's section of the legend: its groups confirmed, worked, and not worked.
- (void)iotaLegend:(std::vector<ADIFLegendRow> &)rows;
// The hit test's parts, each a layer's (its entry names it) or the view's own: given what is under view point `p` (at lon, lat; its
// square in h.square), each says whether it found its own there and, if so, sets h.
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

// What MapView.mm implements for the layers and the window.
@interface ADIFMapView ()
- (instancetype)initWithFrame:(NSRect)frame;
- (BOOL)isFlipped;
- (BOOL)acceptsFirstResponder;
- (BOOL)acceptsFirstMouse:(NSEvent *)event;
- (double)zoom;
- (void)updateTrackingAreas;
- (ADIFMapAgg)aggregate:(const std::vector<size_t> &)qsos;
- (void)setShowContacts:(BOOL)on;
- (void)setLook:(ADIFMapLook)look;
- (void)setHiddenPrograms:(std::set<std::string>)hidden;
- (double)ppu;
- (BOOL)globe;
- (void)turnTo:(double)x y:(double)y;
- (void)rotateBy:(double)dx y:(double)dy;
/// The least zoom: 0.25 on the globe, 1 on the flat maps.
- (double)minZoom;
- (BOOL)atHome;
- (void)clampCenter;
- (NSPoint)planeToView:(double)x y:(double)y;
- (void)viewToPlane:(NSPoint)p x:(double *)x y:(double *)y;
/// The globe turned so the place under view point `from` comes under `to` (a drag's step), north kept up.
- (void)turnFrom:(NSPoint)from to:(NSPoint)to;
- (mapview::ViewTransform)viewTransform;  // the frame's while one is drawn, else worked out now
- (mapview::MapCaches &)caches;
- (BOOL)lonLatAt:(NSPoint)p lon:(double *)lon lat:(double *)lat;
- (NSBezierPath *)viewPath:(const std::vector<std::pair<double, double>> &)pts close:(BOOL)close wraps:(BOOL)wraps;
// Pieces on the plane (adif::projectShape's) added to `path` in view coordinates, as viewPath adds them.
- (void)appendPieces:(const std::vector<adif::ShapePiece> &)pieces to:(NSBezierPath *)path transform:(const mapview::ViewTransform &)xf;
- (NSBezierPath *)gridPath:(const std::string &)grid;
- (NSBezierPath *)squarePath:(const std::string &)grid;
- (BOOL)squareOutline:(const std::string &)grid points:(std::vector<std::pair<double, double>> *)pts;
- (NSBezierPath *)iotaBoxPath:(const std::array<double, 4> &)box;
- (void)visibleWest:(double *)west south:(double *)south east:(double *)east north:(double *)north;
- (void)visibleWest:(double *)west south:(double *)south east:(double *)east north:(double *)north in:(NSRect)area;
- (double)pixelsForLon:(double)lon lat:(double)lat span:(double)span;
- (void)viewChanged;
- (void)zoomBy:(double)factor at:(NSPoint)p;
- (void)fitPlaneWest:(double)west south:(double)south east:(double)east north:(double)north;
- (void)fitPlaneWest:(double)west south:(double)south east:(double)east north:(double)north minSpan:(double)minSpan;
- (NSColor *)bandColor:(const std::string &)band;
- (void)setQsosPerBand:(std::map<std::string, size_t>)counts;
- (NSColor *)colorFor:(const ADIFMapAgg &)a entity:(BOOL)entity;
- (NSColor *)programColor:(const std::string &)program;
- (NSBezierPath *)marker:(int)kind at:(NSPoint)p size:(double)r;
- (double)dotRadius:(size_t)qsos;
- (NSBezierPath *)outlineOf:(const adif::OverlayArea &)a;
- (const mapview::PlaneShape &)outlineShape:(const adif::OverlayArea &)a;  // its outline on the plane, kept for the projection
- (void)styleLine:(NSBezierPath *)path;
- (NSBezierPath *)contactMarkerAt:(NSPoint)p;
- (BOOL)programShown:(const adif::MapPark &)pk;
- (BOOL)parkPinned:(const adif::MapPark &)pk;
- (void)drawLabel:(NSString *)text at:(NSPoint)p size:(CGFloat)size alpha:(CGFloat)alpha;
- (NSRect)clearRect;
- (void)legendAt:(NSRect)box;
- (void)drawScaleBar;
- (void)drawLegend;
- (void)drawSpotRate;
- (void)drawInfoBox;
- (ADIFMapHit)hitAt:(NSPoint)p;
- (void)mouseMoved:(NSEvent *)event;
- (void)mouseExited:(NSEvent *)event;
- (void)mouseDown:(NSEvent *)event;
- (void)mouseDragged:(NSEvent *)event;
- (void)mouseUp:(NSEvent *)event;
- (void)scrollWheel:(NSEvent *)event;
- (void)magnifyWithEvent:(NSEvent *)event;
- (void)keyDown:(NSEvent *)event;
- (void)setFrameSize:(NSSize)size;
/// What is under the pointer at a point of the window worked out, and told (mouseMoved's, and a gesture's end).
- (void)hoverAtWindowPoint:(NSPoint)at;
/// Nothing under the pointer any more, and told.
- (void)hoverCleared;
/// The pointer over the map: what a gesture would show made ahead once it rests, if it is behind.
- (void)pointerOverMap;
@end

// The map's parts (MapLayers.mm), in the drawing's order.
// Map Detail (MapOsm.mm).
@interface ADIFMapView (Osm)
- (void)osmChanged;  // regions downloaded or removed
- (double)maxZoomHere;
- (void)drawOsm:(MapDrawCtx &)d;
- (void)drawOsmCredit;
- (NSString *)creditLine;  // "" when nothing needs crediting
@end

// Propagation: the aurora, the spots' heat map, the NCDXF beacons (MapPropagation.mm).
@interface ADIFMapView (Propagation)
- (void)drawAurora:(MapDrawCtx &)d;
- (void)drawSpotHeat:(MapDrawCtx &)d;
- (void)drawBeacons:(MapDrawCtx &)d;
- (size_t)beaconAt:(NSPoint)p;  // the beacon marker under a point, or (size_t)-1
@end

// The picture's layers (MapPicture.mm, MapLayerTable.h): a view each, drawn only when marked.
@interface ADIFMapView (Picture)
/// The layers' views, in the mover (the moved ones) and above the picture's frame (hover, the chrome), made as the view is.
- (void)makeLayers;
/// The layers that show any of `changes` (mapview::PictureChange) marked to be drawn.
- (void)markChanges:(uint32_t)changes;
/// Layers marked to be drawn: held while a gesture is under way (drawn at its end).
- (void)markLayers:(mapview::PictureLayers)layers;
/// The shown layers marked and not drawn yet.
- (mapview::PictureLayers)layersMarked;
/// Each layer's view drawn now: those marked, or (`always`) every one.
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

// The picture and its gestures (MapGesture.mm): the frame that moves and scales the picture's layers, the layers round it, and a
// gesture's state from its first step to its end.
@interface ADIFMapView (Gesture)
/// The picture's frame and mover, and its layers in them, made as the view is.
- (void)makePicture;
/// A gesture's step begun, before its event changes the view (a gesture begun with the first; none when the view can't show one, and
/// the step is then drawn as any change). `p`: where the pointer is, in the view (NAN: not known).
- (void)gestureStepBegins:(mapview::Gesture::Kind)kind at:(NSPoint)p;
/// The step ended, after its event: its phases say whether the gesture ends now, waits for a momentum or a quiet time, or goes on.
- (void)gestureStepEnded:(NSEventPhase)phase momentum:(NSEventPhase)momentum;
/// The picture moved to where the view's numbers now put it (viewChanged's, inside a step).
- (void)moveGesturePicture;
/// A gesture's own end (a mouseUp, a keyUp): the gesture under way ended if it is of that kind.
- (void)gestureEndedBy:(mapview::Gesture::Kind)kind;
/// A gesture under way ended now and the map drawn sharp, for what can't wait for its end (a command that moves the view does it
/// itself). Nothing when none is under way.
- (void)endGesture;
/// A gesture under way put away, the Map closed or hidden: its picture and timer gone, the map marked to be drawn when it shows.
- (void)putAwayGesture;
/// `layers` (the surface's or the marks' sets) drawn for the view now during a gesture: the surface at a step, the marks at a pause,
/// their mover put back in place.
- (void)drawForStep:(mapview::PictureLayers)layers;
/// The view as it is now, as a picture drawn for it keeps it.
- (mapview::DrawnView)drawnNow;
@end

// The globe turned on the GPU during a gesture (MapTurn.mm): pictures of the map's features (the whole world's, Equirectangular, and the
// view's region's, in the globe's projection), wrapped onto the disc at each step by the inverse of the globe's projection.
@interface ADIFMapView (Turn)
/// Whether the turn's pictures show the view as it is now at a texel a device pixel or more wherever it shows (checked at points over
/// the view): NO when none is ready, or the zoom is past them; the gesture then draws the surface at each step.
- (BOOL)turnCovers;
/// The same with `margin` times the texels a device pixel the sharpness keeps (a gesture's steps back to the turn need some to spare,
/// so the turn and the drawn steps don't take turns at the line).
- (BOOL)turnCoversBy:(double)margin;
/// The turn shown for a gesture on the globe, if its pictures cover the view (turnCovers): NO when they don't (or no Metal device).
- (BOOL)beginTurn;
/// The turned globe drawn for the view as it is now (a step's).
- (void)showTurn;
/// The turn hidden (the gesture's end: in the commit that shows the sharp frame; or a step its pictures don't cover).
- (void)endTurn;
/// The turn's state: shown or not, its pictures' sizes, the one being drawn, and the last frame's numbers (where the globe was turned,
/// the disc's radius and centre in the view, points, whether the region's picture was bound), whether they cover the view now (and
/// the last point found short: where, which part, each picture's texels a pixel), the last step's GPU time. For the harness.
- (NSString *)turnForTests;
/// The pictures made now, every tile at once, and how long it took (the harness's: it waits for no run loop).
- (NSString *)makeTurnForTests;
/// The pieces' and the slices' times since this was last asked: how many, the median, the longest (ms). For the benchmark.
- (NSString *)turnTilesForTests;
/// The turn's textures' memory in MB ("turn.world 280.0, turn.region 132.0, turn.drawing 0.0"). For the benchmark's memory by store.
- (NSString *)turnStoresForTests;
/// The texel each of the turn's pictures holds at a place, as stored (premultiplied): "region A R G B, world A R G B", "none" for a
/// picture not made or not reaching it. For the harness (the ocean left clear for the shader).
- (NSString *)turnTexelsForTests:(double)lon lat:(double)lat;
/// The region being made ahead during a gesture finished now, every piece at once (as if the run loop had the time): NO when none is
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

// The terrain (MapRelief.mm).
@interface ADIFMapView (Relief)
- (void)drawRelief:(CGContextRef)ctx land:(CGPathRef)land;  // in plane units, over the land just filled
/// The terrain's shadows and light kept as grey images let go (the terrain turned off).
- (void)letGoOfRelief;
/// The terrain's memory in MB ("relief.grey 42.5, relief.kept 64.0"): the image and its smaller copies, and the bytes of the shadows
/// and light kept as grey images still mapped (given back with their last image, Core Animation's drawings' included). For the
/// benchmark's memory by store and the harness.
- (NSString *)reliefStoresForTests;
/// The terrain's drawings since the view was made, those that drew from the kept images and those that drew from the indexed ones;
/// the kept images made, let go, and whether they are held now. For the harness.
- (NSString *)reliefDrawsForTests;
/// The terrain drawn from the indexed images alone (YES) or as the Map chooses, the layers that draw it drawn again: the harness's
/// reference for the screen's picture.
- (void)setReliefIndexedForTests:(BOOL)indexed;
@end

@interface ADIFMapView (Layers)
- (double)sunSeconds;
- (double)qsoSunSeconds;
- (void)drawDayNight:(MapDrawCtx &)d;
- (void)drawWorkedAreas:(MapDrawCtx &)d;
- (size_t)workedAreaAt:(MapLayerId)layer lon:(double)lon lat:(double)lat;  // a worked area's index (adif::areaIndex), or npos
- (BOOL)parkFiltered:(const adif::PotaPark &)p;
/// What the frame's parts share, worked out for `area` (the view's bounds; the ground's, with its margin) without drawing: NO when the
/// view can't show the map yet (no room, or no view to fit).
- (BOOL)prepareFrame:(MapDrawCtx &)d in:(NSRect)area;
/// The base map (MapDrawCtx prepared): it leaves the two clips the later parts draw in, d.ctx set; none (d.ctx nil) when no room yet.
- (void)drawBase:(MapDrawCtx &)d;
- (void)drawGridLines:(MapDrawCtx &)d;
- (void)drawDxccLand:(MapDrawCtx &)d;
/// The shapes the map layer's parts keep on the plane for the projection (MapCaches.h: the worked land, the worked areas, the
/// overlays' outlines) projected as those parts project them, until `deadline` (seconds of CLOCK_UPTIME_RAW; one shape at least):
/// YES once all are kept, so a drawing after it projects none at once.
- (BOOL)keepShapesUntil:(double)deadline;
/// Whether an overlay's outlines are drawn (its Overlay box; the counties' from 2.5x).
- (BOOL)outlines:(adif::Overlay)o;
/// How many of the worked land's regions and the worked areas meet `area`, the plane drawn by `xf` (from the shapes kept).
- (size_t)turnedItemsIn:(NSRect)area transform:(const mapview::ViewTransform &)xf;
- (void)drawOverlays:(MapDrawCtx &)d;
- (void)drawIota:(MapDrawCtx &)d;
- (void)drawCities:(MapDrawCtx &)d;
- (void)drawLines:(MapDrawCtx &)d;
- (NSBezierPath *)archedViewPathFromLat:(double)lat1 lon:(double)lon1 toLat:(double)lat2 lon:(double)lon2 middle:(NSPoint *)middle;
- (void)drawSquares:(MapDrawCtx &)d;
- (void)drawGridLabels:(MapDrawCtx &)d;
- (void)drawRings:(MapDrawCtx &)d;
- (void)drawDxccDots:(MapDrawCtx &)d;
- (void)drawContacts:(MapDrawCtx &)d;
- (void)drawPrograms:(MapDrawCtx &)d;
- (void)drawMine:(MapDrawCtx &)d;
- (void)drawSelection:(MapDrawCtx &)d;
// The POTA parks marked in the view now (a badge, dot or outline each), and a park's colour
// there: its tree's, as the legend gives it.
- (std::vector<ADIFParkSpot>)parksInView;
- (NSColor *)parkColor:(const ADIFParkSpot &)spot;
- (NSBezierPath *)treeAt:(NSPoint)c size:(double)h;
- (double)parkBadgeRadius:(const ADIFParkSpot &)spot;
- (void)drawParkBadgeAt:(NSPoint)c radius:(double)r color:(NSColor *)tree worked:(BOOL)worked activated:(BOOL)activated lit:(BOOL)lit;
- (void)placeParks;
- (void)drawParkBadges:(BOOL)worked;
- (bool)selectionAt:(NSPoint *)p radius:(double *)r;  // where the chosen thing's marker is, and its size
- (NSBezierPath *)selectionShape;                      // the chosen thing's own shape (a square, an area...), else nil
- (void)drawSelectionHalo;
- (void)drawFound:(MapDrawCtx &)d;
- (void)drawFoundCard:(NSPoint)anchor in:(NSRect)bounds;
- (void)drawSpotlight:(MapDrawCtx &)d;
- (void)drawParkOutlines;
- (size_t)parkOutlineAt:(double)lon lat:(double)lat;  // the park (index in ADIFPotaParks) whose drawn outline holds the point, or npos
- (void)drawParkLabelsIn:(NSRect)b;
- (NSBezierPath *)spotMarkerAt:(NSPoint)p;
- (double)spotRadius:(const ADIFMapSpot &)s;  // its marker's, ring and all
- (void)placeHoverRings;  // the spot under the pointer's ring, turning (MapLayers.mm)
- (void)drawPotaSpotAt:(NSPoint)p radius:(double)r color:(NSColor *)c alpha:(CGFloat)alpha lit:(BOOL)lit spot:(const ADIFMapSpot &)s hovered:(BOOL)hovered;
- (void)strokeSpotRings:(const ADIFMapSpot &)s at:(NSPoint)p radius:(double)ring color:(NSColor *)c lit:(BOOL)lit hovered:(BOOL)hovered;
- (CGFloat)spotAlpha:(const ADIFMapSpot &)s;
- (bool)lit:(ADIFMapHit::Kind)kind index:(size_t)i;  // picked out in the layer being drawn (MapPicture.mm)
- (bool)spotLit:(size_t)k;     // under the pointer or chosen
- (bool)spotterLit:(size_t)j;  // so, or a spotter of such a spot
- (void)drawSpotLines:(MapDrawCtx &)d;
- (void)drawChosenPath:(MapDrawCtx &)d;
- (void)hatch:(NSBezierPath *)path within:(NSRect)whole;
- (void)drawSpots:(MapDrawCtx &)d;
- (void)drawSpotters:(MapDrawCtx &)d;
- (void)drawSpotterAt:(NSPoint)p radius:(double)r lit:(BOOL)lit dark:(BOOL)dark faint:(BOOL)faint;
- (double)spotterRadius:(bool)lit;
- (size_t)spotAt:(NSPoint)p;     // the spot whose marker is under the point, or npos
- (size_t)spotterAt:(NSPoint)p;  // the spotter whose marker is under the point, or npos
@end

/// VoiceOver on the map (MapAccessibility.mm): the view a group named the map, its value the information box; its children the
/// legend (a group of sections, a section a layer's or a heading's, its rows text or, those a click turns off or on, checkboxes a
/// press turns), the selection and its own subviews; what is under a point named by its layer's entry; a rotor over the spots.
@interface ADIFMapView (Accessibility) <NSAccessibilityCustomRotorItemSearchDelegate>
/// The legend's rows as VoiceOver reads them, kept as the legend is drawn (drawLegend): none, then each in its turn.
- (void)forgetSpokenLegend;
- (void)speakLegendRow:(const ADIFLegendRow &)row at:(NSRect)rect;
/// A hit in words, named by the layer whose part found it (its entry's title; the view's own parts, theirs): "Spots: K1ABC, 20m FT8".
- (NSString *)spokenHit:(const ADIFMapHit &)hit;
@end
