#import "Panels/Map/MapView.h"
#import "Panels/Map/MapCaches.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/MainThread.h"
#import "UI/Theme.h"
#import "Services/Solar.h"
#include "adif_beacons.h"

#import "Foundation/L10n.h"

#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Foundation/PluginHost.h"
#import "Services/PotaParks.h"
#import "Foundation/Strings.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_spec.h"

#include <algorithm>
#include <cmath>
#include <dlfcn.h>
#include <fstream>
#include <list>
#include <optional>
#include <sstream>

using namespace adifhost;
using namespace mapview;
using GestureKind = mapview::Gesture::Kind;

namespace mapview {

os_log_t signposts() {
    static os_log_t log = os_log_create("org.nextpad.adiflint", "map");
    return log;
}

TimingHook timingHook = nullptr;

// ── Colours ──

NSColor *rgb(unsigned hex, CGFloat a) {
    return [NSColor colorWithSRGBRed:((hex >> 16) & 0xFF) / 255.0 green:((hex >> 8) & 0xFF) / 255.0 blue:(hex & 0xFF) / 255.0 alpha:a];
}

// The palettes and band colours live in adif_palette (the tests check them).
const MapPalette &paletteAt(int i) { return adif::mapPalette(i); }

void setFill(CGContextRef ctx, unsigned hex, CGFloat a) {
    CGContextSetRGBFillColor(ctx, ((hex >> 16) & 0xFF) / 255.0, ((hex >> 8) & 0xFF) / 255.0, (hex & 0xFF) / 255.0, a);
}
void setStroke(CGContextRef ctx, unsigned hex, CGFloat a) {
    CGContextSetRGBStrokeColor(ctx, ((hex >> 16) & 0xFF) / 255.0, ((hex >> 8) & 0xFF) / 255.0, (hex & 0xFF) / 255.0, a);
}

static int bandIndex(const std::string &band) { return adif::bandOrder(band); }

// Whether a marker in this colour needs a light edge to show on a dark map (60m's navy).
bool darkColour(NSColor *c) {
    NSColor *s = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return s && 0.2126 * s.redComponent + 0.7152 * s.greenComponent + 0.0722 * s.blueComponent < 0.22;
}

// By Night every colour shows as a red of its brightness on a near-black ground, where a dark edge is lost (1.3:1 at most against
// Night's land and ocean, WCAG 2's contrast) and a light one stands out (4:1 or more), whatever the mark's own colour.
bool lightEdge(NSColor *c, const MapPalette &pal) { return pal.dark && (pal.night || darkColour(c)); }

static NSColor *ramp(double t, const MapPalette &p) {
    return rgb(adif::viridisColour(p.rampFrom + std::clamp(t, 0.0, 1.0) * (1 - p.rampFrom) * (p.dark ? 1 : 0.9)));
}

// QSO counts in five steps: 1, 2-4, 5-9, 10-24, 25 and more.
static int countBucket(size_t n) { return n <= 1 ? 0 : n <= 4 ? 1 : n <= 9 ? 2 : n <= 24 ? 3 : 4; }
static const char *const kCountLabels[5] = {N_("1 QSO"), "2-4", "5-9", "10-24", "25+"};
static const char *const kModeLabels[3] = {"CW", N_("Phone"), N_("Data")};

// A legend row a click turns off or on (`id`, onLegendToggle), faded while off.
static ADIFLegendRow switchableRow(LegendMark mark, NSColor *color, const std::string &text, const std::string &id, bool off) {
    ADIFLegendRow e{mark, color, text};
    e.toggle = id, e.off = off;
    return e;
}

// ── Programs ──

const ProgramInfo kPrograms[] = {{"WWFF", N_("WWFF (parks)")},       {"SOTA", N_("SOTA (summits)")},       {"IOTA", N_("IOTA (islands)")},        {"GMA", N_("GMA (mountains)")},
                                 {"WWBOTA", N_("WWBOTA (bunkers)")},   {"HEMA", N_("HEMA (hills)")},          {"SIOTA", N_("SiOTA (silos)")},
                                 {"WCA", N_("WCA (castles)")},         {"ILLW", N_("ILLW (lighthouses)")},    {"ARLHS", N_("ARLHS (lighthouses)")},
                                 {"MOTA", N_("MOTA (mills)")},         {"ZLOTA", N_("ZLOTA (New Zealand)")}, {"WOTA", N_("WOTA (Lake District)")}};
const size_t kProgramCount = sizeof(kPrograms) / sizeof(kPrograms[0]);

const OverlayCache &overlay(adif::Overlay o) {
    static std::map<int, OverlayCache> all;
    OverlayCache &c = all[(int)o];
    if (c.areas.empty())
        for (size_t i = 0; i < adif::overlayCount(o); ++i) {
            c.areas.push_back(adif::overlayArea(o, i));
            double w = 999, e = -999, so = 999, n = -999;
            for (const auto &ring : c.areas.back().rings)
                for (const auto &p : ring) w = std::min(w, p.first), e = std::max(e, p.first), so = std::min(so, p.second), n = std::max(n, p.second);
            c.span.emplace_back(e - w, n - so);
        }
    return c;
}

// The 1:10m detail, read once from map-detail.bin beside the plugin; empty without it (the
// map then stays on the 1:50m maps).
const adif::MapDetail &mapDetail() {
    static adif::MapDetail detail;
    static bool tried = false;
    if (!tried) {
        tried = true;
        Dl_info info{};
        if (dladdr((const void *)&mapDetail, &info) && info.dli_fname) {
            std::string path = info.dli_fname;
            path = path.substr(0, path.find_last_of('/')) + "/map-detail.bin";
            std::ifstream in(path, std::ios::binary);
            std::stringstream bytes;
            bytes << in.rdbuf();
            detail.load(bytes.str());
        }
    }
    return detail;
}

// Natural Earth's zoom levels are a web map's: the whole world is about 2 on ours at 1x.
double webZoom(double zoom) { return std::log2(std::max(1.0, zoom)) + 2; }

// A detail layer's shapes in a box of longitude and latitude, on the plane; `keep` decides by
// a shape's rank.
static CGMutablePathRef detailPath(const adif::Projector &pr, adif::DetailLayer l, bool polygons, double west, double south, double east, double north,
                            const std::function<bool(int)> &keep) {
    MAP_INTERVAL("detailPath");
    const adif::MapDetail &detail = mapDetail();
    CGMutablePathRef m = CGPathCreateMutable();
    for (size_t i : detail.within(l, west, south, east, north)) {
        const adif::DetailShape &shape = detail.shapes(l)[i];
        if (!keep(shape.rank)) continue;
        for (const adif::ShapePiece &piece : adif::projectShape(pr, detail.points(l, shape), polygons, false)) {
            for (size_t k = 0; k < piece.pts.size(); ++k)
                if (k == 0) CGPathMoveToPoint(m, nullptr, piece.pts[k].first, piece.pts[k].second);
                else CGPathAddLineToPoint(m, nullptr, piece.pts[k].first, piece.pts[k].second);
            if (piece.closed) CGPathCloseSubpath(m);
        }
    }
    return m;
}

// detailPath's path, kept: made again only when the projection, the layer or the shapes it holds change (those in the box that
// `keep` keeps, in the file's order: the same shapes give the same path). The cache owns the path, kept for this frame and the next.
CGPathRef keptDetailPath(MapCaches &caches, const adif::Projector &pr, adif::DetailLayer l, bool polygons, double west, double south,
                         double east, double north, const std::function<bool(int)> &keep) {
    ADIF_ASSERT_MAIN("Map Detail's kept paths used (MapCaches.h)");
    const adif::MapDetail &detail = mapDetail();
    std::vector<size_t> shapes;
    for (size_t i : detail.within(l, west, south, east, north))
        if (keep(detail.shapes(l)[i].rank)) shapes.push_back(i);
    ProjectionKey projection = projectionKey(pr);
    for (auto it = caches.detail.begin(); it != caches.detail.end(); ++it)
        if (it->projection == projection && it->layer == (int)l && it->polygons == polygons && it->shapes == shapes) {
            caches.detail.splice(caches.detail.begin(), caches.detail, it);  // the newest first
            return it->path;
        }
    KeptDetailPath made;
    made.projection = projection, made.layer = (int)l, made.polygons = polygons;
    made.path = detailPath(pr, l, polygons, west, south, east, north, keep);
    for (size_t i : shapes) made.points += detail.shapes(l)[i].count;
    made.shapes = std::move(shapes);
    caches.detail.push_front(std::move(made));
    if (caches.detail.size() > kDetailPaths) {
        CGPathRelease(caches.detail.back().path);
        caches.detail.pop_back();
    }
    return caches.detail.front().path;
}

// A layer projected onto the plane, kept for the last few projections used (with the globe's turn): the view's, and the globe's
// turn's picture of the world (MapTurn.mm, Equirectangular) beside the globe's, so neither throws the other's away.
// On the globe, shapes are cut where they go behind (adif::projectShape).
CGPathRef projectedLayer(const adif::Projector &pr, adif::MapLayer l, int maxRank) {
    ADIF_ASSERT_MAIN("the base map's projected paths used (projectedLayer)");
    using Key = std::tuple<int, long, long>;
    struct Kept {
        Key key;
        std::map<std::tuple<int, int>, CGPathRef> paths;
    };
    constexpr size_t kProjections = 3;  // the view's projection, the turn's, and the one before (a flat map and the globe, say)
    static std::list<Kept> kept;        // the newest first
    Key key{(int)pr.kind(), std::lround(pr.centerLat() * 1e6), std::lround(pr.centerLon() * 1e6)};
    auto at = std::find_if(kept.begin(), kept.end(), [&](const Kept &k) { return k.key == key; });
    if (at == kept.end()) {
        kept.push_front(Kept{key, {}});
        if (kept.size() > kProjections) {
            for (auto &kv : kept.back().paths) CGPathRelease(kv.second);
            kept.pop_back();
        }
    } else if (at != kept.begin()) {
        kept.splice(kept.begin(), kept, at);
    }
    CGPathRef &p = kept.front().paths[{(int)l, maxRank}];
    if (p) return p;
    MAP_INTERVAL("projectedLayer");
    bool polygons = l == adif::MapLayer::Land110 || l == adif::MapLayer::Land50 || l == adif::MapLayer::Lakes110 || l == adif::MapLayer::Lakes50;
    CGMutablePathRef m = CGPathCreateMutable();
    for (size_t i = 0; i < adif::layerShapeCount(l); ++i) {
        if (adif::layerShapeRank(l, i) > maxRank) continue;
        for (const adif::ShapePiece &piece : adif::projectShape(pr, adif::layerShape(l, i), polygons, false)) {
            for (size_t k = 0; k < piece.pts.size(); ++k)
                if (k == 0) CGPathMoveToPoint(m, nullptr, piece.pts[k].first, piece.pts[k].second);
                else CGPathAddLineToPoint(m, nullptr, piece.pts[k].first, piece.pts[k].second);
            if (piece.closed) CGPathCloseSubpath(m);
        }
    }
    p = m;
    return p;
}

bool keepTurnBase(MapCaches &caches, const adif::Projector &pr, adif::MapLayer l, int maxRank, double deadline) {
    ADIF_ASSERT_MAIN("the turn's base map kept (keepTurnBase)");
    if (ProjectionKey k = projectionKey(pr); k != caches.baseFor) caches.base.clear(), caches.baseNext.clear(), caches.baseFor = k;
    size_t &next = caches.baseNext[{(int)l, maxRank}], count = adif::layerShapeCount(l);
    if (next >= count) return true;
    MAP_INTERVAL("projectedLayer");
    std::vector<adif::ShapePiece> &pieces = caches.base[{(int)l, maxRank}];
    bool polygons = l == adif::MapLayer::Land110 || l == adif::MapLayer::Land50 || l == adif::MapLayer::Lakes110 || l == adif::MapLayer::Lakes50;
    for (; next < count; ++next) {
        if (adif::layerShapeRank(l, next) > maxRank) continue;
        for (adif::ShapePiece &piece : thinnedPieces(adif::projectShape(pr, adif::layerShape(l, next), polygons, false), caches.thin))
            pieces.push_back(std::move(piece));
        if ((double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9 >= deadline) return ++next >= count;
    }
    return true;
}

CGPathRef turnBasePath(MapCaches &caches, const adif::Projector &pr, adif::MapLayer l, int maxRank, double minX, double minY, double maxX,
                       double maxY) {
    ADIF_ASSERT_MAIN("the turn's base map used (turnBasePath)");
    keepTurnBase(caches, pr, l, maxRank, INFINITY);
    CGMutablePathRef m = CGPathCreateMutable();
    for (const adif::ShapePiece &piece : cutPieces(caches.base[{(int)l, maxRank}], minX, minY, maxX, maxY)) {
        for (size_t k = 0; k < piece.pts.size(); ++k)
            if (k == 0) CGPathMoveToPoint(m, nullptr, piece.pts[k].first, piece.pts[k].second);
            else CGPathAddLineToPoint(m, nullptr, piece.pts[k].first, piece.pts[k].second);
        if (piece.closed) CGPathCloseSubpath(m);
    }
    return m;
}

}  // namespace mapview

namespace {

// A gesture's step (MapGesture.mm): begun before the event changes the view, ended as the handler returns, however it returns.
struct GestureStep {
    __unsafe_unretained ADIFMapView *view;
    NSEventPhase phase, momentum;
    GestureStep(ADIFMapView *v, GestureKind kind, NSPoint at, NSEventPhase ph = NSEventPhaseNone, NSEventPhase mo = NSEventPhaseNone)
        : view(v), phase(ph), momentum(mo) {
        [v gestureStepBegins:kind at:at];
    }
    ~GestureStep() { [view gestureStepEnded:phase momentum:momentum]; }
    GestureStep(const GestureStep &) = delete;
    GestureStep &operator=(const GestureStep &) = delete;
};

}  // namespace

@implementation ADIFMapView

+ (void)setTimingHook:(mapview::TimingHook)hook {
    mapview::timingHook = hook;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _look.layer[kLayerSquares].show = _look.layer[kLayerCountries].show = _look.layer[kLayerPota].show = true;
        _zoom = 1;
        _beaconBand = -1;
        _minYear = _maxYear = 0;
        _hasHome = false;
        _homeLat = _homeLon = 0;
        [self makePicture];
    }
    return self;
}

- (BOOL)gesturing {
    return _gesture.kind != GestureKind::None;
}

// The map is drawn in its picture's layers (MapPicture.mm): a mark for the view is every layer's (each change the Map knows of marks
// only the layers that show it: markChanges:), held while a gesture is under way.
- (void)setNeedsDisplay:(BOOL)flag {
    if (flag) {
        _groundMarked = YES;    // the ground drawn again too, not only placed
        ++_turnLogGeneration;  // and the globe's turn's picture is behind
        return [self markLayers:mapview::kAllPictureLayers];
    }
    for (NSView *v in _pictureLayerViews) [v setNeedsDisplay:NO];
}

- (void)setNeedsDisplayInRect:(NSRect)rect {
    _groundMarked = YES;
    ++_turnLogGeneration;
    [self markLayers:mapview::kAllPictureLayers];
}

// Drawn now, as the view's own drawing was (the marks placed, then the layers drawn): AppKit doesn't display a layer-backed
// subview for its parent's display (measured).
- (void)displayIfNeeded {
    [super displayIfNeeded];
    [_marksMove displayIfNeeded];
    [self displayLayers:NO];
}

- (void)display {
    [super display];
    [_marksMove display];
    [self displayLayers:YES];
}

