#import "Panels/Map/Map.h"
#import "Foundation/MainThread.h"
#import "Panels/Map/MapInternal.h"
#import "UI/Night.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"

#import "Services/Country.h"
#import "Services/Opportunities.h"
#import "Services/PotaParks.h"
#import "Foundation/PluginHost.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "Windowing/Console.h"
#import "Windowing/WindowHost.h"
#import "UI/WrapRow.h"
#include "adif_layout.h"
#include "adif_beacons.h"
#include "adif_edit.h"
#include "adif_flags.h"
#include "adif_geo.h"
#include "adif_worked.h"
#include "adif_palette.h"
#include "adif_projection.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>

using namespace adifhost;

using namespace mapview;

@implementation ADIFMapPanel
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSShadow *shadow = [[NSShadow alloc] init];
        shadow.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.28];
        shadow.shadowBlurRadius = 6;
        shadow.shadowOffset = NSMakeSize(0, -1);
        self.shadow = shadow;
    }
    return self;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:9 yRadius:9];
    [[NSColor.windowBackgroundColor colorWithAlphaComponent:0.8] setFill];
    [p fill];
    [NSColor.separatorColor setStroke];
    [p stroke];
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (BOOL)mouseDownCanMoveWindow {
    return NO;
}
- (void)mouseDown:(NSEvent *)event {
}
- (void)rightMouseDown:(NSEvent *)event {
}
- (void)scrollWheel:(NSEvent *)event {
}
- (void)magnifyWithEvent:(NSEvent *)event {
}
@end