- (BOOL)isFlipped {
    return NO;
}
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (double)zoom {
    return _zoom;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow |
                                                     NSTrackingInVisibleRect
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (ADIFMapAgg)aggregate:(const std::vector<size_t> &)qsos {
    ADIFMapAgg a;
    std::map<std::string, size_t> bands;
    size_t modes[3] = {0, 0, 0};
    std::string first;
    for (size_t i : qsos) {
        if (i >= _data.qsos.size()) continue;
        const adif::MapQso &q = _data.qsos[i];
        ++a.count;
        a.confirmed |= q.confirmed;
        if (!q.band.empty()) ++bands[q.band];
        ++modes[std::clamp(q.modeGroup, 0, 2)];
        if (q.date8.size() == 8 && (first.empty() || q.date8 < first)) first = q.date8;
    }
    size_t most = 0;
    for (const auto &kv : bands)  // ties: the lower band
        if (kv.second > most || (kv.second == most && bandIndex(kv.first) < bandIndex(a.band))) most = kv.second, a.band = kv.first;
    a.mode = modes[0] >= modes[1] && modes[0] >= modes[2] ? 0 : modes[1] >= modes[2] ? 1 : 2;
    a.year = first.empty() ? 0 : std::atoi(first.substr(0, 4).c_str());
    return a;
}

- (void)setData:(const adif::MapData &)data entities:(const std::vector<ADIFMapEntity> &)entities {
    _data = data;
    _entities = entities;
    _squareAgg.clear();
    _entityAgg.clear();
    _contactAgg.clear();
    _contacts.clear();
    for (const adif::MapSquare &sq : _data.squares) _squareAgg.push_back([self aggregate:sq.qsoIndex]);
    for (const ADIFMapEntity &e : _entities) _entityAgg.push_back([self aggregate:e.qsos]);
    std::map<std::pair<long, long>, size_t> at;  // QSOs at the same place (to about 10 m) share a marker
    for (size_t i = 0; i < _data.qsos.size(); ++i) {
        const adif::MapQso &q = _data.qsos[i];
        if (!q.located) continue;
        auto [it, added] = at.emplace(std::make_pair(std::lround(q.lat * 1e4), std::lround(q.lon * 1e4)), _contacts.size());
        if (added) _contacts.push_back({q.lat, q.lon, {}});
        _contacts[it->second].qsos.push_back(i);
    }
    for (const ADIFMapContact &c : _contacts) _contactAgg.push_back([self aggregate:c.qsos]);
    for (auto &m : _areaQsos) m.clear();
    for (auto &m : _areaAgg) m.clear();
    for (size_t i = 0; i < _data.qsos.size(); ++i) {
        const adif::QsoAreas &a = _data.qsos[i].areas;
        if (!a.state.empty()) _areaQsos[kLayerStates][a.state].push_back(i);
        if (!a.county.empty()) _areaQsos[kLayerCounties][a.county].push_back(i);
        if (a.cq) _areaQsos[kLayerCq][std::to_string(a.cq)].push_back(i);
        if (a.itu) _areaQsos[kLayerItu][std::to_string(a.itu)].push_back(i);
    }
    for (size_t l = 0; l < kLayerCount; ++l)
        for (const auto &[name, qsos] : _areaQsos[l]) _areaAgg[l][name] = [self aggregate:qsos];
    _iotaQsos.clear();
    _potaWork.clear();
    ++_dataGeneration;
    _worked = adif::workedIndex(_data.qsos, &ADIFCountries());  // what the spots mean for this log
    for (ADIFMapSpot &s : _spots) s.status = adif::spotStatus(_worked, s.spot, &ADIFCountries());
    for (size_t i = 0; i < _data.qsos.size(); ++i) {
        if (!_data.qsos[i].iota.empty()) _iotaQsos[_data.qsos[i].iota].push_back(i);
        for (const std::string &ref : _data.qsos[i].potaHunted) _potaWork[ref].hunted.push_back(i);
        for (const std::string &ref : _data.qsos[i].potaActivated) _potaWork[ref].activated.push_back(i);
    }
    std::set<std::string> bands;
    _minYear = _maxYear = 0;
    for (const adif::MapQso &q : _data.qsos) {
        if (!q.band.empty()) bands.insert(q.band);
        int y = q.date8.size() == 8 ? std::atoi(q.date8.substr(0, 4).c_str()) : 0;
        if (y > 0) _minYear = _minYear ? std::min(_minYear, y) : y, _maxYear = std::max(_maxYear, y);
    }
    _bands.assign(bands.begin(), bands.end());
    std::sort(_bands.begin(), _bands.end(), [](const std::string &a, const std::string &b) {
        int x = bandIndex(a), y = bandIndex(b);
        if (x < 0) x = 1000;
        if (y < 0) y = 1000;
        return x != y ? x < y : a < b;
    });
    _hover = ADIFMapHit();
    _selected = ADIFMapHit();
    [self markChanges:mapview::kChangeLog | mapview::kChangeSelection | mapview::kChangeChosenSpot | mapview::kChangeSunAt | mapview::kChangeHover];
}

- (void)setProjector:(const adif::Projector &)projector home:(NSString *)homeGrid lat:(double)lat lon:(double)lon {
    bool same = projector.kind() == _base.kind() && projector.centerLat() == _base.centerLat() && projector.centerLon() == _base.centerLon();
    _base = projector;
    if (!same) _pr = projector;
    _homeGrid = homeGrid;
    _hasHome = homeGrid.length > 0;
    _homeLat = lat, _homeLon = lon;
    if (!same) [self showWorld];
    else [self markChanges:mapview::kChangeLog];  // home: the lines, the rings, the chosen path, the globe's legend
}

- (const std::vector<ADIFMapContact> &)contacts {
    return _contacts;
}

- (void)setSpots:(const std::vector<ADIFMapSpot> &)spots now:(long long)now maxAge:(long long)maxAge {
    // The stations that heard them: one marker per spotter and place.
    std::vector<ADIFMapSpotter> spotters;
    std::map<std::tuple<std::string, long, long>, size_t> at;
    for (size_t k = 0; k < spots.size(); ++k)
        for (const ADIFSpotHeard &h : spots[k].heard) {
            auto key = std::make_tuple(adif::spotterCall(h.call), std::lround(h.lat * 10), std::lround(h.lon * 10));
            auto [it, fresh] = at.emplace(key, spotters.size());
            if (fresh) {
                ADIFMapSpotter s;
                s.call = h.call, s.lat = h.lat, s.lon = h.lon;
                spotters.push_back(s);
            }
            std::vector<size_t> &list = spotters[it->second].spots;
            if (list.empty() || list.back() != k) list.push_back(k);
        }
    // Keep the spot or spotter under the pointer and the one chosen: a spot by its station and
    // band, a spotter by its call.
    auto same = [&](ADIFMapHit &h) {
        if (h.kind == ADIFMapHit::Spot) {
            if (h.index >= _spots.size()) return (void)(h = ADIFMapHit());
            const adif::Spot &was = _spots[h.index].spot;
            for (size_t k = 0; k < spots.size(); ++k)
                if (spots[k].spot.activator == was.activator && spots[k].spot.band == was.band) return (void)(h.index = k);
            h = ADIFMapHit();
        } else if (h.kind == ADIFMapHit::Spotter) {
            if (h.index >= _spotters.size()) return (void)(h = ADIFMapHit());
            std::string was = adif::spotterCall(_spotters[h.index].call);
            for (size_t k = 0; k < spotters.size(); ++k)
                if (adif::spotterCall(spotters[k].call) == was) return (void)(h.index = k);
            h = ADIFMapHit();
        }
    };
    same(_hover);
    same(_selected);
    _spots = spots;
    for (ADIFMapSpot &s : _spots) s.status = adif::spotStatus(_worked, s.spot, &ADIFCountries());
    _spotters = std::move(spotters);
    _spotsNow = now, _spotMaxAge = maxAge;
    [self markChanges:mapview::kChangeSpots];
}

- (const std::vector<ADIFMapSpotter> &)spotters {
    return _spotters;
}

- (void)setInfo:(const std::vector<ADIFInfoRow> &)rows {
    auto same = [](const ADIFInfoRow &a, const ADIFInfoRow &b) { return a.label == b.label && a.value == b.value && a.heading == b.heading; };
    if (rows.size() == _info.size() && std::equal(rows.begin(), rows.end(), _info.begin(), same)) return;
    _info = rows;
    self.accessibilityValue = [self infoText];  // what VoiceOver reads for the box it can't see
    [self markChanges:mapview::kChangeChrome];
}

- (NSString *)infoText {
    NSMutableArray *lines = [NSMutableArray array];
    for (const ADIFInfoRow &r : _info)
        [lines addObject:r.heading || r.label.empty() ? ADIFString(r.heading ? r.label : r.value)
                                                      : [NSString stringWithFormat:@"%@: %@", ADIFString(r.label), ADIFString(r.value)]];
    return [lines componentsJoinedByString:@"\n"];
}

- (const std::vector<ADIFInfoRow> &)info {
    return _info;
}

// The information box, bottom right (above the legend when that is there too): a heading, then each label and
// its value, a long value wrapped; cut short with "..." when the map is too low for all of it.
- (void)drawInfoBox {
    MAP_INTERVAL("drawInfoBox");
    const MapPalette &pal = paletteAt(_look.palette);
    NSColor *ink = [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.92];
    NSColor *soft = [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.6];
    CGFloat ts = _look.textScale;
    NSDictionary *head = @{NSFontAttributeName : [NSFont boldSystemFontOfSize:12 * ts], NSForegroundColorAttributeName : ink};
    NSDictionary *label = @{NSFontAttributeName : [NSFont systemFontOfSize:10 * ts], NSForegroundColorAttributeName : soft};
    NSDictionary *value = @{NSFontAttributeName : [NSFont systemFontOfSize:10.5 * ts], NSForegroundColorAttributeName : ink};
    const CGFloat pad = 8, gap = 8, valueWidth = 250, lineGap = 2;
    CGFloat labelWidth = 0;
    for (const ADIFInfoRow &r : _info)
        if (!r.heading) labelWidth = std::max(labelWidth, ceil([ADIFString(r.label) sizeWithAttributes:label].width));
    std::vector<NSSize> sizes;
    CGFloat width = 0, height = 0;
    for (const ADIFInfoRow &r : _info) {
        NSString *text = ADIFString(r.heading ? r.label : r.value);
        CGFloat room = r.heading ? labelWidth + gap + valueWidth : valueWidth;
        NSRect b = [text boundingRectWithSize:NSMakeSize(room, 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:r.heading ? head : value];
        NSSize s = NSMakeSize(ceil(b.size.width) + (r.heading ? 0 : labelWidth + gap), ceil(b.size.height));
        sizes.push_back(s);
        width = std::max(width, s.width), height += s.height + lineGap;
    }
    NSRect bounds = self.bounds;
    CGFloat boxH = std::min(height - lineGap + 2 * pad, NSHeight(bounds) - 16);
    CGFloat above = [self creditLine].length ? 22 : 8;  // over the credit line, when there is one
    // and over a legend at the bottom right or across the bottom
    if (!NSIsEmptyRect(_legendFrame) && NSMinY(_legendFrame) < NSMidY(bounds) && (_look.legendWide || NSMaxX(_legendFrame) > NSMidX(bounds)))
        above = NSMaxY(_legendFrame) + 8 - NSMinY(bounds);
    boxH = std::min(boxH, NSHeight(bounds) - above - 8);
    NSRect box = NSMakeRect(NSMaxX(bounds) - 8 - (width + 2 * pad), NSMinY(bounds) + above, width + 2 * pad, boxH);
    _infoFrame = box;
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:box xRadius:6 yRadius:6];
    [[NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.78] setFill];
    [bg fill];
    bg.lineWidth = 0.8;
    [[NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.25] setStroke];
    [bg stroke];
    CGFloat x = NSMinX(box) + pad, y = NSMaxY(box) - pad;
    for (size_t i = 0; i < _info.size(); ++i) {
        const ADIFInfoRow &r = _info[i];
        CGFloat h = sizes[i].height;
        if (y - h < NSMinY(box) + pad - 1) {
            [@"…" drawAtPoint:NSMakePoint(x, NSMinY(box) + pad - 2) withAttributes:value];
            break;
        }
        if (r.heading) {
            [ADIFString(r.label) drawInRect:NSMakeRect(x, y - h, labelWidth + gap + valueWidth, h) withAttributes:head];
        } else {
            NSString *l = ADIFString(r.label);
            [l drawAtPoint:NSMakePoint(x + labelWidth - [l sizeWithAttributes:label].width, y - [l sizeWithAttributes:label].height - 1)
                withAttributes:label];
            [ADIFString(r.value) drawInRect:NSMakeRect(x + labelWidth + gap, y - h, valueWidth, h) withAttributes:value];
        }
        y -= h + lineGap;
    }
}

- (const std::vector<ADIFMapSpot> &)spots {
    return _spots;
}

- (const adif::WorkedIndex &)worked {
    return _worked;
}

- (ADIFMapHit)selectedHit {
    return _selected;
}

// What a new choice marks: the selection's layer; the live layer when a spot was or is chosen (its label); the sky and the legend
// when the sun is drawn for the selected QSO's time.
- (void)chose:(const ADIFMapHit &)h {
    uint32_t changes = mapview::kChangeSelection;
    if (h.kind == ADIFMapHit::Spot || _selected.kind == ADIFMapHit::Spot) changes |= mapview::kChangeChosenSpot;
    if ((_look.dayNight || _look.greyLine) && _look.sunTime == 1) changes |= mapview::kChangeSunAt;
    _selected = h;
    [self markChanges:changes];
}

- (void)selectHit:(const ADIFMapHit &)h {
    [self chose:h];
    if (self.onSelect) self.onSelect(h);
}

- (BOOL)hasFound { return !_foundGrid.empty() || _foundPlace; }

- (void)setFoundGrid:(const std::string &)grid lines:(NSArray<NSString *> *)lines {
    _foundGrid = grid, _foundPlace = NO, _foundLabel = grid, _foundLines = lines;
    [self markChanges:mapview::kChangeSelection];
}

- (void)setFoundLon:(double)lon lat:(double)lat label:(const std::string &)label lines:(NSArray<NSString *> *)lines {
    _foundGrid.clear(), _foundPlace = YES, _foundLon = lon, _foundLat = lat, _foundLabel = label, _foundLines = lines;
    [self markChanges:mapview::kChangeSelection];
}

- (void)clearFound {
    if (!self.hasFound) return;
    _foundGrid.clear(), _foundLabel.clear(), _foundLines = nil, _foundPlace = NO;
    [self markChanges:mapview::kChangeSelection];
}

- (void)showPlaceWest:(double)w south:(double)s east:(double)e north:(double)n {
    if ([self globe]) _pr = adif::Projector(adif::Projection::Globe, (s + n) / 2, (w + e) / 2);
    else _pr = _base;
    double west = 1e9, east = -1e9, south = 1e9, north = -1e9;
    for (int i = 0; i <= 4; ++i)
        for (int j = 0; j <= 4; ++j) {
            double x, y;
            if (!_pr.forward(w + (e - w) * i / 4, s + (n - s) * j / 4, &x, &y)) continue;
            west = std::min(west, x), east = std::max(east, x), south = std::min(south, y), north = std::max(north, y);
        }
    if (west > east) return;
    [self fitPlaneWest:west south:south east:east north:north minSpan:0.06];
}

// The view as it is (the middle of what is clear, and the zoom), and back to it: a Home view.
- (BOOL)viewLon:(double *)lon lat:(double *)lat zoom:(double *)zoom {
    NSRect clear = [self clearRect];
    if (![self lonLatAt:NSMakePoint(NSMidX(clear), NSMidY(clear)) lon:lon lat:lat] || !std::isfinite(*lon) || !std::isfinite(*lat)) return NO;
    *zoom = _zoom;
    return YES;
}

- (void)showLon:(double)lon lat:(double)lat zoom:(double)zoom {
    _zoom = std::clamp(std::isfinite(zoom) ? zoom : 1.0, [self minZoom], kMaxZoom);  // a Home view saved on the globe, on a flat map
    [self centerOnLon:lon lat:lat];
}

- (void)centerOnLon:(double)lon lat:(double)lat {
    if (!std::isfinite(lon) || !std::isfinite(lat)) return;
    if ([self globe]) {
        _pr = adif::Projector(adif::Projection::Globe, lat, lon);
        return [self viewChanged];
    }
    double x, y;
    if (!_pr.forward(lon, lat, &x, &y)) return;
    NSRect b = self.bounds, clear = [self clearRect];
    double ppu = [self ppu];
    bool sized = ppu > 0 && std::isfinite(ppu);  // no room yet (a frame just made): the middle of the view, its controls aside
    _cx = x - (sized ? (NSMidX(clear) - NSMidX(b)) / ppu : 0), _cy = y - (sized ? (NSMidY(clear) - NSMidY(b)) / ppu : 0);
    [self viewChanged];
}

- (std::pair<size_t, size_t>)workedCount:(int)layer {
    return [self workedCount:layer accepting:7];
}

- (std::pair<size_t, size_t>)workedCount:(int)layer accepting:(int)accept {
    size_t worked = 0, confirmed = 0;
    auto anyConfirmed = [&](const std::vector<size_t> &qsos) {
        return std::any_of(qsos.begin(), qsos.end(), [&](size_t i) {
            if (i >= _data.qsos.size()) return false;
            const adif::MapQso &q = _data.qsos[i];
            return ((accept & 1) && q.byCard) || ((accept & 2) && q.byLotw) || ((accept & 4) && q.byEqsl);
        });
    };
    if (layer == kLayerPota) {
        for (const auto &[ref, w] : _potaWork) {
            ++worked;
            confirmed += anyConfirmed(w.hunted) || anyConfirmed(w.activated);
        }
    } else if (layer == kLayerIota) {
        for (const auto &[ref, qsos] : _iotaQsos) ++worked, confirmed += anyConfirmed(qsos);
    } else if (layer >= 0 && layer < kLayerCount) {
        for (const auto &[name, qsos] : _areaQsos[(size_t)layer]) ++worked, confirmed += anyConfirmed(qsos);
    }
    return {worked, confirmed};
}

// The window sets these whenever the log or a filter is read again, changed or not: a value that didn't change marks nothing.
- (void)setParkPlaces:(const adif::ParkPlaces &)places named:(const std::string &)name {
    if (places.locations == _parkPlaces.locations && places.counties == _parkPlaces.counties && name == _parkPlacesName) return;
    _parkPlaces = places, _parkPlacesName = name;
    _parksPlacedFor = {};
    [self markChanges:mapview::kChangeParks];
}

namespace {
// Every field of the Filters (adif_world.h's MapFilter), for a filter set again unchanged.
auto filterFields(const adif::MapFilter &f) {
    return std::tie(f.band, f.mode, f.from, f.to, f.confirmed, f.records, f.problemGroups, f.withinKm, f.homeLat, f.homeLon, f.continents, f.dxcc,
                    f.cq, f.itu, f.states, f.counties, f.regions, f.potaLocations);
}
static_assert(sizeof(adif::MapFilter) == sizeof(std::string) * 4 + sizeof(int) * 2 + sizeof(std::set<int>) * 4 + sizeof(double) * 3 +
                                              sizeof(std::set<std::string>) * 5,
              "a field added to MapFilter: add it to filterFields");
}  // namespace

- (void)setParkFilter:(const adif::MapFilter &)filter on:(BOOL)on {
    if (filterFields(filter) == filterFields(_parkFilter) && on == _filterParks) return;
    _parkFilter = filter, _filterParks = on;
    _parksPlacedFor = {};
    [self markChanges:mapview::kChangeParks];
}

- (std::vector<size_t>)areaQsos:(int)layer name:(const std::string &)name {
    if (layer < 0 || layer >= kLayerCount) return {};
    auto it = _areaQsos[(size_t)layer].find(name);
    return it == _areaQsos[(size_t)layer].end() ? std::vector<size_t>() : it->second;
}

- (std::vector<size_t>)iotaQsos:(const std::string &)ref {
    auto it = _iotaQsos.find(ref);
    return it == _iotaQsos.end() ? std::vector<size_t>() : it->second;
}

- (ADIFParkWork)parkWork:(const std::string &)ref {
    // The log's references as written, matched through the list (an old K- reference is the US- park).
    ADIFParkWork out;
    const adif::PotaParks &list = ADIFPotaParks();
    for (const auto &[key, work] : _potaWork) {
        const adif::PotaPark *p = list.find(key);
        if (key != ref && (!p || p->ref != ref)) continue;
        out.hunted.insert(out.hunted.end(), work.hunted.begin(), work.hunted.end());
        out.activated.insert(out.activated.end(), work.activated.begin(), work.activated.end());
    }
    return out;
}

// Where the clicked thing is (a contact, square, park or DXCC entity) and what to call it;
// with nothing clicked, the middle of the map.
- (void)selectedPlace:(double *)lat lon:(double *)lon name:(std::string *)name {
    const ADIFMapHit &h = _selected;
    double la = 0, lo = 0;
    *name = "";
    if (h.kind == ADIFMapHit::Contact && h.index < _contacts.size()) {
        la = _contacts[h.index].lat, lo = _contacts[h.index].lon;
        if (!_contacts[h.index].qsos.empty() && _contacts[h.index].qsos[0] < _data.qsos.size()) *name = _data.qsos[_contacts[h.index].qsos[0]].call;
    } else if (h.kind == ADIFMapHit::Dxcc && h.index < _entities.size()) {
        la = _entities[h.index].lat, lo = _entities[h.index].lon, *name = _entities[h.index].name;
    } else if (h.kind == ADIFMapHit::Park && h.index < _data.parks.size() && adif::gridToLatLon(_data.parks[h.index].grid, &la, &lo)) {
        *name = _data.parks[h.index].program + " " + _data.parks[h.index].reference;
    } else if (h.kind == ADIFMapHit::Pota && h.index < ADIFPotaParks().size()) {
        const adif::PotaPark &p = ADIFPotaParks().parks()[h.index];
        la = p.lat, lo = p.lon, *name = p.ref + " " + p.name;
    } else if (h.kind == ADIFMapHit::Iota && h.index < ADIFIotaGroups().size()) {
        const adif::IotaGroup &g = ADIFIotaGroups()[h.index];
        la = (g.south + g.north) / 2, lo = (g.west + g.east) / 2;
        if (lo > 180) lo -= 360;
        *name = g.ref + " " + g.name;
    } else if (h.kind == ADIFMapHit::InHand && _inHand) {
        la = _inHand.place.lat, lo = _inHand.place.lon, *name = _inHand.call;
    } else if (!h.square.empty() && adif::gridToLatLon(h.square, &la, &lo)) {
        *name = h.square;
    } else {
        NSRect b = self.bounds;
        [self lonLatAt:NSMakePoint(NSMidX(b), NSMidY(b)) lon:&lo lat:&la];
    }
    *lat = la, *lon = lo;
}

- (void)setShowContacts:(BOOL)on {
    if (on == _showContacts) return;
    _showContacts = on;
    [self markChanges:mapview::kChangeParks];
}

// Only the layers that draw from the fields that changed (MapLayerTable.h's lookChanges); the Night filters with the palette.
- (void)setLook:(ADIFMapLook)look {
    mapview::PictureLayers changed = mapview::lookChanges(_look, look);
    if (changed & mapview::kTurnedLayers) ++_turnGeneration;
    bool night = mapview::paletteAt(_look.palette).night != mapview::paletteAt(look.palette).night;
    _look = look;
    if (look.terrain <= 0) [self letGoOfRelief];
    if (night) [self updateNightFilters];
    [self markLayers:changed];
}

- (void)setHiddenPrograms:(std::set<std::string>)hidden {
    if (hidden == _hiddenPrograms) return;
    _hiddenPrograms = hidden;
    [self markChanges:mapview::kChangeParks];
}

- (void)setScaleInMiles:(BOOL)miles {
    if (miles == _scaleInMiles) return;
    _scaleInMiles = miles;
    [self markChanges:mapview::kChangeChrome];  // the scale bar; the chosen path's distance
}

- (void)setBeaconBand:(int)band {
    if (band == _beaconBand) return;
    _beaconBand = band;
    [self markChanges:mapview::kChangeBeacons];
}

- (void)setLegendSpotBands:(std::vector<std::string>)bands {
    if (bands == _legendSpotBands) return;
    _legendSpotBands = bands;
    [self markChanges:mapview::kChangeChrome];
}

- (void)setNewQsoOpen:(BOOL)open {
    if (open == _newQsoOpen) return;
    _newQsoOpen = open;
    if (_look[kLayerInHand].show) [self markChanges:mapview::kChangeChrome];  // the legend's section
}

- (void)setInfoHidden:(BOOL)hidden {
    if (hidden == _infoHidden) return;
    _infoHidden = hidden;
    [self markChanges:mapview::kChangeChrome];
}

- (void)setClearInsets:(NSEdgeInsets)insets {
    if (NSEdgeInsetsEqual(insets, _clearInsets)) return;
    _clearInsets = insets;
    [self markChanges:mapview::kChangeChrome];  // the legend keeps clear of the zoom buttons
}

// ── The plane and the view ──

- (double)ppu {  // pixels per plane unit
    double minX, minY, maxX, maxY;
    _pr.bounds(&minX, &minY, &maxX, &maxY);
    NSRect b = self.bounds;
    return std::min(b.size.width / (maxX - minX), b.size.height / (maxY - minY)) * _zoom;
}

- (BOOL)globe {
    return _pr.kind() == adif::Projection::Globe;
}

// The zoom the view goes out to: on the globe a quarter (the whole Earth small, with the space round it), the flat maps their whole
// world (1). A fit (fitPlaneWest) keeps 1 on the globe too: what it fits is shown as large as the view lets it.
- (double)minZoom {
    return [self globe] ? 0.25 : 1.0;
}

// The globe turns rather than pans: the place at plane point (x, y) becomes the centre.
- (void)turnTo:(double)x y:(double)y {
    double lon, lat;
    if (!_pr.inverse(x, y, &lon, &lat)) return;
    _pr = adif::Projector(adif::Projection::Globe, lat, lon);
    [self viewChanged];
}

// Turn the globe so its surface moves (dx, dy) plane units: exactly with the pointer at the
// centre, where a unit is a degree of arc. North stays up, so it stops with a pole in the
// middle; near a pole, sideways moves spin the globe about it.
- (void)rotateBy:(double)dx y:(double)dy {
    double lat = std::clamp(_pr.centerLat() - dy, -90.0, 90.0);
    double lon = _pr.centerLon() - dx / std::max(std::cos(_pr.centerLat() * M_PI / 180), 0.2);
    _pr = adif::Projector(adif::Projection::Globe, lat, lon);
    [self viewChanged];
}

// The globe turned so the place under view point `from` comes under `to` (a drag's or a trackpad pan's step: the surface follows the
// pointer), north kept up: the centre (lat, lon) solved for by Newton's method on the projection's forward (adif_projection.cpp),
// from rotateBy:'s turn. Where it can't be (`from` off the disc, or no centre with north up puts the place there, near a pole),
// rotateBy:'s turn, exact at the disc's centre.
- (void)turnFrom:(NSPoint)from to:(NSPoint)to {
    double fx, fy, tx, ty, lon, lat;
    [self viewToPlane:from x:&fx y:&fy];
    [self viewToPlane:to x:&tx y:&ty];
    double radius = 180 / M_PI;  // the disc's, in plane units
    double clat = std::clamp(_pr.centerLat() - (ty - fy), -90.0, 90.0);
    double clon = _pr.centerLon() - (tx - fx) / std::max(std::cos(_pr.centerLat() * M_PI / 180), 0.2);
    bool solved = false;
    if (_pr.inverse(fx, fy, &lon, &lat) && std::hypot(tx, ty) < radius * 0.999) {
        auto at = [&](double a, double o, double *x, double *y) { return adif::Projector(adif::Projection::Globe, a, o).forward(lon, lat, x, y); };
        double a = clat, o = clon;
        for (int i = 0; i < 12 && !solved; ++i) {
            double x, y, xa, ya, xo, yo;
            const double h = 1e-6;
            if (!at(a, o, &x, &y) || !at(a + h, o, &xa, &ya) || !at(a, o + h, &xo, &yo)) break;
            double ex = x - tx, ey = y - ty;
            if (std::hypot(ex, ey) < 1e-9) {
                solved = true;
                break;
            }
            double j11 = (xa - x) / h, j12 = (xo - x) / h, j21 = (ya - y) / h, j22 = (yo - y) / h, det = j11 * j22 - j12 * j21;
            if (!(std::fabs(det) > 1e-12)) break;
            a -= (j22 * ex - j12 * ey) / det, o -= (j11 * ey - j21 * ex) / det;
            if (!(a > -90 && a < 90) || !std::isfinite(o)) break;  // north can't stay up there: the pole is in the way
        }
        if (solved) clat = a, clon = o;
    }
    _pr = adif::Projector(adif::Projection::Globe, clat, clon);
    [self viewChanged];
}

- (BOOL)atHome {
    return std::fabs(_pr.centerLat() - _base.centerLat()) < 1e-9 && std::fabs(_pr.centerLon() - _base.centerLon()) < 1e-9;
}

- (void)clampCenter {
    if ([self globe]) {  // always centred on the globe's centre
        _cx = _cy = 0;
        return;
    }
    double ppu = [self ppu];
    if (ppu <= 0) return;
    double minX, minY, maxX, maxY;
    _pr.bounds(&minX, &minY, &maxX, &maxY);
    double halfW = self.bounds.size.width / 2 / ppu, halfH = self.bounds.size.height / 2 / ppu;
    _cx = halfW >= (maxX - minX) / 2 ? (minX + maxX) / 2 : std::clamp(_cx, minX + halfW, maxX - halfW);
    // A map lower than the view sits at its top (the room left over at the bottom, by the legend).
    _cy = halfH >= (maxY - minY) / 2 ? maxY - halfH : std::clamp(_cy, minY + halfH, maxY - halfH);
}

- (mapview::ViewTransform)viewTransform {
    if (_inFrame) return _frameTransform;
    NSRect b = self.bounds;
    return {NSMidX(b), NSMidY(b), _cx, _cy, [self ppu]};
}

- (NSPoint)planeToView:(double)x y:(double)y {
    return (_inFrame ? _frameTransform : [self viewTransform]).toView(x, y);
}

- (void)viewToPlane:(NSPoint)p x:(double *)x y:(double *)y {
    (_inFrame ? _frameTransform : [self viewTransform]).toPlane(p, x, y);
}

- (mapview::MapCaches &)caches {
    ADIF_ASSERT_MAIN("the Map's kept drawing used (MapCaches.h)");
    if (!_caches) _caches = std::make_shared<mapview::MapCaches>();
    return *_caches;
}

- (void)dropCachesForTests {
    _caches.reset();
}

- (NSString *)cacheSizesForTests {
    mapview::MapCaches &c = [self caches];
    size_t detail = 0;  // a path's points as CoreGraphics keeps them: two doubles each
    for (const mapview::KeptDetailPath &d : c.detail) detail += sizeof d + d.shapes.capacity() * sizeof(size_t) + d.points * 2 * sizeof(double);
    size_t names = c.overlayNames.bucket_count() * sizeof(void *);
    for (const auto &[k, n] : c.overlayNames) names += sizeof k + sizeof n + 2 * sizeof(void *) + 48 + n.text.length * 2;
    auto line = [](const char *name, size_t entries, size_t bytes) {
        return [NSString stringWithFormat:@"%s: %zu, %zu bytes", name, entries, bytes];
    };
    return [@[
        line("land (subunit rings)", c.land.shapes.size(), c.land.bytes()), line("worked areas", c.areas.shapes.size(), c.areas.bytes()),
        line("overlay outlines", c.outlines.shapes.size(), c.outlines.bytes()), line("squares", c.squares.shapes.size(), c.squares.bytes()),
        line("lines (ends and colours; great circles)", c.lines.lines.size(), c.lines.bytes()),
        line("Map Detail paths", c.detail.size(), detail), line("park labels (texts)", c.parkLabels.texts.size(), c.parkLabels.bytes()),
        line("park labels (placed)", c.parkLabels.placed.size(), c.parkLabels.placed.capacity() * sizeof(mapview::PlacedLabel)),
        line("overlay names", c.overlayNames.size(), names),
        line("legend sums (programs)", c.legend.programs.size(), sizeof c.legend + c.legend.programs.size() * 64),
        line("program places", c.programs.places.size(), sizeof c.programs + c.programs.places.capacity() * sizeof(mapview::KeptProgramPlace))
    ] componentsJoinedByString:@"; "];
}

+ (NSString *)layerTableForTests {
    auto hitPlaces = [](const mapview::MapLayerSpec &l) {
        std::string out;
        for (const mapview::HitPart &part : l.hits)
            if (part.method) out += (out.empty() ? "" : ",") + std::to_string(part.place);
        return out.empty() ? std::string("-") : out;
    };
    auto hitsMade = [](const mapview::MapLayerSpec &l) {
        for (const mapview::HitPart &part : l.hits)
            if (part.method && ![ADIFMapView instancesRespondToSelector:part.method]) return 0;
        return 1;
    };
    static const char *const kCards[] = {"areas", "programs", "places"}, *const kBoxes[] = {"worked-all-labels", "all-labels-lines", "all"},
                             *const kKeys[] = {"-", "worked", "dxcc"};
    auto keyOf = [](const adif::settings::Flag *s) { return s ? s->key() : "-"; };
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (const mapview::MapLayerSpec &l : mapview::mapLayers())
        [lines addObject:[NSString stringWithFormat:@"%d\t%@\t%@\t%s\t%s\t%s\t%s\t%s\t%d\t%s\t%d\t%d\t%s\t%d", (int)l.id, l.ident, l.title,
                                                    kCards[(int)l.card], kBoxes[(int)l.boxes], keyOf(l.showSetting),
                                                    keyOf(l.overlaySetting), keyOf(l.labelsSetting), l.title.length && mapview::layerAbout(l).length,
                                                    kKeys[(int)l.key], l.legend.place,
                                                    l.legend.method && [ADIFMapView instancesRespondToSelector:l.legend.method],
                                                    hitPlaces(l).c_str(), hitsMade(l)]];
    return [lines componentsJoinedByString:@"\n"];
}

// A point on the map in view coordinates; far outside the view when it has no place.
- (NSPoint)viewPointForLon:(double)lon lat:(double)lat {
    double x, y;
    if (!_pr.forward(lon, lat, &x, &y)) return NSMakePoint(-1e6, -1e6);
    return [self planeToView:x y:y];
}

- (BOOL)lonLatAt:(NSPoint)p lon:(double *)lon lat:(double *)lat {
    double x, y;
    [self viewToPlane:p x:&x y:&y];
    return _pr.inverse(x, y, lon, lat);
}

// A run of (lon, lat) points as a path in view coordinates: on the globe, cut where it goes
// behind (a closed shape follows the rim there); on a flat map, cut where it crosses the
// 180th meridian when it `wraps` (paths and rings do, the grid doesn't).
- (NSBezierPath *)viewPath:(const std::vector<std::pair<double, double>> &)pts close:(BOOL)close wraps:(BOOL)wraps {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [self appendPieces:adif::projectShape(_pr, pts, close, wraps) to:path transform:[self viewTransform]];
    return path;
}

- (void)appendPieces:(const std::vector<adif::ShapePiece> &)pieces to:(NSBezierPath *)path transform:(const mapview::ViewTransform &)xf {
    if (_drawingTurn) {  // a tile of the globe's turn's pictures: only what reaches it, and a margin past the strokes (cutPieces)
        NSRect r = NSInsetRect([self partsArea], -4, -4);
        std::vector<adif::ShapePiece> inView;
        inView.reserve(pieces.size());
        for (const adif::ShapePiece &piece : pieces) {
            adif::ShapePiece v;
            v.closed = piece.closed;
            v.pts.reserve(piece.pts.size());
            for (const auto &[x, y] : piece.pts) {
                NSPoint p = xf.toView(x, y);
                v.pts.emplace_back(p.x, p.y);
            }
            inView.push_back(std::move(v));
        }
        for (const adif::ShapePiece &piece : mapview::cutPieces(inView, NSMinX(r), NSMinY(r), NSMaxX(r), NSMaxY(r))) {
            for (size_t k = 0; k < piece.pts.size(); ++k)
                if (k == 0) [path moveToPoint:NSMakePoint(piece.pts[k].first, piece.pts[k].second)];
                else [path lineToPoint:NSMakePoint(piece.pts[k].first, piece.pts[k].second)];
            if (piece.closed) [path closePath];
        }
        return;
    }
    for (const adif::ShapePiece &piece : pieces) {
        for (size_t k = 0; k < piece.pts.size(); ++k) {
            NSPoint v = xf.toView(piece.pts[k].first, piece.pts[k].second);
            if (k == 0) [path moveToPoint:v];
            else [path lineToPoint:v];
        }
        if (piece.closed) [path closePath];
    }
}

// A 4-character square's outline, its edges curved as the projection bends them.
- (NSBezierPath *)squarePath:(const std::string &)grid {
    std::vector<std::pair<double, double>> pts;
    if (![self squareOutline:grid points:&pts]) return nil;
    return [self viewPath:pts close:YES wraps:NO];
}

// A 4-character square's outline as (lon, lat) points, in steps where the projection curves its edges; NO when it isn't a square.
- (BOOL)squareOutline:(const std::string &)grid points:(std::vector<std::pair<double, double>> *)pts {
    double w, s, e, n;
    if (!adif::squareBounds(grid, &w, &s, &e, &n)) return NO;
    int steps = _pr.kind() == adif::Projection::Equirectangular ? 1 : 4;
    for (int i = 0; i < steps; ++i) pts->emplace_back(w + (e - w) * i / steps, s);
    for (int i = 0; i < steps; ++i) pts->emplace_back(e, s + (n - s) * i / steps);
    for (int i = 0; i < steps; ++i) pts->emplace_back(e - (e - w) * i / steps, n);
    for (int i = 0; i < steps; ++i) pts->emplace_back(w, n - (n - s) * i / steps);
    return YES;
}

// Any 2 to 8 character locator's box, its edges curved as the projection bends them.
- (NSBezierPath *)gridPath:(const std::string &)grid {
    double w, s, e, n;
    if (!adif::gridBounds(grid, &w, &s, &e, &n)) return nil;
    int steps = _pr.kind() == adif::Projection::Equirectangular ? 1 : 4;
    std::vector<std::pair<double, double>> pts;
    for (int i = 0; i < steps; ++i) pts.emplace_back(w + (e - w) * i / steps, s);
    for (int i = 0; i < steps; ++i) pts.emplace_back(e, s + (n - s) * i / steps);
    for (int i = 0; i < steps; ++i) pts.emplace_back(e - (e - w) * i / steps, n);
    for (int i = 0; i < steps; ++i) pts.emplace_back(w, n - (n - s) * i / steps);
    return [self viewPath:pts close:YES wraps:NO];
}

// One box of an IOTA group (adif::iotaBoxes), its edges curved as the projection bends them.
- (NSBezierPath *)iotaBoxPath:(const std::array<double, 4> &)box {
    bool straight = _pr.kind() == adif::Projection::Equirectangular || _pr.kind() == adif::Projection::Mercator;
    double w = box[0], s = box[1], e = box[2], n = box[3];
    int sx = straight ? 1 : std::max(1, (int)std::ceil((e - w) / 2)), sy = straight ? 1 : std::max(1, (int)std::ceil((n - s) / 2));
    std::vector<std::pair<double, double>> pts;
    for (int i = 0; i < sx; ++i) pts.emplace_back(w + (e - w) * i / sx, s);
    for (int i = 0; i < sy; ++i) pts.emplace_back(e, s + (n - s) * i / sy);
    for (int i = 0; i < sx; ++i) pts.emplace_back(e - (e - w) * i / sx, n);
    for (int i = 0; i < sy; ++i) pts.emplace_back(w, n - (n - s) * i / sy);
    return [self viewPath:pts close:YES wraps:NO];
}

// The longitudes and latitudes in view (sampled; the whole world when it all shows).
- (void)visibleWest:(double *)west south:(double *)south east:(double *)east north:(double *)north {
    [self visibleWest:west south:south east:east north:north in:self.bounds];
}

// The same for an area of the view's coordinates (the ground's, with its margin).
- (void)visibleWest:(double *)west south:(double *)south east:(double *)east north:(double *)north in:(NSRect)b {
    *west = 180, *east = -180, *south = 90, *north = -90;
    int hits = 0;
    for (int i = 0; i <= 8; ++i)
        for (int j = 0; j <= 8; ++j) {
            double lon, lat;
            if (![self lonLatAt:NSMakePoint(NSMinX(b) + b.size.width * i / 8, NSMinY(b) + b.size.height * j / 8) lon:&lon lat:&lat]) continue;
            ++hits;
            *west = std::min(*west, lon), *east = std::max(*east, lon), *south = std::min(*south, lat), *north = std::max(*north, lat);
        }
    for (double pole : {90.0, -90.0}) {  // a pole in view: every longitude, up to the pole
        NSPoint at = [self viewPointForLon:0 lat:pole];
        if (!NSPointInRect(at, b)) continue;
        *west = -180, *east = 180;
        if (pole > 0) *north = 90;
        else *south = -90;
    }
    if (hits < 81 || [self globe] || *east - *west > 300) {  // edges show, or the view wraps
        if (_zoom < 2 || hits < 81) *west = -180, *east = 180, *south = -90, *north = 90;
    }
    *west = std::max(-180.0, *west - 2), *east = std::min(180.0, *east + 2);
    *south = std::max(-90.0, *south - 1), *north = std::min(90.0, *north + 1);
}

// Pixels across a span of longitude at a place, for sizing labels and the square grid.
- (double)pixelsForLon:(double)lon lat:(double)lat span:(double)span {
    NSPoint a = [self viewPointForLon:lon - span / 2 lat:lat], b = [self viewPointForLon:lon + span / 2 lat:lat];
    if (a.x < -1e5 || b.x < -1e5) return 0;
    return std::hypot(b.x - a.x, b.y - a.y);
}

- (void)viewChanged {
    MAP_INTERVAL("viewChanged");
    [self clampCenter];
    if (_gestureStep) {
        [self moveGesturePicture];  // a gesture's step: the picture moved; the map is drawn when the gesture ends
    } else {
        [self endGesture];  // a single step (a command, a click, a key pressed once) doesn't wait for a gesture under way
        [self markChanges:mapview::kChangeView];
    }
    if (self.onViewChanged) self.onViewChanged();
}

- (void)zoomBy:(double)factor at:(NSPoint)p {
    double x, y;
    [self viewToPlane:p x:&x y:&y];
    double z = std::clamp(_zoom * factor, [self minZoom], std::max([self maxZoomHere], _zoom));
    if (z == _zoom) return;
    if ([self globe]) {  // turn toward the pointer so the place under it stays about there
        double f = z / _zoom;
        _zoom = z;
        [self turnTo:x * (1 - 1 / f) y:y * (1 - 1 / f)];
        return;
    }
    _zoom = z;
    double ppu = [self ppu];  // keep the point under the pointer where it was
    _cx = x - (p.x - NSMidX(self.bounds)) / ppu;
    _cy = y - (p.y - NSMidY(self.bounds)) / ppu;
    [self viewChanged];
}

- (void)zoomBy:(double)factor {
    NSRect clear = [self clearRect];
    [self zoomBy:factor at:NSMakePoint(NSMidX(clear), NSMidY(clear))];
}

// What the window's floating controls leave clear of the view (all of it, when they leave too
// little): fitting fits inside it, and the zoom buttons zoom about its middle. On the globe,
// always turned to face the view's middle, as much each side of that as the narrower side has.
- (NSRect)clearRect {
    NSRect b = self.bounds;
    NSRect clear = NSMakeRect(NSMinX(b) + _clearInsets.left, NSMinY(b) + _clearInsets.bottom, NSWidth(b) - _clearInsets.left - _clearInsets.right,
                              NSHeight(b) - _clearInsets.top - _clearInsets.bottom);
    if ([self globe]) {
        CGFloat halfW = std::min(NSMidX(b) - NSMinX(clear), NSMaxX(clear) - NSMidX(b));
        CGFloat halfH = std::min(NSMidY(b) - NSMinY(clear), NSMaxY(clear) - NSMidY(b));
        clear = NSMakeRect(NSMidX(b) - halfW, NSMidY(b) - halfH, 2 * halfW, 2 * halfH);
    }
    return NSWidth(clear) < NSWidth(b) / 2 || NSHeight(clear) < NSHeight(b) / 2 ? b : clear;
}

- (void)showWorld {
    _pr = _base;  // the globe back on home
    double minX, minY, maxX, maxY;
    _pr.bounds(&minX, &minY, &maxX, &maxY);
    _zoom = 1, _cx = (minX + maxX) / 2, _cy = (minY + maxY) / 2;
    [self viewChanged];
}

// Zoom to a box of longitudes and latitudes (a continent): the flat maps fit it, the globe
// turns to face its middle (a pole, for a box that reaches one) and fits it.
- (void)showWest:(double)w south:(double)s east:(double)e north:(double)n {
    if ([self globe]) {
        double clat = s <= -89.9 ? -90 : n >= 89.9 ? 90 : (s + n) / 2;
        _pr = adif::Projector(adif::Projection::Globe, clat, (w + e) / 2);
    } else {
        _pr = _base;
    }
    double west = 1e9, east = -1e9, south = 1e9, north = -1e9;
    for (int i = 0; i <= 24; ++i)
        for (int j = 0; j <= 12; ++j) {
            double x, y;
            if (!_pr.forward(w + (e - w) * i / 24, s + (n - s) * j / 12, &x, &y)) continue;
            west = std::min(west, x), east = std::max(east, x), south = std::min(south, y), north = std::max(north, y);
        }
    if (west > east) return [self showWorld];
    [self fitPlaneWest:west south:south east:east north:north];
}

// The spots shown, and your station: zoomed to them (the log, without spots).
- (void)fitSpots {
    if (_spots.empty()) return [self fitLog];
    _pr = _base;
    double west = 1e9, east = -1e9, south = 1e9, north = -1e9;
    auto add = [&](double lon, double lat) {
        double x, y;
        if (!_pr.forward(lon, lat, &x, &y)) return;
        west = std::min(west, x), east = std::max(east, x), south = std::min(south, y), north = std::max(north, y);
    };
    for (const ADIFMapSpot &s : _spots) add(s.lon, s.lat);
    if (_hasHome) add(_homeLon, _homeLat);
    if (west > east) return [self showWorld];
    [self fitPlaneWest:west south:south east:east north:north];
}

// Your station in the middle, at the zoom the map has (the globe turned back to face it).
- (void)goHome {
    if ([self globe]) {
        _pr = _base;
        return [self viewChanged];
    }
    if (_hasHome) [self centerOnLon:_homeLon lat:_homeLat];
}

- (void)fitLog {
    _pr = _base;
    double west = 1e9, east = -1e9, south = 1e9, north = -1e9;
    auto add = [&](double lon, double lat) {
        double x, y;
        if (!_pr.forward(lon, lat, &x, &y)) return;
        west = std::min(west, x), east = std::max(east, x), south = std::min(south, y), north = std::max(north, y);
    };
    if (_look[kLayerSquares].show)
        for (const adif::MapSquare &sq : _data.squares) {
            double w, s, e, n;
            if (adif::squareBounds(sq.grid, &w, &s, &e, &n)) add(w, s), add(e, n), add(w, n), add(e, s);
        }
    if (_look[kLayerCountries].show)
        for (const ADIFMapEntity &e : _entities) add(e.lon, e.lat);
    if (_showContacts)
        for (const ADIFMapContact &c : _contacts) add(c.lon, c.lat);
    for (const std::string &g : _data.mine) {
        double lat, lon;
        if (adif::gridToLatLon(g, &lat, &lon)) add(lon, lat);
    }
    if (west > east) return [self showWorld];
    [self fitPlaneWest:west south:south east:east north:north];
}

// Fit the view to a part of the plane; on the globe, centred where it is turned to. A region
// shows at least 8 by 4 degrees; a place (minSpan) less.
- (void)fitPlaneWest:(double)west south:(double)south east:(double)east north:(double)north {
    [self fitPlaneWest:west south:south east:east north:north minSpan:0];
}

- (void)fitPlaneWest:(double)west south:(double)south east:(double)east north:(double)north minSpan:(double)minSpan {
    if ([self globe]) {  // the span is twice the farthest point in front
        double r = std::max({std::fabs(west), std::fabs(east), std::fabs(south), std::fabs(north)});
        west = -r, east = r, south = -r, north = r;
    }
    double spanX = std::max(minSpan > 0 ? minSpan : 8.0, (east - west) * 1.15), spanY = std::max(minSpan > 0 ? minSpan : 4.0, (north - south) * 1.15);
    double minX, minY, maxX, maxY;
    _pr.bounds(&minX, &minY, &maxX, &maxY);
    NSRect b = self.bounds, clear = [self clearRect];
    double base = std::min(b.size.width / (maxX - minX), b.size.height / (maxY - minY));
    double most = minSpan > 0 ? [self maxZoomHere] : kMaxZoom;  // a region: not into Map Detail; a place: where it is downloaded
    _zoom = std::clamp(std::min(NSWidth(clear) / spanX, NSHeight(clear) / spanY) / base, 1.0, most);
    double ppu = [self ppu];
    _cx = (west + east) / 2 - (NSMidX(clear) - NSMidX(b)) / ppu, _cy = (south + north) / 2 - (NSMidY(clear) - NSMidY(b)) / ppu;
    [self viewChanged];
}

// ── Colours of things ──

// By band: PSKReporter's colours, or on the colour-blind safe palette its own set, given to
// the log's most used bands.
- (NSColor *)bandColor:(const std::string &)band {
    const MapPalette &p = paletteAt(_look.palette);
    if (!p.safeBands) return rgb(adif::pskReporterBandColour(band));
    static std::map<std::string, size_t> countedFor;
    static std::map<std::string, unsigned> colours;
    if (countedFor != _qsosPerBand) countedFor = _qsosPerBand, colours = adif::colourBlindBandColours(_qsosPerBand);
    for (const auto &kv : colours)
        if (adif::equalsNoCase(kv.first, band)) return rgb(kv.second);
    return rgb(adif::kUnknownBandColour);
}

- (void)setQsosPerBand:(std::map<std::string, size_t>)counts {
    if (counts == _qsosPerBand) return;  // set at every refresh of the log, changed or not
    _qsosPerBand = counts;
    ++_qsosPerBandGeneration;
    [self markChanges:mapview::kChangeLog];  // the colour-blind safe palette's band colours
}

- (NSColor *)colorFor:(const ADIFMapAgg &)a entity:(BOOL)entity {
    const MapPalette &p = paletteAt(_look.palette);
    switch (_look.colorBy) {
        case 1: return [self bandColor:a.band];
        case 2: return rgb(p.qualitative[(size_t)std::clamp(a.mode, 0, 2) % p.qualitative.size()]);
        case 3: return ramp(countBucket(a.count) / 4.0, p);
        case 4: return ramp(_maxYear > _minYear && a.year ? (double)(a.year - _minYear) / (_maxYear - _minYear) : 1.0, p);
        default: return rgb(entity ? (a.confirmed ? p.dxccConfirmed : p.dxccWorked) : (a.confirmed ? p.confirmed : p.worked));
    }
}

- (NSColor *)spotColor:(const ADIFMapSpot &)s {
    const MapPalette &p = paletteAt(_look.palette);
    NSColor *none = rgb(adif::kUnknownBandColour);  // not known, or not worked
    switch (_look.colorBy) {
        case 1: return [self bandColor:s.spot.band];
        case 2: return s.spot.mode.empty() ? none : rgb(p.qualitative[(size_t)adif::modeGroup(s.spot.mode) % p.qualitative.size()]);
        case 3: return s.status.callQsos ? ramp(countBucket(s.status.callQsos) / 4.0, p) : none;
        case 4:
            if (!s.status.callFirstYear) return none;
            return ramp(_maxYear > _minYear ? std::clamp((double)(s.status.callFirstYear - _minYear) / (_maxYear - _minYear), 0.0, 1.0) : 1.0, p);
        default:
            if (potaSpot(s.spot)) return rgb(s.status.newPark ? p.potaNew : p.potaHunted);  // by its park; its DXCC in its rings' shape
            switch (s.status.need) {
                case adif::SpotNeed::NewDxcc: return rgb(p.needDxcc);
                case adif::SpotNeed::NewBand:
                case adif::SpotNeed::NewMode: return rgb(p.needBand);
                case adif::SpotNeed::Worked: return rgb(p.worked);
                case adif::SpotNeed::Confirmed: return rgb(p.confirmed);
                default: return none;
            }
    }
}

- (NSColor *)programColor:(const std::string &)program {
    const MapPalette &p = paletteAt(_look.palette);
    size_t i = kProgramCount;
    for (size_t k = 0; k < kProgramCount; ++k)
        if (program == kPrograms[k].key) i = k;
    if (i == kProgramCount) {  // a program the map doesn't list: a stable colour from its name
        size_t h = 0;
        for (char c : program) h = h * 31 + (unsigned char)c;
        i = h;
    }
    return rgb(p.qualitative[i % p.qualitative.size()]);
}

// A marker centred on p: kind 0 dot, 1 triangle, 2 diamond, 3 star, 4 pin (its point at p),
// 5 crosshair; Style's shape overrides 0-2.
- (NSBezierPath *)marker:(int)kind at:(NSPoint)p size:(double)r {
    if (kind < 3 && _look.shape == 1) kind = 0;
    if (kind < 3 && _look.shape == 2) return [NSBezierPath bezierPathWithRect:NSMakeRect(p.x - r * 0.85, p.y - r * 0.85, r * 1.7, r * 1.7)];
    NSBezierPath *m = [NSBezierPath bezierPath];
    switch (kind) {
        case 4: {  // a head of radius r, 2.2 r above the point, the sides tangent to it
            NSPoint head = NSMakePoint(p.x, p.y + 2.2 * r);
            double t = std::acos(1 / 2.2) * 180 / M_PI;  // the tangent points, from straight down
            [m moveToPoint:p];
            [m appendBezierPathWithArcWithCenter:head radius:r startAngle:-90 + t endAngle:270 - t clockwise:NO];
            [m closePath];
            [m appendBezierPathWithOvalInRect:NSMakeRect(head.x - r * 0.38, head.y - r * 0.38, r * 0.76, r * 0.76)];
            m.windingRule = NSWindingRuleEvenOdd;  // the head's hole
            return m;
        }
        case 5:
            [m appendBezierPathWithOvalInRect:NSMakeRect(p.x - r, p.y - r, 2 * r, 2 * r)];
            [m moveToPoint:NSMakePoint(p.x - r * 1.6, p.y)];
            [m lineToPoint:NSMakePoint(p.x + r * 1.6, p.y)];
            [m moveToPoint:NSMakePoint(p.x, p.y - r * 1.6)];
            [m lineToPoint:NSMakePoint(p.x, p.y + r * 1.6)];
            return m;
        case 1:
            [m moveToPoint:NSMakePoint(p.x, p.y + r * 1.15)];
            [m lineToPoint:NSMakePoint(p.x - r, p.y - r * 0.75)];
            [m lineToPoint:NSMakePoint(p.x + r, p.y - r * 0.75)];
            break;
        case 2:
            [m moveToPoint:NSMakePoint(p.x, p.y + r)];
            [m lineToPoint:NSMakePoint(p.x - r * 0.9, p.y)];
            [m lineToPoint:NSMakePoint(p.x, p.y - r)];
            [m lineToPoint:NSMakePoint(p.x + r * 0.9, p.y)];
            break;
        case 3:
            for (int k = 0; k < 10; ++k) {
                double a = M_PI / 2 + k * M_PI / 5, rad = k % 2 ? r * 0.4 : r;
                NSPoint q = NSMakePoint(p.x + rad * std::cos(a), p.y + rad * std::sin(a));
                if (k == 0) [m moveToPoint:q];
                else [m lineToPoint:q];
            }
            break;
        default: return [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(p.x - r, p.y - r, 2 * r, 2 * r)];
    }
    [m closePath];
    return m;
}

- (double)dotRadius:(size_t)qsos {
    return std::min(8.0, 3.0 + std::log2((double)qsos + 1)) * _look.marker;
}

// An overlay area's outline as lines: each ring closed, its edges followed in steps of a
// degree or so (zone lines run along parallels and meridians), but not along the 180th
// meridian, where a shape is cut that goes on beyond, nor along 85 degrees north or south,
// the edge of the web map the zone files were drawn for (no zone line runs there).
- (NSBezierPath *)outlineOf:(const adif::OverlayArea &)a {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [self appendPieces:[self outlineShape:a].pieces to:path transform:[self viewTransform]];
    return path;
}

// An overlay area's outline on the plane, kept for the projection by the area's address (the overlays' areas are read once and
// kept while the plugin runs: overlay() and adif::areaIndex()).
- (const mapview::PlaneShape &)outlineShape:(const adif::OverlayArea &)a {
    mapview::KeptOnPlane<uint64_t> &kept = [self caches].outlines;
    kept.use(_pr);
    auto [it, fresh] = kept.shapes.try_emplace((uint64_t)(uintptr_t)&a);
    if (!fresh) return it->second;
    mapview::PlaneShape &shape = it->second;
    for (const auto &ring : a.rings) {
        std::vector<std::pair<double, double>> run;
        auto flush = [&]() {
            if (run.size() > 1) shape.add(mapview::thinnedPieces(adif::projectShape(_pr, run, false, true), [self caches].thin));
            run.clear();
        };
        size_t n = ring.size();
        for (size_t k = 0; k <= n; ++k) {
            std::pair<double, double> p = ring[k % n];
            if (!run.empty()) {
                std::pair<double, double> q = run.back();
                bool cut = (std::fabs(q.first) > 179.99 && std::fabs(p.first) > 179.99 && q.first * p.first > 0) ||
                           (std::fabs(q.second) > 84.99 && std::fabs(p.second) > 84.99 && q.second * p.second > 0);
                if (cut) {
                    flush();
                } else if (std::fabs(p.first - q.first) <= 180) {
                    int steps = (int)std::ceil(std::max(std::fabs(p.first - q.first), std::fabs(p.second - q.second)));
                    for (int j = 1; j < steps; ++j)
                        run.emplace_back(q.first + (p.first - q.first) * j / steps, q.second + (p.second - q.second) * j / steps);
                }
            }
            run.push_back(p);
        }
        flush();
    }
    return shape;
}

// A line to a contact as Options sets it: solid, dashed or dotted; thin, medium or thick.
- (void)styleLine:(NSBezierPath *)path {
    static const double kWidths[] = {0.6, 1.0, 1.8};
    double w = kWidths[std::clamp(_look.lineWidth, 0, 2)];
    path.lineWidth = w;
    if (_look.lineStyle == 1) {
        CGFloat dash[] = {(CGFloat)(5 + 2 * w), (CGFloat)(3 + w)};
        [path setLineDash:dash count:2 phase:0];
    } else if (_look.lineStyle == 2) {
        CGFloat dot[] = {0, (CGFloat)(2 + 1.5 * w)};
        [path setLineDash:dot count:2 phase:0];
        path.lineCapStyle = NSLineCapStyleRound;
    }
}

// The contact marker's shape and size, by Map Display.
- (NSBezierPath *)contactMarkerAt:(NSPoint)p {
    switch (_look.contact) {
        case 1: return [self marker:0 at:p size:3 * _look.marker];
        case 2: return [self marker:5 at:p size:3.6 * _look.marker];
        default: return [self marker:4 at:p size:kPin * _look.marker];
    }
}

- (BOOL)programShown:(const adif::MapPark &)pk {
    return pk.program == "POTA" ? _look[kLayerPota].show : !_hiddenPrograms.count(pk.program);
}

// A POTA park the POTA layer marks at the park itself, so the Parks layer leaves it out.
- (BOOL)parkPinned:(const adif::MapPark &)pk {
    if (!_look[kLayerPota].show || pk.program != "POTA") return NO;
    const adif::PotaPark *p = ADIFPotaParks().find(pk.reference);
    return p && p->placed;
}

// ── Drawing ──

- (void)drawLabel:(NSString *)text at:(NSPoint)p size:(CGFloat)size alpha:(CGFloat)alpha {
    const MapPalette &pal = paletteAt(_look.palette);
    NSDictionary *attrs = @{NSFontAttributeName : [NSFont monospacedSystemFontOfSize:size * _look.textScale weight:NSFontWeightMedium],
                            NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:alpha]};
    NSSize s = [text sizeWithAttributes:attrs];
    [text drawAtPoint:NSMakePoint(p.x - s.width / 2, p.y - s.height / 2) withAttributes:attrs];
}

// A distance scale at the bottom left (beside the legend): four steps of a round distance, as
// measured across the middle of the view, in kilometres or miles.
- (void)drawScaleBar {
    MAP_INTERVAL("drawScaleBar");
    NSRect b = self.bounds;
    NSPoint mid = NSMakePoint(NSMidX(b), NSMidY(b));
    double lon1, lat1, lon2, lat2;
    if (![self lonLatAt:NSMakePoint(mid.x - 50, mid.y) lon:&lon1 lat:&lat1] || ![self lonLatAt:NSMakePoint(mid.x + 50, mid.y) lon:&lon2 lat:&lat2]) return;
    double perPoint = adif::greatCircleKm(lat1, lon1, lat2, lon2) / 100 / (self.scaleInMiles ? 1.609344 : 1.0);
    if (!(perPoint > 0)) return;
    double raw = perPoint * 40, power = std::pow(10.0, std::floor(std::log10(raw)));
    double step = raw / power < 2 ? power : raw / power < 5 ? 2 * power : 5 * power;
    // Beside a legend at the bottom left, above one across the bottom.
    bool legendBelow = !NSIsEmptyRect(_legendFrame) && _look.legendWide && NSMinY(_legendFrame) < NSMidY(b);
    bool legendLeft = !NSIsEmptyRect(_legendFrame) && !_look.legendWide && NSMinX(_legendFrame) < NSMidX(b) && NSMinY(_legendFrame) < NSMidY(b);
    CGFloat seg = step / perPoint, x0 = legendLeft ? NSMaxX(_legendFrame) + 16 : NSMinX(b) + 12,
            y0 = legendBelow ? NSMaxY(_legendFrame) + 22 : NSMinY(b) + 22;
    if (x0 + 4 * seg + 40 > NSMaxX(b) - 8) return;  // no room
    const MapPalette &pal = paletteAt(_look.palette);
    NSColor *ink = [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.85];
    NSShadow *halo = [[NSShadow alloc] init];
    halo.shadowColor = [NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.9];
    halo.shadowBlurRadius = 2;
    halo.shadowOffset = NSZeroSize;
    // Its distances in Footnote's size (10 at the default text scale: no text under 10 points).
    NSDictionary *font = @{NSFontAttributeName : theme::digits(theme::footnote().pointSize * _look.textScale, NSFontWeightRegular),
                           NSForegroundColorAttributeName : ink, NSShadowAttributeName : halo};
    NSBezierPath *bar = [NSBezierPath bezierPath];
    [bar moveToPoint:NSMakePoint(x0, y0)];
    [bar lineToPoint:NSMakePoint(x0 + 4 * seg, y0)];
    for (int i = 0; i <= 4; ++i) {
        [bar moveToPoint:NSMakePoint(x0 + i * seg, y0)];
        [bar lineToPoint:NSMakePoint(x0 + i * seg, y0 + (i % 2 ? 3 : 5))];
    }
    [NSGraphicsContext saveGraphicsState];
    [halo set];
    [ink setStroke];
    bar.lineWidth = 1;
    [bar stroke];
    [NSGraphicsContext restoreGraphicsState];
    NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
    f.numberStyle = NSNumberFormatterDecimalStyle;
    f.maximumFractionDigits = step < 1 ? 2 : 0;
    for (int i = 0; i <= 4; i += 2) {
        NSString *t = [f stringFromNumber:@(i * step)];
        if (i == 4) t = [t stringByAppendingString:self.scaleInMiles ? @" mi" : @" km"];
        NSSize size = [t sizeWithAttributes:font];
        [t drawAtPoint:NSMakePoint(x0 + i * seg - (i ? size.width / 2 : 0), y0 - size.height - 2) withAttributes:font];
    }
}