namespace map {

MapWindowState mw;

// Faint text, as faint as the system's Increase contrast (Accessibility) allows: secondary then.
bool moreContrast() { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast; }
NSColor *faintInk() { return moreContrast() ? theme::faint() : theme::fainter(); }

std::set<std::string> hiddenPrograms() {
    std::string v = settings::mapHiddenPrograms.get();
    if (v.empty() && settings::mapHiddenProgramsSet.get().empty()) return {"IOTA"};  // callbooks fill IOTA in for every island station
    std::set<std::string> out;
    for (size_t b = 0; b < v.size();) {
        size_t e = v.find(',', b);
        if (e == std::string::npos) e = v.size();
        if (e > b) out.insert(v.substr(b, e - b));
        b = e + 1;
    }
    return out;
}

void saveHidden(const std::set<std::string> &hidden) {
    std::string v;
    for (const std::string &p : hidden) v += (v.empty() ? "" : ",") + p;
    settings::mapHiddenPrograms.set(v);
    settings::mapHiddenProgramsSet.set("1");
}

// The layers' boxes: each layer's identifier, column title and settings (their defaults the boxes' at first). The keys are the
// ones the earlier Show, Overlays and Labels rows saved, so choices carry over.
const LayerUi kLayerUi[] = {
    {kLayerSquares, @"grid", N(@"Grid squares"), &settings::mapSquares, &settings::mapGrid, &settings::mapLabels, N(@"Each grid square worked, in the map's colours"),
     N(@"The Maidenhead grid: its fields (20 x 10 degrees), and its squares (2 x 1) when zoomed in"),
     N(@"Field names (FN, EM...), and square names (FN31) when zoomed in")},
    {kLayerCountries, @"countries", N(@"Countries"), &settings::mapDxcc, &settings::mapCountries, &settings::mapCountryLabels,
     N(@"Each DXCC entity worked, its own land shaded (Alaska apart from the United States, Sardinia from Italy, Scotland from England); "
     @"a dot for one too small to shade"),
     N(@"Every country outlined, coasts and borders (Natural Earth, public domain)"), N(@"Each country's name, where it fits inside the country on screen")},
    {kLayerStates, @"states", N(@"US states"), &settings::mapShowStates, &settings::mapUsStates, &settings::mapStateLabels,
     N(@"Each US state worked, shaded: from STATE, else where the QSO was"), N(@"State lines (Natural Earth, public domain)"),
     N(@"Each state's postal code, where it fits")},
    {kLayerCounties, @"counties", N(@"US counties"), &settings::mapShowCounties, &settings::mapCounties, &settings::mapCountyLabels,
     N(@"Each US county worked, shaded: from CNTY, else where the QSO was (LAT/LON or a 6-character grid)"),
     N(@"County lines (Natural Earth, public domain), from 2.5x zoom"), N(@"Each county's name, where it fits")},
    {kLayerCq, @"cq", N(@"CQ zones"), &settings::mapShowCq, &settings::mapCqZones, &settings::mapCqLabels,
     N(@"Each CQ zone worked, shaded: from CQZ, else where the QSO was, else the country data"),
     N(@"CQ zones 1-40 (HB9HIL's hamradio-zones-geojson, MIT); approximate"), N(@"The CQ zones' numbers")},
    {kLayerItu, @"itu", N(@"ITU zones"), &settings::mapShowItu, &settings::mapItuZones, &settings::mapItuLabels,
     N(@"Each ITU zone worked, shaded: from ITUZ, else where the QSO was, else the country data"),
     N(@"ITU zones 1-90 (HB9HIL's hamradio-zones-geojson, MIT); approximate"), N(@"The ITU zones' numbers")},
    {kLayerPota, @"pota", N(@"POTA"), &settings::mapShowPota, &settings::mapPota, &settings::mapPotaLabels,
     N(@"The POTA parks you hunted (a badge with a tree, in the map's colours) and activated (with a star), at the parks themselves with "
     @"POTA's park list (Settings, Reference Data, POTA parks), else at the QSO's grid"),
     N(@"Every active POTA park you haven't worked, as a smaller badge (a dot where very many show; needs POTA's park list, from Settings)"),
     N(@"Each park's reference (US-1234) in a box by its badge: the parks you worked always, the others once zoomed in to a few hundred, and "
     @"names once zoomed in to fewer")},
    {kLayerIota, @"iota", N(@"IOTA"), &settings::mapShowIota, &settings::mapIota, &settings::mapIotaLabels,
     N(@"The IOTA groups in your log, filled in (needs IOTA's group list, from Settings)"), N(@"Every IOTA group's box, dashed"),
     N(@"Each group's reference (EU-005), and its name where there is room")},
    {kLayerCities, @"cities", N(@"Cities"), nullptr, &settings::mapCities, &settings::mapCityLabels, nil,
     N(@"7,300 cities and towns (Natural Earth, public domain), more as you zoom in"), N(@"City names, where they don't run into each other")},
    {kLayerSpots, @"spots", N(@"Spots"), &settings::mapShowSpots, &settings::mapSpotLines, &settings::mapSpotLabels,
     N(@"The stations spotted now, from the sources chosen in Spots... (Spothole, a DX cluster, PSKReporter), coloured as Colour by says "
     @"(by confirmation: a new DXCC, a new band or mode, worked, confirmed); older spots fade"),
     N(@"A line from each spotter to the station it heard (while Show is on)"), N(@"Each spotted station's call, where there's room")},
};

ADIFMapLook savedLook() {
    ADIFMapLook s;
    static const double kSizes[] = {0.75, 1.0, 1.4, 1.9};
    s.colorBy = settings::mapColorBy.get();
    s.palette = ADIFNightMode() ? 4 : settings::mapPalette.get();  // Night Mode: the Night (red) palette
    s.shape = settings::mapMarkerShape.get();
    s.fill = settings::mapSquareFill.get();
    s.marker = kSizes[settings::mapMarkerSize.get()];
    s.contact = settings::mapContactMarker.get();
    for (const LayerUi &l : kLayerUi) {
        LayerState &st = s.layer[l.id];
        // POTA's Show was the Parks box (mapParks): its default when Show was never set.
        bool showOn = l.id == kLayerPota ? settings::mapParks.get() : l.showSetting && l.showSetting->byDefault();
        st.show = l.showSetting && l.showSetting->get(showOn);
        st.overlay = l.overlaySetting->get();
        st.labels = l.labelsSetting->get();
    }
    s.legend = settings::mapLegend.get();
    s.legendWide = settings::mapLegendLayout.get() == 1;
    s.spotRate = settings::mapSpotRate.get();
    s.textScale = settings::mapTextSize.get() == 1 ? 1.25 : 1;
    s.hatch = settings::mapHatch.get();
    for (const std::string &id : settings::mapLegendHidden.items()) s.legendHidden.insert(id);
    s.rings = settings::mapRings.get();
    s.paths = settings::mapPaths.get();
    s.lineStyle = settings::mapLineStyle.get();
    s.lineWidth = settings::mapLineWidth.get();
    s.arcs = settings::mapArcs.get();
    s.lineOpacity = settings::mapLineOpacity.get();
    s.areaShade = settings::mapAreaShade.get();
    s.dayNight = settings::mapDayNight.get();
    s.greyLine = settings::mapGreyLine.get();
    s.sunTime = settings::mapSunTime.get();
    s.mine = settings::mapMine.get();
    s.spotters = settings::mapSpotterStyle.get(spottersFallback());  // as mapSpotters said, when never chosen
    s.spotLines = settings::mapSpotLineStyle.get();
    s.spotLabel.mode = settings::mapSpotLabelMode.get();
    s.spotLabel.khz = settings::mapSpotLabelFreq.get();
    s.spotLabel.age = settings::mapSpotLabelAge.get();
    s.spotLabel.snr = settings::mapSpotLabelSnr.get();
    s.spotLabel.time = settings::mapSpotLabelTime.get();
    s.spotFade = settings::mapSpotFade.get();
    s.parkOutlineOnly = settings::mapParkOutlines.get() == 1;
    s.reference = settings::mapReference.get();
    s.spotlight = settings::mapSpotlight.get();
    s.terrain = settings::mapTerrain.get();
    s.flags = settings::mapFlags.get();
    s.aurora = settings::mapAurora.get();
    s.beacons = settings::mapBeacons.get();
    s.spotHeat = settings::mapSpotHeat.get();
    return s;
}

void setStatus(const std::string &text) { mw.hover.stringValue = ADIFString(tr(text)); }  // in the footer; a fixed text is translated

// A status with a coloured dot before it (green fresh, orange stale, grey off), as plain text otherwise.
NSAttributedString *dotted(const std::string &text, NSColor *dot, NSFont *font) {
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    if (dot) [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u25CF  " attributes:@{NSFontAttributeName : font, NSForegroundColorAttributeName : dot}]];
    [out appendAttributedString:[[NSAttributedString alloc] initWithString:ADIFString(text)
                                                                attributes:@{NSFontAttributeName : font, NSForegroundColorAttributeName : NSColor.labelColor}]];
    return out;
}

// A moment (Unix seconds) in UTC, as strftime writes it.
std::string utcAt(long long epoch, const char *format) {
    char out[40];
    time_t t = (time_t)epoch;
    struct tm tm;
    gmtime_r(&t, &tm);
    strftime(out, sizeof out, format, &tm);
    return out;
}

// The contact panel with nothing under the pointer or chosen: how to use the map.
std::string idleStatus() {
    switch (workflow()) {
        case 1:
            return tr("Click a spot for what it means for your log, then New QSO (\u2318\u21A9); the list's Spots ranks them, the best first. "
                      "Scroll or pinch to zoom, drag to move; the legend shows the colours.");
        case 2:
            return tr("DX Chase: the DXCC entities and bands you need come first. Click a spot for why, then New QSO (\u2318\u21A9); the grey line "
                      "shows where openings are likely. Scroll or pinch to zoom, drag to move.");
        case 3:
            return tr("POTA: the activators of parks you haven't hunted come first. Click an activator's badge for its park, then New QSO "
                      "(\u2318\u21A9). Scroll or pinch to zoom, drag to move.");
        default:
            return tr("Point at the map for what is there; click a square, dot, pin, park or spot for its QSOs and what it means for your log. Scroll or "
                      "pinch to zoom, drag to move (on the globe, to turn it); the legend shows the colours.");
    }
}

void showSituation();
std::string entityName(int dxcc, const std::string &call);

// The DXCC entity of a call (its DXCC field, else the country file's), 0 when unknown.
int entityOf(int dxcc, const std::string &call) {
    adif::CountryInfo info;
    if (dxcc > 0) return dxcc;
    const adif::CountryTable &countries = ADIFCountries();
    return !countries.empty() && countries.lookup(call, &info) ? info.dxcc : 0;
}

// A flag and a space before a DXCC entity's name or a call, when Map Display shows flags.
std::string flagged(int dxcc, const std::string &text) {
    std::string f = mw.view.look.flags ? adif::dxccFlag(dxcc) : "";
    return f.empty() || text.empty() ? text : f + " " + text;
}

void updateZoomLabel() {
    double z = mw.view.zoom;
    mw.zoomLabel.stringValue = z < 1    ? [NSString stringWithFormat:@"%.2f×", z]  // the globe out to 0.25×
                               : z < 10 ? [NSString stringWithFormat:@"%.1f×", z]
                                        : [NSString stringWithFormat:@"%.0f×", z];
}

// The map's projection; the globe is centred on home, else on the log's squares.
void applyProjection() {
    double lat = 0, lon = 0;
    bool home = !mw.home.empty() && adif::gridToLatLon(mw.home, &lat, &lon);
    int p = settings::mapProjection.get();
    static const adif::Projection kinds[] = {adif::Projection::Equirectangular, adif::Projection::Mercator, adif::Projection::EqualEarth,
                                             adif::Projection::Globe};
    double clat = lat, clon = lon;
    if (!home) {  // the middle of the squares worked (the mean of their directions from the Earth's centre)
        double x = 0, y = 0, z = 0;
        for (const adif::MapSquare &sq : mw.data.squares) {
            double a, o;
            if (!adif::gridToLatLon(sq.grid, &a, &o)) continue;
            a *= M_PI / 180, o *= M_PI / 180;
            x += std::cos(a) * std::cos(o), y += std::cos(a) * std::sin(o), z += std::sin(a);
        }
        if (std::hypot(x, y, z) > 1e-9) clat = std::atan2(z, std::hypot(x, y)) * 180 / M_PI, clon = std::atan2(y, x) * 180 / M_PI;
        else clat = 20, clon = 0;
    }
    adif::Projector pr(kinds[p], clat, clon);
    [mw.view setProjector:pr home:home ? ADIFString(mw.home) : @"" lat:lat lon:lon];
    [mw.projection itemAtIndex:3].title = home ? [NSString stringWithFormat:T(@"Globe from %@"), ADIFString(mw.home)] : T(@"Globe");
    [mw.projection selectItemAtIndex:p];
    [mw.projection invalidateIntrinsicContentSize];  // as wide as its widest item, renamed or not
}

void queueViewList();
void applyParkPlaces();
void showContact(const ADIFMapHit &h, const std::string &text);

// The zoom buttons on the map in the map's own light or dark.
void updatePanelLook() {
    mw.nav.appearance = [NSAppearance appearanceNamed:paletteAt(mw.view.look.palette).dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
}

void updatePropagation();

void applyLook() {
    mw.view.look = savedLook();
    mw.view.scaleInMiles = settings::mapListUnits.get() == "mi";
    updatePanelLook();
    mw.view.hiddenPrograms = hiddenPrograms();
    queueViewList();
    updatePropagation();
    fillOperatingStyleBar();  // its title says when the style's settings were changed
}

// The look's settings shown again in the Map's sidebar; Settings' Map Display page follows (Services/MapDisplay.h).
void fillLook() {
    ADIFMapLook s = savedLook();
    mw.greyLineBox.state = s.greyLine ? NSControlStateValueOn : NSControlStateValueOff;  // the sidebar's, as Map Display left them
    mw.dayNightBox.state = s.dayNight ? NSControlStateValueOn : NSControlStateValueOff;
    mw.auroraBox.state = s.aurora ? NSControlStateValueOn : NSControlStateValueOff;  // the propagation layers, as a style left them
    mw.beaconsBox.state = s.beacons ? NSControlStateValueOn : NSControlStateValueOff;
    mw.heatBox.state = s.spotHeat ? NSControlStateValueOn : NSControlStateValueOff;
    mw.paletteBar.selectedSegment = settings::mapPalette.get();  // the sidebar's and Map Display's the same
    mw.paletteBar.enabled = !ADIFNightMode();
    int terrain = settings::mapTerrain.get();  // Layers → Base map
    mw.terrainBox.state = terrain ? NSControlStateValueOn : NSControlStateValueOff;
    if (terrain) [mw.terrainStrength selectItemAtIndex:terrain - 1];
    mw.terrainStrength.enabled = terrain > 0;
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFMapLookShownNotification object:mw.view];  // the page follows
}

void refresh();
void refreshSpots();
void fillPrograms();
adif::MapFilter savedPlaceFilter();
void updateFilterButton();

// Every other program: the common ones and any other SIG in the log.
std::set<std::string> allPrograms() {
    std::set<std::string> all;
    for (size_t i = 0; i < kProgramCount; ++i) all.insert(kPrograms[i].key);
    for (const adif::MapPark &p : mw.data.parks)
        if (p.program != "POTA") all.insert(p.program);
    return all;
}

// The Other programs list: the common programs, then any other SIG in the log, each with its count.
void fillPrograms() {
    NSMenu *menu = mw.programs.menu;
    menu.autoenablesItems = NO;
    [menu removeAllItems];
    [menu addItemWithTitle:T(@"Others") action:nil keyEquivalent:@""];  // the pull-down's own title
    std::map<std::string, std::set<std::string>> refs;
    for (const adif::MapPark &p : mw.data.parks)
        if (p.program != "POTA") refs[p.program].insert(p.reference);
    std::vector<std::pair<std::string, std::string>> list;  // key, label
    for (size_t i = 0; i < kProgramCount; ++i) list.emplace_back(kPrograms[i].key, kPrograms[i].label);
    for (const auto &kv : refs) {
        bool known = false;
        for (size_t i = 0; i < kProgramCount; ++i) known |= kv.first == kPrograms[i].key;
        if (!known) list.emplace_back(kv.first, kv.first);
    }
    std::set<std::string> hidden = hiddenPrograms();
    menuItem(menu, @"Show All", false, ^{
        saveHidden({});
        applyLook();
        fillPrograms();
    });
    menuItem(menu, @"Hide All", false, ^{
        saveHidden(allPrograms());
        applyLook();
        fillPrograms();
    });
    [menu addItem:[NSMenuItem separatorItem]];
    for (const auto &[key, label] : list) {
        size_t n = refs.count(key) ? refs[key].size() : 0;
        NSString *title = n ? [NSString stringWithFormat:@"%@: %zu", ADIFString(tr(label)), n]
                            : [NSString stringWithFormat:T(@"%@: none in this log"), ADIFString(tr(label))];
        std::string k = key;
        NSMenuItem *item = menuItem(menu, title, !hidden.count(key), ^{
            std::set<std::string> h = hiddenPrograms();
            if (!h.erase(k)) h.insert(k);
            saveHidden(h);
            applyLook();
            fillPrograms();
        });
        item.image = swatch([mw.view programColor:key], true);
    }
    bool any = false;
    for (const std::string &k : allPrograms()) any |= !hidden.count(k);
    mw.otherBox.state = any ? NSControlStateValueOn : NSControlStateValueOff;
}

// Other programs' box: off hides them all; on brings back those shown before.
void otherProgramsChanged() {
    std::set<std::string> all = allPrograms();
    if (mw.otherBox.state == NSControlStateValueOn) {
        std::set<std::string> before;
        for (const std::string &k : settings::mapHiddenProgramsBefore.items()) before.insert(k);
        bool none = true;
        for (const std::string &k : all) none &= before.count(k) > 0;
        saveHidden(none ? std::set<std::string>() : before);
    } else {
        std::string v;
        for (const std::string &k : hiddenPrograms()) v += (v.empty() ? "" : ",") + k;
        settings::mapHiddenProgramsBefore.set(v);
        saveHidden(all);
    }
    applyLook();
    fillPrograms();
}

// The view with this identifier inside v, or nil.
NSView *findView(NSView *v, NSString *ident) {
    if ([v.identifier isEqualToString:ident]) return v;
    for (NSView *sub in v.subviews)
        if (NSView *found = findView(sub, ident)) return found;
    return nil;
}

// Home: Settings → Your Station's grid, else the log's most used MY_GRIDSQUARE (`myGrids`: the
// whole log's, so that the filters, the distance from home among them, can't move it).
std::string homeGrid(const std::map<std::string, size_t> &myGrids) {
    std::string g = settings::stationGrid.get();
    double lat, lon;
    if (!g.empty() && adif::gridToLatLon(g, &lat, &lon)) return g;
    const std::map<std::string, size_t> &n = myGrids;
    size_t most = 0;
    for (const auto &kv : n)
        if (kv.second > most) most = kv.second, g = kv.first;
    return most ? g : "";
}

// Each entity's land, worked out once from the country file's names and places.
const std::map<int, std::vector<adif::RingRef>> &entityLand() {
    static std::map<int, std::vector<adif::RingRef>> land;
    static size_t landFor = 0;
    const adif::CountryTable &countries = ADIFCountries();
    if (landFor != countries.entities()) {
        std::vector<adif::EntityPlace> places;
        for (const adif::CountryInfo &c : countries.all()) places.push_back({c.dxcc, c.lat, c.lon, c.name});
        land = adif::dxccRings(places);
        landFor = countries.entities();
    }
    return land;
}

// Your DXCC entity, whose stations Only DX leaves out: the one whose land holds home (Your
// Station's grid, else the log's MY_GRIDSQUARE), else your callsign's; 0 when neither says.
int homeEntity() {
    static std::string forHome, forCall;
    static size_t forCountries = 0;
    static int entity = 0;
    const adif::CountryTable &countries = ADIFCountries();
    std::string call = settings::stationCall.get();
    if (mw.home == forHome && call == forCall && countries.entities() == forCountries) return entity;
    forHome = mw.home, forCall = call, forCountries = countries.entities();
    double lat, lon;
    entity = !mw.home.empty() && adif::gridToLatLon(mw.home, &lat, &lon) ? adif::dxccAt(entityLand(), lat, lon) : 0;
    if (!entity) entity = entityOf(0, call);
    return entity;
}

// Only DX: your own country's stations left out of the spots. DX Chase's at first ("" there).
bool dxOnly() {
    return settings::mapSpotsDxOnly.get(workflow() == 2);
}

// The entity Only DX leaves out now: yours, while it is on and you haven't named the stations
// (Who hears, or Stations spotted: those are shown whatever their country); 0 none.
int dxOnlyEntity() { return dxOnly() && !settings::mapSpotsOnly.get() && settings::mapSpotsStations.get().empty() ? homeEntity() : 0; }

// The Mode filter's choices: the common modes, then the log's and the spots' (as they are heard),
// each once. Kept by title when it is still there.
std::set<std::string> gLogModes;
void fillModeChoices() {
    static const char *const kCommonModes[] = {"CW", "SSB", "FM", "AM", "FT8", "FT4", "RTTY", "PSK31", "JS8", "JT65", "JT9", "Q65", "MFSK", "OLIVIA", "SSTV", "DIGITALVOICE"};
    std::set<std::string> modes(gLogModes);
    for (const char *m : kCommonModes) modes.insert(m);
    for (const adif::Spot &sp : spotfeeds::spots().spots())
        if (!sp.mode.empty() && !sp.heardMe) modes.insert(sp.mode);
    std::set<std::string> known;  // by case: the log's "ft8" and the spots' "FT8" are one
    std::vector<std::string> items;
    for (const std::string &m : modes) {
        std::string key = m;
        for (char &c : key) c = (char)toupper((unsigned char)c);
        if (known.insert(key).second) items.push_back(m);
    }
    NSMutableArray<NSString *> *now = [NSMutableArray array];
    for (NSInteger i = 1; i < mw.mode.numberOfItems; ++i) [now addObject:[mw.mode itemAtIndex:i].title];
    bool same = (size_t)now.count == items.size();
    for (size_t i = 0; same && i < items.size(); ++i) same = [now[i] isEqualToString:ADIFString(items[i])];
    if (same && mw.mode.numberOfItems > 0) return;
    NSString *keep = mw.mode.indexOfSelectedItem > 0 ? mw.mode.titleOfSelectedItem : nil;
    [mw.mode removeAllItems];
    [mw.mode addItemWithTitle:T(@"All modes")];
    for (const std::string &i : items) [mw.mode addItemWithTitle:ADIFString(i)];
    if (keep && [mw.mode itemWithTitle:keep]) [mw.mode selectItemWithTitle:keep];
}

void refresh() {
    if (!mw.window) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        mw.buffer = buffer();
        setMapTitle(TF(@"Interactive Map — {name}", @{@"name" : ADIFString(documentName())}));
        // The bands, modes and years in the log, for the filters.
        std::set<std::string> bands, modes, years;
        std::map<std::string, size_t> qsosPerBand, myGrids;
        size_t logQsos = 0;  // every QSO in the log, as the filters see them before keeping some
        for (const adif::Record &rec : adif::records(text, r.model)) {
            ++logQsos;
            std::string my;
            for (char c : rec.get("MY_GRIDSQUARE"))
                if (!isspace((unsigned char)c)) my += (char)toupper((unsigned char)c);
            if (my.size() >= 4 && !adif::isPlaceholderGrid(my) && adif::gridToLatLon(my, nullptr, nullptr)) ++myGrids[my];
            if (std::string b = adif::effectiveBand(rec); !b.empty()) bands.insert(b), ++qsosPerBand[b];
            if (std::string m = rec.get("MODE"); !m.empty()) modes.insert(m);
            if (std::string d = rec.get("QSO_DATE"); d.size() == 8) years.insert(d.substr(0, 4));
        }
        auto fill = [](NSPopUpButton *p, NSArray<NSString *> *first, const std::vector<std::string> &items) {
            NSString *keep = p.indexOfSelectedItem > 0 ? p.titleOfSelectedItem : nil;
            [p removeAllItems];
            for (NSString *f in first) [p addItemWithTitle:T(f)];
            for (const std::string &i : items) [p addItemWithTitle:ADIFString(i)];
            if (keep && [p itemWithTitle:keep]) [p selectItemWithTitle:keep];
        };
        for (const adif::Spot &sp : spotfeeds::spots().spots())  // the spots' bands too: the filter applies to them
            if (!sp.band.empty() && !sp.heardMe) {
                std::string b = sp.band;
                for (char &c : b) c = (char)tolower((unsigned char)c);
                if (!std::any_of(bands.begin(), bands.end(), [&](const std::string &x) { return strcasecmp(x.c_str(), b.c_str()) == 0; })) bands.insert(b);
            }
        std::vector<std::string> bandChoices(bands.begin(), bands.end());
        std::stable_sort(bandChoices.begin(), bandChoices.end(), [](const std::string &a, const std::string &b) { return adif::bandOrder(a) < adif::bandOrder(b); });
        fill(mw.band, @[ N(@"All bands") ], bandChoices);
        gLogModes = modes;
        fillModeChoices();
        bool customDates = mw.dates.indexOfSelectedItem == 4;  // its title is the range: kept by place, not title
        if (customDates) [mw.dates selectItemAtIndex:0];
        fill(mw.dates, @[ N(@"All dates"), N(@"Last 30 days"), N(@"Last 12 months"), N(@"This year"), N(@"Custom Range...") ],
             std::vector<std::string>(years.rbegin(), years.rend()));
        if (customDates) {
            [mw.dates selectItemAtIndex:4];
            auto shown = [](const std::string &d) { return d.size() == 8 ? d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2) : d; };
            [mw.dates itemAtIndex:4].title = ADIFString(trf("{from} to {to}", {{"from", shown(settings::mapDateFrom.get())}, {"to", shown(settings::mapDateTo.get())}}));
        }
        adif::MapFilter f;
        f.band = mw.band.indexOfSelectedItem > 0 ? ADIFStd(mw.band.titleOfSelectedItem) : "";
        mw.view.beaconBand = -1;  // the beacons picked out: the band filter's, when they send on it
        for (size_t b = 0; b < adif::kBeaconBands; ++b)
            if (strcasecmp(f.band.c_str(), adif::kBeaconBandNames[b]) == 0) mw.view.beaconBand = (int)b;
        f.mode = mw.mode.indexOfSelectedItem > 0 ? ADIFStd(mw.mode.titleOfSelectedItem) : "";
        f.confirmed = (int)std::clamp<NSInteger>(mw.confirmed.indexOfSelectedItem, 0, 6);
        std::string today = utcNow("%Y%m%d");
        auto daysAgo = [](int days) {
            NSDateFormatter *df = [[NSDateFormatter alloc] init];
            df.dateFormat = @"yyyyMMdd";
            df.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
            df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            return ADIFStd([df stringFromDate:[NSDate dateWithTimeIntervalSinceNow:-86400.0 * days]]);
        };
        switch (mw.dates.indexOfSelectedItem) {
            case 1: f.from = daysAgo(30); break;
            case 2: f.from = daysAgo(365); break;
            case 3: f.from = today.substr(0, 4) + "0101"; break;
            case 4: f.from = settings::mapDateFrom.get(), f.to = settings::mapDateTo.get(); break;
            default:
                if (mw.dates.indexOfSelectedItem > 4) {
                    std::string y = ADIFStd(mw.dates.titleOfSelectedItem);
                    f.from = y + "0101", f.to = y + "1231";
                }
                break;
        }
        adif::MapFilter places = savedPlaceFilter();
        f.continents = places.continents, f.dxcc = places.dxcc, f.cq = places.cq, f.itu = places.itu, f.states = places.states,
        f.counties = places.counties, f.regions = places.regions, f.potaLocations = places.potaLocations;
        f.withinKm = places.withinKm, f.homeLat = places.homeLat, f.homeLon = places.homeLon;
        f.records = places.records;
        if (f.records == 3) f.problemGroups = adif::problemGroups(r);
        adif::MapContext context;
        context.countries = &ADIFCountries();
        context.parks = &ADIFPotaParks();
        mw.data = adif::mapData(text, r.model, f, context);
        // Check Log's errors and warnings in the QSOs shown, for the list's Issues.
        mw.issues.clear();
        {
            std::map<int, size_t> qsoOf;
            for (size_t i = 0; i < mw.data.qsos.size(); ++i) qsoOf[mw.data.qsos[i].group] = i;
            for (const adif::Diagnostic &d : r.diagnostics) {
                if (d.severity != adif::Severity::Error && d.severity != adif::Severity::Warning) continue;
                auto at = qsoOf.find(adif::groupAt(r.model, d.start));
                if (at == qsoOf.end()) continue;
                ADIFIssue issue;
                issue.qso = at->second, issue.error = d.severity == adif::Severity::Error, issue.field = d.field, issue.message = d.message,
                issue.start = d.start;
                mw.issues.push_back(issue);
            }
        }
        [mw.view setParkFilter:places on:settings::mapFilterParks.get()];
        for (NSPopUpButton *p in @[ mw.band, mw.mode ]) [p invalidateIntrinsicContentSize];  // "Band: 20m" is wider than "20m"
        for (NSView *v = mw.band.superview; v; v = v.superview)
            if ([v isKindOfClass:ADIFWrapRow.class]) v.needsLayout = YES;
        updateFilterButton();
        // DXCC from the calls, by country data.
        std::map<int, ADIFMapEntity> byDxcc;
        const adif::CountryTable &countries = ADIFCountries();
        for (size_t i = 0; i < mw.data.qsos.size(); ++i) {
            adif::CountryInfo info;
            if (countries.empty() || !countries.lookup(mw.data.qsos[i].call, &info) || !info.dxcc) continue;
            ADIFMapEntity &e = byDxcc[info.dxcc];
            e.dxcc = info.dxcc, e.lat = info.lat, e.lon = info.lon, e.name = info.name;
            e.qsos.push_back(i);
            e.confirmed |= mw.data.qsos[i].confirmed;
        }
        const std::map<int, std::vector<adif::RingRef>> &land = entityLand();
        for (auto &kv : byDxcc)
            if (auto it = land.find(kv.first); it != land.end()) kv.second.land = it->second;
        mw.dxcc.clear();
        size_t confirmedDxcc = 0, confirmedSquares = 0;
        for (auto &kv : byDxcc) {
            confirmedDxcc += kv.second.confirmed;
            mw.dxcc.push_back(kv.second);
        }
        for (const adif::MapSquare &sq : mw.data.squares) confirmedSquares += sq.confirmed;
        mw.view.showContacts = mw.contacts.state == NSControlStateValueOn;
        mw.view.qsosPerBand = qsosPerBand;
        mw.home = homeGrid(myGrids);
        applyLook();
        applyProjection();
        [mw.view setData:mw.data entities:mw.dxcc];
        fillPrograms();
        fillLook();
        showList({});
        size_t located = 0;
        for (const adif::MapQso &q : mw.data.qsos) located += q.located;
        std::set<std::string> parkRefs, otherRefs;
        for (const adif::MapPark &p : mw.data.parks) (p.program == "POTA" ? parkRefs : otherRefs).insert(p.program + " " + p.reference);
        mw.summary = trf("{squares} ({confirmed} confirmed), {dxcc} DXCC ({dxccConfirmed} confirmed), {parks} where the QSO has a grid, "
                         "{others} (WWFF, IOTA, SOTA... under Other programs)",
                         {{"squares", plural(mw.data.squares.size(), "grid square")}, {"confirmed", std::to_string(confirmedSquares)},
                          {"dxcc", std::to_string(mw.dxcc.size())}, {"dxccConfirmed", std::to_string(confirmedDxcc)},
                          {"parks", plural(parkRefs.size(), "POTA park")}, {"others", plural(otherRefs.size(), "other reference")}}) +
                     (mw.home.empty() ? "" : "; " + trf("home {grid}", {{"grid", mw.home}})) + ". ";
        if (mw.data.withoutGrid)
            mw.summary += trp("{n} QSO without GRIDSQUARE isn't on the squares.", "{n} QSOs without GRIDSQUARE aren't on the squares.",
                              (long long)mw.data.withoutGrid) +
                          " ";
        mw.summary += mw.data.unusedLatLon ? trf("{qsos} with an exact place (Contacts; {n} LAT/LON not used: a placeholder, or far from the QSO's grid).",
                                                 {{"qsos", plural(located, "QSO")}, {"n", std::to_string(mw.data.unusedLatLon)}})
                                           : trf("{qsos} with an exact place (Contacts).", {{"qsos", plural(located, "QSO")}});
        mw.chosen.clear();
        mw.chosenHit = ADIFMapHit();
        showContact(ADIFMapHit(), idleStatus());  // nothing chosen in the new data: the title and slots go too
        showSituation();
        mw.useSpot.hidden = YES;
        mw.centerButton.enabled = NO;
        mw.centerButton.hidden = YES;
        mw.viewQso.hidden = YES;
        showWatchButton(ADIFMapHit());
        mw.actions.needsLayout = YES;
        std::string call = settings::stationCall.get();
        {  // the title line: what this is, then the station, the log and its QSOs
            NSMutableAttributedString *line = [[NSMutableAttributedString alloc]
                initWithString:T(@"Operating Map")
                    attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:NSFont.systemFontSize + 1 weight:NSFontWeightBold]}];
            [line appendAttributedString:[[NSAttributedString alloc]
                                             initWithString:ADIFString("   " + (call.empty() ? "" : call + "  \u00B7  ") + documentName() + "  \u00B7  " +
                                                                       plural(mw.data.qsos.size(), "QSO"))
                                                 attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightMedium],
                                                              NSForegroundColorAttributeName : theme::faint()}]];
            mw.summaryLabel.attributedStringValue = line;
            mw.summaryLabel.toolTip = line.string;
        }
        fillSynced();
        if (!live()) {
            // History: the QSOs the map shows, and the dates they span.
            std::string first, last;
            for (const adif::MapQso &q : mw.data.qsos)
                if (q.date.size() == 8) {
                    if (first.empty() || q.date < first) first = q.date;
                    if (last.empty() || q.date > last) last = q.date;
                }
            auto day = [](const std::string &d) { return d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2); };
            std::string scope = mw.data.qsos.size() < logQsos
                                    ? trp("{shown} of {n} QSO on the map", "{shown} of {n} QSOs on the map", (long long)logQsos,
                                          {{"shown", std::to_string(mw.data.qsos.size())}})
                                    : trp("{n} QSO on the map", "{n} QSOs on the map", (long long)mw.data.qsos.size());
            if (!first.empty()) scope += "  \u00B7  " + (first == last ? day(first) : day(first) + " \u2013 " + day(last));
            mw.scopeLabel.stringValue = ADIFString(scope);
            mw.scopeLabel.toolTip = mw.data.qsos.size() < logQsos ? T(@"The filters keep these QSOs; Clear shows them all") : nil;
        }
        fillQuickViews();
        applyParkPlaces();  // home may have changed
        refreshSpots();  // the band, mode and place filters apply to spots too
    } catch (...) {
    }
}