- (void)setSpotsLastMinute:(int)lastMinute average5:(double)average5 {
    if (lastMinute == _spotsLastMinute && average5 == _spotsAvg5) return;
    _spotsLastMinute = lastMinute, _spotsAvg5 = average5;
    if (_look.spotRate) [self markChanges:mapview::kChangeChrome];
}

// The Spots layer's rate, top right: the spots made in the last minute, and the last five minutes'
// average a minute, so a burst shows against the usual.
- (void)drawSpotRate {
    MAP_INTERVAL("drawSpotRate");
    const MapPalette &pal = paletteAt(_look.palette);
    CGFloat ts = _look.textScale;
    NSColor *ink = [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.92];
    NSColor *soft = [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.6];
    NSDictionary *big = @{NSFontAttributeName : theme::digits(15 * ts, NSFontWeightSemibold), NSForegroundColorAttributeName : ink};
    NSDictionary *unit = @{NSFontAttributeName : [NSFont systemFontOfSize:10.5 * ts], NSForegroundColorAttributeName : ink};
    NSDictionary *small = @{NSFontAttributeName : theme::digits(10 * ts, NSFontWeightRegular), NSForegroundColorAttributeName : soft};
    NSString *number = [NSString stringWithFormat:@"%d", _spotsLastMinute];
    NSString *per = ADIFString(" " + tr("spots/min"));
    NSString *average = ADIFString(trf("5-minute average: {n}/min", {{"n", [NSString stringWithFormat:@"%.1f", _spotsAvg5].UTF8String}}));
    NSSize nb = [number sizeWithAttributes:big], pb = [per sizeWithAttributes:unit], ab = [average sizeWithAttributes:small];
    const CGFloat pad = 8, gap = 2;
    CGFloat w = std::ceil(std::max(nb.width + pb.width, ab.width)) + 2 * pad, h = std::ceil(nb.height + gap + ab.height) + 2 * pad - 2;
    NSRect b = self.bounds;
    NSRect box = NSMakeRect(NSMaxX(b) - 8 - w, NSMaxY(b) - 8 - h, w, h);
    _rateFrame = box;
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:box xRadius:6 yRadius:6];
    [[NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:0.68] setFill];
    [bg fill];
    bg.lineWidth = 0.8;
    [[NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.25] setStroke];
    [bg stroke];
    CGFloat top = NSMaxY(box) - pad + 1;
    [number drawAtPoint:NSMakePoint(NSMaxX(box) - pad - pb.width - nb.width, top - nb.height) withAttributes:big];
    [per drawAtPoint:NSMakePoint(NSMaxX(box) - pad - pb.width, top - nb.height + 2) withAttributes:unit];
    [average drawAtPoint:NSMakePoint(NSMaxX(box) - pad - ab.width, top - nb.height - gap - ab.height) withAttributes:small];
}