// A QSO's record in the log (an index into data.qsos).
void goToQso(size_t qi) {
    if (qi >= mw.data.qsos.size()) return;
    const adif::MapQso &q = mw.data.qsos[qi];
    if (buffer() != mw.buffer) {
        setStatus("Switch back to the map's log to go to the record.");
        return;
    }
    NppHandle h = scintilla();
    const adif::LintResult &r = lint(h);
    if (q.group >= 0 && (size_t)q.group < r.model.groups.size()) goTo(h, adif::groupStart(r.model, r.model.groups[(size_t)q.group]), true);
}

// A problem in the list's Issues: the caret on it in the log.
void goToIssue(size_t i) {
    if (i >= mw.issues.size()) return;
    if (buffer() != mw.buffer) {
        setStatus("Switch back to the map's log to go to the record.");
        return;
    }
    NppHandle h = scintilla();
    if (mw.issues[i].start < adifhost::text(h).size()) goTo(h, mw.issues[i].start, true);
}

bool mapShown() { return mw.host.shown; }  // none until it is first made

void closeMap() {
    if (mapShown()) [mw.host hide];  // in the console, its frame closes
}

void setMapTitle(NSString *title) {
    mw.host.title = title;  // its frame's too, which its window's title doesn't reach
}

bool makeFirstResponder(NSResponder *responder) { return [mw.host makeFirstResponder:responder]; }