// Where the legend is now, for the window's cards to keep clear of; told after the drawing.
- (void)legendAt:(NSRect)box {
    if (NSEqualRects(box, _legendFrame)) return;
    _legendFrame = box;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onLegendMoved) self.onLegendMoved();
    });
}

// The key to the colours and markers, in a corner or across the map (in the PNG too). The spots' kinds
// and bands, and the other programs, are entries a click turns off or on (faded while off).
- (void)drawLegend {
    MAP_INTERVAL("drawLegend");
    const MapPalette &pal = paletteAt(_look.palette);
    _legendKeys.clear();
    _legendNames.clear();
    _legendLayers.clear();
    [self forgetSpokenLegend];
    using Entry = ADIFLegendRow;
    std::vector<Entry> rows;
    if ([self globe]) {
        std::string centre = adif::squareAt(_pr.centerLon() >= 180 ? _pr.centerLon() - 360 : _pr.centerLon(), std::clamp(_pr.centerLat(), -89.999, 89.999));
        rows.push_back({LegendMark::Text, nil,
                        [self atHome] && _hasHome ? trf("Centre: {grid} (home)", {{"grid", centre}})
                        : _hasHome                ? trf("Centre: {grid}; World goes home", {{"grid", centre}})
                                                  : trf("Centre: {grid}", {{"grid", centre}})});
    }
    static const char *const kBy[] = {N_("Colour: confirmed or not"), N_("Colour: band (the most QSOs)"), N_("Colour: mode (the most QSOs)"),
                                      N_("Colour: QSO count"), N_("Colour: year first worked")};
    bool contacts = _showContacts && !_contacts.empty();
    // The colour key: for the layers whose Show is drawn in the map's colours or DXCC's (their entries' key), and the contacts.
    bool worked = contacts, dxcc = false;
    std::vector<int> keyed;
    for (const mapview::MapLayerSpec &l : mapview::mapLayers())
        if (l.key != mapview::ColourKey::None && _look[l.id].show) {
            (l.key == mapview::ColourKey::Dxcc ? dxcc : worked) = true;
            keyed.push_back(l.id);
        }
    if (worked || dxcc) {
        rows.push_back({LegendMark::Heading, nil, tr(kBy[std::clamp(_look.colorBy, 0, 4)])});
        switch (_look.colorBy) {
            case 1:
                if (pal.safeBands) {  // the bands with a colour, then the grey ones in one row
                    std::string others;
                    for (const std::string &band : _bands) {
                        NSColor *c = [self bandColor:band];
                        if ([c isEqual:rgb(adif::kUnknownBandColour)]) others += (others.empty() ? "" : ", ") + band;
                        else rows.push_back({LegendMark::Swatch, c, band});
                    }
                    if (!others.empty())
                        rows.push_back({LegendMark::Swatch, rgb(adif::kUnknownBandColour), trf("other bands: {bands}", {{"bands", others}})});
                } else {
                    for (size_t i = 0; i < _bands.size() && i < 14; ++i) rows.push_back({LegendMark::Swatch, [self bandColor:_bands[i]], _bands[i]});
                }
                break;
            case 2:
                for (int m = 0; m < 3; ++m)
                    rows.push_back({LegendMark::Swatch, rgb(pal.qualitative[(size_t)m % pal.qualitative.size()]), tr(kModeLabels[m])});
                break;
            case 3:
                for (int k = 0; k < 5; ++k) rows.push_back({LegendMark::Swatch, ramp(k / 4.0, pal), tr(kCountLabels[k])});
                break;
            case 4:
                if (_maxYear && _maxYear - _minYear <= 7)
                    for (int y = _minYear; y <= _maxYear; ++y)
                        rows.push_back({LegendMark::Swatch, ramp(_maxYear > _minYear ? (double)(y - _minYear) / (_maxYear - _minYear) : 1, pal),
                                        std::to_string(y)});
                else if (_maxYear)
                    for (int k = 0; k < 5; ++k) {
                        int y = _minYear + (int)std::lround((_maxYear - _minYear) * k / 4.0);
                        rows.push_back({LegendMark::Swatch, ramp(k / 4.0, pal), std::to_string(y)});
                    }
                break;
            default:
                if (worked) {
                    rows.push_back({LegendMark::Swatch, rgb(pal.confirmed), tr("confirmed")});
                    rows.push_back({LegendMark::Swatch, rgb(pal.worked), tr("worked")});
                }
                if (dxcc) {
                    rows.push_back({LegendMark::Dot, rgb(pal.dxccConfirmed), tr("DXCC confirmed")});
                    rows.push_back({LegendMark::Dot, rgb(pal.dxccWorked), tr("DXCC worked")});
                }
                break;
        }
        _legendLayers = keyed;
    }
    // The sums over the log's parks, kept until the log, the POTA layer's Show or the park list change (KeptLegendSums).
    mapview::KeptLegendSums &sums = [self caches].legend;
    if (decltype(sums.key) key{_dataGeneration, _look[kLayerPota].show, (uintptr_t)ADIFPotaParks().parks().data(), ADIFPotaParks().size()};
        sums.key != key) {
        MAP_INTERVAL("legendSummed");
        sums = mapview::KeptLegendSums();
        sums.key = key;
        for (const adif::MapPark &pk : _data.parks) {
            if (pk.program != "POTA") sums.programs.insert(pk.program);
            else if ([self programShown:pk] && ![self parkPinned:pk]) sums.parks = true;
        }
    }
    const std::set<std::string> &programs = sums.programs;  // the other programs in the log, shown or not
    bool parks = sums.parks;
    if (contacts || parks || !programs.empty()) rows.push_back({LegendMark::Heading, nil, tr("Markers")});
    if (contacts)
        rows.push_back({LegendMark::Contact, [NSColor colorWithCalibratedWhite:pal.dark ? 0.85 : 0.35 alpha:1], tr("contacts (exact place)")});
    if (parks) rows.push_back({LegendMark::Triangle, rgb(pal.park), tr("POTA parks (at the QSO's grid)")});
    for (const std::string &p : programs)
        rows.push_back(switchableRow(LegendMark::Diamond, [self programColor:p], p, "program." + p, _hiddenPrograms.count(p) > 0));
    if (_look.mine && !_data.mine.empty()) rows.push_back({LegendMark::Star, rgb(pal.me), tr("my station")});
    if (_look.paths)
        rows.push_back({LegendMark::Line, [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.6], tr("lines to contacts (in their colours)")});
    if (_look.dayNight || _look.greyLine) {
        double at = [self qsoSunSeconds];
        time_t t = (time_t)(at >= 0 ? at : [self sunSeconds]);
        struct tm tm{};
        gmtime_r(&t, &tm);
        char when[40];
        strftime(when, sizeof when, at >= 0 ? tr("Sun at the QSO: %Y-%m-%d %H:%M UTC").c_str() : tr("Sun now: %H:%M UTC").c_str(), &tm);
        rows.push_back({LegendMark::Heading, nil, when});
        if (_look.dayNight)
            rows.push_back({LegendMark::Swatch, [NSColor colorWithCalibratedWhite:pal.dark ? 0.3 : 0.45 alpha:1], tr("night (darker)")});
        if (_look.greyLine)
            rows.push_back({LegendMark::Swatch, [NSColor colorWithCalibratedRed:1 green:0.70 blue:0.25 alpha:0.6], tr("grey line (twilight)")});
    }
    if (_look.aurora) {
        const adif::AuroraGrid &g = solar::aurora();
        rows.push_back({LegendMark::Heading, nil,
                        g.value.empty()
                            ? tr("Aurora: not fetched yet")
                            : trf("Aurora at {time} UTC (NOAA SWPC)", {{"time", g.forecast.size() >= 16 ? g.forecast.substr(11, 5) : g.forecast}})});
        if (!g.value.empty()) {
            rows.push_back({LegendMark::Swatch, [NSColor colorWithCalibratedRed:0 green:1 blue:0.15 alpha:0.5], tr("aurora: some chance overhead")});
            rows.push_back({LegendMark::Swatch, [NSColor colorWithCalibratedRed:1 green:0.25 blue:0.15 alpha:0.7], tr("aurora: likely overhead")});
        }
    }
    if (_look.spotHeat && _look[kLayerSpots].show && !_spots.empty())
        rows.push_back(
            {LegendMark::Swatch, [NSColor colorWithCalibratedRed:1 green:0.55 blue:0 alpha:0.6], tr("spots: heat map (warmer where more)")});
    if (_look.beacons) {
        double now = [[NSDate date] timeIntervalSince1970];
        rows.push_back({LegendMark::Heading, nil, tr("NCDXF beacons sending now")});
        for (size_t band = 0; band < adif::kBeaconBands; ++band) {
            if (self.beaconBand >= 0 && (size_t)self.beaconBand != band) continue;
            char m[16];
            snprintf(m, sizeof m, "%.3f", adif::kBeaconMHz[band]);
            rows.push_back({LegendMark::Beacon, [self bandColor:adif::kBeaconBandNames[band]],
                            std::string(m) + ": " + adif::kBeacons[adif::beaconOn(band, now)].call});
        }
    }
    for (const mapview::MapLayerSpec *l : mapview::layersInLegend()) {  // the layers' own sections, each in its place
        using Section = void (*)(id, SEL, std::vector<ADIFLegendRow> &);
        size_t before = rows.size();
        ((Section)[self methodForSelector:l->legend.method])(self, l->legend.method, rows);
        for (size_t i = before; i < rows.size(); ++i) rows[i].layer = l->id;
        if (rows.size() > before) _legendLayers.push_back(l->id);
    }
    if (rows.empty()) return [self legendAt:NSZeroRect];
    if (std::any_of(rows.begin(), rows.end(), [](const Entry &e) { return !e.toggle.empty(); }))
        rows.push_back({LegendMark::Text, nil, tr("Click an entry to hide or show it"), "", false, true});

    NSDictionary *text = @{NSFontAttributeName : [NSFont systemFontOfSize:11 * _look.textScale],
                           NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.9]};
    NSDictionary *head = @{NSFontAttributeName : [NSFont boldSystemFontOfSize:11 * _look.textScale],
                           NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.9]};
    NSDictionary *soft = @{NSFontAttributeName : [NSFont systemFontOfSize:10 * _look.textScale],
                           NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.6]};
    const CGFloat lineH = std::round(16 * _look.textScale), padX = 10, padY = 8, swatch = 20, sectionGap = std::round(7 * _look.textScale);
    const CGFloat textY = std::floor((lineH - [@"Ag" sizeWithAttributes:text].height) / 2);
    auto widthOf = [&](const Entry &e) {
        const bool plain = e.mark == LegendMark::Heading || e.mark == LegendMark::Text;  // no picture before the text
        return std::ceil([ADIFString(e.text) sizeWithAttributes:e.mark == LegendMark::Heading ? head : e.note ? soft : text].width) +
               (plain ? 0 : swatch);
    };
    // Each entry's place in the box, from its top left: a column with a gap before each heading, or
    // (across the map) a line for each heading with its entries after it, wrapped at the map's width.
    struct Slot {
        CGFloat x, top, w;
    };
    std::vector<Slot> slots(rows.size());
    NSRect view = self.bounds;
    const bool atTop = _look.legend == 1 || _look.legend == 3, atRight = _look.legend == 1 || _look.legend == 4, wide = _look.legendWide;
    const CGFloat margin = 8, rateRoom = NSIsEmptyRect(_rateFrame) ? 0 : NSHeight(_rateFrame) + 6;
    // Top left sits right of the zoom buttons; top right under the spot rate (a legend across the top, both).
    const CGFloat leftEdge = NSMinX(view) + (atTop && (wide || !atRight) ? std::max(margin, _clearInsets.left) : margin);
    const CGFloat topRoom = atTop && (wide || atRight) ? rateRoom : 0;
    CGFloat boxW, boxH;
    if (!wide) {
        CGFloat width = 0, top = padY;
        for (size_t i = 0; i < rows.size(); ++i) {
            if (i > 0 && (rows[i].mark == LegendMark::Heading || rows[i].note)) top += sectionGap;
            slots[i] = {padX, top, widthOf(rows[i])};
            width = std::max(width, slots[i].w);
            top += lineH;
        }
        boxW = width + 2 * padX, boxH = top + padY;
    } else {
        const CGFloat room = std::max<CGFloat>(200, NSMaxX(view) - margin - leftEdge - 2 * padX);
        CGFloat x = 0, top = padY, widest = 0;
        bool open = false;  // something is on this line
        for (size_t i = 0; i < rows.size(); ++i) {
            CGFloat w = widthOf(rows[i]);
            if (open && (rows[i].mark == LegendMark::Heading || rows[i].note || x + w > room)) top += lineH + 3, x = 0, open = false;
            slots[i] = {padX + x, top, w};
            widest = std::max(widest, x + w);
            x += w + (rows[i].mark == LegendMark::Heading ? 8 : 18);
            open = true;
        }
        boxW = widest + 2 * padX, boxH = top + lineH + padY;
    }
    boxH = std::min(boxH, NSHeight(view) - 2 * margin - topRoom);
    CGFloat bottom = NSMinY(view) + ([self creditLine].length && (atRight || wide) ? 22 : margin);
    NSRect box = NSMakeRect(wide ? leftEdge : atRight ? NSMaxX(view) - margin - boxW : leftEdge, atTop ? NSMaxY(view) - margin - topRoom - boxH : bottom, boxW, boxH);
    if (_legendDragging) {  // following the pointer, kept on the map
        box.origin.x = std::clamp(_legendDragOrigin.x, NSMinX(view), std::max(NSMinX(view), NSMaxX(view) - boxW));
        box.origin.y = std::clamp(_legendDragOrigin.y, NSMinY(view), std::max(NSMinY(view), NSMaxY(view) - boxH));
    }
    [self legendAt:box];
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:box xRadius:6 yRadius:6];
    [[NSColor colorWithCalibratedWhite:pal.dark ? 0 : 1 alpha:_legendDragging ? 0.78 : 0.68] setFill];
    [bg fill];
    bg.lineWidth = 0.8;
    [[NSColor colorWithCalibratedWhite:pal.dark ? 1 : 0 alpha:0.25] setStroke];
    [bg stroke];
    for (size_t i = 0; i < rows.size(); ++i) {
        const Entry &e = rows[i];
        CGFloat y = NSMaxY(box) - slots[i].top - lineH;
        NSPoint at = NSMakePoint(NSMinX(box) + slots[i].x, y);
        const NSRect rowRect = wide ? NSMakeRect(at.x - 3, y, slots[i].w + 6, lineH) : NSMakeRect(NSMinX(box) + 2, y, NSWidth(box) - 4, lineH);
        if (!e.toggle.empty()) {
            _legendKeys.push_back({rowRect, e.toggle});
            _legendNames.push_back({e.text, e.off});
        }
        if (!e.note) [self speakLegendRow:e at:rowRect];  // the hint under the rest says what VoiceOver's checkboxes say
        [NSGraphicsContext saveGraphicsState];
        if (e.off) CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext, NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 0.5 : 0.35);
        if (e.mark == LegendMark::ParkHunted || e.mark == LegendMark::ParkActivated || e.mark == LegendMark::ParkNotWorked) {
            [self drawParkBadgeAt:NSMakePoint(at.x + 6, y + lineH / 2)
                           radius:e.mark == LegendMark::ParkNotWorked ? 5.5 : 6.5
                            color:e.color
                           worked:e.mark != LegendMark::ParkNotWorked
                        activated:e.mark == LegendMark::ParkActivated
                              lit:NO];
            [ADIFString(e.text) drawAtPoint:NSMakePoint(at.x + 18, y + textY) withAttributes:text];
        } else if (e.mark == LegendMark::Spotter || e.mark == LegendMark::Spot || e.mark == LegendMark::PotaSpot) {
            NSPoint c = NSMakePoint(at.x + 6, y + lineH / 2);
            if (e.mark == LegendMark::Spotter)
                [self drawSpotterAt:c radius:5.5 lit:NO dark:pal.dark faint:_look.spotters == 1];
            else if (e.mark == LegendMark::PotaSpot)
                [self drawPotaSpotAt:c radius:4.4 color:e.color alpha:1 lit:NO spot:ADIFMapSpot() hovered:NO];
            else {
                NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - 2.5, c.y - 2.5, 5, 5)];
                NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - 5, c.y - 5, 10, 10)];
                [e.color setFill];
                [dot fill];
                ring.lineWidth = 1.4;
                if (e.toggle == "need.newband") {  // as on the map: a new band or mode dashed, a new DXCC two rings
                    const CGFloat dash[] = {2.2, 1.6};
                    [ring setLineDash:dash count:2 phase:0];
                }
                [e.color setStroke];
                [ring stroke];
                if (e.toggle == "need.newdxcc") {
                    NSBezierPath *second = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - 7, c.y - 7, 14, 14)];
                    second.lineWidth = 1;
                    [second stroke];
                }
            }
            [ADIFString(e.text) drawAtPoint:NSMakePoint(at.x + 18, y + textY) withAttributes:text];
        } else if (e.mark == LegendMark::InHand || e.mark == LegendMark::InHandRough) {
            [self drawInHandRingAt:NSMakePoint(at.x + 6, y + lineH / 2) radius:5.5 approximate:e.mark == LegendMark::InHandRough lit:NO];
            [ADIFString(e.text) drawAtPoint:NSMakePoint(at.x + 18, y + textY) withAttributes:text];
        } else if (e.mark == LegendMark::Heading || e.mark == LegendMark::Text) {
            [ADIFString(e.text) drawAtPoint:NSMakePoint(at.x, y + textY) withAttributes:e.mark == LegendMark::Heading ? head : e.note ? soft : text];
        } else {
            NSPoint c = NSMakePoint(at.x + 6, y + lineH / 2);
            NSBezierPath *m = nil;
            switch (e.mark) {
                case LegendMark::Swatch: m = [NSBezierPath bezierPathWithRect:NSMakeRect(c.x - 5, c.y - 5, 10, 10)]; break;
                case LegendMark::Dot: m = [self marker:0 at:c size:4.5]; break;
                case LegendMark::Triangle: m = [self marker:1 at:c size:5]; break;
                case LegendMark::Diamond: m = [self marker:2 at:c size:5]; break;
                case LegendMark::Star: m = [self marker:3 at:c size:6]; break;
                case LegendMark::Contact: m = [self contactMarkerAt:NSMakePoint(c.x, _look.contact == 0 ? c.y - 5 : c.y)]; break;
                case LegendMark::Beacon:  // a beacon's mast
                    m = [NSBezierPath bezierPath];
                    [m moveToPoint:NSMakePoint(c.x, c.y + 5)];
                    [m lineToPoint:NSMakePoint(c.x - 3.5, c.y - 5)];
                    [m lineToPoint:NSMakePoint(c.x + 3.5, c.y - 5)];
                    [m closePath];
                    break;
                case LegendMark::DashedBox: {
                    m = [NSBezierPath bezierPathWithRect:NSMakeRect(c.x - 5, c.y - 5, 10, 10)];
                    CGFloat dash[] = {3, 2};
                    [m setLineDash:dash count:2 phase:0];
                    break;
                }
                case LegendMark::Line:
                    m = [NSBezierPath bezierPath];
                    [m moveToPoint:NSMakePoint(c.x - 6, c.y)];
                    [m lineToPoint:NSMakePoint(c.x + 6, c.y)];
                    [self styleLine:m];
                    break;
                default:
                    m = [NSBezierPath bezierPath];
                    [m moveToPoint:NSMakePoint(c.x - 6, c.y)];
                    [m lineToPoint:NSMakePoint(c.x + 6, c.y)];
                    break;
            }
            if (e.mark == LegendMark::Line || e.mark == LegendMark::DashedBox || (e.mark == LegendMark::Contact && _look.contact == 2)) {
                if (e.mark == LegendMark::Contact) m.lineWidth = 1.5;
                [e.color setStroke];
                [m stroke];
            } else {
                [e.color setFill];
                [m fill];
            }
            [ADIFString(e.text) drawAtPoint:NSMakePoint(at.x + 18, y + textY) withAttributes:text];
        }
        [NSGraphicsContext restoreGraphicsState];
    }
}

#pragma mark - The layers' legend sections

- (void)potaLegend:(std::vector<ADIFLegendRow> &)rows {
    const MapPalette &pal = paletteAt(_look.palette);
    mapview::KeptLegendSums &sums = [self caches].legend;  // its key kept up to date by drawLegend
    if ((_look[kLayerPota].show || _look[kLayerPota].overlay) && ADIFPotaParks().size()) {
        if (!sums.counted) {
            MAP_INTERVAL("legendSummed");
            std::set<std::string> hunted, activated;  // by the list's reference (K-0001 is US-0001)
            for (const auto &[ref, w] : _potaWork) {
                const adif::PotaPark *p = ADIFPotaParks().find(ref);
                if (!w.hunted.empty()) hunted.insert(p ? p->ref : ref);
                if (!w.activated.empty()) activated.insert(p ? p->ref : ref);
            }
            sums.hunted = hunted.size(), sums.activated = activated.size(), sums.counted = true;
        }
        rows.push_back({LegendMark::Heading, nil,
                        trf("POTA parks: {hunted} hunted, {activated} activated",
                            {{"hunted", std::to_string(sums.hunted)}, {"activated", std::to_string(sums.activated)}})});
        if (_look[kLayerPota].show) {
            rows.push_back({LegendMark::ParkHunted, rgb(pal.worked), tr("hunted (in the map's colours)")});
            rows.push_back({LegendMark::ParkActivated, rgb(pal.me), tr("activated by you")});
        }
        if (_look[kLayerPota].overlay)
            rows.push_back({LegendMark::ParkNotWorked, rgb(pal.park),
                            _parkPlacesName.empty() ? tr("not worked") : trf("not worked, in {places}", {{"places", _parkPlacesName}})});
    }
}