NSWindow *contentWindow() { return mw.host.contentWindow; }

// Said by VoiceOver, posted with the window its content is in (Apple's example posts with the main window): in the console, the
// console's, not its own, which is hidden; behind a tab, where its content is in none, its own.
void announce(NSString *said) {
    if (NSWindow *w = contentWindow() ?: mw.window)
        NSAccessibilityPostNotificationWithUserInfo(w, NSAccessibilityAnnouncementRequestedNotification,
                                                    @{NSAccessibilityAnnouncementKey : said, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

// Live Map...: the Map showing who is on the air now. DX Chase and POTA are Live already.
void cmdLiveMap() {
    cmdMap();
    if (!live()) switchWorkflow(1);
}

// Start Logging's Map: Live, All spots of the last five minutes, plain DX (no POTA parks, no
// activators at them: the toolbar's program menu brings them back), at 2.5× about the Home View
// you set, or about where the map is (your station when that can't be told yet).
void showForLogging() {
    if (!mw.window) return;
    if (workflow() != 1) switchWorkflow(1);
    settings::mapQuickView.set(0);
    settings::mapSpotsProgram.set("-");
    settings::mapShowPota.set(false);
    settings::mapSpotsAgeAt.set(1);  // kSpotAges[1]: 5 minutes
    [mw.spotAgeBar selectItemAtIndex:1];
    if (mw.spotAge) [mw.spotAge selectItemAtIndex:1];
    syncControls();
    fillDxccPotaBars();
    dispatch_async(dispatch_get_main_queue(), ^{  // the frames laid out: the map's middle is known
        double lon = 0, lat = 0, zoom = 0;
        std::vector<std::string> home = settings::mapHomeView.items();
        if (home.size() == 3) lon = std::atof(home[0].c_str()), lat = std::atof(home[1].c_str());
        else if (![mw.view viewLon:&lon lat:&lat zoom:&zoom]) {
            [mw.view.window.contentView layoutSubtreeIfNeeded];  // in the console, its frame just resized: laid out with the console first
            // Still no room to tell where it is (a frame just made): about your station instead.
            if (![mw.view viewLon:&lon lat:&lat zoom:&zoom] && (mw.home.empty() || !adif::gridToLatLon(mw.home, &lat, &lon))) return;
        }
        [mw.view showLon:lon lat:lat zoom:2.5];
        updateZoomLabel();
    });
}

void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields)) { mw.spotHandler = handler; }


// The list is out of the way while the Log Table is in the console with the Map, and back after (the saved
// choice of showing it stays as it was).
void setListSuppressed(bool on) {
    static bool wasShown = false;
    if (!mw.window || !mw.listPanel || on == gListSuppressed) return;
    gListSuppressed = on;
    if (on) {
        wasShown = !mw.listPanel.hidden;
        if (wasShown) {
            showPane(1, false);
            console::setPane(adif::layout::kMap, kPaneNames[1], true);  // hidden for now, still wanted
        }
    } else if (wasShown && mw.listPanel.hidden) {
        showPane(1, true);
    }
}

void applyPanes() {
    if (!mw.window) return;
    for (int i = 0; i < 3; ++i) {
        NSView *v = i == 0 ? mw.sidebar : i == 1 ? mw.listPanel : mw.selectedPanel;
        bool want = paneWanted(i);
        if (i == 1 && gListSuppressed) continue;  // shown again, or not, when the Log Table leaves
        if (want == v.hidden) showPane(i, want);
    }
}

void showRecord(int record) {
    if (!mapShown()) return;
    refresh();
    for (size_t i = 0; i < mw.data.qsos.size(); ++i) {
        if (mw.data.qsos[i].record != record) continue;
        double lat, lon;
        std::string square = mw.data.qsos[i].grid.substr(0, std::min<size_t>(4, mw.data.qsos[i].grid.size()));
        for (char &c : square) c = (char)std::toupper((unsigned char)c);
        if (square.size() == 4 && adif::gridToLatLon(square, &lat, &lon)) {
            ADIFMapHit h;
            h.kind = ADIFMapHit::Square;
            h.square = square;
            mw.choosingFromList = true;
            [mw.view selectHit:h];
            mw.choosingFromList = false;
        }
        showList({i});
        showListKind(kListSelected);
        return;
    }
}

void iotaGroupsChanged() {
    if (mw.view) [mw.view markChanges:mapview::kChangeDetail];
}

void parkListChanged() {
    if (mw.view) [mw.view markChanges:mapview::kChangeParks];
    applyParkPlaces();  // its locations, and home's
}

bool shownArea(std::array<double, 4> *box) {
    if (!mapShown() || !mw.view) return false;
    double w, s, e, n;
    [mw.view visibleWest:&w south:&s east:&e north:&n];
    if (e - w >= 359 || n - s >= 170) return false;  // the whole world: not an area to download
    *box = {w, s, e, n};
    return true;
}

void detailChanged() {
    if (mw.view) [mw.view osmChanged];
}

void documentChanged() {
    if (mapShown()) refresh();
}

bool nextOpportunity(int step) { return stepOpportunity(step); }

void qsoLogged(const std::string &call) { advanceAfterLog(call); }

std::vector<opportunities::ChaseLine> chaseLines(const std::string &call, const std::string &freqMHz, const std::string &mode) {
    return chaseLinesFor(call, freqMHz, mode);
}

std::string stationHome() {
    ADIF_ASSERT_MAIN("the Map's home read (opportunities::stationHome)");
    return mw.home;
}

bool spotPlaceFor(const std::string &call, double *lat, double *lon, std::string *grid) {
    ADIF_ASSERT_MAIN("the Map's spots read (opportunities::spotPlaceFor)");
    if (call.empty() || !mw.view) return false;  // no view: the Map not opened yet, so no spots
    for (const ADIFMapSpot &m : mw.view.spots)  // newest first
        if (!m.spot.heardMe && adif::sameStation(m.spot.activator, call)) {
            *lat = m.lat, *lon = m.lon, *grid = m.spot.grid;
            return true;
        }
    return false;
}

std::vector<std::pair<std::string, std::string>> spotInfoFor(const std::string &call, size_t most) {
    ADIF_ASSERT_MAIN("the Map's spots read (opportunities::spotInfoFor)");
    std::vector<std::pair<std::string, std::string>> out;
    if (call.empty() || !mw.view) return out;  // no view: the Map not opened yet, so no spots
    const std::vector<ADIFMapSpot> &spots = mw.view.spots;  // newest first
    for (size_t i = 0; i < spots.size(); ++i) {
        if (spots[i].spot.heardMe || !adif::sameStation(spots[i].spot.activator, call)) continue;
        ADIFMapHit h;
        h.kind = ADIFMapHit::Spot, h.index = i;
        for (const ADIFInfoRow &r : spotInfo(h))
            if (!r.heading && !r.label.empty() && out.size() < most) out.push_back({r.label, r.value});
        break;
    }
    return out;
}

}  // namespace map