- (void)spotsLegend:(std::vector<ADIFLegendRow> &)rows {
    const MapPalette &pal = paletteAt(_look.palette);
    auto spotEntry = [&](LegendMark mark, NSColor *color, const std::string &text, const std::string &id) {
        rows.push_back(switchableRow(mark, color, text, id, _look.legendHidden.count(id) > 0));
    };
    if (_look[kLayerSpots].show && (!_spots.empty() || !_legendSpotBands.empty())) {
        rows.push_back({LegendMark::Heading, nil, tr("Spots")});
        // The spots' colours, as Colour by says (their own key: the QSOs' may not show).
        NSColor *grey = [NSColor colorWithCalibratedWhite:pal.dark ? 0.85 : 0.35 alpha:1];
        switch (_look.colorBy) {
            case 1: {
                std::vector<std::string> bands = _legendSpotBands;  // those the legend hid too
                for (const ADIFMapSpot &s : _spots)
                    if (!s.spot.band.empty() && std::find(bands.begin(), bands.end(), s.spot.band) == bands.end()) bands.push_back(s.spot.band);
                std::sort(bands.begin(), bands.end(), [](const std::string &a, const std::string &b) { return adif::bandOrder(a) < adif::bandOrder(b); });
                if (bands.size() > 10) bands.resize(10);
                rows.push_back({LegendMark::Spot, grey, tr("stations spotted (in their band's colour)")});
                for (const std::string &b : bands) spotEntry(LegendMark::Spot, [self bandColor:b], b, "band." + b);
                break;
            }
            case 2:
                for (int m = 0; m < 3; ++m)
                    rows.push_back({LegendMark::Spot, rgb(pal.qualitative[(size_t)m % pal.qualitative.size()]), tr(kModeLabels[m])});
                break;
            case 3:
            case 4:
                rows.push_back({LegendMark::Spot, grey, tr("stations spotted (by your QSOs with them; grey: none)")});
                break;
            default:
                spotEntry(LegendMark::Spot, rgb(pal.needDxcc), tr("new DXCC"), "need.newdxcc");
                spotEntry(LegendMark::Spot, rgb(pal.needBand), tr("new band or mode for its DXCC"), "need.newband");
                spotEntry(LegendMark::Spot, rgb(pal.worked), tr("its DXCC worked on the band"), "need.worked");
                spotEntry(LegendMark::Spot, rgb(pal.confirmed), tr("its DXCC confirmed on the band"), "need.confirmed");
                break;
        }
        bool potaShown = std::any_of(_spots.begin(), _spots.end(), [](const ADIFMapSpot &s) { return potaSpot(s.spot); });
        if (_look.colorBy == 0) {  // by their park: not hunted, hunted; both while either is hidden, so the legend keeps its rows
            if (potaShown || _look.legendHidden.count("spot.pota.new") || _look.legendHidden.count("spot.pota.hunted")) {
                spotEntry(LegendMark::PotaSpot, rgb(pal.potaNew), tr("POTA activators: a park you haven't hunted"), "spot.pota.new");
                spotEntry(LegendMark::PotaSpot, rgb(pal.potaHunted), tr("POTA activators: a park you've hunted"), "spot.pota.hunted");
            }
        } else if (_look.legendHidden.count("spot.pota") || potaShown) {
            spotEntry(LegendMark::PotaSpot, [NSColor colorWithCalibratedWhite:pal.dark ? 0.85 : 0.35 alpha:1],
                      tr("POTA activators spotted (at their park)"), "spot.pota");
        }
        // Who hears turns the reports around: the triangle is the station chosen, the markers the stations that heard it.
        bool whoHears = std::any_of(_spots.begin(), _spots.end(), [](const ADIFMapSpot &s) { return s.spot.hearer; });
        if (_look.spotters != 0 && !_spotters.empty())
            rows.push_back(
                {LegendMark::Spotter, nil, whoHears ? tr("the station they heard (the markers heard it)") : tr("stations that heard them")});
    }
}

- (void)iotaLegend:(std::vector<ADIFLegendRow> &)rows {
    const MapPalette &pal = paletteAt(_look.palette);
    if ((_look[kLayerIota].show || _look[kLayerIota].overlay) && !ADIFIotaGroups().empty()) {
        NSColor *tint = pal.dark ? rgb(0x4DD0E1) : rgb(0x00838F);
        rows.push_back({LegendMark::Heading, nil, tr("IOTA groups")});
        if (_look[kLayerIota].show) {
            rows.push_back({LegendMark::Swatch, [tint colorWithAlphaComponent:0.42], tr("confirmed")});
            rows.push_back({LegendMark::Swatch, [tint colorWithAlphaComponent:0.22], tr("worked")});
        }
        if (_look[kLayerIota].overlay) rows.push_back({LegendMark::DashedBox, [tint colorWithAlphaComponent:0.75], tr("not worked")});
    }
}

- (NSString *)legendLayersForTests {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (int l : _legendLayers) [names addObject:mapview::mapLayer((MapLayerId)l).ident];
    return [names componentsJoinedByString:@" "];
}

// ── Pointer and keys ──

- (ADIFMapHit)hitAt:(NSPoint)p {
    return [self hitAt:p by:nullptr];
}

// The hit test: its parts in their order (mapview::hitOrder: the layers' entries' and the view's own), the first that finds its
// own at the point; `by`, when given, the part that did.
- (ADIFMapHit)hitAt:(NSPoint)p by:(const mapview::HitStep **)by {
    MAP_INTERVAL("hitAt");
    ADIFMapHit h;
    double lon, lat;
    if (![self lonLatAt:p lon:&lon lat:&lat]) return h;
    h.square = adif::squareAt(lon, lat);
    if (h.square.empty()) return h;
    using Part = BOOL (*)(id, SEL, ADIFMapHit &, MapLayerId, NSPoint, double, double);
    for (const mapview::HitStep &s : mapview::hitOrder())
        if (((Part)[self methodForSelector:s.method])(self, s.method, h, s.layer, p, lon, lat)) {
            if (by) *by = &s;
            return h;
        }
    h.kind = ADIFMapHit::Empty;
    return h;
}

- (NSString *)hitForTests:(NSPoint)inWindow {
    const mapview::HitStep *by = nullptr;
    ADIFMapHit h = [self hitAt:[self convertPoint:inWindow fromView:nil] by:&by];
    static const char *const kKinds[] = {"none", "square", "dxcc", "park", "contact", "iota", "pota", "area", "spot", "spotter", "empty", "beacon",
                                          "inhand"};
    if (!by) return @(kKinds[h.kind]);
    // A part that found another kind than its entry says would leave the hit on the wrong layer (mapview::layerOf).
    if (h.kind != by->finds) return [NSString stringWithFormat:@"%s, found by a part that says it finds %s", kKinds[h.kind], kKinds[by->finds]];
    return [NSString stringWithFormat:@"%s %@", kKinds[h.kind],
                                      by->layer < kLayerCount ? mapview::mapLayer(by->layer).ident : NSStringFromSelector(by->method)];
}

#pragma mark - The hit test's parts

- (BOOL)hitSpot:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {  // drawn on top
    size_t k = [self spotAt:p];
    if (k == (size_t)-1) return NO;
    h.kind = ADIFMapHit::Spot, h.index = k;
    return YES;
}

- (BOOL)hitSpotter:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    size_t k = [self spotterAt:p];
    if (k == (size_t)-1) return NO;
    h.kind = ADIFMapHit::Spotter, h.index = k;
    return YES;
}

- (BOOL)hitBeacon:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    size_t k = [self beaconAt:p];
    if (k == (size_t)-1) return NO;
    h.kind = ADIFMapHit::Beacon, h.index = k;
    return YES;
}

// POTA: the badges of parks you worked (drawn last, on top), the others', then the outlines.
- (BOOL)hitPotaPark:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    [self placeParks];
    const ADIFParkSpot *best = nullptr;  // a worked park's badge first (they're on top), else the nearest other badge or dot within reach
    double bestDistance = 1e9;
    for (auto it = _potaSpots.rbegin(); it != _potaSpots.rend(); ++it) {
        if (it->outlined) continue;  // found inside its outline, below
        double d = std::hypot(it->at.x - p.x, it->at.y - p.y);
        if (d > (it->dot ? 3 : [self parkBadgeRadius:*it] + 2)) continue;
        if (it->pin) {
            best = &*it;
            break;
        }
        if (d < bestDistance) best = &*it, bestDistance = d;
    }
    if (best) {
        h.kind = ADIFMapHit::Pota, h.index = best->park;
        return YES;
    }
    size_t k = [self parkOutlineAt:lon lat:lat];  // inside its outline
    if (k == (size_t)-1) return NO;
    h.kind = ADIFMapHit::Pota, h.index = k;
    return YES;
}

- (BOOL)hitProgramPlace:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    for (size_t i = 0; i < _data.parks.size(); ++i) {
        if (![self programShown:_data.parks[i]] || [self parkPinned:_data.parks[i]]) continue;
        double plat, plon;
        if (!adif::gridToLatLon(_data.parks[i].grid, &plat, &plon)) continue;
        NSPoint q = [self viewPointForLon:plon lat:plat];
        if (std::hypot(q.x - p.x, q.y - p.y) <= 7 * _look.marker) {
            h.kind = ADIFMapHit::Park, h.index = i;
            return YES;
        }
    }
    return NO;
}

- (BOOL)hitContact:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    if (!_showContacts) return NO;
    for (size_t i = 0; i < _contacts.size(); ++i) {  // the pin's head, or the dot or crosshair
        NSPoint q = [self viewPointForLon:_contacts[i].lon lat:_contacts[i].lat];
        if (_look.contact == 0) q.y += 2.2 * kPin * _look.marker;
        if (std::hypot(q.x - p.x, q.y - p.y) <= 5 * _look.marker + 1) {
            h.kind = ADIFMapHit::Contact, h.index = i;
            return YES;
        }
    }
    return NO;
}

- (BOOL)hitEntityDot:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    if (!_look[layer].show) return NO;
    for (size_t i = 0; i < _entities.size(); ++i) {
        if (i < _entityDot.size() && !_entityDot[i]) continue;  // its land is shaded: found by hitEntityLand, after the squares
        NSPoint q = [self viewPointForLon:_entities[i].lon lat:_entities[i].lat];
        if (std::hypot(q.x - p.x, q.y - p.y) <= [self dotRadius:_entities[i].qsos.size()] + 2) {
            h.kind = ADIFMapHit::Dxcc, h.index = i;
            return YES;
        }
    }
    return NO;
}

- (BOOL)hitSquare:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    if (!_look[layer].show) return NO;
    for (size_t i = 0; i < _data.squares.size(); ++i)
        if (_data.squares[i].grid == h.square) {
            h.kind = ADIFMapHit::Square, h.index = i;
            return YES;
        }
    return NO;
}

// A worked county or state comes before the country around it, a zone after it (their places in the table).
- (BOOL)hitWorkedArea:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {
    if (!_look[layer].show) return NO;
    size_t i = [self workedAreaAt:layer lon:lon lat:lat];
    if (i == adif::AreaIndex::npos) return NO;
    h.kind = ADIFMapHit::Area, h.layer = layer, h.index = i;
    return YES;
}

- (BOOL)hitEntityLand:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {  // a shaded entity: the point is inside an odd number of its rings
    if (!_look[layer].show) return NO;
    const OverlayCache &land = overlay(adif::Overlay::Subunits);
    for (size_t i = 0; i < _entities.size(); ++i) {
        if (i >= _entityDot.size() || _entityDot[i]) continue;
        bool in = false;
        for (const adif::RingRef &ref : _entities[i].land) {
            if (ref.area >= land.areas.size() || ref.ring >= land.areas[ref.area].rings.size()) continue;
            const auto &r = land.areas[ref.area].rings[ref.ring];
            for (size_t k = 0, j = r.size() - 1; k < r.size(); j = k++)
                if ((r[k].second > lat) != (r[j].second > lat) && lon < (r[j].first - r[k].first) * (lat - r[k].second) / (r[j].second - r[k].second) + r[k].first)
                    in = !in;
        }
        if (in) {
            h.kind = ADIFMapHit::Dxcc, h.index = i;
            return YES;
        }
    }
    return NO;
}

- (BOOL)hitIotaGroup:(ADIFMapHit &)h layer:(MapLayerId)layer at:(NSPoint)p lon:(double)lon lat:(double)lat {  // the smallest IOTA box the point is in
    if (!_look[layer].show && !_look[layer].overlay) return NO;
    const std::vector<adif::IotaGroup> &groups = ADIFIotaGroups();
    double best = 1e9;
    bool found = false;
    for (size_t i = 0; i < groups.size(); ++i) {
        if (!(_iotaQsos.count(groups[i].ref) ? _look[layer].show : _look[layer].overlay)) continue;
        for (const std::array<double, 4> &box : adif::iotaBoxes(groups[i])) {
            double size = (groups[i].east - groups[i].west) * (groups[i].north - groups[i].south);
            if (lon >= box[0] && lon <= box[2] && lat >= box[1] && lat <= box[3] && size < best)
                best = size, h.kind = ADIFMapHit::Iota, h.index = i, found = true;
        }
    }
    return found;
}

- (void)mouseMoved:(NSEvent *)event {
    _held = NO;
    _pointer = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.gesturing) {  // hover waits for the gesture's end (no hit testing meanwhile)
        if (_gesture.kind == GestureKind::Drag) [self endGesture];  // the button is up: the drag's mouseUp went elsewhere
        return;
    }
    [self hoverAtWindowPoint:event.locationInWindow];
}

- (void)hoverAtWindowPoint:(NSPoint)at {
    [self pointerOverMap];
    // Over one of the controls floating on the map (beside it in its superview), the map has
    // nothing under the pointer.
    NSView *top = self.window.contentView;
    NSView *over = top.superview ? [top hitTest:[top.superview convertPoint:at fromView:nil]] : self;
    if (over && over != self && ![over isDescendantOf:self] && self.superview && [over isDescendantOf:self.superview]) {
        if (_hover.kind != ADIFMapHit::None) [self hoverCleared];
        return;
    }
    ADIFMapHit h = [self hitAt:[self convertPoint:at fromView:nil]];
    bool changed = h.kind != _hover.kind || h.index != _hover.index || h.square != _hover.square;
    _hover = h;
    if (!changed) return;
    [self markChanges:mapview::kChangeHover];  // hover's own layer: no map layer is drawn for it
    [self placeHoverRings];
    if (self.onHover) self.onHover(h);
}

// The pointer over the map: what a gesture would show made ahead, if it is behind, once the pointer rests a moment (MapTurn.mm).
- (void)pointerOverMap {
    if ([self gesturePartsBehind]) [self gestureWillComeLater];
}

- (void)mouseExited:(NSEvent *)event {
    _pointer = NSMakePoint(NAN, NAN);
    if (self.gesturing) return;  // worked out when it ends
    [self hoverCleared];
}

- (void)hoverCleared {
    _hover = ADIFMapHit();
    [self markChanges:mapview::kChangeHover];
    [self placeHoverRings];
    if (self.onHover) self.onHover(_hover);
}

- (void)mouseDown:(NSEvent *)event {
    _held = YES;
    [self endGesture];  // a click ends what was under way (a momentum still running)
    [self.window makeFirstResponder:self];
    _down = [self convertPoint:event.locationInWindow fromView:nil];
    _dragged = NO;
    _legendPressed = !NSIsEmptyRect(_legendFrame) && NSPointInRect(_down, _legendFrame);
    _legendGrab = NSMakePoint(_down.x - NSMinX(_legendFrame), _down.y - NSMinY(_legendFrame));
    if (event.clickCount == 2 && !NSPointInRect(_down, _legendFrame)) [self zoomBy:2 at:_down];
}

- (void)mouseDragged:(NSEvent *)event {
    if (_legendPressed) {  // the legend is picked up, from a few points on, and follows the pointer
        NSPoint at = [self convertPoint:event.locationInWindow fromView:nil];
        if (!_legendDragging && std::hypot(at.x - _down.x, at.y - _down.y) < 4) return;
        _legendDragging = YES;
        _dragged = YES;
        [[NSCursor closedHandCursor] set];
        _legendDragOrigin = NSMakePoint(at.x - _legendGrab.x, at.y - _legendGrab.y);
        [self markChanges:mapview::kChangeChrome];  // the legend follows the pointer: the chrome's layer only
        return;
    }
    GestureStep gesture(self, GestureKind::Drag, [self convertPoint:event.locationInWindow fromView:nil]);  // until mouseUp
    double ppu = [self ppu];
    _dragged = YES;
    [[NSCursor closedHandCursor] set];
    if ([self globe]) {  // the surface follows the pointer: the place under it stays under it
        NSPoint at = [self convertPoint:event.locationInWindow fromView:nil];
        return [self turnFrom:NSMakePoint(at.x - event.deltaX, at.y + event.deltaY) to:at];
    }
    _cx -= event.deltaX / ppu;
    _cy += event.deltaY / ppu;
    [self viewChanged];
}

- (void)mouseUp:(NSEvent *)event {
    _held = NO;
    _pointer = [self convertPoint:event.locationInWindow fromView:nil];
    [self gestureEndedBy:GestureKind::Drag];  // drawn sharp, and hover for where the pointer let go
    [[NSCursor arrowCursor] set];
    _legendPressed = NO;
    if (_legendDragging) {  // dropped: it goes to the corner nearest its middle
        _legendDragging = NO;
        NSRect b = self.bounds;
        bool top = NSMidY(_legendFrame) > NSMidY(b), right = NSMidX(_legendFrame) > NSMidX(b);
        int position = top ? (right ? 1 : 3) : (right ? 4 : 2);
        if (self.onLegendPlaced) self.onLegendPlaced(position);
        [self markChanges:mapview::kChangeChrome];
        return;
    }
    if (_dragged || event.clickCount > 1) return;
    NSPoint at = [self convertPoint:event.locationInWindow fromView:nil];
    for (const auto &[row, id] : _legendKeys)
        if (NSPointInRect(at, row)) {  // a legend entry: off or on, not a click on the map
            if (self.onLegendToggle) self.onLegendToggle(id);
            return;
        }
    ADIFMapHit h = [self hitAt:at];
    if (h.kind == ADIFMapHit::Empty) h = ADIFMapHit();  // off everything (open sea, a square not worked): nothing chosen
    [self chose:h];
    if (self.onSelect) self.onSelect(h);
}

- (void)scrollWheel:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    bool pan = event.hasPreciseScrollingDeltas && !(event.modifierFlags & NSEventModifierFlagOption);  // a trackpad: pan
    double dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 20 : event.scrollingDeltaY;
    bool moves = pan ? event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 : dy != 0;
    // A scroll that moves nothing (fingers put down, lifted, the momentum's end) only ends or keeps a gesture under way.
    if (!moves && !self.gesturing) return;
    // Its phases, when it has them (a trackpad, a Magic Mouse), end it; a wheel's turns end after a quiet time.
    NSEventPhase phase = event.phase, momentum = event.momentumPhase;
    bool phased = phase != NSEventPhaseNone || momentum != NSEventPhaseNone;
    GestureStep gesture(self, phased ? GestureKind::Scroll : GestureKind::Wheel, p, phase, momentum);
    if (!moves) return;
    if (pan) {
        double ppu = [self ppu];
        if ([self globe]) return [self turnFrom:NSMakePoint(p.x - event.scrollingDeltaX, p.y + event.scrollingDeltaY) to:p];  // as a drag
        _cx -= event.scrollingDeltaX / ppu;
        _cy += event.scrollingDeltaY / ppu;
        [self viewChanged];
        return;
    }
    [self zoomBy:std::pow(1.2, dy) at:p];
}

- (void)magnifyWithEvent:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    GestureStep gesture(self, GestureKind::Pinch, p, event.phase);  // until its phase ends
    [self zoomBy:1 + event.magnification at:p];
}

- (void)keyDown:(NSEvent *)event {
    NSString *c = event.charactersIgnoringModifiers;
    unichar k = c.length ? [c characterAtIndex:0] : 0;
    double step = 60 / [self ppu];
    // A held arrow or zoom key: its repeats are a gesture, until its keyUp; the first press is drawn at once.
    bool arrow = k == NSLeftArrowFunctionKey || k == NSRightArrowFunctionKey || k == NSUpArrowFunctionKey || k == NSDownArrowFunctionKey;
    std::optional<GestureStep> held;
    if (event.isARepeat && (arrow || k == '+' || k == '=' || k == '-')) held.emplace(self, GestureKind::Keys, NSMakePoint(NAN, NAN));
    if ([self globe] && arrow) {
        // Look west, east, north or south: the surface moves the other way.
        [self rotateBy:k == NSLeftArrowFunctionKey ? step : k == NSRightArrowFunctionKey ? -step : 0
                     y:k == NSDownArrowFunctionKey ? step : k == NSUpArrowFunctionKey ? -step : 0];
        return;
    }
    if ((k == ']' || k == '[') && self.onStep) return self.onStep(k == ']' ? 1 : -1);  // through the list's rows, each chosen here
    if ((k == '\r' || k == 3) && self.onReturn) return self.onReturn();
    if (k == 27 && self.hasFound) return [self clearFound];
    if (k == 27 && _selected.kind != ADIFMapHit::None) return [self selectHit:ADIFMapHit()];  // Escape: nothing chosen
    if (k == '+' || k == '=') [self zoomBy:1.5];
    else if (k == '-') [self zoomBy:1 / 1.5];
    else if (k == '0') [self showWorld];
    else if (k == NSLeftArrowFunctionKey) _cx -= step, [self viewChanged];
    else if (k == NSRightArrowFunctionKey) _cx += step, [self viewChanged];
    else if (k == NSUpArrowFunctionKey) _cy += step, [self viewChanged];
    else if (k == NSDownArrowFunctionKey) _cy -= step, [self viewChanged];
    else [super keyDown:event];
}

- (void)keyUp:(NSEvent *)event {
    [self gestureEndedBy:GestureKind::Keys];
    [super keyUp:event];
}

- (void)setFrameSize:(NSSize)size {
    bool resized = !NSEqualSizes(size, self.frame.size);
    if (resized) [self endGesture];  // resized: drawn sharp at the new size
    [super setFrameSize:size];
    [self clampCenter];
    if (resized) [self markLayers:mapview::layerBit(mapview::PictureLayer::Ground)];  // AppKit redraws its own views; the ground is the Map's
}

// What can't wait for a gesture's end: the view leaving its window or hidden (put away), the backing scale changed (drawn sharp).
- (void)viewWillMoveToWindow:(NSWindow *)window {
    if (window != self.window) [self putAwayGesture];
    [super viewWillMoveToWindow:window];
}

- (void)viewDidHide {
    [self putAwayGesture];
    [super viewDidHide];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self endGesture];
    [self updateNightFilters];  // the colour space, which the Night filters show in, may have changed too
    [self markChanges:mapview::kChangeView];  // the ground, a layer of the Map's own, takes the new scale when placed (placeGround)
}

// The Night filters are made for the window's colour space: set now it is known (none outside a window).
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self updateNightFilters];
}

// The legend's entries that a click turns off or on, for VoiceOver and the keyboard too.
- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    NSMutableArray *out = [NSMutableArray array];
    for (size_t i = 0; i < _legendKeys.size() && i < _legendNames.size(); ++i) {
        std::string key = _legendKeys[i].second;
        NSString *name = ADIFString(trf(_legendNames[i].second ? "Show in the legend: {entry}" : "Hide in the legend: {entry}", {{"entry", _legendNames[i].first}}));
        __weak ADIFMapView *weakSelf = self;
        [out addObject:[[NSAccessibilityCustomAction alloc] initWithName:name
                                                                 handler:^BOOL {
                                                                     if (weakSelf.onLegendToggle) weakSelf.onLegendToggle(key);
                                                                     return YES;
                                                                 }]];
    }
    return out;
}

@end
